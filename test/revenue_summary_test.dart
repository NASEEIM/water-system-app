import 'package:flutter_test/flutter_test.dart';
import 'package:water_system_app/main.dart';

MeterRecord _meter(String id) => MeterRecord.fromJson({
      'id': id,
      'meterNumber': id,
      'clientName': 'عميل $id',
      'password': '',
    });

const _tariff = 100.0;

void _read(MeterRecord m, String month, double value) {
  final err = m.recordReading(month, value, tariff: _tariff, collectorName: 'x');
  expect(err, isNull, reason: '${m.meterNumber} $month');
}

void _pay(MeterRecord m, String month, double amount) {
  m.applyPayment(amount, preferKey: month, method: 'cash', by: 'x');
}

int _h(num v) => riyalsToHalalas(v);

void main() {
  late MeterRecord a, b, c, d;
  late List<MaintenanceExpense> exps;
  late List<MeterRecord> all;
  late int b2027;

  setUp(() {
    // A: يناير 1000 مسدد، فبراير 500 مسدد منه 200، مارس 1000 ما تسدد
    a = _meter('A');
    _read(a, 'يناير 2026', 10);
    _pay(a, 'يناير 2026', 1000);
    _read(a, 'فبراير 2026', 15);
    _pay(a, 'فبراير 2026', 200);
    _read(a, 'مارس 2026', 25);

    // B: كل شهوره مسددة (500 + 300 + 200) + يناير 2027
    b = _meter('B');
    _read(b, 'يناير 2026', 5);
    _pay(b, 'يناير 2026', 500);
    _read(b, 'فبراير 2026', 8);
    _pay(b, 'فبراير 2026', 300);
    _read(b, 'مارس 2026', 10);
    _pay(b, 'مارس 2026', 200);
    _read(b, 'يناير 2027', 12);
    b2027 = _h(b.amountForMonth('يناير 2027'));
    _pay(b, 'يناير 2027', b.amountForMonth('يناير 2027'));

    // C: رصيد سابق 700 + يناير 300 ما تسدد
    c = _meter('C');
    c.openingBalance = 700;
    _read(c, 'يناير 2026', 3);

    // D: يناير 400 مسدد ثم انأرشف (فلوسه دخلت الصندوق)
    d = _meter('D');
    _read(d, 'يناير 2026', 4);
    _pay(d, 'يناير 2026', 400);
    d.isArchived = true;

    exps = [
      MaintenanceExpense(
          id: 'e1', itemName: 'مضخة', amount: 100.50, monthKey: 'يناير 2026', createdAt: ''),
      MaintenanceExpense(
          id: 'e2', itemName: 'خط', amount: 49.50, monthKey: 'مارس 2026', createdAt: ''),
      MaintenanceExpense(
          id: 'e3', itemName: 'صمام', amount: 10, monthKey: 'يناير 2027', createdAt: ''),
    ];
    all = [a, b, c, d];
  });

  RevenueSummary s({int? year, String? month}) =>
      RevenueSummary.compute(all, exps, year: year, monthName: month);

  test('سنة 2026 كاملة: المبالغ بالهللة', () {
    final y = s(year: 2026);
    expect(y.collectedHalalas, 260000); // 1000+200 + 1000 + 400
    expect(y.billedHalalas, 420000); // 2500 + 1000 + 300 + 400
    expect(y.remainingHalalas, 160000); // 300+1000 + 300
    expect(y.arrearsHalalas, 230000); // المتبقي + رصيد C السابق 700
    expect(y.expensesHalalas, 15000);
    expect(y.expenseCount, 2);
    expect(y.walletHalalas, 0);
    expect(y.netHalalas, 245000);
    // الفواتير = المحصّل + المتبقي
    expect(y.billedHalalas, y.collectedHalalas + y.remainingHalalas);
  });

  test('سنة 2026 كاملة: أعداد العدادات', () {
    final y = s(year: 2026);
    expect(y.activeMeters, 3);
    expect(y.archivedMeters, 1);
    expect(y.unpaidMeters, 2); // A (فبراير ومارس) + C (يناير)
    expect(y.paidMeters, 1); // B
    expect(y.paidMeters + y.unpaidMeters, lessThanOrEqualTo(y.activeMeters));
  });

  test('شهر محدد', () {
    final jan = s(year: 2026, month: 'يناير');
    expect(jan.paidMeters, 2); // A و B
    expect(jan.unpaidMeters, 1); // C
    expect(jan.collectedHalalas, 190000); // 1000 + 500 + 400
    expect(jan.arrearsHalalas, 100000); // C يناير 300 + رصيد سابق 700

    final mar = s(year: 2026, month: 'مارس');
    expect(mar.paidMeters, 1); // B
    expect(mar.unpaidMeters, 1); // A
    expect(mar.remainingHalalas, 100000);
    expect(mar.expensesHalalas, 4950);

    final dec = s(year: 2026, month: 'ديسمبر');
    expect(dec.paidMeters, 0);
    expect(dec.unpaidMeters, 0);
    expect(dec.collectedHalalas, 0);
  });

  test('مجموع السنة = مجموع الـ12 شهر بالضبط', () {
    for (final year in [2026, 2027]) {
      final y = s(year: year);
      var collected = 0, billed = 0, remaining = 0, expenses = 0, count = 0;
      for (final name in kArabicMonthNames) {
        final m = s(year: year, month: name);
        collected += m.collectedHalalas;
        billed += m.billedHalalas;
        remaining += m.remainingHalalas;
        expenses += m.expensesHalalas;
        count += m.expenseCount;
      }
      expect(collected, y.collectedHalalas, reason: '$year');
      expect(billed, y.billedHalalas, reason: '$year');
      expect(remaining, y.remainingHalalas, reason: '$year');
      expect(expenses, y.expensesHalalas, reason: '$year');
      expect(count, y.expenseCount, reason: '$year');
    }
  });

  test('كل السنوات = مجموع السنين + الرصيد السابق والمحافظ', () {
    final total = s();
    final y26 = s(year: 2026), y27 = s(year: 2027);
    expect(y27.collectedHalalas, b2027);
    expect(total.collectedHalalas, y26.collectedHalalas + y27.collectedHalalas);
    expect(total.billedHalalas, y26.billedHalalas + y27.billedHalalas + 70000);
    expect(total.remainingHalalas, y26.remainingHalalas + y27.remainingHalalas + 70000);
    expect(total.expensesHalalas, y26.expensesHalalas + y27.expensesHalalas);
    expect(total.arrearsHalalas, total.remainingHalalas);
    expect(total.billedHalalas, total.collectedHalalas + total.remainingHalalas);
    expect(total.netHalalas, total.cashInHalalas - total.expensesHalalas);
    // يطابق حساب المشروع القديم
    final f = ProjectFinance.compute(all, exps);
    expect(total.cashInHalalas, f.cashInHalalas);
    expect(total.expensesHalalas, f.expensesHalalas);
    expect(total.arrearsHalalas, f.arrearsHalalas);
  });

  test('شهر يناير في كل السنوات', () {
    final jan = s(month: 'يناير');
    expect(jan.collectedHalalas, 190000 + b2027);
    expect(jan.expensesHalalas, 10050 + 1000);
  });

  test('فاتورة بدون مبلغ ما تنحسب، والجزئي ينحسب «لم تدفع»', () {
    final e = _meter('E'); // جديد: ديسمبر 2026 افتراضي بدون مبلغ
    final one = RevenueSummary.compute([e], const [], year: 2026);
    expect(one.paidMeters, 0);
    expect(one.unpaidMeters, 0);
    final feb = s(year: 2026, month: 'فبراير');
    expect(feb.unpaidMeters, 1); // A دفع 200 من 500
    expect(feb.paidMeters, 1); // B
  });

  test('الشهر داخل الفترة', () {
    expect(RevenueSummary.inScope('مارس 2026'), isTrue);
    expect(RevenueSummary.inScope('مارس 2026', year: 2026), isTrue);
    expect(RevenueSummary.inScope('مارس 2026', year: 2027), isFalse);
    expect(RevenueSummary.inScope('مارس 2026', monthName: 'مارس'), isTrue);
    expect(RevenueSummary.inScope('مارس 2026', year: 2026, monthName: 'أبريل'), isFalse);
    expect(RevenueSummary.inScope('رصيد سابق', year: 2026), isFalse);
  });
}
