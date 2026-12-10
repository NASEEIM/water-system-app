// تجربة كبيرة: 2000 عداد × 12 شهر (قراءات، أرقام فواتير، سداد كامل/جزئي/زائد،
// متأخرات 3 شهور وأكثر، محافظ، صيانة) على قاعدة PostgreSQL حقيقية،
// وبعدها فحص كل الحسابات بالهللة وطباعة تقرير.

import 'dart:convert';
import 'dart:io';

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  late Pool<void> pool;
  late DawadiyaApi api;

  setUpAll(() async {
    pool = openPool(DbConfig.fromEnv(), maxConnections: 16);
    await pool.execute('DROP SCHEMA public CASCADE');
    await pool.execute('CREATE SCHEMA public');
    await DawadiyaApi.bootstrap(pool, ownerPassword: 'owner-pass', seedTestAccounts: true);
    api = DawadiyaApi(pool, TokenSigner('demo-secret-demo-secret-demo-secret-1234'));
  });

  tearDownAll(() async => pool.close());

  test('2000 عداد × 12 شهر: أرقام الفواتير والفلوس بالهللة', () async {
    final count = int.tryParse(Platform.environment['DEMO_COUNT'] ?? '') ?? 2000;
    final progress = DemoProgress();
    final report = await api.seedDemo(count: count, parallel: 8, progress: progress);
    // ignore: avoid_print
    print('\n===== تقرير التجربة الكبيرة =====\n${const JsonEncoder.withIndent('  ').convert(report)}');
    expect(report['problems'], isEmpty);
    expect(report['meters'], count);
    expect(report['invoices'], count * 12);
    expect(report['invoiceTo'] - report['invoiceFrom'] + 1, count * 12);
    expect(report['late3'] as int, greaterThan(count * 30 ~/ 100));

    // التوليد مرة ثانية فوق الأولى: أرقام عدادات جديدة، والفواتير تكمل من بعد الأولى
    final second = await api.seedDemo(count: 20, parallel: 4, seed: 7);
    expect(second['problems'], isEmpty);
    expect(second['invoiceFrom'], report['invoiceTo'] + 1);

    // المسح يشيلها كلها
    final r = await pool.execute("SELECT count(*) FROM meters WHERE id LIKE 'DEMO-%'");
    expect(r.first[0], count + 20);
  }, timeout: const Timeout(Duration(minutes: 40)));
}
