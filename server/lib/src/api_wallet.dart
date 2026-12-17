// المسؤولين والمحافظ والإيداعات
part of 'app.dart';

extension WalletApi on DawadiyaApi {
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
      // تاريخ الإضافة ما يتغير بعد ما ينحط
      incoming.createdAt = i >= 0
          ? store.adminAccounts[i].createdAt
          : DateTime.now().toUtc().toIso8601String();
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

  /// هل نفس رقم الإيصال على نفس الوسيلة مستخدم في طلب ثاني (ينتظر أو معتمد)؟
  Future<bool> _receiptUsed(TxSession tx, String channel, String receipt, {String? exceptId}) async {
    final r = await tx.execute(
      Sql.named('''
        SELECT 1 FROM deposits
        WHERE status IN ('pending', 'confirmed') AND id <> @x
          AND doc->>'channel' = @c
          AND upper(regexp_replace(translate(doc->>'receiptLabel', '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'),
                                   '[^A-Za-z0-9]', '', 'g')) = @r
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
    if (!_depositChannels.contains(channel)) throw ApiError(400, 'وسيلة الدفع غير معروفة.');
    if (_receiptKey(receipt).length < 3) throw ApiError(400, 'رقم العملية غير صالح.');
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
    // تحويل لسداد فاتورة شهر: لازم الشهر يكون عليه مبلغ
    final forMonth = _str(b, 'forMonth', required: false);
    if (forMonth.isNotEmpty && m.remainingFor(forMonth) <= 0) {
      throw ApiError(409, 'فاتورة $forMonth مسددة أو ما عليها مبلغ.');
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
      forMonth: forMonth,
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
        payload: {
          'id': id, 'amount': amount, 'channel': sub.channel,
          if (forMonth.isNotEmpty) 'forMonth': forMonth,
        });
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
      var ev = await appendEvent(tx,
          actor: c.actorLabel, role: c.role, type: 'confirm_deposit', meterId: meterId,
          payload: {'id': id, 'amount': sub.amount, 'walletAfter': m.walletBalance});
      // تحويل لسداد فاتورة: نسدد من المحفظة مباشرة (الشهر أولاً ثم الأقدم)
      final due = riyalsToHalalas(m.totalUnpaidAmount);
      final have = riyalsToHalalas(sub.amount);
      final payH = have < due ? have : due;
      if (sub.forMonth.isNotEmpty && payH > 0) {
        final pay = double.parse(halalasToRiyalsText(payH));
        final parts = m.applyPayment(pay,
            preferKey: m.remainingFor(sub.forMonth) > 0 ? sub.forMonth : null,
            method: sub.channel,
            by: c.actorLabel,
            fromWallet: true);
        final msg = (await _loadStore(tx)).renderMessage('transfer_approved', {
          'الاسم': m.clientName,
          'الإيصال': sub.receiptLabel,
          'المبلغ': pay.toStringAsFixed(2),
          'الشهر': sub.forMonth,
          'المحفظة': m.walletBalance > 0 ? ' الباقي في محفظتك: ${m.walletBalance.toStringAsFixed(2)} ر.ي.' : '',
        });
        m.addNotification(msg.title, msg.body);
        ev = await appendEvent(tx,
            actor: c.actorLabel, role: c.role, type: 'pay', meterId: meterId,
            payload: {
              'amount': pay,
              'fromWallet': true,
              'method': sub.channel,
              'parts': parts,
              'walletAfter': m.walletBalance,
              'deposit': id,
            });
      }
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

/// مبلغ صالح: أكبر من صفر، بالهللة بالضبط (ما يزيد عن رقمين بعد الفاصلة)، وفي حدود المعقول
double _money(Map<String, dynamic> b, String k, {double max = 10000000}) {
  final v = _num(b, k);
  if (v <= 0) throw ApiError(400, 'المبلغ يجب أن يكون أكبر من صفر.');
  if (v > max) throw ApiError(400, 'المبلغ أكبر من الحد المسموح.');
  if ((riyalsToHalalas(v) - v * 100).abs() > 0.0001) {
    throw ApiError(400, 'المبلغ ما يقبل أكثر من رقمين بعد الفاصلة.');
  }
  return v;
}

/// رقم الإيصال بعد التنظيف (بدون مسافات، وحروف كبيرة) للمقارنة
/// رقم الإيصال بشكل واحد: الأرقام العربية إنجليزية، وبدون رموز ومسافات
String _receiptKey(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩', fa = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = ar.indexOf(ch), j = fa.indexOf(ch);
    b.write(i >= 0 ? '$i' : j >= 0 ? '$j' : ch);
  }
  return b.toString().replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
}

/// وسائل الدفع المعروفة بس (عشان كشف الإيصال المكرر ما يتجاوزه اسم مختلف)
const _depositChannels = {'جيب', 'الكريمي', 'تحويل بنكي'};
