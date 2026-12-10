// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _OwnerToolsPart on _DawadiyaControllerScreenState {
  Future<void> _editInvoiceStart() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('ترقيم الفواتير يحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    final ctrl = TextEditingController(text: '${_store.nextInvoiceNumber}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('ترقيم الفواتير'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('كل فاتورة تنصدر تاخذ الرقم اللي بعد آخر فاتورة، لكل المشروع. '
                'حط الرقم اللي تبي تبدأ منه (مثلاً يكمّل دفتركم الحالي).'),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                  labelText: 'رقم الفاتورة الجاية', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final err = await sync.sendNow(
        'set_invoice_start', {'start': int.tryParse(ctrl.text.trim()) ?? 0});
    if (err != null) {
      _showSnack(err, isError: true);
      return;
    }
    await sync.pull();
    if (mounted) setState(() {});
    _showSnack('تم ✅ الفاتورة الجاية رقمها ${ctrl.text.trim()}.');
  }

  Future<void> _exportExcel() async {
    try {
      final bytes = ProjectExcelExport.build(_store);
      if (bytes.isEmpty) throw StateError('empty');
      final dir = await getTemporaryDirectory();
      final now = DateTime.now();
      final name = 'حسابات-الداودية-${now.year}-${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}.xlsx';
      final f = File('${dir.path}/$name');
      await f.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([
        XFile(f.path,
            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            name: name)
      ]);
    } catch (e) {
      _showSnack('تعذّر التصدير: $e', isError: true);
    }
  }

  // ======================================================== المساعد الذكي

  Future<void> _openAssistant() async {
    final sync = _sync;
    final s = _session;
    if (sync == null || !sync.loggedIn || s == null) {
      _showSnack('المساعد يحتاج اتصال بالسيرفر.', isError: true);
      return;
    }
    final st = await sync.api.assistantStatus();
    if (!mounted) return;
    if (st.isNetworkError) {
      _showSnack('ما فيه اتصال بالسيرفر، جرّب بعد شوي.', isError: true);
      return;
    }
    if (st.body['enabled'] != true) {
      _showSnack('المساعد الذكي غير مفعّل للحين.', isError: true);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AssistantScreen(
        api: sync.api,
        isClient: s.role == UserRoleType.client,
      ),
    ));
  }

  // ======================================================== حذف (المالك)

  /// تأكيد بكلمة مرور المالك وكلمة/رقم يكتبه بيده
  Future<String?> _ownerConfirm({
    required String title,
    required String message,
    required String typeLabel,
    required String mustType,
    required String button,
  }) async {
    final typeCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String? err;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          icon: const Icon(Icons.warning_amber, color: DawadiyaColors.danger, size: 38),
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, style: const TextStyle(fontSize: 13.5)),
                const SizedBox(height: 12),
                TextField(
                  controller: typeCtrl,
                  decoration: InputDecoration(
                      labelText: typeLabel, border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'كلمة مرور المالك', border: OutlineInputBorder()),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
              onPressed: () {
                if (typeCtrl.text.trim() != mustType) {
                  setD(() => err = 'اكتب «$mustType» بالضبط.');
                  return;
                }
                if (!PasswordSecurityUtil.verifyPassword(passCtrl.text, _store.adminPassword)) {
                  setD(() => err = 'كلمة مرور المالك غير صحيحة.');
                  return;
                }
                Navigator.pop(ctx, passCtrl.text);
              },
              child: Text(button),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteMeterForever(MeterRecord m) async {
    if (!(_session?.isOwner ?? false)) return;
    final pass = await _ownerConfirm(
      title: 'حذف العداد نهائياً',
      message:
          'بيُحذف عداد ${m.meterNumber} (${m.clientName}) بكل فواتيره ومدفوعاته، وتنشال فلوسه من حسابات المشروع. '
          'تنحفظ نسخة منه في سجل العمليات.',
      typeLabel: 'اكتب رقم العداد للتأكيد',
      mustType: m.meterNumber.trim(),
      button: 'حذف نهائي',
    );
    if (pass == null) return;
    final sync = _sync;
    if (sync != null && sync.loggedIn) {
      final err = await sync.sendNow('delete_meter',
          {'meterId': m.id, 'meterNumber': m.meterNumber.trim(), 'password': pass});
      if (err != null) {
        _showSnack(err, isError: true);
        return;
      }
      await sync.pull(full: true);
    } else {
      _store.meters.removeWhere((x) => x.id == m.id);
    }
    _addLog(
      category: 'meter_archive',
      monthKey: _currentMonthLabel,
      title: 'حذف عداد نهائياً — المالك',
      details: 'حذف المالك عداد ${m.meterNumber} (${m.clientName}) نهائياً.',
      actor: 'المالك',
    );
    await _saveStore(persistOnly: true);
    if (mounted) setState(() {});
    _showSnack('انحذف العداد ${m.meterNumber} نهائياً.');
  }

  Future<void> _wipeTestData() async {
    if (!_isOwnerSession) return;
    final pass = await _ownerConfirm(
      title: 'مسح بيانات التجربة',
      message:
          'بتنحذف كل العدادات وفواتيرها ومدفوعاتها، ومصروفات الصيانة، والتنبيهات، وطلبات الشحن. '
          'تبقى الحسابات (المالك والمسؤولين والموظفين) وإعدادات المشروع. ما يتراجع.',
      typeLabel: 'اكتب كلمة «مسح» للتأكيد',
      mustType: 'مسح',
      button: 'مسح الكل',
    );
    if (pass == null) return;
    final sync = _sync;
    if (sync != null && sync.loggedIn) {
      final err = await sync.sendNow('wipe_test_data', {'confirm': 'مسح', 'password': pass});
      if (err != null) {
        _showSnack(err, isError: true);
        return;
      }
      await sync.pull(full: true);
    } else {
      _store.meters.clear();
      _store.maintenanceExpenses.clear();
      _store.depositSubmissions.clear();
    }
    _clearTestLogs();
    _addLog(
      category: 'general',
      monthKey: _currentMonthLabel,
      title: 'مسح بيانات التجربة — المالك',
      details: 'مسح المالك العدادات والمصروفات والتنبيهات.',
      actor: 'المالك',
    );
    await _saveStore(persistOnly: true);
    if (mounted) setState(() {});
    _showSnack('تم مسح بيانات التجربة ✅');
  }

  // ======================================================== تنبيه العملاء
}
