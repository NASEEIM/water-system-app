// تصدير حسابات المشروع إلى Excel: العملاء، الفواتير، الصيانة، الدخل الشهري.

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:excel/excel.dart';

class ProjectExcelExport {
  static List<int> build(DawadiyaStore store, {bool includeArchived = true}) {
    final excel = Excel.createExcel();
    final meters = [
      for (final m in store.meters)
        if (includeArchived || !m.isArchived) m
    ]..sort((a, b) => a.meterNumber.compareTo(b.meterNumber));

    CellValue t(Object? v) => TextCellValue('${v ?? ''}');
    CellValue n(num v) => DoubleCellValue(double.parse(v.toStringAsFixed(2)));

    void header(Sheet sh, List<String> cols) {
      sh.appendRow([for (final c in cols) TextCellValue(c)]);
      for (var i = 0; i < cols.length; i++) {
        sh.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0)).cellStyle =
            CellStyle(bold: true);
        sh.setColumnWidth(i, 18);
      }
      sh.isRTL = true;
    }

    // ---------------------------------------------------- العملاء
    final c = excel['العملاء'];
    header(c, [
      'رقم العداد', 'اسم العميل', 'رقم الحساب', 'المنطقة', 'المربع', 'الجوال',
      'إجمالي الفواتير', 'المدفوع', 'المتأخرات', 'رصيد المحفظة', 'الحالة',
    ]);
    for (final m in meters) {
      final paid = riyalsToHalalas(m.totalPaidAmount) + riyalsToHalalas(m.openingPaid);
      c.appendRow([
        t(m.meterNumber), t(m.clientName), t(m.accountNumber), t(m.zoneName),
        t(m.squareName), t(m.phone),
        n(m.totalBilledAmount + m.openingBalance), n(paid / 100), n(m.totalUnpaidAmount),
        n(m.walletBalance), t(m.isArchived ? 'مؤرشف' : 'نشط'),
      ]);
    }

    // ---------------------------------------------------- الفواتير
    final inv = excel['الفواتير'];
    header(inv, [
      'رقم الفاتورة', 'الشهر', 'رقم العداد', 'اسم العميل', 'المنطقة',
      'القراءة السابقة', 'القراءة الحالية', 'سعر الوحدة', 'رسوم الاشتراك', 'رسوم أخرى',
      'المبلغ', 'المدفوع', 'المتبقي',
    ]);
    for (final m in meters) {
      final months = MeterRecord.sortMonthsChronologically(
          {...m.billedMonths, ...m.customMonthAmounts.keys}.toList());
      for (final mo in months) {
        inv.appendRow([
          t(m.monthInvoiceNumbers[mo]), t(mo), t(m.meterNumber), t(m.clientName), t(m.zoneName),
          t(m.monthPreviousReadings[mo]), t(m.monthCurrentReadings[mo]),
          n(m.unitPriceForMonth(mo, store.defaultUnitPrice)),
          n(m.monthSubFee(mo)), n(m.monthOtherFee(mo)),
          n(m.amountForMonth(mo)), n(m.paidForMonth(mo)), n(m.remainingForMonth(mo)),
        ]);
      }
    }

    // ---------------------------------------------------- الصيانة
    final ex = excel['الصيانة'];
    header(ex, ['الشهر', 'البند', 'المبلغ', 'المنفّذ', 'ملاحظات', 'تاريخ الإدخال']);
    for (final e in store.maintenanceExpenses) {
      ex.appendRow([
        t(e.monthKey), t(e.itemName), n(e.amount), t(e.performedBy), t(e.notes), t(e.createdAt),
      ]);
    }

    // ---------------------------------------------------- الدخل الشهري
    final inc = excel['الدخل الشهري'];
    header(inc, ['الشهر', 'الفواتير', 'المحصّل', 'الصيانة', 'المتبقي', 'المتأخرات']);
    final allMonths = <String>{
      for (final m in meters) ...m.billedMonths,
      for (final m in meters) ...m.customMonthAmounts.keys,
      for (final e in store.maintenanceExpenses) e.monthKey,
    }.toList();
    for (final mo in MeterRecord.sortMonthsChronologically(allMonths)) {
      final f = ProjectFinance.compute(meters, store.maintenanceExpenses, month: mo);
      inc.appendRow([
        t(mo),
        n(f.billedHalalas / 100),
        n(f.collectedHalalas / 100),
        n(f.expensesHalalas / 100),
        n(f.remainingHalalas / 100),
        n(f.arrearsHalalas / 100),
      ]);
    }
    final all = ProjectFinance.compute(meters, store.maintenanceExpenses);
    inc.appendRow([
      t('المجموع'),
      n(all.billedHalalas / 100),
      n(all.collectedHalalas / 100),
      n(all.expensesHalalas / 100),
      n(all.remainingHalalas / 100),
      n(all.arrearsHalalas / 100),
    ]);

    excel.delete('Sheet1');
    excel.setDefaultSheet('العملاء');
    return excel.encode() ?? const [];
  }
}
