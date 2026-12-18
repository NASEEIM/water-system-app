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

  /// GitHub يرفع ملف تثبيت الويندوز بعد البناء (بنفس مفتاح الرفع). يصير متاح على طول
  /// في صفحة التحميل (قرار المالك: لو طلع فيه شي، النسخة الجاية تحل محله).
  Future<Response> _uploadWindows(Request req) async {
    final token = req.headers['x-upload-token'] ?? '';
    if (releaseUploadToken.length < 16 ||
        !PasswordSecurityUtil.constantTimeEquals(token, releaseUploadToken)) {
      return _json({'ok': false, 'error': 'غير مسموح.'}, status: 401);
    }
    final code = int.tryParse(req.headers['x-version-code'] ?? '') ?? 0;
    final name = (req.headers['x-version-name'] ?? '').trim();
    if (code <= 0 || name.isEmpty || name.length > 40 || !RegExp(r'^[0-9.]+$').hasMatch(name)) {
      return _json({'ok': false, 'error': 'رقم النسخة مطلوب.'}, status: 400);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in req.read()) {
      builder.add(chunk);
      if (builder.length > 80 * 1024 * 1024) {
        return _json({'ok': false, 'error': 'الملف كبير جداً.'}, status: 413);
      }
    }
    final bytes = builder.takeBytes();
    // برنامج ويندوز يبدأ بـ MZ
    if (bytes.length < 4096 || bytes[0] != 0x4D || bytes[1] != 0x5A) {
      return _json({'ok': false, 'error': 'ملف الويندوز غير صالح.'}, status: 400);
    }
    final hash = sha256.convert(bytes).toString();
    // الختم الرقمي من GitHub (base64). البرنامج يرفض التحديث بدونه.
    final sig = (req.headers['x-signature'] ?? '').trim();
    if (sig.length > 200 || !RegExp(r'^[A-Za-z0-9+/=]*$').hasMatch(sig)) {
      return _json({'ok': false, 'error': 'الختم غير صالح.'}, status: 400);
    }
    await pool.runTx((tx) async {
      await tx.execute(
        Sql.named('''
          INSERT INTO desktop_releases (version_code, version_name, file, sha256, size, status, sig)
          VALUES (@c, @n, @f, @h, @s, 'ready', @g)
          ON CONFLICT (version_code) DO NOTHING
        '''),
        parameters: {
          'c': code, 'n': name, 'f': TypedValue(Type.byteArray, bytes),
          'h': hash, 's': bytes.length, 'g': sig,
        },
      );
      // آخر 3 نسخ، والمنشورة حالياً ما تنحذف أبداً
      await tx.execute('''
        DELETE FROM desktop_releases WHERE version_code NOT IN (
          SELECT version_code FROM desktop_releases ORDER BY version_code DESC LIMIT 3)
        AND version_code <> COALESCE((SELECT max(version_code) FROM desktop_releases WHERE status = 'published'), -1)
      ''');
      await appendEvent(tx,
          actor: 'GitHub', role: 'system', type: 'upload_windows',
          payload: {'versionCode': code, 'versionName': name, 'size': bytes.length, 'sha256': hash});
    });
    return _json({'ok': true, 'version_code': code, 'sha256': hash});
  }

  /// برنامج الويندوز يسأل: فيه نسخة أحدث؟ (بدون دخول)
  Future<Response> _appWindowsLatest(Request req) async {
    final r = await pool.execute(
        "SELECT version_code, version_name, size, sha256, sig FROM desktop_releases WHERE status = 'published' "
        'ORDER BY version_code DESC LIMIT 1');
    if (r.isEmpty) return _json({'versionCode': 0});
    // إجباري لو آخر نسخة أندرويد منشورة إجبارية (قرار المالك: نفس الإعداد للكل)
    final f = await pool.execute(
        "SELECT forced FROM app_releases WHERE status = 'published' ORDER BY version_code DESC LIMIT 1");
    final forced = f.isNotEmpty && f.first[0] == true;
    return _json({
      'forced': forced,
      'versionCode': r.first[0],
      'versionName': '${r.first[1]}',
      'size': r.first[2],
      'sha256': '${r.first[3]}',
      'sig': '${r.first[4]}',
      'url': '/api/app/windows',
    });
  }

  /// تحميل آخر نسخة ويندوز
  Future<Response> _appWindows(Request req) async {
    final ip = _clientIp(req);
    final resuming = (req.headers['range'] ?? '').startsWith('bytes=') &&
        !(req.headers['range'] ?? '').startsWith('bytes=0-');
    if (resuming ? _rateLimited('win-range', ip, 60, const Duration(hours: 1))
        : _rateLimited('win', ip, 8, const Duration(hours: 1))) {
      return _json({'ok': false, 'error': 'تحميلات كثيرة، جرّب بعد ساعة.'}, status: 429);
    }
    // نفس حد التحميلات المتزامنة حق الأندرويد (ما نحمّل الملف كامل في الذاكرة)
    if (_activeDownloads >= 6) {
      return _json({'ok': false, 'error': 'السيرفر مشغول، جرّب بعد شوي.'}, status: 503);
    }
    final r = await pool.execute(
        "SELECT version_code, version_name, size, sha256 FROM desktop_releases WHERE status = 'published' "
        'ORDER BY version_code DESC LIMIT 1');
    if (r.isEmpty) return _json({'ok': false, 'error': 'نسخة الويندوز غير متاحة حالياً.'}, status: 404);
    final code = r.first[0] as int;
    final name = '${r.first[1]}'.replaceAll(RegExp(r'[^0-9.]'), '');
    final size = r.first[2] as int;
    final sha = '${r.first[3]}';
    final headers = {
      'content-type': 'application/octet-stream',
      'content-disposition': 'attachment; filename="Dawadiya-Setup-$name.exe"',
      'accept-ranges': 'bytes',
      'etag': '"$sha"',
      'cache-control': 'no-cache',
      'x-content-type-options': 'nosniff',
    };
    // تكملة بعد انقطاع: نتأكد من المدى قبل ما نبدأ
    final range = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(req.headers['range']?.trim() ?? '');
    if (range != null) {
      final from = int.parse(range.group(1)!);
      final endRaw = range.group(2)!;
      final end = endRaw.isEmpty ? size - 1 : min(int.parse(endRaw), size - 1);
      // مدى مقلوب أو خارج الملف: نرفضه قبل ما نحجز مكان تحميل (كان يقفل التحميلات للكل)
      if (from >= size || end < from) {
        return Response(416, headers: {'content-range': 'bytes */$size'});
      }
    }
    final disk = await _diskCopy(sha, size, () async {
      final x = await pool.execute(
        Sql.named('SELECT file FROM desktop_releases WHERE version_code = @c'),
        parameters: {'c': code},
      );
      return x.isEmpty ? null : x.first[0] as List<int>;
    });
    _activeDownloads++;
    if (disk != null) {
      return _sendRange(req, (a, b) => _fileStream(disk, a, b), size, headers);
    }
    return _sendRange(req, (a, b) => _windowsChunks(code, a, b), size, headers);
  }

  Stream<List<int>> _windowsChunks(int code, int from, int end) async* {
    const chunk = 1024 * 1024;
    var pos = from;
    try {
      while (pos <= end) {
        final len = min(chunk, end - pos + 1);
        final r = await pool.execute(
          Sql.named('SELECT substring(file from @p for @l) FROM desktop_releases WHERE version_code = @c'),
          parameters: {'p': pos + 1, 'l': len, 'c': code},
        );
        if (r.isEmpty) return;
        yield r.first[0] as List<int>;
        pos += len;
      }
    } finally {
      _activeDownloads--;
    }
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
    final w = await pool.execute('''
      SELECT version_code, version_name, size, status, sig <> '', created_at::text
      FROM desktop_releases ORDER BY version_code DESC
    ''');
    return _json({
      'ok': true,
      'windows': [
        for (final x in w)
          {
            'versionCode': x[0], 'versionName': x[1], 'size': x[2], 'status': x[3],
            'signed': x[4], 'uploadedAt': x[5],
          }
      ],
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

  /// نسخ الويندوز: نشر / إيقاف / حذف (للمالك)
  Future<Map<String, dynamic>> _windowsReleaseCmd(
      TxSession tx, TokenClaims c, Map<String, dynamic> b, String action) async {
    final code = _num(b, 'versionCode').toInt();
    final Result r;
    switch (action) {
      case 'publish':
        r = await tx.execute(
            Sql.named("UPDATE desktop_releases SET status = 'published' WHERE version_code = @c RETURNING sig"),
            parameters: {'c': code});
      case 'unpublish':
        r = await tx.execute(
            Sql.named("UPDATE desktop_releases SET status = 'ready' WHERE version_code = @c RETURNING sig"),
            parameters: {'c': code});
      case 'archive':
        r = await tx.execute(
            Sql.named("UPDATE desktop_releases SET status = 'archived' WHERE version_code = @c "
                "AND status <> 'published' RETURNING sig"),
            parameters: {'c': code});
      case 'unarchive':
        r = await tx.execute(
            Sql.named("UPDATE desktop_releases SET status = 'ready' WHERE version_code = @c "
                "AND status = 'archived' RETURNING sig"),
            parameters: {'c': code});
      default:
        r = await tx.execute(
            Sql.named("DELETE FROM desktop_releases WHERE version_code = @c AND status <> 'published' RETURNING sig"),
            parameters: {'c': code});
    }
    if (r.isEmpty) throw ApiError(404, 'النسخة غير موجودة (أو منشورة وما تنحذف).');
    await appendEvent(tx,
        actor: c.actorLabel, role: c.role, type: '${action}_windows', payload: {'versionCode': code});
    return {'versionCode': code};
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

  /// معلومات ملف النسخة المناسب لجوال السائل (بدون الملف نفسه): نوع معالجه،
  /// وإلا 64 بت، وإلا الشاملة
  Future<({bool perAbi, String abi, String sha256, int size})?> _releaseMeta(
      Session s, int code, String abi) async {
    for (final a in [if (_knownAbis.contains(abi)) abi, 'arm64-v8a']) {
      final r = await s.execute(
        Sql.named('SELECT sha256, octet_length(apk) FROM app_release_files '
            'WHERE version_code = @c AND abi = @a'),
        parameters: {'c': code, 'a': a},
      );
      if (r.isNotEmpty) {
        return (perAbi: true, abi: a, sha256: r.first[0] as String, size: (r.first[1] as num).toInt());
      }
    }
    final u = await s.execute(
      Sql.named('SELECT sha256, octet_length(apk) FROM app_releases '
          'WHERE version_code = @c AND apk IS NOT NULL'),
      parameters: {'c': code},
    );
    if (u.isEmpty) return null;
    return (perAbi: false, abi: '', sha256: u.first[0] as String, size: (u.first[1] as num).toInt());
  }

  // ------------------------------------------------ نسخة جاهزة على القرص (سرعة التحميل)
  // الملف داخل القاعدة مضغوط، وقراءته قطع كانت تفك ضغطه كامل مع كل قطعة.
  // الحين: أول تحميل يحفظ نسخة على القرص، وكل تحميل بعده يطلع منها مباشرة.

  static final _cacheBusy = <String, Future<File?>>{};

  String get _dlCacheDir => Platform.environment['DOWNLOAD_CACHE'] ?? '/tmp/dawadiya-dl';

  Future<File?> _diskCopy(String sha, int size, Future<List<int>?> Function() load) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) return Future.value(null);
    return _cacheBusy[sha] ??= () async {
      try {
        final dir = Directory(_dlCacheDir);
        await dir.create(recursive: true);
        final f = File('${dir.path}/$sha.bin');
        if (await f.exists() && await f.length() == size) return f;
        final bytes = await load();
        if (bytes == null || bytes.length != size || sha256.convert(bytes).toString() != sha) return null;
        final tmp = File('${f.path}.part');
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(f.path);
        // نخلي آخر 8 ملفات بس
        final all = (await dir.list().where((e) => e is File && e.path.endsWith('.bin')).cast<File>().toList())
          ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
        for (final old in all.skip(8)) {
          try {
            await old.delete();
          } catch (_) {}
        }
        return f;
      } catch (_) {
        return null; // القرص ما ينفع: نرسل من القاعدة مثل قبل
      } finally {
        _cacheBusy.remove(sha);
      }
    }();
  }

  /// يرسل ملف (كامل أو جزء منه لو التحميل يكمل بعد انقطاع)
  Response _sendRange(Request req, Stream<List<int>> Function(int from, int end) body, int total,
      Map<String, String> headers) {
    final range = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(req.headers['range']?.trim() ?? '');
    if (range == null) {
      return Response.ok(body(0, total - 1), headers: {...headers, 'content-length': '$total'});
    }
    final from = int.parse(range.group(1)!);
    final endRaw = range.group(2)!;
    final end = endRaw.isEmpty ? total - 1 : min(int.parse(endRaw), total - 1);
    if (from >= total || end < from) {
      return Response(416, headers: {'content-range': 'bytes */$total'});
    }
    return Response(206, body: body(from, end), headers: {
      ...headers,
      'content-length': '${end - from + 1}',
      'content-range': 'bytes $from-$end/$total',
    });
  }

  Stream<List<int>> _fileStream(File f, int from, int end) async* {
    try {
      yield* f.openRead(from, end + 1);
    } finally {
      _activeDownloads--;
    }
  }

  /// يرسل الملف قطع (1 ميجا) من القاعدة: الذاكرة ما تمتلي مهما كبر الملف
  Stream<List<int>> _apkChunks(
      int code, ({bool perAbi, String abi, String sha256, int size}) f, int from, int end) async* {
    const chunk = 1024 * 1024;
    var pos = from;
    try {
      while (pos <= end) {
        final len = min(chunk, end - pos + 1);
        final r = await pool.execute(
          Sql.named(f.perAbi
              ? 'SELECT substring(apk from @p for @l) FROM app_release_files WHERE version_code = @c AND abi = @a'
              : 'SELECT substring(apk from @p for @l) FROM app_releases WHERE version_code = @c'),
          parameters: {'p': pos + 1, 'l': len, 'c': code, if (f.perAbi) 'a': f.abi},
        );
        if (r.isEmpty) return;
        yield r.first[0] as List<int>;
        pos += len;
      }
    } finally {
      _activeDownloads--;
    }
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
    final f = await _releaseMeta(pool, x[0] as int, req.url.queryParameters['abi'] ?? '');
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
    final ip = _clientIp(req);
    if (from == 0 && _rateLimited('apk', ip, 8, const Duration(hours: 1))) {
      return _json({'ok': false, 'error': 'تحميلات كثيرة، جرّب بعد ساعة.'}, status: 429);
    }
    // التكملات بعد الانقطاع لها حد ثاني أوسع، عشان ما تصير ثغرة لتجاوز الحد
    if (from > 0 && _rateLimited('apk-range', ip, 60, const Duration(hours: 1))) {
      return _json({'ok': false, 'error': 'تحميلات كثيرة، جرّب بعد ساعة.'}, status: 429);
    }
    // حد للتحميلات اللي شغّالة مع بعض (كل السيرفر)
    if (_activeDownloads >= 6) {
      return _json({'ok': false, 'error': 'السيرفر مشغول، جرّب بعد شوي.'}, status: 503);
    }
    final c = int.tryParse(code) ?? -1;
    final r = await pool.execute(
      Sql.named("SELECT 1 FROM app_releases WHERE version_code = @c AND status = 'published'"),
      parameters: {'c': c},
    );
    final f = r.isEmpty ? null : await _releaseMeta(pool, c, req.url.queryParameters['abi'] ?? '');
    if (f == null) return _json({'ok': false, 'error': 'النسخة غير متاحة.'}, status: 404);
    final total = f.size;
    final headers = {
      'content-type': 'application/vnd.android.package-archive',
      'content-disposition': 'attachment; filename="dawadiya-$code.apk"',
      'accept-ranges': 'bytes',
      'etag': '"${f.sha256}"',
    };
    if (range != null) {
      final endRaw = range.group(2)!;
      final end = endRaw.isEmpty ? total - 1 : min(int.parse(endRaw), total - 1);
      if (from >= total || end < from) {
        return Response(416, headers: {'content-range': 'bytes */$total'});
      }
    }
    // نسخة القرص (أسرع بكثير)، ولو ما تيسّرت نرسل من القاعدة مثل قبل
    final disk = await _diskCopy(f.sha256, total, () async {
      final r = await pool.execute(
        Sql.named(f.perAbi
            ? 'SELECT apk FROM app_release_files WHERE version_code = @c AND abi = @a'
            : 'SELECT apk FROM app_releases WHERE version_code = @c'),
        parameters: {'c': c, if (f.perAbi) 'a': f.abi},
      );
      return r.isEmpty ? null : r.first[0] as List<int>;
    });
    _activeDownloads++;
    if (disk != null) {
      return _sendRange(req, (a, b) => _fileStream(disk, a, b), total, headers);
    }
    return _sendRange(req, (a, b) => _apkChunks(c, f, a, b), total, headers);
  }

  /// صفحة تحميل التطبيق: أندرويد، كمبيوتر (نسخة المتصفح لين تجهز نسخة ويندوز)، آيفون قريباً
  Future<Response> _downloadPage(Request req) async {
    final r = await pool.execute(
        "SELECT version_code, version_name FROM app_releases WHERE status = 'published' "
        'ORDER BY version_code DESC LIMIT 1');
    final has = r.isNotEmpty;
    final code = has ? r.first[0] : 0;
    // أرقام الإصدار تنكتب في الصفحة: نخليها أرقام ونقاط بس
    final name = has ? '${r.first[1]}'.replaceAll(RegExp(r'[^0-9A-Za-z.\- ]'), '') : '';
    final android = has
        ? '<a class="btn" href="/api/app/apk/$code" data-t="a">📱 تحميل لهاتف أندرويد</a>'
            '<p class="v">الإصدار $name</p>'
        : '<p class="btn off">📱 أندرويد: ما فيه نسخة منشورة حالياً</p>';
    final w = await pool.execute(
        "SELECT version_name FROM desktop_releases WHERE status = 'published' ORDER BY version_code DESC LIMIT 1");
    final pc = w.isNotEmpty
        ? '<a class="btn pc" href="/api/app/windows" data-t="p">💻 تحميل للكمبيوتر (ويندوز)</a>'
            '<p class="v">الإصدار ${'${w.first[0]}'.replaceAll(RegExp(r'[^0-9.]'), '')}</p>'
        : '<a class="btn pc" href="/web/" target="_blank" rel="noopener" data-t="p">💻 تحميل للكمبيوتر</a>';
    final pcSteps = w.isNotEmpty
        ? '1. اضغط «تحميل للكمبيوتر (ويندوز)» وشغّل الملف بعد ما يخلص.<br>'
            '2. لو طلع «Windows protected your PC»: اضغط More info ثم Run anyway.<br>'
            '3. كمّل التثبيت، ويطلع البرنامج على سطح المكتب.<br>'
            '4. ادخل باسمك ورقم العداد وكلمة المرور (أول دخول يحتاج نت).'
        : '1. اضغط «تحميل للكمبيوتر» ويفتح لك التطبيق في المتصفح.<br>'
            '2. ادخل باسمك ورقم العداد وكلمة المرور.';
    final html = '''<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>تطبيق مشروع مياه الداودية</title>
<style>
body{margin:0;font-family:Tahoma,Arial,sans-serif;background:linear-gradient(180deg,#061a3a,#0d47a1);color:#fff;min-height:100vh;display:flex;align-items:center;justify-content:center}
.c{max-width:440px;width:90%;text-align:center;padding:28px 18px}
.d{font-size:64px}h1{margin:6px 0 2px;font-size:26px}.s{color:#bbdefb;margin:0 0 24px}
.btn{display:block;background:#1e88e5;color:#fff;text-decoration:none;font-size:19px;font-weight:bold;padding:16px;border-radius:40px;margin:12px 0 0;box-shadow:0 6px 20px rgba(30,136,229,.45)}
.btn.pc{background:#1565c0}
.btn.off{background:rgba(255,255,255,.12);color:#9fb8d8;box-shadow:none;cursor:default}
.v{color:#90caf9;font-size:13px;margin:6px 0 0}
.btn.ios{background:#0b3d91}
.mac{color:#bbdefb;font-size:13px;margin:6px 0 0}.mac a{color:#fff}
.web{display:inline-block;margin-top:18px;color:#bbdefb;font-size:15px}
.st{text-align:right;background:rgba(255,255,255,.09);border-radius:16px;padding:14px 18px;margin-top:22px;line-height:1.9;font-size:15px}
.st div{display:none}.st div.on{display:block}
</style></head><body><div class="c">
<div class="d">💧</div><h1>مشروع مياه الداودية</h1><p class="s">فواتيرك وسدادك ومحفظتك في جهازك</p>
$android
$pc
<p class="mac">ماك أو غيره؟ <a href="/web/" target="_blank" rel="noopener">ادخل من المتصفح</a></p>
<a class="btn ios" href="/web/" target="_blank" rel="noopener" data-t="i">🍎 تحميل للآيفون</a>
<a class="web" href="/web/" target="_blank" rel="noopener">أو ادخل من المتصفح بدون تحميل ←</a>
<div class="st">
<div id="ta" class="on"><b>طريقة التثبيت على أندرويد:</b><br>
1. اضغط «تحميل لهاتف أندرويد» وانتظر لين يخلص.<br>
2. افتح الملف من الإشعارات أو التنزيلات.<br>
3. لو طلب «السماح بالتثبيت من هذا المصدر»: وافق.<br>
4. ادخل باسمك ورقم العداد وكلمة المرور.</div>
<div id="ti"><b>على الآيفون:</b><br>
1. افتح هالصفحة من <b>سفاري</b>، واضغط «تحميل للآيفون» (يفتح في نافذة جديدة، وهالصفحة تبقى).<br>
2. اضغط زر المشاركة ⬆️ تحت الشاشة.<br>
3. اختر «إضافة إلى الشاشة الرئيسية» ثم «إضافة».<br>
4. تطلع أيقونة المشروع على شاشتك، افتحها وادخل باسمك ورقم العداد وكلمة المرور.<br>
ملاحظة: نسخة الآيفون تحتاج نت، وما توصلها الإشعارات وهي مقفولة.</div>
<div id="tp"><b>على الكمبيوتر:</b><br>
$pcSteps</div>
</div>
<p class="v">الدخول من المتصفح يحتاج نت دائماً. التطبيق المحمّل يحتاج نت أول دخول بس.</p>
</div>
<script>
(function(){var u=navigator.userAgent,show=null;
if(/iPhone|iPad|iPod/.test(u)||(/Macintosh/.test(u)&&navigator.maxTouchPoints>1))show='ti';
else if(/Windows|Macintosh|Linux x86|CrOS/.test(u)&&!/Android/.test(u))show='tp';
if(show){document.getElementById('ta').className='';document.getElementById(show).className='on';}})();
</script></body></html>''';
    return Response.ok(html, headers: {'content-type': 'text/html; charset=utf-8'});
  }
}

const _knownAbis = {'arm64-v8a', 'armeabi-v7a', 'x86_64'};
