// اختبار شامل: مكتبة التطبيق (ApiClient + الطابور + الدمج) مع السيرفر الحقيقي
// عبر الشبكة، على قاعدة PostgreSQL.

import 'dart:convert';
import 'dart:io';

import 'package:dawadiya_core/api_client.dart';
import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:test/test.dart';

void main() {
  late Pool<void> pool;
  late HttpServer server;
  late String base;

  setUpAll(() async {
    pool = openPool(DbConfig.fromEnv());
    await pool.execute('DROP SCHEMA public CASCADE');
    await pool.execute('CREATE SCHEMA public');
    await DawadiyaApi.bootstrap(pool, ownerPassword: 'owner-pass', seedTestAccounts: true);
    final r = await pool.execute('SELECT doc::text FROM store_settings WHERE id = 1');
    final store = DawadiyaStore.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
    store.staffAccounts.add(StaffAccount(
        name: 'علي', employeeNumber: '1', username: 'ali',
        password: PasswordSecurityUtil.hashPassword('5555'), phone: '700',
        passwordChanged: true));
    await pool.execute(Sql.named('UPDATE store_settings SET doc = @d::jsonb WHERE id = 1'),
        parameters: {'d': jsonEncode(store.toJson()..['meters'] = [])});
    final api = DawadiyaApi(pool, TokenSigner('e2e-secret-e2e-secret-e2e-secret-1234'));
    server = await io.serve(api.handler, InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
  });

  tearDownAll(() async {
    await server.close(force: true);
    await pool.close();
  });

  test('المسؤول: دخول، إضافة عداد بمعرّف التطبيق، قراءة، سداد عبر الطابور', () async {
    final api = DawadiyaApiClient('$base/');
    expect(await api.health(), isTrue);
    final bad = await api.login(type: 'admin', username: 'admin', password: 'x');
    expect(bad.ok, isFalse);
    expect(bad.error, isNotEmpty);
    final r = await api.login(type: 'admin', username: 'admin', password: '1234');
    expect(r.ok, isTrue, reason: r.error);
    expect(api.token, isNotNull);

    final outbox = SyncOutbox();
    outbox.add('set_unit_price', {'price': 150});
    outbox.add('create_meter', {
      'id': 'M-app-1',
      'meterNumber': '501',
      'clientName': 'أحمد',
      'zoneName': 'الوسطى',
      'password': PasswordSecurityUtil.hashPassword('4321'),
      'openingBalance': 100,
    }, meterId: 'M-app-1');
    outbox.add('record_reading', {'meterId': 'M-app-1', 'month': 'يناير 2026', 'reading': 7},
        meterId: 'M-app-1');
    outbox.add('pay', {'meterId': 'M-app-1', 'amount': 1200}, meterId: 'M-app-1');
    outbox.add('pay', {'meterId': 'M-app-1', 'amount': 500, 'fromWallet': true},
        meterId: 'M-app-1'); // أكثر من رصيد المحفظة: يُرفض ولا يوقف الطابور
    final rep = await outbox.flush(api);
    expect(rep.stoppedOffline, isFalse);
    expect(outbox.isEmpty, isTrue);
    expect(rep.outcomes.length, 5);
    expect(rep.outcomes.take(4).every((o) => o.result == OpResult.done), isTrue,
        reason: rep.outcomes.map((o) => o.response.error).join(' | '));
    expect(rep.outcomes.last.result, OpResult.rejected);

    // دمج نسخة السيرفر في القائمة المحلية
    final local = <MeterRecord>[];
    final doc = rep.outcomes[3].response.body['meter']['doc'] as Map<String, dynamic>;
    final m = ServerMerge.applyMeterDoc(local, doc);
    // 7 × 150 = 1050 + 100 رصيد سابق = 1150 ، دفع 1200 ← 50 للمحفظة
    expect(m.remainingFor('يناير 2026'), 0);
    expect(m.remainingFor(MeterRecord.kOpeningKey), 0);
    expect(m.walletBalance, 50);

    // العميل يدخل بكلمة المرور اللي أرسلها التطبيق مشفّرة
    final client = DawadiyaApiClient(base);
    final cr = await client.login(
        type: 'client', meterNumber: '501', clientName: 'أحمد', password: '4321');
    expect(cr.ok, isTrue, reason: cr.error);
    // على كلمة مؤقتة: الاسم والرقم بس، وبعد التغيير يشوف كل شي
    var me = await client.me();
    expect((me.body['meter'] as Map).containsKey('walletBalance'), isFalse);
    final pw = await client.command(
        'change_password', {'oldPassword': '4321', 'newPassword': '582047'}, opId: 'op-e2e-pw-1');
    expect(pw.ok, isTrue, reason: pw.error);
    me = await client.me();
    expect((me.body['meter'] as Map)['walletBalance'], 50);
  });

  test('انقطاع الشبكة: العمليات تبقى، وإعادة الإرسال لا تكرر الدفع', () async {
    final api = DawadiyaApiClient(base);
    await api.login(type: 'admin', username: 'admin', password: '1234');
    final token = api.token;

    // سيرفر وهمي مقفل = لا شبكة
    final offline = DawadiyaApiClient('http://127.0.0.1:9', token: token,
        timeout: const Duration(seconds: 3));
    final outbox = SyncOutbox();
    final op = outbox.add('pay', {'meterId': 'M-app-1', 'amount': 30}, meterId: 'M-app-1');
    final rep1 = await outbox.flush(offline);
    expect(rep1.stoppedOffline, isTrue);
    expect(outbox.length, 1);

    // الطابور يُحفظ ويُستعاد (مثلاً بعد إغلاق التطبيق)
    final restored = SyncOutbox.fromJson(jsonDecode(jsonEncode(outbox.toJson())));
    final rep2 = await restored.flush(api);
    expect(rep2.outcomes.single.result, OpResult.done);

    // نفس العملية تنرسل مرة ثانية (مثلاً وصل الرد متأخر): لا يتكرر الدفع
    final again = await api.command('pay', op.body, opId: op.opId);
    expect(again.ok, isTrue);
    expect(again.body['replayed'], isTrue);
    final m = await api.meter('M-app-1');
    expect((m.body['meter'] as Map)['walletBalance'], 80); // 50 + 30 مرة وحدة
  });

  test('الجلسة المنتهية توقف الطابور وتطلب الدخول', () async {
    final api = DawadiyaApiClient(base, token: 'bad.token.value');
    final outbox = SyncOutbox()..add('pay', {'meterId': 'M-app-1', 'amount': 1});
    final rep = await outbox.flush(api);
    expect(rep.needsLogin, isTrue);
    expect(outbox.length, 1);
  });

  test('الدمج: الإعدادات لا تكتب فوق أسرار الجهاز، والتعديلات غير المالية تُكتشف', () async {
    final api = DawadiyaApiClient(base);
    await api.login(type: 'admin', username: 'owner', password: 'owner-pass');
    final st = await api.settings();
    final local = DawadiyaStore()
      ..adminPassword = PasswordSecurityUtil.hashPassword('my-local-secret');
    final merged = ServerMerge.applySettings(local, st.body['settings'] as Map<String, dynamic>);
    expect(PasswordSecurityUtil.verifyPassword('my-local-secret', merged.adminPassword), isTrue);
    expect(merged.defaultUnitPrice, 150);
    expect(merged.staffAccounts.single.username, 'ali');

    final serverDoc = (await api.meter('M-app-1')).body['meter'] as Map<String, dynamic>;
    final localDoc = Map<String, dynamic>.from(serverDoc)
      ..['phone'] = '777'
      ..['walletBalance'] = 999999; // مالي: لا يُرسل أبداً بهذه الطريقة
    final diff = ServerMerge.changedFields(serverDoc, localDoc, ServerMerge.adminMeterKeys);
    expect(diff, {'phone': '777'});
  });
}
