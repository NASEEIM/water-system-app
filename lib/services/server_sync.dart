// ربط التطبيق بالسيرفر.
//
// كيف يشتغل:
// - العمليات المالية (قراءة، سداد، رسوم، تبديل عداد، أرشفة، شحن محفظة...)
//   تُنفَّذ على الجوال فوراً، ثم تُرسل للسيرفر كعملية برقم فريد. السيرفر
//   يعيد حسابها بنفس النواة، ونسخته هي المعتمدة وتُستبدل بها النسخة المحلية.
// - التعديلات غير المالية (اسم، جوال، منطقة، إعدادات، موظفين...) تُكتشف
//   تلقائياً بعد كل حفظ وتُرسل كتعديل مسموح فقط.
// - بدون إنترنت: العمليات تنتظر في طابور محفوظ، وتُرسل لما يرجع الاتصال
//   بدون أن تتكرر.
// - كل 30 ثانية يجلب التطبيق ما تغيّر من السيرفر (من الأجهزة الثانية).

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:package_info_plus/package_info_plus.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dawadiya_core/api_client.dart';
import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/net_client.dart';
import 'device_identity.dart';
import 'push_service.dart';
import 'secure_store.dart';

const String kDefaultServerUrl = 'https://app.aldawadiya.org';

/// الرابط السابق (نفس السيرفر ونفس البيانات): ينتقل للدومين الجديد بدون ما تنقطع الجلسة
const String kRunbotsServerUrl = 'https://dawadiya.runbots.online';

/// السيرفر القديم (Render): الجوالات المربوطة فيه تنتقل للجديد تلقائياً
const String kOldServerUrl = 'https://dawadiya-api.onrender.com';

class ServerSync {
  ServerSync({
    required this.getStore,
    required this.setStore,
    required this.persistStore,
    required this.onChanged,
    required this.notify,
  });

  final DawadiyaStore Function() getStore;
  final void Function(DawadiyaStore) setStore;
  final Future<void> Function() persistStore;
  final void Function() onChanged;

  /// الجلسة انتهت من السيرفر (انقفلت من جوال ثاني أو انتهت مدتها)
  void Function()? onSessionEnded;
  bool _endedReported = false;

  void _reportEnded() {
    if (_endedReported || !loggedIn) return;
    _endedReported = true;
    onSessionEnded?.call();
  }
  final void Function(String message, {bool isError}) notify;

  static const _configKey = 'dawadiya_server_sync_v1';
  static const _snapshotKey = 'dawadiya_server_snapshot_v1';

  // الجوال الجديد مربوط بالسيرفر تلقائياً، والمالك بس يقدر يوقفه
  bool enabled = true;
  String baseUrl = kDefaultServerUrl;
  String role = ''; // owner | admin | staff | client
  // من رد الدخول: كلمة ضعيفة لازم تتغير، أو رمز التحقق ما انحط
  bool mustChangePassword = false;
  bool mustSetPin = false;
  String username = '';
  String? clientMeterId;
  int meterRev = 0;
  String lastSyncAt = '';
  String lastError = '';
  // نفترض الاتصال لين يفشل أول طلب (ما يطلع شريط «بدون نت» لحظة فتح التطبيق)
  bool online = true;

  /// آخر مرة وصل فيها الجوال للسيرفر: منها تنحسب مهلة العمل بدون نت
  DateTime? lastOnlineAt;

  /// أكبر وقت شافه التطبيق في ساعة الجوال: لو الساعة رجعت لورا (تلاعب لتطويل
  /// المهلة)، المهلة تنتهي على طول
  DateTime? maxSeenAt;

  /// محاولات دخول خاطئة وهو بدون نت (ما تنمسح بتغيير الساعة): 10 = لازم نت
  int offlineFailures = 0;
  static const maxOfflineFailures = 10;

  /// الساعة رجعت لورا عن آخر وقت شفناه (بسماح 10 دقايق)
  bool get clockRolledBack {
    final now = DateTime.now();
    const slack = Duration(minutes: 10);
    final seen = maxSeenAt;
    final online = lastOnlineAt;
    if (seen != null && now.isBefore(seen.subtract(slack))) return true;
    if (online != null && now.isBefore(online.subtract(slack))) return true;
    return false;
  }

  void _touchClock() {
    final now = DateTime.now();
    if (!clockRolledBack && (maxSeenAt == null || now.isAfter(maxSeenAt!))) maxSeenAt = now;
  }

  /// محاولة دخول خاطئة بدون نت
  Future<void> noteOfflineFailure() async {
    offlineFailures++;
    await _saveConfig();
  }

  /// تنبيهات مجدولة جاية (للتذكير المحلي)
  List<({String title, String kind, DateTime startsAt})> upcoming = [];

  /// بعد كل مزامنة ناجحة (لجدولة التذكيرات)
  void Function()? afterPull;

  /// مهلة العمل بدون نت من آخر اتصال، حسب الحساب
  static Duration offlineWindowFor(String role) => switch (role) {
        'staff' => const Duration(days: 3),
        'client' => const Duration(days: 30),
        _ => const Duration(hours: 24),
      };

  /// الوقت الباقي للعمل بدون نت (null = ما دخل من قبل على هذا الجوال)
  Duration? get offlineLeft {
    final at = lastOnlineAt;
    if (at == null || role.isEmpty) return null;
    // تلاعب بالساعة أو محاولات خاطئة كثيرة: المهلة انتهت
    if (clockRolledBack || offlineFailures >= maxOfflineFailures) return const Duration(seconds: -1);
    _touchClock();
    return at.add(offlineWindowFor(role)).difference(DateTime.now());
  }

  /// الدخول بدون نت مسموح بس لنفس الحساب اللي دخل آخر مرة على هذا الجوال
  /// بالنت، وقبل ما تخلص مهلته. (الدخول المحلي القديم انشال)
  bool canEnterOffline({required String type, required String username}) {
    if (!enabled) return true;
    final sameRole = switch (type) {
      'client' => role == 'client',
      'staff' => role == 'staff',
      _ => role == 'owner' || role == 'admin',
    };
    if (!sameRole || api.token == null) return false;
    if (this.username.trim().toLowerCase() != username.trim().toLowerCase()) return false;
    final left = offlineLeft;
    return left != null && !left.isNegative;
  }

  void _markOnline() {
    online = true;
    lastOnlineAt = DateTime.now();
    maxSeenAt = lastOnlineAt;
  }

  late DawadiyaApiClient api = DawadiyaApiClient(baseUrl, client: appHttpClient());
  SyncOutbox outbox = SyncOutbox();

  // آخر نسخة معروفة من السيرفر للحقول غير المالية (لاكتشاف التعديلات)
  Map<String, Map<String, dynamic>> _meterSnap = {};
  Map<String, dynamic> _settingsSnap = {};
  Map<String, Map<String, dynamic>> _staffSnap = {};
  Map<String, Map<String, dynamic>> _adminSnap = {};
  Map<String, Map<String, dynamic>> _expenseSnap = {};
  // صور الصيانة: مسار الصورة على هذا الجوال ← رقمها في السيرفر
  Map<String, String> imageIds = {};
  // تنبيهات العملاء، واللي شافها هذا الجوال
  List<Announcement> announcements = [];
  // طلبات الموافقة اللي عرفناها (عشان ننبه المالك بالجديد بس)
  Set<String>? _knownApprovals;
  // البلاغات (للإدارة: كل البلاغات، للعميل: بلاغاته)
  List<Map<String, dynamic>> reports = [];
  Set<String>? _knownReports;
  int get newReportsCount => reports.where((r) => r['status'] == 'new').length;
  Set<String> seenAnnouncements = {};
  // رموز توثيق الجوال للمالك والمسؤولين (اسم المستخدم بالحروف الصغيرة ← الرمز):
  // جوال دخل مرة برمز التحقق ما ينطلب منه الرمز كل مرة
  Map<String, String> trustTokens = {};
  bool hasTrust(String user) => trustTokens.containsKey(user.trim().toLowerCase());
  Future<void> forgetTrust(String user) async {
    if (trustTokens.remove(user.trim().toLowerCase()) != null) await _saveConfig();
  }

  /// مفتاح توثيق الجوال: المسؤول باسمه (مثل قبل)، والعميل والمحصّل بنوعهم
  static String _trustKey(String type, String username, String meterNumber) =>
      type == 'admin'
          ? username.trim().toLowerCase()
          : '$type:${(type == 'client' ? meterNumber : username).trim().toLowerCase()}';

  /// يحفظ توثيق الجوال لحساب الجلسة الحالية (بعد ما يحط رمز التحقق)
  Future<void> saveTrustForSession(Object? token) => saveTrust(
      role == 'client' || role == 'staff' ? '$role:$username' : username, token);

  Future<void> saveTrust(String user, Object? token) async {
    final t = (token ?? '').toString();
    if (t.isEmpty) return;
    trustTokens[user.trim().toLowerCase()] = t;
    await _saveConfig();
  }

  Timer? _timer;
  bool _flushing = false;
  bool _pulling = false;

  bool get loggedIn => enabled && api.token != null && role.isNotEmpty;
  bool get isAdminRole => role == 'owner' || role == 'admin';
  int get pending => outbox.length;

  // --------------------------------------------------------------- config

  Future<void> load() async {
    try {
      final raw = await SecureDataStore.read(_configKey);
      if (raw != null && raw.isNotEmpty) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        enabled = j['enabled'] != false;
        baseUrl = (j['baseUrl'] ?? kDefaultServerUrl).toString();
        role = (j['role'] ?? '').toString();
        username = (j['username'] ?? '').toString();
        clientMeterId = j['clientMeterId'] as String?;
        meterRev = (j['meterRev'] as num?)?.toInt() ?? 0;
        lastSyncAt = (j['lastSyncAt'] ?? '').toString();
        lastOnlineAt = DateTime.tryParse((j['lastOnlineAt'] ?? '').toString());
        maxSeenAt = DateTime.tryParse((j['maxSeenAt'] ?? '').toString());
        offlineFailures = (j['offlineFailures'] as num?)?.toInt() ?? 0;
        if (j['upcoming'] is List) {
          upcoming = [
            for (final e in j['upcoming'] as List)
              if (e is Map && DateTime.tryParse('${e['startsAt']}') != null)
                (
                  title: '${e['title']}',
                  kind: '${e['kind']}',
                  startsAt: DateTime.parse('${e['startsAt']}'),
                )
          ];
        }
        outbox = SyncOutbox.fromJson(j['outbox']);
        if (j['seenAnnouncements'] is List) {
          seenAnnouncements = {
            for (final e in j['seenAnnouncements'] as List) e.toString()
          };
        }
        if (j['trustTokens'] is Map) {
          trustTokens = (j['trustTokens'] as Map)
              .map((k, v) => MapEntry(k.toString(), v.toString()));
        }
        if (j['imageIds'] is Map) {
          imageIds = (j['imageIds'] as Map)
              .map((k, v) => MapEntry(k.toString(), v.toString()));
        }
        api = DawadiyaApiClient(baseUrl, token: j['token'] as String?, client: appHttpClient());
      }
      final snap = await SecureDataStore.read(_snapshotKey);
      if (snap != null && snap.isNotEmpty) {
        final s = jsonDecode(snap) as Map<String, dynamic>;
        Map<String, Map<String, dynamic>> m(Object? v) => (v is Map)
            ? v.map((k, e) => MapEntry(k.toString(), Map<String, dynamic>.from(e as Map)))
            : {};
        _meterSnap = m(s['meters']);
        _staffSnap = m(s['staff']);
        _adminSnap = m(s['admins']);
        _expenseSnap = m(s['expenses']);
        _settingsSnap = Map<String, dynamic>.from((s['settings'] as Map?) ?? {});
      }
    } catch (_) {
      // إعدادات تالفة: نبدأ من جديد مربوطين بالسيرفر الأساسي
      enabled = true;
      baseUrl = kDefaultServerUrl;
    }
    // نسخة الكمبيوتر: نفس السيرفر اللي فتح الصفحة (لو انفتحت من دومين ثاني يشتغل برضو)
    if (kIsWeb) {
      final origin = Uri.base.origin;
      if (origin.startsWith('https://') && origin != baseUrl.replaceAll(RegExp(r'/+$'), '')) {
        baseUrl = origin;
        api = DawadiyaApiClient(baseUrl, token: api.token, client: appHttpClient());
      }
    }
    // الانتقال لدومين المشروع: نفس السيرفر ونفس البيانات، فالجلسة تبقى
    if (baseUrl.replaceAll(RegExp(r'/+$'), '') == kRunbotsServerUrl) {
      baseUrl = kDefaultServerUrl;
      api = DawadiyaApiClient(baseUrl, token: api.token, client: appHttpClient());
      await _saveConfig();
    }
    // الانتقال من Render للسيرفر الجديد: نفس البيانات، بس الجلسة تبدأ من جديد
    if (baseUrl.replaceAll(RegExp(r'/+$'), '') == kOldServerUrl) {
      baseUrl = kDefaultServerUrl;
      api = DawadiyaApiClient(baseUrl, client: appHttpClient());
      meterRev = 0;
      _meterSnap = {};
      await _saveConfig();
    }
    if (loggedIn) _startTimer();
  }

  Future<void> _saveConfig() async {
    await SecureDataStore.write(
      _configKey,
      jsonEncode({
        'enabled': enabled,
        'baseUrl': baseUrl,
        'token': api.token,
        'role': role,
        'username': username,
        'clientMeterId': clientMeterId,
        'meterRev': meterRev,
        'lastSyncAt': lastSyncAt,
        'lastOnlineAt': lastOnlineAt?.toIso8601String(),
        'maxSeenAt': maxSeenAt?.toIso8601String(),
        'offlineFailures': offlineFailures,
        'upcoming': [
          for (final u in upcoming)
            {'title': u.title, 'kind': u.kind, 'startsAt': u.startsAt.toIso8601String()}
        ],
        'outbox': outbox.toJson(),
        'imageIds': imageIds,
        'trustTokens': trustTokens,
        'seenAnnouncements': seenAnnouncements.toList(),
      }),
    );
  }

  Future<void> _saveSnapshots() async {
    await SecureDataStore.write(
      _snapshotKey,
      jsonEncode({
        'meters': _meterSnap,
        'staff': _staffSnap,
        'admins': _adminSnap,
        'expenses': _expenseSnap,
        'settings': _settingsSnap,
      }),
    );
  }

  Future<void> configure({required bool enable, required String url}) async {
    final clean = url.trim().isEmpty ? kDefaultServerUrl : url.trim();
    if (clean != baseUrl) {
      baseUrl = clean;
      api = DawadiyaApiClient(baseUrl, client: appHttpClient());
      meterRev = 0;
      _meterSnap = {};
    }
    enabled = enable;
    if (!enable) {
      _timer?.cancel();
      _stopWatch();
    }
    await _saveConfig();
  }

  Future<bool> testConnection() async {
    online = await api.health();
    return online;
  }

  // ---------------------------------------------------------------- login

  /// يرجع null عند النجاح، أو رسالة الخطأ. offline=true لما ما فيه اتصال.
  static String? _ver;
  static Future<String> _appVersion() async {
    if (_ver != null) return _ver!;
    try {
      _ver = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      _ver = '';
    }
    return _ver!;
  }

  /// السحب اللي بدأ بالخلفية بعد الدخول (لو البيانات المحفوظة طلعت قديمة ننتظره)
  Future<void>? _loginPull;

  /// سبب فشل الاتصال التقني (يطلع تحت رسالة «ما فيه اتصال» عشان نعرف المشكلة)
  String lastNetError = '';

  bool get hasLoginPull => _loginPull != null;

  /// يرجّع السحب الجاري بعد الدخول مرة وحدة (ويفرّغه)
  Future<void>? takeLoginPull() {
    final p = _loginPull;
    _loginPull = null;
    return p;
  }

  Future<({String? error, bool offline})> login({
    required String type,
    required String password,
    String username = '',
    String pin = '',
    String meterNumber = '',
    String clientName = '',
  }) async {
    final r = await api.login(
      type: type,
      password: password,
      username: username,
      pin: pin,
      meterNumber: meterNumber,
      clientName: clientName,
      deviceId: await DeviceIdentity.id(),
      deviceLabel: await DeviceIdentity.label(),
      trustToken: trustTokens[_trustKey(type, username, meterNumber)] ?? '',
      appVersion: await _appVersion(),
    );
    if (r.isNetworkError) {
      online = false;
      lastNetError = '${r.body['detail'] ?? ''}';
      return (error: r.error, offline: true);
    }
    if (!r.ok) return (error: r.error, offline: false);
    if (r.body['trustToken'] != null) {
      trustTokens[_trustKey(type, username, meterNumber)] = r.body['trustToken'].toString();
    }
    final newRole = (r.body['role'] ?? '').toString();
    mustChangePassword = r.body['mustChangePassword'] == true;
    mustSetPin = r.body['mustSetPin'] == true;
    final newMeter = r.body['meterId'] as String?;
    final switched = newRole != role || newMeter != clientMeterId;
    // نفس الحساب وبياناته محفوظة على الجهاز: نفتح على طول والتحديث يكمل بالخلفية
    final fast = !switched && getStore().meters.isNotEmpty;
    role = newRole;
    this.username = type == 'client' ? meterNumber : username;
    clientMeterId = newMeter;
    _markOnline();
    offlineFailures = 0;
    _endedReported = false;
    if (switched) {
      meterRev = 0;
      _meterSnap = {};
    }
    await _saveConfig();
    if (fast) {
      late final Future<void> bg;
      bg = pull(full: true).catchError((Object _) {}).whenComplete(() {
        if (identical(_loginPull, bg)) _loginPull = null;
      });
      _loginPull = bg;
    } else {
      _loginPull = null;
      await pull(full: true);
    }
    _startTimer();
    return (error: null, offline: false);
  }

  Future<void> logout() async {
    if (!enabled) return;
    await flush();
    if (outbox.isNotEmpty) {
      // نحتفظ بالجلسة حتى تُرسل العمليات المعلّقة عند عودة الاتصال
      notify('فيه ${outbox.length} عملية لم تُرسل للسيرفر بعد، بتُرسل تلقائياً لما يرجع الاتصال.',
          isError: true);
      return;
    }
    _timer?.cancel();
    _stopWatch();
    _changeToken = '';
    if (api.token != null) {
      await PushService.unregister(api);
      await api.logout();
    }
    role = '';
    clientMeterId = null;
    await _saveConfig();
  }

  void _startTimer() {
    _timer?.cancel();
    // احتياط فقط: التحديث الفوري يجي من _watchLoop
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => pull());
    _startWatch();
  }

  // ------------------------------------------------------------- instant

  bool _watching = false;
  String _changeToken = '';

  /// يفتح اتصال ينتظر أي تغيير في السيرفر، وأول ما يصير يجيب البيانات
  void _startWatch() {
    if (_watching) return;
    _watching = true;
    _watchLoop();
  }

  void _stopWatch() => _watching = false;

  Future<void> _watchLoop() async {
    while (_watching && enabled && loggedIn) {
      final r = await api.changes(since: _changeToken);
      if (!_watching) break;
      if (r.ok) {
        final first = _changeToken.isEmpty;
        _changeToken = (r.body['token'] ?? '').toString();
        if (r.body['changed'] == true && !first) await pull();
      } else if (r.isAuthError) {
        _reportEnded();
        break;
      } else {
        await Future<void>.delayed(const Duration(seconds: 5));
      }
    }
    _watching = false;
  }

  /// عملية حساسة تحتاج نت الحين (ما تنحفظ في الطابور)، ترجع رسالة الخطأ أو null
  Future<String?> sendNow(String type, Map<String, dynamic> body) async =>
      (await sendNowResult(type, body)).error;

  /// مثل [sendNow] بس يرجع رد السيرفر كامل عند النجاح
  Future<({String? error, Map<String, dynamic> body})> sendNowResult(
      String type, Map<String, dynamic> body) async {
    if (!loggedIn) return (error: 'سجّل الدخول للسيرفر أول.', body: const <String, dynamic>{});
    await flush();
    final r = await api.command(type, body,
        opId: 'now-${DateTime.now().microsecondsSinceEpoch}');
    if (r.isNetworkError) {
      return (error: 'ما فيه اتصال بالسيرفر. جرّب لما يرجع النت.', body: const <String, dynamic>{});
    }
    if (!r.ok) return (error: r.error, body: const <String, dynamic>{});
    // عداد رجع في الرد: نحدّثه على الجوال على طول
    final meter = r.body['meter'];
    if (meter is Map && meter['doc'] is Map) {
      _applyMeter(getStore(), Map<String, dynamic>.from(meter['doc'] as Map));
      await persistStore();
      await _saveSnapshots();
      onChanged();
    }
    return (error: null, body: r.body);
  }

  /// تنبيهات شغّالة تخص هذا المستخدم ولسا ما شافها
  List<Announcement> unseenAnnouncements() {
    final now = DateTime.now().toUtc();
    return [
      for (final a in announcements)
        if (a.isActiveAt(now) && !seenAnnouncements.contains(a.id)) a
    ];
  }

  Future<void> markAnnouncementSeen(String id) async {
    seenAnnouncements.add(id);
    // نخلي القائمة صغيرة
    if (seenAnnouncements.length > 300) {
      seenAnnouncements = seenAnnouncements.skip(seenAnnouncements.length - 300).toSet();
    }
    await _saveConfig();
  }

  /// لما يرجع المستخدم للتطبيق: تحديث فوري
  void resume() {
    if (!enabled || !loggedIn) return;
    pull();
    _startWatch();
  }

  void dispose() {
    _timer?.cancel();
    _stopWatch();
  }

  // ---------------------------------------------------------------- push

  /// يضيف عملية للطابور ويرسلها فوراً إن أمكن
  void send(String type, Map<String, dynamic> body, {String? meterId}) {
    if (!loggedIn) return;
    outbox.add(type, body, meterId: meterId);
    _saveConfig();
    scheduleMicrotask(flush);
  }

  Future<void> flush() async {
    if (!loggedIn || _flushing || outbox.isEmpty) return;
    _flushing = true;
    try {
      final rep = await outbox.flush(api);
      var store = getStore();
      for (final o in rep.outcomes) {
        if (o.result == OpResult.done) {
          final meter = o.response.body['meter'];
          if (meter is Map && meter['doc'] is Map) {
            _applyMeter(store, Map<String, dynamic>.from(meter['doc'] as Map));
          }
        } else {
          notify('السيرفر رفض عملية (${_label(o.op.type)}): ${o.response.error}',
              isError: true);
          if (o.op.meterId != null) await _refetchMeter(store, o.op.meterId!);
        }
      }
      online = !rep.stoppedOffline;
      if (rep.needsLogin) {
        notify('انتهت جلسة السيرفر. سجّل الخروج وادخل من جديد لإكمال المزامنة.',
            isError: true);
      }
      lastError = rep.stoppedOffline ? 'بانتظار الاتصال (${outbox.length} عملية)' : '';
      if (rep.outcomes.isNotEmpty) {
        await persistStore();
        await _saveSnapshots();
        onChanged();
      }
      await _saveConfig();
    } finally {
      _flushing = false;
    }
  }

  Future<void> _refetchMeter(DawadiyaStore store, String id) async {
    final r = await api.meter(id);
    if (r.ok && r.body['meter'] is Map) {
      _applyMeter(store, Map<String, dynamic>.from(r.body['meter'] as Map));
    } else if (r.status == 404) {
      // عداد أُنشئ هنا ورفضه السيرفر: نحذفه حتى لا يختلف الجهاز عن السيرفر
      store.meters.removeWhere((m) => m.id == id);
      _meterSnap.remove(id);
    }
  }

  static String _label(String type) => const {
        'record_reading': 'تسجيل قراءة',
        'pay': 'سداد',
        'collect_cash': 'استلام مبلغ',
        'email_send_code': 'إرسال كود البريد',
        'email_verify': 'تأكيد البريد',
        'email_remove': 'حذف البريد',
        'mark_skipped': 'عداد ما انقرأ',
        'hand_over_cash': 'استلام من المحصّل',
        'cancel_cash': 'إلغاء مبلغ محصّل',
        'create_meter': 'إضافة عداد',
        'set_month_fees': 'رسوم شهر',
        'replace_meter': 'تبديل عداد',
        'archive_meter': 'أرشفة',
        'restore_meter': 'استعادة',
        'cancel_month_payments': 'إلغاء سداد',
        'set_unit_price': 'سعر الوحدة',
        'patch_meter': 'تعديل بيانات عداد',
        'patch_settings': 'إعدادات المشروع',
        'save_staff': 'حفظ موظف',
        'delete_staff': 'حذف موظف',
        'save_admin': 'حفظ مسؤول',
        'submit_deposit': 'طلب شحن',
        'confirm_deposit': 'اعتماد شحن',
        'reject_deposit': 'رفض شحن',
        'change_password': 'تغيير كلمة المرور',
        'request_approval': 'طلب موافقة المالك',
        'decide_approval': 'قرار المالك',
        'save_announcement': 'تنبيه العملاء',
        'end_announcement': 'إنهاء تنبيه',
        'upload_expense_image': 'صورة صيانة',
        'save_expense': 'مصروف صيانة',
        'delete_expense': 'حذف مصروف صيانة',
      }[type] ??
      type;

  /// بعد كل حفظ محلي: يكتشف التعديلات غير المالية ويرسلها
  void afterLocalSave() {
    if (!loggedIn || role == 'staff') return;
    final store = getStore();
    var queued = false;

    final keys = role == 'client' ? ServerMerge.clientMeterKeys : ServerMerge.adminMeterKeys;
    for (final m in store.meters) {
      final snap = _meterSnap[m.id];
      if (snap == null) continue; // عداد جديد: يُرسل بعملية الإضافة
      if (role == 'client' && m.id != clientMeterId) continue;
      final diff = ServerMerge.changedFields(snap, m.toJson(), keys);
      if (diff.isEmpty) continue;
      outbox.add('patch_meter', {'meterId': m.id, 'fields': diff}, meterId: m.id);
      snap.addAll(jsonDecode(jsonEncode(diff)) as Map<String, dynamic>);
      queued = true;
    }

    if (isAdminRole) {
      final sj = store.toJson();
      final skeys = {
        ...ServerMerge.adminSettingKeys,
        if (role == 'owner') ...ServerMerge.ownerSettingKeys,
      };
      final sdiff = ServerMerge.changedFields(_settingsSnap, sj, skeys)
        ..removeWhere((k, v) =>
            k == 'adminTwoFactorPin' && (v ?? '').toString().isEmpty);
      if (sdiff.isNotEmpty) {
        outbox.add('patch_settings', {'fields': sdiff});
        _settingsSnap.addAll(sdiff);
        queued = true;
      }

      final staffNow = {for (final s in store.staffAccounts) s.username: s.toJson()};
      for (final e in staffNow.entries) {
        // المُقال ما يتعدّل (الإقالة والإرجاع بأوامرها)
        if ('${e.value['dismissedAt'] ?? ''}'.isNotEmpty ||
            '${_staffSnap[e.key]?['dismissedAt'] ?? ''}'.isNotEmpty) {
          continue;
        }
        if (jsonEncode(_staffSnap[e.key]) != jsonEncode(e.value)) {
          outbox.add('save_staff', {'staff': _accountBody(e.value, _staffSnap[e.key])});
          queued = true;
        }
      }
      if (role == 'owner') {
        for (final gone in _staffSnap.keys.where((k) => !staffNow.containsKey(k)).toList()) {
          outbox.add('delete_staff', {'username': gone});
          queued = true;
        }
      }
      _staffSnap = staffNow;

      final adminsNow = {for (final a in store.adminAccounts) a.id: a.toJson()};
      for (final e in adminsNow.entries) {
        if ('${e.value['dismissedAt'] ?? ''}'.isNotEmpty ||
            '${_adminSnap[e.key]?['dismissedAt'] ?? ''}'.isNotEmpty) {
          continue;
        }
        if (jsonEncode(_adminSnap[e.key]) != jsonEncode(e.value)) {
          if (role == 'owner' || e.value['username'] == username) {
            outbox.add('save_admin', {'admin': _accountBody(e.value, _adminSnap[e.key])});
            queued = true;
          }
        }
      }
      _adminSnap = adminsNow;

      // مصروفات الصيانة: كل مصروف يُرسل لحاله حتى ما يمسح جوال مصروفات جوال ثاني
      final expNow = {for (final e in store.maintenanceExpenses) e.id: e.toJson()};
      for (final e in expNow.entries) {
        if (jsonEncode(_expenseSnap[e.key]) != jsonEncode(e.value) ||
            _hasUnsentImages(e.value)) {
          final uploads = <Map<String, dynamic>>[];
          outbox.add('save_expense', {'expense': _expenseForServer(e.value, uploads)});
          // الصور بعد المصروف (السيرفر يربطها فيه)
          for (final u in uploads) {
            outbox.add('upload_expense_image', u);
          }
          queued = true;
        }
      }
      for (final gone in _expenseSnap.keys.where((k) => !expNow.containsKey(k)).toList()) {
        outbox.add('delete_expense', {'id': gone});
        queued = true;
      }
      _expenseSnap = expNow;
    }

    if (queued) {
      _saveConfig();
      _saveSnapshots();
      scheduleMicrotask(flush);
    }
  }

  /// نسخة المصروف للسيرفر: مسارات الصور على الجوال تصير أرقام صور في السيرفر،
  /// والصور الجديدة تنضاف لطابور الرفع.
  Map<String, dynamic> _expenseForServer(
      Map<String, dynamic> json, List<Map<String, dynamic>> uploads) {
    final out = Map<String, dynamic>.from(json);
    final expenseId = (json['id'] ?? '').toString();
    for (final key in ['replacedPartsImages', 'maintenanceInvoiceImages']) {
      final list = (json[key] as List?) ?? const [];
      out[key] = list
          .map((raw) => _imageRef(raw.toString(), expenseId, uploads))
          .whereType<String>()
          .toList();
    }
    return out;
  }

  /// صور قديمة على هذا الجوال ما انرفعت للسيرفر بعد
  bool _hasUnsentImages(Map<String, dynamic> json) {
    for (final key in ['replacedPartsImages', 'maintenanceInvoiceImages']) {
      for (final raw in (json[key] as List?) ?? const []) {
        final p = raw.toString();
        if (p.startsWith('srv:') || imageIds.containsKey(p)) continue;
        try {
          if (File(p).existsSync()) return true;
        } catch (_) {}
      }
    }
    return false;
  }

  String? _imageRef(String path, String expenseId, List<Map<String, dynamic>> uploads) {
    if (path.startsWith('srv:')) return path;
    final known = imageIds[path];
    if (known == '-') return null; // كبيرة: تبقى على هذا الجوال
    if (known != null) return 'srv:$known';
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      final bytes = f.readAsBytesSync();
      if (bytes.length > 850 * 1024) {
        imageIds[path] = '-';
        notify('صورة صيانة كبيرة جداً، ما انرفعت للسيرفر (تبقى على هذا الجوال).',
            isError: true);
        return null;
      }
      final id = 'IMG${DateTime.now().microsecondsSinceEpoch}${uploads.length}';
      imageIds[path] = id;
      uploads.add({'id': id, 'expenseId': expenseId, 'imageBase64': base64Encode(bytes)});
      return 'srv:$id';
    } catch (_) {
      return null;
    }
  }

  /// صور الصيانة من السيرفر: تنزل مرة وحدة وتنحفظ على الجوال
  Future<void> _resolveExpenseImages(DawadiyaStore store) async {
    final byId = {for (final e in imageIds.entries) e.value: e.key};
    Directory? dir;
    Future<String> resolve(String p) async {
      if (!p.startsWith('srv:')) return p;
      final id = p.substring(4);
      final local = byId[id];
      if (local != null && File(local).existsSync()) return local;
      try {
        dir ??= Directory('${(await getApplicationDocumentsDirectory()).path}/expense_images');
        if (!dir!.existsSync()) dir!.createSync(recursive: true);
        final f = File('${dir!.path}/$id.jpg');
        if (!f.existsSync()) {
          final bytes = await api.expenseImage(id);
          if (bytes == null) return p;
          await f.writeAsBytes(bytes, flush: true);
        }
        imageIds[f.path] = id;
        return f.path;
      } catch (_) {
        return p;
      }
    }

    for (final e in store.maintenanceExpenses) {
      e.replacedPartsImages = [for (final p in e.replacedPartsImages) await resolve(p)];
      e.maintenanceInvoiceImages = [
        for (final p in e.maintenanceInvoiceImages) await resolve(p)
      ];
    }
  }

  /// كلمة المرور تُرسل فقط لو المالك/المسؤول حط كلمة جديدة (مؤقتة).
  /// غير كذا تُرسل فاضية حتى ما ترجع كلمة قديمة فوق كلمة غيّرها صاحبها،
  /// وتغيير الشخص لكلمته يروح بعملية change_password.
  Map<String, dynamic> _accountBody(
      Map<String, dynamic> now, Map<String, dynamic>? snap) {
    final out = Map<String, dynamic>.from(now)
      ..remove('passwordChanged')
      ..remove('dismissedAt')
      ..remove('dismissedBy');
    final self = (now['username'] ?? '').toString().toLowerCase() == username.toLowerCase();
    if (self || (snap != null && snap['password'] == now['password'])) {
      out['password'] = '';
    }
    return out;
  }

  // ---------------------------------------------------------------- pull

  /// يجلب ما تغيّر من السيرفر. full=true يجلب كل شي من البداية.
  Future<void> pull({bool full = false}) async {
    if (!loggedIn || _pulling) return;
    _pulling = true;
    try {
      await flush();
      var store = getStore();
      var changed = false;

      // كل الطلبات تنطلق مع بعض (رحلة وحدة للسيرفر بدل 6 ورا بعض)،
      // ونعالج الردود بنفس الترتيب القديم
      final stF = api.settings();
      final metersF = role == 'client' ? api.me() : api.meters(since: full ? 0 : meterRev);
      final depositsF = role != 'staff' ? api.deposits() : null;
      final approvalsF = isAdminRole ? api.approvals() : null;
      final reportsF = role != 'staff' ? api.reports() : null;
      final announcementsF = api.announcements();

      final st = await stF;
      if (st.isNetworkError) {
        final was = online;
        online = false;
        lastError = 'لا يوجد اتصال بالسيرفر';
        if (was) onChanged(); // يظهر شريط «بدون نت»
        return;
      }
      if (st.isAuthError) {
        // الجلسة انتهت: ما نمدد مهلة العمل بدون نت
        online = true;
      } else {
        _markOnline();
      }
      if (st.ok && st.body['settings'] is Map) {
        final settings = Map<String, dynamic>.from(st.body['settings'] as Map);
        final localExpenses = List<MaintenanceExpense>.from(store.maintenanceExpenses);
        store = ServerMerge.applySettings(store, settings);
        _keepPendingExpenses(store, localExpenses);
        if (isAdminRole) await _resolveExpenseImages(store);
        setStore(store);
        _takeSettingsSnapshot(store);
        changed = true;
      }

      if (role == 'client') {
        final me = await metersF;
        if (me.ok && me.body['meter'] is Map) {
          final doc = Map<String, dynamic>.from(me.body['meter'] as Map);
          // جوال العميل يحمل عداده فقط
          store.meters.removeWhere((m) => m.id != doc['id']);
          _applyMeter(store, doc);
          changed = true;
        }
      } else {
        final r = await metersF;
        if (r.ok) {
          final list = (r.body['meters'] as List?) ?? const [];
          if (full) {
            // السيرفر هو المرجع: نحذف ما ليس عليه (إلا عدادات تنتظر الإرسال)
            final serverIds = {
              for (final e in list)
                if ((e as Map)['removed'] != true) e['id']
            };
            final pendingIds = {for (final o in outbox.ops) o.meterId};
            store.meters.removeWhere(
                (m) => !serverIds.contains(m.id) && !pendingIds.contains(m.id));
          }
          for (final e in list) {
            final row = e as Map;
            if (row['removed'] == true) {
              // انحذف نهائياً، أو مؤرشف وهذا الحساب ما يشوف الأرشيف
              store.meters.removeWhere((m) => m.id == row['id']);
              _meterSnap.remove(row['id']);
              continue;
            }
            _applyMeter(store, Map<String, dynamic>.from(row['doc'] as Map));
          }
          meterRev = (r.body['rev'] as num?)?.toInt() ?? meterRev;
          changed = changed || list.isNotEmpty;
        } else if (r.isAuthError) {
          lastError = 'انتهت الجلسة';
          _reportEnded();
        }
      }

      if (depositsF != null) {
        final d = await depositsF;
        if (d.ok) {
          await _applyDeposits(store, (d.body['deposits'] as List?) ?? const []);
          changed = true;
        }
      }

      if (approvalsF != null) {
        final ap = await approvalsF;
        if (ap.ok) {
          final list = [
            for (final e in (ap.body['approvals'] as List?) ?? const [])
              Map<String, dynamic>.from(e as Map)
          ];
          // طلبات لسا في الطابور (ما وصلت السيرفر) تبقى ظاهرة
          for (final o in outbox.ops) {
            if (o.type == 'request_approval' &&
                !list.any((x) => x['id'] == o.body['id'])) {
              list.insert(0, {
                ...o.body,
                'status': 'pending',
                'requestedBy': 'أنت (بانتظار الإرسال)',
              });
            }
          }
          if (role == 'owner') {
            final pending = {for (final a in list) if (a['status'] == 'pending') a['id'] as String};
            final known = _knownApprovals;
            if (known != null) {
              for (final a in list) {
                if (a['status'] == 'pending' && !known.contains(a['id'])) {
                  notify('طلب موافقة جديد: ${a['title']} (${a['requestedBy']})');
                }
              }
            }
            _knownApprovals = {...?known, ...pending};
          }
          store.approvalRequests = list;
          changed = true;
        }
      }

      if (reportsF != null) {
        final rp = await reportsF;
        if (rp.ok) {
          reports = [
            for (final e in (rp.body['reports'] as List?) ?? const [])
              Map<String, dynamic>.from(e as Map)
          ];
          if (isAdminRole) {
            final known = _knownReports;
            if (known != null) {
              for (final r in reports) {
                if (r['status'] == 'new' && !known.contains(r['id'])) {
                  notify('بلاغ جديد: ${r['kindLabel']} — ${r['clientName']}');
                }
              }
            }
            _knownReports = {for (final r in reports) r['id'] as String};
          }
          changed = true;
        }
      }

      final an = await announcementsF;
      if (an.ok) {
        announcements = [
          for (final e in (an.body['announcements'] as List?) ?? const [])
            Announcement.fromJson(Map<String, dynamic>.from(e as Map))
        ];
        upcoming = [
          for (final e in (an.body['upcoming'] as List?) ?? const [])
            if (e is Map && DateTime.tryParse('${e['startsAt']}') != null)
              (
                title: '${e['title']}',
                kind: '${e['kind']}',
                startsAt: DateTime.parse('${e['startsAt']}').toLocal(),
              )
        ];
        changed = true;
      }

      lastSyncAt = formatFullTimestamp(DateTime.now());
      lastError = '';
      if (changed) {
        await persistStore();
        await _saveSnapshots();
        onChanged();
      }
      await _saveConfig();
      afterPull?.call();
      // إشعارات الجوال من السيرفر (للعميل): نسجّل الجوال مرة بعد الدخول
      if (role == 'client') {
        PushService.onForeground ??= () => pull();
        unawaited(PushService.register(api, 'client:$username'));
      }
    } catch (_) {
      lastError = 'تعذّرت المزامنة';
    } finally {
      _pulling = false;
    }
  }

  /// مصروفات لم تصل السيرفر بعد تبقى ظاهرة، وصور الجهاز تبقى له
  void _keepPendingExpenses(DawadiyaStore store, List<MaintenanceExpense> local) {
    final localById = {for (final e in local) e.id: e};
    for (final e in store.maintenanceExpenses) {
      final l = localById[e.id];
      if (l == null) continue;
      if (e.replacedPartsImages.isEmpty) e.replacedPartsImages = l.replacedPartsImages;
      if (e.maintenanceInvoiceImages.isEmpty) {
        e.maintenanceInvoiceImages = l.maintenanceInvoiceImages;
      }
    }
    for (final o in outbox.ops) {
      if (o.type == 'save_expense' && o.body['expense'] is Map) {
        final e = MaintenanceExpense.fromJson(
            Map<String, dynamic>.from(o.body['expense'] as Map));
        final i = store.maintenanceExpenses.indexWhere((x) => x.id == e.id);
        if (i >= 0) {
          store.maintenanceExpenses[i] = e;
        } else {
          store.maintenanceExpenses.insert(0, e);
        }
      } else if (o.type == 'delete_expense') {
        store.maintenanceExpenses.removeWhere((x) => x.id == o.body['id']);
      }
    }
  }

  void _applyMeter(DawadiyaStore store, Map<String, dynamic> doc) {
    final m = ServerMerge.applyMeterDoc(store.meters, doc);
    // نسخة عميقة: أي تعديل محلي على العداد ما يلمس اللقطة (عشان يتحسب كتغيير ويتّرسل)
    final j = jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>;
    _meterSnap[m.id] = {
      for (final k in ServerMerge.adminMeterKeys) k: j[k],
    };
  }

  void _takeSettingsSnapshot(DawadiyaStore store) {
    final j = store.toJson();
    _settingsSnap = {
      for (final k in {...ServerMerge.adminSettingKeys, ...ServerMerge.ownerSettingKeys})
        k: j[k],
    };
    _staffSnap = {for (final s in store.staffAccounts) s.username: s.toJson()};
    _adminSnap = {for (final a in store.adminAccounts) a.id: a.toJson()};
    _expenseSnap = {for (final e in store.maintenanceExpenses) e.id: e.toJson()};
  }

  Future<void> _applyDeposits(DawadiyaStore store, List deposits) async {
    final localImages = {
      for (final d in store.depositSubmissions) d.id: d.receiptImagePath,
    };
    Directory? dir;
    final out = <DepositReceiptSubmission>[];
    for (final raw in deposits) {
      final j = Map<String, dynamic>.from(raw as Map);
      var path = localImages[j['id']] ?? '';
      if (path.isNotEmpty && !File(path).existsSync()) path = '';
      if (path.isEmpty && j['hasImage'] == true && isAdminRole && j['status'] == 'قيد المراجعة') {
        try {
          dir ??= await getApplicationDocumentsDirectory();
          final bytes = await api.depositImage(j['id'] as String);
          if (bytes != null) {
            final f = File('${dir.path}/deposit_${j['id']}.jpg');
            await f.writeAsBytes(bytes, flush: true);
            path = f.path;
          }
        } catch (_) {}
      }
      j['receiptImagePath'] = path;
      out.add(DepositReceiptSubmission.fromJson(j));
    }
    store.depositSubmissions = out;
  }

  /// يرسل طلب شحن العميل مع صورة الإيصال (إذا كانت صغيرة كفاية)
  Future<void> submitDeposit(DepositReceiptSubmission sub) async {
    String image = '';
    if (sub.receiptImagePath.isNotEmpty) {
      try {
        final bytes = await File(sub.receiptImagePath).readAsBytes();
        if (bytes.length <= 380 * 1024) {
          image = base64Encode(bytes);
        } else {
          notify('صورة الإيصال كبيرة؛ أُرسل الطلب برقم العملية فقط.');
        }
      } catch (_) {}
    }
    send('submit_deposit', {
      'id': sub.id,
      'amount': sub.amount,
      'channel': sub.channel,
      'receiptLabel': sub.receiptLabel,
      if (sub.forMonth.isNotEmpty) 'forMonth': sub.forMonth,
      if (image.isNotEmpty) 'imageBase64': image,
    });
  }

  /// يرسل عداداً جديداً أُضيف على الجوال (ومعه قراءته الأولى إن وجدت)
  void sendNewMeter(MeterRecord m, {String? firstReadingMonth}) {
    send('create_meter', {
      'id': m.id,
      'meterNumber': m.meterNumber,
      'clientName': m.clientName,
      'phone': m.phone,
      'email': m.email,
      'zoneName': m.zoneName,
      'squareName': m.squareName,
      'accountNumber': m.accountNumber,
      'physicalDeviceSerial': m.physicalDeviceSerial,
      'createdMonth': m.createdMonth,
      'openingBalance': m.openingBalance,
      'password': m.password,
      'collectorName': m.collectorName,
      'collectorPhone': m.collectorPhone,
      'invoiceNote': m.invoiceNote,
      'disconnectionWarning': m.disconnectionWarning,
      'previousReading': firstReadingMonth != null
          ? (m.monthPreviousReadings[firstReadingMonth] ?? m.previousReading)
          : m.previousReading,
      if (firstReadingMonth != null) 'readingMonth': firstReadingMonth,
    }, meterId: m.id);
    if (firstReadingMonth != null) {
      final v = m.monthCurrentReadings[firstReadingMonth];
      if (v != null) {
        send('record_reading',
            {'meterId': m.id, 'month': firstReadingMonth, 'reading': v},
            meterId: m.id);
      }
    }
  }
}
