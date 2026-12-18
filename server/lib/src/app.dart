// واجهة السيرفر (API). كل عملية تغيّر البيانات:
//  - تُنفَّذ بقواعد النواة المشتركة نفسها التي في التطبيق (لا تضيع هللة)
//  - داخل معاملة واحدة مع قفل العداد (لا تتداخل عمليتان على نفس العداد)
//  - برقم عملية فريد opId (إعادة الإرسال لا تكرر الدفع)
//  - وتُكتب في سجل متسلسل بالبصمة لا يقبل التعديل أو الحذف.

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io' show HttpConnectionInfo, Directory, File, Platform, stderr;
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'assistant.dart';
import 'auth.dart';
import 'db.dart';
import 'ops.dart';
import 'outbound.dart';

part 'demo.dart';
part 'api_auth.dart';
part 'api_commands.dart';
part 'api_meters.dart';
part 'api_assistant.dart';
part 'api_reports.dart';
part 'api_announcements.dart';
part 'api_releases.dart';
part 'api_wallet.dart';
part 'api_cash.dart';
part 'api_push.dart';
part 'api_broadcast.dart';
part 'web_static.dart';

class ApiError implements Exception {
  final int status;
  final String message;
  ApiError(this.status, this.message);
  @override
  String toString() => 'ApiError($status, $message)';
}

Response _json(Object body, {int status = 200}) => Response(
      status,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

const _secretStoreKeys = {
  'adminPassword',
  'adminTwoFactorPin',
  'ownerRecoveryCode',
  'accountLocks',
  'securityLock',
};

const _publicStoreKeys = {
  'defaultUnitPrice',
  'invoicePhonesHistory',
  'kuraimiAccount',
  'jaibWalletAccount',
  'customPaymentAccount',
  'debtAlertEnabled',
  'debtAlertText',
  'debtAlertThreshold',
  'supportConfig',
};

class DawadiyaApi {
  final Pool<void> pool;
  final TokenSigner signer;
  final Duration staffTokenTtl;
  final Duration clientTokenTtl;

  /// مفتاح رفع نسخ التطبيق من GitHub (فاضي = الرفع مقفل)
  final String releaseUploadToken;

  /// المساعد الذكي (null أو بدون مفتاح = غير مفعّل)
  final Assistant? assistant;

  /// تنبيهات تيليجرام للمالك (null = بدون تنبيهات)
  final OpsNotifier? ops;

  /// إشعارات الجوال والبريد (null = مقفلة)
  final Outbound? outbound;

  DawadiyaApi(
    this.pool,
    this.signer, {
    this.staffTokenTtl = const Duration(hours: 12),
    this.clientTokenTtl = const Duration(days: 30),
    this.releaseUploadToken = '',
    this.assistant,
    this.ops,
    this.outbound,
    this.deviceFailLimit = 10,
    this.ipFailLimit = 20,
    this.strictAuth = false,
  });

  /// التشغيل الفعلي: رمز التحقق إجباري للمالك والمسؤول، والكلمات الضعيفة
  /// لحسابات الإدارة والمحصّلين لازم تتغير. (الاختبارات القديمة تشتغل بدونه)
  final bool strictAuth;

  /// تحميلات التطبيق الشغّالة الحين (حد للذاكرة والشبكة)
  int _activeDownloads = 0;

  // طابور البريد الجماعي
  bool _mailDraining = false;
  Timer? _mailTimer;

  /// شغل الخلفية: يكمّل طابور البريد كل ساعة (لو وقف عند حد اليوم)
  void startBackground() {
    _mailTimer ??= Timer.periodic(const Duration(hours: 1), (_) => _kickMailQueue());
    _kickMailQueue();
  }

  /// أغلاط الكلمة الحالية في «تغيير كلمة المرور» لكل جلسة
  final Map<String, int> _pwGuesses = {};

  /// تقدّم توليد البيانات التجريبية
  final DemoProgress demo = DemoProgress();

  /// محاولات فاشلة من نفس الجوال (بأي اسم مستخدم) قبل القفل المؤقت
  final int deviceFailLimit;

  /// محاولات فاشلة من نفس الشبكة خلال ساعة قبل القفل
  final int ipFailLimit;

  // حد طلبات لكل شبكة (في الذاكرة): تحميل التطبيق ونسيت كلمة المرور
  final Map<String, List<DateTime>> _hits = {};
  bool _rateLimited(String bucket, String ip, int max, Duration per) {
    if (ip.isEmpty) return false;
    final now = DateTime.now();
    // كثرت المفاتيح: نشيل المنتهية بس (مسح الكل كان يصفّر كل الحدود لمن يغرق السيرفر بعناوين جديدة)
    if (_hits.length > 20000) {
      _hits.removeWhere((_, v) => v.isEmpty || now.difference(v.last) > const Duration(hours: 24));
      if (_hits.length > 50000) _hits.clear();
    }
    final key = '$bucket|$ip';
    final list = _hits.putIfAbsent(key, () => <DateTime>[])
      ..removeWhere((t) => now.difference(t) > per);
    if (list.length >= max) return true;
    list.add(now);
    return false;
  }

  // أقفال الأسماء غير الموجودة (في الذاكرة): نفس سلوك الحساب الحقيقي بالضبط،
  // عشان رد الدخول ما يكشف إذا اسم المستخدم موجود أو لا
  final Map<String, SecurityLockState> _ghostLocks = {};

  // تنبيه الجوالات فوراً بأي تغيير (انتظار طويل بدل السؤال كل 30 ثانية)
  final String _bootId = newId('B');
  int _changeSeq = 0;
  Completer<void> _changed = Completer<void>();
  String get _changeToken => '$_bootId:$_changeSeq';

  void _bumpChanges() {
    _changeSeq++;
    final c = _changed;
    _changed = Completer<void>();
    c.complete();
  }

  /// يرجع فوراً لو فيه تغيير بعد [since]، وإلا ينتظر لين 25 ثانية
  Future<Response> _changes(Request req, TokenClaims c) async {
    final since = req.url.queryParameters['since'] ?? '';
    if (since == _changeToken) {
      final wait = (int.tryParse(req.url.queryParameters['wait'] ?? '') ?? 25).clamp(0, 25);
      await _changed.future.timeout(Duration(seconds: wait), onTimeout: () {});
    }
    return _json({'ok': true, 'token': _changeToken, 'changed': since != _changeToken});
  }

  // ------------------------------------------------------------------ setup

  /// تجهيز القاعدة: الجداول + بيانات المشروع الأولى (المالك) إن لم توجد.
  static Future<void> bootstrap(
    Session db, {
    String? ownerPassword,
    bool seedTestAccounts = false,
  }) async {
    await migrate(db);
    final r = await db.execute('SELECT 1 FROM store_settings WHERE id = 1');
    if (r.isNotEmpty) return;
    // ما فيه كلمة مرور جاهزة: كلمة المالك المؤقتة لازم تجي من الإعدادات،
    // والمالك يغيّرها أول دخول.
    if (ownerPassword == null || ownerPassword.trim().length < 4) {
      throw StateError('OWNER_PASSWORD مطلوب (كلمة مؤقتة للمالك، 4 أحرف على الأقل).');
    }
    final s = DawadiyaStore()..ensureOwnerAndDefaultAdmin();
    s.adminPassword = PasswordSecurityUtil.hashPassword(ownerPassword.trim());
    s.ownerPasswordChanged = false;
    s.adminAccounts.clear();
    if (seedTestAccounts) {
      // للاختبارات الآلية فقط
      s.ownerPasswordChanged = true;
      s.adminAccounts.add(AdminAccount(
        id: 'ADM-TEST',
        name: 'المسؤول',
        username: 'admin',
        password: PasswordSecurityUtil.default1234,
        passwordChanged: true,
      ));
    }
    await db.execute(
      Sql.named('INSERT INTO store_settings (id, doc) VALUES (1, @doc::jsonb)'),
      parameters: {'doc': jsonEncode(_storeDoc(s))},
    );
  }

  Handler get handler {
    final r = Router()
      ..get('/health', (Request _) => _json({'ok': true}))
      ..post('/api/auth/login', _login)
      ..post('/api/auth/recover', _recover)
      ..post('/api/auth/forgot', _forgot)
      ..post('/api/auth/email_reset', _emailResetCode)
      ..get('/u', _unsubscribe)
      ..post('/api/push/register', _guard(_pushRegister))
      ..post('/api/push/unregister', _guard(_pushUnregister))
      ..post('/api/auth/logout', _guard(_logout))
      ..get('/api/me', _guard(_me))
      ..get('/api/sessions', _guard(_listSessions))
      ..post('/api/demo/seed', _guard(_demoSeed))
      ..get('/api/demo/status', _guard(_demoStatus))
      ..post('/api/sessions/revoke', _guard(_revokeSession))
      ..post('/api/sessions/revoke-others', _guard(_revokeOtherSessions))
      ..post('/api/sessions/idle', _guard(_setSessionIdle))
      ..get('/api/changes', _guard(_changes))
      ..get('/api/announcements', _guard(_announcements))
      ..get('/api/approvals', _guard(_approvals))
      ..get('/api/reports', _guard(_listReports))
      ..get('/api/reports/<id>/image',
          (Request req, String id) => _guard((rq, c) => _reportImage(rq, c, id))(req))
      ..get('/api/assistant', _guard(_assistantStatus))
      ..post('/api/assistant', _guard(_assistantAsk))
      ..post('/api/assistant/clear', _guard(_assistantClear))
      ..post('/api/assistant/guest', _assistantGuest)
      ..get('/api/app/latest', _appLatest)
      // الرابط الرئيسي = صفحة التحميل (أي أحد يكتب الدومين يشوف الأزرار)
      ..get('/', _downloadPage)
      ..get('/download', _downloadPage)
      ..get('/web', (Request _) => Response.found('/web/'))
      ..get('/web/<rest|.*>', _webFile)
      ..get('/api/app/apk/<code>', _appApk)
      ..post('/api/releases', _uploadRelease)
      ..post('/api/releases/windows', _uploadWindows)
      ..get('/api/app/windows', _appWindows)
      ..get('/api/app/windows/latest', _appWindowsLatest)
      ..get('/api/releases', _guard(_listReleases))
      ..get('/api/settings', _guard(_settings))
      ..get('/api/meters', _guard(_listMeters))
      ..get('/api/meters/<id>', (Request req, String id) => _guard((rq, c) => _getMeter(rq, c, id))(req))
      ..get('/api/deposits', _guard(_listDeposits))
      ..get('/api/expense-images/<id>',
          (Request req, String id) => _guard((rq, c) => _expenseImage(rq, c, id))(req))
      ..get('/api/deposits/<id>/image',
          (Request req, String id) => _guard((rq, c) => _depositImage(rq, c, id))(req))
      ..get('/api/events', _guard(_events))
      ..get('/api/custody', _guard(_custody))
      ..get('/api/collector_report', _guard(_collectorReport))
      ..post('/api/ops/report', _guard(_opsReport))
      ..get('/api/events/verify', _guard(_verify))
      ..post('/api/commands/<type>', (Request req, String type) => _guard((rq, c) => _command(rq, c, type))(req));
    return const Pipeline().addMiddleware(_errors()).addHandler(r.call);
  }

  Middleware _errors() => (inner) => (req) async {
        try {
          return await inner(req);
        } on ApiError catch (e) {
          return _json({'ok': false, 'error': e.message}, status: e.status);
        } on FormatException {
          return _json({'ok': false, 'error': 'طلب غير صالح.'}, status: 400);
        }
      };

  Handler _guard(Future<Response> Function(Request, TokenClaims) h) {
    return (Request req) async {
      final auth = req.headers['authorization'] ?? '';
      if (!auth.startsWith('Bearer ')) throw ApiError(401, 'يجب تسجيل الدخول.');
      final claims = signer.verify(auth.substring(7).trim());
      if (claims == null) throw ApiError(401, 'انتهت الجلسة، سجّل الدخول من جديد.');
      final idle = await _sessionIdleDays();
      final s = await pool.execute(
        Sql.named('''
          SELECT last_seen < now() - interval '1 minute', must_change,
                 (@idle > 0 AND last_seen < now() - make_interval(days => @idle))
          FROM sessions
          WHERE id = @id AND NOT revoked AND expires_at > now()
        '''),
        parameters: {'id': claims.sessionId, 'idle': idle},
      );
      if (s.isEmpty) throw ApiError(401, 'انتهت الجلسة، سجّل الدخول من جديد.');
      // جلسة خاملة أطول من المدة اللي حددها المالك: تنقفل
      if (s.first[2] == true) {
        await pool.execute(Sql.named('UPDATE sessions SET revoked = true WHERE id = @id'),
            parameters: {'id': claims.sessionId});
        throw ApiError(401, 'انتهت الجلسة، سجّل الدخول من جديد.');
      }
      if (s.first[0] == true) {
        await pool.execute(
          Sql.named('UPDATE sessions SET last_seen = now() WHERE id = @id'),
          parameters: {'id': claims.sessionId},
        );
      }
      // عميل على كلمة مؤقتة: ما يوصل لبياناته لين يغيّرها
      if (s.first[1] == true && claims.isClient) {
        if (!_mustChangeAllowed.contains(req.url.path)) {
          throw ApiError(403, 'غيّر كلمة المرور المؤقتة أولاً.');
        }
        return h(req.change(context: {'mustChange': true}), claims);
      }
      return h(req, claims);
    };
  }

  Future<Map<String, dynamic>> _body(Request req) async {
    // نقرأ على دفعات ونوقف أول ما يتعدى الحد (طلب ضخم ما يملي الذاكرة)
    final declared = req.contentLength;
    if (declared != null && declared > _maxBody) throw ApiError(413, 'الطلب كبير جداً.');
    final buf = BytesBuilder(copy: false);
    await for (final chunk in req.read()) {
      buf.add(chunk);
      if (buf.length > _maxBody) throw ApiError(413, 'الطلب كبير جداً.');
    }
    final text = utf8.decode(buf.takeBytes(), allowMalformed: true);
    if (text.trim().isEmpty) return {};
    final v = jsonDecode(text);
    if (v is! Map<String, dynamic>) throw ApiError(400, 'طلب غير صالح.');
    return v;
  }

  // ------------------------------------------------------------ data access

  Future<DawadiyaStore> _loadStore(Session s, {bool lock = false}) async {
    final r = await s.execute(
        'SELECT doc::text FROM store_settings WHERE id = 1${lock ? ' FOR UPDATE' : ''}');
    if (r.isEmpty) throw ApiError(500, 'إعدادات المشروع غير موجودة.');
    return DawadiyaStore.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
  }

  Future<void> _saveStore(Session s, DawadiyaStore store) async {
    await s.execute(
      Sql.named(
          'UPDATE store_settings SET doc = @doc::jsonb, version = version + 1, updated_at = now() WHERE id = 1'),
      parameters: {'doc': jsonEncode(_storeDoc(store))},
    );
  }

  Future<MeterRecord> _loadMeter(Session s, String id, {bool lock = false}) async {
    final r = await s.execute(
      Sql.named('SELECT doc::text FROM meters WHERE id = @id${lock ? ' FOR UPDATE' : ''}'),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw ApiError(404, 'العداد غير موجود.');
    return MeterRecord.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> _saveMeter(
      TxSession tx, MeterRecord m, int eventId) async {
    final doc = jsonEncode(m.toJson());
    final r = await tx.execute(
      Sql.named('''
        UPDATE meters SET doc = @doc::jsonb, version = version + 1,
          rev = nextval('meter_rev_seq'), updated_at = now()
        WHERE id = @id RETURNING version, rev
      '''),
      parameters: {'doc': doc, 'id': m.id},
    );
    final version = r.first[0] as int;
    await tx.execute(
      Sql.named('''
        INSERT INTO meter_history (meter_id, version, doc, event_id)
        VALUES (@id, @v, @doc::jsonb, @e)
      '''),
      parameters: {'id': m.id, 'v': version, 'doc': doc, 'e': eventId},
    );
    _queueOut(m);
    return {'id': m.id, 'rev': r.first[1], 'doc': _publicMeter(m.toJson())};
  }
}

/// عنوان المستخدم الحقيقي: Cloudflare يكتبه في CF-Connecting-IP ويمسح أي قيمة
/// يرسلها المستخدم. X-Forwarded-For يقدر أي أحد يزوّره، فما نعتمد عليه.
String _clientIp(Request req) {
  final cf = (req.headers['cf-connecting-ip'] ?? '').trim();
  if (cf.isNotEmpty && cf.length <= 45 && RegExp(r'^[0-9a-fA-F:.]+$').hasMatch(cf)) return cf;
  final info = req.context['shelf.io.connection_info'];
  if (info is HttpConnectionInfo) return info.remoteAddress.address;
  return '';
}

String _typeLabel(String type) => switch (type) {
      'admin' => 'إدارة',
      'staff' => 'محصّل',
      'client' => 'عميل',
      _ => type,
    };

String _clip(Object? v, int max) {
  final t = (v ?? '').toString().trim();
  return t.length > max ? t.substring(0, max) : t;
}

Map<String, dynamic> _storeDoc(DawadiyaStore s) {
  final j = s.toJson();
  j['meters'] = [];
  j['logs'] = [];
  return j;
}

// ---------------------------------------------------------------- routing

const _maxBody = 600 * 1024;

/// المسموح للعميل وهو على كلمة مؤقتة (قبل ما يغيّرها)
const _mustChangeAllowed = {
  'api/me', 'api/settings', 'api/changes', 'api/announcements', 'api/auth/logout',
  'api/commands/change_password',
};

Map<String, dynamic> _publicMeter(Map<String, dynamic> doc) {
  final d = Map<String, dynamic>.from(doc);
  d.remove('password');
  // رمز التحقق: نعرف إذا مفعّل بس
  d['pin'] = (doc['pin'] ?? '').toString().isNotEmpty ? 'SET' : '';
  // رمز الاستعادة ما يطلع أبداً، بس نعرف إذا موجود
  d['recoveryCode'] = (doc['recoveryCode'] ?? '').toString().isNotEmpty ? 'SET' : '';
  return d;
}

// ------------------------------------------------------------------ login

/// حسابات الإدارة والمحصّلين: القفل يطول مع التكرار لين 24 ساعة
Duration _staffLockDuration(int level) => switch (level) {
      1 => const Duration(minutes: 15),
      2 => const Duration(hours: 1),
      3 => const Duration(hours: 6),
      _ => const Duration(hours: 24),
    };

Duration _lockDuration(int level) {
  switch (level) {
    case 1:
      return const Duration(minutes: 1);
    case 2:
      return const Duration(minutes: 5);
    case 3:
      return const Duration(minutes: 15);
    default:
      return const Duration(hours: 1);
  }
}
