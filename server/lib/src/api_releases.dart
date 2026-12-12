// نسخ التطبيق
part of 'app.dart';

extension ReleasesApi on DawadiyaApi {
  /// المالك: يرسل تقرير (يومي/أسبوعي/شهري) لقناته الحين، للتجربة
  Future<Response> _opsReport(Request req, TokenClaims c) async {
    if (!c.isOwner) throw ApiError(403, 'للمالك بس.');
    final o = ops;
    if (o == null) throw ApiError(409, 'تيليجرام مو مفعّل في السيرفر.');
    if (_rateLimited('ops_report', c.username, 6, const Duration(hours: 1))) {
      throw ApiError(429, 'جرّب بعد شوي.');
    }
    final b = await _body(req);
    final kind = '${b['kind'] ?? 'daily'}';
    final now = riyadhNow();
    final todayStart = riyadhDayStartUtc(now);
    final ReportPeriod p;
    switch (kind) {
      case 'weekly':
        final sinceSat = (now.weekday - DateTime.saturday + 7) % 7;
        p = ReportPeriod.week(todayStart.subtract(Duration(days: sinceSat + 7)));
      case 'monthly':
        p = ReportPeriod.month(now.month == 1 ? now.year - 1 : now.year, now.month == 1 ? 12 : now.month - 1);
      default:
        p = ReportPeriod.day(todayStart.subtract(const Duration(days: 1)));
    }
    if (o.chatFor(p.kind).isEmpty) throw ApiError(409, 'قناة هذا التقرير مو مضبوطة في السيرفر.');
    final ok = await o.sendPeriodReport(p);
    return _json({'ok': ok, 'title': p.title});
  }

  /// GitHub يرفع النسخة الجديدة بعد البناء (بمفتاح الرفع)، وتبقى «جاهزة»
  /// لين المالك ينشرها
  Future<Response> _uploadRelease(Request req) async {
    final token = req.headers['x-upload-token'] ?? '';
    if (releaseUploadToken.length < 16 ||
        !PasswordSecurityUtil.constantTimeEquals(token, releaseUploadToken)) {
      return _json({'ok': false, 'error': 'غير مسموح.'}, status: 401);
    }
    final code = int.tryParse(req.headers['x-version-code'] ?? '') ?? 0;
    final name = (req.headers['x-version-name'] ?? '').trim();
    if (code <= 0 || name.isEmpty || name.length > 40) {
      return _json({'ok': false, 'error': 'رقم النسخة مطلوب.'}, status: 400);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in req.read()) {
      builder.add(chunk);
      if (builder.length > 150 * 1024 * 1024) {
        return _json({'ok': false, 'error': 'الملف كبير جداً.'}, status: 413);
      }
    }
    final bytes = builder.takeBytes();
    // ملف APK يبدأ بتوقيع ZIP
    if (bytes.length < 1024 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      return _json({'ok': false, 'error': 'ملف التطبيق غير صالح.'}, status: 400);
    }
    final hash = sha256.convert(bytes).toString();
    final abi = (req.headers['x-abi'] ?? '').trim();
    if (abi.isNotEmpty && !_knownAbis.contains(abi)) {
      return _json({'ok': false, 'error': 'نوع المعالج غير معروف.'}, status: 400);
    }
    await pool.runTx((tx) async {
      if (abi.isEmpty) {
        await tx.execute(
          Sql.named('''
            INSERT INTO app_releases (version_code, version_name, apk, sha256, size)
            VALUES (@c, @n, @apk, @h, @s)
            ON CONFLICT (version_code) DO NOTHING
          '''),
          parameters: {
            'c': code, 'n': name, 'apk': TypedValue(Type.byteArray, bytes),
            'h': hash, 's': bytes.length,
          },
        );
      } else {
        // نسخة لنوع معالج: الحجم والبصمة الظاهرة للمالك من نسخة 64 بت
        await tx.execute(
          Sql.named('''
            INSERT INTO app_releases (version_code, version_name, apk, sha256, size)
            VALUES (@c, @n, NULL, '', 0)
            ON CONFLICT (version_code) DO NOTHING
          '''),
          parameters: {'c': code, 'n': name},
        );
        await tx.execute(
          Sql.named('''
            INSERT INTO app_release_files (version_code, abi, apk, sha256, size)
            VALUES (@c, @a, @apk, @h, @s)
            ON CONFLICT (version_code, abi) DO NOTHING
          '''),
          parameters: {
            'c': code, 'a': abi, 'apk': TypedValue(Type.byteArray, bytes),
            'h': hash, 's': bytes.length,
          },
        );
        if (abi == 'arm64-v8a') {
          await tx.execute(
            Sql.named('UPDATE app_releases SET sha256 = @h, size = @s WHERE version_code = @c AND apk IS NULL'),
            parameters: {'c': code, 'h': hash, 's': bytes.length},
          );
        }
      }
      // نخلي آخر 4 نسخ بس (والنسخة المنشورة حالياً)
      await tx.execute('''
        DELETE FROM app_releases WHERE version_code NOT IN (
          SELECT version_code FROM app_releases ORDER BY version_code DESC LIMIT 4)
        AND status = 'ready'
      ''');
      await appendEvent(tx,
          actor: 'GitHub', role: 'system', type: 'upload_release',
          payload: {
            'versionCode': code, 'versionName': name, 'size': bytes.length, 'sha256': hash,
            if (abi.isNotEmpty) 'abi': abi,
          });
    });
    return _json({'ok': true, 'versionCode': code, 'sha256': hash});
  }

  Future<Response> _listReleases(Request req, TokenClaims c) async {
    if (!c.isOwner) throw ApiError(403, 'للمالك فقط.');
    final r = await pool.execute('''
      SELECT version_code, version_name, size, sha256, status, forced, notes,
             uploaded_at::text, COALESCE(published_at::text, '')
      FROM app_releases ORDER BY version_code DESC
    ''');
    return _json({
      'ok': true,
      'releases': [
        for (final x in r)
          {
            'versionCode': x[0], 'versionName': x[1], 'size': x[2], 'sha256': x[3],
            'status': x[4], 'forced': x[5], 'notes': x[6],
            'uploadedAt': x[7], 'publishedAt': x[8],
          }
      ],
    });
  }

  Future<Map<String, dynamic>> _publishRelease(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final code = _num(b, 'versionCode').toInt();
    final forced = b['forced'] == true;
    final notes = _str(b, 'notes', required: false);
    if (notes.length > 500) throw ApiError(400, 'الملاحظات طويلة.');
    final r = await tx.execute(
      Sql.named('''
        UPDATE app_releases SET status = 'published', forced = @f, notes = @n,
          published_at = now()
        WHERE version_code = @c RETURNING version_name
      '''),
      parameters: {'c': code, 'f': forced, 'n': notes},
    );
    if (r.isEmpty) throw ApiError(404, 'النسخة غير موجودة.');
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'publish_release',
        payload: {'versionCode': code, 'forced': forced});
    return {'versionCode': code, 'forced': forced};
  }

  Future<Map<String, dynamic>> _unpublishRelease(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final code = _num(b, 'versionCode').toInt();
    final r = await tx.execute(
      Sql.named('''
        UPDATE app_releases SET status = 'ready', forced = false
        WHERE version_code = @c RETURNING version_code
      '''),
      parameters: {'c': code},
    );
    if (r.isEmpty) throw ApiError(404, 'النسخة غير موجودة.');
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'unpublish_release',
        payload: {'versionCode': code});
    return {'versionCode': code};
  }

  Future<String> _releaseStatus(TxSession tx, int code) async {
    final r = await tx.execute(
      Sql.named('SELECT status FROM app_releases WHERE version_code = @c FOR UPDATE'),
      parameters: {'c': code},
    );
    if (r.isEmpty) throw ApiError(404, 'النسخة غير موجودة.');
    return r.first[0] as String;
  }

  /// أرشفة نسخة: تختفي من القائمة الرئيسية وما تنتشر، وتقدر ترجعها
  Future<Map<String, dynamic>> _setReleaseArchived(
      TxSession tx, TokenClaims c, Map<String, dynamic> b, bool archive) async {
    final code = _num(b, 'versionCode').toInt();
    final status = await _releaseStatus(tx, code);
    if (archive && status == 'published') {
      throw ApiError(409, 'أوقف نشر النسخة أول، وبعدها أرشفها.');
    }
    await tx.execute(
      Sql.named("UPDATE app_releases SET status = @s, forced = false WHERE version_code = @c"),
      parameters: {'c': code, 's': archive ? 'archived' : 'ready'},
    );
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role,
        type: archive ? 'archive_release' : 'unarchive_release',
        payload: {'versionCode': code});
    return {'versionCode': code};
  }

  /// حذف نسخة من السيرفر نهائياً (المنشورة ما تنحذف)
  Future<Map<String, dynamic>> _deleteRelease(
      TxSession tx, TokenClaims c, Map<String, dynamic> b) async {
    final code = _num(b, 'versionCode').toInt();
    if (await _releaseStatus(tx, code) == 'published') {
      throw ApiError(409, 'أوقف نشر النسخة أول، وبعدها احذفها.');
    }
    await tx.execute(Sql.named('DELETE FROM app_releases WHERE version_code = @c'),
        parameters: {'c': code});
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: 'delete_release',
        payload: {'versionCode': code});
    return {'deleted': code};
  }

  /// ملف النسخة المناسب لجوال السائل: نوع معالجه، وإلا 64 بت، وإلا الشاملة
  Future<({List<int> apk, String sha256, int size})?> _releaseFile(
      Session s, int code, String abi) async {
    for (final a in [if (_knownAbis.contains(abi)) abi, 'arm64-v8a']) {
      final r = await s.execute(
        Sql.named('SELECT apk, sha256, size FROM app_release_files WHERE version_code = @c AND abi = @a'),
        parameters: {'c': code, 'a': a},
      );
      if (r.isNotEmpty) {
        return (apk: r.first[0] as List<int>, sha256: r.first[1] as String, size: r.first[2] as int);
      }
    }
    final u = await s.execute(
      Sql.named('SELECT apk, sha256, size FROM app_releases WHERE version_code = @c AND apk IS NOT NULL'),
      parameters: {'c': code},
    );
    if (u.isEmpty) return null;
    return (apk: u.first[0] as List<int>, sha256: u.first[1] as String, size: u.first[2] as int);
  }

  /// متاحة بدون دخول: حتى شاشة الدخول تعرف إن فيه تحديث
  Future<Response> _appLatest(Request req) async {
    final r = await pool.execute('''
      SELECT version_code, version_name, notes, size, sha256, forced FROM app_releases
      WHERE status = 'published' ORDER BY version_code DESC LIMIT 1
    ''');
    final m = await pool.execute('''
      SELECT COALESCE(MAX(version_code), 0) FROM app_releases
      WHERE status = 'published' AND forced
    ''');
    if (r.isEmpty) return _json({'ok': true, 'versionCode': 0});
    final x = r.first;
    final f = await _releaseFile(pool, x[0] as int, req.url.queryParameters['abi'] ?? '');
    return _json({
      'ok': true,
      'versionCode': x[0], 'versionName': x[1], 'notes': x[2],
      'size': f?.size ?? x[3], 'sha256': f?.sha256 ?? x[4],
      'forced': x[5], 'minVersionCode': m.first[0],
    });
  }

  Future<Response> _appApk(Request req, String code) async {
    // التكملة بعد انقطاع النت (Range) ما تنحسب تحميل جديد
    final range = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(req.headers['range']?.trim() ?? '');
    final from = range == null ? 0 : int.parse(range.group(1)!);
    if (from == 0 && _rateLimited('apk', _clientIp(req), 8, const Duration(hours: 1))) {
      return _json({'ok': false, 'error': 'تحميلات كثيرة، جرّب بعد ساعة.'}, status: 429);
    }
    final c = int.tryParse(code) ?? -1;
    final r = await pool.execute(
      Sql.named("SELECT 1 FROM app_releases WHERE version_code = @c AND status = 'published'"),
      parameters: {'c': c},
    );
    final f = r.isEmpty ? null : await _releaseFile(pool, c, req.url.queryParameters['abi'] ?? '');
    if (f == null) return _json({'ok': false, 'error': 'النسخة غير متاحة.'}, status: 404);
    final apk = f.apk;
    final headers = {
      'content-type': 'application/vnd.android.package-archive',
      'content-disposition': 'attachment; filename="dawadiya-$code.apk"',
      'accept-ranges': 'bytes',
      'etag': '"${f.sha256}"',
    };
    if (range != null) {
      final endRaw = range.group(2)!;
      final end = endRaw.isEmpty ? apk.length - 1 : min(int.parse(endRaw), apk.length - 1);
      if (from >= apk.length || end < from) {
        return Response(416, headers: {'content-range': 'bytes */${apk.length}'});
      }
      return Response(206, body: apk.sublist(from, end + 1), headers: {
        ...headers,
        'content-length': '${end - from + 1}',
        'content-range': 'bytes $from-$end/${apk.length}',
      });
    }
    return Response.ok(apk, headers: {...headers, 'content-length': '${apk.length}'});
  }
}

const _knownAbis = {'arm64-v8a', 'armeabi-v7a', 'x86_64'};
