// المساعد الذكي
part of 'app.dart';

extension AssistantApi on DawadiyaApi {
  /// مساعد شاشة الدخول: بدون حساب، ما يشوف أي بيانات، يرشد ويرفع طلب للإدارة.
  /// المحادثة تنحفظ في الجوال (ما تنحفظ هنا)، وأسئلة محدودة لكل جوال ولكل شبكة.
  Future<Response> _assistantGuest(Request req) async {
    final a = assistant;
    if (a == null || !a.config.enabled) throw ApiError(503, 'المساعد مو مفعّل الحين.');
    final b = await _body(req);
    final device = _clip(b['deviceId'], 80);
    if (device.length < 8) throw ApiError(400, 'الجهاز غير معروف.');
    final raw = b['messages'];
    if (raw is! List || raw.isEmpty || raw.length > 12) throw ApiError(400, 'المحادثة غير صالحة.');
    final messages = <Map<String, dynamic>>[];
    for (final m in raw) {
      if (m is! Map) throw ApiError(400, 'المحادثة غير صالحة.');
      final role = m['role'] == 'assistant' ? 'assistant' : 'user';
      final text = '${m['content'] ?? ''}'.trim();
      if (text.isEmpty) continue;
      messages.add({'role': role, 'content': text.length > 600 ? text.substring(0, 600) : text});
    }
    if (messages.isEmpty || messages.last['role'] != 'user') throw ApiError(400, 'اكتب سؤالك.');
    final ip = _clientIp(req);
    final key = 'guest:$device';
    if (_rateLimited('guest_ai', ip, 30, const Duration(hours: 24)) || !a.takeQuota(key, 'guest')) {
      throw ApiError(429,
          'خلصت أسئلتك لليوم. لو تحتاج مساعدة: من شاشة الدخول اضغط «نسيت كلمة المرور؟» ← «ما عندي رمز»، ويوصل طلبك للإدارة.');
    }
    final now = DateTime.now().toUtc();
    final today = formatFullTimestamp(now.add(const Duration(hours: 3)));
    var requested = false;
    try {
      final answer = await a.ask(
        system: Assistant.guestPrompt(today),
        messages: messages,
        tools: Assistant.guestTools,
        runTool: (name, input) async {
          if (name != 'request_admin_help') return {'error': 'أداة غير معروفة'};
          if (requested) return {'ok': true, 'note': 'الطلب انرفع من قبل في هالمحادثة'};
          final number = _clip(input['meterNumber'], 30);
          final nm = _clip(input['clientName'], 80);
          final phone = _clip(input['phone'], 30);
          if (number.isEmpty || nm.isEmpty || phone.isEmpty) {
            return {'error': 'نحتاج الاسم المسجّل ورقم العداد ورقم الجوال'};
          }
          if (_rateLimited('forgot', ip, 10, const Duration(hours: 1))) {
            return {'error': 'طلبات كثيرة من نفس الشبكة، يحاول بعد ساعة'};
          }
          await _forgotRequest(
            number: number,
            name: nm,
            phone: phone,
            note: 'عن طريق مساعد الدخول. ${_clip(input['note'], 200)}'.trim(),
            actor: 'مساعد الدخول',
          );
          requested = true;
          ops?.security('🆘 طلب استرجاع كلمة مرور من مساعد الدخول\nالعداد: $number • جوال التواصل: $phone',
              dedupeKey: 'guest_help:$number', every: const Duration(hours: 6));
          // نفس الرد دايماً: ما يكشف إذا الاسم أو الرقم صحيح
          return {'ok': true};
        },
      );
      return _json({'ok': true, 'answer': answer, 'remaining': a.remaining(key, 'guest')});
    } on AssistantError catch (e) {
      a.refund(key);
      throw ApiError(e.status, e.message);
    }
  }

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

  /// أدوات الإدارة اللي تقرأ من القاعدة (المالك يشوف كل شي، والمسؤول بدون شي يخص المالك)
  Future<Map<String, dynamic>> _managerDbTool(
      TokenClaims c, DawadiyaStore store, String name, Map<String, dynamic> input) async {
    String? s(String k) {
      final v = (input[k] ?? '').toString().trim();
      return v.isEmpty ? null : v;
    }

    final hideOwner = !c.isOwner;
    switch (name) {
      case 'cash_collections':
        final period = s('period') ?? 'today';
        DateTime from, to;
        if (period == 'today') {
          final now = DateTime.now().toUtc();
          final local = now.add(const Duration(hours: 3));
          from = DateTime.utc(local.year, local.month, local.day).subtract(const Duration(hours: 3));
          to = now.add(const Duration(minutes: 1));
        } else {
          final rg = _monthRange(period);
          if (rg == null) return {'error': 'اكتب الشهر مثل «ديسمبر 2026» أو today'};
          from = rg.$1;
          to = rg.$2;
        }
        final who = s('collector');
        final owner = hideOwner ? "AND collector_role <> 'owner'" : '';
        final sum = await pool.execute(
          Sql.named('''
            SELECT collector_name, collector_role, count(*),
                   coalesce(sum(halalas), 0)::bigint,
                   coalesce(sum(halalas) FILTER (WHERE status = 'held'), 0)::bigint,
                   coalesce(sum(halalas) FILTER (WHERE status = 'handed'), 0)::bigint,
                   coalesce(sum(wallet_halalas), 0)::bigint,
                   count(DISTINCT meter_id)
            FROM cash_custody
            WHERE status <> 'cancelled' AND at >= @f AND at < @t $owner
            GROUP BY collector_name, collector_role ORDER BY 4 DESC
          '''),
          parameters: {'f': from, 't': to},
        );
        String rial(Object? h) => halalasToRiyalsText((h as num).toInt());
        final out = <String, dynamic>{
          'period': period == 'today' ? 'اليوم' : period,
          'collectors': [
            for (final r in sum)
              {
                'name': r[0], 'role': r[1], 'operations': r[2], 'customers': r[7],
                'total': rial(r[3]), 'stillWithCollector': rial(r[4]),
                'handedToAdmin': rial(r[5]), 'extraToWallets': rial(r[6]),
              }
          ],
        };
        if (who != null) {
          final rows = await pool.execute(
            Sql.named('''
              SELECT client_name, meter_number, halalas, status, wallet_halalas,
                     to_char(at AT TIME ZONE 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI'), note
              FROM cash_custody
              WHERE status <> 'cancelled' AND at >= @f AND at < @t $owner
                AND collector_name ILIKE @w
              ORDER BY at DESC LIMIT 60
            '''),
            parameters: {'f': from, 't': to, 'w': '%$who%'},
          );
          out['details'] = [
            for (final r in rows)
              {
                'client': r[0], 'meter': r[1], 'amount': rial(r[2]),
                'status': r[3] == 'held' ? 'عند المحصّل' : 'انسلّم للإدارة',
                if ((r[4] as num) > 0) 'extraToWallet': rial(r[4]),
                'at': r[5], if ('${r[6]}'.isNotEmpty) 'note': r[6],
              }
          ];
        }
        return out;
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
        final since = await _adminSince(pool, c);
        final rows = await pool.execute(
          Sql.named('''
            SELECT at_text, actor, role, type, payload_text FROM events
            WHERE ${type == null ? 'true' : 'type = @t'}
              ${hideOwner ? "AND role <> 'owner' AND type NOT IN ($hidden)" : ''}
              ${since == null ? '' : 'AND at >= @since'}
            ORDER BY id DESC LIMIT @n
          '''),
          parameters: {if (type != null) 't': type, 'n': limit, if (since != null) 'since': since},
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
    // شركة الجوال (لخطوات البطارية لو الإشعارات ما توصل)
    var device = (b['device'] ?? '').toString().trim();
    if (device.length > 40) device = device.substring(0, 40);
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
          device: device,
          role: 'staff', today: today, store: store, announcements: anns, userName: userName);
      tools = StaffAssistantData.tools;
      runTool = (name, input) async => data.runTool(name, input);
    } else if (c.isClient) {
      final m = await _loadMeter(pool, c.meterId!);
      final mine = AssistantData([m], store);
      system = Assistant.systemPrompt(
          device: device,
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
          device: device,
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
}

/// بداية اليوم بتوقيت الرياض (UTC)
DateTime _riyadhDayStart(DateTime nowUtc) {
  final r = nowUtc.add(const Duration(hours: 3));
  return DateTime.utc(r.year, r.month, r.day).subtract(const Duration(hours: 3));
}

/// حدود شهر عربي مثل «يناير 2026» بتوقيت الرياض
(DateTime, DateTime)? _monthRange(String label) {
  final parts = label.trim().split(RegExp(r'\s+'));
  if (parts.length != 2) return null;
  final i = kArabicMonthNames.indexOf(parts[0]);
  final y = int.tryParse(parts[1]);
  if (i < 0 || y == null) return null;
  final from = DateTime.utc(y, i + 1, 1).subtract(const Duration(hours: 3));
  final to = DateTime.utc(y, i + 2, 1).subtract(const Duration(hours: 3));
  return (from, to);
}

const _managerDbTools = {
  'cash_collections', 'collectors_performance', 'wallet_deposits', 'announcements_list', 'activity_log', 'team',
};

// عمليات خاصة بالمالك ما يشوفها المسؤول في السجل
const _ownerPrivateEvents = [
  'set_pin', 'recover_password', 'recover_failed', 'set_recovery_code', 'set_invoice_start',
  'revoke_session', 'revoke_other_sessions', 'change_password', 'decide_approval',
  'publish_release', 'unpublish_release', 'delete_release', 'wipe_test_data', 'seed_demo',
  'publish_windows', 'unpublish_windows', 'delete_windows', 'upload_windows',
  'archive_windows', 'unarchive_windows',
];
