// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// أدوات المالك: تصدير Excel، المساعد، الحذف النهائي، البيانات التجريبية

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
      final now = DateTime.now();
      final name = 'حسابات-الداودية-${now.year}-${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}.xlsx';
      if (kIsWeb) {
        downloadInBrowser(Uint8List.fromList(bytes), name,
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
        return;
      }
      if (isWindowsDesktop) {
        final saved = await saveFileWithDialog(Uint8List.fromList(bytes), name, title: 'حفظ ملف الإكسل');
        if (saved != null) _showSnack('انحفظ الملف ✅\n$saved');
        return;
      }
      final dir = await getTemporaryDirectory();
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
    if (_needsNet('المساعد الذكي')) return;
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
    final role = switch (s.role) {
      UserRoleType.client => AssistantRole.client,
      UserRoleType.staff => AssistantRole.staff,
      _ => s.isOwner ? AssistantRole.owner : AssistantRole.admin,
    };
    // صورة المسؤول من ملفه (محفوظة في الجوال)، وغيره أول حرف من اسمه
    ImageProvider? avatar;
    if (role == AssistantRole.owner || role == AssistantRole.admin) {
      final path = _store.adminAvatarPath;
      if (fileExists(path)) avatar = FileImage(File(path));
    }
    final rem = st.body['remaining'];
    final lim = st.body['limit'];
    final hist = st.body['history'];
    // المالك: اسمه من «ملف المسؤول» بدل كلمة «المالك»
    final ownerName = _store.adminDisplayName.trim();
    final name = role == AssistantRole.owner && ownerName.isNotEmpty && ownerName != 'المالك'
        ? ownerName
        : s.displayName;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AssistantScreen(
        api: sync.api,
        role: role,
        userName: name,
        avatar: avatar,
        remaining: rem is num ? rem.toInt() : null,
        limit: lim is num ? lim.toInt() : null,
        unlimited: st.body['unlimited'] == true,
        history: hist is List
            ? [for (final h in hist) if (h is Map) Map<String, dynamic>.from(h)]
            : const [],
      ),
    ));
  }

  // ======================================================== حذف (المالك)

  /// تأكيد بكلمة مرور المالك وكلمة/رقم يكتبه بيده
  // رمز التحقق اللي انكتب في آخر تأكيد للمالك (ينرسل مع العملية للسيرفر)
  static String _ownerConfirmPin = '';

  Future<String?> _ownerConfirm({
    required String title,
    required String message,
    required String typeLabel,
    required String mustType,
    required String button,
    Widget? extra,
  }) async {
    final typeCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    _ownerConfirmPin = '';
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
                if (extra != null) ...[extra, const SizedBox(height: 8)],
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
                // العمليات الخطيرة تحتاج رمز التحقق حتى من الجوال الموثّق
                const SizedBox(height: 8),
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  maxLength: 6,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رمز التحقق (PIN)',
                      counterText: '',
                      prefixIcon: Icon(Icons.phonelink_lock),
                      border: OutlineInputBorder()),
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
                _ownerConfirmPin = pinCtrl.text.trim();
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
          {'meterId': m.id, 'meterNumber': m.meterNumber.trim(), 'password': pass, 'pin': _ownerConfirmPin});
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

  /// بيانات تجريبية: السيرفر يولّد عدادات وسنة كاملة، وهنا نتابع التقدم والتقرير
  Future<void> _openDemoSeed() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('يحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    var st = await sync.api.demoStatus();
    if (!mounted) return;
    final running = st.ok && st.body['running'] == true;
    if (!running) {
      final countCtrl = TextEditingController(text: '200');
      final pass = await _ownerConfirm(
        title: 'بيانات تجريبية',
        message: 'السيرفر بيضيف عدادات تجريبية (أرقامها من 90001) مع 12 شهر قراءات وفواتير، '
            'وعملاء ملتزمين ومتأخرين 3 شهور وأكثر، وسداد جزئي وزائد، ومحافظ، وصيانة. '
            'ياخذ عدة دقائق. وتمسحها كلها بعدين بـ«مسح بيانات التجربة».',
        typeLabel: 'اكتب كلمة «تجربة» للتأكيد',
        mustType: 'تجربة',
        button: 'ابدأ',
        extra: TextField(
          controller: countCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
              labelText: 'عدد العدادات (حتى 500)', border: OutlineInputBorder()),
        ),
      );
      if (pass == null) return;
      final r = await sync.api.demoSeed(int.tryParse(countCtrl.text.trim()) ?? 200, pass,
          pin: _ownerConfirmPin);
      if (!r.ok) {
        _showSnack(r.isNetworkError ? 'ما فيه اتصال بالسيرفر.' : r.error, isError: true);
        return;
      }
      _addLog(
        category: 'general',
        monthKey: _currentMonthLabel,
        title: 'بيانات تجريبية — المالك',
        details: 'بدأ المالك توليد ${r.body['count']} عداد تجريبي.',
        actor: 'المالك',
      );
    }
    if (!mounted) return;
    Timer? t;
    var data = st.ok ? st.body : <String, dynamic>{};
    await _pushThemedPage('بيانات تجريبية', 'التوليد يصير في السيرفر', (setLocal) {
      t ??= Timer.periodic(const Duration(seconds: 3), (_) async {
        final r = await sync.api.demoStatus();
        if (r.ok) {
          data = r.body;
          try {
            setLocal(() {});
          } catch (_) {}
          if (data['running'] != true) {
            t?.cancel();
            sync.pull(full: true);
          }
        }
      });
      final total = (data['total'] as num?)?.toInt() ?? 0;
      final done = (data['done'] as num?)?.toInt() ?? 0;
      final rep = data['report'] is Map ? Map<String, dynamic>.from(data['report'] as Map) : null;
      final problems = (rep?['problems'] as List?) ?? const [];
      Widget row(String k, Object? v) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Expanded(child: Text(k, style: TextStyle(color: DawadiyaColors.text))),
              Text('$v', style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
            ]),
          );
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${data['stage'] ?? '...'}',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: DawadiyaColors.text)),
                const SizedBox(height: 10),
                LinearProgressIndicator(value: total == 0 ? null : done / total, minHeight: 8),
                const SizedBox(height: 6),
                Text(total == 0 ? '' : '$done من $total فاتورة • ${data['requests'] ?? 0} عملية',
                    style: const TextStyle(fontSize: 12.5)),
                if (data['error'] != null)
                  Text('توقف: ${data['error']}', style: const TextStyle(color: DawadiyaColors.danger)),
              ],
            ),
          ),
          if (rep != null)
            GlassCard(
              accent: problems.isEmpty ? DawadiyaColors.success : DawadiyaColors.danger,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(problems.isEmpty ? 'كل الحسابات مضبوطة بالهللة ✅' : 'فيه ملاحظات ⚠️',
                      style: TextStyle(fontWeight: FontWeight.w900, color: DawadiyaColors.text)),
                  const Divider(),
                  row('العدادات', rep['meters']),
                  row('الفواتير', rep['invoices']),
                  row('أرقام الفواتير', '${rep['invoiceFrom']} ← ${rep['invoiceTo']}'),
                  row('متأخرين 3 شهور وأكثر', rep['late3']),
                  row('شحنوا محافظهم', rep['walletClients']),
                  row('المسدد', '${rep['collected']} ر.ي'),
                  row('في المحافظ', '${rep['wallets']} ر.ي'),
                  row('المتبقي على العملاء', '${rep['unpaid']} ر.ي'),
                  row('الصيانة', '${rep['expenses']} ر.ي'),
                  row('المدة', '${rep['seconds']} ثانية'),
                  for (final p in problems)
                    Text('• $p', style: const TextStyle(color: DawadiyaColors.danger, fontSize: 12.5)),
                ],
              ),
            ),
        ],
      );
    });
    t?.cancel();
  }

  Future<void> _wipeTestData() async {
    if (!_isOwnerSession) return;
    final pass = await _ownerConfirm(
      title: 'مسح بيانات التجربة',
      message:
          'بتنحذف كل العدادات وفواتيرها ومدفوعاتها، ومصروفات الصيانة، والتنبيهات، وطلبات الشحن، '
          'ومبالغ المحصّلين، والبلاغات، و«سجل الرقابة» كامل (يبدأ من جديد). '
          'تبقى الحسابات (المالك والمسؤولين والموظفين) وإعدادات المشروع.\n\n'
          'قبل المسح تنحفظ نسخة احتياطية تلقائياً (لو طلب منك تنتظر، جرّب بعد دقيقتين).',
      typeLabel: 'اكتب كلمة «مسح» للتأكيد',
      mustType: 'مسح',
      button: 'مسح الكل',
    );
    if (pass == null) return;
    final sync = _sync;
    if (sync != null && sync.loggedIn) {
      final err = await sync.sendNow(
          'wipe_test_data', {'confirm': 'مسح', 'password': pass, 'pin': _ownerConfirmPin});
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
      details: 'مسح المالك العدادات والمصروفات والتنبيهات، وصفّر سجل الرقابة.',
      actor: 'المالك',
    );
    await _saveStore(persistOnly: true);
    if (mounted) setState(() {});
    _showSnack('تم مسح بيانات التجربة ✅');
  }

  // ======================================================== تنبيه العملاء
}
