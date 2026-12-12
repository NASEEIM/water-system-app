// تنبيهات تيليجرام: نصوص الأمان والتقرير اليومي (بدون إرسال فعلي)

import 'dart:convert';
import 'dart:io';

import 'package:dawadiya_core/dawadiya_core.dart' show formatFullTimestamp;
import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  late Pool<void> pool;

  setUpAll(() async {
    pool = openPool(DbConfig.fromEnv(), maxConnections: 4);
    await pool.execute('DROP SCHEMA public CASCADE');
    await pool.execute('CREATE SCHEMA public');
    await DawadiyaApi.bootstrap(pool, ownerPassword: 'owner-pass');
  });

  tearDownAll(() async => pool.close());

  test('المبالغ بالفواصل', () {
    expect(money(1234567.5), '1,234,567.50 ر.ي');
    expect(money(85000), '85,000 ر.ي');
    expect(money(0), '0 ر.ي');
  });

  test('بداية يوم الرياض بتوقيت UTC', () {
    final s = riyadhDayStartUtc(DateTime.utc(2026, 12, 11, 10));
    expect(s, DateTime.utc(2026, 12, 10, 21));
    expect(riyadhStamp(DateTime.utc(2026, 12, 10, 21, 5)), 'الجمعة 11-12-2026 الساعة 12:05 ص');
  });

  test('نص تنبيه إلغاء السداد', () {
    final t = securityText(
      type: 'cancel_month_payments',
      actor: 'أحمد',
      role: 'admin',
      payload: {'month': 'مارس 2026', 'amount': 1500},
      meterNumber: '90001',
      clientName: 'نسيم',
      atUtc: DateTime.utc(2026, 12, 11, 9),
    )!;
    expect(t, contains('إلغاء سداد'));
    expect(t, contains('1,500 ر.ي'));
    expect(t, contains('90001 — نسيم'));
    expect(t, contains('أحمد (مسؤول)'));
    expect(t, contains('الجمعة 11-12-2026 الساعة 12:00 م'));
  });

  test('تغيير كلمة مرور عميل ما يرسل تنبيه', () {
    expect(
        securityText(
            type: 'change_password',
            actor: 'x',
            role: 'client',
            payload: const {},
            atUtc: DateTime.now()),
        isNull);
    expect(securityText(type: 'pay', actor: 'x', role: 'admin', payload: const {}, atUtc: DateTime.now()),
        isNull);
  });

  test('التقرير اليومي يجمع عمليات اليوم', () async {
    await pool.execute(Sql.named(
        "INSERT INTO meters (id, meter_number, doc) VALUES ('M1', '90001', @d::jsonb)"),
        parameters: {'d': jsonEncode({'id': 'M1', 'meterNumber': '90001', 'clientName': 'نسيم'})});
    Future<void> ev(String type, Map<String, dynamic> payload, {String actor = 'أحمد'}) =>
        pool.runTx((tx) => appendEvent(tx,
            actor: actor, role: 'admin', type: type, meterId: 'M1', payload: payload));
    await ev('pay', {'amount': 1000.5, 'fromWallet': false});
    await ev('pay', {'amount': 500, 'fromWallet': false});
    await ev('pay', {'amount': 200, 'fromWallet': true});
    await ev('cancel_month_payments', {'month': 'مارس 2026', 'amount': 300});
    await ev('submit_deposit', {'amount': 5000});
    await ev('confirm_deposit', {'amount': 5000});
    await ev('confirm_deposit', {'amount': 2500}, actor: 'المالك');
    await ev('reject_deposit', {'note': ''});
    await ev('create_report', {'kind': 'leak'});
    await ev('update_report', {'status': 'resolved'});
    await pool.execute(Sql.named(
        "INSERT INTO deposits (id, meter_id, doc, status) VALUES ('D1', 'M1', @d::jsonb, 'pending')"),
        parameters: {'d': jsonEncode({'amount': 750})});
    await pool.execute(
        "INSERT INTO login_failures (kind, account, device_id) VALUES ('admin', 'x', 'dev1'), ('admin', 'x', 'dev1')");

    final dir = await Directory.systemTemp.createTemp('backups');
    File('${dir.path}/status.json').writeAsStringSync(jsonEncode({
      'at': DateTime.now().toUtc().toIso8601String(),
      'ok': true,
      'size': 3 * 1024 * 1024,
      'telegram': 'ok',
      'telegramSize': 1024 * 1024,
      'diskFreeKB': 40 * 1024 * 1024,
      'diskTotalKB': 100 * 1024 * 1024,
    }));

    final start = riyadhDayStartUtc(riyadhNow());
    final text = await buildDailyReport(pool, start, backupsDir: dir.path);
    expect(text, contains('المحصّل (نقد وتحويل): 1,500.50 ر.ي — 2 عملية'));
    // العنوان فيه التاريخ كامل بدون الساعة
    final t = riyadhNow();
    String two(int v) => v.toString().padLeft(2, '0');
    expect(text, contains('تقرير يوم ${formatFullTimestamp(t).split(' الساعة').first}'));
    expect(text, contains('${two(t.day)}-${two(t.month)}-${t.year}'));
    expect(text.split('\n').first, isNot(contains('الساعة')));
    expect(text, contains('سداد من المحافظ: 200 ر.ي — 1 عملية'));
    expect(text, contains('إلغاء سداد: 1 (300 ر.ي)'));
    expect(text, contains('✅ اعتُمد: 2 (7,500 ر.ي)'));
    expect(text, contains('❌ رُفض: 1'));
    expect(text, contains('⏳ ينتظر الحين: 1 (750 ر.ي)'));
    expect(text, contains('أحمد 2'));
    expect(text, contains('المالك 1'));
    expect(text, contains('جديدة: 1 • انحلت: 1'));
    expect(text, contains('محاولات دخول فاشلة: 2 (من 1 جهاز)'));
    expect(text, contains('عمليات حساسة: 1'));
    expect(text, contains('✅ النسخة الاحتياطية: 3.0 MB'));
    expect(text, contains('✅ نسخة تيليجرام المشفّرة'));
    expect(text, contains('المساحة الباقية: 40.0 GB (40%)'));

    // يوم أمس فاضي
    final yesterday =
        await buildDailyReport(pool, start.subtract(const Duration(days: 1)), backupsDir: dir.path);
    expect(yesterday, contains('المحصّل (نقد وتحويل): 0 ر.ي — 0 عملية'));
    await dir.delete(recursive: true);
  });

  test('بدون نسخة احتياطية يطلع تحذير', () async {
    final text = await buildDailyReport(pool, riyadhDayStartUtc(riyadhNow()),
        backupsDir: '/nonexistent-dir');
    expect(text, contains('⚠️ النسخة الاحتياطية: ما فيه معلومات'));
  });

  test('التقرير الشامل: جداول بكل تفاصيل الفترة', () async {
    await pool.execute(Sql.named(
        "INSERT INTO meters (id, meter_number, doc) VALUES ('M2', '90002', @d::jsonb) ON CONFLICT DO NOTHING"),
        parameters: {
          'd': jsonEncode({
            'id': 'M2',
            'meterNumber': '90002',
            'clientName': 'سعيد',
            'zoneName': 'الشمالية',
            'squareName': 'مربع 3',
          })
        });
    await pool.runTx((tx) => appendEvent(tx,
        actor: 'موظف: سالم',
        role: 'staff',
        type: 'record_reading',
        meterId: 'M2',
        payload: {'month': 'ديسمبر 2026', 'reading': 120, 'amount': 900}));
    await pool.runTx((tx) => appendEvent(tx,
        actor: 'المالك',
        role: 'owner',
        type: 'save_expense',
        payload: {'itemName': 'ماطور الضخ', 'amount': 3000, 'monthKey': 'ديسمبر 2026', 'edit': false}));

    // عملية انسجلت في الجوال قبل ساعتين (بدون نت) ووصلت الحين
    final made = DateTime.now().toUtc().subtract(const Duration(hours: 2)).microsecondsSinceEpoch;
    await pool.execute(Sql.named(
        "INSERT INTO processed_ops (op_id, actor, result) VALUES (@op, 'موظف: سالم', '{}'::jsonb)"),
        parameters: {'op': 'op-$made-abcd1234'});
    await pool.execute(Sql.named(
        "INSERT INTO processed_ops (op_id, actor, result) VALUES (@op, 'موظف: سالم', '{}'::jsonb)"),
        parameters: {'op': 'op-${DateTime.now().toUtc().microsecondsSinceEpoch}-ffff0000'});

    final p = ReportPeriod.day(riyadhDayStartUtc(riyadhNow()));
    final parts = await buildPeriodReport(pool, p);
    final all = parts.join('\n');
    expect(parts.first, startsWith('# 📅 التقرير اليومي'));
    expect(all, contains('| البند | العدد | المبلغ |'));
    expect(all, contains('90002'));
    expect(all, contains('سعيد'));
    expect(all, contains('الشمالية'));
    expect(all, contains('سالم'));
    expect(all, contains('ماطور الضخ'));
    expect(all, contains('1,500.50 ر.ي'));
    expect(all, contains('📖 قراءة'));
    expect(all, contains('📶 عمليات انسجلت بدون نت ووصلت بعدين'));
    expect(all, matches(RegExp(r'\| سالم \| 1 \|')));
    expect(all, contains('📈 نسبة تحصيل'));
    for (final m in parts) {
      expect(m.length, lessThanOrEqualTo(32768));
    }

    // الأسبوعي فيه مقارنة بالفترة اللي قبلها
    final w = await buildPeriodReport(pool, ReportPeriod.week(p.startUtc.subtract(const Duration(days: 3))));
    expect(w.first, contains('التغيّر'));
    expect(w.first, contains('الأسبوع اللي قبله'));
  });

  test('الفترات: الأسبوع من السبت للجمعة، والشهر بتوقيت الرياض', () {
    final w = ReportPeriod.week(DateTime.utc(2026, 12, 4, 21)); // السبت 5 ديسمبر
    expect(w.title, contains('السبت'));
    expect(w.title, contains('الجمعة'));
    expect(w.endUtc, DateTime.utc(2026, 12, 11, 21));
    final m = ReportPeriod.month(2026, 1);
    expect(m.startUtc, DateTime.utc(2025, 12, 31, 21));
    expect(m.previous.title, contains('ديسمبر 2025'));
    expect(m.billingMonth, 'يناير 2026');
  });

  test('النص البديل لو الرسالة الغنية ما اشتغلت', () {
    final t = plainFromRich('# عنوان\n\n<details><summary>**قسم**</summary>\n\n'
        '| أ | ب |\n|---|---|\n| 1 | 2 |\n\n</details>');
    expect(t, contains('عنوان'));
    expect(t, contains('قسم'));
    expect(t, contains('• 1 — 2'));
    expect(t, isNot(contains('|')));
    expect(t, isNot(contains('<')));
  });

  test('جدول حالة السيرفر', () {
    final t = serverStatusMarkdown(true, DateTime.utc(2026, 12, 12, 8, 5));
    expect(t, contains('| السيرفر | الحالة | الوقت |'));
    expect(t, contains('| سيرفر المشروع | 🟢 شغّال | السبت 12-12-2026 الساعة 11:05 ص |'));
    expect(serverStatusMarkdown(false, DateTime.utc(2026, 12, 12, 8, 5)), contains('🔴 متوقف'));
  });
}
