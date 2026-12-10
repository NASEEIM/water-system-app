import 'package:flutter_test/flutter_test.dart';
import 'package:water_system_app/main.dart';

MeterRecord _meter(String id) => MeterRecord.fromJson({
      'id': id,
      'meterNumber': id,
      'clientName': 'عميل $id',
      'password': '',
    });

void main() {
  test('حساب المشروع: الدخل − الصيانة = المتبقي، بالهللة', () {
    final a = _meter('1');
    final b = _meter('2');
    a.recordReading('يناير 2026', 10, tariff: 150, collectorName: 'x');
    a.applyPayment(1000.10, preferKey: 'يناير 2026', method: 'cash', by: 'x');
    b.recordReading('يناير 2026', 3, tariff: 150, collectorName: 'x');
    b.applyPayment(450, preferKey: 'يناير 2026', method: 'cash', by: 'x');
    b.isArchived = true; // فلوس المؤرشف دخلت الصندوق وتنحسب
    final exps = [
      MaintenanceExpense(
          id: 'e1', itemName: 'مضخة', amount: 300.25, monthKey: 'يناير 2026', createdAt: ''),
      MaintenanceExpense(
          id: 'e2', itemName: 'خط', amount: 99.99, monthKey: 'فبراير 2026', createdAt: ''),
    ];

    final all = ProjectFinance.compute([a, b], exps);
    expect(all.collectedHalalas, 145010);
    expect(all.expensesHalalas, 40024);
    expect(all.remainingHalalas, 145010 - 40024);
    expect(all.arrearsHalalas, 49990); // فاتورة 1500 − 1000.10
    expect(all.expenseCount, 2);

    final jan = ProjectFinance.compute([a, b], exps, month: 'يناير 2026');
    expect(jan.collectedHalalas, 145010);
    expect(jan.expensesHalalas, 30025);
    expect(jan.expenseCount, 1);

    final feb = ProjectFinance.compute([a, b], exps, month: 'فبراير 2026');
    expect(feb.collectedHalalas, 0);
    expect(feb.remainingHalalas, -9999); // عجز
  });

  test('الدفع الزائد يدخل المحفظة وينحسب في الصندوق مرة وحدة', () {
    final a = _meter('3');
    a.recordReading('يناير 2026', 2, tariff: 100, collectorName: 'x');
    a.applyPayment(250, preferKey: 'يناير 2026', method: 'cash', by: 'x');
    final f = ProjectFinance.compute([a], const []);
    expect(f.collectedHalalas, 20000);
    expect(f.walletHalalas, 5000);
    expect(f.cashInHalalas, 25000);
    a.applyPayment(50, method: 'wallet', by: 'x', fromWallet: true);
    final f2 = ProjectFinance.compute([a], const []);
    expect(f2.cashInHalalas, 25000);
  });
}
