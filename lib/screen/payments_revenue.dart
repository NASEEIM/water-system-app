// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _PaymentsRevenuePart on _DawadiyaControllerScreenState {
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

  /// السنوات المعروفة (من البيانات + السنة الحالية)
  List<int> _knownYears() {
    final ys = <int>{DateTime.now().year};
    for (final m in _collectKnownMonths()) {
      final y = parseYearFromMonthLabel(m);
      if (y != null) ys.add(y);
    }
    return ys.toList()..sort();
  }

  /// اسم الفترة: «مارس 2026» / «سنة 2026» / «مارس (كل السنوات)» / «كل السنوات»
  String _periodLabel(int? year, String? month) {
    if (year != null && month != null) return '$month $year';
    if (year != null) return 'سنة $year';
    if (month != null) return '$month (كل السنوات)';
    return 'كل السنوات';
  }

  /// أزرار الفلترة: السنة | الشهر (+ زر ثالث اختياري)
  Widget _yearMonthFilters({
    required int? year,
    required String? month,
    required void Function(int? year, String? month) onChanged,
    Widget? third,
  }) {
    const allYears = 'كل السنوات';
    const allMonths = 'كل الشهور';
    final yearLabel = year?.toString() ?? allYears;
    final monthLabel = month ?? allMonths;
    return Row(
      children: [
        Expanded(
          child: _filterPill(
            icon: Icons.event,
            label: yearLabel,
            onTap: () async {
              final v = await _pickFromList('السنة',
                  [allYears, for (final y in _knownYears().reversed) '$y'], yearLabel);
              if (v != null) onChanged(v == allYears ? null : int.tryParse(v), month);
            },
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _filterPill(
            icon: Icons.calendar_month,
            label: monthLabel,
            onTap: () async {
              final v = await _pickFromList(
                  'الشهر', [allMonths, ...kArabicMonthNames], monthLabel);
              if (v != null) onChanged(year, v == allMonths ? null : v);
            },
          ),
        ),
        if (third != null) ...[
          const SizedBox(width: 6),
          Expanded(child: third),
        ],
      ],
    );
  }

  /// مربع كبير فوق (حساب المشروع / مجموع المشروع / المتأخرات)
  Widget _revHero(IconData icon, String label, int halalas, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
        decoration: BoxDecoration(
          color: DawadiyaColors.tint(Color.alphaBlend(
              color.withOpacity(0.10), const Color(0xFFFFFFFF))),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withOpacity(0.35)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(height: 6),
            FittedBox(
              child: Text(halalasToRiyalsText(halalas),
                  style: TextStyle(
                      color: color, fontWeight: FontWeight.w900, fontSize: 19)),
            ),
            Text('ر.ي', style: TextStyle(color: color, fontSize: 11.5)),
            const SizedBox(height: 4),
            Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: DawadiyaColors.text,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5)),
          ],
        ),
      ),
    );
  }

  /// سطر في «تفاصيل الحسابات»
  Widget _revRow(IconData icon, String label, String value, Color color, {String? sub}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withOpacity(0.13),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        color: DawadiyaColors.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5)),
                if (sub != null)
                  Text(sub, style: TextStyle(color: DawadiyaColors.muted, fontSize: 12)),
              ],
            ),
          ),
          Text(value,
              style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 16)),
        ],
      ),
    );
  }

  /// تفصيل الدخل: كل محصّل كم استلم في الفترة (تضغطه تشوف من مين)
  List<Widget> _incomeByCollectorRows(int? year, String? month, String Function(int) money) {
    final by = RevenueSummary.collectedByCollector(_store.meters, year: year, monthName: month);
    final list = by.entries
        .map((e) => MapEntry(e.key, e.value.fold<int>(0, (a, x) => a + (x['halalas'] as int))))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (list.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 52, bottom: 8),
          child: Text('ما فيه دخل في هذي الفترة.',
              style: TextStyle(color: DawadiyaColors.muted, fontSize: 12.5)),
        ),
      ];
    }
    return [
      for (final e in list)
        InkWell(
          onTap: () => _openCollectorIncome(e.key),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(52, 6, 0, 6),
            child: Row(children: [
              Icon(
                  e.key == 'المحفظة'
                      ? Icons.account_balance_wallet_outlined
                      : e.key == 'تحويلات'
                          ? Icons.account_balance_outlined
                          : Icons.person_outline,
                  size: 18,
                  color: DawadiyaColors.blue),
              const SizedBox(width: 6),
              Expanded(
                child: Text(e.key,
                    style: TextStyle(
                        color: DawadiyaColors.text, fontWeight: FontWeight.w700, fontSize: 13.5)),
              ),
              Text(money(e.value),
                  style: const TextStyle(
                      color: DawadiyaColors.success, fontWeight: FontWeight.w800, fontSize: 14)),
              const Icon(Icons.chevron_left, size: 18, color: DawadiyaColors.blue),
            ]),
          ),
        ),
    ];
  }

  /// صفحة محصّل: كم استلم هذا الشهر وهذي السنة، ومن مين (بفلتر الشهر والسنة)
  Future<void> _openCollectorIncome(String who) async {
    int? year = _revYear ?? DateTime.now().year;
    String? month = _revMonth;
    final years = <int>{
      DateTime.now().year,
      for (final m in _store.meters)
        for (final k in m.monthPayments.keys)
          if (int.tryParse(k.split(' ').last) != null) int.parse(k.split(' ').last),
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    String money(int h) => '${halalasToRiyalsText(h)} ر.ي';
    int sum(List<Map<String, dynamic>> l) => l.fold<int>(0, (a, x) => a + (x['halalas'] as int));
    await _pushThemedPage(who, 'المبالغ اللي استلمها', (setLocal) {
      final period = RevenueSummary.collectedByCollector(_store.meters, year: year, monthName: month)[who] ??
          const <Map<String, dynamic>>[];
      final yearList =
          RevenueSummary.collectedByCollector(_store.meters, year: year)[who] ?? const <Map<String, dynamic>>[];
      final sorted = [...period]..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
      Widget tile(String label, int h, Color c) => Expanded(
            child: GlassCard(
              child: Column(children: [
                Text(label, style: TextStyle(color: DawadiyaColors.muted, fontSize: 12.5)),
                const SizedBox(height: 4),
                FittedBox(
                  child: Text(money(h),
                      style: TextStyle(color: c, fontWeight: FontWeight.w900, fontSize: 18)),
                ),
              ]),
            ),
          );
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: year,
                decoration: const InputDecoration(labelText: 'السنة', isDense: true),
                items: [for (final y in years) DropdownMenuItem(value: y, child: Text('$y'))],
                onChanged: (v) => setLocal(() => year = v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String?>(
                value: month,
                decoration: const InputDecoration(labelText: 'الشهر', isDense: true),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('كل الأشهر')),
                  for (final m in kArabicMonthNames) DropdownMenuItem<String?>(value: m, child: Text(m)),
                ],
                onChanged: (v) => setLocal(() => month = v),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            tile(month == null ? 'كل الأشهر' : 'شهر $month', sum(period), DawadiyaColors.success),
            const SizedBox(width: 8),
            tile('سنة $year', sum(yearList), DawadiyaColors.blue),
          ]),
          const SizedBox(height: 6),
          Text('من مين استلم (${sorted.length})',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (sorted.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('ما فيه مبالغ في هذي الفترة.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
            ),
          for (final x in sorted)
            GlassCard(
              child: Row(children: [
                const Icon(Icons.person, color: DawadiyaColors.blue),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${x['client']} (${x['meter']})',
                        style: TextStyle(color: DawadiyaColors.text, fontWeight: FontWeight.w800)),
                    Text('فاتورة ${x['month']} • ${'${x['date']}'.split(' ').first}',
                        style: TextStyle(color: DawadiyaColors.muted, fontSize: 12)),
                  ]),
                ),
                Text(money(x['halalas'] as int),
                    style: const TextStyle(color: DawadiyaColors.success, fontWeight: FontWeight.w900)),
              ]),
            ),
        ],
      );
    });
  }

  Widget _buildRevenueArchiveTab(SessionInfo session) {
    final isAdmin = session.role == UserRoleType.admin;
    final year = _revYear, month = _revMonth;
    final period = _periodLabel(year, month);
    final r = RevenueSummary.compute(_store.meters, _store.maintenanceExpenses,
        year: year, monthName: month);
    String money(int h) => '${halalasToRiyalsText(h)} ر.ي';

    const categories = [
      'الكل',
      'حساب المشروع',
      'مجموع المشروع',
      'المتأخرات',
      'العدادات',
      'المسددة',
      'لم تدفع',
      'الدخل',
      'المتبقي',
      'المصروفات',
    ];
    if (!categories.contains(_revenueCategoryFilter)) _revenueCategoryFilter = 'الكل';
    bool show(String c) => _revenueCategoryFilter == 'الكل' || _revenueCategoryFilter == c;

    final net = r.netHalalas;
    final heroes = <Widget>[
      if (isAdmin && show('حساب المشروع'))
        _revHero(Icons.account_balance_wallet, 'حساب المشروع', net,
            net >= 0 ? DawadiyaColors.success : DawadiyaColors.danger),
      if (show('مجموع المشروع'))
        _revHero(Icons.receipt_long, 'مجموع المشروع', r.billedHalalas, DawadiyaColors.blue),
      if (show('المتأخرات'))
        _revHero(Icons.warning_amber_rounded, 'المتأخرات', r.arrearsHalalas,
            DawadiyaColors.danger),
    ];
    final rows = <Widget>[
      if (show('العدادات'))
        _revRow(Icons.groups, 'العدادات المشغّلة', '${r.activeMeters}', DawadiyaColors.blue,
            sub: 'المؤرشفة: ${r.archivedMeters}'),
      if (show('المسددة'))
        _revRow(Icons.event_available, 'عدادات سددت كل فواتيرها', '${r.paidMeters}',
            DawadiyaColors.success),
      if (show('لم تدفع'))
        _revRow(Icons.event_busy, 'عدادات عليها شهر أو أكثر ما تسدد', '${r.unpaidMeters}',
            DawadiyaColors.danger),
      if (show('الدخل'))
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _revIncomeOpen = !_revIncomeOpen),
          child: _revRow(Icons.trending_up, 'الدخل (المحصّل)', money(r.collectedHalalas),
              DawadiyaColors.success,
              sub: _revIncomeOpen ? 'اضغط لإخفاء التفصيل ▲' : 'اضغط تشوف كل محصّل كم استلم ▼'),
        ),
      if (show('الدخل') && _revIncomeOpen)
        ..._incomeByCollectorRows(year, month, money),
      if (show('الدخل') && r.walletHalalas > 0)
        _revRow(Icons.account_balance_wallet_outlined, 'رصيد محافظ العملاء (مقدماً)',
            money(r.walletHalalas), DawadiyaColors.success),
      if (show('المتبقي'))
        _revRow(Icons.savings, 'المتبقي على فواتير الفترة', money(r.remainingHalalas),
            DawadiyaColors.blue),
      if (isAdmin && show('المصروفات'))
        _revRow(Icons.build_circle, 'مصروفات الصيانة (${r.expenseCount})',
            money(r.expensesHalalas), DawadiyaColors.deep),
    ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _yearMonthFilters(
          year: year,
          month: month,
          onChanged: (y, m) => setState(() {
            _revYear = y;
            _revMonth = m;
          }),
          third: _filterPill(
            icon: Icons.sell_outlined,
            label: _revenueCategoryFilter,
            onTap: () async {
              final v = await _pickFromList('الأصناف', categories, _revenueCategoryFilter);
              if (v != null) setState(() => _revenueCategoryFilter = v);
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Icon(Icons.date_range, size: 18, color: DawadiyaColors.blue),
          const SizedBox(width: 6),
          Text(period,
              style: TextStyle(
                  color: DawadiyaColors.text, fontWeight: FontWeight.w900, fontSize: 16)),
        ]),
        const SizedBox(height: 10),
        // المبالغ اللي استلمها المحصّلين من العملاء ولسا ما سلّموها
        if (isAdmin && (_sync?.loggedIn ?? false)) ...[
          GlassCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.payments_outlined, color: Color(0xFF2E7D32), size: 30),
              title: Text('سجل التحصيل',
                  style: TextStyle(fontWeight: FontWeight.w900, color: DawadiyaColors.text)),
              subtitle: Text('كم استلم كل محصّل ومن مين، وكم باقي عنده',
                  style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              trailing: const Icon(Icons.chevron_left),
              onTap: _openCustodyAdminPage,
            ),
          ),
          const SizedBox(height: 10),
          GlassCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.insights_outlined, color: Color(0xFF1565C0), size: 30),
              title: Text('تقارير المحصّلين',
                  style: TextStyle(fontWeight: FontWeight.w900, color: DawadiyaColors.text)),
              subtitle: Text('كم قرأ كل محصّل، ومين ما انقرأ (مسافر/مقفول)، وكم استلم',
                  style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => _openCollectorReport(mine: false),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (heroes.isNotEmpty) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < heroes.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                heroes[i],
              ],
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (rows.isNotEmpty)
          GlassCard(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Icon(Icons.bar_chart, color: DawadiyaColors.blue),
                  const SizedBox(width: 6),
                  Text('تفاصيل الحسابات',
                      style: TextStyle(
                          color: DawadiyaColors.text,
                          fontWeight: FontWeight.w900,
                          fontSize: 15)),
                ]),
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  rows[i],
                ],
              ],
            ),
          ),
        if (isAdmin && (show('حساب المشروع') || show('المصروفات'))) ...[
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0B2A5B), Color(0xFF1565C0)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('حساب المشروع — $period',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                const Divider(color: Colors.white24),
                _cashLine('الدخل (المحصّل)', money(r.collectedHalalas)),
                if (r.walletHalalas > 0)
                  _cashLine('رصيد المحافظ (مقدماً)', money(r.walletHalalas)),
                _cashLine('مصروفات الصيانة', '− ${money(r.expensesHalalas)}'),
                const Divider(color: Colors.white24),
                Row(children: [
                  Expanded(
                    child: Text(net >= 0 ? 'الصافي في الصندوق' : 'العجز',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                  ),
                  Text(money(net.abs()),
                      style: TextStyle(
                          color: net >= 0 ? const Color(0xFFFFE082) : const Color(0xFFFF8A80),
                          fontWeight: FontWeight.w900,
                          fontSize: 22)),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: _openMaintenanceExpensesDialog,
            icon: const Icon(Icons.build_circle_outlined),
            label: const Text('قائمة مصروفات الصيانة'),
          ),
        ],
      ],
    );
  }

  Widget _cashLine(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13.5)),
          ),
          Text(value,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
        ]),
      );

  Future<void> _confirmDepositSubmission(DepositReceiptSubmission sub) async {
    if (_needsNet('تأكيد الشحن')) return;
    if (sub.status != 'قيد المراجعة') {
      _showSnack('تمت معالجة هذا الطلب مسبقاً (${sub.status}).', isError: true);
      return;
    }
    MeterRecord? targetMeter;
    for (final m in _store.meters) {
      if (m.id == sub.clientId || m.meterNumber == sub.meterNumber) {
        targetMeter = m;
        break;
      }
    }
    if (targetMeter != null) {
      targetMeter.creditWallet(sub.amount,
          channel: sub.channel, receipt: sub.receiptLabel);
    }
    _sync?.send('confirm_deposit', {'depositId': sub.id},
        meterId: targetMeter?.id);
    sub.status = 'مؤكد';
    _addLog(
      category: 'wallet_recharge',
      monthKey: _currentMonthLabel,
      title: 'تأكيد طلب شحن محفظة — المسؤول',
      details:
          'أكد المسؤول طلب شحن محفظة العميل ${sub.clientName} (عداد ${sub.meterNumber}) بمبلغ ${sub.amount.toStringAsFixed(2)} ر.ي عبر ${sub.channel} (${sub.receiptLabel}).',
      actor: 'المسؤول',
    );
    await _saveStore();
    _showSnack('تم تأكيد الطلب وإضافة المبلغ إلى محفظة العميل.');
  }

  Future<void> _rejectDepositSubmission(DepositReceiptSubmission sub) async {
    if (_needsNet('رفض الشحن')) return;
    if (sub.status != 'قيد المراجعة') {
      _showSnack('تمت معالجة هذا الطلب مسبقاً (${sub.status}).', isError: true);
      return;
    }
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('سبب رفض طلب الشحن'),
        content: TextField(
          controller: reasonCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            hintText: 'مثال: رقم العملية غير موجود في كشف الحساب',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              if (reasonCtrl.text.trim().length < 3) return;
              Navigator.pop(ctx, reasonCtrl.text.trim());
            },
            child: const Text('رفض الطلب'),
          ),
        ],
      ),
    );
    if (reason == null) return;
    sub.status = 'مرفوض';
    sub.reviewNote = reason;
    _sync?.send('reject_deposit', {'depositId': sub.id, 'note': reason});
    for (final m in _store.meters) {
      if (m.id == sub.clientId || m.meterNumber == sub.meterNumber) {
        m.addNotification(
          'تم رفض طلب الشحن ❌',
          'طلب شحن ${sub.amount.toStringAsFixed(2)} ر.ي عبر ${sub.channel} '
              '(رقم العملية: ${sub.receiptLabel}) لم يُقبل. السبب: $reason',
        );
        break;
      }
    }
    _addLog(
      category: 'wallet_recharge',
      monthKey: _currentMonthLabel,
      title: 'رفض طلب شحن محفظة — المسؤول',
      details:
          'رفض المسؤول طلب شحن محفظة العميل ${sub.clientName} (عداد ${sub.meterNumber}) بمبلغ ${sub.amount.toStringAsFixed(2)} ر.ي عبر ${sub.channel} (${sub.receiptLabel}).',
      actor: 'المسؤول',
    );
    await _saveStore();
    _showSnack('تم رفض طلب شحن المحفظة.');
  }

  /// لون وحرف لكل وسيلة دفع (أيقونات بسيطة من عندنا، بدون شعارات البنوك)
  static ({Color color, IconData icon}) _channelStyle(String channel) {
    final c = channel.trim();
    if (c.contains('كريمي')) return (color: const Color(0xFF2E7D32), icon: Icons.account_balance);
    if (c.contains('جيب')) return (color: const Color(0xFFEF6C00), icon: Icons.phone_android);
    if (c.contains('كاش') || c.contains('موبايل')) {
      return (color: const Color(0xFF6A1B9A), icon: Icons.smartphone);
    }
    if (c.contains('بنك') || c.contains('مصرف')) {
      return (color: const Color(0xFF1565C0), icon: Icons.account_balance);
    }
    if (c.contains('نقد') || c.contains('كاش')) return (color: const Color(0xFF00897B), icon: Icons.payments);
    const palette = [Color(0xFF1565C0), Color(0xFF00838F), Color(0xFF5D4037), Color(0xFFAD1457)];
    return (color: palette[c.hashCode.abs() % palette.length], icon: Icons.account_balance_wallet);
  }

  static ({String label, Color color, IconData icon}) _depositStatusStyle(String status) =>
      switch (status) {
        'مؤكد' => (label: 'معتمد', color: DawadiyaColors.success, icon: Icons.check_circle),
        'مرفوض' => (label: 'مرفوض', color: DawadiyaColors.danger, icon: Icons.cancel),
        _ => (label: 'بانتظار المراجعة', color: DawadiyaColors.warning, icon: Icons.hourglass_top),
      };

  /// تصنيف وسيلة الدفع لأزرار الفلترة: الكريمي / جيب / بنك آخر
  static String _channelGroup(String channel) {
    final c = channel.trim();
    if (c.contains('كريمي')) return 'الكريمي';
    if (c.contains('جيب')) return 'جيب';
    return 'بنك آخر';
  }

  Widget _walletStatusPill(DepositReceiptSubmission d) {
    final st = _depositStatusStyle(d.status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: st.color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(st.icon, size: 15, color: st.color),
        const SizedBox(width: 4),
        Text(st.label,
            style: TextStyle(color: st.color, fontWeight: FontWeight.w800, fontSize: 12.5)),
      ]),
    );
  }

  Widget _walletChannelIcon(String channel, {double size = 48}) {
    final ch = _channelStyle(channel);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: ch.color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: ch.color.withOpacity(0.5)),
      ),
      child: Icon(ch.icon, color: ch.color, size: size * 0.54),
    );
  }

  Widget _walletSupportLine() {
    final phone = _store.supportConfig.supportPhone.trim();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.headset_mic, size: 17, color: Colors.white70),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              phone.isEmpty
                  ? 'تحتاج مساعدة؟ تواصل مع الدعم الفني'
                  : 'تحتاج مساعدة؟ الدعم الفني: $phone',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  /// صفحة «طلبات شحن المحافظ» للمسؤول والمالك
  void _openAdminWalletRequestsModal() {
    var status = 'قيد المراجعة';
    var group = 'الكل';
    var query = '';
    final searchCtrl = TextEditingController();
    _pushThemedPage('طلبات شحن المحافظ', 'راجع الإيصالات واعتمدها أو ارفضها', (setLocal) {
      final all = _store.depositSubmissions;
      final byGroup = [
        for (final d in all)
          if (group == 'الكل' || _channelGroup(d.channel) == group) d
      ];
      int count(String s) => byGroup.where((d) => d.status == s).length;
      final q = query.trim();
      final list = [
        for (final d in byGroup.reversed)
          if (d.status == status &&
              (q.isEmpty ||
                  d.clientName.contains(q) ||
                  d.meterNumber.contains(q) ||
                  d.receiptLabel.contains(q)))
            d
      ];
      final shownTotal = list.fold<double>(0, (a, d) => a + d.amount);

      Widget groupChip(String g) {
        final sel = group == g;
        final IconData icon = switch (g) {
          'الكريمي' => Icons.account_balance,
          'جيب' => Icons.phone_android,
          'بنك آخر' => Icons.account_balance_outlined,
          _ => Icons.apps,
        };
        return Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: GestureDetector(
            onTap: () => setLocal(() => group = g),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: sel ? Colors.white : Colors.white.withOpacity(0.10),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: sel ? Colors.white : Colors.white24),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 17, color: sel ? DawadiyaColors.blue : Colors.white),
                const SizedBox(width: 6),
                Text(g,
                    style: TextStyle(
                        color: sel ? DawadiyaColors.blue : Colors.white,
                        fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        );
      }

      Widget statusBox(String s, String label) {
        final sel = status == s;
        final st = _depositStatusStyle(s);
        return Expanded(
          child: GestureDetector(
            onTap: () => setLocal(() => status = s),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              decoration: BoxDecoration(
                color: sel ? st.color : Colors.white.withOpacity(0.10),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: sel ? st.color : Colors.white24, width: sel ? 2 : 1),
              ),
              child: Column(children: [
                Icon(st.icon, color: Colors.white, size: 20),
                const SizedBox(height: 4),
                Text('${count(s)}',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20)),
                Text(label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
              ]),
            ),
          ),
        );
      }

      Widget card(DepositReceiptSubmission d) {
        final st = _depositStatusStyle(d.status);
        return GlassCard(
          accent: st.color,
          onTap: () async {
            await _openWalletRequestDetails(d);
            setLocal(() {});
          },
          child: Row(
            children: [
              _walletChannelIcon(d.channel),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text(d.channel,
                            style: TextStyle(
                                color: _channelStyle(d.channel).color,
                                fontWeight: FontWeight.w800,
                                fontSize: 13)),
                      ),
                      _walletStatusPill(d),
                    ]),
                    const SizedBox(height: 2),
                    Text('${d.amount.toStringAsFixed(2)} ر.ي',
                        style: TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w900, color: DawadiyaColors.text)),
                    Text('${d.clientName} • عداد ${d.meterNumber}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700, color: DawadiyaColors.text)),
                    if (d.receiptLabel.trim().isNotEmpty)
                      Text('رقم الإيصال: ${d.receiptLabel}',
                          style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
                    if (d.forMonth.isNotEmpty)
                      Text('لسداد فاتورة ${d.forMonth} (تتسدد مع الاعتماد)',
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: DawadiyaColors.success)),
                    Row(children: [
                      Icon(Icons.schedule, size: 13, color: DawadiyaColors.muted),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(d.timestamp,
                            style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
                      ),
                    ]),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_left, color: DawadiyaColors.muted),
            ],
          ),
        );
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final g in const ['الكل', 'الكريمي', 'جيب', 'بنك آخر']) groupChip(g),
            ]),
          ),
          const SizedBox(height: 12),
          Row(children: [
            statusBox('قيد المراجعة', 'بانتظار المراجعة'),
            const SizedBox(width: 8),
            statusBox('مؤكد', 'المعتمدة'),
            const SizedBox(width: 8),
            statusBox('مرفوض', 'المرفوضة'),
          ]),
          if (shownTotal > 0) ...[
            const SizedBox(height: 8),
            Text('المجموع المعروض: ${shownTotal.toStringAsFixed(2)} ر.ي',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: searchCtrl,
            onChanged: (v) => setLocal(() => query = v),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'بحث بالاسم أو رقم العداد أو رقم الإيصال',
              hintStyle: const TextStyle(color: Colors.white60),
              prefixIcon: const Icon(Icons.search, color: Colors.white70),
              filled: true,
              fillColor: Colors.white.withOpacity(0.10),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                status == 'قيد المراجعة' ? 'ما فيه طلبات تنتظر المراجعة 🎉' : 'ما فيه طلبات هنا',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 15),
              ),
            ),
          for (final d in list) card(d),
          _walletSupportLine(),
        ],
      );
    });
  }

  /// تفاصيل طلب شحن: صورة الإيصال كبيرة + اعتماد / رفض
  Future<void> _openWalletRequestDetails(DepositReceiptSubmission d) {
    return _pushThemedPage('تفاصيل طلب الشحن', d.clientName, (setLocal) {
      final pending = d.status == 'قيد المراجعة';
      final img = d.receiptImagePath.trim();
      final hasImg = img.isNotEmpty && File(img).existsSync();

      Widget row(IconData icon, String label, String value) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Icon(icon, size: 18, color: DawadiyaColors.muted),
              const SizedBox(width: 8),
              Text('$label: ', style: TextStyle(color: DawadiyaColors.muted, fontSize: 13.5)),
              Expanded(
                child: Text(value,
                    style: TextStyle(
                        color: DawadiyaColors.text, fontWeight: FontWeight.w700, fontSize: 13.5)),
              ),
            ]),
          );

      Future<void> act(Future<void> Function(DepositReceiptSubmission) f) async {
        await f(d);
        if (!mounted) return;
        setLocal(() {});
        if (d.status != 'قيد المراجعة') Navigator.of(context).maybePop();
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            accent: _depositStatusStyle(d.status).color,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  _walletChannelIcon(d.channel, size: 54),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(d.channel,
                          style: TextStyle(
                              color: _channelStyle(d.channel).color,
                              fontWeight: FontWeight.w800)),
                      Text('${d.amount.toStringAsFixed(2)} ر.ي',
                          style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              color: DawadiyaColors.text)),
                    ]),
                  ),
                  _walletStatusPill(d),
                ]),
                const Divider(height: 22),
                row(Icons.person, 'العميل', d.clientName),
                row(Icons.speed, 'العداد', d.meterNumber),
                if (d.phone.trim().isNotEmpty) row(Icons.phone, 'الجوال', d.phone),
                if (d.receiptLabel.trim().isNotEmpty)
                  row(Icons.confirmation_number, 'رقم الإيصال', d.receiptLabel),
                if (d.forMonth.isNotEmpty)
                  row(Icons.receipt_long, 'لسداد فاتورة', d.forMonth),
                row(Icons.schedule, 'التاريخ', d.timestamp),
                if (d.status == 'مرفوض' && d.reviewNote.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('سبب الرفض: ${d.reviewNote}',
                        style: const TextStyle(fontSize: 13, color: DawadiyaColors.danger)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text('صورة الإيصال',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: hasImg ? () => _openFullImagePreview('إيصال ${d.receiptLabel}', img) : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Container(
                height: 320,
                color: Colors.white.withOpacity(0.10),
                child: hasImg
                    ? Image.file(File(img), fit: BoxFit.contain)
                    : const Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.receipt_long, color: Colors.white60, size: 48),
                          SizedBox(height: 6),
                          Text('ما فيه صورة إيصال على هذا الجوال',
                              style: TextStyle(color: Colors.white70)),
                        ]),
                      ),
              ),
            ),
          ),
          if (hasImg)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('اضغط على الصورة لتكبيرها',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60, fontSize: 12)),
            ),
          if (pending) ...[
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: DawadiyaColors.success,
                      minimumSize: const Size.fromHeight(50)),
                  onPressed: () => act(_confirmDepositSubmission),
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('اعتماد'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: DawadiyaColors.danger,
                      minimumSize: const Size.fromHeight(50)),
                  onPressed: () => act(_rejectDepositSubmission),
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('رفض'),
                ),
              ),
            ]),
          ],
          _walletSupportLine(),
        ],
      );
    });
  }

  /// بطاقة إحصائية بأيقونة دائرية (الإيرادات والرقابة)
  Widget _revStat(IconData icon, String label, String value, Color color,
      {String? sub, bool danger = false, VoidCallback? onTap}) {
    return GlassCard(
      onTap: onTap,
      color: danger ? DawadiyaColors.dangerBg : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: danger ? DawadiyaColors.dangerText : DawadiyaColors.text)),
                FittedBox(
                  alignment: AlignmentDirectional.centerStart,
                  fit: BoxFit.scaleDown,
                  child: Text(value,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: danger ? DawadiyaColors.dangerText : color)),
                ),
                if (sub != null)
                  Text(sub,
                      style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              ],
            ),
          ),
          if (onTap != null) Icon(Icons.chevron_left, color: color),
        ],
      ),
    );
  }

  Widget _buildAdminDepositApprovalsCard() {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'قائمة صور الإيداعات وشحن المحافظ (للمسؤول فقط)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _openAdminWalletRequestsModal,
                  icon: const Icon(Icons.open_in_new, size: 17),
                  label: const Text('نافذة مستقلة'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_store.depositSubmissions.isEmpty)
              Text(
                'لا توجد إيداعات أو طلبات شحن واردة حالياً.',
                style: TextStyle(fontSize: 13, color: DawadiyaColors.muted),
              )
            else
              ..._store.depositSubmissions.map((sub) {
                final isPending = sub.status == 'قيد المراجعة';
                return Card(
                  color: DawadiyaColors.tint(const Color(0xFFF7FAFD)),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'العميل: ${sub.clientName} — عداد رقم ${sub.meterNumber}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'الوسيلة: ${sub.channel} | المبلغ: ${sub.amount.toStringAsFixed(2)} ر.ي | المرفق: ${sub.receiptLabel}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        Text(
                          'الحالة: ${sub.status} • ${sub.timestamp}',
                          style: TextStyle(
                              fontSize: 12, color: DawadiyaColors.muted),
                        ),
                        if (sub.receiptImagePath.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          TextButton.icon(
                            onPressed: () => _openFullImagePreview(
                                'صورة الإيداع — ${sub.receiptLabel}',
                                sub.receiptImagePath),
                            icon: const Icon(Icons.image_outlined, size: 17),
                            label: const Text('معاينة صورة الإيداع'),
                          ),
                        ],
                        if (isPending) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              FilledButton.icon(
                                onPressed: () => _confirmDepositSubmission(sub),
                                icon: const Icon(Icons.check_circle_outline,
                                    size: 18),
                                label: const Text('تأكيد'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFB3261E),
                                  side: const BorderSide(
                                      color: Color(0xFFB3261E)),
                                ),
                                onPressed: () => _rejectDepositSubmission(sub),
                                icon: const Icon(Icons.cancel_outlined,
                                    size: 18),
                                label: const Text('رفض'),
                              ),
                            ],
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
    );
  }
}
