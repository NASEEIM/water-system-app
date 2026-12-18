// الحذف والتنبيهات
part of 'app.dart';

extension AnnouncementsApi on DawadiyaApi {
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
    // جلسات العميل تنتهي مع حذف عداده (العميل الحين يبقى داخل شهر)
    await _revokeAll(tx, 'client', m.meterNumber);
    await tx.execute(
      Sql.named('''
        INSERT INTO deleted_meters (id) VALUES (@id)
        ON CONFLICT (id) DO UPDATE SET rev = nextval('meter_rev_seq'), deleted_at = now()
      '''),
      parameters: {'id': id},
    );
    return {'deleted': id};
  }

  /// هل فيه نسخة احتياطية ناجحة خلال آخر 20 دقيقة؟ (null = نظام النسخ مو موجود)
  bool? _freshBackup() {
    final dir = ops?.cfg.backupsDir ?? '';
    if (dir.isEmpty) return null;
    final f = File('$dir/status.json');
    if (!f.existsSync()) return null;
    try {
      final s = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final at = DateTime.tryParse('${s['at'] ?? ''}');
      return s['ok'] == true &&
          at != null &&
          DateTime.now().toUtc().difference(at.toUtc()) < const Duration(minutes: 20);
    } catch (_) {
      return false;
    }
  }

  /// مسح بيانات التجربة: العدادات والمصروفات والتنبيهات والإيداعات والعُهد،
  /// ومعها سجل الرقابة (تصفير كامل). الحسابات والإعدادات تبقى.
  /// قبل المسح لازم نسخة احتياطية جديدة (تنطلب تلقائياً).
  Future<Map<String, dynamic>> _wipeTestData(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    await _checkOwnerPassword(tx, b);
    if ((b['confirm'] ?? '').toString().trim() != 'مسح') {
      throw ApiError(400, 'اكتب كلمة «مسح» للتأكيد.');
    }
    if (_freshBackup() == false) {
      // نطلب نسخة من حاوي النسخ (يشيّك كل دقيقة)، وبرّا المعاملة عشان تبقى
      await pool.execute(
          'CREATE TABLE IF NOT EXISTS ops_state (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      await pool.execute('''
        INSERT INTO ops_state (key, value) VALUES ('backup_request', now()::text)
        ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value
      ''');
      throw ApiError(409,
          'قبل المسح لازم نسخة احتياطية جديدة. طلبناها الحين، وتجهز خلال دقيقتين تقريباً. جرّب المسح بعدها.');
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
    await tx.execute('DELETE FROM cash_custody');
    await tx.execute('DELETE FROM reports');
    await tx.execute('DELETE FROM approval_requests');
    await tx.execute('DELETE FROM processed_ops');
    await tx.execute('DELETE FROM mail_queue');
    // سجل الرقابة ونسخ العدادات: للإضافة فقط، فنوقف الحماية داخل هذي المعاملة بس
    final events = await tx.execute('SELECT count(*) FROM events');
    await tx.execute('ALTER TABLE events DISABLE TRIGGER events_append_only');
    await tx.execute('ALTER TABLE meter_history DISABLE TRIGGER history_append_only');
    await tx.execute('DELETE FROM events');
    await tx.execute('DELETE FROM meter_history');
    await tx.execute('ALTER TABLE events ENABLE TRIGGER events_append_only');
    await tx.execute('ALTER TABLE meter_history ENABLE TRIGGER history_append_only');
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
        payload: {
          'meters': ids.length, 'expenses': expenses, 'announcements': ann.length,
          'events': (events.first[0] as num).toInt(),
        });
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
    final isNew = old.isEmpty;
    a.endedAt = '';
    a.endedBy = '';
    await tx.execute(
      Sql.named('''
        INSERT INTO announcements (id, doc) VALUES (@id, @doc::jsonb)
        ON CONFLICT (id) DO UPDATE SET doc = EXCLUDED.doc
      '''),
      parameters: {'id': a.id, 'doc': jsonEncode(a.toJson())},
    );
    if (isNew) _queueAnnouncement(a);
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
    // المجدولة خلال أسبوع: الجوال يجدول تذكيرها عنده (يطلع حتى بدون نت)
    var upcoming = <Announcement>[];
    bool soon(Announcement a) =>
        a.isScheduledAt(now) &&
        DateTime.parse(a.startsAt).toUtc().isBefore(now.add(const Duration(days: 7)));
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
      upcoming = [for (final a in all) if (a.toStaff && soon(a)) a];
    } else {
      final m = await _loadMeter(pool, c.meterId!);
      out = [for (final a in all) if (a.isActiveAt(now) && a.targetsMeter(m)) a];
      upcoming = [for (final a in all) if (soon(a) && a.targetsMeter(m)) a];
    }
    return _json({
      'ok': true,
      'announcements': [
        for (final a in out)
          if (c.isAdmin) a.toJson() else (a.toJson()..remove('createdBy')..remove('endedBy'))
      ],
      if (!c.isAdmin)
        'upcoming': [
          for (final a in upcoming)
            {'id': a.id, 'kind': a.kind, 'title': a.title, 'startsAt': a.startsAt}
        ],
    });
  }

  // ------------------------------------------------------- app releases
}
