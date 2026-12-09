// واجهة السيرفر (API). كل عملية تغيّر البيانات:
//  - تُنفَّذ بقواعد النواة المشتركة نفسها التي في التطبيق (لا تضيع هللة)
//  - داخل معاملة واحدة مع قفل العداد (لا تتداخل عمليتان على نفس العداد)
//  - برقم عملية فريد opId (إعادة الإرسال لا تكرر الدفع)
//  - وتُكتب في سجل متسلسل بالبصمة لا يقبل التعديل أو الحذف.

import 'dart:convert';

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'auth.dart';
import 'db.dart';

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

  DawadiyaApi(
    this.pool,
    this.signer, {
    this.staffTokenTtl = const Duration(hours: 12),
    this.clientTokenTtl = const Duration(days: 30),
  });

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
    final s = DawadiyaStore()..ensureOwnerAndDefaultAdmin();
    if (ownerPassword != null && ownerPassword.isNotEmpty) {
      s.adminPassword = PasswordSecurityUtil.hashPassword(ownerPassword);
    }
    if (!seedTestAccounts) s.adminAccounts.clear();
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
      ..post('/api/auth/logout', _guard(_logout))
      ..get('/api/me', _guard(_me))
      ..get('/api/settings', _guard(_settings))
      ..get('/api/meters', _guard(_listMeters))
      ..get('/api/meters/<id>', (Request req, String id) => _guard((rq, c) => _getMeter(rq, c, id))(req))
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
        Sql.named(
            'SELECT 1 FROM sessions WHERE id = @id AND NOT revoked AND expires_at > now()'),
        parameters: {'id': claims.sessionId},
      );
      if (s.isEmpty) throw ApiError(401, 'انتهت الجلسة، سجّل الدخول من جديد.');
      return h(req, claims);
    };
  }

  Future<Map<String, dynamic>> _body(Request req) async {
    final text = await req.readAsString();
    if (text.length > 512 * 1024) throw ApiError(413, 'الطلب كبير جداً.');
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
    return d;
  }

  // ------------------------------------------------------------------ login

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

    final result = await pool.runTx((tx) async {
      final store = await _loadStore(tx, lock: true);
      String lockKey;
      String? role;
      String displayName = '';
      String username = '';
      String? meterId;
      MeterRecord? meter;

      if (type == 'admin') {
        username = (b['username'] ?? '').toString().trim();
        lockKey = 'a:${username.toLowerCase()}';
        final lock = store.accountLocks[lockKey];
        if (lock != null && lock.isLocked) {
          return {'locked': true, 'minutes': lock.remainingLock.inMinutes + 1};
        }
        if (username == store.adminUsername.trim() &&
            PasswordSecurityUtil.verifyPassword(password, store.adminPassword)) {
          final pinOk = !store.adminTwoFactorEnabled ||
              PasswordSecurityUtil.verifyPassword(
                  (b['pin'] ?? '').toString().trim(), store.adminTwoFactorPin);
          if (pinOk) {
            role = 'owner';
            displayName = store.adminDisplayName;
            if (PasswordSecurityUtil.needsUpgrade(store.adminPassword)) {
              store.adminPassword = PasswordSecurityUtil.hashPassword(password);
            }
          }
        } else {
          for (final a in store.adminAccounts) {
            if (a.isActive &&
                a.username.trim().toLowerCase() == username.toLowerCase() &&
                PasswordSecurityUtil.verifyPassword(password, a.password)) {
              role = 'admin';
              displayName = a.name;
              username = a.username;
              if (PasswordSecurityUtil.needsUpgrade(a.password)) {
                a.password = PasswordSecurityUtil.hashPassword(password);
              }
              break;
            }
          }
        }
      } else if (type == 'staff') {
        username = (b['username'] ?? '').toString().trim();
        lockKey = 's:${username.toLowerCase()}';
        final lock = store.accountLocks[lockKey];
        if (lock != null && lock.isLocked) {
          return {'locked': true, 'minutes': lock.remainingLock.inMinutes + 1};
        }
        for (final st in store.staffAccounts) {
          if (st.isActive &&
              st.username.trim().toLowerCase() == username.toLowerCase() &&
              PasswordSecurityUtil.verifyPassword(password, st.password)) {
            role = 'staff';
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
        final lock = store.accountLocks[lockKey];
        if (lock != null && lock.isLocked) {
          return {'locked': true, 'minutes': lock.remainingLock.inMinutes + 1};
        }
        final r = await tx.execute(
          Sql.named('SELECT doc::text FROM meters WHERE meter_number = @n FOR UPDATE'),
          parameters: {'n': number},
        );
        if (r.isNotEmpty) {
          final m = MeterRecord.fromJson(
              jsonDecode(r.first[0] as String) as Map<String, dynamic>);
          if (!m.isArchived &&
              m.clientName.trim() == name &&
              PasswordSecurityUtil.verifyPassword(password, m.password)) {
            role = 'client';
            displayName = m.clientName;
            meterId = m.id;
            meter = m;
          }
        }
      } else {
        throw ApiError(400, 'نوع الدخول غير معروف.');
      }

      final lock = store.accountLocks.putIfAbsent(lockKey, () => SecurityLockState());
      if (role == null) {
        lock.failedAttempts += 1;
        if (lock.failedAttempts >= 5) {
          lock.escalationLevel = (lock.escalationLevel + 1).clamp(1, 4);
          lock.lockedUntil = DateTime.now().add(_lockDuration(lock.escalationLevel));
          lock.failedAttempts = 0;
        }
        await _saveStore(tx, store);
        await appendEvent(tx,
            actor: username.isEmpty ? '-' : username,
            role: type,
            type: 'login_failed',
            payload: {'account': lockKey});
        return {'failed': true, 'left': 5 - lock.failedAttempts};
      }

      store.accountLocks.remove(lockKey);
      await _saveStore(tx, store);
      if (meter != null && PasswordSecurityUtil.needsUpgrade(meter.password)) {
        meter.password = PasswordSecurityUtil.hashPassword(password);
        await tx.execute(
          Sql.named('UPDATE meters SET doc = @doc::jsonb WHERE id = @id'),
          parameters: {'doc': jsonEncode(meter.toJson()), 'id': meter.id},
        );
      }
      final sid = newId('S');
      final ttl = role == 'client' ? clientTokenTtl : staffTokenTtl;
      final exp = DateTime.now().toUtc().add(ttl);
      await tx.execute(
        Sql.named(
            'INSERT INTO sessions (id, username, role, expires_at) VALUES (@id, @u, @r, @e::timestamptz)'),
        parameters: {'id': sid, 'u': username, 'r': role, 'e': exp.toIso8601String()},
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
        if (meter != null) 'mustChangePassword': !meter.passwordChanged,
      };
    });

    if (result['locked'] == true) {
      throw ApiError(429,
          'تم إيقاف الدخول لهذا الحساب مؤقتاً. حاول بعد ${result['minutes']} دقيقة.');
    }
    if (result['failed'] == true) {
      throw ApiError(401, 'بيانات الدخول غير صحيحة.');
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
      for (final key in ['adminAccounts', 'staffAccounts']) {
        final list = (out[key] as List?) ?? const [];
        out[key] = [
          for (final a in list) Map<String, dynamic>.from(a as Map)..remove('password')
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
    final rows = await pool.execute(
      Sql.named('SELECT id, rev, doc::text FROM meters WHERE rev > @s ORDER BY rev'),
      parameters: {'s': since},
    );
    var maxRev = since;
    final list = <Map<String, dynamic>>[];
    for (final r in rows) {
      final rev = r[1] as int;
      if (rev > maxRev) maxRev = rev;
      list.add({
        'id': r[0],
        'rev': rev,
        'doc': _publicMeter(jsonDecode(r[2] as String) as Map<String, dynamic>),
      });
    }
    return _json({'ok': true, 'rev': maxRev, 'meters': list});
  }

  Future<Response> _getMeter(Request req, TokenClaims c, String id) async {
    if (c.isClient && c.meterId != id) throw ApiError(403, 'غير مسموح.');
    final m = await _loadMeter(pool, id);
    return _json({'ok': true, 'meter': _publicMeter(m.toJson())});
  }

  Future<Response> _events(Request req, TokenClaims c) async {
    if (!c.isAdmin) throw ApiError(403, 'غير مسموح.');
    final limit = (int.tryParse(req.url.queryParameters['limit'] ?? '') ?? 100).clamp(1, 500);
    final rows = await pool.execute(
      Sql.named(
          'SELECT id, at_text, actor, role, type, meter_id, payload::text FROM events ORDER BY id DESC LIMIT @l'),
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
          Sql.named('SELECT result::text FROM processed_ops WHERE op_id = @op'),
          parameters: {'op': opId},
        );
        return {
          ...(jsonDecode(prev.first[0] as String) as Map<String, dynamic>),
          'replayed': true,
        };
      }
      final result = await _run(tx, c, type, b);
      await tx.execute(
        Sql.named('UPDATE processed_ops SET result = @r::jsonb WHERE op_id = @op'),
        parameters: {'r': jsonEncode(result), 'op': opId},
      );
      return {...result, 'replayed': false};
    });
    return _json({'ok': true, ...out});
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
        _need(c.isAdmin);
        return _pay(tx, c, b);
      case 'set_month_fees':
        _need(c.isAdmin);
        return _setFees(tx, c, b);
      case 'set_unit_price':
        _need(c.isAdmin);
        return _setUnitPrice(tx, c, b);
      case 'archive_meter':
        _need(c.isOwner);
        return _archive(tx, c, b);
      case 'change_password':
        return _changePassword(tx, c, b);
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
    final m = MeterRecord(
      id: newId('MTR'),
      clientName: name,
      meterUsername: number,
      meterNumber: number,
      phone: _str(b, 'phone', required: false),
      password: pass.length >= 4
          ? PasswordSecurityUtil.hashPassword(pass)
          : PasswordSecurityUtil.default1111,
      tariffPerUnit: store.defaultUnitPrice,
      billedMonths: [],
    )
      ..zoneName = _str(b, 'zoneName', required: false)
      ..squareName = _str(b, 'squareName', required: false)
      ..openingBalance = opening;
    await tx.execute(
      Sql.named(
          'INSERT INTO meters (id, meter_number, doc) VALUES (@id, @n, @doc::jsonb)'),
      parameters: {'id': m.id, 'n': number, 'doc': jsonEncode(m.toJson())},
    );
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
    final store = await _loadStore(tx);
    final m = await _loadMeter(tx, id, lock: true);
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
          'unitPrice': store.defaultUnitPrice,
          'amount': m.amountForMonth(month),
        });
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  Future<Map<String, dynamic>> _pay(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    final amount = _num(b, 'amount');
    if (amount <= 0) throw ApiError(400, 'المبلغ يجب أن يكون أكبر من صفر.');
    final month = _str(b, 'month', required: false);
    final fromWallet = b['fromWallet'] == true;
    final method = fromWallet ? 'wallet' : _str(b, 'method', required: false);
    final m = await _loadMeter(tx, id, lock: true);
    if (m.isArchived) throw ApiError(409, 'العداد مؤرشف.');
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
    final sub = _num(b, 'sub');
    final other = _num(b, 'other');
    final m = await _loadMeter(tx, id, lock: true);
    try {
      m.setMonthFees(month, sub: sub, other: other);
    } on StateError catch (e) {
      throw ApiError(409, e.message);
    }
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
    m.isArchived = true;
    m.archivedAt = DateTime.now().toUtc().toIso8601String();
    m.archivedBy = c.actorLabel;
    final ev = await appendEvent(tx,
        actor: c.actorLabel,
        role: c.role,
        type: 'archive_meter',
        meterId: id,
        payload: {'meterNumber': m.meterNumber});
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  Future<Map<String, dynamic>> _changePassword(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final oldP = (b['oldPassword'] ?? '').toString();
    final newP = (b['newPassword'] ?? '').toString();
    if (newP.length < 4) throw ApiError(400, 'كلمة المرور 4 أحرف على الأقل.');
    if (c.isClient) {
      final m = await _loadMeter(tx, c.meterId!, lock: true);
      if (!PasswordSecurityUtil.verifyPassword(oldP, m.password)) {
        throw ApiError(403, 'كلمة المرور الحالية غير صحيحة.');
      }
      m.password = PasswordSecurityUtil.hashPassword(newP);
      m.passwordChanged = true;
      final ev = await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'change_password',
          meterId: m.id, payload: {});
      await _saveMeter(tx, m, ev);
      return {'changed': true};
    }
    final store = await _loadStore(tx, lock: true);
    var ok = false;
    if (c.isOwner) {
      if (PasswordSecurityUtil.verifyPassword(oldP, store.adminPassword)) {
        store.adminPassword = PasswordSecurityUtil.hashPassword(newP);
        ok = true;
      }
    } else if (c.role == 'admin') {
      for (final a in store.adminAccounts) {
        if (a.username == c.username &&
            PasswordSecurityUtil.verifyPassword(oldP, a.password)) {
          a.password = PasswordSecurityUtil.hashPassword(newP);
          ok = true;
        }
      }
    } else if (c.isStaff) {
      for (final s in store.staffAccounts) {
        if (s.username == c.username &&
            PasswordSecurityUtil.verifyPassword(oldP, s.password)) {
          s.password = PasswordSecurityUtil.hashPassword(newP);
          ok = true;
        }
      }
    }
    if (!ok) throw ApiError(403, 'كلمة المرور الحالية غير صحيحة.');
    await _saveStore(tx, store);
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'change_password', payload: {});
    return {'changed': true};
  }
}
