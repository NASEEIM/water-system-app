// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// إضافة عداد جديد
extension _MeterAddPart on _DawadiyaControllerScreenState {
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
}
