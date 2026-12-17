// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// الدفعات: تسجيل سداد العميل وإلغاء سداد شهر
extension _PaymentsPart on _DawadiyaControllerScreenState {
  Future<void> _cancelMonthPayments(
    SessionInfo session,
    MeterRecord meter,
    String month,
  ) async {
    if (_needsNet('إلغاء السداد')) return;
    // فحص مسبق بنسخة تجريبية (القاعدة نفسها في النواة والسيرفر)
    final probe = MeterRecord.fromJson(meter.toJson());
    final probeErr = probe.cancelMonthPayments(month);
    if (probeErr != null) {
      _showSnack(probeErr, isError: true);
      return;
    }
    final double cancelledAmt = meter.paidForMonth(month);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد إلغاء السداد'),
        content: Text(
          'سيتم إلغاء كل دفعات شهر $month للعميل ${meter.clientName} (المبلغ: ${cancelledAmt.toStringAsFixed(2)} ر.ي) وإرجاع أثرها على المحفظة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد الإلغاء'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    meter.cancelMonthPayments(month);
    _sync?.send('cancel_month_payments', {'meterId': meter.id, 'month': month},
        meterId: meter.id);
    _addLog(
      category: 'payment',
      monthKey: month,
      title: 'إلغاء سداد فاتورة — ${_actorLabel(session)}',
      details:
          'تم إلغاء دفعات شهر $month للعميل ${meter.clientName} (عداد رقم ${meter.meterNumber}) بمبلغ ${cancelledAmt.toStringAsFixed(2)} ر.ي.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    _showSnack('تم إلغاء سداد شهر $month.');
  }

  Future<void> _handlePaymentAction(
    SessionInfo session,
    MeterRecord meter,
    String month,
  ) async {
    if (_needsNet('السداد')) return;
    if (meter.isMonthPaid(month)) {
      if (session.role != UserRoleType.admin) {
        _showSnack('إلغاء السداد متاح للمسؤول فقط وليس للموظف.',
            isError: true);
        return;
      }
      await _cancelMonthPayments(session, meter, month);
      return;
    }

    // كشف حساب متراكم: المطلوب = كل ما على العميل (عليكم)، والدفعة تسدد الأقدم أولاً
    final dueAmount = meter.totalUnpaidAmount;
    final hasWallet = meter.walletBalance > 0;
    String paymentMethod = 'كاش';
    final amountCtrl = TextEditingController(
      text: dueAmount > 0 ? dueAmount.toStringAsFixed(2) : '',
    );
    final payNoteCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isWalletMode = paymentMethod == 'من رصيد المحفظة';
          final maxAllowed =
              isWalletMode ? meter.walletBalance : double.infinity;
          final entered = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
          final diff = entered - dueAmount;

          String statusPreview = isWalletMode
              ? 'رصيد المحفظة المتاح: ${meter.walletBalance.toStringAsFixed(2)} ر.ي — اكتب المبلغ المراد خصمه من المحفظة.'
              : 'أدخل المبلغ لتحديد حالة السداد.';
          Color statusColor = DawadiyaColors.text;

          if (amountCtrl.text.trim().isNotEmpty) {
            if (isWalletMode && entered > meter.walletBalance) {
              statusPreview =
                  'المبلغ أكبر من رصيد المحفظة المتاح (${meter.walletBalance.toStringAsFixed(2)} ر.ي).';
              statusColor = const Color(0xFFB3261E);
            } else if (diff.abs() < 0.009) {
              statusPreview =
                  'المبلغ كامل (${dueAmount.toStringAsFixed(2)} ر.ي) — يصفّي كل ما عليه.';
              statusColor = const Color(0xFF1B5E20);
            } else if (diff > 0) {
              statusPreview = isWalletMode
                  ? 'سيتم خصم ${dueAmount.toStringAsFixed(2)} ر.ي فقط من المحفظة (قيمة المتبقي) وتسديد الفاتورة.'
                  : 'المبلغ زائد بمقدار +${diff.toStringAsFixed(2)} ر.ي — سيتم تسديد الفاتورة وإضافة الزائد إلى رصيد المحفظة.';
              statusColor = const Color(0xFF0E6BA8);
            } else {
              statusPreview =
                  'سداد جزئي — سيبقى عليه ${(-diff).toStringAsFixed(2)} ر.ي.';
              statusColor = const Color(0xFFB26A00);
            }
          }

          return AlertDialog(
            title: Text('تسديد فاتورة — $month'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'العميل: ${meter.clientName} | رقم العداد: ${meter.meterNumber}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text('عليه الآن (كل الفواتير): ${dueAmount.toStringAsFixed(2)} ر.ي — تُسدَّد الأقدم أولاً'),
                  Text(
                    'رصيد محفظة العميل: ${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1B5E20),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'اختر طريقة السداد:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('كاش'),
                        selected: paymentMethod == 'كاش',
                        onSelected: (_) {
                          setLocal(() {
                            paymentMethod = 'كاش';
                            if (dueAmount > 0) {
                              amountCtrl.text = dueAmount.toStringAsFixed(2);
                            }
                          });
                        },
                      ),
                      ChoiceChip(
                        label: const Text('حوالة بنكية'),
                        selected: paymentMethod == 'حوالة بنكية',
                        onSelected: (_) {
                          setLocal(() {
                            paymentMethod = 'حوالة بنكية';
                            if (dueAmount > 0) {
                              amountCtrl.text = dueAmount.toStringAsFixed(2);
                            }
                          });
                        },
                      ),
                      if (hasWallet)
                        ChoiceChip(
                          label: const Text('من رصيد المحفظة'),
                          selected: paymentMethod == 'من رصيد المحفظة',
                          onSelected: (_) {
                            setLocal(() {
                              paymentMethod = 'من رصيد المحفظة';
                              final suggested = dueAmount <= meter.walletBalance
                                  ? dueAmount
                                  : meter.walletBalance;
                              amountCtrl.text = suggested.toStringAsFixed(2);
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'اكتب المبلغ',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: payNoteCtrl,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظة السداد (اختيارية) — تظهر للعميل',
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: statusColor.withOpacity(0.5)),
                    ),
                    child: Text(
                      statusPreview,
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              if (session.role == UserRoleType.admin &&
                  meter.paidForMonth(month) > 0)
                TextButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _cancelMonthPayments(session, meter, month);
                  },
                  child: const Text(
                    'إلغاء دفعات الشهر',
                    style: TextStyle(color: Color(0xFFB3261E)),
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () async {
                  if (amountCtrl.text.trim().isEmpty ||
                      double.tryParse(amountCtrl.text.trim()) == null) {
                    _showSnack('يرجى كتابة المبلغ أولاً.', isError: true);
                    return;
                  }
                  if (isWalletMode && entered > maxAllowed + 0.0001) {
                    _showSnack(
                      'المبلغ يتجاوز رصيد المحفظة المتاح (${meter.walletBalance.toStringAsFixed(2)} ر.ي).',
                      isError: true,
                    );
                    return;
                  }

                  final int paidHalalas = riyalsToHalalas(entered);
                  final int dueHalalas = riyalsToHalalas(dueAmount);
                  if (paidHalalas <= 0 && dueHalalas > 0) {
                    _showSnack('المبلغ يجب أن يكون أكبر من صفر.',
                        isError: true);
                    return;
                  }
                  // كشف حساب متراكم: الدفعة تسدد الأقدم أولاً (الرصيد السابق
                  // ثم الأشهر)، والزائد بعد سداد كل شيء يذهب للمحفظة.
                  final List<Map<String, dynamic>> parts;
                  try {
                    parts = meter.applyPayment(
                      entered,
                      preferKey: month,
                      method: paymentMethod,
                      by: _actorLabel(session),
                      fromWallet: isWalletMode,
                      note: payNoteCtrl.text,
                    );
                  } on StateError catch (e) {
                    _showSnack(e.message, isError: true);
                    return;
                  }
                  _sync?.send('pay', {
                    'meterId': meter.id,
                    'amount': entered,
                    'month': month,
                    'method': paymentMethod,
                    'fromWallet': isWalletMode,
                    if (payNoteCtrl.text.trim().isNotEmpty)
                      'note': payNoteCtrl.text.trim(),
                  }, meterId: meter.id);
                  final outcomeDesc = parts
                      .map((p) =>
                          '${p['label']}: ${(p['amt'] as double).toStringAsFixed(2)}'
                          '${p['key'] == 'wallet' ? '' : ' (المتبقي ${(p['remaining'] as double).toStringAsFixed(2)})'}')
                      .join(' • ');

                  _addLog(
                    category: 'payment',
                    monthKey: month,
                    title:
                        'تسديد فاتورة ($paymentMethod) — ${_actorLabel(session)}',
                    details:
                        'العميل: ${meter.clientName} (عداد ${meter.meterNumber}) | الشهر: $month | الطريقة: $paymentMethod | $outcomeDesc',
                    actor: _actorLabel(session),
                  );

                  await _saveStore();
                  if (mounted) Navigator.pop(ctx);
                  _showSnack('تم تسجيل السداد ($paymentMethod) بنجاح.');
                },
                child: const Text('تأكيد التسديد'),
              ),
            ],
          );
        },
      ),
    );
  }
}
