// اختبارات السيرفر على قاعدة PostgreSQL حقيقية.
// تشغيل: DB_HOST=... DB_USER=... DB_PASSWORD=... DB_NAME=... dart test

import 'dart:convert';

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

late Pool<void> pool;
late Handler handler;

const jan = 'يناير 2026';
const feb = 'فبراير 2026';
var _op = 0;
String op() => 'op-test-${DateTime.now().microsecondsSinceEpoch}-${_op++}';

Future<(int, Map<String, dynamic>)> call(String method, String path,
    {Map<String, dynamic>? body, String? token}) async {
  final res = await handler(Request(
    method,
    Uri.parse('http://localhost$path'),
    body: body == null ? null : jsonEncode(body),
    headers: {
      'content-type': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
    },
  ));
  final text = await res.readAsString();
  return (res.statusCode, jsonDecode(text) as Map<String, dynamic>);
}

Future<String> login(Map<String, dynamic> body) async {
  final (s, j) = await call('POST', '/api/auth/login', body: body);
  expect(s, 200, reason: '$j');
  return j['token'] as String;
}

Future<Map<String, dynamic>> cmd(String token, String type, Map<String, dynamic> body,
    {int expectStatus = 200, String? opId}) async {
  final (s, j) = await call('POST', '/api/commands/$type',
      token: token, body: {'opId': opId ?? op(), ...body});
  expect(s, expectStatus, reason: '$type → $j');
  return j;
}

double h(num v) => riyalsToHalalas(v) / 100;

void main() {
  late String owner, admin, staff;
  late String meterId, meter2Id;

  setUpAll(() async {
    pool = openPool(DbConfig.fromEnv(), maxConnections: 12);
    await pool.execute('DROP SCHEMA public CASCADE');
    await pool.execute('CREATE SCHEMA public');
    await DawadiyaApi.bootstrap(pool, ownerPassword: 'owner-pass', seedTestAccounts: true);
    // موظف تجريبي داخل إعدادات المشروع
    final r = await pool.execute('SELECT doc::text FROM store_settings WHERE id = 1');
    final store = DawadiyaStore.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
    store.staffAccounts.add(StaffAccount(
        name: 'علي المحصل',
        employeeNumber: '1',
        username: 'ali',
        password: PasswordSecurityUtil.hashPassword('5555'),
        phone: '777000111'));
    final j = store.toJson()..['meters'] = [];
    await pool.execute(Sql.named('UPDATE store_settings SET doc = @d::jsonb WHERE id = 1'),
        parameters: {'d': jsonEncode(j)});
    handler = DawadiyaApi(pool, TokenSigner('test-secret-test-secret-test-secret-1234')).handler;
  });

  tearDownAll(() async => pool.close());

  test('رابط قاعدة البيانات السحابية (Neon) يُقرأ صحيحاً', () {
    final c = DbConfig.fromUrl(
        'postgresql://neondb_owner:p%40ss:w0rd@ep-cool-1.eu-central-1.aws.neon.tech/neondb?sslmode=require&channel_binding=require');
    expect(c.host, 'ep-cool-1.eu-central-1.aws.neon.tech');
    expect(c.port, 5432);
    expect(c.database, 'neondb');
    expect(c.username, 'neondb_owner');
    expect(c.password, 'p@ss:w0rd');
    expect(c.ssl, isTrue);
    final env = DbConfig.fromEnv({'DATABASE_URL': 'postgres://a:b@h:6543/d'});
    expect(env.port, 6543);
    expect(env.ssl, isFalse);
  });

  test('الدخول: المالك والمسؤول والموظف، والكلمة الخاطئة ترفض', () async {
    owner = await login({'type': 'admin', 'username': 'owner', 'password': 'owner-pass'});
    admin = await login({'type': 'admin', 'username': 'admin', 'password': '1234'});
    staff = await login({'type': 'staff', 'username': 'ali', 'password': '5555'});
    final (s, _) = await call('POST', '/api/auth/login',
        body: {'type': 'admin', 'username': 'owner', 'password': 'wrong'});
    expect(s, 401);
    final (s2, me) = await call('GET', '/api/me', token: owner);
    expect(s2, 200);
    expect(me['role'], 'owner');
  });

  test('بدون دخول أو برمز مزوّر: مرفوض', () async {
    expect((await call('GET', '/api/meters')).$1, 401);
    expect((await call('GET', '/api/meters', token: '$owner-x')).$1, 401);
  });

  test('قفل الحساب بعد 5 محاولات خاطئة لا يؤثر على غيره', () async {
    for (var i = 0; i < 5; i++) {
      await call('POST', '/api/auth/login',
          body: {'type': 'staff', 'username': 'ghost', 'password': 'x$i'});
    }
    final (s, j) = await call('POST', '/api/auth/login',
        body: {'type': 'staff', 'username': 'ghost', 'password': 'x'});
    expect(s, 429, reason: '$j');
    // الموظف الحقيقي يدخل عادي
    await login({'type': 'staff', 'username': 'ali', 'password': '5555'});
  });

  test('إضافة عداد: أرقام فقط، ولا تكرار، والموظف ممنوع', () async {
    final j = await cmd(owner, 'create_meter',
        {'meterNumber': '1001', 'clientName': 'محمد', 'openingBalance': 300});
    meterId = j['meter']['id'] as String;
    final j2 = await cmd(admin, 'create_meter', {'meterNumber': '1002', 'clientName': 'سالم'});
    meter2Id = j2['meter']['id'] as String;
    await cmd(owner, 'create_meter', {'meterNumber': '1001', 'clientName': 'x'}, expectStatus: 409);
    await cmd(owner, 'create_meter', {'meterNumber': '10a', 'clientName': 'x'}, expectStatus: 400);
    await cmd(staff, 'create_meter', {'meterNumber': '1003', 'clientName': 'x'}, expectStatus: 403);
    expect(j['meter']['doc'].containsKey('password'), isFalse);
  });

  test('سعر الوحدة من المسؤول يطبق على القراءات، وتكرار نفس العملية لا يتكرر', () async {
    await cmd(admin, 'set_unit_price', {'price': 150});
    final id = op();
    final r1 = await cmd(staff, 'record_reading',
        {'meterId': meterId, 'month': jan, 'reading': 10}, opId: id);
    expect(r1['replayed'], isFalse);
    final doc = r1['meter']['doc'] as Map<String, dynamic>;
    expect((doc['customMonthAmounts'] as Map)[jan], 1500);
    expect((doc['monthUnitPrices'] as Map)[jan], 150);
    expect(((doc['monthCollectors'] as Map)[jan] as Map)['name'], 'علي المحصل');
    final r2 = await cmd(staff, 'record_reading',
        {'meterId': meterId, 'month': jan, 'reading': 10}, opId: id);
    expect(r2['replayed'], isTrue);
    // قراءة أقل من السابقة مرفوضة
    await cmd(staff, 'record_reading', {'meterId': meterId, 'month': feb, 'reading': 5},
        expectStatus: 409);
  });

  test('السداد: الموظف ممنوع، والسداد الجزئي والزائد للمحفظة بدون ضياع هللة', () async {
    await cmd(staff, 'pay', {'meterId': meterId, 'amount': 100}, expectStatus: 403);
    // المستحق: يناير 1500 + رصيد سابق 300 = 1800
    final p1 = await cmd(admin, 'pay', {'meterId': meterId, 'amount': 700, 'month': jan});
    expect(p1['parts'][0]['key'], jan);
    final p2 = await cmd(admin, 'pay', {'meterId': meterId, 'amount': 1350.55});
    final m = MeterRecord.fromJson(
        {...(p2['meter']['doc'] as Map<String, dynamic>), 'password': ''});
    expect(m.remainingFor(jan), 0);
    expect(m.remainingFor(MeterRecord.kOpeningKey), 0);
    expect(m.walletBalance, 250.55); // 2050.55 - 1800
    // السداد من المحفظة أكثر من الرصيد مرفوض
    await cmd(admin, 'pay', {'meterId': meterId, 'amount': 999, 'fromWallet': true},
        expectStatus: 409);
  });

  test('عمليات متزامنة على نفس العداد: المجموع مضبوط بالهللة', () async {
    await cmd(admin, 'record_reading', {'meterId': meter2Id, 'month': jan, 'reading': 100});
    // 100 × 150 = 15000
    await Future.wait([
      for (var i = 0; i < 20; i++)
        cmd(admin, 'pay', {'meterId': meter2Id, 'amount': 10.05})
    ]);
    final (_, j) = await call('GET', '/api/meters/$meter2Id', token: admin);
    final m = MeterRecord.fromJson({...(j['meter'] as Map<String, dynamic>), 'password': ''});
    expect(m.paidForMonth(jan), 201.0);
    expect(m.remainingFor(jan), 14799.0);
  });

  test('العميل: يدخل برقم العداد والاسم، ويرى عداده فقط', () async {
    final (s, j) = await call('POST', '/api/auth/login', body: {
      'type': 'client',
      'meterNumber': '1001',
      'clientName': 'محمد',
      'password': '1111'
    });
    expect(s, 200, reason: '$j');
    expect(j['mustChangePassword'], isTrue);
    final client = j['token'] as String;
    expect((await call('GET', '/api/meters/$meterId', token: client)).$1, 200);
    expect((await call('GET', '/api/meters/$meter2Id', token: client)).$1, 403);
    expect((await call('GET', '/api/meters', token: client)).$1, 403);
    await cmd(client, 'pay', {'meterId': meterId, 'amount': 1}, expectStatus: 403);
    final (_, st) = await call('GET', '/api/settings', token: client);
    expect((st['settings'] as Map).containsKey('staffAccounts'), isFalse);
    expect((st['settings'] as Map)['defaultUnitPrice'], 150);
    // تغيير كلمة المرور
    await cmd(client, 'change_password', {'oldPassword': '1111', 'newPassword': '2468'});
    await login({'type': 'client', 'meterNumber': '1001', 'clientName': 'محمد', 'password': '2468'});
  });

  test('المزامنة: يرجع فقط العدادات المتغيرة بعد آخر رقم', () async {
    final (_, all) = await call('GET', '/api/meters', token: staff);
    final rev = all['rev'] as int;
    expect((all['meters'] as List).length, 2);
    final (_, none) = await call('GET', '/api/meters?since=$rev', token: staff);
    expect((none['meters'] as List), isEmpty);
    await cmd(staff, 'record_reading', {'meterId': meter2Id, 'month': feb, 'reading': 120});
    final (_, changed) = await call('GET', '/api/meters?since=$rev', token: staff);
    expect((changed['meters'] as List).single['id'], meter2Id);
  });

  test('الأرشفة للمالك فقط، والخروج يلغي الجلسة', () async {
    await cmd(admin, 'archive_meter', {'meterId': meter2Id}, expectStatus: 403);
    await cmd(owner, 'archive_meter', {'meterId': meter2Id});
    await cmd(staff, 'record_reading', {'meterId': meter2Id, 'month': 'مارس 2026', 'reading': 130},
        expectStatus: 409);
    final t = await login({'type': 'staff', 'username': 'ali', 'password': '5555'});
    expect((await call('POST', '/api/auth/logout', token: t)).$1, 200);
    expect((await call('GET', '/api/me', token: t)).$1, 401);
  });

  test('السجل: سليم، ولا يقبل التعديل، وأي تلاعب مباشر يُكشف', () async {
    final (s, v) = await call('GET', '/api/events/verify', token: owner);
    expect(s, 200);
    expect(v['ok'], isTrue, reason: '$v');
    expect((await call('GET', '/api/events/verify', token: admin)).$1, 403);
    // التعديل والحذف ممنوعان من القاعدة نفسها
    await expectLater(
        pool.execute("UPDATE events SET actor = 'x' WHERE id = 1"), throwsA(anything));
    await expectLater(pool.execute('DELETE FROM events WHERE id = 1'), throwsA(anything));
    // محاكاة شخص عطّل الحماية وعدّل مبلغاً: البصمة تكشفه
    await pool.execute('ALTER TABLE events DISABLE TRIGGER events_append_only');
    await pool.execute(
        "UPDATE events SET payload_text = replace(payload_text, '700', '7') WHERE type = 'pay'");
    await pool.execute('ALTER TABLE events ENABLE TRIGGER events_append_only');
    final (_, v2) = await call('GET', '/api/events/verify', token: owner);
    expect(v2['ok'], isFalse);
    expect(v2['brokenAt'], isNotNull);
  });
}
