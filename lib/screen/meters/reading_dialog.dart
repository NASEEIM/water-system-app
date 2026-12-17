// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// إدخال قراءة جديدة من لوحة الإدارة
extension _ReadingDialogPart on _DawadiyaControllerScreenState {
  Future<void> _openAddNewReadingDialog(
    SessionInfo session,
    MeterRecord meter,
  ) async {
    final bool isAdmin = session.role == UserRoleType.admin;
    final bool isStaff = session.role == UserRoleType.staff;

    if (isStaff &&
        session.staffAccount != null &&
        !session.staffAccount!.canRecordPayments &&
        !session.staffAccount!.canManageMeters) {
      _showSnack('لا تملك صلاحية إضافة قراءة جديدة.', isError: true);
      return;
    }

    meter.normalizeMonthsSequence();

    final baseMonths = _collectKnownMonths(includeNextYearAfterDecember: true);
    String defaultNextMonth =
        baseMonths.contains('ديسمبر 2026') ? 'ديسمبر 2026' : baseMonths.last;

    final recordedRanks = meter.monthCurrentReadings.keys
        .map((m) => monthSortRank(m))
        .whereType<int>()
        .toList();
    final existingRanks = recordedRanks.isNotEmpty
        ? recordedRanks
        : meter.billedMonths
            .map((m) => monthSortRank(m))
            .whereType<int>()
            .toList();
    if (existingRanks.isNotEmpty) {
      existingRanks.sort();
      final nextRank = existingRanks.last + 1;
      final nextYear = nextRank ~/ 12;
      final nextMonthIdx = nextRank % 12;
      defaultNextMonth = '${kArabicMonthNames[nextMonthIdx]} $nextYear';
    }

    String chosenMonth = defaultNextMonth;
    final newReadingCtrl = TextEditingController();
    final noteCtrl =
        TextEditingController(text: meter.monthNotes[chosenMonth] ?? '');
    final manualAmountCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final selectableMonths = availableMonthsSequence(
            maxYear: DateTime.now().year,
            extraMonths: [...baseMonths, chosenMonth],
            includeNextYearAfterDecember: true,
          );
          if (!selectableMonths.contains(chosenMonth)) {
            chosenMonth = selectableMonths.first;
          }

          final double autoPrevReading =
              meter.previousReadingForMonth(chosenMonth);
          final enteredNew = double.tryParse(newReadingCtrl.text.trim());
          final hasNewReading = enteredNew != null;
          final isValidReading =
              hasNewReading && (enteredNew == 0 || enteredNew >= autoPrevReading);
          final consumption = !isValidReading
              ? 0.0
              : meter.consumptionForMonth(chosenMonth, enteredNew);
          final tariff = _store.defaultUnitPrice;
          final computedAmount =
              double.parse((consumption * tariff).toStringAsFixed(2));

          return AlertDialog(
            title: Text(
              'إضافة قراءة / فاتورة جديدة — عداد ${meter.meterNumber}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: DawadiyaColors.tint(const Color(0xFFEAF2F8)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'العميل: ${meter.clientName} (${meter.meterUsername})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'الأشهر المنسّقة للعداد: ${meter.billedMonths.join(' ← ')}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: chosenMonth,
                    decoration: const InputDecoration(
                      labelText: 'شهر القراءة / الفاتورة الجديدة (2026 وما بعدها)',
                      border: OutlineInputBorder(),
                    ),
                    items: selectableMonths
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setLocal(() {
                          chosenMonth = v;
                          noteCtrl.text = meter.monthNotes[v] ?? '';
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () {
                        final curYear = parseYearFromMonthLabel(chosenMonth) ?? 2026;
                        final nextYearMonth = 'يناير ${curYear + 1}';
                        setLocal(() {
                          chosenMonth = nextYearMonth;
                          noteCtrl.text = meter.monthNotes[nextYearMonth] ?? '';
                        });
                      },
                      icon: const Icon(Icons.date_range, size: 18),
                      label: Text(
                        'الانتقال إلى سنة ${(parseYearFromMonthLabel(chosenMonth) ?? 2026) + 1}',
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextFormField(
                    key: ValueKey('prev_locked_$autoPrevReading'),
                    initialValue: autoPrevReading.toString(),
                    readOnly: true,
                    enabled: false,
                    decoration: const InputDecoration(
                      labelText:
                          'القراءة القديمة (تلقائية من الشهر السابق / تسجيل العداد)',
                      border: OutlineInputBorder(),
                      filled: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newReadingCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'أدخل القراءة الجديدة (الحالية)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (hasNewReading && !isValidReading)
                    const Text(
                      'القراءة الجديدة يجب أن تكون 0 أو أكبر من أو تساوي القراءة القديمة التلقائية.',
                      style: TextStyle(
                        color: Color(0xFFB3261E),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    )
                  else
                    Text(
                      'الاستهلاك المحسوب: ${consumption.toStringAsFixed(2)} م³ | قيمة الفاتورة التلقائية: ${computedAmount.toStringAsFixed(2)} ر.ي',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        color: DawadiyaColors.text,
                      ),
                    ),
                  if (isAdmin) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: manualAmountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText:
                            'تخصيص مبلغ يدوي للشهر (اختياري للمسؤول — الافتراضي: ${computedAmount.toStringAsFixed(2)})',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظة القراءة / الفاتورة (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.save),
                onPressed: () async {
                  if (newReadingCtrl.text.trim().isEmpty ||
                      enteredNew == null ||
                      (enteredNew != 0 && enteredNew < autoPrevReading)) {
                    _showSnack(
                      'يرجى إدخال قراءة جديدة صحيحة (0 أو أكبر من أو تساوي القراءة القديمة $autoPrevReading).',
                      isError: true,
                    );
                    return;
                  }

                  // القراءة بعد الحفظ = فاتورة طلعت للعميل: ما تتعدل من أي أحد
                  if (meter.monthCurrentReadings.containsKey(chosenMonth)) {
                    _showSnack(
                      'قراءة $chosenMonth محفوظة وفاتورتها طلعت للعميل، وما تتعدل.',
                      isError: true,
                    );
                    return;
                  }
                  // شهر عليه دفعات: قراءته مقفلة نهائياً (حتى للمسؤول) حتى
                  // لا يتغير مبلغ فاتورة تم تحصيل شيء منها.
                  if (meter.isMonthReadingLocked(chosenMonth)) {
                    _showSnack(
                      'شهر $chosenMonth عليه دفعات مسجلة، وقراءته مقفلة ولا يمكن تعديلها.',
                      isError: true,
                    );
                    return;
                  }

                  final double prevLocked = autoPrevReading;
                  final double currNew = enteredNew;
                  final double cons =
                      meter.consumptionForMonth(chosenMonth, currNew);
                  final double tariffRate = _store.defaultUnitPrice;

                  double monthBillAmount =
                      double.parse((cons * tariffRate).toStringAsFixed(2));
                  if (isAdmin && manualAmountCtrl.text.trim().isNotEmpty) {
                    final parsedManual =
                        double.tryParse(manualAmountCtrl.text.trim());
                    if (parsedManual != null && parsedManual >= 0) {
                      monthBillAmount =
                          double.parse(parsedManual.toStringAsFixed(2));
                    }
                  }

                  meter.previousReading = prevLocked;
                  if (currNew > 0) {
                    meter.currentReading = currNew;
                  }
                  meter.tariffPerUnit = tariffRate;
                  meter.monthPreviousReadings[chosenMonth] = prevLocked;
                  meter.monthCurrentReadings[chosenMonth] = currNew;

                  if (!meter.billedMonths.contains(chosenMonth)) {
                    meter.billedMonths.add(chosenMonth);
                  }
                  meter.normalizeMonthsSequence();

                  meter.applyMonthAmount(chosenMonth, monthBillAmount);
                  meter.monthUnitPrices[chosenMonth] = tariffRate;
                  // السيرفر يحسب المبلغ بنفسه بنفس القاعدة (المبلغ اليدوي لا يُرسل)
                  _sync?.send('record_reading',
                      {'meterId': meter.id, 'month': chosenMonth, 'reading': currNew},
                      meterId: meter.id);
                  if (session.role == UserRoleType.admin) {
                    meter.setMonthCollector(chosenMonth, _store.adminDisplayName, '');
                  } else {
                    meter.setMonthCollector(
                      chosenMonth,
                      session.staffAccount?.name ?? session.displayName,
                      session.staffAccount?.phone ?? '',
                    );
                  }

                  final noteVal = noteCtrl.text.trim();
                  if (noteVal.isEmpty) {
                    meter.monthNotes.remove(chosenMonth);
                  } else {
                    meter.monthNotes[chosenMonth] = noteVal;
                  }

                  _addLog(
                    category: 'meter_edit',
                    monthKey: chosenMonth,
                    title:
                        'إضافة قراءة / فاتورة جديدة ($chosenMonth) — ${_actorLabel(session)}',
                    details:
                        'العميل: ${meter.clientName} (عداد ${meter.meterNumber}) | الشهر: $chosenMonth | القراءة القديمة التلقائية: $prevLocked | القراءة الجديدة: $currNew | الاستهلاك: ${cons.toStringAsFixed(2)} م³ | قيمة الفاتورة: ${monthBillAmount.toStringAsFixed(2)} ر.ي.',
                    actor: _actorLabel(session),
                  );

                  await _saveStore();
                  if (mounted) Navigator.pop(ctx);
                  _showSnack(
                      'تمت إضافة القراءة الجديدة وتنسيق الأشهر وحفظ الفاتورة.');
                },
                label: const Text('حفظ القراءة الجديدة'),
              ),
            ],
          );
        },
      ),
    );
  }
}
