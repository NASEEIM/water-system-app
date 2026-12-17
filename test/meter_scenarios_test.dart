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
import 'package:water_system_app/services/secure_store.dart';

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
  if (meter.isMonthReadingLocked(month)) return false; // شهر عليه دفعات

  final double cons = meter.consumptionForMonth(month, newReading);
  double amount = double.parse((cons * tariff).toStringAsFixed(2));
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
  meter.applyMonthAmount(month, amount);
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
  notificationsSnapshotTest();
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
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول', oldFinalReading: m.previousReadingForMonth(mar));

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
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول', oldFinalReading: m.previousReadingForMonth(mar));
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
          newDeviceSerial: 'NEW-1', startReading: 3, fromMonth: mar, by: 'مسؤول', oldFinalReading: m.previousReadingForMonth(mar));
      expect(recordReading(m, mar, 10), isTrue,
          reason: '10 أقل من 560 (القديم) لكنها أكبر من بداية الجديد 3');
      expect(m.amountForMonth(mar), 24.5);
    });

    test('الاستبدال يبقى بعد الحفظ والاسترجاع', () {
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول', oldFinalReading: m.previousReadingForMonth(mar));
      final r = reload(m);
      expect(r.currentDeviceSerial, 'NEW-1');
      expect(r.previousReadingForMonth(mar), 0);
      expect(r.totalPaidAmount, m.totalPaidAmount);
    });

    test('استبدالان متتاليان', () {
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول', oldFinalReading: m.previousReadingForMonth(mar));
      recordReading(m, mar, 30);
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-2', startReading: 5, fromMonth: may, by: 'مسؤول', oldFinalReading: m.previousReadingForMonth(may));
      recordReading(m, apr, 45); // ما زال على NEW-1
      expect(m.amountForMonth(apr), 52.5);
      recordReading(m, may, 15); // NEW-2 يبدأ من 5
      expect(m.amountForMonth(may), 35.0);
      expect(m.meterNumberHistory.length, 2);
      expect(m.meterNumberHistory.last['oldDeviceSerial'], 'NEW-1');
    });

    test('تصحيح قراءة شهر الاستبدال بعد إدخالها يبقى من بداية الجهاز الجديد', () {
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول', oldFinalReading: m.previousReadingForMonth(mar));
      recordReading(m, mar, 25);
      recordReading(m, mar, 30); // تصحيح
      expect(m.monthPreviousReadings[mar], 0);
      expect(m.amountForMonth(mar), 105.0);
    });

    test('قراءة مسجلة بالعداد القديم لا تُلغى ولا ينقص مبلغها بالاستبدال', () {
      recordReading(m, mar, 600); // 40 وحدة = 140
      expect(m.amountForMonth(mar), 140.0);
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول', oldFinalReading: 600);
      expect(m.amountForMonth(mar), 140.0, reason: 'المبلغ لا ينقص');
      expect(m.meterNumberHistory.last['recordedOldReadingThisMonth'], 600);
      // قراءة الجهاز الجديد تُضاف فوق استهلاك القديم
      expect(recordReading(m, mar, 20), isTrue);
      expect(m.amountForMonth(mar), 210.0, reason: '40 قديم + 20 جديد = 60 × 3.5');
    });

    test('لا يمكن إدخال آخر قراءة للعداد القديم أقل من قراءة مسجلة له', () {
      recordReading(m, mar, 600);
      expect(
          () => m.replaceMeterDevice(
              newDeviceSerial: 'NEW-1',
              startReading: 0,
              fromMonth: mar,
              by: 'مسؤول',
              oldFinalReading: 580),
          throwsStateError);
      expect(m.amountForMonth(mar), 140.0);
      expect(m.currentDeviceSerial, '3001', reason: 'لم يحدث استبدال');
    });

    test('استهلاك العداد القديم حتى فكّه يُضاف لفاتورة الشهر (لا يضيع)', () {
      // آخر قراءة مسجلة 560 (فبراير)، تعطّل منتصف مارس وهو على 590
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1',
          startReading: 0,
          fromMonth: mar,
          by: 'مسؤول',
          oldFinalReading: 590);
      expect(m.amountForMonth(mar), 105.0, reason: '30 وحدة من القديم قبل قراءة الجديد');
      recordReading(m, mar, 20);
      expect(m.amountForMonth(mar), 175.0, reason: '30 قديم + 20 جديد = 50 × 3.5');
      final r = reload(m);
      expect(r.amountForMonth(mar), 175.0);
    });

    test('لا يمكن الاستبدال من شهر قبل قراءات مسجلة', () {
      recordReading(m, mar, 600);
      expect(
          () => m.replaceMeterDevice(
              newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: feb, by: 'مسؤول', oldFinalReading: m.previousReadingForMonth(feb)),
          throwsStateError);
    });

    test('شهر عليه دفعات: قراءته مقفلة حتى للمسؤول', () {
      // يناير مسدد بالكامل، فبراير جزئي
      expect(recordReading(m, jan, 510), isFalse);
      expect(recordReading(m, feb, 900), isFalse);
      expect(m.amountForMonth(jan), 70.0);
      expect(m.amountForMonth(feb), 140.0);
    });

    test('استبدال بدون قراءة للشهر: الشهر التالي يبدأ من الجهاز الجديد', () {
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول', oldFinalReading: m.previousReadingForMonth(mar));
      // مارس لم يُقرأ، أبريل قراءته 30 على الجهاز الجديد
      expect(m.previousReadingForMonth(apr), 0);
      recordReading(m, apr, 30);
      expect(m.amountForMonth(apr), 105.0);
    });

    test('عملاء آخرون لا يتأثرون باستبدال عداد عميل', () {
      final other = newMeter('O', 'عميل آخر', '3002');
      other.currentReading = 500;
      recordReading(other, jan, 520);
      recordReading(other, feb, 560);
      m.replaceMeterDevice(
          newDeviceSerial: 'NEW-1', startReading: 0, fromMonth: mar, by: 'مسؤول', oldFinalReading: m.previousReadingForMonth(mar));
      expect(other.previousReadingForMonth(mar), 560);
      expect(other.currentDeviceSerial, '3002');
    });
  });

  group('لا هللة تضيع', () {
    test('مجموع الاستهلاك الحقيقي = مجموع الفواتير مع استبدالين', () {
      final m = newMeter('Z', 'اختبار الحساب', '9001');
      m.currentReading = 1000;
      double realUsage = 0;

      recordReading(m, jan, 1040); realUsage += 40;
      recordReading(m, feb, 1075); realUsage += 35;
      // مارس: القديم من 1075 إلى 1090 ثم تعطّل، والجديد من 0 إلى 12
      m.replaceMeterDevice(newDeviceSerial: 'N1', startReading: 0,
          fromMonth: mar, by: 'مسؤول', oldFinalReading: 1090);
      recordReading(m, mar, 12); realUsage += 15 + 12;
      recordReading(m, apr, 50); realUsage += 38;
      // مايو: سُجّلت قراءة 70 ثم اكتُشف التلف، آخر قراءة فعلية 74، الجديد من 5 إلى 9
      recordReading(m, may, 70);
      m.replaceMeterDevice(newDeviceSerial: 'N2', startReading: 5,
          fromMonth: may, by: 'مسؤول', oldFinalReading: 74);
      recordReading(m, may, 9); realUsage += 24 + 4;

      expect(realUsage, 168);
      expect(m.totalBilledAmount, 168 * kTariff);
      final r = reload(m);
      expect(r.totalBilledAmount, 168 * kTariff);
    });

    test('مجموع المدفوع + المتبقي + المحفظة = مجموع ما دُفع فعلاً والفواتير', () {
      final m = newMeter('W', 'محفظة', '9002');
      m.currentReading = 0;
      recordReading(m, jan, 10); // 35
      recordReading(m, feb, 30); // 70
      recordReading(m, mar, 31); // 3.5
      double cashIn = 0;
      payMonth(m, jan, 20, staff: 'موظف 1'); cashIn += 20;
      payMonth(m, jan, 40, staff: 'موظف 2'); cashIn += 40; // 25 للمحفظة
      payMonth(m, feb, 25, staff: 'موظف 1', fromWallet: true);
      payMonth(m, feb, 45.55, staff: 'موظف 2'); cashIn += 45.55; // 0.55 للمحفظة
      payMonth(m, mar, 0.33, staff: 'موظف 1'); cashIn += 0.33;

      // كل هللة دخلت: إما سددت فواتير أو موجودة في المحفظة
      expect(riyalsToHalalas(m.totalPaidAmount + m.walletBalance),
          riyalsToHalalas(cashIn));
      expect(riyalsToHalalas(m.totalUnpaidAmount),
          riyalsToHalalas(m.totalBilledAmount - m.totalPaidAmount));
      expect(m.remainingForMonth(mar), 3.17);
    });
  });

  group('مثال محمد — تعطّل العداد في منتصف الشهر', () {
    const jun = 'يونيو 2026';
    const jul = 'يوليو 2026';
    const aug = 'أغسطس 2026';
    late MeterRecord mohammed;

    setUp(() {
      mohammed = newMeter('M', 'محمد', '7001');
      mohammed.currentReading = 450;
      recordReading(mohammed, may, 470);
      recordReading(mohammed, jun, 500); // فاتورة يونيو صدرت
    });

    test('النظام يحدد شهر الاستبدال تلقائياً = أول شهر لم تصدر فاتورته', () {
      expect(mohammed.replacementMonth(fallback: jan), jul);
    });

    test('فاتورة يوليو = (530 − 500) + (40 − 0) = 70 وحدة، ويونيو لا يتغير', () {
      final junBefore = mohammed.amountForMonth(jun);
      final month = mohammed.replacementMonth(fallback: jan);
      mohammed.replaceMeterDevice(
          newDeviceSerial: 'NEW-7001',
          startReading: 0,
          fromMonth: month,
          by: 'مسؤول',
          oldFinalReading: 530);
      expect(mohammed.amountForMonth(jun), junBefore);
      expect(recordReading(mohammed, jul, 40), isTrue);
      expect(mohammed.amountForMonth(jul), 70 * kTariff);
      // أغسطس يتسلسل من العداد الجديد
      recordReading(mohammed, aug, 65);
      expect(mohammed.amountForMonth(aug), 25 * kTariff);
      expect(mohammed.replacementNotes[jul], contains('NEW-7001'));
    });

    test('العداد الجديد يبدأ برقم غير الصفر', () {
      mohammed.replaceMeterDevice(
          newDeviceSerial: 'NEW-7001',
          startReading: 12,
          fromMonth: jul,
          by: 'مسؤول',
          oldFinalReading: 530);
      recordReading(mohammed, jul, 52);
      expect(mohammed.amountForMonth(jul), (30 + 40) * kTariff);
    });

    test('القراءة الظاهرة على القديم إلزامية', () {
      expect(
          () => mohammed.replaceMeterDevice(
              newDeviceSerial: 'NEW-7001', startReading: 0, fromMonth: jul, by: 'مسؤول'),
          throwsStateError);
    });

    test('القراءة الظاهرة على القديم لا تقل عن آخر قراءة صدرت', () {
      expect(
          () => mohammed.replaceMeterDevice(
              newDeviceSerial: 'NEW-7001',
              startReading: 0,
              fromMonth: jul,
              by: 'مسؤول',
              oldFinalReading: 490),
          throwsStateError);
    });

    test('عداد قديم غير مقروء: بدون ملاحظة يُرفض', () {
      expect(
          () => mohammed.replaceMeterDevice(
              newDeviceSerial: 'NEW-7001',
              startReading: 0,
              fromMonth: jul,
              by: 'مسؤول',
              oldMeterUnreadable: true),
          throwsStateError);
    });

    test('عداد قديم غير مقروء: يُقدّر حسب الشهر السابق وتظهر الملاحظة للعميل', () {
      mohammed.replaceMeterDevice(
          newDeviceSerial: 'NEW-7001',
          startReading: 0,
          fromMonth: jul,
          by: 'مسؤول',
          oldMeterUnreadable: true,
          note: 'شاشة العداد محترقة، تم التقدير حسب استهلاك يونيو');
      // استهلاك يونيو = 30 وحدة
      expect(mohammed.meterCarryOverConsumption[jul], 30);
      recordReading(mohammed, jul, 40);
      expect(mohammed.amountForMonth(jul), 70 * kTariff);
      expect(mohammed.replacementNotes[jul], contains('شاشة العداد محترقة'));
      expect(mohammed.meterNumberHistory.last['oldMeterUnreadable'], isTrue);
      // الملاحظة لا تُمسح عند إدخال القراءة ولا بعد الحفظ والاسترجاع
      final r = reload(mohammed);
      expect(r.replacementNotes[jul], contains('شاشة العداد محترقة'));
      expect(r.amountForMonth(jul), 70 * kTariff);
    });
  });

  group('تنبيه السداد والإشعارات', () {
    test('العبارة لا تظهر إلا بعد تفعيل التنبيه، والعميل يصله إشعار', () {
      final m = newMeter('N', 'نسيم', '1');
      expect(m.hasAlert(jan), isFalse);
      m.setAlert(jan, true, 'موظف: علي');
      expect(m.hasAlert(jan), isTrue);
      expect(m.hasAlert(feb), isFalse, reason: 'التنبيه لشهره فقط');
      expect(m.unreadNotifications, 1);
      m.setAlert(jan, true, 'موظف: علي'); // لا يتكرر
      expect(m.unreadNotifications, 1);
      final r = reload(m);
      expect(r.hasAlert(jan), isTrue);
      expect(r.monthAlerts[jan]!['by'], 'موظف: علي');
      r.markNotificationsRead();
      expect(r.unreadNotifications, 0);
      r.setAlert(jan, false, 'المسؤول');
      expect(r.hasAlert(jan), isFalse);
    });

    test('خلفية البطاقة تُحفظ', () {
      final m = newMeter('B', 'سالم', '2');
      m.avatarPreset = 'old_city';
      expect(reload(m).avatarPreset, 'old_city');
    });
  });

  group('الرصيد السابق وقاعدة السداد (الأقدم أولاً)', () {
    late MeterRecord saad;
    setUp(() {
      saad = newMeter('S', 'سعد', '5001');
      saad.currentReading = 0;
      saad.openingBalance = 1000; // ديون من قبل التطبيق
    });

    test('مثال سعد: الدفعة تسدد الرصيد السابق أولاً ثم الأشهر', () {
      recordReading(saad, jan, 40, tariff: 5); // 200
      expect(saad.totalUnpaidAmount, 1200);

      final parts = saad.applyPayment(700, preferKey: jan, method: 'نقدي', by: 'المسؤول');
      expect(saad.remainingForMonth(jan), 200);
      expect(saad.openingRemaining, 300);
      expect(saad.totalUnpaidAmount, 500);
      expect(parts.map((p) => p['label']).toList(), ['رصيد سابق']);

      recordReading(saad, feb, 70, tariff: 5); // 150
      expect(saad.arrearsBefore(feb), 500, reason: 'متأخرات فاتورة فبراير');
      expect(saad.totalUnpaidAmount, 650);

      saad.applyPayment(650, preferKey: feb, method: 'نقدي', by: 'المسؤول');
      expect(saad.totalUnpaidAmount, 0);
      expect(saad.walletBalance, 0);
    });

    test('دفعة أقل من الفاتورة: يُسدد جزء والباقي يبقى مديونية', () {
      recordReading(saad, jan, 40, tariff: 5); // 200
      saad.applyPayment(120, preferKey: jan, method: 'نقدي', by: 'المسؤول');
      expect(saad.remainingForMonth(jan), 200);
      expect(saad.openingRemaining, 880);
      expect(saad.totalUnpaidAmount, 1080);
    });

    test('ما يزيد بعد سداد كل شيء يذهب للمحفظة — ولا هللة تضيع', () {
      recordReading(saad, jan, 40, tariff: 5); // 200
      saad.applyPayment(1500.55, preferKey: jan, method: 'نقدي', by: 'المسؤول');
      expect(saad.totalUnpaidAmount, 0);
      expect(saad.walletBalance, 300.55);
      expect(riyalsToHalalas(saad.totalPaidAmount + saad.openingPaid + saad.walletBalance),
          riyalsToHalalas(1500.55));
      final r = reload(saad);
      expect(r.walletBalance, 300.55);
      expect(r.openingRemaining, 0);
    });

    test('التسديد من المحفظة لا يتجاوز رصيدها', () {
      recordReading(saad, jan, 40, tariff: 5);
      saad.walletBalance = 50;
      expect(() => saad.applyPayment(60, preferKey: jan, method: 'المحفظة', by: 'سعد', fromWallet: true),
          throwsStateError);
      saad.applyPayment(50, preferKey: jan, method: 'المحفظة', by: 'سعد', fromWallet: true);
      expect(saad.walletBalance, 0);
      expect(saad.openingRemaining, 950);
      expect(saad.remainingForMonth(jan), 200);
    });

    test('العميل يختار تسديد الرصيد السابق أولاً', () {
      recordReading(saad, jan, 40, tariff: 5);
      saad.walletBalance = 300;
      saad.applyPayment(300, preferKey: MeterRecord.kOpeningKey, method: 'المحفظة', by: 'سعد', fromWallet: true);
      expect(saad.openingRemaining, 700);
      expect(saad.remainingForMonth(jan), 200);
    });

    test('بيانات قديمة: المتأخرات اليدوية تصبح رصيداً سابقاً', () {
      final old = newMeter('O', 'قديم', '6001').toJson()
        ..remove('openingBalance')
        ..['previousArrears'] = 1700;
      final m = MeterRecord.fromJson(old);
      expect(m.openingBalance, 1700);
      expect(m.totalUnpaidAmount, 1700);
    });
  });

  group('الرسوم داخل مبلغ الفاتورة', () {
    test('مثالك: 10 وحدات × 150 + رسوم أخرى 500 = 2000', () {
      final m = newMeter('F', 'عميل', '8001');
      m.currentReading = 0;
      recordReading(m, jan, 10, tariff: 150);
      expect(m.amountForMonth(jan), 1500);
      m.setMonthFees(jan, sub: 0, other: 500);
      expect(m.amountForMonth(jan), 2000);
      expect(m.monthConsumptionCost(jan), 1500);
      expect(m.totalUnpaidAmount, 2000);
      // الرسوم الأخرى لمرة واحدة: فبراير بدونها
      recordReading(m, feb, 12, tariff: 150);
      expect(m.amountForMonth(feb), 300);
    });

    test('الرسوم لا تتكرر تلقائياً — تُضاف لشهر محدد فقط', () {
      final m = newMeter('G', 'عميل', '8002');
      m.currentReading = 0;
      m.subscriptionFee = 100; // إعداد قديم لا يُطبَّق تلقائياً
      recordReading(m, jan, 10, tariff: 150);
      expect(m.amountForMonth(jan), 1500);
      m.setMonthFees(jan, sub: 100, other: 0);
      expect(m.amountForMonth(jan), 1600);
      recordReading(m, feb, 20, tariff: 150);
      expect(m.amountForMonth(feb), 1500, reason: 'فبراير بدون رسوم');
      // تصحيح قراءة يناير لا يضاعف رسومه
      recordReading(m, jan, 11, tariff: 150);
      expect(m.amountForMonth(jan), 1750);
    });

    test('لا يمكن تخفيض الرسوم لأقل من المدفوع، والزيادة تجعل الشهر جزئياً', () {
      final m = newMeter('H', 'عميل', '8003');
      m.currentReading = 0;
      recordReading(m, jan, 10, tariff: 150);
      m.setMonthFees(jan, sub: 0, other: 500);
      m.applyPayment(1800, preferKey: jan, method: 'نقدي', by: 'المسؤول');
      expect(() => m.setMonthFees(jan, sub: 0, other: 0), throwsStateError);
      expect(m.amountForMonth(jan), 2000);
      m.setMonthFees(jan, sub: 0, other: 600);
      expect(m.remainingForMonth(jan), 300);
      expect(m.isMonthPaid(jan), isFalse);
    });
  });

  group('المحصّل في فاتورة كل شهر', () {
    test('كل شهر يظهر فيه الموظف الذي سجّل قراءته', () {
      final m = newMeter('C', 'عميل', '9100');
      m.currentReading = 0;
      recordReading(m, jan, 10);
      m.setMonthCollector(jan, 'علي', '777111222');
      recordReading(m, feb, 20);
      m.setMonthCollector(feb, 'أحمد', '');
      expect(m.collectorNameFor(jan), 'علي');
      expect(m.collectorPhoneFor(jan), '777111222');
      expect(m.collectorNameFor(feb), 'أحمد');
      expect(m.collectorPhoneFor(feb), '', reason: 'أحمد لم يضف رقمه');
      final r = reload(m);
      expect(r.collectorNameFor(jan), 'علي');
      expect(r.collectorNameFor(feb), 'أحمد');
    });

    test('شهر بدون قراءة موظف يعرض بيانات العداد القديمة إن وجدت', () {
      final m = newMeter('D', 'عميل', '9101')..collectorName = 'محصل قديم';
      expect(m.collectorNameFor(jan), 'محصل قديم');
    });
  });

  group('أرقام الفاتورة', () {
    test('التغيير يسري من الشهر المحدد والأشهر السابقة تبقى بأرقامها', () {
      final store = DawadiyaStore();
      expect(store.invoicePhonesFor(jan), isEmpty);
      store.invoicePhonesHistory.add({'phones': ['733448205'], 'fromRank': 0});
      expect(store.invoicePhonesFor(jan), ['733448205']);
      // تغيير يسري من مارس 2026
      store.invoicePhonesHistory.add({'phones': ['777000111', '711222333'], 'fromRank': 2026 * 12 + 2});
      expect(store.invoicePhonesFor(feb), ['733448205']);
      expect(store.invoicePhonesFor(mar), ['777000111', '711222333']);
      expect(store.invoicePhonesFor(may), ['777000111', '711222333']);
      expect(store.currentInvoicePhones, ['777000111', '711222333']);
      final reloaded = DawadiyaStore.fromJson(
          jsonDecode(jsonEncode(store.toJson())) as Map<String, dynamic>);
      expect(reloaded.invoicePhonesFor(feb), ['733448205']);
    });
  });

  group('تشفير كلمات المرور', () {
    test('نفس الكلمة تُشفَّر بشكل مختلف كل مرة وتتحقق، والقديمة النصية تعمل', () {
      final a = PasswordSecurityUtil.hashPassword('5832');
      final b = PasswordSecurityUtil.hashPassword('5832');
      expect(a, isNot(b), reason: 'ملح عشوائي لكل كلمة');
      expect(a.contains('5832'), isFalse);
      expect(PasswordSecurityUtil.verifyPassword('5832', a), isTrue);
      expect(PasswordSecurityUtil.verifyPassword('5833', a), isFalse);
      // بيانات قديمة غير مشفّرة ما زالت تقبل الدخول (ثم تُرقّى)
      expect(PasswordSecurityUtil.verifyPassword('1111', '1111'), isTrue);
    });

    test('العميل الجديد يحتاج تغيير كلمة المرور حتى يغيّرها', () {
      final m = newMeter('P', 'عميل', '4242');
      expect(m.passwordChanged, isFalse);
      m.passwordChanged = true;
      expect(reload(m).passwordChanged, isTrue);
    });
  });

  group('حسابا المالك والمسؤول', () {
    test('التثبيت الجديد: owner للمالك بدون أي كلمة مرور جاهزة', () {
      final store = DawadiyaStore()..ensureOwnerAndDefaultAdmin();
      expect(store.adminUsername, 'owner');
      expect(store.adminPassword, isEmpty);
      expect(PasswordSecurityUtil.verifyPassword('1234', store.adminPassword), isFalse);
      expect(PasswordSecurityUtil.verifyPassword('', store.adminPassword), isFalse);
      expect(store.adminAccounts, isEmpty);
      expect(store.ownerPasswordChanged, isFalse);
    });

    test('بيانات قديمة باسم admin: تتحول للمالك owner بدون حساب جاهز', () {
      final old = DawadiyaStore().toJson()
        ..['adminUsername'] = 'admin'
        ..remove('adminAccounts');
      final store = DawadiyaStore.fromJson(old)..ensureOwnerAndDefaultAdmin();
      expect(store.adminUsername, 'owner');
      expect(store.adminAccounts, isEmpty);
    });

    test('علامة تغيير كلمة المرور تنحفظ لكل الحسابات', () {
      final store = DawadiyaStore()
        ..ownerPasswordChanged = true
        ..adminAccounts.add(AdminAccount(
            id: 'A1', name: 'م', username: 'm', password: 'x', passwordChanged: true))
        ..staffAccounts.add(StaffAccount(
            name: 'ع', employeeNumber: '1', username: 'a', password: 'x'));
      final back = DawadiyaStore.fromJson(store.toJson());
      expect(back.ownerPasswordChanged, isTrue);
      expect(back.adminAccounts.single.passwordChanged, isTrue);
      expect(back.staffAccounts.single.passwordChanged, isFalse);
    });
  });

  group('الحماية', () {
    test('التشفير الجديد PBKDF2 والترقية من القديم', () {
      final h = PasswordSecurityUtil.hashPassword('1234');
      expect(h.startsWith('DAWADIYA_PBKDF2_V2\$'), isTrue);
      expect(PasswordSecurityUtil.needsUpgrade(h), isFalse);
      expect(PasswordSecurityUtil.needsUpgrade('1111'), isTrue);
      expect(PasswordSecurityUtil.isHashed('1111'), isFalse);
      // التشفيرات الجاهزة صحيحة
      expect(PasswordSecurityUtil.verifyPassword('1234', PasswordSecurityUtil.default1234), isTrue);
      expect(PasswordSecurityUtil.verifyPassword('2026', PasswordSecurityUtil.default2026), isTrue);
      expect(PasswordSecurityUtil.verifyPassword('1111', PasswordSecurityUtil.default1111), isTrue);
    });

    test('السرعة: إنشاء وتحميل المتجر لا يحسب تشفيراً ثقيلاً', () {
      final sw = Stopwatch()..start();
      for (int i = 0; i < 20; i++) {
        final st = DawadiyaStore()..ensureOwnerAndDefaultAdmin();
        DawadiyaStore.fromJson(st.toJson());
      }
      sw.stop();
      final one = Stopwatch()..start();
      PasswordSecurityUtil.hashPassword('abcd');
      one.stop();
      // ignore: avoid_print
      print('20 loads: ${sw.elapsedMilliseconds}ms, one hash: ${one.elapsedMilliseconds}ms');
      expect(sw.elapsedMilliseconds, lessThan(500));
    });

    test('النسخة الموقّعة: تُفتح بالكلمة الصحيحة وتُرفض عند التعديل', () {
      final store = DawadiyaStore();
      final data = jsonEncode(store.toJson());
      final backup = SignedBackup.create(data, 'secret1');
      final decoded = jsonDecode(backup) as Map<String, dynamic>;
      expect(SignedBackup.isSigned(decoded), isTrue);
      expect(SignedBackup.open(decoded, 'secret1'), data);
      expect(SignedBackup.open(decoded, 'wrong'), isNull);
      final tampered = Map<String, dynamic>.from(decoded)
        ..['data'] = data.replaceFirst('owner', 'hacker');
      expect(SignedBackup.open(tampered, 'secret1'), isNull);
    });

    test('رمز التحقق بخطوتين محفوظ مشفّراً', () {
      final store = DawadiyaStore();
      // ما فيه رمز جاهز: المالك يحطه لما يفعّل التحقق بخطوتين
      expect(store.adminTwoFactorPin, isEmpty);
      expect(PasswordSecurityUtil.verifyPassword('2026', store.adminTwoFactorPin), isFalse);
      final old = store.toJson()..['adminTwoFactorPin'] = '9999';
      final loaded = DawadiyaStore.fromJson(old);
      expect(PasswordSecurityUtil.verifyPassword('9999', loaded.adminTwoFactorPin), isTrue);
    });
  });

  group('الأداء', () {
    test('5000 عداد × 12 شهر: الحفظ والتحميل والحسابات', () {
      const names = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
          'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
      final months = [for (final n in names) '$n 2026'];
      final sw = Stopwatch()..start();
      final store = DawadiyaStore()..ensureOwnerAndDefaultAdmin();
      for (int i = 0; i < 5000; i++) {
        final m = newMeter('M$i', 'عميل رقم $i', '${100000 + i}')
          ..zoneName = 'منطقة ${i % 10}'
          ..squareName = 'مربع ${i % 50}';
        double r = 0;
        for (int k = 0; k < months.length; k++) {
          r += 5 + (i + k) % 20;
          recordReading(m, months[k], r);
          if ((i + k) % 3 != 0) {
            payMonth(m, months[k], m.remainingForMonth(months[k]), staff: 'محصل');
          }
        }
        store.meters.add(m);
      }
      final build = sw.elapsedMilliseconds;

      sw.reset();
      final raw = jsonEncode(store.toJson());
      final save = sw.elapsedMilliseconds;

      sw.reset();
      final loaded = DawadiyaStore.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      final load = sw.elapsedMilliseconds;

      sw.reset();
      for (final m in loaded.meters) {
        m.normalizeMonthsSequence();
      }
      final normalize = sw.elapsedMilliseconds;

      sw.reset();
      double totalRemaining = 0;
      int unpaid = 0;
      for (final m in loaded.meters) {
        final rem = m.remainingForMonth('ديسمبر 2026');
        totalRemaining += rem;
        if (rem > 0) unpaid++;
        m.dueItems();
      }
      final revenue = sw.elapsedMilliseconds;

      sw.reset();
      final hits = loaded.meters
          .where((m) =>
              m.zoneName == 'منطقة 3' &&
              m.squareName == 'مربع 13' &&
              (m.clientName.contains('13') || m.meterNumber.contains('13')))
          .length;
      final filter = sw.elapsedMilliseconds;

      // ignore: avoid_print
      print('PERF build=${build}ms size=${(raw.length / 1024 / 1024).toStringAsFixed(1)}MB '
          'save=${save}ms load=${load}ms normalize=${normalize}ms '
          'revenue=${revenue}ms filter=${filter}ms unpaid=$unpaid '
          'remaining=${totalRemaining.toStringAsFixed(0)} hits=$hits');
      expect(loaded.meters.length, 5000);
      expect(unpaid, greaterThan(0));
    });
  });

  test('سعر الوحدة في الفاتورة هو سعر شهرها حتى لو تغيّر السعر بعدين', () {
    final m = newMeter('P1', 'عميل', '900');
    recordReading(m, jan, 10, tariff: 150);
    m.monthUnitPrices[jan] = 150;
    m.tariffPerUnit = 200; // تغيير السعر لاحقاً
    expect(m.unitPriceForMonth(jan, 3.5), 150);
    // بيانات قديمة بلا سعر محفوظ: يُستنتج من قيمة الاستهلاك
    final old = newMeter('P2', 'عميل2', '901');
    recordReading(old, jan, 10, tariff: 150);
    old.tariffPerUnit = 3.5;
    expect(old.unitPriceForMonth(jan, 3.5), 150);
    final loaded = MeterRecord.fromJson(jsonDecode(jsonEncode(m.toJson())));
    expect(loaded.monthUnitPrices[jan], 150);
  });

  test('إعداد تنبيه المديونية يُحفظ ويُحمّل', () {
    final st = DawadiyaStore()
      ..debtAlertEnabled = true
      ..debtAlertText = 'سدد'
      ..debtAlertThreshold = 20000;
    final l = DawadiyaStore.fromJson(jsonDecode(jsonEncode(st.toJson())));
    expect(l.debtAlertEnabled, isTrue);
    expect(l.debtAlertText, 'سدد');
    expect(l.debtAlertThreshold, 20000);
  });

  group('كشف الحساب المتراكم مثل الفاتورة الورقية (عداد 319)', () {
    const sep = 'سبتمبر 2026', oct = 'أكتوبر 2026', nov = 'نوفمبر 2026';
    MeterRecord build({double warn = 0}) {
      final m = newMeter('L', 'يحيى محمد', '319');
      m.currentReading = 146;
      m.previousReading = 146;
      m.openingBalance = 26550;
      m.applyPayment(5000, method: 'نقدي', by: 'المسؤول');
      expect(m.recordReading(sep, 161, tariff: 150, collectorName: 'أحمد', warnThreshold: warn), isNull);
      expect(m.recordReading(oct, 175, tariff: 150, collectorName: 'أحمد', warnThreshold: warn), isNull);
      m.applyPayment(25000, preferKey: oct, method: 'نقدي', by: 'المسؤول', note: 'دفعة نوفمبر');
      expect(m.recordReading(nov, 192, tariff: 150, collectorName: 'أحمد', warnThreshold: warn), isNull);
      return m;
    }

    test('الأرقام مطابقة للفواتير الورقية', () {
      final m = build();
      final s = m.invoiceFigures(sep);
      expect(s['arrears'], 21550);
      expect(s['paidSince'], 5000);
      expect(s['amount'], 2250);
      expect(s['total'], 23800);
      final o = m.invoiceFigures(oct);
      expect(o['arrears'], 23800);
      expect(o['paidSince'], 0);
      expect(o['total'], 25900);
      expect(o['paidAfter'], 25000);
      expect(o['due'], 900);
      final n = m.invoiceFigures(nov);
      expect(n['arrears'], 900);
      expect(n['paidSince'], 25000);
      expect(n['amount'], 2550);
      expect(n['total'], 3450);
      expect(n['due'], 3450);
      expect(m.totalUnpaidAmount, 3450);
    });

    test('الدفعة تسدد الأقدم أولاً: ما يطلع «مسدد» على الكل', () {
      final m = build();
      expect(m.openingRemaining, 0);
      expect(m.isMonthPaid(sep), isTrue);
      expect(m.remainingForMonth(oct), 900);
      expect(m.remainingForMonth(nov), 2550);
      expect(m.isMonthPaid(nov), isFalse);
    });

    test('الفاتورة ثابتة بعد صدورها، وتنحفظ مع العداد', () {
      final m = build();
      final before = m.invoiceFigures(sep);
      m.applyPayment(3450, method: 'نقدي', by: 'المسؤول');
      final r = MeterRecord.fromJson(m.toJson());
      expect(r.invoiceFigures(sep), before);
      expect(r.invoiceFigures(nov)['due'], 0);
      expect(r.invoiceFigures(nov)['arrears'], 900);
    });

    test('إنذار الفصل حسب الحد اللي يحدده المسؤول', () {
      final low = build(warn: 500);
      expect(low.invoiceWarning(nov), isTrue);
      final high = build(warn: 1000);
      expect(high.invoiceWarning(nov), isFalse);
      expect(high.invoiceWarning(oct), isTrue);
      expect(build().invoiceWarning(oct), isFalse, reason: 'بدون حد ما فيه إنذار');
    });

    test('ملاحظة السداد تنحفظ مع الدفعة', () {
      final m = build();
      final all = [...m.openingPayments, ...m.monthPayments.values.expand((e) => e)];
      expect(all.any((p) => p['note'] == 'دفعة نوفمبر'), isTrue);
    });
  });
}

// تعليم الإشعارات «مقروءة» لازم يطلع كتغيير عن لقطة المزامنة (ما يشاركها نفس الكائنات)
void notificationsSnapshotTest() {
  test('toJson يرجّع نسخة مستقلة من الإشعارات', () {
    final m = newMeter('n-1', 'سالم', '901');
    m.addNotification('تهنئة', 'جمعة مباركة');
    final snap = m.toJson()['notifications'] as List;
    m.markNotificationsRead();
    expect((snap.first as Map)['read'], isNot(true));
    expect((m.toJson()['notifications'] as List).first['read'], isTrue);
  });
}
