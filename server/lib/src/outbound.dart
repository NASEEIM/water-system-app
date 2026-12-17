// الرسائل الطالعة: إشعارات الجوال (Firebase) والبريد (Brevo).
// كل شي هنا اختياري: لو المفتاح ناقص، الخدمة تنقفل بهدوء والسيرفر يشتغل عادي.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:googleapis_auth/auth_io.dart' as gauth;
import 'package:http/http.dart' as http;

class OutboundConfig {
  final String firebaseSaFile; // مسار ملف مفتاح Firebase (service account)
  final String brevoApiKey;
  final String mailFrom;
  final String mailFromName;
  final String publicUrl; // لروابط إلغاء الاشتراك
  final String mailReplyTo; // لو العميل ضغط «رد» يوصل للدعم
  const OutboundConfig({
    this.firebaseSaFile = '',
    this.brevoApiKey = '',
    this.mailFrom = '',
    this.mailFromName = 'مشروع مياه الداودية',
    this.publicUrl = '',
    this.mailReplyTo = '',
  });

  factory OutboundConfig.fromEnv(Map<String, String> env) => OutboundConfig(
        firebaseSaFile: (env['FIREBASE_SA_FILE'] ?? '').trim(),
        brevoApiKey: (env['BREVO_API_KEY'] ?? '').trim(),
        mailFrom: (env['MAIL_FROM'] ?? 'noreply@aldawadiya.org').trim(),
        mailFromName: (env['MAIL_FROM_NAME'] ?? 'مشروع مياه الداودية').trim(),
        publicUrl: (env['PUBLIC_URL'] ?? 'https://app.aldawadiya.org').trim(),
        mailReplyTo: (env['MAIL_REPLY_TO'] ?? 'support@aldawadiya.org').trim(),
      );
}

/// نتيجة إرسال إشعار لجهاز واحد
enum PushResult { sent, invalidToken, failed }

class Outbound {
  final OutboundConfig config;
  final String _unsubSecret;
  final http.Client _http;

  gauth.ServiceAccountCredentials? _sa;
  String _projectId = '';
  gauth.AccessCredentials? _token;

  Outbound(this.config, {required String unsubSecret, http.Client? client})
      : _unsubSecret = unsubSecret,
        _http = client ?? http.Client() {
    final f = config.firebaseSaFile;
    if (f.isNotEmpty) {
      try {
        final file = File(f);
        if (file.existsSync()) {
          final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
          _projectId = (j['project_id'] ?? '').toString();
          _sa = gauth.ServiceAccountCredentials.fromJson(j);
        }
      } catch (e) {
        stderr.writeln('Firebase: ملف المفتاح غير صالح ($e)');
      }
    }
  }

  bool get pushEnabled => _sa != null && _projectId.isNotEmpty;
  bool get mailEnabled => config.brevoApiKey.isNotEmpty && config.mailFrom.isNotEmpty;

  // ------------------------------------------------------------------ push

  Future<String?> _accessToken() async {
    final sa = _sa;
    if (sa == null) return null;
    final t = _token;
    if (t != null && t.accessToken.expiry.isAfter(DateTime.now().toUtc().add(const Duration(minutes: 2)))) {
      return t.accessToken.data;
    }
    try {
      _token = await gauth.obtainAccessCredentialsViaServiceAccount(
          sa, ['https://www.googleapis.com/auth/firebase.messaging'], _http);
      return _token!.accessToken.data;
    } catch (e) {
      stderr.writeln('Firebase: ما قدرنا ناخذ تصريح ($e)');
      return null;
    }
  }

  /// يرسل إشعاراً لجهاز (token) أو لموضوع (topic). data قيم نصية بس.
  Future<PushResult> push({
    String? token,
    String? topic,
    required String title,
    required String body,
    Map<String, String> data = const {},
  }) async {
    if (!pushEnabled) return PushResult.failed;
    final access = await _accessToken();
    if (access == null) return PushResult.failed;
    final msg = <String, dynamic>{
      if (token != null) 'token': token,
      if (topic != null) 'topic': topic,
      'notification': {'title': _cut(title, 120), 'body': _cut(body, 400)},
      'data': data,
      'android': {
        'priority': 'high',
        'notification': {'sound': 'default'},
      },
    };
    try {
      final r = await _http
          .post(
            Uri.parse('https://fcm.googleapis.com/v1/projects/$_projectId/messages:send'),
            headers: {'Authorization': 'Bearer $access', 'Content-Type': 'application/json'},
            body: jsonEncode({'message': msg}),
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) return PushResult.sent;
      // الجهاز شال التطبيق أو انتهى التسجيل: نحذف الرمز
      if (r.statusCode == 404 || r.body.contains('UNREGISTERED') || r.body.contains('INVALID_ARGUMENT')) {
        return token != null ? PushResult.invalidToken : PushResult.failed;
      }
      stderr.writeln('Firebase: فشل الإرسال ${r.statusCode}');
      return PushResult.failed;
    } catch (e) {
      stderr.writeln('Firebase: خطأ في الإرسال ($e)');
      return PushResult.failed;
    }
  }

  // ------------------------------------------------------------------ mail

  /// توقيع رابط إلغاء الاشتراك (ما يقدر أحد يلغي اشتراك غيره)
  String unsubSig(String meterId) => Hmac(sha256, utf8.encode('unsub:$_unsubSecret'))
      .convert(utf8.encode(meterId))
      .toString()
      .substring(0, 32);

  String unsubLink(String meterId) =>
      '${config.publicUrl}/u?m=${Uri.encodeQueryComponent(meterId)}&s=${unsubSig(meterId)}';

  /// يرسل بريد. [meterId] لو موجود يضيف رابط إلغاء الاشتراك.
  Future<bool> mail({
    required String to,
    required String subject,
    required String text,
    String? meterId,
    String footer = '',
    String? code,
  }) async {
    if (!mailEnabled) return false;
    final unsub = meterId == null ? null : unsubLink(meterId);
    final html = StringBuffer()
      ..write('<div dir="rtl" style="font-family:Tahoma,Arial,sans-serif;font-size:15px;'
          'line-height:1.8;color:#0f2d52;max-width:560px;margin:auto">')
      ..write('<div style="background:#0f2d52;color:#fff;padding:14px 18px;border-radius:12px 12px 0 0;'
          'font-weight:bold">💧 ${_esc(config.mailFromName)}</div>')
      ..write('<div style="border:1px solid #dce8f5;border-top:0;padding:18px;border-radius:0 0 12px 12px">')
      ..write('<h3 style="margin:0 0 10px">${_esc(subject)}</h3>');
    if (code != null) {
      // صيغة يتعرّف عليها جيميل ويطلع زر «نسخ الرمز» (مثل رسائل جت هب)
      html
        ..write('<p dir="ltr" style="margin:0 0 6px;text-align:left;color:#0f2d52">'
            'Your verification code is ${_esc(code)}.</p>')
        ..write('<div dir="ltr" style="margin:6px 0 14px;padding:14px;text-align:center;'
            'background:#f2f7fd;border:1px dashed #7fb0e6;border-radius:12px;font-size:30px;'
            'font-weight:bold;letter-spacing:6px;font-family:Consolas,monospace">${_esc(code)}</div>');
    }
    html.write(_esc(text).replaceAll('\n', '<br>'));
    if (footer.isNotEmpty) {
      html.write('<div style="margin-top:16px;padding:10px 12px;background:#f2f7fd;border-radius:10px;'
          'font-size:13.5px">${_esc(footer).replaceAll('\n', '<br>')}</div>');
    }
    if (unsub != null) {
      html.write('<hr style="border:0;border-top:1px solid #eee;margin:18px 0">'
          '<p style="font-size:12px;color:#888">وصلك هذا البريد لأنك أضفت بريدك في تطبيق المشروع. '
          '<a href="$unsub">إلغاء الاشتراك</a></p>');
    }
    html.write('</div></div>');
    try {
      final r = await _http
          .post(
            Uri.parse('https://api.brevo.com/v3/smtp/email'),
            headers: {
              'api-key': config.brevoApiKey,
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'sender': {'name': config.mailFromName, 'email': config.mailFrom},
              if (config.mailReplyTo.isNotEmpty)
                'replyTo': {'name': config.mailFromName, 'email': config.mailReplyTo},
              'to': [
                {'email': to}
              ],
              'subject': _cut(subject, 150),
              'htmlContent': html.toString(),
              'textContent': '${code == null ? '' : 'Your verification code is $code.\n\n'}'
                  '$text${footer.isEmpty ? '' : '\n\n$footer'}'
                  '${unsub == null ? '' : '\n\nإلغاء الاشتراك: $unsub'}',
              if (unsub != null) 'headers': {'List-Unsubscribe': '<$unsub>'},
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (r.statusCode >= 200 && r.statusCode < 300) return true;
      stderr.writeln('Brevo: فشل الإرسال ${r.statusCode}');
      return false;
    } catch (e) {
      stderr.writeln('Brevo: خطأ في الإرسال ($e)');
      return false;
    }
  }

  static String _cut(String s, int n) => s.length > n ? '${s.substring(0, n - 1)}…' : s;
  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
