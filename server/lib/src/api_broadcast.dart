// الرسالة الجماعية: المالك/المسؤول يكتب رسالة (جمعة مباركة، تهنئة، تغيير الإدارة...)
// ويختار وين تروح (إشعار التطبيق / الجوال / البريد) ولمين (الكل، منطقة، مربع، عليهم متأخرات).
// البريد يدخل طابور ويطلع على دفعات يومية عشان ما نتعدى حد Brevo المجاني.
part of 'app.dart';

const _audiences = {'all', 'zone', 'square', 'arrears'};

extension BroadcastApi on DawadiyaApi {
  Future<Map<String, dynamic>> _sendBroadcast(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final title = _clip(_str(b, 'title'), 120);
    final body = (b['body'] ?? '').toString().trim();
    if (title.isEmpty || body.isEmpty) throw ApiError(400, 'اكتب عنوان ونص الرسالة.');
    if (body.length > 2000) throw ApiError(400, 'الرسالة طويلة جداً.');
    final ch = b['channels'] is Map ? Map<String, dynamic>.from(b['channels'] as Map) : const {};
    final toApp = ch['app'] == true;
    final toPush = ch['push'] == true;
    final toMail = ch['email'] == true;
    if (!toApp && !toPush && !toMail) throw ApiError(400, 'اختر وين تروح الرسالة.');
    final audience = _str(b, 'audience', required: false).isEmpty ? 'all' : _str(b, 'audience');
    if (!_audiences.contains(audience)) throw ApiError(400, 'الفئة غير صالحة.');
    final zone = _str(b, 'zone', required: false).trim().toLowerCase();
    final square = _str(b, 'square', required: false).trim().toLowerCase();
    if ((audience == 'zone' || audience == 'square') && zone.isEmpty) throw ApiError(400, 'اختر المنطقة.');
    if (audience == 'square' && square.isEmpty) throw ApiError(400, 'اختر المربع.');

    // العدادات المستهدفة (والمؤرشفة معها: قرار المالك إن الرسائل الجماعية توصل للكل)
    final rows = await tx.execute('SELECT doc::text FROM meters');
    final targets = <MeterRecord>[];
    for (final r in rows) {
      final m = MeterRecord.fromJson(jsonDecode(r[0] as String) as Map<String, dynamic>);
      final ok = switch (audience) {
        'zone' => m.zoneName.trim().toLowerCase() == zone,
        'square' => m.zoneName.trim().toLowerCase() == zone && m.squareName.trim().toLowerCase() == square,
        'arrears' => m.totalUnpaidAmount > 0,
        _ => true,
      };
      if (ok) targets.add(m);
    }
    if (targets.isEmpty) throw ApiError(404, 'ما فيه عملاء في هذي الفئة.');

    final ev = await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'broadcast',
        payload: {
          'title': title, 'audience': audience, 'zone': zone, 'square': square,
          'app': toApp, 'push': toPush, 'email': toMail, 'count': targets.length,
        });

    // إشعار داخل التطبيق: يتسجّل في إشعارات كل عميل (بدون جوال/بريد تلقائي)
    if (toApp) {
      for (final m in targets) {
        m.addNotification(title, body);
        m.pendingOut.clear();
        await _saveMeter(tx, m, ev);
      }
    }

    var emails = 0;
    if (toMail && outbound?.mailEnabled == true) {
      for (final m in targets) {
        if (!m.hasVerifiedEmail) continue;
        await tx.execute(
          Sql.named('INSERT INTO mail_queue (to_addr, subject, body, meter_id) VALUES (@t, @s, @b, @m)'),
          parameters: {'t': m.email.trim(), 's': title, 'b': body, 'm': m.id},
        );
        emails++;
      }
    }

    var tokens = 0;
    if (toPush && outbound?.pushEnabled == true) {
      final ids = [for (final m in targets) m.id];
      final t = await tx.execute(
        Sql.named("SELECT token FROM push_tokens WHERE role = 'client' AND meter_id = ANY(@ids)"),
        parameters: {'ids': ids},
      );
      final list = [for (final x in t) x[0] as String];
      tokens = list.length;
      _pushBroadcast(list, title, body);
    }
    if (emails > 0) _kickMailQueue();
    final perDay = _mailDailyLimit;
    return {
      'count': targets.length,
      'app': toApp ? targets.length : 0,
      'push': tokens,
      'email': emails,
      'emailDays': emails == 0 ? 0 : (emails / perDay).ceil(),
    };
  }

  void _pushBroadcast(List<String> tokens, String title, String body) {
    final out = outbound;
    if (out == null || tokens.isEmpty) return;
    unawaited(Future<void>.delayed(const Duration(milliseconds: 1500), () async {
      for (final t in tokens) {
        try {
          final res = await out.push(token: t, title: title, body: body, data: {'kind': 'notification'});
          if (res == PushResult.invalidToken) {
            await pool.execute(Sql.named('DELETE FROM push_tokens WHERE token = @t'), parameters: {'t': t});
          }
        } catch (_) {}
      }
    }));
  }

  /// حد البريد الجماعي في اليوم (نخلي مجال لرسائل السداد والفواتير العادية)
  int get _mailDailyLimit =>
      int.tryParse(Platform.environment['BROADCAST_MAIL_DAILY'] ?? '') ?? 200;

  /// يرسل من طابور البريد لين يخلص أو يوصل حد اليوم، وبعدها يرجع بعد ساعة
  void _kickMailQueue() {
    if (_mailDraining) return;
    _mailDraining = true;
    unawaited(() async {
      try {
        final out = outbound;
        if (out == null || !out.mailEnabled) return;
        final footer = await _mailFooter();
        while (true) {
          final sentToday = await pool.execute(
              "SELECT count(*) FROM mail_queue WHERE sent_at > date_trunc('day', now() AT TIME ZONE 'Asia/Riyadh') AT TIME ZONE 'Asia/Riyadh'");
          if ((sentToday.first[0] as num).toInt() >= _mailDailyLimit) break;
          final next = await pool.execute(
              'SELECT id, to_addr, subject, body, meter_id FROM mail_queue WHERE sent_at IS NULL ORDER BY id LIMIT 1');
          if (next.isEmpty) break;
          final x = next.first;
          // لو العميل ألغى الاشتراك بعدين: نتخطاه
          final still = await pool.execute(
            Sql.named("SELECT 1 FROM meters WHERE id = @m AND lower(doc->>'emailVerified') = lower(@t)"),
            parameters: {'m': x[4], 't': x[1]},
          );
          if (still.isNotEmpty) {
            await out.mail(
                to: x[1] as String, subject: x[2] as String, text: x[3] as String,
                meterId: x[4] as String, footer: footer);
          }
          await pool.execute(Sql.named('UPDATE mail_queue SET sent_at = now() WHERE id = @id'),
              parameters: {'id': x[0]});
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
      } catch (e) {
        stderr.writeln('طابور البريد: $e');
      } finally {
        _mailDraining = false;
      }
    }());
  }
}
