// العدادات والقراءات والسداد والمصروفات
part of 'app.dart';

extension MetersApi on DawadiyaApi {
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
    // ما انكتبت كلمة: المؤقتة الافتراضية 1111 (العميل يغيّرها إجبارياً أول دخول)
    final typedPass = _str(b, 'password', required: false);
    final pass = typedPass.isEmpty ? kDefaultClientTempPassword : typedPass;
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
    // حد أعلى للاستهلاك: رقم زايد بالغلط يطلع فاتورة ضخمة ما تتعدل
    if (reading > 0 && reading - m.previousReadingForMonth(month) > 5000) {
      throw ApiError(400, 'الاستهلاك أكبر من 5000 م³ في شهر. تأكد من القراءة.');
    }
    var phone = '';
    if (c.isStaff) {
      for (final s in store.staffAccounts) {
        if (s.username == c.username) phone = s.phone;
      }
    } else if (c.isAdmin) {
      for (final a in store.adminAccounts) {
        if (a.username == c.username) phone = a.phone;
      }
    }
    final err = m.recordReading(month, reading,
        tariff: store.defaultUnitPrice,
        collectorName: c.isOwner ? store.adminDisplayName : c.displayName,
        collectorPhone: phone,
        warnThreshold: store.debtAlertEnabled ? store.debtAlertThreshold : 0);
    if (err != null) throw ApiError(409, err);
    // فاتورة جديدة: إشعار للعميل بالمبلغ واللي عليه
    final billAmt = m.amountForMonth(month);
    if (billAmt > 0) {
      final msg = store.renderMessage('invoice', {
        'الاسم': m.clientName,
        'الشهر': month,
        'القراءة': reading.toStringAsFixed(0),
        'المبلغ': billAmt.toStringAsFixed(2),
        'المتبقي': m.totalUnpaidAmount.toStringAsFixed(2),
        'إنذار': m.invoiceWarning(month) ? ' ⚠️ عليكم إنذار فصل، نرجو السداد.' : '',
      });
      m.addNotification(msg.title, msg.body);
    }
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
    final note = _clip(_str(b, 'note', required: false), 200);
    final m = await _loadMeter(tx, id, lock: true);
    final List<Map<String, dynamic>> parts;
    try {
      parts = m.applyPayment(amount,
          preferKey: month.isEmpty ? null : month,
          method: method.isEmpty ? 'cash' : method,
          by: c.actorLabel,
          fromWallet: fromWallet,
          note: note);
    } on StateError catch (e) {
      throw ApiError(409, e.message);
    }
    // إشعار للعميل (يوصل جواله وبريده المؤكد)
    final dueNow = m.totalUnpaidAmount;
    final msg = (await _loadStore(tx)).renderMessage(fromWallet ? 'payment_wallet' : 'payment', {
      'الاسم': m.clientName,
      'المبلغ': amount.toStringAsFixed(2),
      'المتبقي': dueNow.toStringAsFixed(2),
      'حالة_الحساب': dueNow > 0 ? 'المتبقي عليكم: ${dueNow.toStringAsFixed(2)} ر.ي.' : 'ما عليكم شي الحين 👍',
      'المحفظة': m.walletBalance > 0 ? ' رصيد محفظتك: ${m.walletBalance.toStringAsFixed(2)} ر.ي.' : '',
      'ملاحظة': note.isNotEmpty ? ' ملاحظة: $note' : '',
    });
    m.addNotification(msg.title, msg.body);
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
          if (note.isNotEmpty) 'note': note,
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
      if (m.pin.isNotEmpty &&
          !PasswordSecurityUtil.verifyPassword((b['pin'] ?? '').toString().trim(), m.pin)) {
        _pwGuesses[c.sessionId] = (_pwGuesses[c.sessionId] ?? 0) + 1;
        throw ApiError(403, 'رمز التحقق (PIN) غير صحيح.');
      }
      if (!PasswordSecurityUtil.verifyPassword(oldP, m.password)) {
        _pwGuesses[c.sessionId] = (_pwGuesses[c.sessionId] ?? 0) + 1;
        throw ApiError(403, 'كلمة المرور الحالية غير صحيحة.');
      }
      m.password = PasswordSecurityUtil.hashPassword(newP);
      m.passwordChanged = true;
      await _revokeAll(tx, 'client', m.meterNumber, except: c.sessionId);
      await tx.execute(Sql.named('UPDATE sessions SET must_change = false WHERE id = @id'),
          parameters: {'id': c.sessionId});
      final ev = await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'change_password',
          meterId: m.id, payload: {});
      await _saveMeter(tx, m, ev);
      return {'changed': true};
    }
    final store = await _loadStore(tx, lock: true);
    // المالك والمسؤول: تغيير الكلمة يحتاج رمز التحقق (لو عنده رمز)،
    // عشان جوال موثّق مفتوح ما يكفي لتغيير الكلمة
    {
      var pinHash = '';
      if (c.isOwner) {
        if (store.adminTwoFactorEnabled) pinHash = store.adminTwoFactorPin;
      } else if (c.isStaff) {
        for (final s in store.staffAccounts) {
          if (s.username == c.username) pinHash = s.pin;
        }
      } else {
        for (final a in store.adminAccounts) {
          if (a.username == c.username) pinHash = a.pin;
        }
      }
      if (pinHash.isNotEmpty &&
          !PasswordSecurityUtil.verifyPassword((b['pin'] ?? '').toString().trim(), pinHash)) {
        _pwGuesses[c.sessionId] = (_pwGuesses[c.sessionId] ?? 0) + 1;
        throw ApiError(403, 'رمز التحقق (PIN) غير صحيح.');
      }
    }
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
    // مبالغ استلمها محصّل (عُهدة): تنلغى من سجل التحصيل بس، عشان حساب العُهدة ما يختل
    if ((m.monthPayments[month] ?? const []).any((p) => (p['ref'] ?? '').toString().isNotEmpty)) {
      throw ApiError(409, 'في هذا الشهر مبالغ استلمها محصّل. ألغها من «سجل التحصيل» بزر الإلغاء.');
    }
    final amount = m.paidForMonth(month);
    final err = m.cancelMonthPayments(month);
    if (err != null) throw ApiError(409, err);
    final ev = await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'cancel_month_payments',
        meterId: id, payload: {'month': month, 'amount': amount});
    return {'meter': await _saveMeter(tx, m, ev)};
  }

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
      if (k == 'notifications' && c.isClient) {
        // العميل يعلّم إشعاراته مقروءة أو يحذفها بس: نص الإشعار ينحفظ من السيرفر،
        // وأي إشعار جديد أو معدّل منه ينرمي (ما يقدر يزوّر «استلام مبلغ»)
        final old = {
          for (final n in m.notifications) '${n['id']}': n,
        };
        doc[k] = [
          if (e.value is List)
            for (final n in e.value as List)
              if (n is Map && old.containsKey('${n['id']}'))
                {...old['${n['id']}']!, 'read': n['read'] == true || old['${n['id']}']!['read'] == true},
        ];
        changed.add(k);
        continue;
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
    // إشعار جديد أضافته الإدارة من التطبيق (مثل رفض الشحن): يوصل الجوال والبريد
    if (!c.isClient) {
      final before = {for (final n in m.notifications) '${n['id']}'};
      for (final n in updated.notifications) {
        if (!before.contains('${n['id']}')) updated.pendingOut.add(n);
      }
    }
    final ev = await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'patch_meter', meterId: id,
        payload: {'fields': changed});
    return {'meter': await _saveMeter(tx, updated, ev)};
  }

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
    // رمز التحقق حق الموظف ما يتغير من هنا (هو يحطه أو يشيله بنفسه)
    incoming.pin = i >= 0 ? store.staffAccounts[i].pin : '';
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

  /// حذف نهائي لمسؤول مُقال (للمالك بس). عملياته تبقى في السجل باسمه
  Future<Map<String, dynamic>> _deleteAdmin(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final username = _str(b, 'username');
    final store = await _loadStore(tx, lock: true);
    final i = store.adminAccounts
        .indexWhere((a) => a.username.trim().toLowerCase() == username.toLowerCase());
    if (i < 0) throw ApiError(404, 'المسؤول غير موجود.');
    final a = store.adminAccounts[i];
    if (!a.isDismissed) throw ApiError(409, 'أقِل المسؤول أول، بعدها تقدر تحذفه نهائياً.');
    store.adminAccounts.removeAt(i);
    store.accountLocks.remove('a:${a.username.toLowerCase()}');
    await _saveStore(tx, store);
    await _revokeAll(tx, 'admin', a.username);
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'delete_admin',
        payload: {'username': a.username, 'name': a.name});
    return {'deleted': a.username};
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
}

// حقول العداد التي ليست مالية (المال لا يتغير إلا بالعمليات المخصصة)
const _adminMeterKeys = {
  'clientName', 'meterUsername', 'phone', 'email', 'invoiceNote',
  'monthNotes', 'notifications', 'avatarPreset', 'monthAlerts',
  'accountNumber', 'zoneName', 'squareName', 'collectorName',
  'collectorPhone', 'disconnectionWarning', 'physicalDeviceSerial',
  'receiptSerial',
};
const _clientMeterKeys = {'phone', 'email', 'avatarPreset', 'notifications'};
// الإشعارات: العميل يقدر يعلّمها مقروءة أو يحذفها بس، ما يضيف ولا يعدّل نصها

// حسابات التحويل يغيّرها المسؤول (هو المسؤول عنها)، وكل تغيير يوصل المالك فوراً
const _adminSettingKeys = {
  'invoicePhonesHistory', 'debtAlertEnabled', 'debtAlertText',
  'debtAlertThreshold', 'supportConfig',
};
// حسابات الدفع اللي يحوّل لها العملاء: للمالك بس (المسؤول ما يقدر يحوّل الفلوس لحسابه)
const _ownerSettingKeys = {
  'adminDisplayName', 'adminEmail', 'adminPhone', 'adminTwoFactorEnabled',
  'adminTwoFactorPin', 'kuraimiAccount', 'jaibWalletAccount', 'customPaymentAccount',
  'messageTemplates', 'occasions',
};
// تغييرها يوصل تنبيه بالقيمة القديمة والجديدة
const _watchedSettingKeys = {
  'kuraimiAccount', 'jaibWalletAccount', 'customPaymentAccount', 'supportConfig',
  'adminTwoFactorEnabled', 'messageTemplates', 'occasions',
};

String _acceptPassword(String v, String current) {
  if (v.isEmpty) return current;
  if (PasswordSecurityUtil.isHashed(v)) return v;
  if (v.length < 4) throw ApiError(400, 'كلمة المرور 4 أحرف على الأقل.');
  return PasswordSecurityUtil.hashPassword(v);
}

List<String> _imageIds(MaintenanceExpense e) => [
      for (final p in [...e.replacedPartsImages, ...e.maintenanceInvoiceImages])
        if (p.startsWith('srv:')) p.substring(4),
    ];
