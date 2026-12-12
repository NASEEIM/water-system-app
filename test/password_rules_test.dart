import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('كلمة مرور العميل: 4 أرقام تكفي، بس مو السهلة', () {
    expect(clientPasswordProblem('4826'), isNull);
    expect(clientPasswordProblem('482'), isNotNull);
    expect(clientPasswordProblem('1111'), isNotNull);
    expect(clientPasswordProblem('1234'), isNotNull);
    expect(clientPasswordProblem('4321'), isNotNull);
    // رقم العداد أو آخره
    expect(clientPasswordProblem('0015', meterNumber: '90015'), isNotNull);
    expect(clientPasswordProblem('90015', meterNumber: '90015'), isNotNull);
    // آخر 4 من الجوال
    expect(clientPasswordProblem('3456', phone: '777123456'), isNotNull);
    expect(clientPasswordProblem('7391', meterNumber: '90015', phone: '777123456'), isNull);
  });

  test('التحية بتوقيت الرياض مو UTC', () {
    // 11:15 UTC = 2:15 الظهر عندنا
    expect(utcGreeting(DateTime.utc(2026, 12, 12, 11, 15)), 'مساء الخير');
    // 05:00 UTC = 8 الصبح
    expect(utcGreeting(DateTime.utc(2026, 12, 12, 5, 0)), 'صباح الخير');
    // 23:30 UTC = 2:30 الفجر
    expect(utcGreeting(DateTime.utc(2026, 12, 12, 23, 30)), 'مساء الخير');
    // 01:00 UTC = 4 الفجر
    expect(utcGreeting(DateTime.utc(2026, 12, 12, 1, 0)), 'صباح الخير');
  });

  test('توحيد أسماء العملاء: الحروف المتشابهة بس', () {
    expect(normalizeArabicName('يحيى حاج'), normalizeArabicName('يحيي  حاج'));
    expect(normalizeArabicName('فاطمة'), normalizeArabicName('فاطمه'));
    expect(normalizeArabicName('أحمد'), normalizeArabicName('احمد'));
    expect(normalizeArabicName('إبراهيم'), normalizeArabicName('ابراهيم'));
    expect(normalizeArabicName('مُحَمَّد'), normalizeArabicName('محمد'));
    expect(normalizeArabicName('نسيم'), isNot(normalizeArabicName('مسيم')));
  });
}
