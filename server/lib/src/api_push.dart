// إشعارات الجوال (Firebase) والبريد (Brevo): تسجيل الأجهزة، تأكيد البريد،
// إلغاء الاشتراك، وتوصيل الإشعارات بعد الحفظ.
part of 'app.dart';

String _codeHash(String code) => sha256.convert(utf8.encode('mail:$code')).toString();

extension PushApi on DawadiyaApi {
  /// بيانات التواصل تحت كل بريد (من إعدادات الدعم في التطبيق)
  Future<String> _mailFooter() async {
    try {
      final r = await pool.execute(
          "SELECT doc->'supportConfig'->>'whatsappNumber', doc->'supportConfig'->>'supportPhone' "
          'FROM store_settings WHERE id = 1');
      if (r.isEmpty) return '';
      final wa = '${r.first[0] ?? ''}'.trim();
      final ph = '${r.first[1] ?? ''}'.trim();
      return [
        if (wa.isNotEmpty) '💬 واتساب الدعم: $wa',
        if (ph.isNotEmpty && ph != wa) '📞 للتواصل: $ph',
        if (wa.isEmpty && ph.isEmpty) 'للتواصل: من «الدعم الفني» داخل التطبيق',
        '✉️ للاستفسار: رد على هذا البريد، أو راسلنا على support@aldawadiya.org',
      ].join('\n');
    } catch (_) {
      return '';
    }
  }

  // ------------------------------------------------------------ push tokens

  /// الجوال يسجّل رمز الإشعارات بعد الدخول (العميل بس)
  Future<Response> _pushRegister(Request req, TokenClaims c) async {
    final b = await _body(req);
    final token = _clip(b['token'], 400);
    if (token.length < 20) throw ApiError(400, 'رمز غير صالح.');
    await pool.execute(
      Sql.named('''
        INSERT INTO push_tokens (token, role, username, meter_id, updated_at)
        VALUES (@t, @r, @u, @m, now())
        ON CONFLICT (token) DO UPDATE SET role = @r, username = @u, meter_id = @m, updated_at = now()
      '''),
      parameters: {'t': token, 'r': c.role, 'u': c.username, 'm': c.meterId ?? ''},
    );
    // جهاز واحد ما يتسجّل على أكثر من 5 رموز قديمة لنفس الحساب
    await pool.execute(
      Sql.named('''
        DELETE FROM push_tokens WHERE role = @r AND username = @u AND token NOT IN (
          SELECT token FROM push_tokens WHERE role = @r AND username = @u
          ORDER BY updated_at DESC LIMIT 5)
      '''),
      parameters: {'r': c.role, 'u': c.username},
    );
    return _json({'ok': true, 'push': outbound?.pushEnabled ?? false});
  }

  Future<Response> _pushUnregister(Request req, TokenClaims c) async {
    final b = await _body(req);
    final token = _clip(b['token'], 400);
    await pool.execute(
      Sql.named('DELETE FROM push_tokens WHERE token = @t AND username = @u'),
      parameters: {'t': token, 'u': c.username},
    );
    return _json({'ok': true});
  }

  // -------------------------------------------------------------- delivery

  /// بعد ما تنحفظ العملية: الإشعارات الجديدة تروح للجوال، ونسخة للبريد المؤكد.
  void _queueOut(MeterRecord m) {
    final out = outbound;
    if (out == null || m.pendingOut.isEmpty) {
      m.pendingOut.clear();
      return;
    }
    final items = List<Map<String, dynamic>>.from(m.pendingOut);
    m.pendingOut.clear();
    final meterId = m.id;
    // نستنى شوي عشان تكون العملية انحفظت (لو رجعت، ما نرسل شي)
    unawaited(Future<void>.delayed(const Duration(milliseconds: 1500), () async {
      try {
        final r = await pool.execute(
          Sql.named('SELECT doc::text FROM meters WHERE id = @id'),
          parameters: {'id': meterId},
        );
        if (r.isEmpty) return;
        final saved = MeterRecord.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
        final ids = {for (final n in saved.notifications) '${n['id']}'};
        final real = items.where((n) => ids.contains('${n['id']}')).toList();
        if (real.isEmpty) return;
        final tokens = await pool.execute(
          Sql.named("SELECT token FROM push_tokens WHERE role = 'client' AND meter_id = @m"),
          parameters: {'m': meterId},
        );
        for (final n in real) {
          final title = '${n['title']}';
          final body = '${n['body']}';
          for (final t in tokens) {
            final res = await out.push(
                token: t[0] as String, title: title, body: body, data: {'kind': 'notification'});
            if (res == PushResult.invalidToken) {
              await pool.execute(Sql.named('DELETE FROM push_tokens WHERE token = @t'),
                  parameters: {'t': t[0]});
            }
          }
          if (saved.hasVerifiedEmail) {
            await out.mail(
                to: saved.email.trim(),
                subject: title,
                text: body,
                meterId: meterId,
                footer: await _mailFooter());
          }
        }
      } catch (e) {
        stderr.writeln('الإشعارات: خطأ في التوصيل ($e)');
      }
    }));
  }

  /// تنبيه جديد من الإدارة: إشعار لجوالات العملاء المعنيين (كلهم أو منطقة أو مربع)
  void _queueAnnouncement(Announcement a) {
    final out = outbound;
    if (out == null || !out.pushEnabled) return;
    if (a.startsAt.isNotEmpty) {
      final st = DateTime.tryParse(a.startsAt);
      if (st != null && st.isAfter(DateTime.now().add(const Duration(minutes: 5)))) return;
    }
    unawaited(Future<void>.delayed(const Duration(milliseconds: 1500), () async {
      try {
        final where = a.audience == 'all'
            ? ''
            : a.audience == 'zone'
                ? "AND m.doc->>'zoneName' = @z"
                : "AND m.doc->>'zoneName' = @z AND m.doc->>'squareName' = @s";
        final rows = await pool.execute(
          Sql.named('''
            SELECT p.token FROM push_tokens p JOIN meters m ON m.id = p.meter_id
            WHERE p.role = 'client' $where
          '''),
          parameters: {'z': a.zone.trim(), 's': a.square.trim()},
        );
        for (final t in rows) {
          final res = await out.push(
              token: t[0] as String,
              title: '📢 ${a.title}',
              body: a.body,
              data: {'kind': 'announcement'});
          if (res == PushResult.invalidToken) {
            await pool.execute(Sql.named('DELETE FROM push_tokens WHERE token = @t'),
                parameters: {'t': t[0]});
          }
        }
      } catch (e) {
        stderr.writeln('التنبيهات: خطأ في الإرسال ($e)');
      }
    }));
  }

  // ------------------------------------------------------------ email verify

  /// العميل يكتب بريده: يوصله كود من 6 أرقام يأكده فيه
  Future<Map<String, dynamic>> _emailSendCode(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final out = outbound;
    if (out == null || !out.mailEnabled) throw ApiError(503, 'خدمة البريد غير مفعّلة حالياً.');
    final email = _clip(b['email'], 120).trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(email)) {
      throw ApiError(400, 'البريد الإلكتروني غير صحيح.');
    }
    final id = c.meterId ?? '';
    final recent = await tx.execute(
      Sql.named('''
        SELECT count(*) FROM email_codes
        WHERE meter_id = @m AND created_at > now() - interval '1 hour'
      '''),
      parameters: {'m': id},
    );
    if ((recent.first[0] as int) >= 5) throw ApiError(429, 'طلبات كثيرة، جرّب بعد ساعة.');
    final code = (100000 + Random.secure().nextInt(900000)).toString();
    await tx.execute(Sql.named("DELETE FROM email_codes WHERE meter_id = @m AND purpose = 'verify'"),
        parameters: {'m': id});
    await tx.execute(
      Sql.named('''
        INSERT INTO email_codes (meter_id, purpose, email, code_hash, expires_at)
        VALUES (@m, 'verify', @e, @h, now() + interval '15 minutes')
      '''),
      parameters: {'m': id, 'e': email, 'h': _codeHash(code)},
    );
    final ok = await out.mail(
      to: email,
      subject: 'Verification code: $code | رمز تأكيد البريد',
      code: code,
      text: 'رمز تأكيد بريدك في تطبيق مشروع مياه الداودية هو: $code\n\n'
          'الرمز صالح 15 دقيقة. لا تعطيه لأي أحد.\n'
          'إذا ما طلبته أنت، تجاهل هذي الرسالة.',
    );
    if (!ok) throw ApiError(502, 'ما قدرنا نرسل البريد، تأكد من العنوان وجرّب مرة ثانية.');
    return {'sent': true};
  }

  Future<Map<String, dynamic>> _emailVerify(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final code = _clip(b['code'], 10).trim();
    final id = c.meterId ?? '';
    final r = await tx.execute(
      Sql.named('''
        SELECT email, code_hash, attempts FROM email_codes
        WHERE meter_id = @m AND purpose = 'verify' AND expires_at > now() FOR UPDATE
      '''),
      parameters: {'m': id},
    );
    if (r.isEmpty) throw ApiError(410, 'الكود انتهى، اطلب كود جديد.');
    final attempts = r.first[2] as int;
    if (attempts >= 5) throw ApiError(429, 'محاولات كثيرة، اطلب كود جديد.');
    if (r.first[1] != _codeHash(code)) {
      await tx.execute(
        Sql.named("UPDATE email_codes SET attempts = attempts + 1 WHERE meter_id = @m AND purpose = 'verify'"),
        parameters: {'m': id},
      );
      throw ApiError(400, 'الكود غير صحيح.');
    }
    final email = r.first[0] as String;
    await tx.execute(Sql.named("DELETE FROM email_codes WHERE meter_id = @m AND purpose = 'verify'"),
        parameters: {'m': id});
    final m = await _loadMeter(tx, id, lock: true);
    m.email = email;
    m.emailVerified = email;
    m.addNotification('تم تأكيد بريدك ✅',
        'بتوصلك الإيصالات والإشعارات المهمة على $email. تقدر تلغي الاشتراك متى ما تبي.');
    final ev = await appendEvent(tx,
        actor: 'عميل: ${m.clientName}', role: 'client', type: 'email_verified',
        meterId: id, payload: {});
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  Future<Map<String, dynamic>> _emailRemove(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final id = c.meterId ?? '';
    final m = await _loadMeter(tx, id, lock: true);
    m.email = '';
    m.emailVerified = '';
    final ev = await appendEvent(tx,
        actor: 'عميل: ${m.clientName}', role: 'client', type: 'email_removed',
        meterId: id, payload: {});
    return {'meter': await _saveMeter(tx, m, ev)};
  }

  /// رابط «إلغاء الاشتراك» في كل بريد (بدون دخول)
  Future<Response> _unsubscribe(Request req) async {
    final q = req.url.queryParameters;
    final id = _clip(q['m'], 80);
    final sig = _clip(q['s'], 80);
    final out = outbound;
    var done = false;
    if (out != null && id.isNotEmpty && PasswordSecurityUtil.constantTimeEquals(sig, out.unsubSig(id))) {
      await pool.runTx((tx) async {
        final r = await tx.execute(Sql.named('SELECT 1 FROM meters WHERE id = @id'),
            parameters: {'id': id});
        if (r.isEmpty) return;
        final m = await _loadMeter(tx, id, lock: true);
        if (m.emailVerified.isEmpty) {
          done = true;
          return;
        }
        m.emailVerified = '';
        final ev = await appendEvent(tx,
            actor: 'عميل: ${m.clientName}', role: 'client', type: 'email_unsubscribed',
            meterId: id, payload: {});
        await _saveMeter(tx, m, ev);
        done = true;
      });
      if (done) _bumpChanges();
    }
    final msg = done
        ? 'تم إلغاء اشتراكك ✅ ما بتوصلك رسائل على البريد بعد الحين. تقدر ترجع تأكد بريدك من التطبيق.'
        : 'الرابط غير صالح.';
    return Response(done ? 200 : 400,
        body: '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
            '<body dir="rtl" style="font-family:Tahoma,Arial;padding:40px;text-align:center;color:#0f2d52">'
            '<h2>💧 مشروع مياه الداودية</h2><p>$msg</p></body>',
        headers: {'content-type': 'text/html; charset=utf-8'});
  }

  // -------------------------------------------------------- reset by email

  /// نسيت كلمة المرور: كود على البريد المؤكد (الرد دايماً «تم» عشان ما ينكشف شي)
  Future<Response> _emailResetCode(Request req) async {
    if (_rateLimited('email_reset', _clientIp(req), 5, const Duration(hours: 1))) {
      throw ApiError(429, 'طلبات كثيرة، جرّب بعد ساعة.');
    }
    final b = await _body(req);
    final number = _clip(b['meterNumber'], 30).trim();
    final name = _clip(b['clientName'], 120).trim();
    final email = _clip(b['email'], 120).trim().toLowerCase();
    if (number.isEmpty || name.isEmpty || email.isEmpty) {
      throw ApiError(400, 'اكتب الاسم ورقم العداد والبريد.');
    }
    final out = outbound;
    if (out == null || !out.mailEnabled) throw ApiError(503, 'خدمة البريد غير مفعّلة حالياً.');
    String? to;
    String code = '';
    String meterId = '';
    await pool.runTx((tx) async {
      final r = await tx.execute(
        Sql.named('SELECT doc::text FROM meters WHERE meter_number = @n'),
        parameters: {'n': number},
      );
      if (r.isEmpty) return;
      final m = MeterRecord.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
      // الثلاثة لازم تتطابق (الاسم والعداد والبريد المؤكد)
      if (normalizeArabicName(m.clientName) != normalizeArabicName(name) ||
          !m.hasVerifiedEmail ||
          m.email.trim().toLowerCase() != email) {
        return;
      }
      final recent = await tx.execute(
        Sql.named('''
          SELECT count(*) FROM email_codes
          WHERE meter_id = @m AND purpose = 'reset' AND created_at > now() - interval '1 hour'
        '''),
        parameters: {'m': m.id},
      );
      if ((recent.first[0] as int) >= 3) return;
      code = (100000 + Random.secure().nextInt(900000)).toString();
      await tx.execute(Sql.named("DELETE FROM email_codes WHERE meter_id = @m AND purpose = 'reset' "
          "AND created_at < now() - interval '1 hour'"), parameters: {'m': m.id});
      await tx.execute(
        Sql.named('''
          INSERT INTO email_codes (meter_id, purpose, email, code_hash, expires_at)
          VALUES (@m, 'reset', @e, @h, now() + interval '15 minutes')
        '''),
        parameters: {'m': m.id, 'e': m.email.trim(), 'h': _codeHash(code)},
      );
      to = m.email.trim();
      meterId = m.id;
    });
    final dest = to;
    // نفس الرد دايماً (ما نكشف إن الاسم ورقم العداد والبريد صحيحين)
    if (dest == null) return _json({'ok': true});
    {
      await out.mail(
        to: dest,
        subject: 'Verification code: $code | رمز استعادة كلمة المرور',
        code: code,
        text: 'طلبت تغيير كلمة المرور لعداد $number.\n\nالرمز: $code\n\n'
            'اكتبه في التطبيق مع كلمة المرور الجديدة. صالح 15 دقيقة. لا تعطيه لأي أحد.\n'
            'إذا ما طلبته أنت، تجاهل الرسالة وكلمتك تبقى نفسها.',
        meterId: meterId,
      );
    }
    return _json({'ok': true});
  }

  /// يتحقق من كود البريد لاستعادة كلمة المرور (ينمسح بعد ما ينجح)
  Future<bool> _checkEmailResetCode(TxSession tx, String meterId, String code) async {
    final r = await tx.execute(
      Sql.named('''
        SELECT code_hash FROM email_codes
        WHERE meter_id = @m AND purpose = 'reset' AND expires_at > now() AND attempts < 5
      '''),
      parameters: {'m': meterId},
    );
    final h = _codeHash(code);
    final ok = r.any((x) => x[0] == h);
    if (ok) {
      await tx.execute(Sql.named("DELETE FROM email_codes WHERE meter_id = @m AND purpose = 'reset'"),
          parameters: {'m': meterId});
    } else if (r.isNotEmpty) {
      await tx.execute(
        Sql.named("UPDATE email_codes SET attempts = attempts + 1 WHERE meter_id = @m AND purpose = 'reset'"),
        parameters: {'m': meterId},
      );
    }
    return ok;
  }
}
