// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _MeterDialogsPart on _DawadiyaControllerScreenState {
  Future<void> _openAddMeterDialog(
    SessionInfo session, {
    required String defaultMonth,
  }) async {
    if (session.role != UserRoleType.admin) {
      _showSnack('إضافة العدادات متاحة للمسؤول/المالك فقط.', isError: true);
      return;
    }

    final clientNameCtrl = TextEditingController();
    final meterUserCtrl = TextEditingController();
    final meterNumCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController();

    final accountNumCtrl = TextEditingController();
    final zoneCtrl = TextEditingController();
    final squareCtrl = TextEditingController();
    final collectorCtrl = TextEditingController();
    final collectorPhoneCtrl = TextEditingController();
    final prevCtrl = TextEditingController(text: '0');
    final currCtrl = TextEditingController();
    final unitPriceCtrl =
        TextEditingController(text: _store.defaultUnitPrice.toString());
    final subFeeCtrl = TextEditingController();
    final otherFeeCtrl = TextEditingController();
    final arrearsCtrl = TextEditingController();
    final paidPeriodCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    String chosenMonth = defaultMonth;
    final selectedMonths = <String>{defaultMonth};
    bool disconnectionWarning = false;

    const fieldLabelStyle = TextStyle(fontSize: 10.5);
    const fieldTextStyle = TextStyle(fontSize: 11.5);
    const fieldPad = EdgeInsets.symmetric(horizontal: 8, vertical: 8);

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final prevVal = double.tryParse(prevCtrl.text.trim()) ?? 0.0;
          final currVal = double.tryParse(currCtrl.text.trim()) ?? 0.0;
          final priceVal = double.tryParse(unitPriceCtrl.text.trim()) ??
              _store.defaultUnitPrice;
          final subVal = double.tryParse(subFeeCtrl.text.trim()) ?? 0.0;
          final otherVal = double.tryParse(otherFeeCtrl.text.trim()) ?? 0.0;
          final arrearsVal = double.tryParse(arrearsCtrl.text.trim()) ?? 0.0;
          final paidVal = double.tryParse(paidPeriodCtrl.text.trim()) ?? 0.0;

          final selectableMonths = availableMonthsSequence(
            maxYear: DateTime.now().year,
            extraMonths: [...selectedMonths, chosenMonth, ..._collectKnownMonths()],
            includeNextYearAfterDecember: chosenMonth.startsWith('ديسمبر'),
          );

          final sortedDraftMonths =
              MeterRecord.sortMonthsChronologically(selectedMonths.toList());

          final draftMeter = MeterRecord(
            id: 'draft',
            clientName: clientNameCtrl.text.trim(),
            meterUsername: meterUserCtrl.text.trim(),
            meterNumber: meterNumCtrl.text.trim(),
            phone: phoneCtrl.text.trim(),
            email: '',
            password: passCtrl.text.trim(),
            previousReading: prevVal,
            currentReading: currVal,
            tariffPerUnit: priceVal,
            billedMonths: sortedDraftMonths,
            createdMonth: chosenMonth,
            monthPreviousReadings: {chosenMonth: prevVal},
            monthCurrentReadings: {chosenMonth: currVal},
            accountNumber: accountNumCtrl.text.trim(),
            zoneName: zoneCtrl.text.trim(),
            squareName: squareCtrl.text.trim(),
            collectorName: collectorCtrl.text.trim(),
            collectorPhone: collectorPhoneCtrl.text.trim(),
            subscriptionFee: subVal,
            otherFees: otherVal,
            openingBalance: arrearsVal < 0 ? 0 : arrearsVal,
            invoiceNote: noteCtrl.text.trim(),
            disconnectionWarning: disconnectionWarning,
          );

          void refreshDraft() => setLocal(() {});

          return AlertDialog(
            title: const Text(
              'أضف عداد وحساب عميل + الفاتورة',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 780,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'بيانات العميل والعداد:',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: clientNameCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'اسم المشترك / العميل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: meterNumCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رقم العداد',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: meterUserCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'اسم المستخدم للعميل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: accountNumCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رقم الحساب',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            style: fieldTextStyle,
                            keyboardType: TextInputType.phone,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رقم التلفون / الجوال',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: passCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'كلمة مرور مؤقتة للعميل',
                              helperText: 'فاضي = 1111، ويغيّرها أول دخول',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 14),
                            decoration: BoxDecoration(
                              border:
                                  Border.all(color: const Color(0xFFBDBDBD)),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'الرقم التسلسلي للجهاز: يُؤخذ تلقائياً من رقم '
                              'العداد عند الإنشاء',
                              style: TextStyle(fontSize: 11.5, color: DawadiyaColors.muted),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: zoneCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: InputDecoration(
                              labelText: 'المنطقة',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: const OutlineInputBorder(),
                              suffixIcon: _suggestionsButton(
                                  zoneCtrl, _knownZones(), refreshDraft),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: squareCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: InputDecoration(
                              labelText: 'المربع',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: const OutlineInputBorder(),
                              suffixIcon: _suggestionsButton(squareCtrl,
                                  _knownSquares(zoneCtrl.text), refreshDraft),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: collectorCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'المحصل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: collectorPhoneCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'تلفون المحصل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: prevCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'القراءة السابقة (الافتتاحية)',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: currCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'القراءة الحالية',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: unitPriceCtrl,
                            style: fieldTextStyle,
                            // السعر يأتي تلقائياً من إعدادات المشروع (يغيّره المسؤول من هناك)
                            readOnly: true,
                            enabled: false,
                            decoration: const InputDecoration(
                              labelText: 'سعر الوحدة (من إعدادات المشروع)',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: subFeeCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رسوم الاشتراك',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: otherFeeCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رسوم أخرى',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: arrearsCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText:
                                  'المتأخرات',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: selectableMonths.contains(chosenMonth)
                          ? chosenMonth
                          : selectableMonths.last,
                      style: fieldTextStyle.copyWith(color: DawadiyaColors.text),
                      decoration: const InputDecoration(
                        labelText: 'تاريخ الإصدار / الشهر',
                        labelStyle: fieldLabelStyle,
                        contentPadding: fieldPad,
                        border: OutlineInputBorder(),
                      ),
                      items: selectableMonths
                          .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setLocal(() {
                            // استبدال شهر الإصدار السابق بدل إضافة شهر جديد فوقه
                            selectedMonths.remove(chosenMonth);
                            chosenMonth = v;
                            selectedMonths.add(v);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      style: fieldTextStyle,
                      onChanged: (_) => refreshDraft(),
                      decoration: const InputDecoration(
                        labelText: 'الملاحظات',
                        labelStyle: fieldLabelStyle,
                        contentPadding: fieldPad,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    SwitchListTile(
                      value: disconnectionWarning,
                      onChanged: (v) => setLocal(() => disconnectionWarning = v),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'إظهار إنذار فصل الخدمة على الفاتورة',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'الأشهر المرفقة للفاتورة (تُنسّق تلقائياً بالترتيب الزمني):',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      children: selectableMonths.map((m) {
                        final active = selectedMonths.contains(m);
                        return FilterChip(
                          label: Text(m, style: const TextStyle(fontSize: 10.5)),
                          selected: active,
                          onSelected: (sel) {
                            setLocal(() {
                              if (sel) {
                                selectedMonths.add(m);
                              } else if (selectedMonths.length > 1) {
                                selectedMonths.remove(m);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const Divider(height: 18),
                    const Text(
                      'معاينة الفاتورة الرسمية (صفحة واحدة A4 — حساب تلقائي):',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    OfficialWaterInvoiceSheet(
                      meter: draftMeter,
                      monthLabel: chosenMonth,
                      unitPrice: priceVal,
                      singlePageCompact: true,
                      phones: _store.invoicePhonesFor(chosenMonth),
                      debtAlertText: _store.debtAlertText,
                      debtAlertThreshold:
                          _store.debtAlertEnabled ? _store.debtAlertThreshold : 0,
                    ),
                  ],
                ),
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
                  final cName = clientNameCtrl.text.trim();
                  final mUser = meterUserCtrl.text.trim().isEmpty
                      ? meterNumCtrl.text.trim()
                      : meterUserCtrl.text.trim();
                  final mNum = meterNumCtrl.text.trim();
                  if (cName.isEmpty || mNum.isEmpty) {
                    _showSnack(
                      'يرجى إدخال اسم المشترك/العميل ورقم العداد.',
                      isError: true,
                    );
                    return;
                  }

                  final duplicateMeter = _store.meters.any(
                    (existing) =>
                        existing.meterNumber.trim().toLowerCase() ==
                        mNum.toLowerCase(),
                  );
                  if (duplicateMeter) {
                    _showSnack(
                      'هذا العداد موجود سابقاً',
                      isError: true,
                    );
                    return;
                  }

                  final duplicateClient = _store.meters.any(
                    (existing) =>
                        existing.clientName.trim().toLowerCase() ==
                        cName.toLowerCase(),
                  );
                  if (duplicateClient) {
                    _showSnack(
                      'اسم المشترك موجود سابقاً',
                      isError: true,
                    );
                    return;
                  }

                  final typedPass = passCtrl.text.trim();
                  final tempPass = typedPass.isEmpty ? kDefaultClientTempPassword : typedPass;
                  final tempErr = _tempPasswordError(tempPass);
                  if (tempErr != null) {
                    _showSnack(tempErr, isError: true);
                    return;
                  }
                  final prev = double.tryParse(prevCtrl.text.trim()) ?? 0;
                  final curr = double.tryParse(currCtrl.text.trim()) ?? 0;
                  if (curr < prev) {
                    _showSnack(
                      'القراءة الحالية لا يمكن أن تكون أقل من القراءة السابقة.',
                      isError: true,
                    );
                    return;
                  }

                  final effectivePrice =
                      priceVal > 0 ? priceVal : _store.defaultUnitPrice;
                  final cons = (curr == 0)
                      ? 0.0
                      : ((curr - prev) > 0 ? (curr - prev) : 0.0);
                  final computedMonthCost = cons * effectivePrice;

                  final sortedMonths = MeterRecord.sortMonthsChronologically(
                      selectedMonths.toList());

                  final rec = MeterRecord(
                    id: DateTime.now().microsecondsSinceEpoch.toString(),
                    clientName: cName,
                    meterUsername: mUser,
                    meterNumber: mNum,
                    phone: phoneCtrl.text.trim(),
                    email: '',
                    password: PasswordSecurityUtil.hashPassword(tempPass),
                    previousReading: prev,
                    currentReading: curr,
                    tariffPerUnit: effectivePrice,
                    billedMonths: sortedMonths,
                    createdMonth: chosenMonth,
                    monthPreviousReadings: {chosenMonth: prev},
                    monthCurrentReadings: {chosenMonth: curr},
                    accountNumber: accountNumCtrl.text.trim(),
                    zoneName: zoneCtrl.text.trim(),
                    squareName: squareCtrl.text.trim(),
                    collectorName: collectorCtrl.text.trim(),
                    collectorPhone: collectorPhoneCtrl.text.trim(),
                    subscriptionFee: subVal,
                    otherFees: otherVal,
                    openingBalance: arrearsVal < 0 ? 0 : arrearsVal,
                    invoiceNote: noteCtrl.text.trim(),
                    disconnectionWarning: disconnectionWarning,
                  );

                  rec.applyMonthAmount(chosenMonth,
                      double.parse(computedMonthCost.toStringAsFixed(2)));
                  rec.monthUnitPrices[chosenMonth] = effectivePrice;

                  _store.meters.add(rec);
                  _sync?.sendNewMeter(rec, firstReadingMonth: chosenMonth);
                  _addLog(
                    category: 'meter_add',
                    monthKey: chosenMonth,
                    title: 'تسجيل عداد وفاتورة — ${_actorLabel(session)}',
                    details:
                        'تم تسجيل العداد رقم ${rec.meterNumber} للعميل: ${rec.clientName} (العداد: ${rec.meterUsername}) بقراءة سابقة $prev وحالية $curr وربط الفاتورة في شهر $chosenMonth بواسطة ${_actorLabel(session)} | المستحق: ${rec.totalUnpaidAmount.toStringAsFixed(2)} ر.ي',
                    actor: _actorLabel(session),
                  );
                  await _saveStore();
                  if (mounted) Navigator.pop(ctx);
                  _showSnack(
                      'تم حفظ الفاتورة وربطها بالعداد الجديد وبيانات المشترك بنجاح.');
                },
                label: const Text('حفظ الفاتورة'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openMeterReplaceDialog(
    SessionInfo session,
    MeterRecord meter,
  ) async {
    if (session.role != UserRoleType.admin) {
      _showSnack('استبدال العداد متاح للمسؤول/المالك فقط.', isError: true);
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

    // الشهر يحدده النظام تلقائياً (أول شهر لم تصدر فاتورته) ولا يُختار يدوياً.
    final String chosenMonth =
        meter.replacementMonth(fallback: defaultNextMonth);
    final double lastIssuedReading =
        meter.previousReadingForMonth(chosenMonth);
    final oldDeviceSerial = meter.currentDeviceSerial;
    final confirmOldSerialCtrl = TextEditingController();
    final oldFinalReadingCtrl = TextEditingController();
    final replaceNoteCtrl = TextEditingController();
    bool oldUnreadable = false;
    final newNumberCtrl = TextEditingController();
    final startReadingCtrl = TextEditingController(text: '0');

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          return AlertDialog(
            title: Text(
              'استبدال العداد (تلف/تغيير) — ${meter.clientName}',
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: DawadiyaColors.tint(const Color(0xFFFFF3E0)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'رقم عداد العميل (${meter.meterNumber}) ثابت ولا يتغيّر أبداً، '
                      'فهو هوية العميل وموقعه. الجهاز الفيزيائي القديم رقمه '
                      '$oldDeviceSerial، وكل فواتير وديون هذا العميل السابقة تبقى '
                      'كما هي دون أي تغيير. هذا الإجراء يُسجَّل في سجل الرقابة ولا '
                      'يمكن التراجع عنه تلقائياً.',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: confirmOldSerialCtrl,
                    decoration: const InputDecoration(
                      labelText:
                          'للتأكيد: اكتب الرقم التسلسلي المكتوب على العداد الحالي',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'الاستبدال يُحتسب في فاتورة شهر (تلقائي)',
                      border: OutlineInputBorder(),
                    ),
                    child: Text(
                      '$chosenMonth — آخر قراءة صدرت بها فاتورة: '
                      '${lastIssuedReading.toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: oldUnreadable,
                    onChanged: (v) => setLocal(() => oldUnreadable = v ?? false),
                    title: const Text(
                        'شاشة العداد القديم تالفة ولا تُقرأ (يُقدّر الاستهلاك حسب الشهر السابق)'),
                  ),
                  if (!oldUnreadable)
                    TextField(
                      controller: oldFinalReadingCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText:
                            'القراءة الظاهرة على العداد القديم وقت التبديل (إلزامي)',
                        helperText:
                            'يجب ألا تقل عن ${lastIssuedReading.toStringAsFixed(2)}. '
                            'الفرق يُضاف لفاتورة $chosenMonth.',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: replaceNoteCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: oldUnreadable
                          ? 'ملاحظة للعميل (إلزامية) — تظهر في الفاتورة والتنبيهات'
                          : 'ملاحظة للعميل (اختيارية) — تظهر في الفاتورة والتنبيهات',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newNumberCtrl,
                    decoration: const InputDecoration(
                      labelText: 'الرقم التسلسلي للجهاز الجديد (مكتوب على العداد نفسه)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: startReadingCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText:
                          'القراءة الظاهرة في العداد الجديد قبل التشغيل',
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
              FilledButton(
                onPressed: () {
                  final confirmSerial = confirmOldSerialCtrl.text.trim();
                  final newSerial = newNumberCtrl.text.trim();
                  final startReading =
                      double.tryParse(startReadingCtrl.text.trim());
                  if (confirmSerial.isEmpty) {
                    _showSnack(
                        'اكتب الرقم التسلسلي المكتوب على العداد الحالي للتأكيد.',
                        isError: true);
                    return;
                  }
                  if (confirmSerial != oldDeviceSerial) {
                    _showSnack('هذا الرقم غير تابع لهذا العداد.',
                        isError: true);
                    return;
                  }
                  if (newSerial.isEmpty) {
                    _showSnack('أدخل الرقم التسلسلي للجهاز الجديد.',
                        isError: true);
                    return;
                  }
                  if (newSerial == oldDeviceSerial) {
                    _showSnack(
                        'الرقم الجديد مطابق للرقم القديم، أدخل رقماً مختلفاً.',
                        isError: true);
                    return;
                  }
                  if (startReading == null || startReading < 0) {
                    _showSnack('أدخل قراءة ابتدائية صحيحة.', isError: true);
                    return;
                  }
                  final oldFinalText =
                      oldUnreadable ? '' : oldFinalReadingCtrl.text.trim();
                  final double? oldFinal =
                      oldFinalText.isEmpty ? null : double.tryParse(oldFinalText);
                  if (oldFinalText.isNotEmpty && (oldFinal == null || oldFinal < 0)) {
                    _showSnack('القراءة الظاهرة على العداد القديم غير صحيحة.',
                        isError: true);
                    return;
                  }
                  final replaceNote = replaceNoteCtrl.text.trim();
                  final validation = meter.validateDeviceReplacement(
                    fromMonth: chosenMonth,
                    oldFinalReading: oldFinal,
                    oldMeterUnreadable: oldUnreadable,
                    note: replaceNote,
                  );
                  if (validation != null) {
                    _showSnack(validation, isError: true);
                    return;
                  }
                  Navigator.pop(ctx);
                  _confirmMeterReplace(
                    session,
                    meter,
                    newDeviceSerial: newSerial,
                    startReading: startReading,
                    fromMonth: chosenMonth,
                    oldFinalReading: oldFinal,
                    oldMeterUnreadable: oldUnreadable,
                    note: replaceNote,
                  );
                },
                child: const Text('استبدال'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmMeterReplace(
    SessionInfo session,
    MeterRecord meter, {
    required String newDeviceSerial,
    required double startReading,
    required String fromMonth,
    double? oldFinalReading,
    bool oldMeterUnreadable = false,
    String note = '',
  }) async {
    if (_needsNet('تبديل العداد')) return;
    final oldDeviceSerial = meter.currentDeviceSerial;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد استبدال العداد'),
        content: Text(
          'رقم عداد العميل (${meter.meterNumber}) يبقى كما هو. سيتم تسجيل '
          'الجهاز الفيزيائي القديم (رقمه التسلسلي $oldDeviceSerial) كجهاز سابق '
          'للعميل ${meter.clientName}، واعتماد الجهاز الجديد (رقمه التسلسلي '
          '$newDeviceSerial) بقراءة ابتدائية ${startReading.toStringAsFixed(2)}، '
          'تبدأ منها قراءة شهر $fromMonth. فواتير ودفعات العميل السابقة لا تتأثر. '
          'هل تؤكد؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد الاستبدال'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      meter.replaceMeterDevice(
        newDeviceSerial: newDeviceSerial,
        startReading: startReading,
        fromMonth: fromMonth,
        by: _actorLabel(session),
        oldFinalReading: oldFinalReading,
        oldMeterUnreadable: oldMeterUnreadable,
        note: note,
      );
    } on StateError catch (e) {
      _showSnack(e.message, isError: true);
      return;
    }
    _sync?.send('replace_meter', {
      'meterId': meter.id,
      'fromMonth': fromMonth,
      'newDeviceSerial': newDeviceSerial,
      'startReading': startReading,
      if (oldFinalReading != null) 'oldFinalReading': oldFinalReading,
      'oldMeterUnreadable': oldMeterUnreadable,
      'note': note,
    }, meterId: meter.id);
    final carried = meter.meterCarryOverConsumption[fromMonth] ?? 0.0;
    _addLog(
      category: 'meter_replace',
      monthKey: fromMonth,
      title: 'استبدال عداد — ${_actorLabel(session)}',
      details:
          'للعميل ${meter.clientName} (رقم العداد ${meter.meterNumber}، ثابت): '
          'تم استبدال الجهاز الفيزيائي رقمه التسلسلي $oldDeviceSerial بجهاز جديد '
          'رقمه التسلسلي $newDeviceSerial، بقراءة ابتدائية '
          '${startReading.toStringAsFixed(2)} اعتباراً من شهر $fromMonth. '
          'آخر قراءة للعداد القديم: ${oldFinalReading?.toStringAsFixed(2) ?? 'غير مقروءة (تقدير حسب الشهر السابق)'}، '
          'والاستهلاك المرحَّل لفاتورة الشهر: ${carried.toStringAsFixed(2)} وحدة.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    _showSnack('تم استبدال العداد بنجاح.');
  }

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
