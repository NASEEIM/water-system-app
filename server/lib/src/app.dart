// واجهة السيرفر (API). كل عملية تغيّر البيانات:
//  - تُنفَّذ بقواعد النواة المشتركة نفسها التي في التطبيق (لا تضيع هللة)
//  - داخل معاملة واحدة مع قفل العداد (لا تتداخل عمليتان على نفس العداد)
//  - برقم عملية فريد opId (إعادة الإرسال لا تكرر الدفع)
//  - وتُكتب في سجل متسلسل بالبصمة لا يقبل التعديل أو الحذف.

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io' show HttpConnectionInfo;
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

part 'demo.dart';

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

  DawadiyaApi(
    this.pool,
    this.signer, {
    this.staffTokenTtl = const Duration(hours: 12),
    this.clientTokenTtl = const Duration(days: 30),
    this.releaseUploadToken = '',
    this.assistant,
    this.ops,
    this.deviceFailLimit = 10,
    this.ipFailLimit = 20,
    this.strictAuth = false,
  });

  /// التشغيل الفعلي: رمز التحقق إجباري للمالك والمسؤول، والكلمات الضعيفة
  /// لحسابات الإدارة والمحصّلين لازم تتغير. (الاختبارات القديمة تشتغل بدونه)
  final bool strictAuth;

  /// أغلاط الكلمة الحالية في «تغيير كلمة المرور» لكل جلسة
  final Map<String, int> _pwGuesses = {};

  /// تقدّم توليد البيانات التجريبية
  final DemoProgress demo = DemoProgress();

  /// محاولات فاشلة من نفس الجوال (بأي اسم مستخدم) قبل القفل المؤقت
  final int deviceFailLimit;

  /// محاولات فاشلة من نفس الشبكة خلال ساعة قبل القفل
  final int ipFailLimit;

  /// عنوان المستخدم الحقيقي: Cloudflare يكتبه في CF-Connecting-IP ويمسح أي قيمة
  /// يرسلها المستخدم. X-Forwarded-For يقدر أي أحد يزوّره، فما نعتمد عليه.
  static String _clientIp(Request req) {
    final cf = (req.headers['cf-connecting-ip'] ?? '').trim();
    if (cf.isNotEmpty && cf.length <= 45 && RegExp(r'^[0-9a-fA-F:.]+$').hasMatch(cf)) return cf;
    final info = req.context['shelf.io.connection_info'];
    if (info is HttpConnectionInfo) return info.remoteAddress.address;
    return '';
  }

  // حد طلبات لكل شبكة (في الذاكرة): تحميل التطبيق ونسيت كلمة المرور
  final Map<String, List<DateTime>> _hits = {};
  bool _rateLimited(String bucket, String ip, int max, Duration per) {
    if (ip.isEmpty) return false;
    final now = DateTime.now();
    if (_hits.length > 20000) _hits.clear();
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

  static String _typeLabel(String type) => switch (type) {
        'admin' => 'إدارة',
        'staff' => 'محصّل',
        'client' => 'عميل',
        _ => type,
      };

  static String _clip(Object? v, int max) {
    final t = (v ?? '').toString().trim();
    return t.length > max ? t.substring(0, max) : t;
  }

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

  static Map<String, dynamic> _storeDoc(DawadiyaStore s) {
    final j = s.toJson();
    j['meters'] = [];
    j['logs'] = [];
    return j;
  }

  // ---------------------------------------------------------------- routing

  Handler get handler {
    final r = Router()
      ..get('/health', (Request _) => _json({'ok': true}))
      ..post('/api/auth/login', _login)
      ..post('/api/auth/recover', _recover)
      ..post('/api/auth/forgot', _forgot)
      ..post('/api/auth/logout', _guard(_logout))
      ..get('/api/me', _guard(_me))
      ..get('/api/sessions', _guard(_listSessions))
      ..post('/api/demo/seed', _guard(_demoSeed))
      ..get('/api/demo/status', _guard(_demoStatus))
      ..post('/api/sessions/revoke', _guard(_revokeSession))
      ..post('/api/sessions/revoke-others', _guard(_revokeOtherSessions))
      ..get('/api/changes', _guard(_changes))
      ..get('/api/announcements', _guard(_announcements))
      ..get('/api/approvals', _guard(_approvals))
      ..get('/api/reports', _guard(_listReports))
      ..get('/api/reports/<id>/image',
          (Request req, String id) => _guard((rq, c) => _reportImage(rq, c, id))(req))
      ..get('/api/assistant', _guard(_assistantStatus))
      ..post('/api/assistant', _guard(_assistantAsk))
      ..post('/api/assistant/clear', _guard(_assistantClear))
      ..get('/api/app/latest', _appLatest)
      ..get('/api/app/apk/<code>', _appApk)
      ..post('/api/releases', _uploadRelease)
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
      final s = await pool.execute(
        Sql.named('''
          SELECT last_seen < now() - interval '1 minute' FROM sessions
          WHERE id = @id AND NOT revoked AND expires_at > now()
        '''),
        parameters: {'id': claims.sessionId},
      );
      if (s.isEmpty) throw ApiError(401, 'انتهت الجلسة، سجّل الدخول من جديد.');
      if (s.first[0] == true) {
        await pool.execute(
          Sql.named('UPDATE sessions SET last_seen = now() WHERE id = @id'),
          parameters: {'id': claims.sessionId},
        );
      }
      return h(req, claims);
    };
  }

  static const _maxBody = 600 * 1024;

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
    return {'id': m.id, 'rev': r.first[1], 'doc': _publicMeter(m.toJson())};
  }

  static Map<String, dynamic> _publicMeter(Map<String, dynamic> doc) {
    final d = Map<String, dynamic>.from(doc);
    d.remove('password');
    // رمز الاستعادة ما يطلع أبداً، بس نعرف إذا موجود
    d['recoveryCode'] = (doc['recoveryCode'] ?? '').toString().isNotEmpty ? 'SET' : '';
    return d;
  }

  // ------------------------------------------------------------------ login

  /// حسابات الإدارة والمحصّلين: القفل يطول مع التكرار لين 24 ساعة
  static Duration _staffLockDuration(int level) => switch (level) {
        1 => const Duration(minutes: 15),
        2 => const Duration(hours: 1),
        3 => const Duration(hours: 6),
        _ => const Duration(hours: 24),
      };

  static Duration _lockDuration(int level) {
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

  Future<Response> _login(Request req) async {
    final b = await _body(req);
    final type = (b['type'] ?? '').toString();
    final password = (b['password'] ?? '').toString();
    if (password.isEmpty) throw ApiError(400, 'أدخل كلمة المرور.');

    final deviceId = _clip(b['deviceId'], 64);
    final deviceLabel = _clip(b['deviceLabel'], 60);
    final ip = _clientIp(req);
    // للتنبيهات بعد المعاملة
    String? alertNewDevice;
    String? alertLocked;
    final result = await pool.runTx((tx) async {
      final store = await _loadStore(tx, lock: true);
      // قفل على الجهاز: يغلط كثير بأي أسماء
      final deviceKey = deviceId.isEmpty ? '' : 'd:$deviceId';
      if (deviceKey.isNotEmpty) {
        final dl = store.accountLocks[deviceKey];
        if (dl != null && dl.isLocked) {
          return {'locked': true, 'minutes': dl.remainingLock.inMinutes + 1, 'device': true};
        }
      }
      // قفل على الشبكة: محاولات كثيرة خلال ساعة
      if (ip.isNotEmpty) {
        final n = await tx.execute(
          Sql.named("SELECT count(*) FROM login_failures WHERE ip = @ip AND at > now() - interval '1 hour'"),
          parameters: {'ip': ip},
        );
        if ((n.first[0] as int) >= ipFailLimit) {
          return {'locked': true, 'minutes': 60, 'network': true};
        }
      }
      // جهاز سبق ودخل منه نفس الحساب بنجاح: محاولات المهاجم على الحساب ما تقفله
      // عن صاحبه (يبقى قفل الجهاز والشبكة)
      var trusted = false;
      final wantUser = (b['username'] ?? '').toString().trim();
      if ((type == 'admin' || type == 'staff') && deviceId.isNotEmpty && wantUser.isNotEmpty) {
        final t = await tx.execute(
          Sql.named('''
            SELECT 1 FROM sessions WHERE lower(username) = lower(@u) AND device_id = @d
            AND role IN ('owner','admin','staff') LIMIT 1
          '''),
          parameters: {'u': wantUser, 'd': deviceId},
        );
        trusted = t.isNotEmpty;
      }
      var known = false;
      String lockKey;
      String? role;
      var mustSetPin = false;
      String displayName = '';
      String username = '';
      String? meterId;
      MeterRecord? meter;
      var mustChange = false;

      if (type == 'admin') {
        username = (b['username'] ?? '').toString().trim();
        lockKey = 'a:${username.toLowerCase()}';
        final lock = trusted ? null : (store.accountLocks[lockKey] ?? _ghostLocks[lockKey]);
        if (lock != null && lock.isLocked) {
          return {'locked': true, 'minutes': lock.remainingLock.inMinutes + 1};
        }
        known = username == store.adminUsername.trim() ||
            store.adminAccounts.any(
                (a) => !a.isDismissed && a.username.trim().toLowerCase() == username.toLowerCase());
        final ownerPwOk = PasswordSecurityUtil.verifyPassword(password, store.adminPassword);
        if (username == store.adminUsername.trim() && ownerPwOk) {
          // رمز التحقق إجباري للمالك: إذا محطوط لازم يطابق، وإذا ما انحط يطلب يحطه
          // رمز قديم محفوظ والتحقق مقفول = كأنه ما فيه رمز (يحط واحد جديد)
          final hasPin = store.adminTwoFactorEnabled && store.adminTwoFactorPin.isNotEmpty;
          final pinOk = !hasPin ||
              PasswordSecurityUtil.verifyPassword(
                  (b['pin'] ?? '').toString().trim(), store.adminTwoFactorPin);
          if (pinOk) {
            mustSetPin = strictAuth && !hasPin;
            role = 'owner';
            mustChange = !store.ownerPasswordChanged;
            displayName = store.adminDisplayName;
            if (PasswordSecurityUtil.needsUpgrade(store.adminPassword)) {
              store.adminPassword = PasswordSecurityUtil.hashPassword(password);
            }
          }
        } else {
          var checked = false;
          for (final a in store.adminAccounts) {
            if (a.isActive && a.username.trim().toLowerCase() == username.toLowerCase()) {
              checked = true;
              if (!PasswordSecurityUtil.verifyPassword(password, a.password)) break;
              final hasPin = a.pin.isNotEmpty;
              if (hasPin &&
                  !PasswordSecurityUtil.verifyPassword((b['pin'] ?? '').toString().trim(), a.pin)) {
                break;
              }
              mustSetPin = strictAuth && !hasPin;
              role = 'admin';
              mustChange = !a.passwordChanged;
              displayName = a.name;
              username = a.username;
              if (PasswordSecurityUtil.needsUpgrade(a.password)) {
                a.password = PasswordSecurityUtil.hashPassword(password);
              }
              break;
            }
          }
          // نفس وقت الرد سواء الاسم موجود أو لا
          if (!checked) PasswordSecurityUtil.verifyPassword(password, PasswordSecurityUtil.default1234);
        }
      } else if (type == 'staff') {
        username = (b['username'] ?? '').toString().trim();
        lockKey = 's:${username.toLowerCase()}';
        final lock = trusted ? null : (store.accountLocks[lockKey] ?? _ghostLocks[lockKey]);
        if (lock != null && lock.isLocked) {
          return {'locked': true, 'minutes': lock.remainingLock.inMinutes + 1};
        }
        known = store.staffAccounts.any(
            (st) => !st.isDismissed && st.username.trim().toLowerCase() == username.toLowerCase());
        if (!known) PasswordSecurityUtil.verifyPassword(password, PasswordSecurityUtil.default1234);
        for (final st in store.staffAccounts) {
          if (st.isActive &&
              st.username.trim().toLowerCase() == username.toLowerCase() &&
              PasswordSecurityUtil.verifyPassword(password, st.password)) {
            role = 'staff';
            mustChange = !st.passwordChanged;
            displayName = st.name;
            username = st.username;
            if (PasswordSecurityUtil.needsUpgrade(st.password)) {
              st.password = PasswordSecurityUtil.hashPassword(password);
            }
            break;
          }
        }
      } else if (type == 'client') {
        final number = (b['meterNumber'] ?? '').toString().trim();
        final name = (b['clientName'] ?? '').toString().trim();
        username = number;
        lockKey = 'c:$number';
        final lock = store.accountLocks[lockKey] ?? _ghostLocks[lockKey];
        if (lock != null && lock.isLocked) {
          return {'locked': true, 'minutes': lock.remainingLock.inMinutes + 1};
        }
        final r = await tx.execute(
          Sql.named('SELECT doc::text FROM meters WHERE meter_number = @n FOR UPDATE'),
          parameters: {'n': number},
        );
        known = r.isNotEmpty;
        if (r.isEmpty) PasswordSecurityUtil.verifyPassword(password, PasswordSecurityUtil.default1234);
        if (r.isNotEmpty) {
          final m = MeterRecord.fromJson(
              jsonDecode(r.first[0] as String) as Map<String, dynamic>);
          // العميل المؤرشف يدخل عادي: يشوف فواتيره ويشحن ويسدد (الأرشفة تشيله من المحصّل بس)
          // كلمة المرور تنفحص دايماً (حتى لو الاسم غلط) عشان الوقت ما يكشف صحة الاسم
          final pwOk = PasswordSecurityUtil.verifyPassword(password, m.password);
          if (m.clientName.trim() == name && pwOk) {
            role = 'client';
            displayName = m.clientName;
            meterId = m.id;
            meter = m;
          }
        }
      } else {
        throw ApiError(400, 'نوع الدخول غير معروف.');
      }

      if (role == null) {
        // الأسماء غير الموجودة ما تنحفظ في الأقفال (القفل عليها بالجهاز والشبكة)
        int? left;
        var lockedNow = false;
        var deviceLocked = false;
        if (!trusted) {
          // الاسم الموجود ينحفظ قفله في الإعدادات، وغير الموجود في الذاكرة: نفس الرد بالضبط
          if (_ghostLocks.length > 5000) _ghostLocks.clear();
          final lock = known
              ? store.accountLocks.putIfAbsent(lockKey, () => SecurityLockState())
              : _ghostLocks.putIfAbsent(lockKey, () => SecurityLockState());
          lock.failedAttempts += 1;
          if (lock.failedAttempts >= 5) {
            lock.escalationLevel = (lock.escalationLevel + 1).clamp(1, 4);
            lock.lockedUntil = DateTime.now().add(type == 'client'
                ? _lockDuration(lock.escalationLevel)
                : _staffLockDuration(lock.escalationLevel));
            lock.failedAttempts = 0;
            lockedNow = true;
          } else {
            left = 5 - lock.failedAttempts;
          }
        }
        if (deviceKey.isNotEmpty) {
          final dl = store.accountLocks.putIfAbsent(deviceKey, () => SecurityLockState());
          dl.failedAttempts += 1;
          if (dl.failedAttempts >= deviceFailLimit) {
            dl.escalationLevel = (dl.escalationLevel + 1).clamp(1, 4);
            dl.lockedUntil = DateTime.now().add(_lockDuration(dl.escalationLevel));
            dl.failedAttempts = 0;
            lockedNow = true;
            deviceLocked = true;
          } else {
            final dLeft = deviceFailLimit - dl.failedAttempts;
            if (left == null || dLeft < left) left = dLeft;
          }
        }
        await _saveStore(tx, store);
        await tx.execute(
          Sql.named('''
            INSERT INTO login_failures (kind, account, known, device_id, device_label, ip)
            VALUES (@k, @a, @kn, @d, @dl, @ip)
          '''),
          parameters: {
            'k': type, 'a': _clip(username, 80), 'kn': known,
            'd': deviceId, 'dl': deviceLabel, 'ip': ip,
          },
        );
        await tx.execute("DELETE FROM login_failures WHERE at < now() - interval '30 days'");
        await appendEvent(tx,
            actor: username.isEmpty ? '-' : _clip(username, 80),
            role: type,
            type: 'login_failed',
            payload: {
              'account': known ? lockKey : '(غير موجود)',
              if (deviceLabel.isNotEmpty) 'device': deviceLabel,
            });
        if (lockedNow) {
          alertLocked = deviceLocked
              ? 'جهاز انقفل بعد محاولات دخول خاطئة كثيرة'
              : 'حساب انقفل مؤقتاً بعد 5 محاولات خاطئة';
          alertLocked = '🔒 $alertLocked\nالحساب: ${username.isEmpty ? '-' : username} (${_typeLabel(type)})'
              '${deviceLabel.isEmpty ? '' : '\nالجهاز: $deviceLabel'}${ip.isEmpty ? '' : '\nالشبكة: $ip'}';
          final mins = deviceLocked
              ? store.accountLocks[deviceKey]?.remainingLock.inMinutes
              : (store.accountLocks[lockKey] ?? _ghostLocks[lockKey])?.remainingLock.inMinutes;
          return {'locked': true, 'minutes': (mins ?? 30) + 1, 'device': deviceLocked};
        }
        return {'failed': true, 'left': left};
      }

      // دخول صاحب الحساب من جهازه الموثوق ما يفك القفل عن المهاجم
      if (!trusted) store.accountLocks.remove(lockKey);
      _ghostLocks.remove(lockKey);
      if (deviceKey.isNotEmpty) store.accountLocks.remove(deviceKey);
      // كلمة مرور قديمة ضعيفة (قبل سياسة الكلمات القوية): لازم يغيّرها الحين
      if (strictAuth && role != 'client' && staffPasswordProblem(password) != null) {
        mustChange = true;
        if (role == 'owner') {
          store.ownerPasswordChanged = false;
        } else if (role == 'admin') {
          for (final a in store.adminAccounts) {
            if (a.username == username) a.passwordChanged = false;
          }
        } else if (role == 'staff') {
          for (final st in store.staffAccounts) {
            if (st.username == username) st.passwordChanged = false;
          }
        }
      }
      await _saveStore(tx, store);
      if (meter != null && PasswordSecurityUtil.needsUpgrade(meter.password)) {
        meter.password = PasswordSecurityUtil.hashPassword(password);
        await tx.execute(
          Sql.named('UPDATE meters SET doc = @doc::jsonb WHERE id = @id'),
          parameters: {'doc': jsonEncode(meter.toJson()), 'id': meter.id},
        );
      }
      // دخول المالك أو المسؤول أو المحصّل من جهاز أول مرة
      if ((role == 'owner' || role == 'admin' || role == 'staff') && deviceId.isNotEmpty) {
        final seen = await tx.execute(
          Sql.named('SELECT 1 FROM sessions WHERE username = @u AND role = @r AND device_id = @d LIMIT 1'),
          parameters: {'u': username, 'r': role, 'd': deviceId},
        );
        if (seen.isEmpty) {
          alertNewDevice = '📱 دخول من جهاز جديد\n'
              '${role == 'owner' ? 'المالك' : role == 'admin' ? 'المسؤول' : 'المحصّل'}: ${displayName.isEmpty ? username : displayName} ($username)'
              '${deviceLabel.isEmpty ? '' : '\nالجهاز: $deviceLabel'}${ip.isEmpty ? '' : '\nالشبكة: $ip'}';
        }
      }
      final sid = newId('S');
      final ttl = role == 'client' ? clientTokenTtl : staffTokenTtl;
      final exp = DateTime.now().toUtc().add(ttl);
      // نفس الجوال يدخل مرة ثانية: الجلسة القديمة منه تنقفل (ما تتكرر في القائمة)
      if (deviceId.isNotEmpty) {
        await tx.execute(
          Sql.named('''
            UPDATE sessions SET revoked = true
            WHERE username = @u AND role = @r AND device_id = @d AND NOT revoked
          '''),
          parameters: {'u': username, 'r': role, 'd': deviceId},
        );
      }
      await tx.execute(
        Sql.named('''
          INSERT INTO sessions (id, username, role, expires_at, device_id, device_label, display_name, ip)
          VALUES (@id, @u, @r, @e::timestamptz, @d, @dl, @dn, @ip)
        '''),
        parameters: {
          'id': sid, 'u': username, 'r': role, 'e': exp.toIso8601String(),
          'd': deviceId, 'dl': deviceLabel, 'dn': _clip(displayName, 80), 'ip': ip,
        },
      );
      final claims = TokenClaims(
        sessionId: sid,
        username: username,
        role: role,
        displayName: displayName,
        meterId: meterId,
        expiresAt: exp,
      );
      return {
        'token': signer.sign(claims),
        'role': role,
        'displayName': displayName,
        if (meterId != null) 'meterId': meterId,
        'mustChangePassword': meter != null ? !meter.passwordChanged : mustChange,
        if (mustSetPin) 'mustSetPin': true,
      };
    });

    final o = ops;
    if (o != null) {
      if (alertNewDevice != null) o.security(alertNewDevice!);
      if (alertLocked != null) o.security(alertLocked!, dedupeKey: alertLocked);
      if (result['network'] == true) {
        o.security('🌐 شبكة انقفلت بعد محاولات دخول كثيرة خلال ساعة${ip.isEmpty ? '' : '\nالشبكة: $ip'}',
            dedupeKey: 'ip:$ip');
      }
    }
    if (result['locked'] == true) {
      final where = result['network'] == true
          ? 'من هذي الشبكة'
          : result['device'] == true
              ? 'من هذا الجوال'
              : 'لهذا الحساب';
      throw ApiError(429,
          'تم إيقاف الدخول $where مؤقتاً بسبب محاولات خاطئة كثيرة. حاول بعد ${result['minutes']} دقيقة.');
    }
    if (result['failed'] == true) {
      final left = result['left'] as int?;
      throw ApiError(
          401,
          left == null
              ? 'بيانات الدخول غير صحيحة.'
              : 'بيانات الدخول غير صحيحة. متبقي $left ${left == 1 ? 'محاولة' : 'محاولات'} قبل الإيقاف المؤقت.');
    }
    return _json({'ok': true, ...result});
  }

  Future<Response> _logout(Request req, TokenClaims c) async {
    await pool.execute(
      Sql.named('UPDATE sessions SET revoked = true WHERE id = @id'),
      parameters: {'id': c.sessionId},
    );
    return _json({'ok': true});
  }

  // ---------------------------------------------------------- demo data

  Future<Response> _demoSeed(Request req, TokenClaims c) async {
    if (!c.isOwner) throw ApiError(403, 'للمالك فقط.');
    final b = await _body(req);
    await pool.runTx((tx) => _checkOwnerPassword(tx, b));
    if (demo.running) throw ApiError(409, 'التوليد شغّال الحين.');
    final count = (b['count'] is num ? (b['count'] as num).toInt() : 200).clamp(1, 500);
    await pool.runTx((tx) => appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'seed_demo', payload: {'count': count}));
    unawaited(seedDemo(count: count, parallel: 4, progress: demo).then((_) {}, onError: (_) {}));
    return _json({'ok': true, 'count': count});
  }

  Future<Response> _demoStatus(Request req, TokenClaims c) async {
    if (!c.isOwner) throw ApiError(403, 'للمالك فقط.');
    return _json({'ok': true, ...demo.toJson()});
  }

  // --------------------------------------------------------------- sessions

  /// المالك يشوف جلسات المالك والمسؤولين والموظفين، والمسؤول يشوف جلساته
  /// وجلسات الموظفين، والموظف جلساته.
  Future<Response> _listSessions(Request req, TokenClaims c) async {
    if (c.isClient) throw ApiError(403, 'غير مسموح.');
    final where = c.isOwner
        ? "role IN ('owner','admin','staff')"
        : c.isAdmin
            ? "((role = 'admin' AND username = @u) OR role = 'staff')"
            : "(role = 'staff' AND username = @u)";
    final rows = await pool.execute(
      Sql.named('''
        SELECT id, username, role, display_name, device_id, device_label,
               created_at, last_seen
        FROM sessions WHERE NOT revoked AND expires_at > now() AND $where
        ORDER BY last_seen DESC LIMIT 100
      '''),
      parameters: c.isOwner ? null : {'u': c.username},
    );
    final failures = <Map<String, dynamic>>[];
    if (c.isAdmin) {
      final fw = c.isOwner ? "kind IN ('admin','staff')" : "kind = 'staff'";
      final f = await pool.execute('''
        SELECT at, kind, account, known, device_label FROM login_failures
        WHERE $fw AND at > now() - interval '7 days' ORDER BY at DESC LIMIT 30
      ''');
      for (final x in f) {
        failures.add({
          'at': (x[0] as DateTime).toUtc().toIso8601String(),
          'kind': x[1], 'account': x[2], 'known': x[3], 'device': x[4],
        });
      }
    }
    return _json({
      'ok': true,
      'sessions': [
        for (final r in rows)
          {
            'id': r[0], 'username': r[1], 'role': r[2], 'displayName': r[3],
            'deviceId': r[4], 'device': r[5],
            'createdAt': (r[6] as DateTime).toUtc().toIso8601String(),
            'lastSeen': (r[7] as DateTime).toUtc().toIso8601String(),
            'current': r[0] == c.sessionId,
          }
      ],
      'failures': failures,
    });
  }

  Future<Response> _revokeSession(Request req, TokenClaims c) async {
    final b = await _body(req);
    final id = _clip(b['id'], 80);
    final r = await pool.execute(
      Sql.named('SELECT username, role FROM sessions WHERE id = @id AND NOT revoked'),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw ApiError(404, 'الجلسة منتهية.');
    final u = r.first[0] as String;
    final role = r.first[1] as String;
    final own = u == c.username && role == c.role;
    final allowed = own ||
        (c.isOwner && role != 'client') ||
        (c.isAdmin && role == 'staff');
    if (!allowed) throw ApiError(403, 'ما تقدر تنهي هذي الجلسة.');
    await pool.runTx((tx) async {
      await tx.execute(Sql.named('UPDATE sessions SET revoked = true WHERE id = @id'),
          parameters: {'id': id});
      await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'revoke_session',
          payload: {'username': u, 'role': role});
    });
    return _json({'ok': true});
  }

  Future<Response> _revokeOtherSessions(Request req, TokenClaims c) async {
    final n = await pool.runTx((tx) async {
      final r = await tx.execute(
        Sql.named('''
          UPDATE sessions SET revoked = true
          WHERE username = @u AND role = @r AND id <> @id AND NOT revoked
          RETURNING id
        '''),
        parameters: {'u': c.username, 'r': c.role, 'id': c.sessionId},
      );
      await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'revoke_other_sessions',
          payload: {'count': r.length});
      return r.length;
    });
    return _json({'ok': true, 'revoked': n});
  }

  // ------------------------------------------------------------------ reads

  Future<Response> _me(Request req, TokenClaims c) async {
    final out = <String, dynamic>{
      'ok': true,
      'role': c.role,
      'username': c.username,
      'displayName': c.displayName,
    };
    if (c.isClient && c.meterId != null) {
      final m = await _loadMeter(pool, c.meterId!);
      out['meter'] = _publicMeter(m.toJson());
    }
    return _json(out);
  }

  Future<Response> _settings(Request req, TokenClaims c) async {
    final r = await pool.execute('SELECT doc::text FROM store_settings WHERE id = 1');
    final doc = jsonDecode(r.first[0] as String) as Map<String, dynamic>;
    final Map<String, dynamic> out;
    if (c.isAdmin) {
      out = Map<String, dynamic>.from(doc)..removeWhere((k, _) => _secretStoreKeys.contains(k));
      // هل عند المالك رمز استعادة؟ (بدون كشف الرمز)
      out['ownerRecoveryCode'] =
          (doc['ownerRecoveryCode'] ?? '').toString().isNotEmpty ? 'SET' : '';
      for (final key in ['adminAccounts', 'staffAccounts']) {
        final list = (out[key] as List?) ?? const [];
        out[key] = [
          for (final a in list)
            Map<String, dynamic>.from(a as Map)
              ..remove('password')
              ..remove('pin')
        ];
      }
    } else {
      out = {for (final k in _publicStoreKeys) if (doc.containsKey(k)) k: doc[k]};
    }
    return _json({'ok': true, 'settings': out});
  }

  Future<Response> _listMeters(Request req, TokenClaims c) async {
    if (c.isClient) throw ApiError(403, 'غير مسموح.');
    final since = int.tryParse(req.url.queryParameters['since'] ?? '') ?? 0;
    // النسخ القديمة من التطبيق ما تفهم «انشال»، فنرسل لها مثل قبل
    final tombstones = req.url.queryParameters['v'] == '2';
    final rows = await pool.execute(
      Sql.named('SELECT id, rev, doc::text FROM meters WHERE rev > @s ORDER BY rev'),
      parameters: {'s': since},
    );
    var maxRev = since;
    final list = <Map<String, dynamic>>[];
    for (final r in rows) {
      final rev = r[1] as int;
      if (rev > maxRev) maxRev = rev;
      final doc = jsonDecode(r[2] as String) as Map<String, dynamic>;
      // الأرشيف للمالك والمسؤول: الموظف يوصله إن العداد انشال من قائمته
      if (tombstones && !c.isAdmin && doc['isArchived'] == true) {
        list.add({'id': r[0], 'rev': rev, 'removed': true});
        continue;
      }
      list.add({'id': r[0], 'rev': rev, 'doc': c.isStaff ? _staffMeter(doc) : _publicMeter(doc)});
    }
    final gone = !tombstones
        ? const <ResultRow>[]
        : await pool.execute(
            Sql.named('SELECT id, rev FROM deleted_meters WHERE rev > @s ORDER BY rev'),
            parameters: {'s': since},
          );
    for (final r in gone) {
      final rev = r[1] as int;
      if (rev > maxRev) maxRev = rev;
      list.add({'id': r[0], 'rev': rev, 'removed': true});
    }
    return _json({'ok': true, 'rev': maxRev, 'meters': list});
  }

  Future<Response> _getMeter(Request req, TokenClaims c, String id) async {
    if (c.isClient && c.meterId != id) throw ApiError(403, 'غير مسموح.');
    final m = await _loadMeter(pool, id);
    if (m.isArchived && c.isStaff) {
      throw ApiError(404, 'العداد غير موجود.');
    }
    return _json({
      'ok': true,
      'meter': c.isStaff ? _staffMeter(m.toJson()) : _publicMeter(m.toJson()),
    });
  }

  Future<Response> _events(Request req, TokenClaims c) async {
    if (!c.isAdmin) throw ApiError(403, 'غير مسموح.');
    final limit = (int.tryParse(req.url.queryParameters['limit'] ?? '') ?? 100).clamp(1, 500);
    // تحركات المالك ما تظهر في سجلات المسؤولين
    final rows = await pool.execute(
      Sql.named(c.isOwner
          ? 'SELECT id, at_text, actor, role, type, meter_id, payload::text FROM events ORDER BY id DESC LIMIT @l'
          : "SELECT id, at_text, actor, role, type, meter_id, payload::text FROM events WHERE role <> 'owner' ORDER BY id DESC LIMIT @l"),
      parameters: {'l': limit},
    );
    return _json({
      'ok': true,
      'events': [
        for (final r in rows)
          {
            'id': r[0],
            'at': r[1],
            'actor': r[2],
            'role': r[3],
            'type': r[4],
            'meterId': r[5],
            'payload': jsonDecode(r[6] as String),
          }
      ],
    });
  }

  Future<Response> _verify(Request req, TokenClaims c) async {
    if (!c.isOwner) throw ApiError(403, 'للمالك فقط.');
    final broken = await verifyEventChain(pool);
    return _json({'ok': broken == null, 'brokenAt': broken});
  }

  // --------------------------------------------------------------- commands

  Future<Response> _command(Request req, TokenClaims c, String type) async {
    final b = await _body(req);
    final opId = (b['opId'] ?? '').toString();
    if (opId.length < 8 || opId.length > 100) {
      throw ApiError(400, 'رقم العملية (opId) مطلوب.');
    }
    final out = await pool.runTx((tx) async {
      final ins = await tx.execute(
        Sql.named('''
          INSERT INTO processed_ops (op_id, actor, result) VALUES (@op, @a, '{}'::jsonb)
          ON CONFLICT DO NOTHING RETURNING op_id
        '''),
        parameters: {'op': opId, 'a': c.actorLabel},
      );
      if (ins.isEmpty) {
        final prev = await tx.execute(
          Sql.named('SELECT result::text, actor FROM processed_ops WHERE op_id = @op'),
          parameters: {'op': opId},
        );
        // رقم عملية شخص ثاني: ما نرجّع نتيجته
        if (prev.first[1] != c.actorLabel) throw ApiError(409, 'رقم العملية مستخدم.');
        return {
          ...(jsonDecode(prev.first[0] as String) as Map<String, dynamic>),
          'replayed': true,
        };
      }
      if (type != 'change_password' && await _mustChange(tx, c)) {
        throw ApiError(403, 'غيّر كلمة المرور المؤقتة أولاً.');
      }
      // رمز التحقق إجباري للمالك والمسؤول: بدونه ما فيه عمليات
      if (strictAuth && c.isAdmin && !_pinFree.contains(type) && !await _hasPin(tx, c)) {
        throw ApiError(403, 'فعّل رمز التحقق (PIN) لحسابك أولاً.');
      }
      final result = await _run(tx, c, type, b);
      await tx.execute(
        Sql.named('UPDATE processed_ops SET result = @r::jsonb WHERE op_id = @op'),
        parameters: {'r': jsonEncode(result), 'op': opId},
      );
      return {...result, 'replayed': false};
    });
    if (out['replayed'] == false) _bumpChanges();
    if (c.isStaff) _staffView(out);
    return _json({'ok': true, ...out});
  }

  // عمليات مسموحة قبل ما يحط المالك أو المسؤول رمز التحقق
  static const _pinFree = {'change_password', 'set_my_pin', 'publish_release'};

  Future<bool> _hasPin(TxSession tx, TokenClaims c) async {
    final store = await _loadStore(tx);
    if (c.isOwner) return store.adminTwoFactorEnabled && store.adminTwoFactorPin.isNotEmpty;
    for (final a in store.adminAccounts) {
      if (a.username == c.username) return a.pin.isNotEmpty;
    }
    return false;
  }

  /// المالك أو المسؤول يحط رمز التحقق (أو يغيّره) بكلمة مروره الحالية
  Future<Map<String, dynamic>> _setMyPin(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final pin = (b['pin'] ?? '').toString().trim();
    final pw = (b['password'] ?? '').toString();
    if (!RegExp(r'^[0-9]{4,6}$').hasMatch(pin)) throw ApiError(400, 'رمز التحقق 4 إلى 6 أرقام.');
    if (RegExp(r'^(.)\1+$').hasMatch(pin) || '01234567890'.contains(pin) || '09876543210'.contains(pin)) {
      throw ApiError(400, 'رمز التحقق سهل، اختر أرقام ثانية.');
    }
    if ((_pwGuesses[c.sessionId] ?? 0) >= 5) {
      await pool.execute(Sql.named('UPDATE sessions SET revoked = true WHERE id = @id'),
          parameters: {'id': c.sessionId});
      throw ApiError(401, 'محاولات خاطئة كثيرة. سجّل الدخول من جديد.');
    }
    final store = await _loadStore(tx, lock: true);
    var ok = false;
    if (c.isOwner) {
      if (PasswordSecurityUtil.verifyPassword(pw, store.adminPassword)) {
        store.adminTwoFactorPin = PasswordSecurityUtil.hashPassword(pin);
        store.adminTwoFactorEnabled = true;
        ok = true;
      }
    } else {
      for (final a in store.adminAccounts) {
        if (a.username == c.username && PasswordSecurityUtil.verifyPassword(pw, a.password)) {
          a.pin = PasswordSecurityUtil.hashPassword(pin);
          ok = true;
        }
      }
    }
    if (!ok) {
      _pwGuesses[c.sessionId] = (_pwGuesses[c.sessionId] ?? 0) + 1;
      throw ApiError(403, 'كلمة المرور غير صحيحة.');
    }
    await _saveStore(tx, store);
    // الجوالات الثانية المفتوحة على الحساب تطلع
    await _revokeAll(tx, c.role, c.username, except: c.sessionId);
    await appendEvent(tx, actor: c.actorLabel, role: c.role, type: 'set_pin', payload: {});
    return {'pinSet': true};
  }

  // المحصّل يستلم القراءات والأماكن بس: لا مبالغ ولا محافظ ولا جوالات ولا ملاحظات
  static const _staffMeterKeys = {
    'id', 'clientName', 'meterUsername', 'meterNumber', 'previousReading',
    'currentReading', 'billedMonths', 'createdMonth', 'createdAt',
    'monthPreviousReadings', 'monthCurrentReadings', 'meterResetStartReadings',
    'meterCarryOverConsumption', 'replacementNotes', 'physicalDeviceSerial',
    'meterNumberHistory', 'accountNumber', 'zoneName', 'squareName', 'isArchived',
  };

  static Map<String, dynamic> _staffMeter(Map<String, dynamic> doc) =>
      {for (final e in doc.entries) if (_staffMeterKeys.contains(e.key)) e.key: e.value};

  /// يقص نتيجة العملية للمحصّل (لو فيها عداد)
  static void _staffView(Map<String, dynamic> out) {
    final m = out['meter'];
    if (m is Map && m['doc'] is Map) {
      out['meter'] = {...m, 'doc': _staffMeter(Map<String, dynamic>.from(m['doc'] as Map))};
    }
  }

  static String _str(Map<String, dynamic> b, String k, {bool required = true}) {
    final v = (b[k] ?? '').toString().trim();
    if (required && v.isEmpty) throw ApiError(400, 'الحقل $k مطلوب.');
    return v;
  }

  static double _num(Map<String, dynamic> b, String k) {
    final v = b[k];
    final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    if (d == null || d.isNaN || d.isInfinite) throw ApiError(400, 'الحقل $k رقم غير صالح.');
    return d;
  }

  static String _month(Map<String, dynamic> b, String k) {
    final m = _str(b, k);
    if (monthSortRank(m) == null) throw ApiError(400, 'الشهر غير صالح: $m');
    return m;
  }

  /// يطلّع الحساب من كل الجوالات (ما عدا الجلسة [except] إن وُجدت)
  Future<void> _revokeAll(TxSession tx, String role, String username, {String? except}) =>
      tx.execute(
        Sql.named('''
          UPDATE sessions SET revoked = true
          WHERE role = @r AND lower(username) = lower(@u) AND NOT revoked AND id <> @x
        '''),
        parameters: {'r': role, 'u': username, 'x': except ?? ''},
      );

  /// ما نقبل فواتير لشهور بعيدة في المستقبل (شهر قراءة لاحق يقفل الشهور اللي قبله)
  static void _notFutureMonth(String month) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    final limit = now.year * 12 + (now.month - 1) + 1; // الشهر الحالي + شهر سماح
    final rank = monthSortRank(month);
    if (rank != null && rank > limit) {
      throw ApiError(400, 'ما يصير تسجيل شهر $month لأنه في المستقبل.');
    }
  }

  /// هل صاحب الجلسة لسا على كلمة مؤقتة؟
  Future<bool> _mustChange(TxSession tx, TokenClaims c) async {
    if (c.isClient) {
      final m = await _loadMeter(tx, c.meterId!);
      return !m.passwordChanged;
    }
    final store = await _loadStore(tx);
    if (c.isOwner) return !store.ownerPasswordChanged;
    final u = c.username.trim().toLowerCase();
    if (c.isStaff) {
      for (final st in store.staffAccounts) {
        if (st.username.trim().toLowerCase() == u) return !st.passwordChanged;
      }
      return false;
    }
    for (final a in store.adminAccounts) {
      if (a.username.trim().toLowerCase() == u) return !a.passwordChanged;
    }
    return false;
  }

  void _need(bool ok) {
    if (!ok) throw ApiError(403, 'لا تملك صلاحية هذه العملية.');
  }

  Future<Map<String, dynamic>> _run(
      TxSession tx, TokenClaims c, String type, Map<String, dynamic> b) async {
    switch (type) {
      case 'create_meter':
        _need(c.isAdmin);
        return _createMeter(tx, c, b);
      case 'record_reading':
        _need(c.isAdmin || c.isStaff);
        return _recordReading(tx, c, b);
      case 'pay':
        // العميل يسدد من محفظته لعداده فقط
        _need(c.isAdmin ||
            (c.isClient && b['fromWallet'] == true && b['meterId'] == c.meterId));
        return _pay(tx, c, b);
      case 'set_month_fees':
        _need(c.isAdmin);
        return _setFees(tx, c, b);
      case 'set_unit_price':
        _need(c.isAdmin);
        return _setUnitPrice(tx, c, b);
      case 'archive_meter':
        // المالك والمسؤول يأرشفون ويسترجعون؛ الحذف النهائي للمالك بس
        _need(c.isAdmin);
        return _archive(tx, c, b);
      case 'change_password':
        return _changePassword(tx, c, b);
      case 'set_my_pin':
        _need(c.isAdmin);
        return _setMyPin(tx, c, b);
      case 'replace_meter':
        _need(c.isAdmin);
        return _replaceMeter(tx, c, b);
      case 'restore_meter':
        _need(c.isAdmin);
        return _restore(tx, c, b);
      case 'cancel_month_payments':
        // المسؤول يلغي مباشرة (ينسجل في السجل، والعميل يشوف فاتورته رجعت غير مسددة)
        _need(c.isAdmin);
        return _cancelPayments(tx, c, b);
      case 'patch_meter':
        return _patchMeter(tx, c, b);
      case 'patch_settings':
        _need(c.isAdmin);
        return _patchSettings(tx, c, b);
      case 'save_staff':
        _need(c.isAdmin);
        return _saveStaff(tx, c, b);
      case 'delete_staff':
        _need(c.isOwner);
        return _deleteStaff(tx, c, b);
      case 'save_expense':
        _need(c.isAdmin);
        return _saveExpense(tx, c, b);
      case 'delete_expense':
        _need(c.isAdmin);
        return _deleteExpense(tx, c, b);
      case 'upload_expense_image':
        _need(c.isAdmin);
        return _uploadExpenseImage(tx, c, b);
      case 'save_announcement':
        _need(c.isAdmin);
        return _saveAnnouncement(tx, c, b);
      case 'end_announcement':
        _need(c.isAdmin);
        return _endAnnouncement(tx, c, b);
      case 'set_recovery_code':
        _need(c.isClient || c.isOwner);
        return _setRecoveryCode(tx, c, b);
      case 'reset_client_password':
        _need(c.isAdmin);
        return _resetClientPassword(tx, c, b);
      case 'set_invoice_start':
        _need(c.isOwner);
        return _setInvoiceStart(tx, c, b);
      case 'create_report':
        _need(c.isClient);
        return _createReportCmd(tx, c, b);
      case 'update_report':
        _need(c.isAdmin);
        return _updateReport(tx, c, b);
      case 'dismiss_account':
        return _dismissAccount(tx, c, b, true);
      case 'restore_account':
        return _dismissAccount(tx, c, b, false);
      case 'request_approval':
        _need(c.role == 'admin');
        return _requestApproval(tx, c, b);
      case 'decide_approval':
        _need(c.isOwner);
        return _decideApproval(tx, c, b);
      case 'delete_meter':
        _need(c.isOwner);
        return _deleteMeter(tx, c, b);
      case 'wipe_test_data':
        _need(c.isOwner);
        return _wipeTestData(tx, c, b);
      case 'publish_release':
        _need(c.isOwner);
        return _publishRelease(tx, c, b);
      case 'unpublish_release':
        _need(c.isOwner);
        return _unpublishRelease(tx, c, b);
      case 'archive_release':
        _need(c.isOwner);
        return _setReleaseArchived(tx, c, b, true);
      case 'unarchive_release':
        _need(c.isOwner);
        return _setReleaseArchived(tx, c, b, false);
      case 'delete_release':
        _need(c.isOwner);
        return _deleteRelease(tx, c, b);
      case 'save_admin':
        _need(c.isAdmin);
        return _saveAdmin(tx, c, b);
      case 'submit_deposit':
        _need(c.isClient);
        return _submitDeposit(tx, c, b);
      case 'confirm_deposit':
        _need(c.isAdmin);
        return _decideDeposit(tx, c, b, true);
      case 'reject_deposit':
        _need(c.isAdmin);
        return _decideDeposit(tx, c, b, false);
      default:
        throw ApiError(404, 'عملية غير معروفة: $type');
    }
  }

  Future<Map<String, dynamic>> _createMeter(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final number = _str(b, 'meterNumber');
    if (!RegExp(r'^\d{1,20}$').hasMatch(number)) {
      throw ApiError(400, 'رقم العداد أرقام فقط.');
    }
    final name = _str(b, 'clientName');
    final exists = await tx.execute(
      Sql.named('SELECT 1 FROM meters WHERE meter_number = @n'),
      parameters: {'n': number},
    );
    if (exists.isNotEmpty) throw ApiError(409, 'رقم العداد $number موجود مسبقاً.');
    final store = await _loadStore(tx);
    final opening = b.containsKey('openingBalance') ? _num(b, 'openingBalance') : 0.0;
    if (opening < 0) throw ApiError(400, 'الرصيد السابق لا يكون سالباً.');
    final pass = _str(b, 'password', required: false);
    if (!PasswordSecurityUtil.isHashed(pass) && pass.length < 4) {
      throw ApiError(400, 'كلمة مرور مؤقتة للعميل مطلوبة (4 أحرف على الأقل).');
    }
    final wantedId = _str(b, 'id', required: false);
    if (wantedId.isNotEmpty) {
      if (!RegExp(r'^[A-Za-z0-9_\-]{4,64}$').hasMatch(wantedId)) {
        throw ApiError(400, 'معرّف العداد غير صالح.');
      }
      final dup = await tx.execute(Sql.named('SELECT 1 FROM meters WHERE id = @id'),
          parameters: {'id': wantedId});
      if (dup.isNotEmpty) throw ApiError(409, 'معرّف العداد موجود مسبقاً.');
    }
    final m = MeterRecord(
      id: wantedId.isNotEmpty ? wantedId : newId('MTR'),
      clientName: name,
      meterUsername: number,
      meterNumber: number,
      phone: _str(b, 'phone', required: false),
      password: PasswordSecurityUtil.isHashed(pass)
          ? pass
          : PasswordSecurityUtil.hashPassword(pass),
      tariffPerUnit: store.defaultUnitPrice,
      billedMonths: [],
    )
      ..zoneName = _str(b, 'zoneName', required: false)
      ..squareName = _str(b, 'squareName', required: false)
      ..accountNumber = _str(b, 'accountNumber', required: false)
      ..email = _str(b, 'email', required: false)
      ..physicalDeviceSerial = _str(b, 'physicalDeviceSerial', required: false)
      ..createdMonth = _str(b, 'createdMonth', required: false)
      ..collectorName = _str(b, 'collectorName', required: false)
      ..collectorPhone = _str(b, 'collectorPhone', required: false)
      ..invoiceNote = _str(b, 'invoiceNote', required: false)
      ..disconnectionWarning = b['disconnectionWarning'] == true
      ..openingBalance = opening;
    // القراءة الابتدائية للعداد (قبل أول فاتورة)
    if (b.containsKey('previousReading')) {
      final prev = _num(b, 'previousReading');
      if (prev < 0) throw ApiError(400, 'القراءة السابقة لا تكون سالبة.');
      m.previousReading = prev;
      final rm = _str(b, 'readingMonth', required: false);
      if (rm.isNotEmpty && monthSortRank(rm) != null) {
        m.monthPreviousReadings[rm] = prev;
      }
    }
    await tx.execute(
      Sql.named(
          'INSERT INTO meters (id, meter_number, doc) VALUES (@id, @n, @doc::jsonb)'),
      parameters: {'id': m.id, 'n': number, 'doc': jsonEncode(m.toJson())},
    );
    await tx.execute(Sql.named('DELETE FROM deleted_meters WHERE id = @id'),
        parameters: {'id': m.id});
    final ev = await appendEvent(tx,
        actor: c.actorLabel,
        role: c.role,
        type: 'create_meter',
        meterId: m.id,
        payload: {'meterNumber': number, 'clientName': name, 'openingBalance': opening});
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  Future<Map<String, dynamic>> _recordReading(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    final month = _month(b, 'month');
    final reading = _num(b, 'reading');
    _notFutureMonth(month);
    // الإعدادات أول ثم العداد (نفس الترتيب في كل مكان حتى ما تتعارض العمليات)
    final store = await _loadStore(tx, lock: true);
    final m = await _loadMeter(tx, id, lock: true);
    if (m.isArchived) throw ApiError(409, 'العداد مؤرشف. استعِده أول من أرشيف العدادات.');
    final oldReading = m.monthCurrentReadings[month];
    // القراءة بعد الحفظ = فاتورة طلعت للعميل: ما تتعدل من أي أحد. الجديد للشهور الجديدة بس
    if (oldReading != null) {
      throw ApiError(409, 'قراءة $month محفوظة وفاتورتها طلعت للعميل، وما تتعدل.');
    }
    var phone = '';
    if (c.isStaff) {
      for (final s in store.staffAccounts) {
        if (s.username == c.username) phone = s.phone;
      }
    }
    final err = m.recordReading(month, reading,
        tariff: store.defaultUnitPrice,
        collectorName: c.isOwner ? store.adminDisplayName : c.displayName,
        collectorPhone: phone);
    if (err != null) throw ApiError(409, err);
    final ev = await appendEvent(tx,
        actor: c.actorLabel,
        role: c.role,
        type: 'record_reading',
        meterId: id,
        payload: {
          'month': month,
          'reading': reading,
          if (oldReading != null && oldReading != reading) 'oldReading': oldReading,
          'unitPrice': store.defaultUnitPrice,
          'amount': m.amountForMonth(month),
          'invoiceNumber': await _assignInvoiceNumber(tx, store, m, month),
        });
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  Future<Map<String, dynamic>> _pay(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    final amount = _money(b, 'amount');
    final month = _str(b, 'month', required: false);
    final fromWallet = b['fromWallet'] == true;
    final method = fromWallet ? 'wallet' : _str(b, 'method', required: false);
    final m = await _loadMeter(tx, id, lock: true);
    final List<Map<String, dynamic>> parts;
    try {
      parts = m.applyPayment(amount,
          preferKey: month.isEmpty ? null : month,
          method: method.isEmpty ? 'cash' : method,
          by: c.actorLabel,
          fromWallet: fromWallet);
    } on StateError catch (e) {
      throw ApiError(409, e.message);
    }
    final ev = await appendEvent(tx,
        actor: c.actorLabel,
        role: c.role,
        type: 'pay',
        meterId: id,
        payload: {
          'amount': amount,
          'fromWallet': fromWallet,
          'method': method,
          'parts': parts,
          'walletAfter': m.walletBalance,
        });
    return {'parts': parts, 'meter': await _saveMeter(tx, m, ev)};
  }

  Future<Map<String, dynamic>> _setFees(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    final month = _month(b, 'month');
    _notFutureMonth(month);
    final sub = _num(b, 'sub');
    final other = _num(b, 'other');
    final store = await _loadStore(tx, lock: true);
    final m = await _loadMeter(tx, id, lock: true);
    try {
      m.setMonthFees(month, sub: sub, other: other);
    } on StateError catch (e) {
      throw ApiError(409, e.message);
    }
    await _assignInvoiceNumber(tx, store, m, month);
    final ev = await appendEvent(tx,
        actor: c.actorLabel,
        role: c.role,
        type: 'set_month_fees',
        meterId: id,
        payload: {'month': month, 'sub': sub, 'other': other});
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  Future<Map<String, dynamic>> _setUnitPrice(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final price = _num(b, 'price');
    if (price <= 0) throw ApiError(400, 'سعر الوحدة يجب أن يكون أكبر من صفر.');
    final store = await _loadStore(tx, lock: true);
    final old = store.defaultUnitPrice;
    store.defaultUnitPrice = price;
    await _saveStore(tx, store);
    await appendEvent(tx,
        actor: c.actorLabel,
        role: c.role,
        type: 'set_unit_price',
        payload: {'old': old, 'new': price});
    return {'unitPrice': price};
  }

  Future<Map<String, dynamic>> _archive(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    final m = await _loadMeter(tx, id, lock: true);
    if (m.isArchived) throw ApiError(409, 'العداد مؤرشف من قبل.');
    m.isArchived = true;
    m.archivedAt = DateTime.now().toUtc().toIso8601String();
    m.archivedBy = c.actorLabel;
    final ev = await appendEvent(tx,
        actor: c.actorLabel,
        role: c.role,
        type: 'archive_meter',
        meterId: id,
        payload: {'meterNumber': m.meterNumber, 'clientName': m.clientName});
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  Future<Map<String, dynamic>> _changePassword(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final oldP = (b['oldPassword'] ?? '').toString();
    final newP = (b['newPassword'] ?? '').toString().trim();
    if (newP.length < 4) throw ApiError(400, 'كلمة المرور 4 أحرف على الأقل.');
    if (!c.isClient) {
      final problem = staffPasswordProblem(newP);
      if (problem != null) throw ApiError(400, problem);
    }
    if (DawadiyaStore.knownDefaultPasswords.contains(newP)) {
      throw ApiError(400, 'كلمة المرور هذي سهلة ومعروفة، اختر غيرها.');
    }
    // الكلمة الحالية مطلوبة دايماً: جوال مفتوح أو جلسة مسروقة ما تكفي لتغيير الكلمة
    if (oldP.isEmpty) throw ApiError(400, 'اكتب كلمة المرور الحالية.');
    // تخمين الكلمة الحالية من جلسة مفتوحة: بعد 5 أغلاط الجلسة تنقفل
    if ((_pwGuesses[c.sessionId] ?? 0) >= 5) {
      // برّا المعاملة: الخطأ يرجّع المعاملة، والقفل لازم يبقى
      await pool.execute(Sql.named('UPDATE sessions SET revoked = true WHERE id = @id'),
          parameters: {'id': c.sessionId});
      throw ApiError(401, 'محاولات خاطئة كثيرة. سجّل الدخول من جديد.');
    }
    if (oldP == newP) {
      throw ApiError(400, 'اختر كلمة مرور جديدة غير الحالية.');
    }
    if (c.isClient) {
      final m = await _loadMeter(tx, c.meterId!, lock: true);
      final problem = clientPasswordProblem(newP, meterNumber: m.meterNumber, phone: m.phone);
      if (problem != null) throw ApiError(400, problem);
      if (!PasswordSecurityUtil.verifyPassword(oldP, m.password)) {
        _pwGuesses[c.sessionId] = (_pwGuesses[c.sessionId] ?? 0) + 1;
        throw ApiError(403, 'كلمة المرور الحالية غير صحيحة.');
      }
      m.password = PasswordSecurityUtil.hashPassword(newP);
      m.passwordChanged = true;
      await _revokeAll(tx, 'client', m.meterNumber, except: c.sessionId);
      final ev = await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'change_password',
          meterId: m.id, payload: {});
      await _saveMeter(tx, m, ev);
      return {'changed': true};
    }
    final store = await _loadStore(tx, lock: true);
    var ok = false;
    bool match(String stored) => PasswordSecurityUtil.verifyPassword(oldP, stored);
    if (c.isOwner) {
      if (match(store.adminPassword)) {
        store.adminPassword = PasswordSecurityUtil.hashPassword(newP);
        store.ownerPasswordChanged = true;
        ok = true;
      }
    } else if (c.role == 'admin') {
      for (final a in store.adminAccounts) {
        if (a.username == c.username && match(a.password)) {
          a.password = PasswordSecurityUtil.hashPassword(newP);
          a.passwordChanged = true;
          ok = true;
        }
      }
    } else if (c.isStaff) {
      for (final s in store.staffAccounts) {
        if (s.username == c.username && match(s.password)) {
          s.password = PasswordSecurityUtil.hashPassword(newP);
          s.passwordChanged = true;
          ok = true;
        }
      }
    }
    if (!ok) {
      _pwGuesses[c.sessionId] = (_pwGuesses[c.sessionId] ?? 0) + 1;
      throw ApiError(403, 'كلمة المرور الحالية غير صحيحة.');
    }
    await _saveStore(tx, store);
    // الكلمة تغيّرت: أي جوال ثاني مفتوح على الحساب يطلع
    await _revokeAll(tx, c.role, c.username, except: c.sessionId);
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'change_password', payload: {});
    return {'changed': true};
  }

  // ------------------------------------------------- more commands

  Future<Map<String, dynamic>> _replaceMeter(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    final m = await _loadMeter(tx, id, lock: true);
    final fromMonth = _month(b, 'fromMonth');
    final unreadable = b['oldMeterUnreadable'] == true;
    final oldFinal = b['oldFinalReading'] == null ? null : _num(b, 'oldFinalReading');
    try {
      m.replaceMeterDevice(
        newDeviceSerial: _str(b, 'newDeviceSerial'),
        startReading: _num(b, 'startReading'),
        fromMonth: fromMonth,
        by: c.actorLabel,
        oldFinalReading: oldFinal,
        oldMeterUnreadable: unreadable,
        note: _str(b, 'note', required: false),
      );
    } on StateError catch (e) {
      throw ApiError(409, e.message);
    }
    final ev = await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'replace_meter', meterId: id,
        payload: {
          'fromMonth': fromMonth,
          'oldFinalReading': oldFinal,
          'oldMeterUnreadable': unreadable,
          'startReading': b['startReading'],
          'newDeviceSerial': b['newDeviceSerial'],
        });
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  Future<Map<String, dynamic>> _restore(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    final m = await _loadMeter(tx, id, lock: true);
    if (!m.isArchived) throw ApiError(409, 'العداد مو مؤرشف.');
    m.isArchived = false;
    m.archivedAt = '';
    m.archivedBy = '';
    final ev = await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'restore_meter', meterId: id,
        payload: {'meterNumber': m.meterNumber, 'clientName': m.clientName});
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  Future<Map<String, dynamic>> _cancelPayments(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    final month = _month(b, 'month');
    final m = await _loadMeter(tx, id, lock: true);
    final amount = m.paidForMonth(month);
    final err = m.cancelMonthPayments(month);
    if (err != null) throw ApiError(409, err);
    final ev = await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'cancel_month_payments',
        meterId: id, payload: {'month': month, 'amount': amount});
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  // حقول العداد التي ليست مالية (المال لا يتغير إلا بالعمليات المخصصة)
  static const _adminMeterKeys = {
    'clientName', 'meterUsername', 'phone', 'email', 'invoiceNote',
    'monthNotes', 'notifications', 'avatarPreset', 'monthAlerts',
    'accountNumber', 'zoneName', 'squareName', 'collectorName',
    'collectorPhone', 'disconnectionWarning', 'physicalDeviceSerial',
    'receiptSerial',
  };
  static const _clientMeterKeys = {'phone', 'email', 'avatarPreset', 'notifications'};

  Future<Map<String, dynamic>> _patchMeter(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    if (c.isClient && c.meterId != id) throw ApiError(403, 'غير مسموح.');
    if (c.isStaff) throw ApiError(403, 'لا تملك صلاحية هذه العملية.');
    final fields = b['fields'];
    if (fields is! Map) throw ApiError(400, 'الحقول مطلوبة.');
    final allowed = c.isClient ? _clientMeterKeys : _adminMeterKeys;
    final m = await _loadMeter(tx, id, lock: true);
    final doc = m.toJson();
    final changed = <String>[];
    for (final e in fields.entries) {
      final k = e.key.toString();
      if (k == 'password' && c.isOwner) {
        final v = (e.value ?? '').toString();
        if (PasswordSecurityUtil.isHashed(v)) {
          doc['password'] = v;
        } else if (v.length >= 4) {
          doc['password'] = PasswordSecurityUtil.hashPassword(v);
        } else {
          throw ApiError(400, 'كلمة المرور 4 أحرف على الأقل.');
        }
        doc['passwordChanged'] = false;
        changed.add(k);
        continue;
      }
      if (!allowed.contains(k)) {
        throw ApiError(403, 'لا يمكن تعديل الحقل "$k" بهذه الطريقة.');
      }
      if (k == 'meterUsername' || k == 'clientName') {
        if ((e.value ?? '').toString().trim().isEmpty) {
          throw ApiError(400, 'الحقل $k لا يكون فارغاً.');
        }
      }
      doc[k] = e.value;
      changed.add(k);
    }
    final MeterRecord updated;
    try {
      updated = MeterRecord.fromJson(doc);
    } catch (_) {
      throw ApiError(400, 'بيانات غير صالحة.');
    }
    final ev = await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'patch_meter', meterId: id,
        payload: {'fields': changed});
    return {'meter': await _saveMeter(tx, updated, ev)};
  }

  // حسابات التحويل يغيّرها المسؤول (هو المسؤول عنها)، وكل تغيير يوصل المالك فوراً
  static const _adminSettingKeys = {
    'invoicePhonesHistory', 'debtAlertEnabled', 'debtAlertText',
    'debtAlertThreshold', 'kuraimiAccount', 'jaibWalletAccount',
    'customPaymentAccount', 'supportConfig',
  };
  static const _ownerSettingKeys = {
    'adminDisplayName', 'adminEmail', 'adminPhone', 'adminTwoFactorEnabled',
    'adminTwoFactorPin',
  };
  // تغييرها يوصل تنبيه بالقيمة القديمة والجديدة
  static const _watchedSettingKeys = {
    'kuraimiAccount', 'jaibWalletAccount', 'customPaymentAccount', 'supportConfig',
    'adminTwoFactorEnabled',
  };

  Future<Map<String, dynamic>> _patchSettings(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final fields = b['fields'];
    if (fields is! Map) throw ApiError(400, 'الحقول مطلوبة.');
    final store = await _loadStore(tx, lock: true);
    final doc = _storeDoc(store);
    final changed = <String>[];
    final watched = <String, dynamic>{};
    for (final e in fields.entries) {
      final k = e.key.toString();
      final ok = _adminSettingKeys.contains(k) ||
          (c.isOwner && _ownerSettingKeys.contains(k));
      if (!ok) throw ApiError(403, 'لا يمكن تعديل "$k" بهذه الطريقة.');
      if (k == 'adminTwoFactorPin' &&
          !PasswordSecurityUtil.isHashed((e.value ?? '').toString())) {
        throw ApiError(400, 'رمز التحقق يُرسل مشفّراً.');
      }
      if (_watchedSettingKeys.contains(k) && jsonEncode(doc[k]) != jsonEncode(e.value)) {
        watched[k] = {'old': doc[k], 'new': e.value};
      }
      doc[k] = e.value;
      changed.add(k);
    }
    if (doc['adminTwoFactorEnabled'] == true &&
        (doc['adminTwoFactorPin'] ?? '').toString().isEmpty) {
      throw ApiError(400, 'حط رمز التحقق (PIN) قبل تفعيل التحقق بخطوتين.');
    }
    final DawadiyaStore updated;
    try {
      updated = DawadiyaStore.fromJson(doc);
    } catch (_) {
      throw ApiError(400, 'بيانات غير صالحة.');
    }
    await _saveStore(tx, updated);
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'patch_settings',
        payload: {'fields': changed, if (watched.isNotEmpty) 'watched': watched});
    return {'changed': changed};
  }

  static String _acceptPassword(String v, String current) {
    if (v.isEmpty) return current;
    if (PasswordSecurityUtil.isHashed(v)) return v;
    if (v.length < 4) throw ApiError(400, 'كلمة المرور 4 أحرف على الأقل.');
    return PasswordSecurityUtil.hashPassword(v);
  }

  Future<Map<String, dynamic>> _saveStaff(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final raw = b['staff'];
    if (raw is! Map) throw ApiError(400, 'بيانات الموظف مطلوبة.');
    final incoming = StaffAccount.fromJson(Map<String, dynamic>.from(raw));
    final username = incoming.username.trim();
    if (username.isEmpty || incoming.name.trim().isEmpty) {
      throw ApiError(400, 'اسم الموظف واسم المستخدم مطلوبان.');
    }
    final store = await _loadStore(tx, lock: true);
    final i = store.staffAccounts
        .indexWhere((s) => s.username.trim().toLowerCase() == username.toLowerCase());
    if (i >= 0 && store.staffAccounts[i].isDismissed) {
      throw ApiError(409, 'هذا الموظف مُقال، رجّعه من أرشيف المُقالين أول.');
    }
    // الإقالة ما تتغير إلا بأمرها الخاص
    incoming.dismissedAt = '';
    incoming.dismissedBy = '';
    final current = i >= 0 ? store.staffAccounts[i].password : '';
    incoming.password = _acceptPassword(incoming.password, current);
    if (incoming.password.isEmpty) throw ApiError(400, 'كلمة مرور الموظف مطلوبة.');
    // كلمة جديدة من المالك/المسؤول = مؤقتة، يغيّرها الموظف أول دخول
    incoming.passwordChanged = i >= 0 &&
        incoming.password == current &&
        store.staffAccounts[i].passwordChanged;
    final kick = i >= 0 &&
        (incoming.password != current || !incoming.isActive);
    if (i >= 0) {
      store.staffAccounts[i] = incoming;
    } else {
      store.staffAccounts.add(incoming);
    }
    await _saveStore(tx, store);
    // كلمة جديدة أو إيقاف: يطلع من كل الجوالات فوراً
    if (kick) await _revokeAll(tx, 'staff', username);
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'save_staff',
        payload: {'username': username, 'isActive': incoming.isActive, 'new': i < 0});
    return {'username': username};
  }

  Future<Map<String, dynamic>> _deleteStaff(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final username = _str(b, 'username');
    final store = await _loadStore(tx, lock: true);
    final before = store.staffAccounts.length;
    store.staffAccounts.removeWhere((s) => s.username == username);
    if (store.staffAccounts.length == before) throw ApiError(404, 'الموظف غير موجود.');
    await _saveStore(tx, store);
    await _revokeAll(tx, 'staff', username);
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'delete_staff',
        payload: {'username': username});
    return {'deleted': username};
  }

  /// إضافة أو تعديل مصروف صيانة واحد (بدون ما يمسح مصروفات جوال ثاني)
  Future<Map<String, dynamic>> _saveExpense(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final raw = b['expense'];
    if (raw is! Map) throw ApiError(400, 'بيانات المصروف مطلوبة.');
    final MaintenanceExpense e;
    try {
      e = MaintenanceExpense.fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      throw ApiError(400, 'بيانات المصروف غير صالحة.');
    }
    if (e.id.trim().isEmpty || e.id.length > 100) throw ApiError(400, 'رقم المصروف مطلوب.');
    if (e.itemName.trim().isEmpty) throw ApiError(400, 'اكتب ما الذي تمت صيانته.');
    if (!e.amount.isFinite || e.amount <= 0 || e.amount > 1000000000) {
      throw ApiError(400, 'مبلغ المصروف غير صحيح.');
    }
    if (((e.amount * 100) - (e.amount * 100).round()).abs() > 1e-6) {
      throw ApiError(400, 'المبلغ لا يقبل أكثر من خانتين بعد الفاصلة.');
    }
    if (e.monthKey.trim().isEmpty) throw ApiError(400, 'الشهر مطلوب.');
    final store = await _loadStore(tx, lock: true);
    final i = store.maintenanceExpenses.indexWhere((x) => x.id == e.id);
    final old = i >= 0 ? store.maintenanceExpenses[i] : null;
    if (i >= 0) {
      store.maintenanceExpenses[i] = e;
    } else {
      store.maintenanceExpenses.insert(0, e);
    }
    await _saveStore(tx, store);
    // صور انشالت من المصروف تنحذف من السيرفر
    final keep = _imageIds(e);
    await tx.execute(
      Sql.named(
          'DELETE FROM expense_images WHERE expense_id = @e AND NOT (id = ANY(@keep))'),
      parameters: {'e': e.id, 'keep': TypedValue(Type.textArray, keep)},
    );
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'save_expense',
        payload: {
          'id': e.id,
          'itemName': e.itemName,
          'amount': e.amount,
          'monthKey': e.monthKey,
          if (old != null) 'oldAmount': old.amount,
          'edit': old != null,
        });
    return {'expense': e.toJson()};
  }

  static List<String> _imageIds(MaintenanceExpense e) => [
        for (final p in [...e.replacedPartsImages, ...e.maintenanceInvoiceImages])
          if (p.startsWith('srv:')) p.substring(4),
      ];

  /// صورة صيانة مضغوطة (قطعة غيار أو فاتورة) مربوطة بمصروفها
  Future<Map<String, dynamic>> _uploadExpenseImage(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'id');
    if (!RegExp(r'^[A-Za-z0-9_\-]{4,64}$').hasMatch(id)) {
      throw ApiError(400, 'معرّف الصورة غير صالح.');
    }
    final expenseId = _str(b, 'expenseId');
    final store = await _loadStore(tx);
    if (!store.maintenanceExpenses.any((x) => x.id == expenseId)) {
      throw ApiError(404, 'المصروف غير موجود.');
    }
    final List<int> image;
    try {
      image = base64Decode((b['imageBase64'] ?? '').toString());
    } catch (_) {
      throw ApiError(400, 'الصورة غير صالحة.');
    }
    if (image.isEmpty) throw ApiError(400, 'الصورة فاضية.');
    if (image.length > 900 * 1024) throw ApiError(413, 'الصورة كبيرة جداً.');
    await tx.execute(
      Sql.named('''
        INSERT INTO expense_images (id, expense_id, image) VALUES (@id, @e, @img)
        ON CONFLICT (id) DO NOTHING
      '''),
      parameters: {'id': id, 'e': expenseId, 'img': TypedValue(Type.byteArray, image)},
    );
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'upload_expense_image',
        payload: {'id': id, 'expenseId': expenseId, 'bytes': image.length});
    return {'id': id};
  }

  Future<Response> _expenseImage(Request req, TokenClaims c, String id) async {
    if (!c.isAdmin) throw ApiError(403, 'غير مسموح.');
    final r = await pool.execute(
      Sql.named('SELECT image FROM expense_images WHERE id = @id'),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw ApiError(404, 'لا توجد صورة.');
    return Response.ok(r.first[0] as List<int>, headers: {'content-type': 'image/jpeg'});
  }

  // ------------------------------------------------------- assistant

  // محادثة الحساب: تنمسح بعد 12 ساعة من آخر رسالة
  Future<void> _cleanChats() => pool.execute('''
        DELETE FROM assistant_chats a WHERE NOT EXISTS (
          SELECT 1 FROM assistant_chats b
          WHERE b.role = a.role AND b.username = a.username
            AND b.at > now() - interval '12 hours')
      ''');

  Future<String> _sessionDevice(TokenClaims c, {bool label = false}) async {
    final r = await pool.execute(
      Sql.named('SELECT device_id, device_label FROM sessions WHERE id = @id'),
      parameters: {'id': c.sessionId},
    );
    if (r.isEmpty) return '';
    return ((label ? r.first[1] : r.first[0]) ?? '').toString();
  }

  Future<List<Map<String, dynamic>>> _chatHistory(TokenClaims c, {int limit = 60}) async {
    final myDevice = await _sessionDevice(c);
    final rows = await pool.execute(
      Sql.named('''
        SELECT at, mine, text, device_id, device_label FROM (
          SELECT * FROM assistant_chats WHERE role = @r AND username = @u
          ORDER BY id DESC LIMIT @n) x ORDER BY id
      '''),
      parameters: {'r': c.role, 'u': c.username, 'n': limit},
    );
    return [
      for (final x in rows)
        {
          'at': (x[0] as DateTime).toUtc().toIso8601String(),
          'mine': x[1],
          'text': x[2],
          if (x[1] == true && '${x[3]}' != myDevice) 'otherDevice': true,
          if (x[1] == true && '${x[3]}' != myDevice && '${x[4]}'.isNotEmpty) 'device': x[4],
        }
    ];
  }

  Future<Response> _assistantStatus(Request req, TokenClaims c) async {
    final a = assistant;
    final on = a?.config.enabled == true;
    final key = '${c.role}:${c.username}';
    await _cleanChats();
    return _json({
      'ok': true,
      'enabled': on,
      if (on) 'remaining': a!.remaining(key, c.role),
      if (on) 'limit': a!.limitFor(c.role),
      if (on && a!.limitFor(c.role) == null) 'unlimited': true,
      if (on) 'history': await _chatHistory(c),
    });
  }

  Future<Response> _assistantClear(Request req, TokenClaims c) async {
    await pool.execute(
      Sql.named('DELETE FROM assistant_chats WHERE role = @r AND username = @u'),
      parameters: {'r': c.role, 'u': c.username},
    );
    return _json({'ok': true});
  }

  /// بداية اليوم بتوقيت الرياض (UTC)
  static DateTime _riyadhDayStart(DateTime nowUtc) {
    final r = nowUtc.add(const Duration(hours: 3));
    return DateTime.utc(r.year, r.month, r.day).subtract(const Duration(hours: 3));
  }

  /// حدود شهر عربي مثل «يناير 2026» بتوقيت الرياض
  static (DateTime, DateTime)? _monthRange(String label) {
    final parts = label.trim().split(RegExp(r'\s+'));
    if (parts.length != 2) return null;
    final i = kArabicMonthNames.indexOf(parts[0]);
    final y = int.tryParse(parts[1]);
    if (i < 0 || y == null) return null;
    final from = DateTime.utc(y, i + 1, 1).subtract(const Duration(hours: 3));
    final to = DateTime.utc(y, i + 2, 1).subtract(const Duration(hours: 3));
    return (from, to);
  }

  static const _managerDbTools = {
    'collectors_performance', 'wallet_deposits', 'announcements_list', 'activity_log', 'team',
  };

  // عمليات خاصة بالمالك ما يشوفها المسؤول في السجل
  static const _ownerPrivateEvents = [
    'set_pin', 'recover_password', 'recover_failed', 'set_recovery_code', 'set_invoice_start',
    'revoke_session', 'revoke_other_sessions', 'change_password', 'decide_approval',
    'publish_release', 'unpublish_release', 'delete_release', 'wipe_test_data', 'seed_demo',
  ];

  /// أدوات الإدارة اللي تقرأ من القاعدة (المالك يشوف كل شي، والمسؤول بدون شي يخص المالك)
  Future<Map<String, dynamic>> _managerDbTool(
      TokenClaims c, DawadiyaStore store, String name, Map<String, dynamic> input) async {
    String? s(String k) {
      final v = (input[k] ?? '').toString().trim();
      return v.isEmpty ? null : v;
    }

    final hideOwner = !c.isOwner;
    switch (name) {
      case 'collectors_performance':
        final period = s('period') ?? 'today';
        final now = DateTime.now().toUtc();
        DateTime from, to;
        String? month;
        if (period == 'today' || period == 'اليوم') {
          from = _riyadhDayStart(now);
          to = now.add(const Duration(minutes: 1));
        } else {
          final rg = _monthRange(period);
          if (rg == null) return {'error': 'اكتب الشهر مثل «يناير 2026» أو today'};
          from = rg.$1;
          to = rg.$2;
          month = period;
        }
        final ownerFilter = hideOwner ? "AND e.role <> 'owner'" : '';
        final periodFilter =
            month == null ? 'e.at >= @f AND e.at < @t' : "e.payload->>'month' = @mo";
        final reads = await pool.execute(
          Sql.named('''
            SELECT e.actor, e.role, count(*),
                   array_agg(DISTINCT coalesce(m.doc->>'zoneName', '') || ' • ' || coalesce(m.doc->>'squareName', ''))
            FROM events e LEFT JOIN meters m ON m.id = e.meter_id
            WHERE e.type = 'record_reading' AND $periodFilter $ownerFilter
            GROUP BY e.actor, e.role ORDER BY count(*) DESC
          '''),
          parameters: month == null ? {'f': from, 't': to} : {'mo': month},
        );
        final pays = await pool.execute(
          Sql.named('''
            SELECT e.actor, e.role, count(*), coalesce(sum((e.payload->>'amount')::numeric), 0)
            FROM events e WHERE e.type = 'pay' AND e.at >= @f AND e.at < @t
              AND coalesce((e.payload->>'fromWallet')::boolean, false) = false $ownerFilter
            GROUP BY e.actor, e.role ORDER BY count(*) DESC
          '''),
          parameters: {'f': from, 't': to},
        );
        return {
          'period': month ?? 'اليوم',
          'readings': [
            for (final r in reads)
              {
                'by': '${r[0]}',
                'role': r[1],
                'count': r[2],
                'places': ((r[3] as List?) ?? const []).take(12).toList(),
              }
          ],
          'cashPayments': [
            for (final r in pays) {'by': '${r[0]}', 'role': r[1], 'count': r[2], 'amount': '${r[3]}'}
          ],
        };
      case 'wallet_deposits':
        final st = s('status') ?? 'pending';
        final rows = st == 'all'
            ? await pool.execute(
                'SELECT doc::text, status FROM deposits ORDER BY created_at DESC LIMIT 30')
            : await pool.execute(
                Sql.named('SELECT doc::text, status FROM deposits WHERE status = @s '
                    'ORDER BY created_at DESC LIMIT 30'),
                parameters: {'s': st},
              );
        var total = 0.0;
        final list = <Map<String, dynamic>>[];
        for (final r in rows) {
          final d = jsonDecode(r[0] as String) as Map<String, dynamic>;
          total += (d['amount'] as num?)?.toDouble() ?? 0;
          list.add({
            'client': d['clientName'], 'meter': d['meterNumber'], 'amount': d['amount'],
            'channel': d['channel'], 'receipt': d['receiptLabel'], 'date': d['timestamp'],
            'status': r[1],
            if ((d['reviewNote'] ?? '').toString().isNotEmpty) 'note': d['reviewNote'],
          });
        }
        return {
          'status': st, 'count': list.length, 'total': total.toStringAsFixed(2), 'deposits': list,
        };
      case 'announcements_list':
        final rows = await pool.execute(
            'SELECT doc::text FROM announcements ORDER BY created_at DESC LIMIT 30');
        final now = DateTime.now().toUtc();
        final out = <String, List<Map<String, dynamic>>>{
          'active': [], 'scheduled': [], 'ended': [],
        };
        for (final r in rows) {
          final a = Announcement.fromJson(jsonDecode(r[0] as String) as Map<String, dynamic>);
          final k = a.isActiveAt(now)
              ? 'active'
              : (a.endedAt.isEmpty && a.isScheduledAt(now) ? 'scheduled' : 'ended');
          out[k]!.add({
            'title': a.title,
            'kind': Announcement.kindLabels[a.kind],
            'audience': a.audienceLabel,
            if (a.startsAt.isNotEmpty) 'startsAt': a.startsAt,
            'by': hideOwner && a.createdBy == 'المالك' ? 'الإدارة' : a.createdBy,
          });
        }
        return out;
      case 'activity_log':
        final type = s('type');
        final limit = ((input['limit'] as num?)?.toInt() ?? 20).clamp(1, 40);
        final hidden = _ownerPrivateEvents.map((t) => "'$t'").join(',');
        final rows = await pool.execute(
          Sql.named('''
            SELECT at_text, actor, role, type, payload_text FROM events
            WHERE ${type == null ? 'true' : 'type = @t'}
              ${hideOwner ? "AND role <> 'owner' AND type NOT IN ($hidden)" : ''}
            ORDER BY id DESC LIMIT @n
          '''),
          parameters: {if (type != null) 't': type, 'n': limit},
        );
        return {
          'events': [
            for (final r in rows)
              {
                'at': r[0],
                'by': r[1],
                'role': r[2],
                'type': r[3],
                'details': '${r[4]}'.length > 240 ? '${r[4]}'.substring(0, 240) : '${r[4]}',
              }
          ]
        };
      case 'team':
        final roles = hideOwner ? "'staff','admin'" : "'staff','admin','owner'";
        final sessions = await pool.execute('''
          SELECT username, role, device_label FROM sessions
          WHERE NOT revoked AND expires_at > now() AND role IN ($roles)
          ORDER BY last_seen DESC LIMIT 60
        ''');
        List<String> devicesOf(String role, String u) => [
              for (final x in sessions)
                if (x[1] == role && '${x[0]}'.toLowerCase() == u.toLowerCase()) '${x[2]}'
            ];
        return {
          'collectors': [
            for (final st in store.staffAccounts)
              {
                'name': st.name,
                'username': st.username,
                'active': st.isActive,
                'dismissed': st.isDismissed,
                'loggedInOn': devicesOf('staff', st.username),
              }
          ],
          if (!hideOwner)
            'admins': [
              for (final a in store.adminAccounts)
                {
                  'name': a.name,
                  'username': a.username,
                  'active': a.isActive,
                  'dismissed': a.isDismissed,
                  'hasPin': a.pin.isNotEmpty,
                  'loggedInOn': devicesOf('admin', a.username),
                }
            ],
          if (!hideOwner) 'ownerLoggedInOn': devicesOf('owner', store.adminUsername),
        };
      default:
        return {'error': 'أداة غير معروفة'};
    }
  }

  Future<Response> _assistantAsk(Request req, TokenClaims c) async {
    final a = assistant;
    if (a == null || !a.config.enabled) {
      throw ApiError(503, 'المساعد الذكي غير مفعّل للحين.');
    }
    final b = await _body(req);
    final msgs = <Map<String, dynamic>>[];
    var question = (b['question'] ?? '').toString().trim();
    if (question.isNotEmpty) {
      // المحادثة المحفوظة في الحساب (آخر 11 رسالة) + السؤال الجديد
      if (question.length > 1000) question = question.substring(0, 1000);
      await _cleanChats();
      final hist = await pool.execute(
        Sql.named('''
          SELECT mine, text FROM (
            SELECT * FROM assistant_chats WHERE role = @r AND username = @u
            ORDER BY id DESC LIMIT 11) x ORDER BY id
        '''),
        parameters: {'r': c.role, 'u': c.username},
      );
      for (final h in hist) {
        var t = '${h[1]}'.trim();
        if (t.isEmpty) continue;
        if (t.length > 1500) t = t.substring(0, 1500);
        msgs.add({'role': h[0] == true ? 'user' : 'assistant', 'content': t});
      }
      msgs.add({'role': 'user', 'content': question});
    } else {
      // النسخ القديمة من التطبيق ترسل المحادثة كاملة
      final raw = b['messages'];
      if (raw is! List || raw.isEmpty) throw ApiError(400, 'اكتب سؤالك.');
      for (final m in raw.skip(raw.length > 12 ? raw.length - 12 : 0)) {
        if (m is! Map) continue;
        final role = m['role'] == 'assistant' ? 'assistant' : 'user';
        var text = (m['content'] ?? '').toString().trim();
        if (text.isEmpty) continue;
        if (text.length > 1000) text = text.substring(0, 1000);
        msgs.add({'role': role, 'content': text});
      }
    }
    // المحادثة لازم تبدأ بسؤال وتتناوب
    while (msgs.isNotEmpty && msgs.first['role'] != 'user') {
      msgs.removeAt(0);
    }
    final merged = <Map<String, dynamic>>[];
    for (final m in msgs) {
      if (merged.isNotEmpty && merged.last['role'] == m['role']) {
        merged.last['content'] = '${merged.last['content']}\n${m['content']}';
      } else {
        merged.add(Map<String, dynamic>.from(m));
      }
    }
    if (merged.isEmpty || merged.last['role'] != 'user') throw ApiError(400, 'اكتب سؤالك.');
    final quotaKey = '${c.role}:${c.username}';
    if (!a.takeQuota(quotaKey, c.role)) {
      throw ApiError(429, 'خلصت أسئلة اليوم (${a.limitFor(c.role)} سؤال)، جرّب بكرة.');
    }

    final store = await _loadStore(pool);
    final now = DateTime.now().toUtc();
    final annRows = await pool.execute(
        'SELECT doc::text FROM announcements ORDER BY created_at DESC LIMIT 20');
    final anns = [
      for (final r in annRows)
        Announcement.fromJson(jsonDecode(r[0] as String) as Map<String, dynamic>)
    ].where((x) => x.isActiveAt(now)).toList();
    final today = formatFullTimestamp(now.add(const Duration(hours: 3)));
    final userName = c.isOwner && store.adminDisplayName.trim().isNotEmpty
        ? store.adminDisplayName
        : c.displayName;

    String system;
    List<Map<String, dynamic>> tools;
    Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) runTool;
    var filedReport = false;
    if (c.isStaff) {
      final rows = await pool.execute('SELECT doc::text FROM meters');
      final meters = [
        for (final r in rows)
          MeterRecord.fromJson(jsonDecode(r[0] as String) as Map<String, dynamic>)
      ].where((m) => !m.isArchived).toList();
      final cnt = await pool.execute(
        Sql.named("SELECT count(*) FROM events WHERE type = 'record_reading' "
            'AND role = @r AND actor = @a AND at >= @d'),
        parameters: {'r': c.role, 'a': c.actorLabel, 'd': _riyadhDayStart(now)},
      );
      final data = StaffAssistantData(meters, readingsToday: (cnt.first[0] as int?) ?? 0);
      system = Assistant.systemPrompt(
          role: 'staff', today: today, store: store, announcements: anns, userName: userName);
      tools = StaffAssistantData.tools;
      runTool = (name, input) async => data.runTool(name, input);
    } else if (c.isClient) {
      final m = await _loadMeter(pool, c.meterId!);
      final mine = AssistantData([m], store);
      system = Assistant.systemPrompt(
        role: 'client',
        today: today,
        store: store,
        clientData: mine.meterSummary(m, detailed: true),
        announcements: [for (final x in anns) if (x.targetsMeter(m)) x],
        userName: userName,
      );
      tools = [...AssistantData.clientTools, ...AssistantData.clientExtraTools];
      runTool = (name, input) async {
        if (name == 'my_deposits') {
          final rows = await pool.execute(
            Sql.named('SELECT doc::text, status FROM deposits WHERE meter_id = @m '
                'ORDER BY created_at DESC LIMIT 15'),
            parameters: {'m': m.id},
          );
          final list = <Map<String, dynamic>>[];
          for (final r in rows) {
            final d = jsonDecode(r[0] as String) as Map<String, dynamic>;
            list.add({
              'amount': d['amount'], 'channel': d['channel'], 'receipt': d['receiptLabel'],
              'date': d['timestamp'], 'status': r[1],
              if ((d['reviewNote'] ?? '').toString().isNotEmpty) 'note': d['reviewNote'],
            });
          }
          return {'deposits': list};
        }
        if (name == 'my_reports') {
          final rows = await pool.execute(
            Sql.named('SELECT doc::text FROM reports WHERE meter_id = @m '
                'ORDER BY created_at DESC LIMIT 15'),
            parameters: {'m': m.id},
          );
          final list = <Map<String, dynamic>>[];
          for (final r in rows) {
            final d = jsonDecode(r[0] as String) as Map<String, dynamic>;
            list.add({
              'kind': d['kindLabel'], 'text': d['text'], 'status': d['status'],
              'reply': d['reply'], 'date': d['date'],
            });
          }
          return {'reports': list};
        }
        if (name != 'create_report') return {'error': 'أداة غير متاحة'};
        if (filedReport) return {'error': 'تم رفع بلاغ في هذي المحادثة'};
        try {
          final doc = await pool.runTx((tx) async {
            final fresh = await _loadMeter(tx, m.id);
            return createReportFor(tx, fresh, (input['kind'] ?? 'other').toString(),
                (input['text'] ?? '').toString(), source: 'assistant');
          });
          filedReport = true;
          return {'ok': true, 'reportId': doc['id'], 'kind': doc['kindLabel']};
        } on ApiError catch (e) {
          return {'error': e.message};
        }
      };
    } else {
      final rows = await pool.execute('SELECT doc::text FROM meters');
      final all = [
        for (final r in rows)
          MeterRecord.fromJson(jsonDecode(r[0] as String) as Map<String, dynamic>)
      ];
      final data = AssistantData(
        all.where((m) => !m.isArchived).toList(),
        store,
        archived: all.where((m) => m.isArchived).toList(),
      );
      system = Assistant.systemPrompt(
          role: c.role, today: today, store: store, announcements: anns, userName: userName);
      tools = [
        ...AssistantData.tools,
        ...AssistantData.managerTools,
        ...AssistantData.adminExtraTools,
      ];
      runTool = (name, input) async {
        if (_managerDbTools.contains(name)) return _managerDbTool(c, store, name, input);
        if (name != 'open_reports') return data.runTool(name, input);
        final rows = await pool.execute(
            "SELECT doc::text FROM reports WHERE status <> 'resolved' ORDER BY created_at DESC LIMIT 200");
        final list = [for (final r in rows) jsonDecode(r[0] as String) as Map<String, dynamic>];
        final byZone = <String, int>{};
        final outageByZone = <String, int>{};
        final since = DateTime.now().toUtc().subtract(const Duration(hours: 24));
        for (final d in list) {
          final z = (d['zone'] ?? '').toString().isEmpty ? 'بدون منطقة' : d['zone'].toString();
          byZone[z] = (byZone[z] ?? 0) + 1;
          final at = DateTime.tryParse((d['createdAt'] ?? '').toString());
          if (d['kind'] == 'outage' && at != null && at.isAfter(since)) {
            outageByZone[z] = (outageByZone[z] ?? 0) + 1;
          }
        }
        return {
          'open': list.length,
          'byZone': byZone,
          'outagesLast24hByZone': outageByZone,
          'hint': [
            for (final e in outageByZone.entries)
              if (e.value >= 3)
                '${e.value} بلاغات انقطاع من ${e.key} خلال 24 ساعة: اقترح «تنبيه العملاء» لهذي المنطقة'
          ],
          'latest': [
            for (final d in list.take(15))
              {
                'kind': d['kindLabel'], 'client': d['clientName'], 'meter': d['meterNumber'],
                'zone': d['zone'], 'status': d['status'], 'text': d['text'], 'date': d['date'],
              }
          ],
        };
      };
    }
    final String answer;
    try {
      answer = await a.ask(system: system, messages: merged, tools: tools, runTool: runTool);
    } on AssistantError catch (e) {
      // المساعد ما رد: السؤال ما ينحسب
      a.refund(quotaKey);
      throw ApiError(e.status, e.message);
    }
    if (filedReport) _bumpChanges();
    if (question.isNotEmpty) {
      final devId = await _sessionDevice(c);
      final devLabel = await _sessionDevice(c, label: true);
      await pool.runTx((tx) async {
        for (final item in [(true, question), (false, answer)]) {
          await tx.execute(
            Sql.named('''
              INSERT INTO assistant_chats (role, username, mine, text, device_id, device_label)
              VALUES (@r, @u, @m, @t, @d, @l)
            '''),
            parameters: {
              'r': c.role, 'u': c.username, 'm': item.$1, 't': item.$2,
              'd': devId, 'l': _clip(devLabel, 60),
            },
          );
        }
      });
    }
    final lim = a.limitFor(c.role);
    return _json({
      'ok': true,
      'answer': answer,
      'remaining': a.remaining(quotaKey, c.role),
      'limit': lim,
      if (lim == null) 'unlimited': true,
    });
  }

  // ------------------------------------------------------- invoice numbers

  /// يعطي فاتورة الشهر رقمها من العدّاد الواحد للمشروع (مرة وحدة بس)
  Future<String> _assignInvoiceNumber(
      TxSession tx, DawadiyaStore store, MeterRecord m, String month) async {
    final existing = m.monthInvoiceNumbers[month] ?? '';
    if (existing.isNotEmpty) return existing;
    final n = store.nextInvoiceNumber < 1 ? 1 : store.nextInvoiceNumber;
    m.monthInvoiceNumbers[month] = '$n';
    store.nextInvoiceNumber = n + 1;
    await _saveStore(tx, store);
    return '$n';
  }

  /// المالك يحدد رقم الفاتورة الجاية (ما يرجع لرقم مستخدم)
  Future<Map<String, dynamic>> _setInvoiceStart(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final start = _num(b, 'start').toInt();
    if (start < 1 || start > 999999999) throw ApiError(400, 'رقم غير صالح.');
    final r = await tx.execute('''
      SELECT COALESCE(MAX(v.value::bigint), 0) FROM meters,
        jsonb_each_text(COALESCE(doc->'monthInvoiceNumbers', '{}'::jsonb)) v
      WHERE v.value ~ '^[0-9]{1,15}\$'
    ''');
    final maxUsed = (r.first[0] as num).toInt();
    if (start <= maxUsed) {
      throw ApiError(409, 'آخر رقم فاتورة مستخدم $maxUsed، اختر رقم أكبر منه.');
    }
    final store = await _loadStore(tx, lock: true);
    final old = store.nextInvoiceNumber;
    store.nextInvoiceNumber = start;
    await _saveStore(tx, store);
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'set_invoice_start',
        payload: {'old': old, 'new': start});
    return {'nextInvoiceNumber': start};
  }

  // ------------------------------------------------------- recovery

  Future<Map<String, dynamic>> _setRecoveryCode(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final code = _str(b, 'code');
    final problem = recoveryCodeProblem(code);
    if (problem != null) throw ApiError(400, problem);
    final password = (b['password'] ?? '').toString();
    if (c.isClient) {
      final m = await _loadMeter(tx, c.meterId!, lock: true);
      if (!PasswordSecurityUtil.verifyPassword(password, m.password)) {
        throw ApiError(403, 'كلمة المرور غير صحيحة.');
      }
      m.recoveryCode = PasswordSecurityUtil.hashPassword(code);
      final ev = await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'set_recovery_code',
          meterId: m.id, payload: {});
      return {'meter': await _saveMeter(tx, m, ev)};
    }
    final store = await _loadStore(tx, lock: true);
    if (!PasswordSecurityUtil.verifyPassword(password, store.adminPassword)) {
      throw ApiError(403, 'كلمة المرور غير صحيحة.');
    }
    store.ownerRecoveryCode = PasswordSecurityUtil.hashPassword(code);
    await _saveStore(tx, store);
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'set_recovery_code', payload: {});
    return {'set': true};
  }

  /// نسيت كلمة المرور: رمز الاستعادة يسمح بكلمة جديدة (بدون دخول)
  Future<Response> _recover(Request req) async {
    final b = await _body(req);
    final type = (b['type'] ?? '').toString();
    final code = (b['code'] ?? '').toString().trim();
    final newP = (b['newPassword'] ?? '').toString().trim();
    final ip = _clientIp(req);
    final result = await pool.runTx((tx) async {
      final store = await _loadStore(tx, lock: true);
      // محاولات كثيرة من نفس الشبكة خلال ساعة (بأي أرقام)
      if (ip.isNotEmpty) {
        final n = await tx.execute(
          Sql.named("SELECT count(*) FROM login_failures WHERE ip = @ip AND kind = 'recover' "
              "AND at > now() - interval '1 hour'"),
          parameters: {'ip': ip},
        );
        if ((n.first[0] as int) >= ipFailLimit) return {'locked': true, 'minutes': 60};
      }
      var known = type == 'owner';
      String lockKey;
      MeterRecord? meter;
      var ok = false;
      if (type == 'client') {
        final number = (b['meterNumber'] ?? '').toString().trim();
        final name = (b['clientName'] ?? '').toString().trim();
        lockKey = 'r:c:$number';
        final lock = store.accountLocks[lockKey];
        if (lock != null && lock.isLocked) {
          return {'locked': true, 'minutes': lock.remainingLock.inMinutes + 1};
        }
        final r = await tx.execute(
          Sql.named('SELECT doc::text FROM meters WHERE meter_number = @n FOR UPDATE'),
          parameters: {'n': number},
        );
        known = r.isNotEmpty;
        if (r.isNotEmpty) {
          final m = MeterRecord.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
          if (m.clientName.trim() == name &&
              m.recoveryCode.isNotEmpty &&
              PasswordSecurityUtil.verifyPassword(code, m.recoveryCode)) {
            meter = m;
            ok = true;
          }
        }
      } else if (type == 'owner') {
        final username = (b['username'] ?? '').toString().trim();
        lockKey = 'r:o';
        final lock = store.accountLocks[lockKey];
        if (lock != null && lock.isLocked) {
          return {'locked': true, 'minutes': lock.remainingLock.inMinutes + 1};
        }
        ok = username == store.adminUsername.trim() &&
            store.ownerRecoveryCode.isNotEmpty &&
            PasswordSecurityUtil.verifyPassword(code, store.ownerRecoveryCode);
      } else {
        throw ApiError(400, 'نوع غير معروف.');
      }
      if (!ok) {
        // الأرقام غير الموجودة ما تنحفظ في الأقفال (عشان ما تكبر الإعدادات بلا حد)
        if (known) {
          final lock = store.accountLocks.putIfAbsent(lockKey, () => SecurityLockState());
          lock.failedAttempts += 1;
          if (lock.failedAttempts >= 5) {
            lock.escalationLevel = (lock.escalationLevel + 1).clamp(1, 4);
            lock.lockedUntil = DateTime.now().add(_lockDuration(lock.escalationLevel));
            lock.failedAttempts = 0;
          }
          await _saveStore(tx, store);
        }
        await tx.execute(
          Sql.named("INSERT INTO login_failures (kind, account, known, ip) VALUES ('recover', @a, @k, @ip)"),
          parameters: {'a': _clip(lockKey, 80), 'k': known, 'ip': ip},
        );
        await appendEvent(tx,
            actor: '-', role: type, type: 'recover_failed', payload: {'account': lockKey});
        return {'failed': true};
      }
      // الرمز صح: نتأكد من الكلمة الجديدة
      final problem = meter != null
          ? clientPasswordProblem(newP, meterNumber: meter.meterNumber, phone: meter.phone)
          : staffPasswordProblem(newP);
      if (problem != null) return {'bad': problem};
      store.accountLocks.remove(lockKey);
      if (meter != null) {
        meter.password = PasswordSecurityUtil.hashPassword(newP);
        meter.passwordChanged = true;
        meter.recoveryCode = ''; // انستخدم: يسوي رمز جديد بعد الدخول
        await _saveStore(tx, store);
        final ev = await appendEvent(tx,
            actor: 'عميل: ${meter.clientName}', role: 'client', type: 'recover_password',
            meterId: meter.id, payload: {});
        await _saveMeter(tx, meter, ev);
        await tx.execute(
          Sql.named("UPDATE sessions SET revoked = true WHERE role = 'client' AND username = @u"),
          parameters: {'u': meter.meterNumber},
        );
      } else {
        store.adminPassword = PasswordSecurityUtil.hashPassword(newP);
        store.ownerPasswordChanged = true;
        store.ownerRecoveryCode = '';
        await _saveStore(tx, store);
        await appendEvent(tx,
            actor: 'المالك', role: 'owner', type: 'recover_password', payload: {});
        await tx.execute("UPDATE sessions SET revoked = true WHERE role = 'owner'");
      }
      return {'ok': true};
    });
    if (result['locked'] == true) {
      throw ApiError(429, 'محاولات كثيرة. حاول بعد ${result['minutes']} دقيقة.');
    }
    if (result['failed'] == true) throw ApiError(401, 'البيانات أو رمز الاستعادة غير صحيح.');
    if (result['bad'] != null) throw ApiError(400, result['bad'] as String);
    _bumpChanges();
    return _json({'ok': true});
  }

  /// نسيت كلمة المرور بدون رمز: يوصل طلب للمسؤول يتأكد منه ويعطيه كلمة مؤقتة.
  /// الرد دايماً «تم» حتى ما يُعرف إذا العداد موجود أو لا.
  Future<Response> _forgot(Request req) async {
    if (_rateLimited('forgot', _clientIp(req), 10, const Duration(hours: 1))) {
      throw ApiError(429, 'طلبات كثيرة، جرّب بعد ساعة.');
    }
    final b = await _body(req);
    final number = (b['meterNumber'] ?? '').toString().trim();
    final name = (b['clientName'] ?? '').toString().trim();
    final phone = _clip(b['phone'], 30);
    final note = _clip(b['note'], 300);
    if (number.isEmpty || name.isEmpty) throw ApiError(400, 'اكتب الاسم ورقم العداد.');
    var created = false;
    await pool.runTx((tx) async {
      final r = await tx.execute(
        Sql.named('SELECT doc::text FROM meters WHERE meter_number = @n'),
        parameters: {'n': number},
      );
      if (r.isEmpty) return;
      final m = MeterRecord.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
      if (m.clientName.trim() != name) return;
      final open = await tx.execute(
        Sql.named('''
          SELECT 1 FROM reports WHERE meter_id = @m AND status <> 'resolved'
          AND doc->>'kind' = 'password'
        '''),
        parameters: {'m': m.id},
      );
      if (open.isNotEmpty) return;
      await _insertReport(tx, m,
          id: newId('RPT'),
          kind: 'password',
          text: [
            'العميل يقول إنه نسي كلمة المرور.',
            if (phone.isNotEmpty) 'رقم التواصل: $phone',
            if (note.isNotEmpty) note,
          ].join('\n'),
          source: 'forgot',
          actor: 'شاشة الدخول');
      created = true;
    });
    if (created) _bumpChanges();
    return _json({'ok': true});
  }

  /// المسؤول يعطي العميل كلمة مؤقتة (بعد ما يتأكد منه)، والعميل يغيّرها أول دخول
  Future<Map<String, dynamic>> _resetClientPassword(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    final temp = _str(b, 'tempPassword');
    if (temp.length < 4) throw ApiError(400, 'الكلمة المؤقتة 4 أحرف على الأقل.');
    final m = await _loadMeter(tx, id, lock: true);
    m.password = PasswordSecurityUtil.hashPassword(temp);
    m.passwordChanged = false;
    m.addNotification('تم تغيير كلمة المرور',
        'أعطاك المسؤول كلمة مرور مؤقتة. ادخل فيها وغيّرها لكلمة تعرفها انت بس.');
    final ev = await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'reset_client_password',
        meterId: id, payload: {});
    await tx.execute(
      Sql.named("UPDATE sessions SET revoked = true WHERE role = 'client' AND username = @u"),
      parameters: {'u': m.meterNumber},
    );
    // بلاغات «نسيت كلمة المرور» المفتوحة تنقفل
    final open = await tx.execute(
      Sql.named('''
        SELECT doc::text FROM reports WHERE meter_id = @m AND status <> 'resolved'
        AND doc->>'kind' = 'password' FOR UPDATE
      '''),
      parameters: {'m': id},
    );
    for (final r in open) {
      final d = jsonDecode(r[0] as String) as Map<String, dynamic>;
      d['status'] = 'resolved';
      d['reply'] = 'تم إعطاؤك كلمة مرور مؤقتة.';
      d['updatedBy'] = c.actorLabel;
      d['updatedAt'] = DateTime.now().toUtc().toIso8601String();
      await tx.execute(
        Sql.named("UPDATE reports SET doc = @d::jsonb, status = 'resolved' WHERE id = @id"),
        parameters: {'d': jsonEncode(d), 'id': d['id']},
      );
    }
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  // ------------------------------------------------------- reports

  static const reportKinds = {
    'outage': 'انقطاع الموية',
    'leak': 'تسريب',
    'meter': 'عطل في العداد',
    'bill': 'اعتراض على فاتورة',
    'other': 'أخرى',
    'password': 'نسيت كلمة المرور',
  };

  Future<Map<String, dynamic>> _insertReport(
    TxSession tx,
    MeterRecord m, {
    required String id,
    required String kind,
    required String text,
    required String source,
    required String actor,
    List<int>? image,
  }) async {
    final now = DateTime.now().toUtc();
    final doc = {
      'id': id,
      'kind': kind,
      'kindLabel': reportKinds[kind] ?? kind,
      'text': text,
      'meterId': m.id,
      'meterNumber': m.meterNumber,
      'clientName': m.clientName,
      'zone': m.zoneName,
      'square': m.squareName,
      'phone': m.phone,
      'status': 'new',
      'reply': '',
      'source': source,
      'hasImage': image != null,
      'createdAt': now.toIso8601String(),
      'date': formatFullTimestamp(now.add(const Duration(hours: 3))),
      'updatedAt': '',
      'updatedBy': '',
    };
    await tx.execute(
      Sql.named('''
        INSERT INTO reports (id, meter_id, doc, image) VALUES (@id, @m, @doc::jsonb, @img)
        ON CONFLICT (id) DO NOTHING
      '''),
      parameters: {
        'id': id,
        'm': m.id,
        'doc': jsonEncode(doc),
        'img': image == null ? null : TypedValue(Type.byteArray, image),
      },
    );
    await appendEvent(tx,
        actor: actor, role: 'client', type: 'create_report', meterId: m.id,
        payload: {'id': id, 'kind': kind, 'source': source});
    return doc;
  }

  /// بلاغ من العميل (التطبيق أو المساعد)
  Future<Map<String, dynamic>> createReportFor(
      TxSession tx, MeterRecord m, String kind, String text,
      {String? id, List<int>? image, String source = 'app'}) async {
    if (!reportKinds.containsKey(kind) || kind == 'password') {
      throw ApiError(400, 'نوع البلاغ غير صالح.');
    }
    final t = text.trim();
    if (t.isEmpty) throw ApiError(400, 'اكتب تفاصيل البلاغ.');
    if (t.length > 1500) throw ApiError(400, 'البلاغ طويل جداً.');
    final open = await tx.execute(
      Sql.named("SELECT count(*) FROM reports WHERE meter_id = @m AND status <> 'resolved'"),
      parameters: {'m': m.id},
    );
    if ((open.first[0] as num) >= 5) {
      throw ApiError(429, 'عندك 5 بلاغات مفتوحة، انتظر لين تنحل.');
    }
    return _insertReport(tx, m,
        id: id ?? newId('RPT'),
        kind: kind,
        text: t,
        source: source,
        actor: 'عميل: ${m.clientName}',
        image: image);
  }

  Future<Map<String, dynamic>> _createReportCmd(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'id');
    if (!RegExp(r'^[A-Za-z0-9_\-]{4,64}$').hasMatch(id)) {
      throw ApiError(400, 'رقم البلاغ غير صالح.');
    }
    List<int>? image;
    final img = (b['imageBase64'] ?? '').toString();
    if (img.isNotEmpty) {
      try {
        image = base64Decode(img);
      } catch (_) {
        throw ApiError(400, 'الصورة غير صالحة.');
      }
      if (image.length > 900 * 1024) throw ApiError(413, 'الصورة كبيرة جداً.');
    }
    final m = await _loadMeter(tx, c.meterId!);
    final doc = await createReportFor(tx, m, _str(b, 'kind'), _str(b, 'text'),
        id: id, image: image);
    return {'report': doc};
  }

  Future<Map<String, dynamic>> _updateReport(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'id');
    final status = _str(b, 'status');
    if (!{'new', 'in_progress', 'resolved'}.contains(status)) {
      throw ApiError(400, 'الحالة غير صالحة.');
    }
    final reply = _str(b, 'reply', required: false);
    if (reply.length > 1000) throw ApiError(400, 'الرد طويل جداً.');
    final r = await tx.execute(
      Sql.named('SELECT doc::text, meter_id FROM reports WHERE id = @id FOR UPDATE'),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw ApiError(404, 'البلاغ غير موجود.');
    final d = jsonDecode(r.first[0] as String) as Map<String, dynamic>;
    d['status'] = status;
    if (reply.isNotEmpty) d['reply'] = reply;
    d['updatedBy'] = c.actorLabel;
    d['updatedAt'] = DateTime.now().toUtc().toIso8601String();
    await tx.execute(
      Sql.named('UPDATE reports SET doc = @d::jsonb, status = @s WHERE id = @id'),
      parameters: {'d': jsonEncode(d), 's': status, 'id': id},
    );
    // العميل يوصله إشعار بحالة بلاغه
    Map<String, dynamic>? meterOut;
    try {
      final m = await _loadMeter(tx, r.first[1] as String, lock: true);
      const labels = {'new': 'جديد', 'in_progress': 'قيد العمل', 'resolved': 'تم الحل ✅'};
      m.addNotification('بلاغك: ${labels[status]}',
          '${d['kindLabel']}${reply.isEmpty ? '' : ' — $reply'}');
      final ev = await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'update_report', meterId: m.id,
          payload: {'id': id, 'status': status});
      meterOut = await _saveMeter(tx, m, ev);
    } on ApiError {
      await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'update_report',
          payload: {'id': id, 'status': status});
    }
    return {'report': d, if (meterOut != null) 'meter': meterOut};
  }

  Future<Response> _listReports(Request req, TokenClaims c) async {
    if (c.isStaff) throw ApiError(403, 'غير مسموح.');
    final rows = c.isClient
        ? await pool.execute(
            Sql.named(
                'SELECT doc::text FROM reports WHERE meter_id = @m ORDER BY created_at DESC LIMIT 50'),
            parameters: {'m': c.meterId})
        : await pool.execute(
            'SELECT doc::text FROM reports ORDER BY created_at DESC LIMIT 300');
    return _json({
      'ok': true,
      'reports': [for (final r in rows) jsonDecode(r[0] as String)],
    });
  }

  Future<Response> _reportImage(Request req, TokenClaims c, String id) async {
    final r = await pool.execute(
      Sql.named('SELECT image, meter_id FROM reports WHERE id = @id'),
      parameters: {'id': id},
    );
    if (r.isEmpty || r.first[0] == null) throw ApiError(404, 'لا توجد صورة.');
    if (c.isStaff || (c.isClient && c.meterId != r.first[1])) {
      throw ApiError(403, 'غير مسموح.');
    }
    return Response.ok(r.first[0] as List<int>, headers: {'content-type': 'image/jpeg'});
  }

  // ------------------------------------------------------- dismissals

  /// إقالة أو إرجاع حساب: المالك للمسؤولين والموظفين، والمسؤول للموظفين بس
  Future<Map<String, dynamic>> _dismissAccount(
      TxSession tx, TokenClaims c, Map<String, dynamic> b, bool dismiss) async {
    final kind = _str(b, 'kind');
    final username = _str(b, 'username');
    if (kind == 'admin') {
      _need(c.isOwner);
    } else if (kind == 'staff') {
      _need(c.isAdmin);
    } else {
      throw ApiError(400, 'نوع الحساب غير صالح.');
    }
    final store = await _loadStore(tx, lock: true);
    final now = formatFullTimestamp(DateTime.now().toUtc().add(const Duration(hours: 3)));
    var found = false;
    var name = '';
    if (kind == 'admin') {
      for (final a in store.adminAccounts) {
        if (a.username == username) {
          found = true;
          name = a.name;
          a.dismissedAt = dismiss ? now : '';
          a.dismissedBy = dismiss ? c.actorLabel : '';
          a.isActive = !dismiss;
        }
      }
    } else {
      for (final st in store.staffAccounts) {
        if (st.username == username) {
          found = true;
          name = st.name;
          st.dismissedAt = dismiss ? now : '';
          st.dismissedBy = dismiss ? c.actorLabel : '';
          st.isActive = !dismiss;
        }
      }
    }
    if (!found) throw ApiError(404, 'الحساب غير موجود.');
    await _saveStore(tx, store);
    if (dismiss) {
      // يطلع من كل الجوالات فوراً
      await tx.execute(
        Sql.named('UPDATE sessions SET revoked = true WHERE role = @r AND username = @u'),
        parameters: {'r': kind, 'u': username},
      );
    }
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role,
        type: dismiss ? 'dismiss_account' : 'restore_account',
        payload: {'kind': kind, 'username': username, 'name': name});
    return {'username': username, 'dismissed': dismiss};
  }

  // ------------------------------------------------------- approvals

  /// العمليات اللي يطلبها المسؤول وينفذها السيرفر بعد موافقة المالك
  static const _approvalTypes = {'cancel_month_payments', 'delete_staff'};

  Future<Map<String, dynamic>> _requestApproval(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'id');
    if (!RegExp(r'^[A-Za-z0-9_\-]{4,64}$').hasMatch(id)) {
      throw ApiError(400, 'رقم الطلب غير صالح.');
    }
    final type = _str(b, 'type');
    if (!_approvalTypes.contains(type)) throw ApiError(400, 'نوع الطلب غير مدعوم.');
    final title = _str(b, 'title');
    final params = b['params'];
    if (params is! Map) throw ApiError(400, 'تفاصيل الطلب مطلوبة.');
    final p = Map<String, dynamic>.from(params);
    // نتأكد إن الطلب صالح قبل ما يوصل المالك
    if (type == 'cancel_month_payments') {
      final m = await _loadMeter(tx, _str(p, 'meterId'));
      final err = MeterRecord.fromJson(m.toJson()).cancelMonthPayments(_month(p, 'month'));
      if (err != null) throw ApiError(409, err);
    } else {
      final store = await _loadStore(tx);
      final u = _str(p, 'username');
      if (!store.staffAccounts.any((s) => s.username == u)) {
        throw ApiError(404, 'الموظف غير موجود.');
      }
    }
    final dup = await tx.execute(
      Sql.named('''
        SELECT 1 FROM approval_requests
        WHERE status = 'pending' AND doc->>'type' = @t AND doc->'params' = @p::jsonb
      '''),
      parameters: {'t': type, 'p': jsonEncode(p)},
    );
    if (dup.isNotEmpty) throw ApiError(409, 'يوجد طلب مماثل بانتظار موافقة المالك.');
    final doc = {
      'id': id,
      'type': type,
      'title': title,
      'params': p,
      'requestedBy': c.actorLabel,
      'requestedByUser': c.username,
      'date': formatFullTimestamp(DateTime.now().toUtc().add(const Duration(hours: 3))),
      'status': 'pending',
    };
    await tx.execute(
      Sql.named('''
        INSERT INTO approval_requests (id, doc) VALUES (@id, @doc::jsonb)
        ON CONFLICT (id) DO NOTHING
      '''),
      parameters: {'id': id, 'doc': jsonEncode(doc)},
    );
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'request_approval',
        payload: {'id': id, 'type': type, 'title': title});
    return {'approval': doc};
  }

  /// المالك يوافق (والسيرفر ينفذ العملية بنفسه) أو يرفض
  Future<Map<String, dynamic>> _decideApproval(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'id');
    final approve = b['approve'] == true;
    final r = await tx.execute(
      Sql.named('SELECT doc::text, status FROM approval_requests WHERE id = @id FOR UPDATE'),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw ApiError(404, 'الطلب غير موجود.');
    if (r.first[1] != 'pending') throw ApiError(409, 'تم البت في هذا الطلب مسبقاً.');
    final doc = jsonDecode(r.first[0] as String) as Map<String, dynamic>;
    Map<String, dynamic>? result;
    if (approve) {
      final p = Map<String, dynamic>.from(doc['params'] as Map);
      switch (doc['type']) {
        case 'cancel_month_payments':
          result = await _cancelPayments(tx, c, p);
        case 'delete_staff':
          result = await _deleteStaff(tx, c, p);
      }
    }
    doc['status'] = approve ? 'approved' : 'rejected';
    doc['decidedAt'] = formatFullTimestamp(DateTime.now().toUtc().add(const Duration(hours: 3)));
    final note = _str(b, 'note', required: false);
    if (note.isNotEmpty) doc['note'] = note;
    await tx.execute(
      Sql.named('UPDATE approval_requests SET doc = @doc::jsonb, status = @s WHERE id = @id'),
      parameters: {'id': id, 'doc': jsonEncode(doc), 's': doc['status']},
    );
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'decide_approval',
        payload: {'id': id, 'type': doc['type'], 'approve': approve});
    return {'approval': doc, if (result != null) ...result};
  }

  /// المالك يشوف كل الطلبات، والمسؤول طلباته هو
  Future<Response> _approvals(Request req, TokenClaims c) async {
    if (!c.isAdmin) throw ApiError(403, 'غير مسموح.');
    final rows = await pool.execute(
        'SELECT doc::text FROM approval_requests ORDER BY created_at DESC LIMIT 100');
    final all = [for (final r in rows) jsonDecode(r[0] as String) as Map<String, dynamic>];
    final out = c.isOwner
        ? all
        : [for (final a in all) if (a['requestedByUser'] == c.username) a];
    return _json({'ok': true, 'approvals': out});
  }

  // ------------------------------------------------------- owner: delete

  Future<void> _checkOwnerPassword(TxSession tx, Map<String, dynamic> b) async {
    final store = await _loadStore(tx);
    final p = (b['password'] ?? '').toString();
    if (!PasswordSecurityUtil.verifyPassword(p, store.adminPassword)) {
      throw ApiError(403, 'كلمة مرور المالك غير صحيحة.');
    }
  }

  /// حذف عداد مؤرشف نهائياً، مع نسخة كاملة منه في سجل العمليات
  Future<Map<String, dynamic>> _deleteMeter(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    await _checkOwnerPassword(tx, b);
    final id = _str(b, 'meterId');
    final m = await _loadMeter(tx, id, lock: true);
    if (!m.isArchived) throw ApiError(409, 'أرشف العداد أول، وبعدها احذفه.');
    if (_str(b, 'meterNumber') != m.meterNumber.trim()) {
      throw ApiError(400, 'رقم العداد اللي كتبته ما يطابق.');
    }
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'delete_meter', meterId: id,
        payload: {'meterNumber': m.meterNumber, 'clientName': m.clientName, 'snapshot': m.toJson()});
    await tx.execute(Sql.named('DELETE FROM meters WHERE id = @id'), parameters: {'id': id});
    await tx.execute(Sql.named('DELETE FROM deposits WHERE meter_id = @id'), parameters: {'id': id});
    await tx.execute(
      Sql.named('''
        INSERT INTO deleted_meters (id) VALUES (@id)
        ON CONFLICT (id) DO UPDATE SET rev = nextval('meter_rev_seq'), deleted_at = now()
      '''),
      parameters: {'id': id},
    );
    return {'deleted': id};
  }

  /// مسح بيانات التجربة: العدادات والمصروفات والتنبيهات والإيداعات.
  /// الحسابات والإعدادات تبقى. سجل العمليات يبقى (للإضافة فقط).
  Future<Map<String, dynamic>> _wipeTestData(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    await _checkOwnerPassword(tx, b);
    if ((b['confirm'] ?? '').toString().trim() != 'مسح') {
      throw ApiError(400, 'اكتب كلمة «مسح» للتأكيد.');
    }
    final ids = [for (final r in await tx.execute('SELECT id FROM meters')) r[0] as String];
    final store = await _loadStore(tx, lock: true);
    final expenses = store.maintenanceExpenses.length;
    store.maintenanceExpenses = [];
    await _saveStore(tx, store);
    final ann = await tx.execute('DELETE FROM announcements RETURNING id');
    await tx.execute('DELETE FROM expense_images');
    await tx.execute('DELETE FROM deposits');
    await tx.execute('DELETE FROM meters');
    for (final id in ids) {
      await tx.execute(
        Sql.named('''
          INSERT INTO deleted_meters (id) VALUES (@id)
          ON CONFLICT (id) DO UPDATE SET rev = nextval('meter_rev_seq'), deleted_at = now()
        '''),
        parameters: {'id': id},
      );
    }
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'wipe_test_data',
        payload: {'meters': ids.length, 'expenses': expenses, 'announcements': ann.length});
    return {'meters': ids.length, 'expenses': expenses, 'announcements': ann.length};
  }

  // ------------------------------------------------------- announcements

  Future<Map<String, dynamic>> _saveAnnouncement(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final raw = b['announcement'];
    if (raw is! Map) throw ApiError(400, 'بيانات التنبيه مطلوبة.');
    final a = Announcement.fromJson(Map<String, dynamic>.from(raw));
    if (!RegExp(r'^[A-Za-z0-9_\-]{4,64}$').hasMatch(a.id)) {
      throw ApiError(400, 'رقم التنبيه غير صالح.');
    }
    if (!Announcement.kinds.contains(a.kind)) throw ApiError(400, 'نوع التنبيه غير صالح.');
    a.title = a.title.trim();
    a.body = a.body.trim();
    if (a.title.isEmpty || a.body.isEmpty) throw ApiError(400, 'اكتب عنوان ونص التنبيه.');
    if (a.title.length > 120 || a.body.length > 2000) throw ApiError(400, 'التنبيه طويل جداً.');
    if (!{'all', 'zone', 'square'}.contains(a.audience)) {
      throw ApiError(400, 'اختر لمين التنبيه.');
    }
    if (a.audience != 'all' && a.zone.trim().isEmpty) throw ApiError(400, 'اختر المنطقة.');
    if (a.audience == 'square' && a.square.trim().isEmpty) throw ApiError(400, 'اختر المربع.');
    if (a.until.isNotEmpty && DateTime.tryParse(a.until) == null) {
      throw ApiError(400, 'تاريخ الانتهاء غير صالح.');
    }
    if (a.startsAt.isNotEmpty) {
      final st = DateTime.tryParse(a.startsAt);
      if (st == null) throw ApiError(400, 'وقت ظهور التنبيه غير صالح.');
      if (st.isAfter(DateTime.now().add(const Duration(days: 62)))) {
        throw ApiError(400, 'وقت ظهور التنبيه بعيد جداً (الحد شهرين).');
      }
    }
    final old = await tx.execute(
      Sql.named('SELECT doc::text FROM announcements WHERE id = @id FOR UPDATE'),
      parameters: {'id': a.id},
    );
    if (old.isNotEmpty) {
      final prev = Announcement.fromJson(
          jsonDecode(old.first[0] as String) as Map<String, dynamic>);
      if (prev.endedAt.isNotEmpty) throw ApiError(409, 'هذا التنبيه منتهي.');
      a.createdBy = prev.createdBy;
    } else {
      a.createdBy = c.actorLabel;
    }
    a.endedAt = '';
    a.endedBy = '';
    await tx.execute(
      Sql.named('''
        INSERT INTO announcements (id, doc) VALUES (@id, @doc::jsonb)
        ON CONFLICT (id) DO UPDATE SET doc = EXCLUDED.doc
      '''),
      parameters: {'id': a.id, 'doc': jsonEncode(a.toJson())},
    );
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'save_announcement',
        payload: {
          'id': a.id, 'kind': a.kind, 'title': a.title,
          'audience': a.audienceLabel, 'toStaff': a.toStaff, 'edit': old.isNotEmpty,
          if (a.startsAt.isNotEmpty) 'startsAt': a.startsAt,
        });
    return {'announcement': a.toJson()};
  }

  Future<Map<String, dynamic>> _endAnnouncement(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'id');
    final r = await tx.execute(
      Sql.named('SELECT doc::text FROM announcements WHERE id = @id FOR UPDATE'),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw ApiError(404, 'التنبيه غير موجود.');
    final a = Announcement.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
    if (a.endedAt.isEmpty) {
      a.endedAt = DateTime.now().toUtc().toIso8601String();
      a.endedBy = c.actorLabel;
      await tx.execute(
        Sql.named('UPDATE announcements SET doc = @doc::jsonb WHERE id = @id'),
        parameters: {'id': id, 'doc': jsonEncode(a.toJson())},
      );
      await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'end_announcement',
          payload: {'id': id, 'title': a.title});
    }
    return {'announcement': a.toJson()};
  }

  /// العميل يشوف التنبيهات اللي تخصه، والموظف اللي موجهة للموظفين،
  /// والمالك والمسؤول يشوفون الكل (آخر 100)
  Future<Response> _announcements(Request req, TokenClaims c) async {
    final rows = await pool.execute(
        'SELECT doc::text FROM announcements ORDER BY created_at DESC LIMIT 100');
    final all = [
      for (final r in rows)
        Announcement.fromJson(jsonDecode(r[0] as String) as Map<String, dynamic>)
    ];
    final now = DateTime.now().toUtc();
    List<Announcement> out;
    if (c.isAdmin) {
      out = all;
      if (!c.isOwner) {
        for (final a in out) {
          if (a.createdBy == 'المالك') a.createdBy = 'الإدارة';
          if (a.endedBy == 'المالك') a.endedBy = 'الإدارة';
        }
      }
    } else if (c.isStaff) {
      out = [for (final a in all) if (a.toStaff && a.isActiveAt(now)) a];
    } else {
      final m = await _loadMeter(pool, c.meterId!);
      out = [for (final a in all) if (a.isActiveAt(now) && a.targetsMeter(m)) a];
    }
    return _json({
      'ok': true,
      'announcements': [
        for (final a in out)
          if (c.isAdmin) a.toJson() else (a.toJson()..remove('createdBy')..remove('endedBy'))
      ],
    });
  }

  // ------------------------------------------------------- app releases

  /// GitHub يرفع النسخة الجديدة بعد البناء (بمفتاح الرفع)، وتبقى «جاهزة»
  /// لين المالك ينشرها
  Future<Response> _uploadRelease(Request req) async {
    final token = req.headers['x-upload-token'] ?? '';
    if (releaseUploadToken.length < 16 ||
        !PasswordSecurityUtil.constantTimeEquals(token, releaseUploadToken)) {
      return _json({'ok': false, 'error': 'غير مسموح.'}, status: 401);
    }
    final code = int.tryParse(req.headers['x-version-code'] ?? '') ?? 0;
    final name = (req.headers['x-version-name'] ?? '').trim();
    if (code <= 0 || name.isEmpty || name.length > 40) {
      return _json({'ok': false, 'error': 'رقم النسخة مطلوب.'}, status: 400);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in req.read()) {
      builder.add(chunk);
      if (builder.length > 150 * 1024 * 1024) {
        return _json({'ok': false, 'error': 'الملف كبير جداً.'}, status: 413);
      }
    }
    final bytes = builder.takeBytes();
    // ملف APK يبدأ بتوقيع ZIP
    if (bytes.length < 1024 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      return _json({'ok': false, 'error': 'ملف التطبيق غير صالح.'}, status: 400);
    }
    final hash = sha256.convert(bytes).toString();
    final abi = (req.headers['x-abi'] ?? '').trim();
    if (abi.isNotEmpty && !_knownAbis.contains(abi)) {
      return _json({'ok': false, 'error': 'نوع المعالج غير معروف.'}, status: 400);
    }
    await pool.runTx((tx) async {
      if (abi.isEmpty) {
        await tx.execute(
          Sql.named('''
            INSERT INTO app_releases (version_code, version_name, apk, sha256, size)
            VALUES (@c, @n, @apk, @h, @s)
            ON CONFLICT (version_code) DO NOTHING
          '''),
          parameters: {
            'c': code, 'n': name, 'apk': TypedValue(Type.byteArray, bytes),
            'h': hash, 's': bytes.length,
          },
        );
      } else {
        // نسخة لنوع معالج: الحجم والبصمة الظاهرة للمالك من نسخة 64 بت
        await tx.execute(
          Sql.named('''
            INSERT INTO app_releases (version_code, version_name, apk, sha256, size)
            VALUES (@c, @n, NULL, '', 0)
            ON CONFLICT (version_code) DO NOTHING
          '''),
          parameters: {'c': code, 'n': name},
        );
        await tx.execute(
          Sql.named('''
            INSERT INTO app_release_files (version_code, abi, apk, sha256, size)
            VALUES (@c, @a, @apk, @h, @s)
            ON CONFLICT (version_code, abi) DO NOTHING
          '''),
          parameters: {
            'c': code, 'a': abi, 'apk': TypedValue(Type.byteArray, bytes),
            'h': hash, 's': bytes.length,
          },
        );
        if (abi == 'arm64-v8a') {
          await tx.execute(
            Sql.named('UPDATE app_releases SET sha256 = @h, size = @s WHERE version_code = @c AND apk IS NULL'),
            parameters: {'c': code, 'h': hash, 's': bytes.length},
          );
        }
      }
      // نخلي آخر 4 نسخ بس (والنسخة المنشورة حالياً)
      await tx.execute('''
        DELETE FROM app_releases WHERE version_code NOT IN (
          SELECT version_code FROM app_releases ORDER BY version_code DESC LIMIT 4)
        AND status = 'ready'
      ''');
      await appendEvent(tx,
          actor: 'GitHub', role: 'system', type: 'upload_release',
          payload: {
            'versionCode': code, 'versionName': name, 'size': bytes.length, 'sha256': hash,
            if (abi.isNotEmpty) 'abi': abi,
          });
    });
    return _json({'ok': true, 'versionCode': code, 'sha256': hash});
  }

  Future<Response> _listReleases(Request req, TokenClaims c) async {
    if (!c.isOwner) throw ApiError(403, 'للمالك فقط.');
    final r = await pool.execute('''
      SELECT version_code, version_name, size, sha256, status, forced, notes,
             uploaded_at::text, COALESCE(published_at::text, '')
      FROM app_releases ORDER BY version_code DESC
    ''');
    return _json({
      'ok': true,
      'releases': [
        for (final x in r)
          {
            'versionCode': x[0], 'versionName': x[1], 'size': x[2], 'sha256': x[3],
            'status': x[4], 'forced': x[5], 'notes': x[6],
            'uploadedAt': x[7], 'publishedAt': x[8],
          }
      ],
    });
  }

  Future<Map<String, dynamic>> _publishRelease(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final code = _num(b, 'versionCode').toInt();
    final forced = b['forced'] == true;
    final notes = _str(b, 'notes', required: false);
    if (notes.length > 500) throw ApiError(400, 'الملاحظات طويلة.');
    final r = await tx.execute(
      Sql.named('''
        UPDATE app_releases SET status = 'published', forced = @f, notes = @n,
          published_at = now()
        WHERE version_code = @c RETURNING version_name
      '''),
      parameters: {'c': code, 'f': forced, 'n': notes},
    );
    if (r.isEmpty) throw ApiError(404, 'النسخة غير موجودة.');
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'publish_release',
        payload: {'versionCode': code, 'forced': forced});
    return {'versionCode': code, 'forced': forced};
  }

  Future<Map<String, dynamic>> _unpublishRelease(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final code = _num(b, 'versionCode').toInt();
    final r = await tx.execute(
      Sql.named('''
        UPDATE app_releases SET status = 'ready', forced = false
        WHERE version_code = @c RETURNING version_code
      '''),
      parameters: {'c': code},
    );
    if (r.isEmpty) throw ApiError(404, 'النسخة غير موجودة.');
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'unpublish_release',
        payload: {'versionCode': code});
    return {'versionCode': code};
  }

  Future<String> _releaseStatus(TxSession tx, int code) async {
    final r = await tx.execute(
      Sql.named('SELECT status FROM app_releases WHERE version_code = @c FOR UPDATE'),
      parameters: {'c': code},
    );
    if (r.isEmpty) throw ApiError(404, 'النسخة غير موجودة.');
    return r.first[0] as String;
  }

  /// أرشفة نسخة: تختفي من القائمة الرئيسية وما تنتشر، وتقدر ترجعها
  Future<Map<String, dynamic>> _setReleaseArchived(
      TxSession tx, TokenClaims c, Map<String, dynamic> b, bool archive) async {
    final code = _num(b, 'versionCode').toInt();
    final status = await _releaseStatus(tx, code);
    if (archive && status == 'published') {
      throw ApiError(409, 'أوقف نشر النسخة أول، وبعدها أرشفها.');
    }
    await tx.execute(
      Sql.named("UPDATE app_releases SET status = @s, forced = false WHERE version_code = @c"),
      parameters: {'c': code, 's': archive ? 'archived' : 'ready'},
    );
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role,
        type: archive ? 'archive_release' : 'unarchive_release',
        payload: {'versionCode': code});
    return {'versionCode': code};
  }

  /// حذف نسخة من السيرفر نهائياً (المنشورة ما تنحذف)
  Future<Map<String, dynamic>> _deleteRelease(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final code = _num(b, 'versionCode').toInt();
    if (await _releaseStatus(tx, code) == 'published') {
      throw ApiError(409, 'أوقف نشر النسخة أول، وبعدها احذفها.');
    }
    await tx.execute(Sql.named('DELETE FROM app_releases WHERE version_code = @c'),
        parameters: {'c': code});
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'delete_release',
        payload: {'versionCode': code});
    return {'deleted': code};
  }

  static const _knownAbis = {'arm64-v8a', 'armeabi-v7a', 'x86_64'};

  /// ملف النسخة المناسب لجوال السائل: نوع معالجه، وإلا 64 بت، وإلا الشاملة
  Future<({List<int> apk, String sha256, int size})?> _releaseFile(
      Session s, int code, String abi) async {
    for (final a in [if (_knownAbis.contains(abi)) abi, 'arm64-v8a']) {
      final r = await s.execute(
        Sql.named('SELECT apk, sha256, size FROM app_release_files WHERE version_code = @c AND abi = @a'),
        parameters: {'c': code, 'a': a},
      );
      if (r.isNotEmpty) {
        return (apk: r.first[0] as List<int>, sha256: r.first[1] as String, size: r.first[2] as int);
      }
    }
    final u = await s.execute(
      Sql.named('SELECT apk, sha256, size FROM app_releases WHERE version_code = @c AND apk IS NOT NULL'),
      parameters: {'c': code},
    );
    if (u.isEmpty) return null;
    return (apk: u.first[0] as List<int>, sha256: u.first[1] as String, size: u.first[2] as int);
  }

  /// متاحة بدون دخول: حتى شاشة الدخول تعرف إن فيه تحديث
  Future<Response> _appLatest(Request req) async {
    final r = await pool.execute('''
      SELECT version_code, version_name, notes, size, sha256, forced FROM app_releases
      WHERE status = 'published' ORDER BY version_code DESC LIMIT 1
    ''');
    final m = await pool.execute('''
      SELECT COALESCE(MAX(version_code), 0) FROM app_releases
      WHERE status = 'published' AND forced
    ''');
    if (r.isEmpty) return _json({'ok': true, 'versionCode': 0});
    final x = r.first;
    final f = await _releaseFile(pool, x[0] as int, req.url.queryParameters['abi'] ?? '');
    return _json({
      'ok': true,
      'versionCode': x[0], 'versionName': x[1], 'notes': x[2],
      'size': f?.size ?? x[3], 'sha256': f?.sha256 ?? x[4],
      'forced': x[5], 'minVersionCode': m.first[0],
    });
  }

  Future<Response> _appApk(Request req, String code) async {
    if (_rateLimited('apk', _clientIp(req), 8, const Duration(hours: 1))) {
      return _json({'ok': false, 'error': 'تحميلات كثيرة، جرّب بعد ساعة.'}, status: 429);
    }
    final c = int.tryParse(code) ?? -1;
    final r = await pool.execute(
      Sql.named("SELECT 1 FROM app_releases WHERE version_code = @c AND status = 'published'"),
      parameters: {'c': c},
    );
    final f = r.isEmpty ? null : await _releaseFile(pool, c, req.url.queryParameters['abi'] ?? '');
    if (f == null) return _json({'ok': false, 'error': 'النسخة غير متاحة.'}, status: 404);
    final apk = f.apk;
    return Response.ok(apk, headers: {
      'content-type': 'application/vnd.android.package-archive',
      'content-length': '${apk.length}',
      'content-disposition': 'attachment; filename="dawadiya-$code.apk"',
    });
  }

  Future<Map<String, dynamic>> _deleteExpense(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'id');
    final store = await _loadStore(tx, lock: true);
    final i = store.maintenanceExpenses.indexWhere((x) => x.id == id);
    if (i < 0) throw ApiError(404, 'المصروف غير موجود.');
    final e = store.maintenanceExpenses.removeAt(i);
    await _saveStore(tx, store);
    await tx.execute(Sql.named('DELETE FROM expense_images WHERE expense_id = @e'),
        parameters: {'e': id});
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'delete_expense',
        payload: {'id': id, 'itemName': e.itemName, 'amount': e.amount, 'monthKey': e.monthKey});
    return {'deleted': id};
  }

  Future<Map<String, dynamic>> _saveAdmin(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final raw = b['admin'];
    if (raw is! Map) throw ApiError(400, 'بيانات المسؤول مطلوبة.');
    final incoming = AdminAccount.fromJson(Map<String, dynamic>.from(raw));
    final store = await _loadStore(tx, lock: true);
    final i = store.adminAccounts.indexWhere((a) => a.id == incoming.id);
    if (!c.isOwner) {
      // المسؤول يعدّل اسمه وجواله وبريده فقط
      if (i < 0 || store.adminAccounts[i].username != c.username) {
        throw ApiError(403, 'لا تملك صلاحية هذه العملية.');
      }
      final a = store.adminAccounts[i];
      a.name = incoming.name.trim().isEmpty ? a.name : incoming.name.trim();
      a.phone = incoming.phone;
      a.email = incoming.email;
    } else {
      if (incoming.username.trim().isEmpty || incoming.name.trim().isEmpty) {
        throw ApiError(400, 'الاسم واسم المستخدم مطلوبان.');
      }
      final clash = store.adminAccounts.any((a) =>
              a.id != incoming.id &&
              a.username.toLowerCase() == incoming.username.toLowerCase()) ||
          incoming.username.toLowerCase() == store.adminUsername.toLowerCase();
      if (clash) throw ApiError(409, 'اسم المستخدم مستخدم مسبقاً.');
      if (i >= 0 && store.adminAccounts[i].isDismissed) {
        throw ApiError(409, 'هذا المسؤول مُقال، رجّعه من أرشيف المُقالين أول.');
      }
      incoming.dismissedAt = '';
      incoming.dismissedBy = '';
      final current = i >= 0 ? store.adminAccounts[i].password : '';
      // رمز التحقق يحطه المسؤول بنفسه بس، وما يتغير من هنا
      incoming.pin = i >= 0 ? store.adminAccounts[i].pin : '';
      incoming.password = _acceptPassword(incoming.password, current);
      if (incoming.password.isEmpty) throw ApiError(400, 'كلمة المرور مطلوبة.');
      if (strictAuth &&
          !PasswordSecurityUtil.isHashed((raw['password'] ?? '').toString()) &&
          (raw['password'] ?? '').toString().trim().length < 6 &&
          (raw['password'] ?? '').toString().trim().isNotEmpty) {
        throw ApiError(400, 'الكلمة المؤقتة 6 أحرف على الأقل.');
      }
      // كلمة جديدة من المالك = مؤقتة، يغيّرها المسؤول أول دخول
      incoming.passwordChanged = i >= 0 &&
          incoming.password == current &&
          store.adminAccounts[i].passwordChanged;
      if (i >= 0 && (incoming.password != current || !incoming.isActive)) {
        await _revokeAll(tx, 'admin', store.adminAccounts[i].username);
      }
      if (i >= 0) {
        store.adminAccounts[i] = incoming;
      } else {
        store.adminAccounts.add(incoming);
      }
    }
    await _saveStore(tx, store);
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'save_admin',
        payload: {'id': incoming.id, 'username': incoming.username});
    return {'id': incoming.id};
  }

  // ------------------------------------------------------- deposits

  /// مبلغ صالح: أكبر من صفر، بالهللة بالضبط (ما يزيد عن رقمين بعد الفاصلة)، وفي حدود المعقول
  static double _money(Map<String, dynamic> b, String k, {double max = 10000000}) {
    final v = _num(b, k);
    if (v <= 0) throw ApiError(400, 'المبلغ يجب أن يكون أكبر من صفر.');
    if (v > max) throw ApiError(400, 'المبلغ أكبر من الحد المسموح.');
    if ((riyalsToHalalas(v) - v * 100).abs() > 0.0001) {
      throw ApiError(400, 'المبلغ ما يقبل أكثر من رقمين بعد الفاصلة.');
    }
    return v;
  }

  /// رقم الإيصال بعد التنظيف (بدون مسافات، وحروف كبيرة) للمقارنة
  static String _receiptKey(String s) => s.replaceAll(RegExp(r'\s+'), '').toUpperCase();

  /// هل نفس رقم الإيصال على نفس الوسيلة مستخدم في طلب ثاني (ينتظر أو معتمد)؟
  Future<bool> _receiptUsed(TxSession tx, String channel, String receipt, {String? exceptId}) async {
    final r = await tx.execute(
      Sql.named('''
        SELECT 1 FROM deposits
        WHERE status IN ('pending', 'confirmed') AND id <> @x
          AND doc->>'channel' = @c
          AND upper(regexp_replace(doc->>'receiptLabel', '\\s+', '', 'g')) = @r
        LIMIT 1
      '''),
      parameters: {'x': exceptId ?? '', 'c': channel, 'r': _receiptKey(receipt)},
    );
    return r.isNotEmpty;
  }

  Future<Map<String, dynamic>> _submitDeposit(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final m = await _loadMeter(tx, c.meterId!);
    final amount = _money(b, 'amount', max: 5000000);
    final id = _str(b, 'id', required: false).isEmpty ? newId('DEP') : _str(b, 'id');
    if (!RegExp(r'^[A-Za-z0-9_\-]{4,64}$').hasMatch(id)) {
      throw ApiError(400, 'معرّف الطلب غير صالح.');
    }
    final channel = _str(b, 'channel');
    final receipt = _str(b, 'receiptLabel');
    if (channel.length > 40) throw ApiError(400, 'اسم وسيلة الدفع طويل.');
    if (receipt.length > 64) throw ApiError(400, 'رقم الإيصال طويل.');
    // نفس الطلب انرسل مرتين (ضعف الشبكة): نرجع نفسه بدون تكرار
    final same = await tx.execute(
      Sql.named('SELECT doc::text, meter_id FROM deposits WHERE id = @id'),
      parameters: {'id': id},
    );
    if (same.isNotEmpty) {
      if (same.first[1] != m.id) throw ApiError(409, 'معرّف الطلب مستخدم.');
      return {'deposit': jsonDecode(same.first[0] as String)};
    }
    // إيصال واحد ما ينحسب مرتين (ولا لعميلين)
    await tx.execute('SELECT pg_advisory_xact_lock(7302)');
    if (await _receiptUsed(tx, channel, receipt)) {
      throw ApiError(409, 'رقم الإيصال هذا مستخدم في طلب ثاني. تأكد من الرقم.');
    }
    final pendingCount = await tx.execute(
      Sql.named("SELECT count(*) FROM deposits WHERE meter_id = @m AND status = 'pending'"),
      parameters: {'m': m.id},
    );
    if ((pendingCount.first[0] as int) >= 5) {
      throw ApiError(429, 'عندك 5 طلبات تنتظر المراجعة. انتظر لين تنراجع.');
    }
    List<int>? image;
    final img = (b['imageBase64'] ?? '').toString();
    if (img.isNotEmpty) {
      try {
        image = base64Decode(img);
      } catch (_) {
        throw ApiError(400, 'صورة الإيصال غير صالحة.');
      }
      if (image.length > 400 * 1024) throw ApiError(413, 'صورة الإيصال كبيرة جداً.');
    }
    final sub = DepositReceiptSubmission(
      id: id,
      clientId: m.id,
      clientName: m.clientName,
      meterNumber: m.meterNumber,
      phone: m.phone,
      channel: channel,
      amount: amount,
      receiptLabel: receipt,
      timestamp: formatFullTimestamp(DateTime.now()),
    );
    await tx.execute(
      Sql.named('''
        INSERT INTO deposits (id, meter_id, doc, image) VALUES (@id, @m, @doc::jsonb, @img)
      '''),
      parameters: {
        'id': id,
        'm': m.id,
        'doc': jsonEncode(sub.toJson()),
        'img': image == null ? null : TypedValue(Type.byteArray, image),
      },
    );
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'submit_deposit', meterId: m.id,
        payload: {'id': id, 'amount': amount, 'channel': sub.channel});
    return {'deposit': sub.toJson()};
  }

  Future<Map<String, dynamic>> _decideDeposit(
      TxSession tx, TokenClaims c, Map<String, dynamic> b, bool approve) async {
    final id = _str(b, 'depositId');
    final r = await tx.execute(
      Sql.named('SELECT doc::text, meter_id, status FROM deposits WHERE id = @id FOR UPDATE'),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw ApiError(404, 'الطلب غير موجود.');
    if (r.first[2] != 'pending') throw ApiError(409, 'تمت معالجة هذا الطلب مسبقاً.');
    final sub = DepositReceiptSubmission.fromJson(
        jsonDecode(r.first[0] as String) as Map<String, dynamic>);
    final meterId = r.first[1] as String;
    Map<String, dynamic>? meterOut;
    final note = _clip(_str(b, 'note', required: false), 300);
    if (approve) {
      await tx.execute('SELECT pg_advisory_xact_lock(7302)');
      if (await _receiptUsed(tx, sub.channel, sub.receiptLabel, exceptId: id)) {
        throw ApiError(409, 'رقم الإيصال هذا معتمد أو منتظر في طلب ثاني. ارفض المكرر.');
      }
      final m = await _loadMeter(tx, meterId, lock: true);
      m.creditWallet(sub.amount, channel: sub.channel, receipt: sub.receiptLabel);
      sub.status = 'مؤكد';
      final ev = await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'confirm_deposit', meterId: meterId,
          payload: {'id': id, 'amount': sub.amount, 'walletAfter': m.walletBalance});
      meterOut = await _saveMeter(tx, m, ev);
    } else {
      sub.status = 'مرفوض';
      sub.reviewNote = note;
      final m = await _loadMeter(tx, meterId, lock: true);
      m.addNotification('تم رفض طلب الشحن',
          'طلب شحن ${sub.amount.toStringAsFixed(2)} ر.ي (${sub.receiptLabel}) مرفوض${note.isEmpty ? '' : ': $note'}.');
      final ev = await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'reject_deposit', meterId: meterId,
          payload: {'id': id, 'note': note});
      meterOut = await _saveMeter(tx, m, ev);
    }
    await tx.execute(
      Sql.named('''
        UPDATE deposits SET doc = @doc::jsonb, status = @st, rev = nextval('meter_rev_seq')
        WHERE id = @id
      '''),
      parameters: {
        'doc': jsonEncode(sub.toJson()),
        'st': approve ? 'confirmed' : 'rejected',
        'id': id,
      },
    );
    return {'deposit': sub.toJson(), 'meter': meterOut};
  }

  Future<Response> _listDeposits(Request req, TokenClaims c) async {
    if (c.isStaff) throw ApiError(403, 'غير مسموح.');
    final rows = await pool.execute(
      Sql.named(c.isClient
          ? 'SELECT doc::text, image IS NOT NULL FROM deposits WHERE meter_id = @m ORDER BY created_at DESC'
          : 'SELECT doc::text, image IS NOT NULL FROM deposits ORDER BY created_at DESC LIMIT 500'),
      parameters: c.isClient ? {'m': c.meterId} : {},
    );
    return _json({
      'ok': true,
      'deposits': [
        for (final r in rows)
          {...(jsonDecode(r[0] as String) as Map<String, dynamic>), 'hasImage': r[1]}
      ],
    });
  }

  Future<Response> _depositImage(Request req, TokenClaims c, String id) async {
    final r = await pool.execute(
      Sql.named('SELECT image, meter_id FROM deposits WHERE id = @id'),
      parameters: {'id': id},
    );
    if (r.isEmpty || r.first[0] == null) throw ApiError(404, 'لا توجد صورة.');
    if (c.isStaff || (c.isClient && c.meterId != r.first[1])) {
      throw ApiError(403, 'غير مسموح.');
    }
    return Response.ok(r.first[0] as List<int>, headers: {'content-type': 'image/jpeg'});
  }
}
