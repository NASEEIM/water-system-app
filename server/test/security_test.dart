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

  test('المسؤول: رمز التحقق اختياري، ولو حطه المالك ما يقدر يمسحه بتعديل الحساب', () async {
    var (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'admin', 'password': '1234', 'deviceId': 'adm-phone'},
        ip: '10.5.0.1');
    expect(s, 200, reason: '$j');
    var admin = j['token'] as String;
    await cmd(admin, 'change_password', {'oldPassword': '1234', 'newPassword': 'Admin2026x'});
    (s, j) = await loginRaw(
        {'type': 'admin', 'username': 'admin', 'password': 'Admin2026x', 'deviceId': 'adm-phone'},
        ip: '10.5.0.1');
    expect(j['mustSetPin'], isNot(true));
    admin = j['token'] as String;
    // بدون رمز يشتغل عادي
    await cmd(admin, 'pay', {'meterId': 'M-sec-1', 'amount': 1});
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

  test('المحصّل: رمز تحقق اختياري يُطلب في الجوال الجديد، ويقدر يلغيه', () async {
    var (s, j) = await loginRaw(
        {'type': 'staff', 'username': 'ali', 'password': 'Ali2026xyz', 'deviceId': 'ali-a'},
        ip: '10.6.0.1');
    expect(s, 200, reason: '$j');
    var t = j['token'] as String;
    final set = await cmd(t, 'set_my_pin', {'pin': '7391', 'password': 'Ali2026xyz'});
    expect(set['trustToken'], isNotNull);
    // جوال جديد بدون رمز: يطلب الرمز
    (s, j) = await loginRaw(
        {'type': 'staff', 'username': 'ali', 'password': 'Ali2026xyz', 'deviceId': 'ali-b'},
        ip: '10.6.0.1');
    expect(s, 401);
    expect('${j['error']}', contains('رمز التحقق'));
    // الجوال الموثّق ما يطلبه
    (s, j) = await loginRaw({
      'type': 'staff', 'username': 'ali', 'password': 'Ali2026xyz', 'deviceId': 'ali-a',
      'trustToken': set['trustToken']
    }, ip: '10.6.0.1');
    expect(s, 200, reason: '$j');
    // بالرمز يدخل من الجوال الجديد
    (s, j) = await loginRaw({
      'type': 'staff', 'username': 'ali', 'password': 'Ali2026xyz', 'deviceId': 'ali-b', 'pin': '7391'
    }, ip: '10.6.0.1');
    expect(s, 200, reason: '$j');
    t = j['token'] as String;
    await cmd(t, 'remove_my_pin', {'password': 'Ali2026xyz'});
    (s, j) = await loginRaw(
        {'type': 'staff', 'username': 'ali', 'password': 'Ali2026xyz', 'deviceId': 'ali-c'},
        ip: '10.6.0.1');
    expect(s, 200, reason: '$j');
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

  test('مسؤول جديد يضيفه المالك من التطبيق يقدر يدخل، ويُطلب منه يغيّر كلمته، والرمز اختياري', () async {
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
    expect(j['mustSetPin'], isNot(true));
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

  test('الجوال الموثّق: رمز التحقق أول مرة بس، وينلغي مع تغيير الكلمة', () async {
    Map<String, dynamic> ownerLogin(String device, {String? pin, String? trust, String pw = 'Owner2026x'}) => {
          'type': 'admin', 'username': 'owner', 'password': pw, 'deviceId': device,
          if (pin != null) 'pin': pin,
          if (trust != null) 'trustToken': trust,
        };
    // أول دخول بالرمز من جوالين: كل جوال ياخذ رمز توثيق
    var (s, j) = await loginRaw(ownerLogin('owner-tab', pin: '4827'), ip: '10.12.0.1');
    expect(s, 200, reason: '$j');
    final trust = j['trustToken'] as String;
    (s, j) = await loginRaw(ownerLogin('owner-old', pin: '4827'), ip: '10.12.0.2');
    expect(s, 200, reason: '$j');
    final trustOld = j['trustToken'] as String;
    expect(trustOld, isNot(trust));
    // بعدها نفس الجوال بدون الرمز
    (s, j) = await loginRaw(ownerLogin('owner-tab', trust: trust), ip: '10.12.0.1');
    expect(s, 200, reason: '$j');
    expect(j.containsKey('trustToken'), isFalse);
    final tok = j['token'] as String;
    // نفس رمز التوثيق من جوال ثاني، أو رمز مزوّر: ما ينفع
    (s, _) = await loginRaw(ownerLogin('thief-phone', trust: trust), ip: '10.12.0.3');
    expect(s, 401);
    (s, _) = await loginRaw(ownerLogin('owner-tab', trust: 'Tfake-token-123'), ip: '10.12.0.4');
    expect(s, 401);
    // الرمز الموثّق ما يغني عن كلمة المرور
    (s, _) = await loginRaw(ownerLogin('owner-tab', trust: trust, pw: 'Wrong2026x'), ip: '10.12.0.5');
    expect(s, 401);
    // تغيير الكلمة يحتاج رمز التحقق
    final bad = await cmd(tok, 'change_password',
        {'oldPassword': 'Owner2026x', 'newPassword': 'Owner2027x'}, expect: 403);
    expect('${bad['error']}', contains('رمز التحقق'));
    await cmd(tok, 'change_password',
        {'oldPassword': 'Owner2026x', 'newPassword': 'Owner2027x', 'pin': '4827'});
    // الجوال اللي غيّر الكلمة يبقى موثّق، والثاني يرجع يطلب الرمز
    (s, j) = await loginRaw(ownerLogin('owner-tab', trust: trust, pw: 'Owner2027x'), ip: '10.12.0.6');
    expect(s, 200, reason: '$j');
    owner = j['token'] as String;
    (s, _) = await loginRaw(ownerLogin('owner-old', trust: trustOld, pw: 'Owner2027x'), ip: '10.12.0.7');
    expect(s, 401);
  });

  test('مسافر/مقفول وتقرير المحصّلين', () async {
    await cmd(owner, 'create_meter', {
      'id': 'M-skip-1', 'meterNumber': '5901', 'clientName': 'عميل مسافر', 'password': '5813',
      'openingBalance': 100
    });
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    final month = '${kArabicMonthNames[now.month - 1]} ${now.year}';
    await cmd(owner, 'mark_skipped', {'meterId': 'M-skip-1', 'month': month, 'reason': 'زعلان'},
        expect: 409);
    final r = await cmd(owner, 'mark_skipped',
        {'meterId': 'M-skip-1', 'month': month, 'reason': 'مسافر', 'note': 'يرجع بعد العيد'});
    final doc = (r['meter'] as Map)['doc'] as Map;
    expect(((doc['monthSkips'] as Map)[month] as Map)['reason'], 'مسافر');
    final (s1, rep) = await call('GET', '/api/collector_report?month=${Uri.encodeQueryComponent(month)}',
        token: owner);
    expect(s1, 200, reason: '$rep');
    expect((rep['collectors'] as List).any((x) => x['skipped'] == 1), isTrue);
    // لما ينقرأ، السبب ينمسح
    final rr = await cmd(owner, 'record_reading', {'meterId': 'M-skip-1', 'month': month, 'reading': 5});
    expect(((rr['meter'] as Map)['doc'] as Map)['monthSkips'], isEmpty);
  });

  test('المحصّل يستلم مبلغ: الدين ينقص فوراً، والمبلغ عنده لين يسلّمه', () async {
    await cmd(owner, 'create_meter', {
      'id': 'M-cash-1', 'meterNumber': '5101', 'clientName': 'عميل نقدي', 'password': '5813',
      'openingBalance': 1000
    });
    Future<double> unpaid() async {
      final (_, one) = await call('GET', '/api/meters/M-cash-1', token: owner);
      return MeterRecord.fromJson(Map<String, dynamic>.from(one['meter'] as Map)).totalUnpaidAmount;
    }

    final (s, j) = await loginRaw(
        {'type': 'staff', 'username': 'ali', 'password': 'Ali2026xyz', 'deviceId': 'ali-phone'},
        ip: '10.13.0.1');
    expect(s, 200, reason: '$j');
    final staff = j['token'] as String;
    final got = await cmd(staff, 'collect_cash', {'meterId': 'M-cash-1', 'amount': 400});
    expect(got['heldTotal'], 400);
    expect(((got['meter'] as Map)['doc'] as Map).containsKey('openingPayments'), isFalse,
        reason: 'المحصّل ما يستلم المبالغ');
    expect(await unpaid(), 600);
    final second = await cmd(staff, 'collect_cash', {'meterId': 'M-cash-1', 'amount': 100});
    expect(second['heldTotal'], 500);
    expect(await unpaid(), 500);
    // العميل وصله إشعار
    final (_, one) = await call('GET', '/api/meters/M-cash-1', token: owner);
    expect(jsonEncode(one).contains('استلام مبلغ'), isTrue);

    var (_, mine) = await call('GET', '/api/custody', token: staff);
    expect((mine['items'] as List).where((x) => x['status'] == 'held').length, 2);
    // المحصّل ما يسلّم لنفسه ولا يلغي
    await cmd(staff, 'hand_over_cash', {'collector': 'ali'}, expect: 403);
    await cmd(staff, 'cancel_cash', {'custodyId': second['custodyId'], 'reason': 'x'}, expect: 403);
    // المالك يلغي المبلغ الغلط: الدين يرجع
    await cmd(owner, 'cancel_cash', {'custodyId': second['custodyId'], 'reason': 'انكتب مرتين'});
    expect(await unpaid(), 600);
    await cmd(owner, 'cancel_cash', {'custodyId': second['custodyId'], 'reason': 'مرة ثانية'},
        expect: 409);

    // مسؤول جديد يشوف السجل من يوم ما انضاف بس
    await cmd(owner, 'save_admin', {
      'admin': {
        'id': 'ADM-late-1', 'name': 'مسؤول متأخر', 'username': 'late',
        'password': PasswordSecurityUtil.hashPassword('Late2026x'), 'isActive': true,
      }
    });
    await cmd(staff, 'collect_cash', {'meterId': 'M-cash-1', 'amount': 50});
    final (ls, lj) = await loginRaw(
        {'type': 'admin', 'username': 'late', 'password': 'Late2026x', 'deviceId': 'late-phone'},
        ip: '10.13.0.2');
    expect(ls, 200, reason: '$lj');
    final (_, ev) = await call('GET', '/api/events?types=pay&limit=100', token: lj['token'] as String);
    expect((ev['events'] as List).length, 1, reason: 'سداد واحد بعد إضافته');
    final (_, evo) = await call('GET', '/api/events?types=pay&limit=100', token: owner);
    expect((evo['events'] as List).length, greaterThan(3));

    // المالك استلم من المحصّل: كل اللي عنده
    final h = await cmd(owner, 'hand_over_cash', {'collector': 'ali'});
    expect(h['count'], 2);
    expect(h['amount'], 450);
    (_, mine) = await call('GET', '/api/custody', token: staff);
    expect((mine['items'] as List).where((x) => x['status'] == 'held'), isEmpty);
    await cmd(owner, 'hand_over_cash', {'collector': 'ali'}, expect: 409);
  });

  test('تحويل لسداد فاتورة: لما ينعتمد تتسدد الفاتورة مباشرة', () async {
    final now = DateTime.now();
    final month = '${kArabicMonthNames[now.month - 1]} ${now.year}';
    await cmd(owner, 'set_unit_price', {'price': 50});
    await cmd(owner, 'record_reading', {'meterId': 'M-cash-1', 'month': month, 'reading': 20});
    final (s, j) = await loginRaw(
        {'type': 'client', 'meterNumber': '5101', 'clientName': 'عميل نقدي', 'password': '5813',
         'deviceId': 'cl-cash'}, ip: '10.14.0.1');
    expect(s, 200, reason: '$j');
    final cl = j['token'] as String;
    await cmd(cl, 'change_password', {'oldPassword': '5813', 'newPassword': '582047'});
    final dep = await cmd(cl, 'submit_deposit', {
      'amount': 5000, 'channel': 'الكريمي', 'receiptLabel': 'KR-5101-1', 'forMonth': month,
    });
    expect((dep['deposit'] as Map)['forMonth'], month);
    final ok = await cmd(owner, 'confirm_deposit', {'depositId': (dep['deposit'] as Map)['id']});
    final m = MeterRecord.fromJson(Map<String, dynamic>.from((ok['meter'] as Map)['doc'] as Map));
    expect(m.totalUnpaidAmount, 0);
    expect(m.isMonthPaid(month), isTrue);
    expect(m.walletBalance, greaterThan(0), reason: 'الزايد يروح للمحفظة');
  });

  test('عداد بدون كلمة = 1111 مؤقتة، والاسم يتسامح بالحروف المتشابهة بس', () async {
    await cmd(owner, 'create_meter', {'id': 'M-name-1', 'meterNumber': '5201', 'clientName': 'يحيى حاج'});
    Future<int> login(String name, String pw, String ip) async {
      final (s, _) = await loginRaw({
        'type': 'client', 'meterNumber': '5201', 'clientName': name, 'password': pw,
        'deviceId': 'cl-name-$ip',
      }, ip: ip);
      return s;
    }

    expect(await login('يحيي حاج', '1111', '10.15.0.1'), 200, reason: 'ى/ي');
    expect(await login(' يحيى  حاج ', '1111', '10.15.0.2'), 200, reason: 'مسافات');
    expect(await login('محيى حاج', '1111', '10.15.0.3'), 401, reason: 'حرف مختلف');
    expect(await login('يحيى حاج', '2222', '10.15.0.4'), 401, reason: 'الكلمة بالضبط');
    final (s, j) = await loginRaw({
      'type': 'client', 'meterNumber': '5201', 'clientName': 'يحيى حاج', 'password': '1111',
      'deviceId': 'cl-name-x',
    }, ip: '10.15.0.5');
    expect(s, 200, reason: '$j');
    expect(j['mustChangePassword'], isTrue, reason: '1111 مؤقتة');
    // سجل التحصيل بفلترة الفترة والعداد
    final (_, all) = await call('GET',
        '/api/custody?from=2020-01-01T00:00:00Z&to=2100-01-01T00:00:00Z&meterId=M-cash-1',
        token: owner);
    expect((all['items'] as List).length, 3, reason: '$all');
    final (_, none) = await call('GET',
        '/api/custody?from=2020-01-01T00:00:00Z&to=2020-02-01T00:00:00Z', token: owner);
    expect(none['items'], isEmpty);
  });

  test('الفحص النهائي: العُهدة، حد الدين، الكلمة المؤقتة، الإشعارات، الإيصالات', () async {
    final (ast, aj) = await loginRaw({
      'type': 'admin', 'username': 'admin', 'password': 'Admin2026x', 'pin': '5938',
      'deviceId': 'adm-phone'
    }, ip: '10.16.0.1');
    expect(ast, 200, reason: '$aj');
    final admin = aj['token'] as String;
    // المسؤول يستلم، وما يقدر يقفل عُهدته بنفسه
    await cmd(owner, 'create_meter', {
      'id': 'M-fin-1', 'meterNumber': '5301', 'clientName': 'عميل الفحص', 'password': '5813',
      'openingBalance': 300
    });
    final got = await cmd(admin, 'collect_cash', {'meterId': 'M-fin-1', 'amount': 100});
    await cmd(admin, 'hand_over_cash', {'collector': 'admin', 'collectorRole': 'admin'}, expect: 403);
    await cmd(admin, 'cancel_cash', {'custodyId': got['custodyId'], 'reason': 'x'}, expect: 403);
    await cmd(owner, 'hand_over_cash', {'collector': 'admin', 'collectorRole': 'admin'});
    // أكبر من الدين: يُقبل، والزايد يروح لمحفظة العميل ويتعلّم في السجل
    final over = await cmd(admin, 'collect_cash', {'meterId': 'M-fin-1', 'amount': 250});
    expect(over['toWallet'], 50);
    final od = MeterRecord.fromJson(
        Map<String, dynamic>.from((over['meter'] as Map)['doc'] as Map)..['password'] = '');
    expect(od.totalUnpaidAmount, 0);
    expect(od.walletBalance, 50);
    expect(jsonEncode(od.notifications).contains('زيادة أُضيفت لمحفظتك'), isTrue);
    final (_, cl0) = await call('GET', '/api/custody?meterId=M-fin-1', token: owner);
    expect((cl0['items'] as List).any((x) => x['toWallet'] == 50), isTrue);

    // عميل على كلمة مؤقتة: يشوف اسمه ورقمه بس لين يغيّرها
    final (cs, cj) = await loginRaw({
      'type': 'client', 'meterNumber': '5301', 'clientName': 'عميل الفحص', 'password': '5813',
      'deviceId': 'cl-fin'
    }, ip: '10.16.0.2');
    expect(cs, 200, reason: '$cj');
    final cl = cj['token'] as String;
    var (s, j) = await call('GET', '/api/meters/M-fin-1', token: cl);
    expect(s, 403);
    (s, j) = await call('GET', '/api/me', token: cl);
    expect(s, 200);
    expect((j['meter'] as Map).containsKey('openingBalance'), isFalse);
    expect((j['meter'] as Map)['clientName'], 'عميل الفحص');
    await cmd(cl, 'change_password', {'oldPassword': '5813', 'newPassword': '582047'});
    (s, j) = await call('GET', '/api/meters/M-fin-1', token: cl);
    expect(s, 200, reason: '$j');
    // العميل ما يقدر يزوّر إشعار «استلام مبلغ»
    final notes = List<Map<String, dynamic>>.from(
        ((j['meter'] as Map)['notifications'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
    await cmd(cl, 'patch_meter', {
      'meterId': 'M-fin-1',
      'fields': {
        'notifications': [
          {'id': 'fake-1', 'title': 'استلام مبلغ 💵', 'body': 'FAKE-XYZ-RECEIPT', 'read': false},
          for (final n in notes) {...n, 'body': 'EDITED-BODY-X', 'read': true},
        ]
      }
    });
    (s, j) = await call('GET', '/api/meters/M-fin-1', token: cl);
    final after = (j['meter'] as Map)['notifications'] as List;
    expect(after.length, notes.length);
    expect(jsonEncode(after).contains('FAKE-XYZ'), isFalse);
    expect(jsonEncode(after).contains('EDITED-BODY-X'), isFalse);
    expect(after.every((n) => (n as Map)['read'] == true), isTrue);
    // نفس الإيصال بأرقام عربية أو رموز: مكرر
    await cmd(cl, 'submit_deposit', {'amount': 50, 'channel': 'جيب', 'receiptLabel': 'TX-12345'});
    await cmd(cl, 'submit_deposit', {'amount': 50, 'channel': 'جيب', 'receiptLabel': 'tx ١٢٣٤٥'},
        expect: 409);
    await cmd(cl, 'submit_deposit', {'amount': 50, 'channel': 'Kuraimi', 'receiptLabel': 'TX-12345'},
        expect: 400);
    // قراءة فيها رقم زايد بالغلط
    await cmd(owner, 'record_reading',
        {'meterId': 'M-fin-1', 'month': '${kArabicMonthNames[DateTime.now().month - 1]} ${DateTime.now().year}',
         'reading': 99999}, expect: 400);
  });

  test('مسح التجارب يصفّر سجل الرقابة، والسجل يبقى سليم بعده', () async {
    // الجوال موثّق، بس المسح يحتاج رمز التحقق كمان
    final noPin = await cmd(owner, 'wipe_test_data', {'password': 'Owner2027x', 'confirm': 'مسح'},
        expect: 403);
    expect('${noPin['error']}', contains('رمز التحقق'));
    await cmd(owner, 'wipe_test_data', {'password': 'Owner2027x', 'confirm': 'مسح', 'pin': '4827'});
    final n = await pool.execute('SELECT count(*), min(type) FROM events');
    expect(n.first[0], 1);
    expect(n.first[1], 'wipe_test_data');
    final c = await pool.execute('SELECT count(*) FROM cash_custody');
    expect(c.first[0], 0);
    final (_, v) = await call('GET', '/api/events/verify', token: owner);
    expect(v['ok'], isTrue, reason: '$v');
    // السجل يرجع للإضافة فقط بعد المسح
    expect(() => pool.execute('DELETE FROM events'), throwsA(anything));
  });
}
