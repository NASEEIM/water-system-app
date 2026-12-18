// الدخول والجلسات
part of 'app.dart';

extension AuthApi on DawadiyaApi {
  Future<Response> _login(Request req) async {
    final b = await _body(req);
    final type = (b['type'] ?? '').toString();
    final password = (b['password'] ?? '').toString();
    if (password.isEmpty) throw ApiError(400, 'أدخل كلمة المرور.');

    final deviceId = _clip(b['deviceId'], 64);
    final deviceLabel = _clip(b['deviceLabel'], 60);
    // رمز توثيق الجوال: جوال دخل قبل برمز التحقق ما ينطلب منه الرمز كل مرة
    final trustToken = _clip(b['trustToken'], 100);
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
      // جهاز سبق ودخل منه نفس الحساب بنجاح: محاولات المهاجم على الحساب أو الشبكة
      // ما تقفله عن صاحبه (يبقى قفل الجهاز نفسه)
      var trusted = false;
      final wantUser = type == 'client'
          ? (b['meterNumber'] ?? '').toString().trim()
          : (b['username'] ?? '').toString().trim();
      final wantRoles = switch (type) {
        'admin' => ['owner', 'admin'],
        'staff' => ['staff'],
        'client' => ['client'],
        _ => <String>[],
      };
      if (wantRoles.isNotEmpty && deviceId.isNotEmpty && wantUser.isNotEmpty) {
        final t = await tx.execute(
          Sql.named('''
            SELECT 1 FROM sessions WHERE lower(username) = lower(@u) AND device_id = @d
            AND role = ANY(@roles) LIMIT 1
          '''),
          parameters: {'u': wantUser, 'd': deviceId, 'roles': TypedValue(Type.textArray, wantRoles)},
        );
        trusted = t.isNotEmpty;
      }
      // قفل على الشبكة: محاولات كثيرة خلال ساعة. ما يقفل جهاز صاحب الحساب
      // (في اليمن ناس كثير يطلعون من نفس عنوان الشبكة)
      if (ip.isNotEmpty && !trusted) {
        final n = await tx.execute(
          Sql.named("SELECT count(*) FROM login_failures WHERE ip = @ip AND at > now() - interval '1 hour'"),
          parameters: {'ip': ip},
        );
        if ((n.first[0] as int) >= ipFailLimit) {
          return {'locked': true, 'minutes': 60, 'network': true};
        }
      }
      var known = false;
      String lockKey;
      String? role;
      var mustSetPin = false;
      // دخل بالرمز نفسه (مو بتوثيق الجوال): نوثّق الجوال بعد الدخول
      var issueTrust = false;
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
          final pinTyped = hasPin &&
              PasswordSecurityUtil.verifyPassword(
                  (b['pin'] ?? '').toString().trim(), store.adminTwoFactorPin);
          final pinOk = !hasPin ||
              pinTyped ||
              await _isTrusted(tx, 'owner', username, deviceId, trustToken);
          if (pinOk) {
            issueTrust = pinTyped;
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
              final pinTyped = hasPin &&
                  PasswordSecurityUtil.verifyPassword((b['pin'] ?? '').toString().trim(), a.pin);
              if (hasPin &&
                  !pinTyped &&
                  !await _isTrusted(tx, 'admin', a.username, deviceId, trustToken)) {
                break;
              }
              issueTrust = pinTyped;
              // المسؤول: الرمز اختياري (تنبيه بس في التطبيق)
              mustSetPin = false;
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
            if (st.pin.isNotEmpty) {
              final typed = (b['pin'] ?? '').toString().trim();
              if (typed.isEmpty) {
                if (!await _isTrusted(tx, 'staff', st.username, deviceId, trustToken)) {
                  throw ApiError(401, kNeedPinMessage);
                }
              } else if (PasswordSecurityUtil.verifyPassword(typed, st.pin)) {
                issueTrust = true;
              } else {
                break; // رمز غلط: محاولة فاشلة
              }
            }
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
          // الاسم يتسامح بالحروف المتشابهة بس (ى/ي، ة/ه، أ/ا)؛ الرقم والكلمة بالضبط
          var pinAllowed = true;
          if (normalizeArabicName(m.clientName) == normalizeArabicName(name) && pwOk) {
            // رمز التحقق (لو العميل مفعّله): مطلوب في الجوال غير الموثّق
            if (m.pin.isNotEmpty) {
              final typed = (b['pin'] ?? '').toString().trim();
              if (typed.isEmpty) {
                if (!await _isTrusted(tx, 'client', number, deviceId, trustToken)) {
                  throw ApiError(401, kNeedPinMessage);
                }
              } else if (PasswordSecurityUtil.verifyPassword(typed, m.pin)) {
                issueTrust = true;
              } else {
                pinAllowed = false; // رمز غلط: محاولة فاشلة
              }
            }
          }
          if (normalizeArabicName(m.clientName) == normalizeArabicName(name) && pwOk && pinAllowed) {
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
        // أقفال الأجهزة ما تكبر بلا حد (معرّفات أجهزة جديدة من مهاجم): نخلي المقفولة حالياً وآخر 300
        final dKeys = store.accountLocks.keys.where((k) => k.startsWith('d:')).toList();
        if (dKeys.length > 300) {
          for (final k in dKeys) {
            final l = store.accountLocks[k];
            if (l != null && !l.isLocked && l.failedAttempts <= 1) store.accountLocks.remove(k);
          }
          final left = store.accountLocks.keys.where((k) => k.startsWith('d:')).toList();
          for (final k in left.take(left.length > 300 ? left.length - 300 : 0)) {
            if (store.accountLocks[k]?.isLocked != true) store.accountLocks.remove(k);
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
      // العميل والموظف (قارئ العدادات) يبقون داخلين شهر، المسؤول والمالك 12 ساعة
      final ttl = role == 'client' || role == 'staff' ? clientTokenTtl : staffTokenTtl;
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
          INSERT INTO sessions (id, username, role, expires_at, device_id, device_label, display_name, ip,
            must_change, app_version, country, city)
          VALUES (@id, @u, @r, @e::timestamptz, @d, @dl, @dn, @ip, @mc, @av, @cc, @ct)
        '''),
        parameters: {
          'id': sid, 'u': username, 'r': role, 'e': exp.toIso8601String(),
          'd': deviceId, 'dl': deviceLabel, 'dn': _clip(displayName, 80), 'ip': ip,
          'av': _clip(b['appVersion'], 20),
          'cc': _clip(req.headers['cf-ipcountry'], 4),
          'ct': _clip(_decodeCity(req.headers['cf-ipcity']), 40),
          'mc': meter != null && !meter.passwordChanged,
        },
      );
      String? newTrust;
      if (issueTrust && deviceId.isNotEmpty) {
        newTrust = await _trustDevice(tx, role!, username, deviceId);
      }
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
        if (newTrust != null) 'trustToken': newTrust,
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
  /// وجلسات الموظفين، والموظف والعميل جلساتهم بس.
  Future<Response> _listSessions(Request req, TokenClaims c) async {
    final where = c.isOwner
        ? "role IN ('owner','admin','staff')"
        : c.isAdmin
            ? "((role = 'admin' AND username = @u) OR role = 'staff')"
            : "(role = @r AND username = @u)";
    final idle = await _sessionIdleDays();
    final rows = await pool.execute(
      Sql.named('''
        SELECT id, username, role, display_name, device_id, device_label,
               created_at, last_seen, app_version, country, city,
               last_seen > now() - interval '3 minutes'
        FROM sessions WHERE NOT revoked AND expires_at > now() AND $where
          AND (@idle = 0 OR last_seen > now() - make_interval(days => @idle))
        ORDER BY last_seen DESC LIMIT 150
      '''),
      parameters: {
        'idle': idle,
        if (!c.isOwner) 'u': c.username,
        if (!c.isAdmin) 'r': c.role,
      },
    );
    final failures = <Map<String, dynamic>>[];
    if (c.isAdmin) {
      final fw = c.isOwner ? "kind IN ('admin','staff')" : "kind = 'staff'";
      final f = await pool.execute('''
        SELECT at, kind, account, known, device_label FROM login_failures
        WHERE $fw AND at > now() - interval '7 days' ORDER BY at DESC LIMIT 200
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
      'idleDays': idle,
      'sessions': [
        for (final r in rows)
          {
            'id': r[0], 'username': r[1], 'role': r[2], 'displayName': r[3],
            'deviceId': r[4], 'device': r[5],
            'createdAt': (r[6] as DateTime).toUtc().toIso8601String(),
            'lastSeen': (r[7] as DateTime).toUtc().toIso8601String(),
            'appVersion': r[8], 'country': r[9], 'city': r[10],
            'online': r[11] == true,
            'current': r[0] == c.sessionId,
          }
      ],
      'failures': failures,
    });
  }

  // إنهاء الجلسات الخاملة تلقائياً (يختار المدة المالك). محفوظة في ops_state
  static int _idleDaysCache = 0;
  static DateTime _idleDaysAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<int> _sessionIdleDays() async {
    if (DateTime.now().difference(_idleDaysAt) < const Duration(seconds: 60)) return _idleDaysCache;
    try {
      final r = await pool.execute(
          Sql.named('SELECT value FROM ops_state WHERE key = @k'), parameters: {'k': 'session_idle_days'});
      _idleDaysCache = r.isEmpty ? 0 : (int.tryParse('${r.first[0]}') ?? 0);
    } catch (_) {
      _idleDaysCache = 0;
    }
    _idleDaysAt = DateTime.now();
    return _idleDaysCache;
  }

  Future<Response> _setSessionIdle(Request req, TokenClaims c) async {
    if (!c.isOwner) throw ApiError(403, 'للمالك فقط.');
    final b = await _body(req);
    final days = (b['days'] as num?)?.toInt() ?? -1;
    if (!const [0, 7, 30, 90, 365].contains(days)) throw ApiError(400, 'مدة غير صالحة.');
    await pool.runTx((tx) async {
      await tx.execute(
        Sql.named('INSERT INTO ops_state (key, value) VALUES (@k, @v) '
            'ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value'),
        parameters: {'k': 'session_idle_days', 'v': '$days'},
      );
      await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'session_idle', payload: {'days': days});
    });
    _idleDaysCache = days;
    _idleDaysAt = DateTime.now();
    return _json({'ok': true, 'idleDays': days});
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
      // جلسة انقفلت من جوال ثاني: الجوال يرجع يطلب رمز التحقق
      if (!own || c.sessionId != id) {
        final d = await tx.execute(Sql.named('SELECT device_id FROM sessions WHERE id = @id'),
            parameters: {'id': id});
        final dev = d.isEmpty ? '' : d.first[0] as String;
        if (dev.isNotEmpty) await _untrust(tx, role, u, onlyDevice: dev);
      }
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
      await _untrust(tx, c.role, c.username, exceptSession: c.sessionId);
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
      // على كلمة مؤقتة: الاسم والرقم بس، لين يغيّر الكلمة
      out['meter'] = req.context['mustChange'] == true
          ? {
              'id': m.id, 'meterNumber': m.meterNumber, 'meterUsername': m.meterUsername,
              'clientName': m.clientName, 'passwordChanged': false,
            }
          : _publicMeter(m.toJson());
    }
    return _json(out);
  }
}

/// رد الدخول لما الحساب عنده رمز تحقق والجوال غير موثّق (التطبيق يطلب الرمز ويعيد)
const kNeedPinMessage = 'رمز التحقق مطلوب.';

String _decodeCity(String? v) {
  if (v == null || v.isEmpty) return '';
  try {
    return Uri.decodeComponent(v);
  } catch (_) {
    return v;
  }
}
