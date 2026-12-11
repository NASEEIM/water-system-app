// تشغيل السيرفر. الإعدادات من متغيرات البيئة (انظر server/.env.example).

import 'dart:io';

import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;

Future<void> main() async {
  final env = Platform.environment;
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
      // الحماية الكاملة شغّالة دايماً (تنقفل بس لو STRICT_AUTH=false صراحة)
      strictAuth: (env['STRICT_AUTH'] ?? '').trim().toLowerCase() != 'false');
  final handler = const Pipeline().addMiddleware(logRequests()).addHandler(api.handler);
  final port = int.tryParse(env['PORT'] ?? '') ?? 8080;
  final server = await io.serve(handler, InternetAddress.anyIPv4, port);
  stdout.writeln('سيرفر مياه الداودية يعمل على المنفذ ${server.port}');
  if (ops.enabled) {
    await ops.start();
    stdout.writeln('تنبيهات تيليجرام: مفعّلة');
  }
}
