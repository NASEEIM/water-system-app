// الإعدادات والعدادات والأوامر
part of 'app.dart';

extension CommandsApi on DawadiyaApi {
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

  /// سجل الرقابة من السيرفر: كل الأجهزة، مع فلترة بالفترة والنوع والبحث،
  /// وعدد العمليات لكل نوع في نفس الفترة (لأيقونات الأقسام).
  Future<Response> _events(Request req, TokenClaims c) async {
    if (!c.isAdmin) throw ApiError(403, 'غير مسموح.');
    final qp = req.url.queryParameters;
    final limit = (int.tryParse(qp['limit'] ?? '') ?? 100).clamp(1, 1000);
    final from = DateTime.tryParse(qp['from'] ?? '');
    final to = DateTime.tryParse(qp['to'] ?? '');
    final types = (qp['types'] ?? '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => RegExp(r'^[a-z_]{1,40}$').hasMatch(e))
        .toList();
    final q = (qp['q'] ?? '').trim();
    final where = <String>[];
    final params = <String, Object?>{'l': limit};
    // تحركات المالك ما تظهر في سجلات المسؤولين
    if (!c.isOwner) where.add("role <> 'owner'");
    // المسؤول يشوف السجل من يوم ما انضاف وبعده بس
    final since = await _adminSince(pool, c);
    if (since != null) {
      where.add('at >= @since');
      params['since'] = since;
    }
    if (from != null) {
      where.add('at >= @from');
      params['from'] = from.toUtc();
    }
    if (to != null) {
      where.add('at < @to');
      params['to'] = to.toUtc();
    }
    final base = [...where];
    if (types.isNotEmpty) {
      where.add('type = ANY(@types)');
      params['types'] = TypedValue(Type.textArray, types);
    }
    if (q.isNotEmpty && q.length <= 60) {
      where.add("(payload_text ILIKE @q OR actor ILIKE @q OR coalesce(meter_id, '') ILIKE @q)");
      params['q'] = '%${q.replaceAll('%', '').replaceAll('_', r'\_')}%';
    }
    String w(List<String> x) => x.isEmpty ? '' : 'WHERE ${x.join(' AND ')}';
    final rows = await pool.execute(
      Sql.named('SELECT id, at_text, actor, role, type, meter_id, payload::text, at '
          'FROM events ${w(where)} ORDER BY id DESC LIMIT @l'),
      parameters: params,
    );
    final countParams = Map<String, Object?>.from(params)
      ..remove('l')
      ..remove('types')
      ..remove('q');
    final counts = await pool.execute(
      Sql.named('SELECT type, count(*) FROM events ${w(base)} GROUP BY type'),
      parameters: countParams,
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
            'payload': _eventPayloadFor(c, jsonDecode(r[6] as String) as Map<String, dynamic>),
            'atIso': (r[7] as DateTime).toUtc().toIso8601String(),
          }
      ],
      'counts': {for (final r in counts) r[0] as String: (r[1] as num).toInt()},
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
      // رمز التحقق إجباري للمالك بس (المسؤول والعميل والمحصّل اختياري)
      if (strictAuth && c.isOwner && !_pinFree.contains(type) && !await _hasPin(tx, c)) {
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

  /// بداية سجل الرقابة للمسؤول: تاريخ إضافته (null للمالك)
  Future<DateTime?> _adminSince(Session s, TokenClaims c) async {
    if (c.isOwner || !c.isAdmin) return null;
    final store = await _loadStore(s);
    for (final a in store.adminAccounts) {
      if (a.username.toLowerCase() != c.username.toLowerCase()) continue;
      final d = DateTime.tryParse(a.createdAt);
      if (d != null) return d.toUtc();
    }
    // مسؤول قديم بدون تاريخ: من أول مرة انحفظ حسابه
    final r = await s.execute(
      Sql.named("SELECT min(at) FROM events WHERE type = 'save_admin' "
          "AND role = 'owner' AND lower(payload->>'username') = lower(@u)"),
      parameters: {'u': c.username},
    );
    final at = r.isEmpty ? null : r.first[0] as DateTime?;
    // ما لقينا شي: من الحين (ما يشوف أي شي قبل)
    return (at ?? DateTime.now()).toUtc();
  }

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
      TxSession tx, TokenClaims c, Map<String, dynamic> b, {bool remove = false}) async {
    final pin = (b['pin'] ?? '').toString().trim();
    final pw = (b['password'] ?? '').toString();
    if (!remove) {
      if (!RegExp(r'^[0-9]{4,6}$').hasMatch(pin)) throw ApiError(400, 'رمز التحقق 4 إلى 6 أرقام.');
      if (RegExp(r'^(.)\1+$').hasMatch(pin) || '01234567890'.contains(pin) || '09876543210'.contains(pin)) {
        throw ApiError(400, 'رمز التحقق سهل، اختر أرقام ثانية.');
      }
    }
    final newHash = remove ? '' : PasswordSecurityUtil.hashPassword(pin);
    if ((_pwGuesses[c.sessionId] ?? 0) >= 5) {
      await pool.execute(Sql.named('UPDATE sessions SET revoked = true WHERE id = @id'),
          parameters: {'id': c.sessionId});
      throw ApiError(401, 'محاولات خاطئة كثيرة. سجّل الدخول من جديد.');
    }
    var ok = false;
    if (c.isClient) {
      // العميل: الرمز في عداده
      final m = await _loadMeter(tx, c.meterId!, lock: true);
      if (PasswordSecurityUtil.verifyPassword(pw, m.password)) {
        m.pin = newHash;
        ok = true;
        final ev = await appendEvent(tx,
            actor: c.actorLabel, role: c.role, type: remove ? 'remove_pin' : 'set_pin',
            meterId: m.id, payload: {});
        await _saveMeter(tx, m, ev);
      }
    } else {
      final store = await _loadStore(tx, lock: true);
      if (c.isOwner) {
        if (PasswordSecurityUtil.verifyPassword(pw, store.adminPassword)) {
          store.adminTwoFactorPin = newHash;
          store.adminTwoFactorEnabled = true;
          ok = true;
        }
      } else if (c.isStaff) {
        for (final s in store.staffAccounts) {
          if (s.username == c.username && PasswordSecurityUtil.verifyPassword(pw, s.password)) {
            s.pin = newHash;
            ok = true;
          }
        }
      } else {
        for (final a in store.adminAccounts) {
          if (a.username == c.username && PasswordSecurityUtil.verifyPassword(pw, a.password)) {
            a.pin = newHash;
            ok = true;
          }
        }
      }
      if (ok) await _saveStore(tx, store);
    }
    if (!ok) {
      _pwGuesses[c.sessionId] = (_pwGuesses[c.sessionId] ?? 0) + 1;
      throw ApiError(403, 'كلمة المرور غير صحيحة.');
    }
    if (remove) {
      await _untrust(tx, c.role, c.username);
      return {'pinSet': false};
    }
    // الجوالات الثانية المفتوحة على الحساب تطلع
    // رمز جديد: كل الجوالات (حتى الموثقة) ترجع تطلبه، وهذا الجوال يتوثّق
    await _untrust(tx, c.role, c.username);
    await _revokeAll(tx, c.role, c.username, except: c.sessionId);
    if (!c.isClient) {
      await appendEvent(tx, actor: c.actorLabel, role: c.role, type: 'set_pin', payload: {});
    }
    final dev = await tx.execute(Sql.named('SELECT device_id FROM sessions WHERE id = @id'),
        parameters: {'id': c.sessionId});
    final deviceId = dev.isEmpty ? '' : dev.first[0] as String;
    return {
      'pinSet': true,
      if (deviceId.isNotEmpty) 'trustToken': await _trustDevice(tx, c.role, c.username, deviceId),
    };
  }

  /// يطلّع الحساب من كل الجوالات (ما عدا الجلسة [except] إن وُجدت)
  /// ويلغي توثيق جوالاته لرمز التحقق (ما عدا جوال الجلسة [except])
  Future<void> _revokeAll(TxSession tx, String role, String username, {String? except}) async {
    await _untrust(tx, role, username, exceptSession: except);
    await tx.execute(
      Sql.named('''
        UPDATE sessions SET revoked = true
        WHERE role = @r AND lower(username) = lower(@u) AND NOT revoked AND id <> @x
      '''),
      parameters: {'r': role, 'u': username, 'x': except ?? ''},
    );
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
      case 'collect_cash':
        _need(c.isAdmin || c.isStaff);
        return _collectCash(tx, c, b);
      case 'mark_skipped':
        _need(c.isAdmin || c.isStaff);
        return _markSkipped(tx, c, b);
      case 'hand_over_cash':
        _need(c.isAdmin);
        return _handOverCash(tx, c, b);
      case 'cancel_cash':
        _need(c.isAdmin);
        return _cancelCash(tx, c, b);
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
        return _setMyPin(tx, c, b);
      case 'remove_my_pin':
        _need(!c.isOwner);
        return _setMyPin(tx, c, b, remove: true);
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
      case 'delete_admin':
        _need(c.isOwner);
        return _deleteAdmin(tx, c, b);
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
      case 'send_broadcast':
        _need(c.isAdmin);
        return _sendBroadcast(tx, c, b);
      case 'end_announcement':
        _need(c.isAdmin);
        return _endAnnouncement(tx, c, b);
      case 'email_send_code':
        _need(c.isClient);
        return _emailSendCode(tx, c, b);
      case 'email_verify':
        _need(c.isClient);
        return _emailVerify(tx, c, b);
      case 'email_remove':
        _need(c.isClient);
        return _emailRemove(tx, c, b);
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
      case 'publish_windows':
        _need(c.isOwner);
        return _windowsReleaseCmd(tx, c, b, 'publish');
      case 'unpublish_windows':
        _need(c.isOwner);
        return _windowsReleaseCmd(tx, c, b, 'unpublish');
      case 'delete_windows':
        _need(c.isOwner);
        return _windowsReleaseCmd(tx, c, b, 'delete');
      case 'archive_windows':
        _need(c.isOwner);
        return _windowsReleaseCmd(tx, c, b, 'archive');
      case 'unarchive_windows':
        _need(c.isOwner);
        return _windowsReleaseCmd(tx, c, b, 'unarchive');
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
}

// عمليات مسموحة قبل ما يحط المالك أو المسؤول رمز التحقق
const _pinFree = {'change_password', 'set_my_pin', 'publish_release'};

// المحصّل يستلم القراءات والأماكن بس: لا مبالغ ولا محافظ ولا جوالات ولا ملاحظات
const _staffMeterKeys = {
  'id', 'clientName', 'meterUsername', 'meterNumber', 'previousReading',
  'currentReading', 'billedMonths', 'createdMonth', 'createdAt',
  'monthPreviousReadings', 'monthCurrentReadings', 'meterResetStartReadings',
  'meterCarryOverConsumption', 'replacementNotes', 'physicalDeviceSerial',
  'meterNumberHistory', 'accountNumber', 'zoneName', 'squareName', 'isArchived',
  'monthSkips',
};

Map<String, dynamic> _staffMeter(Map<String, dynamic> doc) =>
    {for (final e in doc.entries) if (_staffMeterKeys.contains(e.key)) e.key: e.value};

/// يقص نتيجة العملية للمحصّل (لو فيها عداد)
void _staffView(Map<String, dynamic> out) {
  final m = out['meter'];
  if (m is Map && m['doc'] is Map) {
    out['meter'] = {...m, 'doc': _staffMeter(Map<String, dynamic>.from(m['doc'] as Map))};
  }
}

String _str(Map<String, dynamic> b, String k, {bool required = true}) {
  final v = (b[k] ?? '').toString().trim();
  if (required && v.isEmpty) throw ApiError(400, 'الحقل $k مطلوب.');
  return v;
}

double _num(Map<String, dynamic> b, String k) {
  final v = b[k];
  final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  if (d == null || d.isNaN || d.isInfinite) throw ApiError(400, 'الحقل $k رقم غير صالح.');
  return d;
}

String _month(Map<String, dynamic> b, String k) {
  final m = _str(b, k);
  if (monthSortRank(m) == null) throw ApiError(400, 'الشهر غير صالح: $m');
  return m;
}

/// ما نقبل فواتير لشهور بعيدة في المستقبل (شهر قراءة لاحق يقفل الشهور اللي قبله)
void _notFutureMonth(String month) {
  final now = DateTime.now().toUtc().add(const Duration(hours: 3));
  final limit = now.year * 12 + (now.month - 1) + 1; // الشهر الحالي + شهر سماح
  final rank = monthSortRank(month);
  if (rank != null && rank > limit) {
    throw ApiError(400, 'ما يصير تسجيل شهر $month لأنه في المستقبل.');
  }
}

/// نسخة العداد المحذوف للمالك بس، وبدون كلمة المرور ورمز الاستعادة
Map<String, dynamic> _eventPayloadFor(TokenClaims c, Map<String, dynamic> p) {
  final snap = p['snapshot'];
  if (snap is Map) {
    if (!c.isOwner) {
      p.remove('snapshot');
    } else {
      p['snapshot'] = Map<String, dynamic>.from(snap)
        ..remove('password')
        ..remove('recoveryCode');
    }
  }
  return p;
}
