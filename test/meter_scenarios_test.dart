// اختبارات سيناريوهات تشغيل حقيقية: عدة عملاء، عدة موظفين، عدة أشهر،
// قراءات، سداد كامل وجزئي، محفظة، واستبدال عداد تالف.
//
// الدوال المساعدة (recordReading / payMonth / cancelMonthPayments) تعيد تنفيذ
// خطوات الحفظ الموجودة في شاشات التطبيق (main.dart) حرفياً، وتستدعي نفس دوال
// MeterRecord الحقيقية، حتى نختبر الحسابات كما تحدث عند المستخدم.
//
// تشغيل: flutter test

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:water_system_app/main.dart';

const double kTariff = 3.5; // سعر الوحدة الافتراضي في التطبيق

const String jan = 'يناير 2026';
const String feb = 'فبراير 2026';
const String mar = 'مارس 2026';
const String apr = 'أبريل 2026';
const String may = 'مايو 2026';

MeterRecord newMeter(String id, String name, String number) => MeterRecord(
      id: id,
      clientName: name,
      meterUsername: 'user_$id',
      meterNumber: number,
      billedMonths: [],
    );

/// نسخة من منطق زر "حفظ القراءة" في شاشة تسجيل القراءة.
/// ترجع false إذا رفضت الشاشة القراءة.
bool recordReading(MeterRecord meter, String month, double newReading,
    {double tariff = kTariff, double? manualAmount}) {
  final double prev = meter.previousReadingForMonth(month);
  if (newReading != 0 && newReading < prev) return false; // نفس تحقق الشاشة

  final double cons =
      newReading == 0 ? 0.0 : ((newReading - prev) > 0 ? newReading - prev : 0.0);
  double amount =
      newReading == 0 ? 0.0 : double.parse((cons * tariff).toStringAsFixed(2));
  if (manualAmount != null && manualAmount >= 0) {
    amount = double.parse(manualAmount.toStringAsFixed(2));
  }

  meter.previousReading = prev;
  if (newReading > 0) meter.currentReading = newReading;
  meter.tariffPerUnit = tariff;
  meter.monthPreviousReadings[month] = prev;
  meter.monthCurrentReadings[month] = newReading;
  if (!meter.billedMonths.contains(month)) meter.billedMonths.add(month);
  meter.normalizeMonthsSequence();
  meter.customMonthAmounts[month] = amount;
  return true;
}

/// نسخة من منطق زر السداد في شاشة سداد الشهر (نقدي/تحويل أو من المحفظة).
void payMonth(MeterRecord meter, String month, double entered,
    {required String staff, bool fromWallet = false}) {
  final double dueAmount = meter.remainingForMonth(month);
  final int paidHalalas = riyalsToHalalas(entered);
  final int dueHalalas = riyalsToHalalas(dueAmount);
  if (fromWallet && entered > meter.walletBalance + 0.0001) {
    throw StateError('المبلغ يتجاوز رصيد المحفظة');
  }
  if (paidHalalas <= 0 && dueHalalas > 0) {
    throw StateError('المبلغ يجب أن يكون أكبر من صفر');
  }
  final int applied = paidHalalas < dueHalalas ? paidHalalas : dueHalalas;
  final int excess = paidHalalas > dueHalalas ? paidHalalas - dueHalalas : 0;
  final bool fullyPaidNow = paidHalalas >= dueHalalas;

  int walletDebit = 0;
  int walletCredit = 0;
  int wallet = riyalsToHalalas(meter.walletBalance);
  if (fromWallet) {
    walletDebit = applied;
    wallet -= walletDebit;
  } else if (excess > 0) {
    walletCredit = excess;
    wallet += walletCredit;
  }
  meter.walletBalance = double.parse(halalasToRiyalsText(wallet));

  if (!meter.billedMonths.contains(month)) meter.billedMonths.add(month);
  meter.normalizeMonthsSequence();
  meter.monthPayments.putIfAbsent(month, () => <Map<String, dynamic>>[]);
  meter.monthPayments[month]!.add({
    'amt': double.parse(halalasToRiyalsText(applied)),
    'wd': double.parse(halalasToRiyalsText(walletDebit)),
    'wc': double.parse(halalasToRiyalsText(walletCredit)),
    'method': fromWallet ? 'wallet' : 'cash',
    'date': 'test',
    'by': staff,
  });
  if (fullyPaidNow) meter.paidMonths.add(month);
}

/// نسخة من منطق "إلغاء سداد الشهر".
void cancelMonthPayments(MeterRecord meter, String month) {
  int wallet = riyalsToHalalas(meter.walletBalance);
  for (final p in meter.monthPayments[month] ?? const []) {
    wallet += riyalsToHalalas((p['wd'] ?? 0) as num);
    wallet -= riyalsToHalalas((p['wc'] ?? 0) as num);
  }
  if (wallet < 0) {
    throw StateError('لا يمكن الإلغاء: العميل استخدم زيادة المحفظة');
  }
  meter.walletBalance = double.parse(halalasToRiyalsText(wallet));
  meter.monthPayments.remove(month);
  meter.paidMonths.remove(month);
}

/// حفظ واسترجاع (كأن التطبيق أُغلق وفُتح من جديد)
MeterRecord reload(MeterRecord m) =>
    MeterRecord.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>);

void main() {
  group('عدة عملاء — عدة أشهر', () {
    late MeterRecord a, b, c;

    setUp(() {
      a = newMeter('A', 'أحمد', '1001');
      b = newMeter('B', 'خالد', '1002');
      c = newMeter('C', 'سالم', '1003');
      for (final m in [a, b, c]) {
        m.currentReading = 100; // قراءة بداية التشغيل
      }
    });

    test('القراءات تتسلسل لكل عميل بشكل مستقل والمبالغ صحيحة', () {
      expect(recordReading(a, jan, 110), isTrue);
      expect(recordReading(b, jan, 130), isTrue);
      expect(recordReading(c, jan, 100), isTrue); // بدون استهلاك

      expect(recordReading(a, feb, 125), isTrue);
      expect(recordReading(b, feb, 150), isTrue);
      expect(recordReading(c, feb, 140), isTrue);

      expect(recordReading(a, mar, 125), isTrue); // بدون استهلاك
      expect(recordReading(b, mar, 190), isTrue);
      expect(recordReading(c, mar, 141), isTrue);

      // أحمد: 10، 15، 0
      expect(a.amountForMonth(jan), 35.0);
      expect(a.amountForMonth(feb), 52.5);
      expect(a.amountForMonth(mar), 0.0);
      // خالد: 30، 20، 40
      expect(b.amountForMonth(jan), 105.0);
      expect(b.amountForMonth(feb), 70.0);
      expect(b.amountForMonth(mar), 140.0);
      // سالم: 0، 40، 1
      expect(c.amountForMonth(feb), 140.0);
      expect(c.amountForMonth(mar), 3.5);

      expect(a.totalBilledAmount, 87.5);
      expect(b.totalBilledAmount, 315.0);
      expect(c.totalBilledAmount, 143.5);

      // القراءة السابقة لكل شهر هي قراءة الشهر الذي قبله لنفس العميل
      expect(b.monthPreviousReadings[mar], 150);
      expect(c.monthPreviousReadings[feb], 100);
    });

    test('قراءة أقل من السابقة تُرفض', () {
      recordReading(a, jan, 110);
      expect(recordReading(a, feb, 105), isFalse);
      expect(a.billedMonths, [jan]);
    });

    test('تعديل قراءة شهر سابق يعيد حساب ذلك الشهر فقط', () {
      recordReading(a, jan, 110);
      recordReading(a, feb, 130);
      // تصحيح قراءة فبراير
      recordReading(a, feb, 120);
      expect(a.amountForMonth(jan), 35.0);
      expect(a.amountForMonth(feb), 35.0);
    });

    test('شهر بقراءة صفر لا يكسر تسلسل الأشهر التالية', () {
      recordReading(a, jan, 110);
      recordReading(a, feb, 0); // العداد لم يُقرأ
      recordReading(a, mar, 130);
      expect(a.amountForMonth(feb), 0.0);
      expect(a.monthPreviousReadings[mar], 110,
          reason: 'السابقة لمارس يجب أن تكون آخر قراءة حقيقية (يناير)');
      expect(a.amountForMonth(mar), 70.0);
    });

    test('الحفظ والاسترجاع يحافظ على كل الحسابات', () {
      recordReading(b, jan, 130);
      recordReading(b, feb, 150);
      payMonth(b, jan, 50, staff: 'موظف 1');
      final r = reload(b);
      expect(r.amountForMonth(jan), b.amountForMonth(jan));
      expect(r.paidForMonth(jan), 50.0);
      expect(r.remainingForMonth(jan), 55.0);
      expect(r.totalUnpaidAmount, b.totalUnpaidAmount);
    });
  });

  group('عدة موظفين — السداد', () {
    late MeterRecord m;
    setUp(() {
      m = newMeter('P', 'فهد', '2001');
      m.currentReading = 0;
      recordReading(m, jan, 20); // 70
      recordReading(m, feb, 50); // 105
    });

    test('سداد جزئي من موظف ثم إكمال من موظف آخر', () {
      payMonth(m, jan, 30, staff: 'موظف 1');
      expect(m.isMonthPartial(jan), isTrue);
      expect(m.remainingForMonth(jan), 40.0);

      payMonth(m, jan, 40, staff: 'موظف 2');
      expect(m.isMonthPaid(jan), isTrue);
      expect(m.remainingForMonth(jan), 0.0);
      expect(m.monthPayments[jan]!.map((p) => p['by']).toSet(),
          {'موظف 1', 'موظف 2'});
      expect(m.totalUnpaidAmount, 105.0);
    });

    test('مبلغ زائد يذهب للمحفظة ويُستخدم لشهر آخر', () {
      payMonth(m, jan, 100, staff: 'موظف 1'); // 30 زائدة
      expect(m.isMonthPaid(jan), isTrue);
      expect(m.walletBalance, 30.0);

      payMonth(m, feb, 30, staff: 'موظف 2', fromWallet: true);
      expect(m.walletBalance, 0.0);
      expect(m.paidForMonth(feb), 30.0);
      expect(m.remainingForMonth(feb), 75.0);
    });

    test('موظف ثانٍ يسدد شهراً سبق سداده — المبلغ كله للمحفظة', () {
      payMonth(m, jan, 70, staff: 'موظف 1');
      payMonth(m, jan, 70, staff: 'موظف 2');
      expect(m.paidForMonth(jan), 70.0, reason: 'لا يُحسب الشهر مدفوعاً مرتين');
      expect(m.walletBalance, 70.0);
    });

    test('إلغاء السداد يعيد المحفظة كما كانت', () {
      payMonth(m, jan, 100, staff: 'موظف 1'); // محفظة +30
      payMonth(m, feb, 30, staff: 'موظف 1', fromWallet: true); // محفظة 0
      cancelMonthPayments(m, feb);
      expect(m.walletBalance, 30.0);
      expect(m.remainingForMonth(feb), 105.0);
      cancelMonthPayments(m, jan);
      expect(m.walletBalance, 0.0);
      expect(m.totalUnpaidAmount, 175.0);
    });

    test('لا يمكن إلغاء سداد استُخدمت زيادته من المحفظة', () {
      payMonth(m, jan, 100, staff: 'موظف 1'); // محفظة +30
      payMonth(m, feb, 30, staff: 'موظف 2', fromWallet: true);
      expect(() => cancelMonthPayments(m, jan), throwsStateError);
      expect(m.isMonthPaid(jan), isTrue);
    });

    test('لا يمكن السحب من المحفظة أكثر من رصيدها', () {
      expect(() => payMonth(m, jan, 10, staff: 'موظف 1', fromWallet: true),
          throwsStateError);
    });
  });

  group('استبدال عداد تالف', () {
    late MeterRecord m;
    setUp(() {
      m = newMeter('R', 'ناصر', '3001');
      m.currentReading = 500;
      recordReading(m, jan, 520); // 70
      recordReading(m, feb, 560); // 140
      payMonth(m, jan, 70, staff: 'موظف 1');
      payMonth(m, feb, 40, staff: 'موظف 2'); // جزئي
    });

    test('الفواتير والدفعات السابقة لا تتغير بعد الاستبدال', () {
      final billedBefore = m.totalBilledAmount;
      final paidBefore = m.totalPaidAmount;
      final janBefore = m.amountForMonth(jan);
      final febRemainingBefore = m.remainingForMonth(feb);

      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول');

      expect(m.amountForMonth(jan), janBefore);
      expect(m.remainingForMonth(feb), febRemainingBefore);
      expect(m.totalBilledAmount, billedBefore);
      expect(m.totalPaidAmount, paidBefore);
      expect(m.meterNumber, '3001', reason: 'رقم حساب العميل ثابت');
      expect(m.currentDeviceSerial, 'NEW-1');
      expect(m.meterNumberHistory.single['oldDeviceSerial'], '3001');
    });

    test('أول قراءة بعد الاستبدال تبدأ من قراءة الجهاز الجديد', () {
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول');
      expect(m.previousReadingForMonth(mar), 0);
      expect(recordReading(m, mar, 25), isTrue);
      expect(m.amountForMonth(mar), 87.5);

      // الشهر التالي يتسلسل من الجهاز الجديد
      expect(m.previousReadingForMonth(apr), 25);
      recordReading(m, apr, 40);
      expect(m.amountForMonth(apr), 52.5);
    });

    test('قراءة الجهاز الجديد الأقل من القديم لا تُرفض', () {
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 3, fromMonth: mar, by: 'مسؤول');
      expect(recordReading(m, mar, 10), isTrue,
          reason: '10 أقل من 560 (القديم) لكنها أكبر من بداية الجديد 3');
      expect(m.amountForMonth(mar), 24.5);
    });

    test('الاستبدال يبقى بعد الحفظ والاسترجاع', () {
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول');
      final r = reload(m);
      expect(r.currentDeviceSerial, 'NEW-1');
      expect(r.previousReadingForMonth(mar), 0);
      expect(r.totalPaidAmount, m.totalPaidAmount);
    });

    test('استبدالان متتاليان', () {
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول');
      recordReading(m, mar, 30);
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-2', startReading: 5, fromMonth: may, by: 'مسؤول');
      recordReading(m, apr, 45); // ما زال على NEW-1
      expect(m.amountForMonth(apr), 52.5);
      recordReading(m, may, 15); // NEW-2 يبدأ من 5
      expect(m.amountForMonth(may), 35.0);
      expect(m.meterNumberHistory.length, 2);
      expect(m.meterNumberHistory.last['oldDeviceSerial'], 'NEW-1');
    });

    test('تصحيح قراءة شهر الاستبدال بعد إدخالها يبقى من بداية الجهاز الجديد', () {
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول');
      recordReading(m, mar, 25);
      recordReading(m, mar, 30); // تصحيح
      expect(m.monthPreviousReadings[mar], 0);
      expect(m.amountForMonth(mar), 105.0);
    });

    test('الاستبدال في شهر سبق تسجيل قراءته بالجهاز القديم', () {
      // سيناريو خطأ شائع: سُجّلت قراءة مارس ثم اكتُشف أن العداد تالف
      recordReading(m, mar, 600);
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول');
      expect(m.previousReadingForMonth(mar), 0,
          reason: 'بعد الاستبدال يجب أن تبدأ قراءة مارس من الجهاز الجديد');
    });

    test('عملاء آخرون لا يتأثرون باستبدال عداد عميل', () {
      final other = newMeter('O', 'عميل آخر', '3002');
      other.currentReading = 500;
      recordReading(other, jan, 520);
      recordReading(other, feb, 560);
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول');
      expect(other.previousReadingForMonth(mar), 560);
      expect(other.currentDeviceSerial, '3002');
    });
  });
}
