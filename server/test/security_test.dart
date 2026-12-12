// اختبارات هجوم على حسابات المالك والمسؤول والمحصّل (التشغيل الفعلي: strictAuth)
// تشغيل: DB_HOST=... DB_USER=... DB_PASSWORD=... DB_NAME=... dart test

import 'dart:convert';

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

late Pool<void> pool;
late Handler handler;
var _n = 0;
String op() => 'op-sec-${DateTime.now().microsecondsSinceEpoch}-${_n++}';

Future<(int, Map<String, dynamic>)> call(String method, String path,
    {Map<String, dynamic>? body, String? token, Map<String, String> headers = const {}}) async {
  final res = await handler(Request(
    method,
    Uri.parse('http://localhost$path'),
    body: body == null ? null : jsonEncode(body),
    headers: {
      'content-type': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
      ...headers,
    },
  ));
  final text = await res.readAsString();
  Map<String, dynamic> j;
  try {
    j = jsonDecode(text) as Map<String, dynamic>;
  } catch (_) {
    j = {'raw': text};
  }
  return (res.statusCode, j);
}

Future<(int, Map<String, dynamic>)> loginRaw(Map<String, dynamic> body,
        {String ip = '10.0.0.1', String? spoof}) =>
    call('POST', '/api/auth/login', body: body, headers: {
      'cf-connecting-ip': ip,
      if (spoof != null) 'x-forwarded-for': spoof,
    });

Future<Map<String, dynamic>> cmd(String token, String type, Map<String, dynamic> body,
    {int expect = 200, String? opId}) async {
  final (s, j) = await call('POST', '/api/commands/$type',
      token: token, body: {'opId': opId ?? op(), ...body});
  expectStatus(s, expect, '$type → $j');
  return j;
}

void expectStatus(int s, int want, String why) => expect(s, want, reason: why);

void main() {
  setUpAll(() async {
    pool = openPool(DbConfig.fromEnv(), maxConnections: 8);
    await pool.execute('DROP SCHEMA public CASCADE');
    await pool.execute('CREATE SCHEMA public');
    await DawadiyaApi.bootstrap(pool, ownerPassword: 'owner-pass', seedTestAccounts: true);
    final r = await pool.execute('SELECT doc::text FROM store_settings WHERE id = 1');
    final store = DawadiyaStore.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
    store.staffAccounts.add(StaffAccount(
        name: 'علي المحصل',
        employeeNumber: '1',
        username: 'ali',
        password: PasswordSecurityUtil.hashPassword('5555'),
        passwordChanged: true));
    store.staffAccounts.add(StaffAccount(
        name: 'سالم القوي',
        employeeNumber: '2',
        username: 'salem',
        password: PasswordSecurityUtil.hashPassword('Salem2026x'),
        passwordChanged: true));
    final j = store.toJson()..['meters'] = [];
    await pool.execute(Sql.named('UPDATE store_settings SET doc = @d::jsonb WHERE id = 1'),
        parameters: {'d': jsonEncode(j)});
    handler = DawadiyaApi(pool, TokenSigner('sec-secret-sec-secret-sec-secret-12345'),
            strictAuth: true, ipFailLimit: 6, deviceFailLimit: 50)
        .handler;
  });

  tearDownAll(() async => pool.close());

  late String owner;

  test('رمز قديم محفوظ والتحقق مقفول: المالك يدخل ويُطلب منه رمز جديد', () async {
    final r = await pool.execute('SELECT doc::text FROM store_settings WHERE id = 1');
    final doc = jsonDecode(r.first[0] as String) as Map<String, dynamic>;
    doc['adminTwoFactorPin'] = PasswordSecurityUtil.hashPassword('7391');
    doc['adminTwoFactorEnabled'] = false;
    await pool.execute(Sql.named('UPDATE store_settings SET doc = @d::jsonb WHERE id = 1'),
        parameters: {'d': jsonEncode(doc)});
    final (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'owner', 'password': 'owner-pass', 'deviceId': 'owner-phone'},
        ip: '10.1.0.9');
    expect(s, 200, reason: '$j');
    expect(j['mustSetPin'], isTrue);
  });

  test('المالك: كلمة ضعيفة لازم تتغير، ورمز التحقق إجباري قبل أي عملية', () async {
    var (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'owner', 'password': 'owner-pass', 'deviceId': 'owner-phone'},
        ip: '10.1.0.1');
    expect(s, 200, reason: '$j');
    expect(j['mustChangePassword'], isTrue, reason: 'الكلمة ضعيفة (بدون أرقام)');
    owner = j['token'] as String;
    await cmd(owner, 'create_meter', {'meterNumber': '5001', 'clientName': 'أ', 'password': '5813'},
        expect: 403);
    await cmd(owner, 'change_password', {'oldPassword': 'owner-pass', 'newPassword': 'Owner2026x'});

    (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'owner', 'password': 'Owner2026x', 'deviceId': 'owner-phone'},
        ip: '10.1.0.1');
    expect(s, 200, reason: '$j');
    expect(j['mustChangePassword'], isFalse);
    expect(j['mustSetPin'], isTrue);
    owner = j['token'] as String;
    final blocked = await cmd(owner, 'create_meter',
        {'meterNumber': '5001', 'clientName': 'أ', 'password': '5813'}, expect: 403);
    expect('${blocked['error']}', contains('رمز التحقق'));
    // رمز سهل مرفوض، وكلمة مرور غلط مرفوضة
    await cmd(owner, 'set_my_pin', {'pin': '1234', 'password': 'Owner2026x'}, expect: 400);
    await cmd(owner, 'set_my_pin', {'pin': '4827', 'password': 'wrong'}, expect: 403);
    await cmd(owner, 'set_my_pin', {'pin': '4827', 'password': 'Owner2026x'});

    // بدون الرمز ما يدخل حتى بكلمة المرور الصحيحة
    (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'owner', 'password': 'Owner2026x', 'deviceId': 'owner-phone'},
        ip: '10.1.0.1');
    expect(s, 401);
    (s, j) = await loginRaw({
      'type': 'admin', 'username': 'owner', 'password': 'Owner2026x', 'pin': '4827',
      'deviceId': 'owner-phone'
    }, ip: '10.1.0.1');
    expect(s, 200, reason: '$j');
    expect(j['mustSetPin'], isNull);
    owner = j['token'] as String;
    await cmd(owner, 'create_meter', {
      'id': 'M-sec-1', 'meterNumber': '5001', 'clientName': 'عميل سري', 'password': '5813',
      'openingBalance': 250
    });
    // المسؤول ما يقدر يشيل رمز المالك من الإعدادات
    final (_, set) = await call('GET', '/api/settings', token: owner);
    expect(jsonEncode(set).contains('adminTwoFactorPin'), isFalse);
  });

  test('تزوير الشبكة بـ X-Forwarded-For ما يتجاوز قفل الشبكة', () async {
    var last = 0;
    for (var i = 0; i < 8; i++) {
      final (s, _) = await loginRaw(
          {'type': 'staff', 'username': 'nobody$i', 'password': 'x$i', 'deviceId': 'atk-$i'},
          ip: '66.6.6.6', spoof: '1.2.3.$i');
      last = s;
    }
    expect(last, 429, reason: 'العنوان الحقيقي من Cloudflare، والمزوّر ما ينفع');
    // شبكة ثانية ما تتأثر
    final (s2, _) = await loginRaw(
        {'type': 'staff', 'username': 'salem', 'password': 'Salem2026x', 'deviceId': 'salem-phone'},
        ip: '10.2.0.1');
    expect(s2, 200);
  });

  test('رد الدخول ما يكشف إذا اسم المستخدم موجود', () async {
    final real = <String>[], fake = <String>[];
    final realS = <int>[], fakeS = <int>[];
    for (var i = 0; i < 6; i++) {
      final (s1, j1) = await loginRaw(
          {'type': 'staff', 'username': 'salem', 'password': 'bad$i', 'deviceId': 'enum-a$i'},
          ip: '20.0.0.$i');
      final (s2, j2) = await loginRaw(
          {'type': 'staff', 'username': 'ghost-user', 'password': 'bad$i', 'deviceId': 'enum-b$i'},
          ip: '21.0.0.$i');
      realS.add(s1);
      fakeS.add(s2);
      real.add('${j1['error']}');
      fake.add('${j2['error']}');
    }
    expect(realS, fakeS);
    expect(real, fake, reason: 'نفس الرسائل حرفياً، ونفس القفل بعد 5');
    expect(realS.last, 429);
  });

  test('جهاز صاحب الحساب ما ينقفل بسبب محاولات المهاجم', () async {
    // salem دخل قبل من salem-phone، والحساب الحين مقفول من محاولات الاختبار اللي قبل
    final (s, j) = await loginRaw(
        {'type': 'staff', 'username': 'salem', 'password': 'Salem2026x', 'deviceId': 'salem-phone'},
        ip: '10.3.0.1');
    expect(s, 200, reason: '$j');
    // من جهاز غريب: مقفول
    final (s2, _) = await loginRaw(
        {'type': 'staff', 'username': 'salem', 'password': 'Salem2026x', 'deviceId': 'atk-new'},
        ip: '10.3.0.2');
    expect(s2, 429);
  });

  test('المحصّل: كلمة ضعيفة لازم تتغير، وما يستلم أي مبالغ أو جوالات', () async {
    final (s, j) = await loginRaw(
        {'type': 'staff', 'username': 'ali', 'password': '5555', 'deviceId': 'ali-phone'},
        ip: '10.4.0.1');
    expect(s, 200, reason: '$j');
    expect(j['mustChangePassword'], isTrue);
    var staff = j['token'] as String;
    await cmd(staff, 'record_reading',
        {'meterId': 'M-sec-1', 'month': 'يناير 2026', 'reading': 10}, expect: 403);
    await cmd(staff, 'change_password', {'oldPassword': '5555', 'newPassword': 'Ali2026xyz'});
    final (s2, j2) = await loginRaw(
        {'type': 'staff', 'username': 'ali', 'password': 'Ali2026xyz', 'deviceId': 'ali-phone'},
        ip: '10.4.0.1');
    expect(s2, 200, reason: '$j2');
    staff = j2['token'] as String;

    await cmd(owner, 'patch_meter', {
      'meterId': 'M-sec-1',
      'fields': {'phone': '777123456', 'invoiceNote': 'ملاحظة خاصة'}
    });
    await cmd(owner, 'pay', {'meterId': 'M-sec-1', 'amount': 50});

    const secret = [
      'phone', 'walletBalance', 'monthPayments', 'customMonthAmounts', 'openingBalance',
      'openingPayments', 'paidMonths', 'monthFees', 'notifications', 'email', 'invoiceNote',
      'recoveryCode', 'monthUnitPrices', 'tariffPerUnit', 'lastPaidAmount',
    ];
    final (_, list) = await call('GET', '/api/meters?since=0&v=2', token: staff);
    final doc = ((list['meters'] as List).first as Map)['doc'] as Map;
    for (final k in secret) {
      expect(doc.containsKey(k), isFalse, reason: 'المحصّل استلم $k');
    }
    expect(doc['meterNumber'], '5001');
    final (_, one) = await call('GET', '/api/meters/M-sec-1', token: staff);
    for (final k in secret) {
      expect((one['meter'] as Map).containsKey(k), isFalse, reason: 'المحصّل استلم $k');
    }
    final rec = await cmd(staff, 'record_reading',
        {'meterId': 'M-sec-1', 'month': 'يناير 2026', 'reading': 10});
    final rd = (rec['meter'] as Map)['doc'] as Map;
    for (final k in secret) {
      expect(rd.containsKey(k), isFalse, reason: 'رد القراءة فيه $k');
    }
    expect((rd['monthCurrentReadings'] as Map)['يناير 2026'], 10);
  });

  test('رقم عملية شخص ثاني ما يرجّع نتيجته', () async {
    const id = 'op-owner-secret-12345';
    await cmd(owner, 'pay', {'meterId': 'M-sec-1', 'amount': 1}, opId: id);
    final (s, j) = await loginRaw(
        {'type': 'staff', 'username': 'ali', 'password': 'Ali2026xyz', 'deviceId': 'ali-phone'},
        ip: '10.4.0.1');
    expect(s, 200, reason: '$j');
    await cmd(j['token'] as String, 'record_reading',
        {'meterId': 'M-sec-1', 'month': 'فبراير 2026', 'reading': 12}, opId: id, expect: 409);
  });

  test('المسؤول: رمز تحقق إجباري، والمالك ما يقدر يمسحه بتعديل الحساب', () async {
    var (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'admin', 'password': '1234', 'deviceId': 'adm-phone'},
        ip: '10.5.0.1');
    expect(s, 200, reason: '$j');
    var admin = j['token'] as String;
    await cmd(admin, 'change_password', {'oldPassword': '1234', 'newPassword': 'Admin2026x'});
    (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'admin', 'password': 'Admin2026x', 'deviceId': 'adm-phone'},
        ip: '10.5.0.1');
    expect(j['mustSetPin'], isTrue);
    admin = j['token'] as String;
    await cmd(admin, 'pay', {'meterId': 'M-sec-1', 'amount': 1}, expect: 403);
    await cmd(admin, 'set_my_pin', {'pin': '5938', 'password': 'Admin2026x'});
    // المالك يعدّل حساب المسؤول: الرمز يبقى
    final (_, set) = await call('GET', '/api/settings', token: owner);
    final acc = Map<String, dynamic>.from(((set['settings']['adminAccounts'] as List)
        .firstWhere((a) => a['username'] == 'admin')) as Map);
    expect(acc.containsKey('pin'), isFalse);
    await cmd(owner, 'save_admin', {'admin': {...acc, 'name': 'مسؤول معدّل', 'password': ''}});
    (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'admin', 'password': 'Admin2026x', 'deviceId': 'adm-phone'},
        ip: '10.5.0.1');
    expect(s, 401, reason: 'بدون الرمز ما يدخل');
    (s, j) = await loginRaw({
      'type': 'admin', 'username': 'admin', 'password': 'Admin2026x', 'pin': '5938',
      'deviceId': 'adm-phone'
    }, ip: '10.5.0.1');
    expect(s, 200, reason: '$j');
    await cmd(j['token'] as String, 'pay', {'meterId': 'M-sec-1', 'amount': 1});
  });

  test('حد لطلبات «نسيت كلمة المرور» من نفس الشبكة', () async {
    var last = 0;
    for (var i = 0; i < 11; i++) {
      final (s, _) = await call('POST', '/api/auth/forgot',
          body: {'meterNumber': '5001', 'clientName': 'x$i'},
          headers: {'cf-connecting-ip': '30.0.0.1'});
      last = s;
    }
    expect(last, 429);
  });

  test('مسؤول جديد يضيفه المالك من التطبيق يقدر يدخل، ويُطلب منه يغيّر كلمته ويحط رمزه', () async {
    // التطبيق يرسل الكلمة المؤقتة مشفّرة
    await cmd(owner, 'save_admin', {
      'admin': {
        'id': 'ADM-new-1',
        'name': 'مسؤول جديد',
        'username': 'newadmin',
        'password': PasswordSecurityUtil.hashPassword('Temp2026'),
        'phone': '777',
        'isActive': true,
      }
    });
    var (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'newadmin', 'password': 'Temp2026', 'deviceId': 'new-adm-phone'},
        ip: '10.9.0.1');
    expect(s, 200, reason: '$j');
    expect(j['mustChangePassword'], isTrue);
    expect(j['mustSetPin'], isTrue);
    var t = j['token'] as String;
    await cmd(t, 'change_password', {'oldPassword': 'Temp2026', 'newPassword': 'NewAdm2026x'});
    (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'newadmin', 'password': 'NewAdm2026x', 'deviceId': 'new-adm-phone'},
        ip: '10.9.0.1');
    expect(s, 200, reason: '$j');
    t = j['token'] as String;
    await cmd(t, 'set_my_pin', {'pin': '4826', 'password': 'NewAdm2026x'});
    (s, j) = await loginRaw({
      'type': 'admin', 'username': 'newadmin', 'password': 'NewAdm2026x', 'pin': '4826',
      'deviceId': 'new-adm-phone'
    }, ip: '10.9.0.1');
    expect(s, 200, reason: '$j');
    expect(j['mustSetPin'], isNot(true));
    await cmd(j['token'] as String, 'pay', {'meterId': 'M-sec-1', 'amount': 1});
  });
}
