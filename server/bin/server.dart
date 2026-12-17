// تشغيل السيرفر. الإعدادات من متغيرات البيئة (انظر server/.env.example).

import 'dart:io';

import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;

Future<void> main() async {
  final env = Platform.environment;
  final port0 = int.tryParse(env['PORT'] ?? '') ?? 8080;

  // السيرفر القديم (Render يحط RENDER=true): مرآة تحديث بس، بدون قاعدة بيانات.
  // أي نسخة قديمة توصلها رسالة تحديث إجباري لآخر نسخة من السيرفر الجديد.
  final mirror = (env['UPDATE_MIRROR_URL'] ??
          (env['RENDER'] == 'true' ? 'https://dawadiya.runbots.online' : ''))
      .trim();
  if (mirror.isNotEmpty) {
    final m = UpdateMirror(mirror);
    final s = await io.serve(
        const Pipeline().addMiddleware(logRequests()).addHandler(m.handle), InternetAddress.anyIPv4, port0);
    stdout.writeln('مرآة التحديث على المنفذ ${s.port} ← $mirror');
    return;
  }

  final pool = openPool(DbConfig.fromEnv());

  // ننتظر قاعدة البيانات حتى تجهز (مهم عند التشغيل بـ Docker)
  for (var i = 0;; i++) {
    try {
      await pool.execute('SELECT 1');
      break;
    } catch (e) {
      if (i >= 30) rethrow;
      stderr.writeln('بانتظار قاعدة البيانات... ($e)');
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  await DawadiyaApi.bootstrap(
    pool,
    ownerPassword: env['OWNER_PASSWORD'],
    seedTestAccounts: env['SEED_TEST_ACCOUNTS'] == 'true',
  );

  var secret = env['JWT_SECRET'] ?? '';
  if (secret.length < 32) {
    stderr.writeln('تحذير: JWT_SECRET غير مضبوط؛ استخدمنا مفتاحاً مؤقتاً (الجلسات تنتهي عند إعادة التشغيل).');
    secret = TokenSigner.randomSecret();
  }
  final ops = OpsNotifier(pool, OpsConfig.fromEnv(env));
  final api = DawadiyaApi(pool, TokenSigner(secret),
      releaseUploadToken: env['RELEASE_UPLOAD_TOKEN'] ?? '',
      assistant: Assistant(AssistantConfig.fromEnv(env)),
      ops: ops.enabled ? ops : null,
      outbound: Outbound(OutboundConfig.fromEnv(env), unsubSecret: secret),
      // الحماية الكاملة شغّالة دايماً (تنقفل بس لو STRICT_AUTH=false صراحة)
      strictAuth: (env['STRICT_AUTH'] ?? '').trim().toLowerCase() != 'false');
  final handler = const Pipeline().addMiddleware(logRequests()).addHandler(api.handler);
  final port = int.tryParse(env['PORT'] ?? '') ?? 8080;
  final server = await io.serve(handler, InternetAddress.anyIPv4, port);
  stdout.writeln('سيرفر مياه الداودية يعمل على المنفذ ${server.port}');
  api.startBackground();
  if (ops.enabled) {
    await ops.start();
    stdout.writeln('تنبيهات تيليجرام: مفعّلة');
  }

  // لما يتوقف (تحديث أو إعادة تشغيل): نعلم قناة الأمان قبل ما يطفي
  var stopping = false;
  Future<void> shutdown(ProcessSignal _) async {
    if (stopping) return;
    stopping = true;
    if (ops.enabled) {
      ops.stop();
      try {
        await ops.announceServer(false).timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    await server.close(force: true);
    exit(0);
  }

  ProcessSignal.sigterm.watch().listen(shutdown);
  ProcessSignal.sigint.watch().listen(shutdown);
}
