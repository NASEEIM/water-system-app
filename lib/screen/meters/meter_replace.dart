// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// تبديل عداد العميل
extension _MeterReplacePart on _DawadiyaControllerScreenState {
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
}
