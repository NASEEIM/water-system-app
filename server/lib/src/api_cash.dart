// المبالغ اللي يستلمها المحصّل من العملاء (العُهدة)، وتوثيق الجوال لرمز التحقق
part of 'app.dart';

/// بصمة رمز توثيق الجوال (ما نحفظ الرمز نفسه)
String _trustHash(String token) => sha256.convert(utf8.encode(token)).toString();

extension CashApi on DawadiyaApi {
  // ------------------------------------------------------- trusted devices

  /// هل هذا الجوال موثّق لهذا الحساب (دخل قبل برمز التحقق)؟
  Future<bool> _isTrusted(TxSession tx, String role, String username, String deviceId, String token) async {
    if (token.isEmpty || deviceId.isEmpty || token.length > 100) return false;
    final r = await tx.execute(
      Sql.named('''
        UPDATE trusted_devices SET last_used = now()
        WHERE token_hash = @h AND role = @r AND lower(username) = lower(@u) AND device_id = @d
          AND created_at > now() - interval '180 days'
        RETURNING 1
      '''),
      parameters: {'h': _trustHash(token), 'r': role, 'u': username, 'd': deviceId},
    );
    return r.isNotEmpty;
  }

  /// يوثّق الجوال للحساب ويرجع الرمز (ينحفظ في الجوال بس)
  Future<String> _trustDevice(TxSession tx, String role, String username, String deviceId) async {
    final token = newId('T') + newId('');
    await tx.execute(
      Sql.named('DELETE FROM trusted_devices WHERE role = @r AND lower(username) = lower(@u) AND device_id = @d'),
      parameters: {'r': role, 'u': username, 'd': deviceId},
    );
    await tx.execute(
      Sql.named('''
        INSERT INTO trusted_devices (token_hash, role, username, device_id)
        VALUES (@h, @r, @u, @d)
      '''),
      parameters: {'h': _trustHash(token), 'r': role, 'u': username, 'd': deviceId},
    );
    return token;
  }

  /// يلغي توثيق جوالات الحساب (كلها، أو كلها ما عدا جوال الجلسة [exceptSession])
  Future<void> _untrust(TxSession tx, String role, String username,
      {String? exceptSession, String? onlyDevice}) async {
    await tx.execute(
      Sql.named('''
        DELETE FROM trusted_devices
        WHERE role = @r AND lower(username) = lower(@u)
          AND (@only = '' OR device_id = @only)
          AND device_id NOT IN (SELECT device_id FROM sessions WHERE id = @x AND device_id <> '')
      '''),
      parameters: {'r': role, 'u': username, 'x': exceptSession ?? '', 'only': onlyDevice ?? ''},
    );
  }

  // ------------------------------------------------------------ custody

  /// المحصّل (أو المسؤول) يستلم مبلغ من العميل: الدين ينقص فوراً، والمبلغ
  /// يبقى «عند المحصّل» لين يسلّمه للإدارة.
  Future<Map<String, dynamic>> _collectCash(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final meterId = _str(b, 'meterId');
    final amount = _money(b, 'amount', max: 2000000);
    final note = _clip(_str(b, 'note', required: false), 200);
    final m = await _loadMeter(tx, meterId, lock: true);
    if (m.isArchived) throw ApiError(409, 'العداد مؤرشف.');
    // الزايد عن دين العميل يروح لمحفظته (ويتعلّم في سجل التحصيل)
    final dueH = riyalsToHalalas(m.totalUnpaidAmount);
    final extraH = riyalsToHalalas(amount) > dueH ? riyalsToHalalas(amount) - dueH : 0;
    final extra = double.parse(halalasToRiyalsText(extraH));
    final id = newId('CASH');
    final who = c.isOwner ? 'المالك' : c.displayName.isEmpty ? c.username : c.displayName;
    final List<Map<String, dynamic>> parts;
    try {
      parts = m.applyPayment(amount,
          method: 'collector', by: c.actorLabel, ref: id, note: note);
    } on StateError catch (e) {
      throw ApiError(409, e.message);
    }
    final split = extraH > 0
        ? ' منها ${(amount - extra).toStringAsFixed(2)} سداد، و${extra.toStringAsFixed(2)} '
            'زيادة أُضيفت لمحفظتك (رصيدك الآن ${m.walletBalance.toStringAsFixed(2)}).'
        : '';
    final msg = (await _loadStore(tx)).renderMessage('cash', {
      'الاسم': m.clientName,
      'المحصل': who,
      'المبلغ': amount.toStringAsFixed(2),
      'التوزيع': split,
      'رقم_العملية': id.substring(4, 12).toUpperCase(),
      'ملاحظة': note.isNotEmpty ? ' ملاحظة: $note' : '',
    });
    m.addNotification(msg.title, msg.body);
    final ev = await appendEvent(tx,
        actor: c.actorLabel,
        role: c.role,
        type: 'pay',
        meterId: meterId,
        payload: {
          'amount': amount,
          'fromWallet': false,
          'method': 'collector',
          'custody': id,
          'parts': parts,
          'walletAfter': m.walletBalance,
          if (extraH > 0) 'toWallet': extra,
          if (note.isNotEmpty) 'note': note,
        });
    await tx.execute(
      Sql.named('''
        INSERT INTO cash_custody (id, collector, collector_name, collector_role, meter_id,
          meter_number, client_name, halalas, note, event_id, wallet_halalas)
        VALUES (@id, @u, @n, @r, @m, @mn, @cn, @h, @note, @e, @w)
      '''),
      parameters: {
        'id': id, 'u': c.username, 'n': who, 'r': c.role, 'm': meterId,
        'mn': m.meterNumber, 'cn': m.clientName, 'h': riyalsToHalalas(amount),
        'note': note, 'e': ev, 'w': extraH,
      },
    );
    final held = await tx.execute(
      Sql.named("SELECT coalesce(sum(halalas), 0)::bigint, count(*) FROM cash_custody "
          "WHERE status = 'held' AND collector = @u AND collector_role = @r"),
      parameters: {'u': c.username, 'r': c.role},
    );
    return {
      'custodyId': id,
      'received': amount,
      'toWallet': extra,
      'heldTotal': double.parse(halalasToRiyalsText((held.first[0] as num).toInt())),
      'heldCount': (held.first[1] as num).toInt(),
      'meter': await _saveMeter(tx, m, ev),
    };
  }

  /// المحصّل ما قدر يقرأ العداد (مسافر / مقفول...): ينحفظ السبب للشهر
  Future<Map<String, dynamic>> _markSkipped(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'meterId');
    final month = _month(b, 'month');
    _notFutureMonth(month);
    final reason = _str(b, 'reason');
    final note = _clip(_str(b, 'note', required: false), 200);
    final m = await _loadMeter(tx, id, lock: true);
    if (m.isArchived) throw ApiError(409, 'العداد مؤرشف.');
    final who = c.isOwner ? 'المالك' : c.displayName.isEmpty ? c.username : c.displayName;
    final err = m.markSkipped(month, reason, note: note, by: who);
    if (err != null) throw ApiError(409, err);
    final ev = await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'mark_skipped', meterId: id,
        payload: {'month': month, 'reason': reason, if (note.isNotEmpty) 'note': note});
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  /// المسؤول استلم الفلوس من المحصّل: كل المبالغ اللي عنده (أو المحددة)
  Future<Map<String, dynamic>> _handOverCash(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final collector = _str(b, 'collector');
    final role = _str(b, 'collectorRole', required: false).isEmpty
        ? 'staff'
        : _str(b, 'collectorRole');
    if (!{'staff', 'admin', 'owner'}.contains(role)) throw ApiError(400, 'نوع المحصّل غير صالح.');
    // عُهدة المسؤول أو المالك يقفلها المالك بس (المسؤول ما يقفل عُهدته بنفسه)
    if (role != 'staff' && !c.isOwner) {
      throw ApiError(403, 'استلام عُهدة مسؤول يكون من المالك بس.');
    }
    final ids = (b['ids'] is List)
        ? [for (final x in b['ids'] as List) x.toString()]
        : <String>[];
    final r = await tx.execute(
      Sql.named('''
        UPDATE cash_custody SET status = 'handed', handed_at = now(), handed_by = @by
        WHERE status = 'held' AND collector = @u AND collector_role = @r
          AND (cardinality(@ids::text[]) = 0 OR id = ANY(@ids::text[]))
        RETURNING halalas, collector_name
      '''),
      parameters: {
        'by': c.actorLabel, 'u': collector, 'r': role,
        'ids': TypedValue(Type.textArray, ids),
      },
    );
    if (r.isEmpty) throw ApiError(409, 'ما فيه مبالغ عند هذا المحصّل.');
    final total = r.fold<int>(0, (s, x) => s + (x[0] as num).toInt());
    final amount = double.parse(halalasToRiyalsText(total));
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'hand_over_cash',
        payload: {
          'collector': collector, 'name': r.first[1], 'count': r.length, 'amount': amount,
        });
    return {'count': r.length, 'amount': amount};
  }

  /// إلغاء مبلغ سجّله المحصّل غلط (للمسؤول والمالك، وقبل التسليم بس)
  Future<Map<String, dynamic>> _cancelCash(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = _str(b, 'custodyId');
    final reason = _clip(_str(b, 'reason'), 200);
    final r = await tx.execute(
      Sql.named('SELECT meter_id, halalas, status, collector_name, collector_role FROM cash_custody '
          'WHERE id = @id FOR UPDATE'),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw ApiError(404, 'العملية غير موجودة.');
    if (r.first[4] != 'staff' && !c.isOwner) {
      throw ApiError(403, 'إلغاء مبالغ مسؤول يكون من المالك بس.');
    }
    if (r.first[2] != 'held') {
      throw ApiError(409, 'هذا المبلغ انسلّم للإدارة أو انلغى، وما يتلغى من هنا.');
    }
    final meterId = r.first[0] as String;
    final amount = double.parse(halalasToRiyalsText((r.first[1] as num).toInt()));
    final m = await _loadMeter(tx, meterId, lock: true);
    final err = m.cancelPaymentRef(id);
    if (err != null) throw ApiError(409, err);
    m.addNotification('تصحيح مبلغ',
        'انلغى تسجيل مبلغ ${amount.toStringAsFixed(2)} ر.ي (المحصّل ${r.first[3]}): $reason.');
    final ev = await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'cancel_cash', meterId: meterId,
        payload: {'custody': id, 'amount': amount, 'collector': r.first[3], 'reason': reason});
    await tx.execute(
      Sql.named("UPDATE cash_custody SET status = 'cancelled', handed_at = now(), handed_by = @by, "
          "note = @n WHERE id = @id"),
      parameters: {'by': c.actorLabel, 'n': reason, 'id': id},
    );
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  /// سجل التحصيل: المحصّل يشوف مبالغه، والمسؤول والمالك يشوفون الكل،
  /// مع فلترة بالفترة والمحصّل والعداد. بدون فترة: المعلّق + آخر 30 يوم.
  Future<Response> _custody(Request req, TokenClaims c) async {
    if (c.isClient) throw ApiError(403, 'غير مسموح.');
    final qp = req.url.queryParameters;
    final mine = c.isStaff || qp['mine'] == '1';
    final from = DateTime.tryParse(qp['from'] ?? '');
    final to = DateTime.tryParse(qp['to'] ?? '');
    final collector = _clip(qp['collector'], 80);
    final meterId = _clip(qp['meterId'], 80);
    final where = <String>[];
    final params = <String, Object?>{};
    if (mine) {
      where.add('collector = @u AND collector_role = @r');
      params['u'] = c.username;
      params['r'] = c.role;
    } else if (collector.isNotEmpty) {
      where.add('collector = @col');
      params['col'] = collector;
    }
    // تحركات المالك ما تظهر للمسؤولين
    if (!mine && !c.isOwner) where.add("collector_role <> 'owner'");
    if (meterId.isNotEmpty) {
      where.add('meter_id = @m');
      params['m'] = meterId;
    }
    if (from != null || to != null) {
      if (from != null) {
        where.add('at >= @from');
        params['from'] = from.toUtc();
      }
      if (to != null) {
        where.add('at < @to');
        params['to'] = to.toUtc();
      }
    } else {
      where.add("(status = 'held' OR at > now() - interval '30 days')");
    }
    final rows = await pool.execute(
      Sql.named('''
        SELECT id, collector, collector_name, collector_role, meter_id, meter_number,
               client_name, halalas, at, status, handed_at, handed_by, note, wallet_halalas
        FROM cash_custody WHERE ${where.join(' AND ')}
        ORDER BY at DESC LIMIT 3000
      '''),
      parameters: params,
    );
    return _json({
      'ok': true,
      'items': [
        for (final x in rows)
          {
            'id': x[0], 'collector': x[1], 'collectorName': x[2], 'collectorRole': x[3],
            'meterId': x[4], 'meterNumber': x[5], 'clientName': x[6],
            'amount': double.parse(halalasToRiyalsText((x[7] as num).toInt())),
            'at': (x[8] as DateTime).toUtc().toIso8601String(),
            'status': x[9],
            'handedAt': (x[10] as DateTime?)?.toUtc().toIso8601String(),
            'handedBy': x[11], 'note': x[12],
            'toWallet': double.parse(halalasToRiyalsText((x[13] as num).toInt())),
          }
      ],
    });
  }

  /// تقرير المحصّلين لشهر: كم قرأ، وكم سجّل «ما انقرأ» (مسافر/مقفول)، وكم استلم.
  /// المحصّل يشوف نفسه بس، والمسؤول والمالك يشوفون الكل (المسؤول بدون المالك).
  Future<Response> _collectorReport(Request req, TokenClaims c) async {
    if (c.isClient) throw ApiError(403, 'غير مسموح.');
    final month = _clip(req.url.queryParameters['month'], 40);
    if (monthSortRank(month) == null) throw ApiError(400, 'الشهر غير صالح.');
    final parts = month.split(' ');
    final mi = kArabicMonthNames.indexOf(parts[0]);
    final y = int.parse(parts[1]);
    final from = DateTime.utc(y, mi + 1, 1).subtract(const Duration(hours: 3));
    final to = DateTime.utc(y, mi + 2, 1).subtract(const Duration(hours: 3));
    final mine = c.isStaff;
    final ownerOut = (!mine && !c.isOwner) ? "AND role <> 'owner'" : '';
    final me = c.actorLabel;
    final reads = await pool.execute(
      Sql.named('''
        SELECT actor, type, count(DISTINCT meter_id) FROM events
        WHERE type IN ('record_reading', 'mark_skipped') AND payload->>'month' = @mo
          ${mine ? 'AND actor = @me' : ''} $ownerOut
        GROUP BY actor, type
      '''),
      parameters: {'mo': month, if (mine) 'me': me},
    );
    final cash = await pool.execute(
      Sql.named('''
        SELECT collector_name, collector_role, count(*), coalesce(sum(halalas), 0)::bigint,
               coalesce(sum(halalas) FILTER (WHERE status = 'held'), 0)::bigint
        FROM cash_custody WHERE status <> 'cancelled' AND at >= @f AND at < @t
          ${mine ? 'AND collector = @u AND collector_role = @r' : ''}
          ${(!mine && !c.isOwner) ? "AND collector_role <> 'owner'" : ''}
        GROUP BY collector_name, collector_role
      '''),
      parameters: {'f': from, 't': to, if (mine) 'u': c.username, if (mine) 'r': c.role},
    );
    // الاسم الظاهر: «محصّل: علي» → «علي»
    String clean(Object? a) => '${a ?? ''}'.replaceFirst(RegExp(r'^[^:]+:\s*'), '').trim();
    final rows = <String, Map<String, dynamic>>{};
    Map<String, dynamic> row(String n) => rows.putIfAbsent(
        n, () => {'name': n, 'readings': 0, 'skipped': 0, 'cash': 0.0, 'held': 0.0, 'cashOps': 0});
    for (final r in reads) {
      final x = row(clean(r[0]));
      x[r[1] == 'record_reading' ? 'readings' : 'skipped'] = (r[2] as num).toInt();
    }
    for (final r in cash) {
      final x = row(clean(r[0]));
      x['cashOps'] = (r[2] as num).toInt();
      x['cash'] = double.parse(halalasToRiyalsText((r[3] as num).toInt()));
      x['held'] = double.parse(halalasToRiyalsText((r[4] as num).toInt()));
    }
    final list = rows.values.toList()
      ..sort((a, b) => (b['readings'] as int).compareTo(a['readings'] as int));
    return _json({'ok': true, 'month': month, 'collectors': list});
  }
}
