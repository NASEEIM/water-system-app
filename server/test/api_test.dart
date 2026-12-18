// اختبارات السيرفر على قاعدة PostgreSQL حقيقية.
// تشغيل: DB_HOST=... DB_USER=... DB_PASSWORD=... DB_NAME=... dart test

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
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
        phone: '777000111', passwordChanged: true));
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
    // اسم غير موجود: ما ينحفظ له قفل، والقفل على الجهاز بعد 10 محاولات بأي أسماء
    for (var i = 0; i < 9; i++) {
      final (s, j) = await call('POST', '/api/auth/login', body: {
        'type': 'staff', 'username': 'ghost$i', 'password': 'x$i', 'deviceId': 'dev-bad',
        'deviceLabel': 'Test Phone',
      });
      expect(s, 401);
      // نفس رد الاسم الموجود بالضبط (ما ينكشف إن الاسم مو موجود)
      expect(j['error'], contains('متبقي ${9 - i < 4 ? 9 - i : 4}'));
    }
    var (s, j) = await call('POST', '/api/auth/login',
        body: {'type': 'staff', 'username': 'ghost', 'password': 'x', 'deviceId': 'dev-bad'});
    expect(s, 429, reason: '$j');
    expect(j['error'], contains('من هذا الجوال'));
    // حتى بكلمة صحيحة: الجهاز مقفل
    (s, j) = await call('POST', '/api/auth/login',
        body: {'type': 'staff', 'username': 'ali', 'password': '5555', 'deviceId': 'dev-bad'});
    expect(s, 429);
    final lr = await pool.execute("SELECT doc->'accountLocks' FROM store_settings WHERE id = 1");
    final locks = (lr.first[0] ?? {}) as Map;
    expect(locks.keys.any((k) => '$k'.startsWith('s:ghost')), isFalse);
    expect(locks.containsKey('d:dev-bad'), isTrue);

    // حساب موجود: يبيّن كم باقي قبل قفل الحساب (5)
    for (var i = 0; i < 2; i++) {
      (s, j) = await call('POST', '/api/auth/login',
          body: {'type': 'staff', 'username': 'ali', 'password': 'x$i', 'deviceId': 'dev-$i'});
      expect(j['error'], contains('متبقي ${4 - i}'), reason: '$j');
    }
    // الموظف الحقيقي يدخل عادي من جوال ثاني
    await login({'type': 'staff', 'username': 'ali', 'password': '5555', 'deviceId': 'dev-good'});
  });

  test('الجلسات: نفس الجوال ما يتكرر، والمالك ينهي جلسة، وإنهاء الجلسات الثانية', () async {
    await cmd(owner, 'save_staff', {
      'staff': {'name': 'جلسات', 'employeeNumber': '77', 'username': 'sessy', 'password': '7391', 'phone': '', 'isActive': true}
    });
    final a1 = await login({'type': 'staff', 'username': 'sessy', 'password': '7391',
        'deviceId': 'phone-A', 'deviceLabel': 'Samsung A54'});
    final a2 = await login({'type': 'staff', 'username': 'sessy', 'password': '7391',
        'deviceId': 'phone-A', 'deviceLabel': 'Samsung A54'});
    // الدخول الثاني من نفس الجوال يقفل الأول
    expect((await call('GET', '/api/me', token: a1)).$1, 401);
    expect((await call('GET', '/api/me', token: a2)).$1, 200);
    final b1 = await login({'type': 'staff', 'username': 'sessy', 'password': '7391',
        'deviceId': 'phone-B', 'deviceLabel': 'Redmi 12'});

    var (s, j) = await call('GET', '/api/sessions', token: owner);
    expect(s, 200, reason: '$j');
    final ali = (j['sessions'] as List).cast<Map>().where((x) => x['username'] == 'sessy').toList();
    expect(ali.where((x) => x['deviceId'] == 'phone-A').length, 1);
    expect(ali.any((x) => x['device'] == 'Redmi 12'), isTrue);
    expect((j['failures'] as List).isNotEmpty, isTrue);
    expect((j['sessions'] as List).cast<Map>().where((x) => x['current'] == true).length, 1);

    // العميل على كلمة مؤقتة ما يوصل للجلسات لين يغيّرها
    final cl = await login({'type': 'client', 'meterNumber': '1001', 'clientName': 'محمد',
        'password': '1111'}).catchError((_) => '');
    if (cl.isNotEmpty) expect((await call('GET', '/api/sessions', token: cl)).$1, 403);

    // إنهاء الخامل تلقائياً: المالك بس، وبمدد محددة
    (s, j) = await call('POST', '/api/sessions/idle', token: owner, body: {'days': 30});
    expect(s, 200, reason: '$j');
    expect(j['idleDays'], 30);
    expect((await call('POST', '/api/sessions/idle', token: owner, body: {'days': 3})).$1, 400);
    (s, j) = await call('GET', '/api/sessions', token: owner);
    expect(j['idleDays'], 30);
    expect((j['sessions'] as List).cast<Map>().every((x) => x.containsKey('online')), isTrue);
    await call('POST', '/api/sessions/idle', token: owner, body: {'days': 0});

    // الموظف ما ينهي جلسة المالك، والمالك ينهي جلسة الموظف
    final ownerSid = (j['sessions'] as List).cast<Map>().firstWhere((x) => x['current'] == true)['id'];
    expect((await call('POST', '/api/sessions/revoke', token: b1, body: {'id': ownerSid})).$1, 403);
    final bId = ali.firstWhere((x) => x['deviceId'] == 'phone-B')['id'];
    expect((await call('POST', '/api/sessions/revoke', token: owner, body: {'id': bId})).$1, 200);
    expect((await call('GET', '/api/me', token: b1)).$1, 401);

    // إنهاء كل الجلسات الثانية لنفس الحساب
    final c1 = await login({'type': 'staff', 'username': 'sessy', 'password': '7391', 'deviceId': 'phone-C'});
    (s, j) = await call('POST', '/api/sessions/revoke-others', token: c1, body: {});
    expect(s, 200);
    expect(j['revoked'], greaterThanOrEqualTo(1));
    expect((await call('GET', '/api/me', token: a2)).$1, 401);
    expect((await call('GET', '/api/me', token: c1)).$1, 200);
    // الموظف الأساسي ما تأثر
    expect((await call('GET', '/api/me', token: staff)).$1, 200);
  });

  test('إضافة عداد: أرقام فقط، ولا تكرار، والموظف ممنوع', () async {
    final j = await cmd(owner, 'create_meter',
        {'meterNumber': '1001', 'clientName': 'محمد', 'openingBalance': 300, 'password': '1111'});
    meterId = j['meter']['id'] as String;
    final j2 = await cmd(admin, 'create_meter',
        {'meterNumber': '1002', 'clientName': 'سالم', 'password': '7531'});
    // بدون كلمة مرور: تنحط المؤقتة الافتراضية 1111 (العميل يغيّرها أول دخول)
    final j9 = await cmd(admin, 'create_meter', {'meterNumber': '1009', 'clientName': 'y'});
    // نحذفه عشان باقي الاختبارات تعتمد على عددين
    await pool.execute(Sql.named('DELETE FROM meters WHERE id = @id'),
        parameters: {'id': j9['meter']['id']});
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
    // رد المحصّل بدون مبالغ، فنقرأ العداد من حساب الإدارة
    expect((r1['meter']['doc'] as Map).containsKey('customMonthAmounts'), isFalse);
    final doc = (await call('GET', '/api/meters/$meterId', token: admin)).$2['meter']
        as Map<String, dynamic>;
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
    // الأقدم أولاً: الرصيد السابق قبل يناير (حتى لو اختار يناير)
    final p1 = await cmd(admin, 'pay',
        {'meterId': meterId, 'amount': 700, 'month': jan, 'note': 'سدد عن طريق أخوه'});
    expect(p1['parts'][0]['key'], MeterRecord.kOpeningKey);
    expect(p1['parts'][1]['key'], jan);
    expect(jsonEncode(p1['meter']['doc']).contains('سدد عن طريق أخوه'), isTrue);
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
    // على كلمة مؤقتة: ما يشوف عداده لين يغيّرها
    expect((await call('GET', '/api/meters/$meterId', token: client)).$1, 403);
    expect((await call('GET', '/api/meters/$meter2Id', token: client)).$1, 403);
    expect((await call('GET', '/api/meters', token: client)).$1, 403);
    await cmd(client, 'pay', {'meterId': meterId, 'amount': 1}, expectStatus: 403);
    final (_, st) = await call('GET', '/api/settings', token: client);
    expect((st['settings'] as Map).containsKey('staffAccounts'), isFalse);
    expect((st['settings'] as Map)['defaultUnitPrice'], 150);
    // تغيير كلمة المرور
    await cmd(client, 'change_password', {'oldPassword': '1111', 'newPassword': '258036'});
    await login({'type': 'client', 'meterNumber': '1001', 'clientName': 'محمد', 'password': '258036'});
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
    await cmd(staff, 'archive_meter', {'meterId': meter2Id}, expectStatus: 403);
    await cmd(admin, 'archive_meter', {'meterId': meter2Id});
    await cmd(staff, 'record_reading', {'meterId': meter2Id, 'month': 'مارس 2026', 'reading': 130},
        expectStatus: 409);
    final t = await login({'type': 'staff', 'username': 'ali', 'password': '5555'});
    expect((await call('POST', '/api/auth/logout', token: t)).$1, 200);
    expect((await call('GET', '/api/me', token: t)).$1, 401);
  });

  test('تعديل بيانات العداد: الحقول المالية ممنوعة، والعميل يعدّل جواله فقط', () async {
    await cmd(admin, 'patch_meter', {
      'meterId': meterId,
      'fields': {'phone': '777123456', 'zoneName': 'الشمالية'}
    });
    await cmd(admin, 'patch_meter',
        {'meterId': meterId, 'fields': {'walletBalance': 99999}}, expectStatus: 403);
    await cmd(admin, 'patch_meter',
        {'meterId': meterId, 'fields': {'monthPayments': {}}}, expectStatus: 403);
    await cmd(staff, 'patch_meter',
        {'meterId': meterId, 'fields': {'phone': '1'}}, expectStatus: 403);
    final client = await login({'type': 'client', 'meterNumber': '1001', 'clientName': 'محمد', 'password': '258036'});
    await cmd(client, 'patch_meter', {'meterId': meterId, 'fields': {'email': 'm@x.com'}});
    await cmd(client, 'patch_meter',
        {'meterId': meterId, 'fields': {'zoneName': 'x'}}, expectStatus: 403);
    final (_, j) = await call('GET', '/api/meters/$meterId', token: admin);
    final doc = j['meter'] as Map<String, dynamic>;
    expect(doc['phone'], '777123456');
    expect(doc['email'], 'm@x.com');
    expect(doc['walletBalance'], 250.55);
  });

  test('إعدادات المشروع والموظفين والمسؤولين بالصلاحيات', () async {
    await cmd(admin, 'patch_settings', {
      'fields': {'debtAlertEnabled': true, 'debtAlertThreshold': 20000}
    });
    await cmd(admin, 'patch_settings',
        {'fields': {'adminPassword': 'x'}}, expectStatus: 403);
    await cmd(admin, 'patch_settings',
        {'fields': {'defaultUnitPrice': 1}}, expectStatus: 403);
    await cmd(admin, 'save_staff', {
      'staff': {'name': 'سعيد', 'employeeNumber': '2', 'username': 'saeed', 'password': '7777', 'phone': '', 'isActive': true}
    });
    await login({'type': 'staff', 'username': 'saeed', 'password': '7777'});
    await cmd(admin, 'delete_staff', {'username': 'saeed'}, expectStatus: 403);
    await cmd(owner, 'delete_staff', {'username': 'saeed'});
    final (s, _) = await call('POST', '/api/auth/login',
        body: {'type': 'staff', 'username': 'saeed', 'password': '7777'});
    expect(s, 401);
    await cmd(owner, 'save_admin', {
      'admin': {'id': 'ADM2', 'name': 'خالد', 'username': 'khaled', 'password': '8888', 'phone': '', 'isActive': true}
    });
    final k = await login({'type': 'admin', 'username': 'khaled', 'password': '8888'});
    // أول دخول: يغيّر كلمته المؤقتة قبل أي تعديل
    await cmd(k, 'save_admin', {
      'admin': {'id': 'ADM2', 'name': 'خالد علي', 'username': 'khaled', 'phone': '7'}
    }, expectStatus: 403);
    await cmd(k, 'change_password', {'oldPassword': '8888', 'newPassword': 'khaled-8'});
    await cmd(k, 'save_admin', {
      'admin': {'id': 'ADM2', 'name': 'خالد علي', 'username': 'hacker', 'password': '1', 'phone': '7', 'isActive': true}
    });
    await login({'type': 'admin', 'username': 'khaled', 'password': 'khaled-8'});
    final (_, st) = await call('GET', '/api/settings', token: owner);
    final set = st['settings'] as Map<String, dynamic>;
    expect(set['debtAlertThreshold'], 20000);
    expect((set['adminAccounts'] as List).any((a) => a['name'] == 'خالد علي'), isTrue);
    expect(set.containsKey('adminPassword'), isFalse);
  });

  test('طلب شحن المحفظة: العميل يرسل، والمسؤول يعتمد مرة وحدة بس', () async {
    final client = await login({'type': 'client', 'meterNumber': '1001', 'clientName': 'محمد', 'password': '258036'});
    final before = (await call('GET', '/api/meters/$meterId', token: admin)).$2['meter']['walletBalance'] as num;
    final r = await cmd(client, 'submit_deposit', {
      'id': 'DEP-test-1',
      'amount': 500.25,
      'channel': 'الكريمي',
      'receiptLabel': 'TX-991',
      'imageBase64': base64Encode([1, 2, 3, 4]),
    });
    expect(r['deposit']['status'], 'قيد المراجعة');
    final (_, list) = await call('GET', '/api/deposits', token: admin);
    expect((list['deposits'] as List).first['hasImage'], isTrue);
    expect((await call('GET', '/api/deposits', token: staff)).$1, 403);
    await cmd(client, 'confirm_deposit', {'depositId': 'DEP-test-1'}, expectStatus: 403);
    final ok = await cmd(admin, 'confirm_deposit', {'depositId': 'DEP-test-1'});
    expect(h(ok['meter']['doc']['walletBalance'] as num), h(before + 500.25));
    await cmd(admin, 'confirm_deposit', {'depositId': 'DEP-test-1'}, expectStatus: 409);
    await cmd(admin, 'reject_deposit', {'depositId': 'DEP-test-1'}, expectStatus: 409);
  });

  test('إيصال واحد ما ينحسب مرتين، والمبالغ بالهللة، وحد للطلبات المنتظرة', () async {
    final client = await login({'type': 'client', 'meterNumber': '1001', 'clientName': 'محمد', 'password': '258036'});
    // نفس رقم الإيصال (حتى بمسافات وحروف مختلفة) على نفس الوسيلة: مرفوض
    await cmd(client, 'submit_deposit',
        {'id': 'DEP-dup-1', 'amount': 100, 'channel': 'الكريمي', 'receiptLabel': 'tx-991'},
        expectStatus: 409);
    await cmd(client, 'submit_deposit',
        {'id': 'DEP-dup-2', 'amount': 100, 'channel': 'الكريمي', 'receiptLabel': ' tx-991 '},
        expectStatus: 409);
    // نفس الرقم على وسيلة ثانية مسموح
    await cmd(client, 'submit_deposit',
        {'id': 'DEP-dup-3', 'amount': 100, 'channel': 'جيب', 'receiptLabel': 'TX-991'});
    // إعادة إرسال نفس الطلب (ضعف الشبكة) ما يتكرر
    final again = await cmd(client, 'submit_deposit',
        {'id': 'DEP-dup-3', 'amount': 100, 'channel': 'جيب', 'receiptLabel': 'TX-991'});
    expect(again['deposit']['id'], 'DEP-dup-3');
    // مبالغ غلط
    await cmd(client, 'submit_deposit',
        {'id': 'DEP-bad-1', 'amount': 10.005, 'channel': 'جيب', 'receiptLabel': 'B1'},
        expectStatus: 400);
    await cmd(client, 'submit_deposit',
        {'id': 'DEP-bad-2', 'amount': 99999999, 'channel': 'جيب', 'receiptLabel': 'B2'},
        expectStatus: 400);
    // حد 5 طلبات منتظرة
    for (var i = 0; i < 4; i++) {
      await cmd(client, 'submit_deposit',
          {'id': 'DEP-lim-$i', 'amount': 10, 'channel': 'جيب', 'receiptLabel': 'LIM-$i'});
    }
    await cmd(client, 'submit_deposit',
        {'id': 'DEP-lim-9', 'amount': 10, 'channel': 'جيب', 'receiptLabel': 'LIM-9'},
        expectStatus: 429);
    // الرفض يحرر رقم الإيصال
    await cmd(admin, 'reject_deposit', {'depositId': 'DEP-dup-3', 'note': 'تجربة'});
    for (var i = 0; i < 4; i++) {
      await cmd(admin, 'reject_deposit', {'depositId': 'DEP-lim-$i'});
    }
    await cmd(client, 'submit_deposit',
        {'id': 'DEP-dup-4', 'amount': 100, 'channel': 'جيب', 'receiptLabel': 'TX-991'});
    await cmd(admin, 'reject_deposit', {'depositId': 'DEP-dup-4'});
    // سداد بأكثر من رقمين بعد الفاصلة: مرفوض
    await cmd(admin, 'pay', {'meterId': meterId, 'amount': 1.001}, expectStatus: 400);
  });

  test('طلب كبير جداً ينرفض قبل ما يملي الذاكرة', () async {
    final big = 'x' * (700 * 1024);
    final (s, _) = await call('POST', '/api/auth/login', body: {'type': 'client', 'password': big});
    expect(s, 413);
  });

  test('إلغاء دفعات شهر للمالك والمسؤول (مو الموظف)، والاستعادة من الأرشيف', () async {
    await cmd(staff, 'cancel_month_payments', {'meterId': meter2Id, 'month': jan}, expectStatus: 403);
    final c = await cmd(owner, 'cancel_month_payments', {'meterId': meter2Id, 'month': jan});
    final m = MeterRecord.fromJson({...(c['meter']['doc'] as Map<String, dynamic>), 'password': ''});
    expect(m.paidForMonth(jan), 0);
    expect(m.remainingFor(jan), 15000);
    await cmd(owner, 'restore_meter', {'meterId': meter2Id});
    await cmd(staff, 'record_reading', {'meterId': meter2Id, 'month': 'مارس 2026', 'reading': 130});
  });

  test('تبديل العداد عبر السيرفر بنفس قواعد التطبيق', () async {
    await cmd(admin, 'replace_meter', {
      'meterId': meterId, 'fromMonth': feb, 'newDeviceSerial': 'SN-2',
      'startReading': 0, 'oldMeterUnreadable': true, 'note': 'قصير'
    }, expectStatus: 409);
    final r = await cmd(admin, 'replace_meter', {
      'meterId': meterId, 'fromMonth': feb, 'newDeviceSerial': 'SN-2',
      'startReading': 0, 'oldFinalReading': 14
    });
    expect((r['meter']['doc']['meterCarryOverConsumption'] as Map)[feb], 4);
    final rr = await cmd(staff, 'record_reading', {'meterId': meterId, 'month': feb, 'reading': 6});
    // (14-10) + (6-0) = 10 وحدات × 150
    expect((rr['meter']['doc'] as Map).containsKey('customMonthAmounts'), isFalse);
    final full = (await call('GET', '/api/meters/$meterId', token: admin)).$2['meter'] as Map;
    expect((full['customMonthAmounts'] as Map)[feb], 1500);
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

  test('أول دخول: كل حساب جديد لازم يغيّر كلمته المؤقتة قبل أي عملية', () async {
    // موظف جديد بكلمة مؤقتة من المسؤول
    await cmd(admin, 'save_staff', {
      'staff': {'name': 'سعيد', 'username': 'saeed', 'password': '8642', 'passwordChanged': true},
    });
    var (s, j) = await call('POST', '/api/auth/login',
        body: {'type': 'staff', 'username': 'saeed', 'password': '8642'});
    expect(s, 200, reason: '$j');
    expect(j['mustChangePassword'], isTrue, reason: 'العلامة من التطبيق ما تتجاوز الإجبار');
    final st = j['token'] as String;
    await cmd(st, 'record_reading', {'meterId': meter2Id, 'month': 'أبريل 2026', 'reading': 200},
        expectStatus: 403);
    await cmd(st, 'change_password', {'oldPassword': '8642', 'newPassword': '1234'},
        expectStatus: 400); // كلمة معروفة
    await cmd(st, 'change_password', {'oldPassword': '8642', 'newPassword': '8642'},
        expectStatus: 400); // نفس المؤقتة
    await cmd(st, 'change_password', {'oldPassword': '8642', 'newPassword': 'saeed-77'});
    final ok = await cmd(st, 'record_reading', {'meterId': meter2Id, 'month': 'أبريل 2026', 'reading': 200});
    expect(ok['ok'], isTrue);
    (s, j) = await call('POST', '/api/auth/login',
        body: {'type': 'staff', 'username': 'saeed', 'password': 'saeed-77'});
    expect(j['mustChangePassword'], isFalse);

    // تعديل اسم الموظف من جوال المسؤول (بدون كلمة) ما يرجّع الكلمة ولا الإجبار
    await cmd(admin, 'save_staff', {
      'staff': {'name': 'سعيد علي', 'username': 'saeed', 'password': ''},
    });
    (s, j) = await call('POST', '/api/auth/login',
        body: {'type': 'staff', 'username': 'saeed', 'password': 'saeed-77'});
    expect(s, 200);
    expect(j['mustChangePassword'], isFalse);

    // المسؤول يعيد تعيين كلمته: ترجع مؤقتة
    await cmd(admin, 'save_staff', {
      'staff': {'name': 'سعيد علي', 'username': 'saeed', 'password': '9753'},
    });
    (s, j) = await call('POST', '/api/auth/login',
        body: {'type': 'staff', 'username': 'saeed', 'password': '9753'});
    expect(j['mustChangePassword'], isTrue);

    // مسؤول جديد من المالك
    await cmd(owner, 'save_admin', {
      'admin': {'id': 'ADM-3', 'name': 'ناصر', 'username': 'nasser', 'password': 'temp-55'},
    });
    (s, j) = await call('POST', '/api/auth/login',
        body: {'type': 'admin', 'username': 'nasser', 'password': 'temp-55'});
    expect(j['mustChangePassword'], isTrue);
    await cmd(j['token'] as String, 'set_unit_price', {'price': 150}, expectStatus: 403);
  });

  test('ما فيه أي كلمة مرور جاهزة في البيانات الجديدة', () async {
    expect(DawadiyaStore().adminPassword, isEmpty);
    expect(DawadiyaStore().adminAccounts, isEmpty);
    expect((DawadiyaStore()..ensureOwnerAndDefaultAdmin()).adminAccounts, isEmpty);
    expect(DawadiyaStore().adminTwoFactorPin, isEmpty);
    expect(DawadiyaStore.isKnownDefault(PasswordSecurityUtil.default1234), isTrue);
    expect(DawadiyaStore.isKnownDefault(PasswordSecurityUtil.hashPassword('x-9-q')), isFalse);
  });

  test('صور الصيانة: ترتفع مع المصروف، والمسؤول والمالك يشوفونها من أي جوال', () async {
    Future<(int, List<int>)> img(String id, String token) async {
      final res = await handler(Request('GET', Uri.parse('http://localhost/api/expense-images/$id'),
          headers: {'authorization': 'Bearer $token'}));
      return (res.statusCode, await res.read().expand((x) => x).toList());
    }

    final exp = {
      'id': 'EXP-img-1', 'itemName': 'مضخة', 'amount': 950.5, 'monthKey': jan, 'createdAt': '',
      'replacedPartsImages': ['srv:IMG-part-1'], 'maintenanceInvoiceImages': ['srv:IMG-inv-1'],
    };
    await cmd(admin, 'save_expense', {'expense': exp});
    final part = List<int>.generate(3000, (i) => i % 251);
    await cmd(admin, 'upload_expense_image',
        {'id': 'IMG-part-1', 'expenseId': 'EXP-img-1', 'imageBase64': base64Encode(part)});
    await cmd(admin, 'upload_expense_image',
        {'id': 'IMG-inv-1', 'expenseId': 'EXP-img-1', 'imageBase64': base64Encode([9, 9, 9])});
    // المالك يفتحها من جواله
    var (s, bytes) = await img('IMG-part-1', owner);
    expect(s, 200);
    expect(bytes, part);
    expect((await img('IMG-part-1', staff)).$1, 403);
    // لمصروف غير موجود أو كبيرة جداً: مرفوض
    await cmd(admin, 'upload_expense_image',
        {'id': 'IMG-x-1', 'expenseId': 'EXP-none', 'imageBase64': base64Encode([1])},
        expectStatus: 404);
    await cmd(admin, 'upload_expense_image',
        {'id': 'IMG-big-1', 'expenseId': 'EXP-img-1', 'imageBase64': base64Encode(List.filled(950 * 1024, 1))},
        expectStatus: 413);
    await cmd(staff, 'upload_expense_image',
        {'id': 'IMG-st-1', 'expenseId': 'EXP-img-1', 'imageBase64': base64Encode([1])},
        expectStatus: 403);
    // نشيل صورة الفاتورة من المصروف: تنحذف من السيرفر
    await cmd(admin, 'save_expense', {'expense': {...exp, 'maintenanceInvoiceImages': []}});
    expect((await img('IMG-inv-1', owner)).$1, 404);
    expect((await img('IMG-part-1', owner)).$1, 200);
    // حذف المصروف يحذف صوره
    await cmd(owner, 'delete_expense', {'id': 'EXP-img-1'});
    expect((await img('IMG-part-1', owner)).$1, 404);
  });

  test('التحديث الفوري: الجوال الثاني يدري بالتغيير خلال لحظة', () async {
    var (s, j) = await call('GET', '/api/changes?since=', token: admin);
    expect(s, 200);
    final token = j['token'] as String;
    // ما فيه تغيير: ينتظر ويرجع بدون تغيير
    final sw = Stopwatch()..start();
    (s, j) = await call('GET', '/api/changes?since=$token&wait=1', token: admin);
    expect(j['changed'], isFalse);
    expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(900));
    // جوال ينتظر، وجوال ثاني يضيف عداد: الأول يرجع فوراً
    sw.reset();
    final waiting = call('GET', '/api/changes?since=$token&wait=20', token: owner);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await cmd(admin, 'create_meter',
        {'meterNumber': '7001', 'clientName': 'فوري', 'password': '5813'});
    final (s2, j2) = await waiting;
    expect(s2, 200);
    expect(j2['changed'], isTrue);
    expect(sw.elapsedMilliseconds, lessThan(5000));
    expect((await call('GET', '/api/changes?since=x')).$1, 401);
  });

  test('تنبيه العملاء: للكل أو المنطقة أو المربع، والمسؤول ما يشوف تحركات المالك', () async {
    await cmd(admin, 'create_meter', {
      'meterNumber': '7002', 'clientName': 'شمالي', 'password': '5813',
      'zoneName': 'الشرقية', 'squareName': 'A',
    });
    Map<String, dynamic> ann(String id, String audience,
            {String zone = '', String square = '', bool toStaff = false}) =>
        {
          'id': id, 'kind': 'outage', 'title': 'انقطاع $id', 'body': 'عطل في المضخة',
          'audience': audience, 'zone': zone, 'square': square, 'toStaff': toStaff,
          'createdAt': DateTime.now().toUtc().toIso8601String(),
        };
    await cmd(owner, 'save_announcement', {'announcement': ann('ANN-all', 'all', toStaff: true)});
    await cmd(admin, 'save_announcement',
        {'announcement': ann('ANN-zone', 'zone', zone: 'الشرقية')});
    await cmd(admin, 'save_announcement',
        {'announcement': ann('ANN-sqB', 'square', zone: 'الشرقية', square: 'B')});
    await cmd(admin, 'save_announcement',
        {'announcement': ann('ANN-bad', 'zone')}, expectStatus: 400);
    await cmd(staff, 'save_announcement',
        {'announcement': ann('ANN-st', 'all')}, expectStatus: 403);

    Future<List<String>> ids(String token) async {
      final (s, j) = await call('GET', '/api/announcements', token: token);
      expect(s, 200);
      return [for (final a in j['announcements'] as List) (a as Map)['id'] as String];
    }

    final north = await login(
        {'type': 'client', 'meterNumber': '7002', 'clientName': 'شمالي', 'password': '5813'});
    final other = await login(
        {'type': 'client', 'meterNumber': '1001', 'clientName': 'محمد', 'password': '258036'});
    expect(await ids(north), unorderedEquals(['ANN-all', 'ANN-zone']));
    expect(await ids(other), ['ANN-all']);
    expect(await ids(staff), ['ANN-all']);
    // العميل ما يشوف مين كتب التنبيه، والمسؤول يشوف «الإدارة» بدل المالك
    final (_, cj) = await call('GET', '/api/announcements', token: north);
    expect(((cj['announcements'] as List).first as Map).containsKey('createdBy'), isFalse);
    final (_, aj) = await call('GET', '/api/announcements', token: admin);
    final byAdmin = {
      for (final a in aj['announcements'] as List) (a as Map)['id']: a['createdBy']
    };
    expect(byAdmin['ANN-all'], 'الإدارة');
    expect(byAdmin['ANN-zone'], 'المسؤول: المسؤول');

    await cmd(admin, 'end_announcement', {'id': 'ANN-zone'});
    expect(await ids(north), ['ANN-all']);

    // سجل العمليات: المسؤول ما يشوف عمليات المالك، والمالك يشوف الكل
    final (_, ea) = await call('GET', '/api/events?limit=500', token: admin);
    expect((ea['events'] as List).any((e) => (e as Map)['role'] == 'owner'), isFalse);
    final (_, eo) = await call('GET', '/api/events?limit=500', token: owner);
    expect((eo['events'] as List).any((e) => (e as Map)['role'] == 'owner'), isTrue);

    // فلترة بالنوع، وعدد كل نوع في الفترة
    final (_, ef) = await call('GET', '/api/events?types=save_announcement,end_announcement', token: owner);
    final types = {for (final e in ef['events'] as List) (e as Map)['type']};
    expect(types, {'save_announcement', 'end_announcement'});
    final counts = ef['counts'] as Map;
    expect((counts['end_announcement'] as num) >= 1, isTrue);
    expect((counts['save_announcement'] as num) >= 2, isTrue);
    expect(((ef['events'] as List).first as Map)['atIso'], isA<String>());
    // فترة في المستقبل: ما فيه شي
    final future = DateTime.now().toUtc().add(const Duration(days: 2)).toIso8601String();
    final (_, ez) = await call('GET', '/api/events?from=$future', token: owner);
    expect(ez['events'], isEmpty);
    expect(ez['counts'], isEmpty);
    // البحث
    final (_, eq) = await call('GET', '/api/events?q=ANN-zone', token: owner);
    expect((eq['events'] as List).isNotEmpty, isTrue);
    expect((eq['events'] as List).every((e) => jsonEncode(e).contains('ANN-zone')), isTrue);
  });

  test('تحديث التطبيق: GitHub يرفع، المالك ينشر، والكل ينزّل الملف مباشرة', () async {
    final key = 'release-key-0123456789';
    final h2 = DawadiyaApi(pool, TokenSigner('test-secret-test-secret-test-secret-1234'),
            releaseUploadToken: key)
        .handler;
    final apk = [0x50, 0x4B, 3, 4, ...List<int>.generate(5000, (i) => i % 256)];
    Future<Response> upload(int code, {String? k, List<int>? body}) async => h2(Request(
          'POST', Uri.parse('http://localhost/api/releases'),
          body: body ?? apk,
          headers: {
            'x-upload-token': k ?? key, 'x-version-code': '$code', 'x-version-name': '1.0.$code',
          },
        ));
    expect((await upload(50, k: 'wrong-key-wrong-key-xx')).statusCode, 401);
    expect((await handler(Request('POST', Uri.parse('http://localhost/api/releases'),
            body: apk, headers: {'x-upload-token': key, 'x-version-code': '50', 'x-version-name': 'x'})))
        .statusCode, 401, reason: 'بدون مفتاح في السيرفر: الرفع مقفل');
    expect((await upload(50, body: List.filled(2000, 1))).statusCode, 400);
    expect((await upload(50)).statusCode, 200);
    expect((await upload(51)).statusCode, 200);

    // قبل النشر: ما فيه تحديث، والملف ما ينزل
    var (s, j) = await call('GET', '/api/app/latest');
    expect(j['versionCode'], 0);
    expect((await handler(Request('GET', Uri.parse('http://localhost/api/app/apk/50')))).statusCode, 404);

    await cmd(admin, 'publish_release', {'versionCode': 50}, expectStatus: 403);
    await cmd(owner, 'publish_release', {'versionCode': 50, 'notes': 'تحسينات'});
    (s, j) = await call('GET', '/api/app/latest');
    expect(j['versionCode'], 50);
    expect(j['forced'], isFalse);
    expect(j['minVersionCode'], 0);
    final info = AppReleaseInfo.fromJson(j);
    expect(info.isNewerThan(49), isTrue);
    expect(info.mustUpdate(49), isFalse);

    final res = await handler(Request('GET', Uri.parse('http://localhost/api/app/apk/50')));
    expect(res.statusCode, 200);
    expect(res.headers['content-type'], 'application/vnd.android.package-archive');
    final got = await res.read().expand((x) => x).toList();
    expect(got, apk);
    expect(j['sha256'], sha256.convert(apk).toString());

    // التكملة بعد انقطاع النت: يرجع الباقي بس
    final part = await handler(Request('GET', Uri.parse('http://localhost/api/app/apk/50'),
        headers: {'range': 'bytes=10-'}));
    expect(part.statusCode, 206);
    expect(part.headers['content-range'], 'bytes 10-${apk.length - 1}/${apk.length}');
    expect(await part.read().expand((x) => x).toList(), apk.sublist(10));
    final bad = await handler(Request('GET', Uri.parse('http://localhost/api/app/apk/50'),
        headers: {'range': 'bytes=${apk.length + 5}-'}));
    expect(bad.statusCode, 416);

    // نشر إجباري للأحدث
    await cmd(owner, 'publish_release', {'versionCode': 51, 'forced': true});
    (s, j) = await call('GET', '/api/app/latest');
    expect(j['versionCode'], 51);
    expect(AppReleaseInfo.fromJson(j).mustUpdate(50), isTrue);
    expect(AppReleaseInfo.fromJson(j).mustUpdate(51), isFalse);
    final (ls, lj) = await call('GET', '/api/releases', token: owner);
    expect(ls, 200);
    expect((lj['releases'] as List).length, 2);
    expect((await call('GET', '/api/releases', token: admin)).$1, 403);
    await cmd(owner, 'unpublish_release', {'versionCode': 51});
    (s, j) = await call('GET', '/api/app/latest');
    expect(j['versionCode'], 50);

    // أرشفة وحذف: المنشورة ما تنأرشف ولا تنحذف
    await cmd(owner, 'archive_release', {'versionCode': 50}, expectStatus: 409);
    await cmd(owner, 'delete_release', {'versionCode': 50}, expectStatus: 409);
    await cmd(admin, 'archive_release', {'versionCode': 51}, expectStatus: 403);
    await cmd(owner, 'archive_release', {'versionCode': 51});
    var (_, rl) = await call('GET', '/api/releases', token: owner);
    expect((rl['releases'] as List).cast<Map>().firstWhere((r) => r['versionCode'] == 51)['status'],
        'archived');
    await cmd(owner, 'publish_release', {'versionCode': 51}, expectStatus: 200);
    await cmd(owner, 'unpublish_release', {'versionCode': 51});
    await cmd(owner, 'delete_release', {'versionCode': 51});
    (_, rl) = await call('GET', '/api/releases', token: owner);
    expect((rl['releases'] as List).length, 1);
    expect((await handler(Request('GET', Uri.parse('http://localhost/api/app/apk/51')))).statusCode, 404);
  });

  test('نسخة الويندوز: GitHub يرفع، وصفحة التحميل تنزّلها، ونخلي آخر 3', () async {
    final key = 'release-key-0123456789';
    final h2 = DawadiyaApi(pool, TokenSigner('test-secret-test-secret-test-secret-1234'),
            releaseUploadToken: key)
        .handler;
    List<int> exe(int seed) => [0x4D, 0x5A, ...List<int>.generate(6000, (i) => (i + seed) % 256)];
    Future<Response> upload(int code, List<int> body, {String? k}) async => h2(Request(
          'POST', Uri.parse('http://localhost/api/releases/windows'),
          body: body,
          headers: {
            'x-upload-token': k ?? key, 'x-version-code': '$code', 'x-version-name': '1.0.$code',
            'x-signature': 'c2lnLSRjb2Rl',
          },
        ));
    // قبل أي رفع: زر الكمبيوتر يفتح نسخة المتصفح
    var page = await (await h2(Request('GET', Uri.parse('http://localhost/download')))).readAsString();
    expect(page, contains('href="/web/" target="_blank" rel="noopener" data-t="p"'));
    expect((await h2(Request('GET', Uri.parse('http://localhost/api/app/windows')))).statusCode, 404);

    expect((await upload(5, exe(1), k: 'wrong-key-wrong-key-xx')).statusCode, 401);
    expect((await upload(5, [0x50, 0x4B, ...List.filled(6000, 1)])).statusCode, 400, reason: 'مو ملف ويندوز');
    for (final c in [5, 6, 7, 8]) {
      expect((await upload(c, exe(c))).statusCode, 200);
    }
    // ترتفع «جاهزة»: ما تنزل للناس لين المالك ينشرها
    expect((await h2(Request('GET', Uri.parse('http://localhost/api/app/windows')))).statusCode, 404);
    await cmd(admin, 'publish_windows', {'versionCode': 8}, expectStatus: 403);
    await cmd(owner, 'publish_windows', {'versionCode': 8});
    await cmd(owner, 'archive_windows', {'versionCode': 8}, expectStatus: 404); // المنشورة ما تتأرشف
    await cmd(owner, 'archive_windows', {'versionCode': 7});
    await cmd(owner, 'unarchive_windows', {'versionCode': 7});
    final r = await h2(Request('GET', Uri.parse('http://localhost/api/app/windows')));
    expect(r.statusCode, 200);
    expect(r.headers['content-disposition'], contains('Dawadiya-Setup-1.0.8.exe'));
    expect(await r.read().expand((x) => x).toList(), exe(8));
    final lt = await h2(Request('GET', Uri.parse('http://localhost/api/app/windows/latest')));
    final lj = jsonDecode(await lt.readAsString()) as Map<String, dynamic>;
    expect(lj['versionCode'], 8);
    expect(lj['versionName'], '1.0.8');
    expect(lj['sha256'], isNotEmpty);
    expect(lj['sig'], 'c2lnLSRjb2Rl', reason: 'الختم يوصل للبرنامج');
    expect(lj['forced'], isA<bool>(), reason: 'إجباري الويندوز يتبع إجباري الأندرويد');
    // تكملة بعد انقطاع (Range) من نسخة القرص
    final part = await h2(Request('GET', Uri.parse('http://localhost/api/app/windows'),
        headers: {'range': 'bytes=100-199'}));
    expect(part.statusCode, 206);
    expect(part.headers['content-range'], 'bytes 100-199/${exe(8).length}');
    expect(await part.read().expand((x) => x).toList(), exe(8).sublist(100, 200));
    final again = await h2(Request('GET', Uri.parse('http://localhost/api/app/windows')));
    expect(await again.read().expand((x) => x).toList(), exe(8), reason: 'ثاني تحميل من القرص نفس الملف');
    // الرابط الرئيسي = صفحة التحميل
    final root = await h2(Request('GET', Uri.parse('http://localhost/')));
    expect(root.statusCode, 200);
    expect(await root.readAsString(), contains('تحميل للكمبيوتر'));
    final n = await pool.execute('SELECT count(*) FROM desktop_releases');
    expect(n.first[0], 3);
    page = await (await h2(Request('GET', Uri.parse('http://localhost/download')))).readAsString();
    expect(page, contains('href="/api/app/windows"'));
    expect(page, contains('الإصدار 1.0.8'));
  });

  test('تحديث التطبيق: نسخة لكل نوع معالج، والجوال ياخذ نسخته', () async {
    final key = 'release-key-0123456789';
    final h2 = DawadiyaApi(pool, TokenSigner('test-secret-test-secret-test-secret-1234'),
            releaseUploadToken: key)
        .handler;
    List<int> apkOf(int seed) => [0x50, 0x4B, 3, 4, ...List<int>.generate(3000, (i) => (i + seed) % 256)];
    final a64 = apkOf(1), a32 = apkOf(2);
    Future<Response> upload(String abi, List<int> body) async => h2(Request(
          'POST', Uri.parse('http://localhost/api/releases'),
          body: body,
          headers: {
            'x-upload-token': key, 'x-version-code': '60', 'x-version-name': '1.0.60', 'x-abi': abi,
          },
        ));
    expect((await upload('mips', a64)).statusCode, 400);
    expect((await upload('armeabi-v7a', a32)).statusCode, 200);
    expect((await upload('arm64-v8a', a64)).statusCode, 200);
    await cmd(owner, 'publish_release', {'versionCode': 60});

    Future<List<int>> get(String q) async {
      final r = await handler(Request('GET', Uri.parse('http://localhost/api/app/apk/60$q')));
      expect(r.statusCode, 200);
      return r.read().expand((x) => x).toList();
    }

    expect(await get('?abi=armeabi-v7a'), a32);
    expect(await get('?abi=arm64-v8a'), a64);
    expect(await get(''), a64, reason: 'النسخ القديمة بدون نوع: 64 بت');
    var (_, j) = await call('GET', '/api/app/latest?abi=armeabi-v7a');
    expect(j['versionCode'], 60);
    expect(j['sha256'], sha256.convert(a32).toString());
    expect(j['size'], a32.length);
    (_, j) = await call('GET', '/api/app/latest');
    expect(j['sha256'], sha256.convert(a64).toString());
    final (_, rl) = await call('GET', '/api/releases', token: owner);
    expect((rl['releases'] as List).cast<Map>().firstWhere((r) => r['versionCode'] == 60)['size'],
        a64.length);
    await cmd(owner, 'unpublish_release', {'versionCode': 60});
    await cmd(owner, 'delete_release', {'versionCode': 60});
  });

  test('الأرشيف للمالك بس، والحذف النهائي بتأكيد، ومسح بيانات التجربة', () async {
    final j = await cmd(admin, 'create_meter',
        {'id': 'M-del-1', 'meterNumber': '8001', 'clientName': 'للحذف', 'password': '5813'});
    expect(j['meter']['id'], 'M-del-1');
    var (_, list) = await call('GET', '/api/meters?since=0&v=2', token: admin);
    final rev0 = list['rev'] as int;

    // حذف عداد غير مؤرشف: مرفوض
    await cmd(owner, 'delete_meter',
        {'meterId': 'M-del-1', 'meterNumber': '8001', 'password': 'owner-pass'}, expectStatus: 409);
    await cmd(owner, 'archive_meter', {'meterId': 'M-del-1'});

    // المسؤول يشوف الأرشيف، والموظف لا
    (_, list) = await call('GET', '/api/meters?since=$rev0&v=2', token: admin);
    expect((list['meters'] as List).cast<Map>().firstWhere((m) => m['id'] == 'M-del-1')['doc'],
        isNotNull);
    (_, list) = await call('GET', '/api/meters?since=$rev0&v=2', token: staff);
    final row = (list['meters'] as List).cast<Map>().firstWhere((m) => m['id'] == 'M-del-1');
    expect(row['removed'], isTrue);
    expect(row.containsKey('doc'), isFalse);
    expect((await call('GET', '/api/meters/M-del-1', token: staff)).$1, 404);
    expect((await call('GET', '/api/meters/M-del-1', token: admin)).$1, 200);
    // النسخ القديمة من التطبيق تستلم مثل قبل
    (_, list) = await call('GET', '/api/meters?since=$rev0', token: staff);
    expect((list['meters'] as List).cast<Map>().firstWhere((m) => m['id'] == 'M-del-1')['doc'],
        isNotNull);

    // المسؤول ما يحذف، والمالك لازم الرقم وكلمة المرور صح
    await cmd(admin, 'delete_meter',
        {'meterId': 'M-del-1', 'meterNumber': '8001', 'password': '1234'}, expectStatus: 403);
    await cmd(owner, 'delete_meter',
        {'meterId': 'M-del-1', 'meterNumber': '8001', 'password': 'x'}, expectStatus: 403);
    await cmd(owner, 'delete_meter',
        {'meterId': 'M-del-1', 'meterNumber': '8002', 'password': 'owner-pass'}, expectStatus: 400);
    await cmd(owner, 'delete_meter',
        {'meterId': 'M-del-1', 'meterNumber': '8001', 'password': 'owner-pass'});
    expect((await call('GET', '/api/meters/M-del-1', token: owner)).$1, 404);
    (_, list) = await call('GET', '/api/meters?since=$rev0&v=2', token: owner);
    expect((list['meters'] as List).cast<Map>().any((m) => m['id'] == 'M-del-1' && m['removed'] == true),
        isTrue);
    // نسخة كاملة منه في السجل
    final (_, ev) = await call('GET', '/api/events?limit=20', token: owner);
    final del = (ev['events'] as List).cast<Map>().firstWhere((e) => e['type'] == 'delete_meter');
    expect((del['payload'] as Map)['snapshot']['meterNumber'], '8001');
    // نفس الرقم يقدر ينضاف من جديد
    await cmd(admin, 'create_meter', {'meterNumber': '8001', 'clientName': 'جديد', 'password': '5813'});

    // مسح بيانات التجربة
    await cmd(admin, 'wipe_test_data', {'confirm': 'مسح', 'password': '1234'}, expectStatus: 403);
    await cmd(owner, 'wipe_test_data', {'confirm': 'نعم', 'password': 'owner-pass'}, expectStatus: 400);
    final w = await cmd(owner, 'wipe_test_data', {'confirm': 'مسح', 'password': 'owner-pass'});
    expect(w['meters'], greaterThan(0));
    (_, list) = await call('GET', '/api/meters?since=0&v=2', token: owner);
    expect((list['meters'] as List).cast<Map>().every((m) => m['removed'] == true), isTrue);
    final (_, st) = await call('GET', '/api/settings', token: owner);
    expect((st['settings'] as Map)['maintenanceExpenses'], isEmpty);
    expect((st['settings'] as Map)['adminAccounts'], isNotEmpty, reason: 'الحسابات تبقى');
    final (_, an) = await call('GET', '/api/announcements', token: owner);
    expect(an['announcements'], isEmpty);
    // الحسابات شغّالة بعد المسح
    await login({'type': 'admin', 'username': 'admin', 'password': '1234'});
    // (سلامة السجل بعد الحذف والمسح مفحوصة في المحاكاة؛ هنا اختبار سابق يتلاعب بالسجل قصداً)
  });

  test('طلبات الموافقة: المسؤول يطلب، والمالك يوافق من جواله والسيرفر ينفذ', () async {
    final mj = await cmd(admin, 'create_meter',
        {'id': 'M-apr-1', 'meterNumber': '9101', 'clientName': 'موافقة', 'password': '5813'});
    expect(mj['meter']['id'], 'M-apr-1');
    await cmd(admin, 'record_reading', {'meterId': 'M-apr-1', 'month': jan, 'reading': 4});
    await cmd(admin, 'pay', {'meterId': 'M-apr-1', 'amount': 100, 'month': jan});

    // الموظف ما يلغي (نظام الطلبات يبقى شغّال للعمليات الحساسة)
    await cmd(staff, 'cancel_month_payments', {'meterId': 'M-apr-1', 'month': jan},
        expectStatus: 403);
    final req = {
      'id': 'REQ-apr-1', 'type': 'cancel_month_payments', 'title': 'إلغاء دفعات يناير',
      'params': {'meterId': 'M-apr-1', 'month': jan},
    };
    await cmd(admin, 'request_approval', req);
    await cmd(admin, 'request_approval', {...req, 'id': 'REQ-apr-2'}, expectStatus: 409);
    await cmd(owner, 'request_approval', {...req, 'id': 'REQ-apr-3'}, expectStatus: 403);
    await cmd(admin, 'request_approval',
        {...req, 'id': 'REQ-apr-4', 'type': 'wipe_test_data'}, expectStatus: 400);

    // المالك يشوفه، والموظف ما يشوف الطلبات
    var (s, j) = await call('GET', '/api/approvals', token: owner);
    expect((j['approvals'] as List).cast<Map>().any((a) => a['id'] == 'REQ-apr-1'), isTrue);
    expect((await call('GET', '/api/approvals', token: staff)).$1, 403);

    // المسؤول ما يقرر، والمالك يوافق والسيرفر ينفذ
    await cmd(admin, 'decide_approval', {'id': 'REQ-apr-1', 'approve': true}, expectStatus: 403);
    final d = await cmd(owner, 'decide_approval', {'id': 'REQ-apr-1', 'approve': true});
    expect(d['approval']['status'], 'approved');
    final m = MeterRecord.fromJson({...(d['meter']['doc'] as Map<String, dynamic>), 'password': ''});
    expect(m.paidForMonth(jan), 0, reason: 'السيرفر ألغى الدفعات بنفسه');
    await cmd(owner, 'decide_approval', {'id': 'REQ-apr-1', 'approve': true}, expectStatus: 409);

    // المسؤول يشوف إن طلبه انقبل
    (s, j) = await call('GET', '/api/approvals', token: admin);
    expect((j['approvals'] as List).cast<Map>().firstWhere((a) => a['id'] == 'REQ-apr-1')['status'],
        'approved');

    // رفض طلب حذف موظف: الموظف يبقى
    await cmd(admin, 'request_approval', {
      'id': 'REQ-apr-5', 'type': 'delete_staff', 'title': 'حذف علي',
      'params': {'username': 'ali'},
    });
    await cmd(owner, 'decide_approval', {'id': 'REQ-apr-5', 'approve': false});
    await login({'type': 'staff', 'username': 'ali', 'password': '5555'});
  });

  test('مساعد الدخول: بدون حساب، ما يكشف شي، يرفع طلب للإدارة، وأسئلته محدودة', () async {
    final fake = await io.serve((Request r) async {
      final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
      final msgs = body['messages'] as List;
      final last = msgs.last as Map;
      final hasToolResult = last['content'] is List &&
          (last['content'] as List).any((c) => (c as Map)['type'] == 'tool_result');
      if (!hasToolResult) {
        final q = '${last['content']}';
        final name = q.contains('غلط') ? 'اسم غلط' : 'نسيت1';
        return Response.ok(jsonEncode({
          'stop_reason': 'tool_use',
          'content': [
            {'type': 'tool_use', 'id': 'g1', 'name': 'request_admin_help',
             'input': {'clientName': name, 'meterNumber': '9391', 'phone': '777111222'}},
          ],
        }));
      }
      final out = ((last['content'] as List).first as Map)['content'] as String;
      return Response.ok(jsonEncode({
        'stop_reason': 'end_turn',
        'content': [
          {'type': 'text', 'text': 'نتيجة: $out'}
        ],
      }));
    }, InternetAddress.loopbackIPv4, 0);
    final hg = DawadiyaApi(pool, TokenSigner('test-secret-test-secret-test-secret-1234'),
            assistant: Assistant(AssistantConfig(
                apiKey: 'test-key-1234567890', baseUrl: 'http://127.0.0.1:${fake.port}')))
        .handler;
    Future<(int, Map<String, dynamic>)> guest(String q, {String device = 'guest-phone-0001'}) async {
      final res = await hg(Request('POST', Uri.parse('http://localhost/api/assistant/guest'),
          body: jsonEncode({
            'deviceId': device,
            'messages': [
              {'role': 'user', 'content': q}
            ]
          }),
          headers: {'content-type': 'application/json'}));
      return (res.statusCode, jsonDecode(await res.readAsString()) as Map<String, dynamic>);
    }

    await cmd(admin, 'create_meter',
        {'meterNumber': '9391', 'clientName': 'نسيت1', 'password': '5813'});
    Future<int> passwordReports() async {
      final r = await pool.execute(
          "SELECT count(*) FROM reports r JOIN meters m ON m.id = r.meter_id "
          "WHERE m.meter_number = '9391' AND r.doc->>'kind' = 'password'");
      return r.first[0] as int;
    }

    // اسم غلط: نفس الرد بالضبط، وما ينرفع طلب (ما يكشف إن الاسم غلط)
    var (s, j) = await guest('نسيت كلمتي والاسم غلط');
    expect(s, 200, reason: '$j');
    expect(j['answer'], 'نتيجة: {"ok":true}');
    expect(await passwordReports(), 0);
    // الاسم الصحيح: نفس الرد، والطلب يوصل الإدارة
    (s, j) = await guest('نسيت كلمة المرور');
    expect(j['answer'], 'نتيجة: {"ok":true}');
    expect(await passwordReports(), 1);
    // ما يتكرر الطلب المفتوح
    await guest('نسيت كلمة المرور');
    expect(await passwordReports(), 1);
    // بدون جهاز: مرفوض
    expect((await guest('x', device: 'a')).$1, 400);
    // الحد اليومي لكل جوال
    var last = 200;
    for (var i = 0; i < 8; i++) {
      last = (await guest('سؤال $i', device: 'guest-phone-0002')).$1;
    }
    expect(last, 429);
    await fake.close(force: true);
  });

  test('المساعد الذكي: العميل يشوف بياناته بس، والإدارة بأدوات قراءة فقط', () async {
    // سيرفر Claude وهمي: يسجل الطلبات ويرد
    final seen = <Map<String, dynamic>>[];
    final toolOut = <String>[];
    final fake = await io.serve((Request r) async {
      final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
      seen.add(body);
      final msgs = body['messages'] as List;
      final last = msgs.last as Map;
      final hasToolResult = last['content'] is List &&
          (last['content'] as List).any((c) => (c as Map)['type'] == 'tool_result');
      final toolNames = [for (final t in (body['tools'] as List? ?? const [])) (t as Map)['name']];
      // سؤال اختبار: «أداة:اسم» يطلب الأداة هذي بالاسم
      final q = last['content'];
      if (q is String && q.startsWith('أداة:') && !hasToolResult) {
        final name = q.substring(5).trim();
        if (!toolNames.contains(name)) {
          return Response.ok(jsonEncode({
            'stop_reason': 'end_turn',
            'content': [
              {'type': 'text', 'text': 'ما عندي الأداة $name'}
            ],
          }));
        }
        return Response.ok(jsonEncode({
          'stop_reason': 'tool_use',
          'content': [
            {'type': 'tool_use', 'id': 'tu9', 'name': name, 'input': <String, dynamic>{}},
          ],
        }));
      }
      if (toolNames.isNotEmpty && !hasToolResult) {
        final client = toolNames.contains('create_report');
        return Response.ok(jsonEncode({
          'stop_reason': 'tool_use',
          'content': [
            {'type': 'text', 'text': 'لحظة...'},
            client
                ? {'type': 'tool_use', 'id': 'tu1', 'name': 'create_report',
                   'input': {'kind': 'outage', 'text': 'ما فيه موية من أمس'}}
                : toolNames.contains('find_meter')
                    ? {'type': 'tool_use', 'id': 'tu1', 'name': 'find_meter',
                       'input': {'query': '9201'}}
                    : {'type': 'tool_use', 'id': 'tu1', 'name': 'find_customer',
                       'input': {'query': '9201'}},
          ],
        }));
      }
      final toolText = hasToolResult
          ? ((last['content'] as List).first as Map)['content'] as String
          : '';
      if (hasToolResult) toolOut.add(toolText);
      return Response.ok(jsonEncode({
        'stop_reason': 'end_turn',
        'content': [
          {'type': 'text', 'text': 'جواب: ${toolText.contains('مساعد1') ? 'لقيته' : 'تمام'}'}
        ],
      }));
    }, InternetAddress.loopbackIPv4, 0);

    final h3 = DawadiyaApi(pool, TokenSigner('test-secret-test-secret-test-secret-1234'),
            assistant: Assistant(AssistantConfig(
                apiKey: 'test-key-1234567890', baseUrl: 'http://127.0.0.1:${fake.port}',
                clientDailyLimit: 4)))
        .handler;
    Future<(int, Map<String, dynamic>)> ask(String token, String q) async {
      final res = await h3(Request('POST', Uri.parse('http://localhost/api/assistant'),
          body: jsonEncode({
            'messages': [
              {'role': 'user', 'content': q}
            ]
          }),
          headers: {'content-type': 'application/json', 'authorization': 'Bearer $token'}));
      return (res.statusCode, jsonDecode(await res.readAsString()) as Map<String, dynamic>);
    }

    // بدون مفتاح: غير مفعّل
    expect((await call('POST', '/api/assistant', token: admin, body: {
      'messages': [{'role': 'user', 'content': 'x'}]
    })).$1, 503);
    final (ss, sj) = await call('GET', '/api/assistant', token: admin);
    expect(ss, 200);
    expect(sj['enabled'], isFalse);

    await cmd(admin, 'create_meter',
        {'meterNumber': '9201', 'clientName': 'مساعد1', 'password': '5813'});
    await cmd(admin, 'create_meter',
        {'meterNumber': '9202', 'clientName': 'سري2', 'password': '5813'});
    var cl = await login(
        {'type': 'client', 'meterNumber': '9201', 'clientName': 'مساعد1', 'password': '5813'});
    // يغيّر الكلمة المؤقتة أول (قبلها ما يوصل لبياناته ولا للمساعد)
    await cmd(cl, 'change_password', {'oldPassword': '5813', 'newPassword': '582047'});

    // الإدارة: أداة البحث تشتغل والجواب يرجع
    var (s, j) = await ask(admin, 'وين عداد 9201؟');
    expect(s, 200, reason: '$j');
    expect(j['answer'], 'جواب: لقيته');
    expect(seen.first['tools'], isNotNull);

    // العميل: أداة البلاغ بس، وما فيه بيانات أي عميل ثاني
    seen.clear();
    (s, j) = await ask(cl, 'ما فيه موية، أبي أبلغ');
    expect(s, 200, reason: '$j');
    expect([for (final t in seen.first['tools'] as List) (t as Map)['name']],
        ['create_report', 'my_deposits', 'my_reports']);
    final sys = seen.first['system'] as String;
    expect(sys.contains('مساعد1'), isTrue);
    expect(sys.contains('سري2'), isFalse);
    expect(sys.contains('9202'), isFalse);

    // البلاغ انرفع من المساعد ووصل الإدارة
    final (_, rep) = await call('GET', '/api/reports', token: admin);
    final r = (rep['reports'] as List).cast<Map>().firstWhere((x) => x['meterNumber'] == '9201');
    expect(r['kind'], 'outage');
    expect(r['source'], 'assistant');
    final (_, mine) = await call('GET', '/api/reports', token: cl);
    expect((mine['reports'] as List).length, 1);

    // المحصّل: أدوات الميدان بس، وما يوصله أي مبلغ ولا جوال ولا سعر
    seen.clear();
    toolOut.clear();
    final (st, sb) = await ask(staff, 'وين عداد 9201؟');
    expect(st, 200, reason: '$sb');
    expect(sb['answer'], 'جواب: لقيته');
    expect([for (final t in seen.first['tools'] as List) (t as Map)['name']],
        ['reading_progress', 'find_meter', 'my_readings_today', 'zero_or_unchanged']);
    final staffSys = seen.first['system'] as String;
    expect(staffSys.contains('سعر الوحدة'), isFalse);
    expect(staffSys.contains('الكريمي'), isFalse);
    final out = toolOut.single;
    for (final k in ['arrears', 'wallet', 'phone', 'amount', 'remainingFor', 'paid', 'unitPrice']) {
      expect(out.contains('"$k'), isFalse, reason: 'المحصّل وصله $k: $out');
    }
    expect(sb['limit'], 50);
    expect(sb['remaining'], 49);
    final stRes = await h3(Request('GET', Uri.parse('http://localhost/api/assistant'),
        headers: {'authorization': 'Bearer $staff'}));
    final stJ = jsonDecode(await stRes.readAsString()) as Map;
    expect(stJ['enabled'], isTrue);
    expect(stJ['remaining'], 49);

    // المسؤول ما يشوف أي شي يخص المالك، والمالك يشوف كل شي
    toolOut.clear();
    expect((await ask(admin, 'أداة:activity_log')).$1, 200);
    expect(toolOut.last.contains('"role":"owner"'), isFalse, reason: toolOut.last);
    expect((await ask(owner, 'أداة:activity_log')).$1, 200);
    expect(toolOut.last.contains('"role":"owner"'), isTrue);
    expect((await ask(admin, 'أداة:team')).$1, 200);
    expect(toolOut.last.contains('ownerLoggedInOn'), isFalse);
    expect(toolOut.last.contains('"admins"'), isFalse);
    expect((await ask(owner, 'أداة:team')).$1, 200);
    expect(toolOut.last.contains('ownerLoggedInOn'), isTrue);
    // المحصّل ما عنده أدوات الإدارة أبداً
    final (_, noTool) = await ask(staff, 'أداة:wallet_deposits');
    expect('${noTool['answer']}', contains('ما عندي'));
    // العميل ما عنده أدوات الإدارة
    final (_, noTool2) = await ask(cl, 'أداة:list_meters');
    expect('${noTool2['answer']}', contains('ما عندي'));
    // أدوات الإدارة الجديدة تشتغل
    expect((await ask(admin, 'أداة:list_meters')).$1, 200);
    expect(toolOut.last, contains('9201'));
    expect((await ask(admin, 'أداة:collectors_performance')).$1, 200);
    expect((await ask(admin, 'أداة:wallet_deposits')).$1, 200);
    expect((await ask(admin, 'أداة:announcements_list')).$1, 200);
    // المالك بدون حد
    final ownerSt = await h3(Request('GET', Uri.parse('http://localhost/api/assistant'),
        headers: {'authorization': 'Bearer $owner'}));
    final ownerJ = jsonDecode(await ownerSt.readAsString()) as Map;
    expect(ownerJ['unlimited'], isTrue);
    expect(ownerJ['remaining'], isNull);

    // المحادثة تنحفظ في الحساب (سؤال وجواب)، وتنمسح بزر «محادثة جديدة»
    Future<(int, Map<String, dynamic>)> ask2(String token, String q) async {
      final res = await h3(Request('POST', Uri.parse('http://localhost/api/assistant'),
          body: jsonEncode({'question': q}),
          headers: {'content-type': 'application/json', 'authorization': 'Bearer $token'}));
      return (res.statusCode, jsonDecode(await res.readAsString()) as Map<String, dynamic>);
    }

    final (hs, _) = await ask2(owner, 'سؤال محفوظ');
    expect(hs, 200);
    var hist = jsonDecode(await (await h3(Request('GET', Uri.parse('http://localhost/api/assistant'),
            headers: {'authorization': 'Bearer $owner'})))
        .readAsString()) as Map;
    expect((hist['history'] as List).length, 2);
    expect((hist['history'] as List).first['text'], 'سؤال محفوظ');
    // المسؤول ما يشوف محادثة المالك
    hist = jsonDecode(await (await h3(Request('GET', Uri.parse('http://localhost/api/assistant'),
            headers: {'authorization': 'Bearer $admin'})))
        .readAsString()) as Map;
    expect((hist['history'] as List), isEmpty);
    await h3(Request('POST', Uri.parse('http://localhost/api/assistant/clear'),
        body: '{}', headers: {'content-type': 'application/json', 'authorization': 'Bearer $owner'}));
    hist = jsonDecode(await (await h3(Request('GET', Uri.parse('http://localhost/api/assistant'),
            headers: {'authorization': 'Bearer $owner'})))
        .readAsString()) as Map;
    expect((hist['history'] as List), isEmpty);

    // الحد اليومي للعميل
    expect((await ask(cl, 'ثاني')).$1, 200);
    expect((await ask(cl, 'ثالث')).$1, 200);
    expect((await ask(cl, 'رابع')).$1, 429);
    await fake.close(force: true);
  });

  test('رقم الفاتورة: عدّاد واحد يتصاعد مع كل فاتورة، وما يتكرر', () async {
    await cmd(owner, 'set_invoice_start', {'start': 0}, expectStatus: 400);
    await cmd(admin, 'set_invoice_start', {'start': 5000}, expectStatus: 403);
    await cmd(owner, 'set_invoice_start', {'start': 5000});
    final a = await cmd(admin, 'create_meter',
        {'id': 'M-inv-a', 'meterNumber': '9301', 'clientName': 'أ', 'password': '5813'});
    final b = await cmd(admin, 'create_meter',
        {'id': 'M-inv-b', 'meterNumber': '9302', 'clientName': 'ب', 'password': '5813'});
    expect(a['meter']['id'], 'M-inv-a');
    expect(b['meter']['id'], 'M-inv-b');
    final r1 = await cmd(admin, 'record_reading', {'meterId': 'M-inv-a', 'month': jan, 'reading': 5});
    final r2 = await cmd(staff, 'record_reading', {'meterId': 'M-inv-b', 'month': jan, 'reading': 5});
    final r3 = await cmd(admin, 'record_reading', {'meterId': 'M-inv-a', 'month': feb, 'reading': 9});
    expect((r1['meter']['doc']['monthInvoiceNumbers'] as Map)[jan], '5000');
    expect(r2['ok'], isTrue);
    final b2 = (await call('GET', '/api/meters/M-inv-b', token: admin)).$2['meter'] as Map;
    expect((b2['monthInvoiceNumbers'] as Map)[jan], '5001');
    expect((r3['meter']['doc']['monthInvoiceNumbers'] as Map)[feb], '5002');
    // الرسوم على نفس الشهر ما تغيّر رقمه
    final f = await cmd(admin, 'set_month_fees',
        {'meterId': 'M-inv-a', 'month': jan, 'sub': 100, 'other': 0});
    expect((f['meter']['doc']['monthInvoiceNumbers'] as Map)[jan], '5000');
    // ما يرجع لرقم مستخدم
    await cmd(owner, 'set_invoice_start', {'start': 5001}, expectStatus: 409);
    // متزامن: 10 قراءات بنفس اللحظة تاخذ أرقام مختلفة
    for (var i = 0; i < 10; i++) {
      await cmd(admin, 'create_meter',
          {'id': 'M-inv-p$i', 'meterNumber': '94$i', 'clientName': 'ج$i', 'password': '5813'});
    }
    final par = await Future.wait([
      for (var i = 0; i < 10; i++)
        cmd(admin, 'record_reading', {'meterId': 'M-inv-p$i', 'month': jan, 'reading': 3})
    ]);
    final nums = {for (final p in par) (p['meter']['doc']['monthInvoiceNumbers'] as Map)[jan]};
    expect(nums.length, 10);
  });

  test('نسيت كلمة المرور: رمز الاستعادة، وطلب للمسؤول، وقواعد الكلمات', () async {
    await cmd(admin, 'create_meter', {
      'id': 'M-rec-1', 'meterNumber': '9501', 'clientName': 'مستعيد', 'password': '5813',
      'phone': '777123456',
    });
    final cl = await login(
        {'type': 'client', 'meterNumber': '9501', 'clientName': 'مستعيد', 'password': '5813'});
    // كلمات العميل السهلة مرفوضة
    for (final bad in ['1234', '12345', '111111', '123456', '9501', '123456789', '777123456']) {
      await cmd(cl, 'change_password', {'oldPassword': '5813', 'newPassword': bad},
          expectStatus: 400);
    }
    await cmd(cl, 'change_password', {'oldPassword': '5813', 'newPassword': '582047'});
    // رمز الاستعادة
    await cmd(cl, 'set_recovery_code', {'code': '123456', 'password': '582047'}, expectStatus: 400);
    await cmd(cl, 'set_recovery_code', {'code': '730519', 'password': 'wrong'}, expectStatus: 403);
    final rc = await cmd(cl, 'set_recovery_code', {'code': '730519', 'password': '582047'});
    expect(rc['meter']['doc']['recoveryCode'], 'SET', reason: 'الرمز نفسه ما يطلع');

    // الاستعادة بالرمز
    var (s, j) = await call('POST', '/api/auth/recover', body: {
      'type': 'client', 'meterNumber': '9501', 'clientName': 'مستعيد',
      'code': '000000', 'newPassword': '640281'
    });
    expect(s, 401);
    (s, j) = await call('POST', '/api/auth/recover', body: {
      'type': 'client', 'meterNumber': '9501', 'clientName': 'مستعيد',
      'code': '730519', 'newPassword': '111111'
    });
    expect(s, 400, reason: 'الكلمة الجديدة لازم تكون قوية');
    (s, j) = await call('POST', '/api/auth/recover', body: {
      'type': 'client', 'meterNumber': '9501', 'clientName': 'مستعيد',
      'code': '730519', 'newPassword': '640281'
    });
    expect(s, 200, reason: '$j');
    final cl2 = await login(
        {'type': 'client', 'meterNumber': '9501', 'clientName': 'مستعيد', 'password': '640281'});
    // الجلسة القديمة انتهت، والرمز انستخدم
    expect((await call('GET', '/api/me', token: cl)).$1, 401);
    (s, j) = await call('POST', '/api/auth/recover', body: {
      'type': 'client', 'meterNumber': '9501', 'clientName': 'مستعيد',
      'code': '730519', 'newPassword': '640282'
    });
    expect(s, 401);
    // 5 محاولات غلط: ينقفل
    for (var i = 0; i < 4; i++) {
      await call('POST', '/api/auth/recover', body: {
        'type': 'client', 'meterNumber': '9501', 'clientName': 'مستعيد',
        'code': '00000$i', 'newPassword': '640283'
      });
    }
    (s, j) = await call('POST', '/api/auth/recover', body: {
      'type': 'client', 'meterNumber': '9501', 'clientName': 'مستعيد',
      'code': '111112', 'newPassword': '640283'
    });
    expect(s, 429);

    // طلب للمسؤول: يرد «تم» دايماً، ويسوي بلاغ لو البيانات صح
    expect((await call('POST', '/api/auth/forgot',
            body: {'meterNumber': '99999', 'clientName': 'غلط'})).$1, 200);
    expect((await call('POST', '/api/auth/forgot',
            body: {'meterNumber': '9501', 'clientName': 'مستعيد', 'phone': '777123456'})).$1, 200);
    var (_, rp) = await call('GET', '/api/reports', token: admin);
    final pr = (rp['reports'] as List).cast<Map>()
        .where((x) => x['kind'] == 'password' && x['meterNumber'] == '9501').toList();
    expect(pr.length, 1);
    // المسؤول يعطيه كلمة مؤقتة، والبلاغ ينقفل، والعميل لازم يغيّرها
    await cmd(staff, 'reset_client_password', {'meterId': 'M-rec-1', 'tempPassword': '4455'},
        expectStatus: 403);
    await cmd(admin, 'reset_client_password', {'meterId': 'M-rec-1', 'tempPassword': '4455'});
    expect((await call('GET', '/api/me', token: cl2)).$1, 401);
    (rp) = (await call('GET', '/api/reports', token: admin)).$2;
    expect((rp['reports'] as List).cast<Map>()
        .firstWhere((x) => x['id'] == pr.first['id'])['status'], 'resolved');
    final (ls, lj) = await call('POST', '/api/auth/login', body: {
      'type': 'client', 'meterNumber': '9501', 'clientName': 'مستعيد', 'password': '4455'});
    expect(ls, 200);
    expect(lj['mustChangePassword'], isTrue);

    // الإدارة: كلمة قوية من السيرفر
    await cmd(admin, 'change_password', {'oldPassword': '1234', 'newPassword': 'abcdef'},
        expectStatus: 400);
    await cmd(admin, 'change_password', {'oldPassword': '1234', 'newPassword': '12345678'},
        expectStatus: 400);
  });

  test('البلاغات: العميل يرفع، والإدارة تتابع، والعميل يوصله إشعار', () async {
    await cmd(admin, 'create_meter', {
      'id': 'M-rp-1', 'meterNumber': '9601', 'clientName': 'مبلّغ', 'password': '5813',
      'zoneName': 'الغربية'});
    final cl = await login(
        {'type': 'client', 'meterNumber': '9601', 'clientName': 'مبلّغ', 'password': '5813'});
    await cmd(cl, 'change_password', {'oldPassword': '5813', 'newPassword': '582047'});
    await cmd(cl, 'create_report', {'id': 'RPT-t-1', 'kind': 'bogus', 'text': 'x'},
        expectStatus: 400);
    await cmd(cl, 'create_report', {'id': 'RPT-t-1', 'kind': 'leak', 'text': ''},
        expectStatus: 400);
    await cmd(cl, 'create_report', {
      'id': 'RPT-t-1', 'kind': 'leak', 'text': 'تسريب جنب العداد',
      'imageBase64': base64Encode([1, 2, 3]),
    });
    await cmd(admin, 'create_report', {'id': 'RPT-t-2', 'kind': 'leak', 'text': 'x'},
        expectStatus: 403);
    final (_, al) = await call('GET', '/api/reports', token: admin);
    final r = (al['reports'] as List).cast<Map>().firstWhere((x) => x['id'] == 'RPT-t-1');
    expect(r['zone'], 'الغربية');
    expect(r['hasImage'], isTrue);
    expect((await call('GET', '/api/reports', token: staff)).$1, 403);

    await cmd(staff, 'update_report', {'id': 'RPT-t-1', 'status': 'resolved'}, expectStatus: 403);
    final u = await cmd(admin, 'update_report',
        {'id': 'RPT-t-1', 'status': 'in_progress', 'reply': 'الفني بيجيك العصر'});
    final notes = (u['meter']['doc']['notifications'] as List).cast<Map>();
    expect(notes.any((n) => '${n['body']}'.contains('الفني بيجيك العصر')), isTrue);
    final (_, ml) = await call('GET', '/api/reports', token: cl);
    expect((ml['reports'] as List).single['status'], 'in_progress');
    // الصورة: الإدارة وصاحب البلاغ بس
    Future<int> img(String t) async => (await handler(Request(
            'GET', Uri.parse('http://localhost/api/reports/RPT-t-1/image'),
            headers: {'authorization': 'Bearer $t'})))
        .statusCode;
    expect(await img(admin), 200);
    expect(await img(cl), 200);
    expect(await img(staff), 403);
  });

  test('الإقالة: الحساب ينتقل للمُقالين، ويطلع من كل الجوالات، ويرجع', () async {
    await cmd(admin, 'save_staff', {
      'staff': {'name': 'مقال', 'username': 'gone', 'password': 'temp-9', 'employeeNumber': '9'}
    });
    final g = await login({'type': 'staff', 'username': 'gone', 'password': 'temp-9'});
    await cmd(owner, 'save_admin', {
      'admin': {'id': 'ADM-gone', 'name': 'مسؤول مقال', 'username': 'gone2', 'password': 'temp-99'}
    });
    // المسؤول يقيل موظف، بس ما يقيل مسؤول
    await cmd(admin, 'dismiss_account', {'kind': 'admin', 'username': 'gone2'}, expectStatus: 403);
    await cmd(staff, 'dismiss_account', {'kind': 'staff', 'username': 'gone'}, expectStatus: 403);
    await cmd(admin, 'dismiss_account', {'kind': 'staff', 'username': 'gone'});
    expect((await call('GET', '/api/me', token: g)).$1, 401, reason: 'طلع من جواله');
    expect((await call('POST', '/api/auth/login',
            body: {'type': 'staff', 'username': 'gone', 'password': 'temp-9'})).$1, 401);
    var (_, st) = await call('GET', '/api/settings', token: owner);
    final gone = ((st['settings'] as Map)['staffAccounts'] as List).cast<Map>()
        .firstWhere((x) => x['username'] == 'gone');
    expect('${gone['dismissedAt']}', isNotEmpty);
    // ما يتعدّل وهو مُقال، والاسم محجوز
    await cmd(admin, 'save_staff', {
      'staff': {'name': 'جديد', 'username': 'gone', 'password': 'temp-10'}
    }, expectStatus: 409);
    // المسؤول يرجّعه
    await cmd(admin, 'restore_account', {'kind': 'staff', 'username': 'gone'});
    await login({'type': 'staff', 'username': 'gone', 'password': 'temp-9'});
    // المالك يقيل المسؤول ويرجّعه
    await cmd(owner, 'dismiss_account', {'kind': 'admin', 'username': 'gone2'});
    expect((await call('POST', '/api/auth/login',
            body: {'type': 'admin', 'username': 'gone2', 'password': 'temp-99'})).$1, 401);
    await cmd(admin, 'restore_account', {'kind': 'admin', 'username': 'gone2'}, expectStatus: 403);
    await cmd(owner, 'restore_account', {'kind': 'admin', 'username': 'gone2'});
    await login({'type': 'admin', 'username': 'gone2', 'password': 'temp-99'});

    // الحذف النهائي: للمالك بس، وبعد الإقالة بس، وعملياته تبقى في السجل
    await cmd(owner, 'delete_admin', {'username': 'gone2'}, expectStatus: 409);
    await cmd(owner, 'dismiss_account', {'kind': 'admin', 'username': 'gone2'});
    await cmd(admin, 'delete_admin', {'username': 'gone2'}, expectStatus: 403);
    await cmd(owner, 'delete_admin', {'username': 'gone2'});
    final (_, afterDelete) = await call('GET', '/api/settings', token: owner);
    expect(
        (afterDelete['settings']['adminAccounts'] as List)
            .any((a) => (a as Map)['username'] == 'gone2'),
        isFalse);
    final ev = await pool.execute("SELECT count(*) FROM events WHERE type = 'delete_admin'");
    expect(ev.first[0], 1);
    // اسم المستخدم يتحرر لمسؤول جديد
    await cmd(owner, 'delete_admin', {'username': 'gone2'}, expectStatus: 404);
  });

  test('المتلاعب: كلمة حالية مطلوبة، حسابات التحويل للمالك، ما فيه شهور مستقبلية، والطرد بعد تغيير الكلمة', () async {
    // جلسة مفتوحة ما تكفي لتغيير الكلمة
    await cmd(admin, 'change_password', {'newPassword': 'hijack-1234'}, expectStatus: 400);
    // حسابات التحويل للمالك بس: المسؤول ما يقدر يحوّل فلوس العملاء لحسابه
    await cmd(admin, 'patch_settings', {'fields': {'kuraimiAccount': '999-حسابي'}}, expectStatus: 403);
    // والمالك يغيّرها، والتغيير ينحفظ بالقديم والجديد (يوصل تنبيه)
    await cmd(owner, 'patch_settings', {'fields': {'kuraimiAccount': '111-المشروع'}});
    final ev = await pool.execute(
        "SELECT payload::text FROM events WHERE type = 'patch_settings' ORDER BY id DESC LIMIT 1");
    expect(ev.first[0] as String, contains('111-المشروع'));
    // قراءة لشهر بعيد في المستقبل (تقفل الشهور اللي قبله) مرفوضة
    await cmd(admin, 'record_reading', {'meterId': meterId, 'month': 'ديسمبر 2030', 'reading': 999},
        expectStatus: 400);
    await cmd(admin, 'set_month_fees',
        {'meterId': meterId, 'month': 'يناير 2031', 'sub': 1, 'other': 0}, expectStatus: 400);
    // القراءة المحفوظة ما تتعدل من أي أحد (فاتورتها طلعت للعميل)
    final ali = await login({'type': 'staff', 'username': 'ali', 'password': '5555'});
    final fresh = await cmd(admin, 'create_meter',
        {'meterNumber': '7701', 'clientName': 'قراءة', 'password': '7731'});
    final rid = fresh['meter']['id'] as String;
    await cmd(ali, 'record_reading', {'meterId': rid, 'month': 'نوفمبر 2026', 'reading': 500});
    await cmd(ali, 'record_reading', {'meterId': rid, 'month': 'نوفمبر 2026', 'reading': 520},
        expectStatus: 409);
    await cmd(admin, 'record_reading', {'meterId': rid, 'month': 'نوفمبر 2026', 'reading': 510},
        expectStatus: 409);
    await cmd(owner, 'record_reading', {'meterId': rid, 'month': 'نوفمبر 2026', 'reading': 510},
        expectStatus: 409);
    // الشهر الجديد عادي
    await cmd(ali, 'record_reading', {'meterId': rid, 'month': 'ديسمبر 2026', 'reading': 600});
    // المالك يغيّر كلمة محصّل: جلساته تنقفل
    await cmd(owner, 'save_staff', {
      'staff': {'name': 'مطرود', 'employeeNumber': '78', 'username': 'kicky', 'password': '7392', 'phone': '', 'isActive': true}
    });
    final k1 = await login({'type': 'staff', 'username': 'kicky', 'password': '7392', 'deviceId': 'k-1'});
    await cmd(k1, 'change_password', {'oldPassword': '7392', 'newPassword': 'kicky-77'});
    expect((await call('GET', '/api/me', token: k1)).$1, 200);
    await cmd(owner, 'save_staff', {
      'staff': {'name': 'مطرود', 'employeeNumber': '78', 'username': 'kicky', 'password': 'new-temp-5', 'phone': '', 'isActive': true}
    });
    expect((await call('GET', '/api/me', token: k1)).$1, 401);
    // تغيير الكلمة يطرد الجوالات الثانية بس
    final k2 = await login({'type': 'staff', 'username': 'kicky', 'password': 'new-temp-5', 'deviceId': 'k-2'});
    final k3 = await login({'type': 'staff', 'username': 'kicky', 'password': 'new-temp-5', 'deviceId': 'k-3'});
    await cmd(k3, 'change_password', {'oldPassword': 'new-temp-5', 'newPassword': 'kicky-88'});
    expect((await call('GET', '/api/me', token: k2)).$1, 401);
    expect((await call('GET', '/api/me', token: k3)).$1, 200);
    // تخمين الكلمة الحالية: بعد 5 أغلاط الجلسة تنقفل
    for (var i = 0; i < 5; i++) {
      await cmd(k3, 'change_password', {'oldPassword': 'wrong-$i', 'newPassword': 'kicky-99'},
          expectStatus: 403);
    }
    await cmd(k3, 'change_password', {'oldPassword': 'kicky-88', 'newPassword': 'kicky-99'},
        expectStatus: 401);
    expect((await call('GET', '/api/me', token: k3)).$1, 401);
  });
  test('الأرشيف: العميل يظل يدخل ويسدد، بس ما فيه قراءة ولا أرشفة مرتين', () async {
    final j = await cmd(owner, 'create_meter',
        {'id': 'M-arc-1', 'meterNumber': '8101', 'clientName': 'مؤرشف', 'password': '6142'});
    expect(j['meter'], isNotNull);
    await cmd(admin, 'record_reading', {'meterId': 'M-arc-1', 'month': jan, 'reading': 10});
    final cl = await login({'type': 'client', 'meterNumber': '8101', 'clientName': 'مؤرشف', 'password': '6142'});
    await cmd(cl, 'change_password', {'oldPassword': '6142', 'newPassword': '582047'});

    await cmd(admin, 'archive_meter', {'meterId': 'M-arc-1'});
    // العميل ما ينطرد، ويقدر يدخل من جديد ويشوف عداده
    expect((await call('GET', '/api/me', token: cl)).$1, 200);
    final cl2 = await login({'type': 'client', 'meterNumber': '8101', 'clientName': 'مؤرشف', 'password': '582047'});
    expect((await call('GET', '/api/meters/M-arc-1', token: cl2)).$1, 200);
    // الإدارة تقدر تسجل سداده
    await cmd(admin, 'pay', {'meterId': 'M-arc-1', 'amount': 5});
    // المحصّل ما يشوفه وما يقرأ له
    expect((await call('GET', '/api/meters/M-arc-1', token: staff)).$1, 404);
    await cmd(staff, 'record_reading', {'meterId': 'M-arc-1', 'month': feb, 'reading': 20},
        expectStatus: 409);
    await cmd(admin, 'archive_meter', {'meterId': 'M-arc-1'}, expectStatus: 409);

    await cmd(admin, 'restore_meter', {'meterId': 'M-arc-1'});
    await cmd(admin, 'restore_meter', {'meterId': 'M-arc-1'}, expectStatus: 409);
    await cmd(staff, 'record_reading', {'meterId': 'M-arc-1', 'month': feb, 'reading': 20});
  });

  test('التنبيه المجدول ما يطلع للعميل قبل وقته', () async {
    final cl = await login({'type': 'client', 'meterNumber': '8101', 'clientName': 'مؤرشف', 'password': '582047'});
    final later = DateTime.now().toUtc().add(const Duration(hours: 3)).toIso8601String();
    await cmd(admin, 'save_announcement', {
      'announcement': {
        'id': 'sched-1', 'kind': 'info', 'title': 'مجدول', 'body': 'بعدين',
        'audience': 'all', 'startsAt': later,
      }
    });
    var (_, j) = await call('GET', '/api/announcements', token: cl);
    expect((j['announcements'] as List).any((a) => a['id'] == 'sched-1'), isFalse);
    // بس يوصل الجوال كموعد عشان يجدول التذكير عنده (بدون النص الكامل)
    final up = (j['upcoming'] as List).firstWhere((a) => a['id'] == 'sched-1') as Map;
    expect(up['title'], 'مجدول');
    expect(up.containsKey('body'), isFalse);
    (_, j) = await call('GET', '/api/announcements', token: admin);
    expect((j['announcements'] as List).any((a) => a['id'] == 'sched-1'), isTrue);
    // بعيد جداً: مرفوض
    final far = DateTime.now().toUtc().add(const Duration(days: 90)).toIso8601String();
    await cmd(admin, 'save_announcement', {
      'announcement': {
        'id': 'sched-2', 'kind': 'info', 'title': 'بعيد', 'body': 'x',
        'audience': 'all', 'startsAt': far,
      }
    }, expectStatus: 400);
  });

  test('نسخة الكمبيوتر: /web محمي من الخروج من المجلد', () async {
    Future<int> get(String p) async =>
        (await handler(Request('GET', Uri.parse('http://localhost$p')))).statusCode;
    expect(await get('/web/../bin/server'), anyOf(404, 400));
    expect(await get('/web/%2e%2e/%2e%2e/etc/passwd'), anyOf(404, 400));
    expect(await get('/web/.env'), 404);
    expect(await get('/web/'), anyOf(200, 404));
    expect(await get('/web'), 302);
  });

  test('صفحة التحميل: أندرويد وكمبيوتر وآيفون قريباً، بدون كلمة المرور المؤقتة', () async {
    final r = await handler(Request('GET', Uri.parse('http://localhost/download')));
    expect(r.statusCode, 200);
    final html = await r.readAsString();
    expect(html, contains('تحميل للكمبيوتر'));
    expect(html, contains('تحميل للآيفون'));
    expect(html, contains('data-t="i"'));
    expect(html, isNot(contains('قريباً')));
    expect(html, contains('ماك أو غيره'));
    expect(html, contains('href="/web/"'));
    expect(html, isNot(contains('1111')));
    expect(html, isNot(contains('للأندرويد فقط')));
    expect(html.indexOf('أندرويد'), lessThan(html.indexOf('تحميل للكمبيوتر')));
  });
}
