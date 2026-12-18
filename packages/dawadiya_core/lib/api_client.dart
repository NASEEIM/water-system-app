// الاتصال بسيرفر مياه الداودية من التطبيق (كود Dart نقي، يُختبر مع السيرفر).
//
// - DawadiyaApiClient: طلبات الشبكة.
// - SyncOutbox: طابور العمليات. كل عملية لها رقم فريد opId، فإذا انقطعت
//   الشبكة تبقى في الطابور وتُرسل لاحقاً بدون أن تتكرر على السيرفر.
// - ServerMerge: دمج بيانات السيرفر في البيانات المحلية، وحساب التعديلات
//   غير المالية التي يجب إرسالها.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'dawadiya_core.dart';

class ApiResponse {
  final int status; // 0 = تعذّر الاتصال
  final Map<String, dynamic> body;
  const ApiResponse(this.status, this.body);

  bool get ok => status >= 200 && status < 300 && body['ok'] == true;
  bool get isNetworkError => status == 0;
  bool get isAuthError => status == 401;
  bool get isServerError => status >= 500;

  String get error {
    final e = body['error'];
    if (e != null && e.toString().isNotEmpty) return e.toString();
    if (status == 0) return 'تعذّر الاتصال بالسيرفر. تحقق من الإنترنت.';
    return 'خطأ غير متوقع من السيرفر ($status).';
  }
}

class DawadiyaApiClient {
  String baseUrl;
  String? token;
  final http.Client _http;
  final Duration timeout;

  DawadiyaApiClient(
    String baseUrl, {
    http.Client? client,
    this.token,
    // الخدمة المجانية قد تحتاج حتى دقيقة لتصحو من النوم
    this.timeout = const Duration(seconds: 75),
  })  : baseUrl = _clean(baseUrl),
        _http = client ?? http.Client();

  static String _clean(String url) {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Map<String, String> get _headers => {
        'content-type': 'application/json; charset=utf-8',
        if (token != null) 'authorization': 'Bearer $token',
      };

  Future<ApiResponse> _send(String method, String path,
      {Map<String, dynamic>? body, Map<String, String>? query}) async {
    try {
      final req = http.Request(method, _uri(path, query))..headers.addAll(_headers);
      if (body != null) req.body = jsonEncode(body);
      final streamed = await _http.send(req).timeout(timeout);
      final res = await http.Response.fromStream(streamed);
      Map<String, dynamic> json;
      try {
        final d = jsonDecode(utf8.decode(res.bodyBytes));
        json = d is Map<String, dynamic> ? d : <String, dynamic>{};
      } catch (_) {
        json = <String, dynamic>{};
      }
      return ApiResponse(res.statusCode, json);
    } on TimeoutException {
      return const ApiResponse(0, {'error': 'انتهت مهلة الاتصال بالسيرفر.'});
    } catch (e) {
      final d = '$e';
      return ApiResponse(0, {'detail': d.length > 140 ? d.substring(0, 140) : d});
    }
  }

  Future<bool> health() async => (await _send('GET', '/health')).ok;

  /// type: admin | staff | client
  Future<ApiResponse> login({
    required String type,
    required String password,
    String username = '',
    String pin = '',
    String meterNumber = '',
    String clientName = '',
    String deviceId = '',
    String deviceLabel = '',
    String trustToken = '',
    String appVersion = '',
  }) async {
    final r = await _send('POST', '/api/auth/login', body: {
      'type': type,
      'username': username,
      'password': password,
      'pin': pin,
      'meterNumber': meterNumber,
      'clientName': clientName,
      if (deviceId.isNotEmpty) 'deviceId': deviceId,
      if (deviceLabel.isNotEmpty) 'deviceLabel': deviceLabel,
      if (trustToken.isNotEmpty) 'trustToken': trustToken,
      if (appVersion.isNotEmpty) 'appVersion': appVersion,
    });
    if (r.ok) token = r.body['token'] as String?;
    return r;
  }

  /// بيانات تجريبية (للمالك): يبدأ التوليد في السيرفر
  Future<ApiResponse> demoSeed(int count, String password, {String pin = ''}) =>
      _send('POST', '/api/demo/seed', body: {'count': count, 'password': password, 'pin': pin});

  Future<ApiResponse> demoStatus() => _send('GET', '/api/demo/status');

  /// الجلسات المفتوحة (ومحاولات الدخول الفاشلة للإدارة)
  Future<ApiResponse> sessions() => _send('GET', '/api/sessions');

  Future<ApiResponse> revokeSession(String id) =>
      _send('POST', '/api/sessions/revoke', body: {'id': id});

  /// المالك: إنهاء الجلسات الخاملة تلقائياً بعد [days] يوم (0 = مقفل)
  Future<ApiResponse> setSessionIdleDays(int days) =>
      _send('POST', '/api/sessions/idle', body: {'days': days});

  Future<ApiResponse> revokeOtherSessions() =>
      _send('POST', '/api/sessions/revoke-others', body: {});

  Future<ApiResponse> logout() async {
    final r = await _send('POST', '/api/auth/logout');
    token = null;
    return r;
  }

  Future<ApiResponse> me() => _send('GET', '/api/me');
  Future<ApiResponse> settings() => _send('GET', '/api/settings');
  Future<ApiResponse> meters({int since = 0}) =>
      _send('GET', '/api/meters', query: {'since': '$since', 'v': '2'});
  Future<ApiResponse> meter(String id) =>
      _send('GET', '/api/meters/${Uri.encodeComponent(id)}');
  Future<ApiResponse> deposits() => _send('GET', '/api/deposits');

  Future<ApiResponse> announcements() => _send('GET', '/api/announcements');
  Future<ApiResponse> approvals() => _send('GET', '/api/approvals');
  Future<ApiResponse> reports() => _send('GET', '/api/reports');
  Future<List<int>?> reportImage(String id) async {
    try {
      final res = await _http
          .get(_uri('/api/reports/${Uri.encodeComponent(id)}/image'), headers: _headers)
          .timeout(timeout);
      return res.statusCode == 200 ? res.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  /// نسيت كلمة المرور: الاستعادة برمز الاستعادة (بدون دخول)
  Future<ApiResponse> recover(Map<String, dynamic> body) =>
      _send('POST', '/api/auth/recover', body: body);

  /// نسيت كلمة المرور: كود على البريد المؤكد (الرد دايماً تم)
  Future<ApiResponse> emailReset(Map<String, dynamic> body) =>
      _send('POST', '/api/auth/email_reset', body: body);

  /// رمز إشعارات الجوال (Firebase)
  Future<ApiResponse> pushRegister(String token) =>
      _send('POST', '/api/push/register', body: {'token': token});
  Future<ApiResponse> pushUnregister(String token) =>
      _send('POST', '/api/push/unregister', body: {'token': token});

  /// نسيت كلمة المرور بدون رمز: طلب للمسؤول
  Future<ApiResponse> forgot(Map<String, dynamic> body) =>
      _send('POST', '/api/auth/forgot', body: body);
  Future<ApiResponse> assistantStatus() => _send('GET', '/api/assistant');
  Future<ApiResponse> askAssistant(List<Map<String, String>> messages) =>
      _send('POST', '/api/assistant', body: {'messages': messages});
  /// سؤال جديد: المحادثة محفوظة في الحساب على السيرفر
  Future<ApiResponse> askAssistantQuestion(String question, {String device = ''}) =>
      _send('POST', '/api/assistant', body: {'question': question, if (device.isNotEmpty) 'device': device});
  Future<ApiResponse> clearAssistant() => _send('POST', '/api/assistant/clear', body: {});
  /// مساعد شاشة الدخول (بدون حساب): المحادثة كاملة من الجوال
  Future<ApiResponse> askGuestAssistant(String deviceId, List<Map<String, String>> messages) =>
      _send('POST', '/api/assistant/guest', body: {'deviceId': deviceId, 'messages': messages});
  Future<ApiResponse> appLatest() => _send('GET', '/api/app/latest');
  Future<ApiResponse> releases() => _send('GET', '/api/releases');

  /// رابط تنزيل ملف التطبيق مباشرة (بدون ضغط)
  Uri apkUri(int versionCode) => _uri('/api/app/apk/$versionCode');

  /// ينتظر لين يصير تغيير في السيرفر (أو 25 ثانية)
  Future<ApiResponse> changes({required String since, int wait = 25}) =>
      _send('GET', '/api/changes', query: {'since': since, 'wait': '$wait'});
  Future<ApiResponse> events({
    int limit = 100,
    DateTime? from,
    DateTime? to,
    List<String> types = const [],
    String q = '',
  }) =>
      _send('GET', '/api/events', query: {
        'limit': '$limit',
        if (from != null) 'from': from.toUtc().toIso8601String(),
        if (to != null) 'to': to.toUtc().toIso8601String(),
        if (types.isNotEmpty) 'types': types.join(','),
        if (q.trim().isNotEmpty) 'q': q.trim(),
      });
  /// العُهد: مبالغ استلمها المحصّلين من العملاء
  Future<ApiResponse> collectorReport(String month) =>
      _send('GET', '/api/collector_report', query: {'month': month});

  Future<ApiResponse> custody({
    bool mine = false,
    String meterId = '',
    String collector = '',
    DateTime? from,
    DateTime? to,
  }) {
    final q = <String, String>{
      if (mine) 'mine': '1',
      if (meterId.isNotEmpty) 'meterId': meterId,
      if (collector.isNotEmpty) 'collector': collector,
      if (from != null) 'from': from.toUtc().toIso8601String(),
      if (to != null) 'to': to.toUtc().toIso8601String(),
    };
    return _send('GET', '/api/custody', query: q.isEmpty ? null : q);
  }
  Future<ApiResponse> verifyEvents() => _send('GET', '/api/events/verify');

  Future<List<int>?> depositImage(String id) async {
    try {
      final res = await _http
          .get(_uri('/api/deposits/${Uri.encodeComponent(id)}/image'), headers: _headers)
          .timeout(timeout);
      return res.statusCode == 200 ? res.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<int>?> expenseImage(String id) async {
    try {
      final res = await _http
          .get(_uri('/api/expense-images/${Uri.encodeComponent(id)}'), headers: _headers)
          .timeout(timeout);
      return res.statusCode == 200 ? res.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  Future<ApiResponse> command(String type, Map<String, dynamic> body,
          {required String opId}) =>
      _send('POST', '/api/commands/$type', body: {...body, 'opId': opId});

  void close() => _http.close();
}

/// عملية تنتظر الإرسال
class PendingOp {
  final String opId;
  final String type;
  final Map<String, dynamic> body;
  final String? meterId;
  final String createdAt;
  int attempts;
  String lastError;

  PendingOp({
    required this.opId,
    required this.type,
    required this.body,
    this.meterId,
    required this.createdAt,
    this.attempts = 0,
    this.lastError = '',
  });

  Map<String, dynamic> toJson() => {
        'opId': opId,
        'type': type,
        'body': body,
        'meterId': meterId,
        'createdAt': createdAt,
        'attempts': attempts,
        'lastError': lastError,
      };

  factory PendingOp.fromJson(Map<String, dynamic> j) => PendingOp(
        opId: j['opId'] as String,
        type: j['type'] as String,
        body: Map<String, dynamic>.from(j['body'] as Map),
        meterId: j['meterId'] as String?,
        createdAt: (j['createdAt'] ?? '').toString(),
        attempts: (j['attempts'] as num?)?.toInt() ?? 0,
        lastError: (j['lastError'] ?? '').toString(),
      );
}

enum OpResult { done, rejected }

class OpOutcome {
  final PendingOp op;
  final OpResult result;
  final ApiResponse response;
  const OpOutcome(this.op, this.result, this.response);
}

class FlushReport {
  final List<OpOutcome> outcomes;
  final bool stoppedOffline; // انقطعت الشبكة: الباقي ينتظر
  final bool needsLogin; // انتهت الجلسة
  const FlushReport(this.outcomes, {this.stoppedOffline = false, this.needsLogin = false});
}

class SyncOutbox {
  final List<PendingOp> ops;
  SyncOutbox([List<PendingOp>? ops]) : ops = ops ?? [];

  static String newOpId() {
    final r = Random.secure();
    final rand = List.generate(8, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    return 'op-${DateTime.now().toUtc().microsecondsSinceEpoch}-$rand';
  }

  PendingOp add(String type, Map<String, dynamic> body, {String? meterId}) {
    final op = PendingOp(
      opId: newOpId(),
      type: type,
      body: body,
      meterId: meterId,
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
    ops.add(op);
    return op;
  }

  bool get isEmpty => ops.isEmpty;
  bool get isNotEmpty => ops.isNotEmpty;
  int get length => ops.length;

  /// يرسل العمليات بالترتيب. يتوقف عند انقطاع الشبكة أو خطأ السيرفر
  /// (تبقى العمليات لإعادة المحاولة بنفس الرقم)، ويحذف ما نُفّذ أو رُفض.
  Future<FlushReport> flush(DawadiyaApiClient api) async {
    final outcomes = <OpOutcome>[];
    while (ops.isNotEmpty) {
      final op = ops.first;
      op.attempts++;
      final res = await api.command(op.type, op.body, opId: op.opId);
      if (res.isNetworkError || res.isServerError) {
        op.lastError = res.error;
        return FlushReport(outcomes, stoppedOffline: true);
      }
      if (res.isAuthError) {
        op.lastError = res.error;
        return FlushReport(outcomes, needsLogin: true);
      }
      ops.removeAt(0);
      outcomes.add(OpOutcome(op, res.ok ? OpResult.done : OpResult.rejected, res));
    }
    return FlushReport(outcomes);
  }

  List<Map<String, dynamic>> toJson() => ops.map((e) => e.toJson()).toList();

  factory SyncOutbox.fromJson(Object? j) => SyncOutbox(j is List
      ? j.map((e) => PendingOp.fromJson(Map<String, dynamic>.from(e as Map))).toList()
      : []);
}

class ServerMerge {
  // حقول تخص الجهاز نفسه ولا تأتي من السيرفر
  static const localMeterKeys = {'avatarImagePath'};

  // حقول غير مالية يرسلها التطبيق للسيرفر عند تعديلها
  static const adminMeterKeys = {
    'clientName', 'meterUsername', 'phone', 'email', 'invoiceNote',
    'monthNotes', 'notifications', 'avatarPreset', 'monthAlerts',
    'accountNumber', 'zoneName', 'squareName', 'collectorName',
    'collectorPhone', 'disconnectionWarning', 'physicalDeviceSerial',
    'receiptSerial',
  };
  static const clientMeterKeys = {'phone', 'email', 'avatarPreset', 'notifications'};

  static const adminSettingKeys = {
    'invoicePhonesHistory', 'debtAlertEnabled', 'debtAlertText',
    'debtAlertThreshold', 'kuraimiAccount', 'jaibWalletAccount',
    'customPaymentAccount', 'supportConfig',
  };
  static const ownerSettingKeys = {
    'adminDisplayName', 'adminEmail', 'adminPhone', 'adminTwoFactorEnabled',
    'adminTwoFactorPin',
  };

  // لا يكتب السيرفر فوقها أبداً (أسرار أو بيانات خاصة بهذا الجهاز)
  static const localStoreKeys = {
    'adminPassword', 'adminTwoFactorPin', 'accountLocks', 'securityLock',
    'meters', 'logs', 'adminAvatarPath', 'lastBackupAt', 'approvalRequests',
    'adminSessions', 'securityEvents', 'depositSubmissions',
  };

  /// يضع نسخة السيرفر من العداد مكان المحلية (مع الحفاظ على حقول الجهاز)
  static MeterRecord applyMeterDoc(List<MeterRecord> meters, Map<String, dynamic> doc) {
    final i = meters.indexWhere((m) => m.id == doc['id']);
    final merged = Map<String, dynamic>.from(doc);
    if (i >= 0) {
      final local = meters[i].toJson();
      for (final k in localMeterKeys) {
        merged[k] = local[k];
      }
      merged['password'] = local['password'];
    }
    merged.putIfAbsent('password', () => '');
    final m = MeterRecord.fromJson(merged);
    if (i >= 0) {
      meters[i] = m;
    } else {
      meters.add(m);
    }
    return m;
  }

  /// يدمج إعدادات السيرفر في المتجر المحلي ويرجع متجراً جديداً
  static DawadiyaStore applySettings(DawadiyaStore store, Map<String, dynamic> settings) {
    final json = store.toJson();
    final localStaff = {for (final s in store.staffAccounts) s.username: s.password};
    final localAdmins = {for (final a in store.adminAccounts) a.id: a.password};
    // رمز التحقق المحفوظ في الجوال (للدخول بدون نت): السيرفر ما يرسله
    final localPins = {for (final a in store.adminAccounts) a.id: a.pin};
    for (final e in settings.entries) {
      if (localStoreKeys.contains(e.key)) continue;
      json[e.key] = e.value;
    }
    final out = DawadiyaStore.fromJson(json);
    for (final s in out.staffAccounts) {
      if (s.password.isEmpty) s.password = localStaff[s.username] ?? '';
    }
    for (final a in out.adminAccounts) {
      if (a.password.isEmpty) a.password = localAdmins[a.id] ?? '';
      if (a.pin.isEmpty) a.pin = localPins[a.id] ?? '';
    }
    return out;
  }

  static String _canon(Object? v) => jsonEncode(v);

  /// الحقول المسموحة التي تغيّرت عن آخر نسخة من السيرفر
  static Map<String, dynamic> changedFields(
      Map<String, dynamic> serverDoc, Map<String, dynamic> localDoc, Set<String> keys) {
    final out = <String, dynamic>{};
    for (final k in keys) {
      if (!localDoc.containsKey(k)) continue;
      if (_canon(serverDoc[k]) != _canon(localDoc[k])) out[k] = localDoc[k];
    }
    return out;
  }
}
