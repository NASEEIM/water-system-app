// السيرفر القديم (Render): ما عاد فيه بيانات، بس يوصّل أي نسخة قديمة من التطبيق
// لآخر تحديث مهما كانت قديمة. التحديث يطلع «إجباري» قبل الدخول، وملف التحديث
// يجي من السيرفر الجديد. والنسخة الجديدة تنقل نفسها للسيرفر الجديد تلقائياً.
// ما يحتاج قاعدة بيانات، فيظل شغّال حتى لو انقفلت قاعدة Render القديمة.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

class UpdateMirror {
  final String target;
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  final Map<String, ({DateTime at, Map<String, dynamic> body})> _cache = {};

  UpdateMirror(String target) : target = target.replaceAll(RegExp(r'/+$'), '');

  static const _oldVersionMsg =
      'هذي نسخة قديمة من التطبيق. حدّثها من رسالة التحديث اللي تطلع لك، وبعدها ادخل عادي.';

  Response _json(Object body, {int status = 200}) => Response(status,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store'});

  Future<Response> handle(Request req) async {
    final path = '/${req.url.path}';
    if (path == '/health') return _json({'ok': true, 'mode': 'update-mirror'});
    if (req.method == 'GET' && path == '/api/app/latest') return _latest(req);
    final apk = RegExp(r'^/api/app/apk/(\d+)$').firstMatch(path);
    if (req.method == 'GET' && apk != null) {
      // ملف التحديث من السيرفر الجديد مباشرة
      final q = req.url.query.isEmpty ? '' : '?${req.url.query}';
      return Response.found('$target/api/app/apk/${apk.group(1)}$q');
    }
    // أي شي ثاني (دخول، مزامنة...): النسخة قديمة
    return _json({'ok': false, 'error': _oldVersionMsg}, status: 410);
  }

  /// آخر نسخة من السيرفر الجديد، ونخليها إجبارية لكل النسخ الأقدم منها
  Future<Response> _latest(Request req) async {
    final abi = req.url.queryParameters['abi'] ?? '';
    final cached = _cache[abi];
    Map<String, dynamic>? body;
    if (cached != null && DateTime.now().difference(cached.at) < const Duration(minutes: 5)) {
      body = cached.body;
    } else {
      try {
        final uri = Uri.parse('$target/api/app/latest${abi.isEmpty ? '' : '?abi=${Uri.encodeQueryComponent(abi)}'}');
        final r = await (await _http.getUrl(uri)).close().timeout(const Duration(seconds: 30));
        final text = await r.transform(utf8.decoder).join();
        if (r.statusCode == 200) {
          body = jsonDecode(text) as Map<String, dynamic>;
          _cache[abi] = (at: DateTime.now(), body: body);
        }
      } catch (e) {
        stderr.writeln('مرآة التحديث: $e');
      }
      body ??= cached?.body;
    }
    if (body == null) return _json({'ok': true, 'versionCode': 0});
    return _json(forcedLatest(body));
  }

  /// نفس رد آخر نسخة، بس إجباري: أي نسخة أقدم منها لازم تتحدث قبل الدخول
  static Map<String, dynamic> forcedLatest(Map<String, dynamic> body) {
    final code = (body['versionCode'] as num?)?.toInt() ?? 0;
    if (code <= 0) return body;
    return {
      ...body,
      'forced': true,
      'minVersionCode': code,
      'notes': 'تحديث مهم: النسخة اللي عندك قديمة ومتصلة بالسيرفر القديم. حدّث الحين، '
          'وبعد التحديث ادخل بنفس بياناتك.',
    };
  }
}
