// نسخة الكمبيوتر: السيرفر نفسه يقدّم ملفات التطبيق (Flutter web) على /web/
// نفس الرابط ونفس السيرفر، فما يحتاج إعدادات إضافية ولا موقع ثاني.
part of 'app.dart';

const _webTypes = {
  'html': 'text/html; charset=utf-8',
  'js': 'application/javascript; charset=utf-8',
  'mjs': 'application/javascript; charset=utf-8',
  'json': 'application/json; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'wasm': 'application/wasm',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'svg': 'image/svg+xml',
  'ico': 'image/x-icon',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'woff2': 'font/woff2',
  'bin': 'application/octet-stream',
  'frag': 'application/octet-stream',
  'symbols': 'text/plain; charset=utf-8',
};

extension WebStaticApi on DawadiyaApi {
  String get _webDir => Platform.environment['WEB_DIR'] ?? '/app/web';

  Future<Response> _webFile(Request req, String rest) async {
    // نمنع الخروج من مجلد التطبيق (../)
    final parts = rest.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.any((p) => p == '..' || p.startsWith('.') || p.contains('\\'))) {
      return Response.notFound('غير موجود');
    }
    var rel = parts.join('/');
    if (rel.isEmpty) rel = 'index.html';
    var f = File('$_webDir/$rel');
    // مسار داخل التطبيق (بدون امتداد): نرجّع الصفحة الرئيسية
    if (!await f.exists() && !rel.contains('.')) f = File('$_webDir/index.html');
    if (!await f.exists()) {
      if (rel == 'index.html') {
        return Response.notFound('نسخة الكمبيوتر ما انرفعت على هذا السيرفر بعد.',
            headers: {'content-type': 'text/plain; charset=utf-8'});
      }
      return Response.notFound('غير موجود');
    }
    final ext = f.path.split('.').last.toLowerCase();
    final stat = await f.stat();
    final etag = '"${stat.size}-${stat.modified.millisecondsSinceEpoch}"';
    final headers = {
      'content-type': _webTypes[ext] ?? 'application/octet-stream',
      // نتأكد دايماً إن المتصفح ياخذ آخر نسخة (بدون كاش قديم بعد التحديث)
      'cache-control': 'no-cache',
      'etag': etag,
      'x-content-type-options': 'nosniff',
      'x-frame-options': 'DENY',
      'referrer-policy': 'same-origin',
    };
    if (req.headers['if-none-match'] == etag) return Response.notModified(headers: headers);
    return Response.ok(f.openRead(), headers: {...headers, 'content-length': '${stat.size}'});
  }
}
