// البريد (Brevo) وإشعارات الجوال: تأكيد البريد بالكود، الاستعادة بالبريد،
// إلغاء الاشتراك، وتسجيل رمز الجوال. البريد ما يطلع فعلاً: نلقطه بعميل وهمي.
import 'dart:convert';
import 'dart:io';

import 'package:dawadiya_core/api_client.dart';
import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:test/test.dart';

void main() {
  late Pool<void> pool;
  late HttpServer server;
  late String base;
  final sent = <Map<String, dynamic>>[];

  String lastCode() {
    final m = RegExp(r'(\d{6})').firstMatch('${sent.last['subject']}');
    return m!.group(1)!;
  }

  setUpAll(() async {
    pool = openPool(DbConfig.fromEnv());
    await pool.execute('DROP SCHEMA public CASCADE');
    await pool.execute('CREATE SCHEMA public');
    await DawadiyaApi.bootstrap(pool, ownerPassword: 'owner-pass', seedTestAccounts: true);
    final mock = MockClient((req) async {
      if (req.url.host == 'api.brevo.com') {
        sent.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response('{"messageId":"x"}', 201);
      }
      return http.Response('nope', 404);
    });
    final out = Outbound(
      const OutboundConfig(brevoApiKey: 'test-key', mailFrom: 'noreply@test.local', publicUrl: 'https://x', mailReplyTo: 'support@test.local'),
      unsubSecret: 'unsub-secret',
      client: mock,
    );
    final api = DawadiyaApi(pool, TokenSigner('mail-secret-mail-secret-mail-secret-12'), outbound: out);
    server = await io.serve(api.handler, InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';

    final admin = DawadiyaApiClient('$base/');
    expect((await admin.login(type: 'admin', username: 'admin', password: '1234')).ok, isTrue);
    final r = await admin.command('create_meter', {
      'id': 'M-mail-1', 'meterNumber': '7701', 'clientName': 'سالم', 'password': '4826',
    }, opId: 'op-mail-1');
    expect(r.ok, isTrue, reason: r.error);
    // كأن العميل غيّر كلمته المؤقتة (عشان ما يوقفه «غيّر كلمتك أول»)
    await pool.execute(
        "UPDATE meters SET doc = jsonb_set(doc, '{passwordChanged}', 'true') WHERE id = 'M-mail-1'");
  });

  tearDownAll(() async {
    await server.close(force: true);
    await pool.close();
  });

  Future<DawadiyaApiClient> client(String pw) async {
    final c = DawadiyaApiClient('$base/');
    final r = await c.login(type: 'client', meterNumber: '7701', clientName: 'سالم', password: pw);
    expect(r.ok, isTrue, reason: r.error);
    return c;
  }

  test('تأكيد البريد بالكود، والكود الغلط مرفوض', () async {
    final c = await client('4826');
    var r = await c.command('email_send_code', {'email': 'bad'}, opId: 'op-email-1');
    expect(r.ok, isFalse);
    r = await c.command('email_send_code', {'email': 'Salem@Example.com'}, opId: 'op-email-2');
    expect(r.ok, isTrue, reason: r.error);
    expect(sent.last['to'][0]['email'], 'salem@example.com');
    expect(sent.last['replyTo']['email'], 'support@test.local');
    // صيغة زر «نسخ الرمز» في جيميل: الرمز في العنوان وأول سطر في النص
    final sentCode = RegExp(r'(\d{6})').firstMatch('${sent.last['subject']}')!.group(1);
    expect('${sent.last['subject']}', startsWith('Verification code: $sentCode'));
    expect('${sent.last['textContent']}', startsWith('Your verification code is $sentCode.'));
    final code = lastCode();
    r = await c.command('email_verify', {'code': code == '111111' ? '222222' : '111111'}, opId: 'op-email-3');
    expect(r.ok, isFalse);
    r = await c.command('email_verify', {'code': code}, opId: 'op-email-4');
    expect(r.ok, isTrue, reason: r.error);
    final doc = (r.body['meter'] as Map)['doc'] as Map;
    expect(doc['emailVerified'], 'salem@example.com');
    // العميل ما يقدر يزوّر «مؤكد» بنفسه
    final p = await c.command('patch_meter', {
      'meterId': 'M-mail-1',
      'fields': {'emailVerified': 'x@y.z'}
    }, opId: 'op-email-5');
    expect(p.ok, isFalse);
    // إشعار التأكيد نفسه يوصل نسخة على البريد (بعد الحفظ)
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(sent.any((m) => '${m['subject']}'.contains('تم تأكيد بريدك')), isTrue);
    expect(sent.last['headers']['List-Unsubscribe'], contains('/u?m=M-mail-1'));
  });

  test('نسيت كلمة المرور: كود على البريد المؤكد يغيّر الكلمة', () async {
    final anon = DawadiyaApiClient('$base/');
    // اسم غلط: الرد «تم» بس ما يطلع بريد
    final before = sent.length;
    var r = await anon.emailReset(
        {'meterNumber': '7701', 'clientName': 'غلط', 'email': 'salem@example.com'});
    // نفس الرد دايماً (ما يكشف أي البيانات صحيحة)، بس ما يطلع بريد
    expect(r.ok, isTrue);
    expect(sent.length, before);
    r = await anon.emailReset(
        {'meterNumber': '7701', 'clientName': 'سالم', 'email': 'other@example.com'});
    expect(r.ok, isTrue);
    expect(sent.length, before);
    r = await anon.emailReset(
        {'meterNumber': '7701', 'clientName': 'سالم', 'email': 'Salem@Example.com'});
    expect(r.ok, isTrue);
    expect(sent.length, before + 1);
    final code = lastCode();
    r = await anon.recover({
      'type': 'client', 'meterNumber': '7701', 'clientName': 'سالم',
      'code': code, 'newPassword': 'Rk7#mq29',
    });
    expect(r.ok, isTrue, reason: r.error);
    // الكود انستخدم: ما يشتغل مرة ثانية
    r = await anon.recover({
      'type': 'client', 'meterNumber': '7701', 'clientName': 'سالم',
      'code': code, 'newPassword': 'Zt4#pw81',
    });
    expect(r.ok, isFalse);
    await client('Rk7#mq29');
  });

  test('قوالب الرسائل وعبارة المناسبة تطبق على السداد الجديد', () async {
    final today = DateTime.now();
    String d(DateTime x) => '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    final tpl = jsonEncode({
      'payment': {'title': 'شكراً {الاسم}', 'body': 'وصلتنا دفعتك {المبلغ} ر.ي. {حالة_الحساب}'}
    });
    final occ = jsonEncode([
      {'id': 'o1', 'name': 'العيد', 'text': 'عيدكم مبارك 🎉', 'start': d(today), 'end': d(today)}
    ]);
    await pool.execute(Sql.named(
        "UPDATE store_settings SET doc = jsonb_set(jsonb_set(doc, '{messageTemplates}', @t::jsonb), '{occasions}', @o::jsonb) WHERE id = 1"),
        parameters: {'t': tpl, 'o': occ});
    final admin = DawadiyaApiClient('$base/');
    expect((await admin.login(type: 'admin', username: 'admin', password: '1234')).ok, isTrue);
    final r = await admin.command('pay', {'meterId': 'M-mail-1', 'amount': 5}, opId: 'op-tpl-pay-1');
    expect(r.ok, isTrue, reason: r.error);
    final n = (((r.body['meter'] as Map)['doc'] as Map)['notifications'] as List).first as Map;
    expect(n['title'], 'شكراً سالم');
    expect('${n['body']}', startsWith('عيدكم مبارك 🎉'));
    expect('${n['body']}', contains('وصلتنا دفعتك 5.00 ر.ي.'));
  });

  test('رسالة جماعية: إشعار التطبيق والبريد حسب الاختيار', () async {
    final admin = DawadiyaApiClient('$base/');
    expect((await admin.login(type: 'admin', username: 'admin', password: '1234')).ok, isTrue);
    var r = await admin.command('send_broadcast', {
      'title': 'جمعة مباركة', 'body': 'تقبّل الله منا ومنكم',
      'channels': {'app': false, 'push': false, 'email': false},
    }, opId: 'op-bc-0001');
    expect(r.ok, isFalse);
    r = await admin.command('send_broadcast', {
      'title': 'جمعة مباركة', 'body': 'تقبّل الله منا ومنكم',
      'channels': {'app': true, 'push': false, 'email': true},
      'audience': 'all',
    }, opId: 'op-bc-0002');
    expect(r.ok, isTrue, reason: r.error);
    expect(r.body['count'], greaterThanOrEqualTo(1));
    expect(r.body['email'], greaterThanOrEqualTo(1));
    final doc = await pool.execute("SELECT doc FROM meters WHERE id = 'M-mail-1'");
    final notes = ((doc.first[0] as Map)['notifications'] as List).cast<Map>();
    expect(notes.any((x) => x['title'] == 'جمعة مباركة'), isTrue);
    for (var i = 0; i < 20 && !sent.any((m) => m['subject'] == 'جمعة مباركة'); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    expect(sent.any((m) => m['subject'] == 'جمعة مباركة'), isTrue);
  });

  test('إلغاء الاشتراك من الرابط، والتوقيع الغلط مرفوض', () async {
    final bad = await http.get(Uri.parse('$base/u?m=M-mail-1&s=0000'));
    expect(bad.statusCode, 400);
    final unsub = sent
        .map((m) => '${m['headers']?['List-Unsubscribe'] ?? ''}')
        .lastWhere((h) => h.isNotEmpty);
    final path = unsub.substring(unsub.indexOf('/u?'), unsub.length - 1);
    final ok = await http.get(Uri.parse('$base$path'));
    expect(ok.statusCode, 200);
    final r = await pool.execute("SELECT doc->>'emailVerified' FROM meters WHERE id = 'M-mail-1'");
    expect(r.first[0], '');
  });

  test('تسجيل رمز الجوال للإشعارات', () async {
    final c = await client('Rk7#mq29');
    var r = await c.pushRegister('short');
    expect(r.ok, isFalse);
    r = await c.pushRegister('fcm-token-abcdefghijklmnopqrstuvwxyz');
    expect(r.ok, isTrue, reason: r.error);
    final t = await pool.execute("SELECT meter_id FROM push_tokens WHERE token = 'fcm-token-abcdefghijklmnopqrstuvwxyz'");
    expect(t.first[0], 'M-mail-1');
    r = await c.pushUnregister('fcm-token-abcdefghijklmnopqrstuvwxyz');
    expect(r.ok, isTrue);
    final t2 = await pool.execute('SELECT count(*) FROM push_tokens');
    expect(t2.first[0], 0);
  });
}
