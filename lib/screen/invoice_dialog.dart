// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _InvoiceDialogPart on _DawadiyaControllerScreenState {
  Future<void> _openOfficialInvoiceDialog(
    MeterRecord meter,
    String monthLabel, {
    bool canEdit = false,
  }) async {
    // الرقم التسلسلي يُشتق تلقائياً من الجهاز الفعلي المثبَّت، ولا يُكتب يدوياً هنا.
    final accCtrl = TextEditingController(text: meter.accountNumber);
    final zoneCtrl = TextEditingController(text: meter.zoneName);
    final squareCtrl = TextEditingController(text: meter.squareName);
    final collectorCtrl = TextEditingController(text: meter.collectorName);
    final collectorPhoneCtrl = TextEditingController(text: meter.collectorPhone);
    final subFeeCtrl = TextEditingController(
        text: meter.monthSubFee(monthLabel).toStringAsFixed(0));
    final otherFeeCtrl = TextEditingController(
        text: meter.monthOtherFee(monthLabel).toStringAsFixed(0));
    final arrearsCtrl =
        TextEditingController(text: meter.previousArrears.toStringAsFixed(0));
    final paidPeriodCtrl =
        TextEditingController(text: meter.paidInPeriod.toStringAsFixed(0));
    final noteCtrl = TextEditingController(text: meter.invoiceNote);
    bool warning = meter.disconnectionWarning;
    bool editMode = false;
    final invoiceKey = GlobalKey();
    bool exporting = false;
    // الموظف عمله إدخال القراءات فقط — التصدير للعميل والمسؤول
    final bool canExportInvoice = _session?.role == UserRoleType.client ||
        _session?.role == UserRoleType.admin;

    Future<void> runExport(
        StateSetter setLocal, Future<void> Function() action) async {
      if (exporting) return;
      setLocal(() => exporting = true);
      try {
        await action();
      } catch (e) {
        _showSnack('تعذر تصدير الفاتورة: $e', isError: true);
      } finally {
        if (mounted) setLocal(() => exporting = false);
      }
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'فاتورة المياه الرسمية — الداودية',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 720,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canEdit && editMode) ...[
                    Row(
                      children: [
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'الرقم التسلسلي للجهاز (تلقائي)',
                              border: OutlineInputBorder(),
                            ),
                            child: Text(meter.currentDeviceSerial),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: accCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: const InputDecoration(
                              labelText: 'رقم الحساب',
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
                            controller: zoneCtrl,
                            decoration: InputDecoration(
                              labelText: 'المنطقة',
                              border: const OutlineInputBorder(),
                              suffixIcon: _suggestionsButton(
                                  zoneCtrl, _knownZones(), () => setLocal(() {})),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: squareCtrl,
                            decoration: InputDecoration(
                              labelText: 'المربع',
                              border: const OutlineInputBorder(),
                              suffixIcon: _suggestionsButton(squareCtrl,
                                  _knownSquares(zoneCtrl.text), () => setLocal(() {})),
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
                            controller: collectorCtrl,
                            decoration: const InputDecoration(
                              labelText: 'اسم المحصل',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: collectorPhoneCtrl,
                            decoration: const InputDecoration(
                              labelText: 'رقم تلفون المحصل',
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
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'رسوم الاشتراك',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: otherFeeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'رسوم أخرى',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'المتأخرات (تلقائي)',
                              border: OutlineInputBorder(),
                            ),
                            child: Text(meter
                                .arrearsBefore(monthLabel)
                                .toStringAsFixed(2)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'الملاحظات أسفل الفاتورة',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    SwitchListTile(
                      value: warning,
                      onChanged: (v) => setLocal(() => warning = v),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('إظهار عبارة: إنذار فصل الخدمة'),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        meter.accountNumber = accCtrl.text.trim();
                        meter.zoneName = zoneCtrl.text.trim();
                        meter.squareName = squareCtrl.text.trim();
                        meter.collectorName = collectorCtrl.text.trim();
                        meter.collectorPhone = collectorPhoneCtrl.text.trim();
                        final newSub =
                            double.tryParse(subFeeCtrl.text.trim()) ?? 0;
                        final newOther =
                            double.tryParse(otherFeeCtrl.text.trim()) ?? 0;
                        if (_needsNet('تعديل الرسوم')) return;
                        final oldTotal = meter.amountForMonth(monthLabel);
                        try {
                          // الرسوم تدخل في مبلغ فاتورة هذا الشهر
                          meter.setMonthFees(monthLabel,
                              sub: newSub, other: newOther);
                        } on StateError catch (e) {
                          _showSnack(e.message, isError: true);
                          return;
                        }
                        _sync?.send('set_month_fees', {
                          'meterId': meter.id,
                          'month': monthLabel,
                          'sub': newSub,
                          'other': newOther,
                        }, meterId: meter.id);
                        final newTotal = meter.amountForMonth(monthLabel);
                        if (newTotal != oldTotal) {
                          _addLog(
                            category: 'general',
                            monthKey: monthLabel,
                            title: 'تعديل رسوم فاتورة $monthLabel — المسؤول',
                            details:
                                'العميل ${meter.clientName} (عداد ${meter.meterNumber}) | '
                                'رسوم الاشتراك: ${newSub.toStringAsFixed(2)} | رسوم أخرى: ${newOther.toStringAsFixed(2)} | '
                                'مبلغ الفاتورة: ${oldTotal.toStringAsFixed(2)} ← ${newTotal.toStringAsFixed(2)} ر.ي.',
                            actor: 'المسؤول',
                          );
                        }
                        meter.invoiceNote = noteCtrl.text.trim();
                        meter.disconnectionWarning = warning;
                        await _saveStore();
                        setLocal(() => editMode = false);
                        _showSnack('تم حفظ وتحديث بيانات الفاتورة الرسمية.');
                      },
                      icon: const Icon(Icons.save),
                      label: const Text('حفظ التعديلات على الفاتورة'),
                    ),
                    const Divider(height: 20),
                  ],
                  if (canExportInvoice && !editMode)
                    Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Text(
                        'اضغط على الفاتورة لحفظها صورة أو PDF',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                      ),
                    ),
                  GestureDetector(
                    onTap: (!canExportInvoice || editMode || exporting)
                        ? null
                        : () => _showInvoiceExportOptions(
                              ctx,
                              onImage: () => runExport(
                                setLocal,
                                () => InvoiceExporter.exportImage(
                                  invoiceKey,
                                  meterNumber: meter.meterNumber,
                                  periodKey: monthLabel,
                                ),
                              ),
                              onPdf: () => runExport(
                                setLocal,
                                () => InvoiceExporter.exportPdf(
                                  invoiceKey,
                                  meterNumber: meter.meterNumber,
                                  periodKey: monthLabel,
                                ),
                              ),
                            ),
                    child: RepaintBoundary(
                    key: invoiceKey,
                    child: Container(
                      color: Colors.white,
                      child: OfficialWaterInvoiceSheet(
                        meter: meter,
                        monthLabel: monthLabel,
                        unitPrice: _store.defaultUnitPrice,
                        singlePageCompact: true,
                        phones: _store.invoicePhonesFor(monthLabel),
                        debtAlertText: _store.debtAlertText,
                        debtAlertThreshold:
                            _store.debtAlertEnabled ? _store.debtAlertThreshold : 0,
                      ),
                    ),
                  ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (_session != null &&
                _session!.role != UserRoleType.client &&
                !editMode)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: meter.hasAlert(monthLabel)
                      ? DawadiyaColors.muted
                      : const Color(0xFFC62828),
                ),
                onPressed: () async {
                  final on = !meter.hasAlert(monthLabel);
                  final actor = _actorLabel(_session!);
                  meter.setAlert(monthLabel, on, actor);
                  _addLog(
                    category: 'general',
                    monthKey: monthLabel,
                    title: on
                        ? 'إضافة تنبيه سداد — $actor'
                        : 'إزالة تنبيه سداد — $actor',
                    details:
                        '${on ? 'تمت إضافة' : 'تمت إزالة'} تنبيه السداد على فاتورة $monthLabel '
                        'للعميل ${meter.clientName} (عداد ${meter.meterNumber}).',
                    actor: actor,
                  );
                  await _saveStore();
                  setLocal(() {});
                  _showSnack(on
                      ? 'تمت إضافة التنبيه، وسيظهر في الفاتورة ويصل العميل إشعار.'
                      : 'تمت إزالة التنبيه من الفاتورة.');
                },
                icon: Icon(meter.hasAlert(monthLabel)
                    ? Icons.notifications_off_outlined
                    : Icons.notification_important_outlined),
                label: Text(meter.hasAlert(monthLabel)
                    ? 'إزالة التنبيه'
                    : 'إضافة تنبيه'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showInvoiceExportOptions(
    BuildContext ctx, {
    required VoidCallback onImage,
    required VoidCallback onPdf,
  }) async {
    final choice = await showModalBottomSheet<String>(
      context: ctx,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('حفظ الفاتورة',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('حفظ كصورة'),
              onTap: () => Navigator.pop(sheetCtx, 'image'),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('حفظ كملف PDF'),
              onTap: () => Navigator.pop(sheetCtx, 'pdf'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'image') onImage();
    if (choice == 'pdf') onPdf();
  }

  Future<void> _archiveMeter(
    SessionInfo session,
    MeterRecord meter,
    String activeMonth,
  ) async {
    if (_needsNet('الأرشفة')) return;
    // المسؤول والمالك يأرشفون مباشرة؛ الحذف النهائي للمالك بس
    if (session.role != UserRoleType.admin) {
      _showSnack('أرشفة العدادات متاحة للمسؤول فقط.', isError: true);
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد أرشفة العداد'),
        content: Text(
          'سيتم نقل العداد رقم ${meter.meterNumber} الخاص بالعميل (${meter.clientName}) إلى الأرشيف مع الحفاظ الكامل على فواتيره وحساباته وسجلاته دون حذف.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('أرشفة العداد'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final nowStamp = formatFullTimestamp(DateTime.now());
    meter.isArchived = true;
    meter.archivedAt = nowStamp;
    meter.archivedBy = _actorLabel(session);
    _sync?.send('archive_meter', {'meterId': meter.id}, meterId: meter.id);

    _addLog(
      category: 'meter_archive',
      monthKey: activeMonth,
      title: 'أرشفة عداد — ${_actorLabel(session)}',
      details:
          'تم أرشفة العداد رقم ${meter.meterNumber} للعميل: ${meter.clientName} (اسم المستخدم: ${meter.meterUsername}) بواسطة ${_actorLabel(session)} دون حذف حساباته أو فواتيره.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    _showSnack('تم نقل العداد إلى الأرشيف وتوثيق العملية في سجل الرقابة.');
  }

  Future<void> _restoreArchivedMeter(
    SessionInfo session,
    MeterRecord meter,
  ) async {
    if (_needsNet('الاسترجاع من الأرشيف')) return;
    if (session.role != UserRoleType.admin) return;
    meter.isArchived = false;
    meter.archivedAt = '';
    meter.archivedBy = '';
    _sync?.send('restore_meter', {'meterId': meter.id}, meterId: meter.id);
    final targetMonth = meter.billedMonths.isNotEmpty
        ? meter.billedMonths.last
        : 'ديسمبر 2026';

    _addLog(
      category: 'meter_archive',
      monthKey: targetMonth,
      title: 'استعادة عداد من الأرشيف — ${_actorLabel(session)}',
      details:
          'تمت استعادة العداد رقم ${meter.meterNumber} للعميل: ${meter.clientName} إلى العدادات النشطة بواسطة ${_actorLabel(session)}.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    _showSnack('تمت استعادة العداد من الأرشيف بنجاح.');
  }
}
