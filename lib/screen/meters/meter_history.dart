// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// سجل قراءات العداد

extension _MeterHistoryPart on _DawadiyaControllerScreenState {
  void _openMeterMonthsHistoryDialog(MeterRecord meter,
      {bool allowInvoiceOpen = true}) {
    final sortedMonths = MeterRecord.sortMonthsChronologically(
      {
        ...meter.billedMonths,
        ...meter.customMonthAmounts.keys,
        ...meter.paidMonths
      }.toList(),
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.history_edu, color: DawadiyaColors.text),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'سجل الفواتير والأشهر — عداد ${meter.meterNumber}',
                style: const TextStyle(
                    fontSize: 15.5, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 650,
          child: sortedMonths.isEmpty
              ? const Text('لا توجد فواتير أو أشهر مسجلة لهذا العداد بعد.')
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: DawadiyaColors.tint(const Color(0xFFEAF2F8)),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'العميل: ${meter.clientName} | إجمالي الفواتير: ${meter.totalBilledAmount.toStringAsFixed(2)} ر.ي | المسدد: ${meter.totalPaidAmount.toStringAsFixed(2)} ر.ي | المتبقي: ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي',
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      ...sortedMonths.map((m) {
                        final entry = meter.historyEntryForMonth(
                            m, _store.defaultUnitPrice);
                        final bool paid = entry['isPaid'] as bool;
                        final double prevR = entry['previousReading'] as double;
                        final double currR = entry['currentReading'] as double;
                        final double consR = entry['consumption'] as double;
                        final double amtR = entry['amount'] as double;
                        final String noteR = entry['note'] as String;

                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          color: paid
                              ? DawadiyaColors.tint(const Color(0xFFF3FBF5))
                              : DawadiyaColors.tint(const Color(0xFFFFFBF4)),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'شهر الفاتورة: $m',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: DawadiyaColors.text,
                                      ),
                                    ),
                                    Chip(
                                      label: Text(paid ? 'مسدد' : 'غير مسدد'),
                                      backgroundColor: paid
                                          ? Colors.green.withOpacity(0.16)
                                          : Colors.orange.withOpacity(0.20),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'القراءة السابقة: ${prevR.toStringAsFixed(2)} | القراءة الحالية: ${currR.toStringAsFixed(2)} | الاستهلاك: ${consR.toStringAsFixed(2)} م³',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                Text(
                                  'قيمة الفاتورة: ${amtR.toStringAsFixed(2)} ر.ي | تاريخ التسجيل/الاعتماد: ${meter.createdAt}',
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600),
                                ),
                                if (noteR.isNotEmpty)
                                  Text(
                                    'ملاحظة الشهر: $noteR',
                                    style: TextStyle(
                                        fontSize: 12, color: DawadiyaColors.text),
                                  ),
                                if (allowInvoiceOpen) ...[
                                  const SizedBox(height: 6),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        _openOfficialInvoiceDialog(meter, m);
                                      },
                                      icon: const Icon(Icons.receipt_long,
                                          size: 16),
                                      label:
                                          const Text('عرض الفاتورة الرسمية'),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }
}
