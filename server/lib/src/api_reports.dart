// الفواتير والاسترجاع والبلاغات والموافقات
part of 'app.dart';

extension ReportsApi on DawadiyaApi {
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
          // رمز الاستعادة اللي سواه العميل، أو كود وصله على بريده المؤكد
          if (normalizeArabicName(m.clientName) == normalizeArabicName(name) &&
              ((m.recoveryCode.isNotEmpty &&
                      PasswordSecurityUtil.verifyPassword(code, m.recoveryCode)) ||
                  (code.length == 6 && await _checkEmailResetCode(tx, m.id, code)))) {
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
            lock.escalationLevel = (lock.escalationLevel + 1).clamp(1, 6);
            // رمز الاستعادة 6 أرقام: القفل يتصاعد لين 24 ساعة (عشان التخمين البطيء ما ينجح)
            lock.lockedUntil = DateTime.now().add(lock.escalationLevel >= 6
                ? const Duration(hours: 24)
                : lock.escalationLevel == 5
                    ? const Duration(hours: 6)
                    : _lockDuration(lock.escalationLevel));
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
        await tx.execute("DELETE FROM trusted_devices WHERE role = 'owner'");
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
    await _forgotRequest(number: number, name: name, phone: phone, note: note);
    // نفس الرد دايماً: ما يكشف إذا العداد أو الاسم صحيح
    return _json({'ok': true});
  }

  /// طلب «نسيت كلمة المرور» للإدارة (لو الاسم ورقم العداد متطابقين، ومافيه طلب مفتوح)
  Future<void> _forgotRequest({
    required String number,
    required String name,
    String phone = '',
    String note = '',
    String actor = 'شاشة الدخول',
  }) async {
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
          actor: actor);
      created = true;
    });
    if (created) _bumpChanges();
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
      await _untrust(tx, kind, username);
    }
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role,
        type: dismiss ? 'dismiss_account' : 'restore_account',
        payload: {'kind': kind, 'username': username, 'name': name});
    return {'username': username, 'dismissed': dismiss};
  }

  // ------------------------------------------------------- approvals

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
    // العمليات الخطيرة (مسح، حذف نهائي، بيانات تجريبية) تحتاج رمز التحقق كمان:
    // الجوال الموثّق ما يطلب الرمز في الدخول، فهنا الحماية الثانية
    if (store.adminTwoFactorEnabled &&
        store.adminTwoFactorPin.isNotEmpty &&
        !PasswordSecurityUtil.verifyPassword(
            (b['pin'] ?? '').toString().trim(), store.adminTwoFactorPin)) {
      throw ApiError(403, 'رمز التحقق (PIN) غير صحيح.');
    }
  }
}

const reportKinds = {
  'outage': 'انقطاع الموية',
  'leak': 'تسريب',
  'meter': 'عطل في العداد',
  'bill': 'اعتراض على فاتورة',
  'other': 'أخرى',
  'password': 'نسيت كلمة المرور',
};

/// العمليات اللي يطلبها المسؤول وينفذها السيرفر بعد موافقة المالك
const _approvalTypes = {'cancel_month_payments', 'delete_staff'};
