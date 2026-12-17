// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// استيراد العدادات من Excel والإضافة السريعة

extension _ImportQuickAddPart on _DawadiyaControllerScreenState {
  // ---------------- استيراد Excel ----------------
  Future<void> _openExcelImportPage() {
    return _pushThemedPage('استيراد العدادات', 'من ملف Excel', (setLocal) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Text(
              '1) نزّل النموذج وعبّئه (سطر لكل عميل).\n'
              '2) اختر الملف، وسيُفحص قبل الإضافة.\n'
              'الأعمدة: ${kImportColumns.join('، ')}.',
              style: TextStyle(color: DawadiyaColors.text, height: 1.6),
            ),
          ),
          SettingsTile(
            icon: Icons.download,
            title: 'تنزيل نموذج Excel',
            subtitle: 'ملف جاهز بالأعمدة ومثال',
            onTap: () async {
              try {
                await InvoiceExporter.shareBytes(
                  Uint8List.fromList(buildImportTemplate()),
                  fileName: 'dawadiya_meters_template.xlsx',
                  mimeType:
                      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                );
              } catch (e) {
                _showSnack('تعذر إنشاء النموذج: $e', isError: true);
              }
            },
          ),
          SettingsTile(
            icon: Icons.upload_file,
            title: 'اختيار الملف واستيراده',
            subtitle: 'ملف .xlsx',
            onTap: () async {
              await _runExcelImport();
              setLocal(() {});
            },
          ),
        ],
      );
    });
  }

  Future<void> _runExcelImport() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    final bytes = picked?.files.single.bytes;
    if (bytes == null) return;
    final ImportResult result;
    try {
      result = parseMeterImport(
          bytes, _store.meters.map((m) => m.meterNumber.trim()).toSet());
    } catch (e) {
      _showSnack('تعذر قراءة الملف: $e', isError: true);
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('نتيجة فحص الملف'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('✅ ${result.ready.length} عداد جاهز للإضافة',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(
                    'الرصيد السابق الإجمالي: ${result.ready.fold<double>(0, (a, r) => a + r.openingBalance).toStringAsFixed(2)} ر.ي'),
                if (result.problems.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('⚠️ ${result.problems.length} سطر فيه مشكلة (لن يُضاف):',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: DawadiyaColors.danger)),
                  for (final p in result.problems.take(50))
                    Text('• $p', style: const TextStyle(fontSize: 12.5)),
                  if (result.problems.length > 50)
                    Text('… و${result.problems.length - 50} أخرى'),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: result.ready.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: Text('إضافة ${result.ready.length} عداد')),
        ],
      ),
    );
    if (ok != true) return;
    // العملاء اللي ما لهم كلمة في الملف: الكلمة المؤقتة 1111، ويغيّرونها أول دخول
    final defaultHash = PasswordSecurityUtil.hashPassword(kDefaultClientTempPassword);
    for (final r in result.ready) {
      final imported = _newImportedMeter(
        defaultPasswordHash: defaultHash,
        name: r.clientName,
        meterNumber: r.meterNumber,
        accountNumber: r.accountNumber,
        zone: r.zone,
        square: r.square,
        phone: r.phone,
        lastReading: r.lastReading,
        openingBalance: r.openingBalance,
        password: r.password,
      );
      _store.meters.add(imported);
      _sync?.sendNewMeter(imported);
    }
    _addLog(
      category: 'meter_add',
      monthKey: _currentMonthLabel,
      title: 'استيراد عدادات من Excel — ${_actorLabel(_session!)}',
      details: 'تم استيراد ${result.ready.length} عداد'
          '${result.problems.isEmpty ? '' : ' وتجاهل ${result.problems.length} سطر فيه مشكلة'}.',
      actor: _actorLabel(_session!),
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم استيراد ${result.ready.length} عداد.');
  }

  /// كلمة المرور المؤقتة: 4 أحرف على الأقل، وما تكون من الكلمات المعروفة
  String? _tempPasswordError(String p) {
    // فاضي = الكلمة المؤقتة الافتراضية 1111 (العميل يغيّرها أول دخول)
    if (p.isEmpty || p == kDefaultClientTempPassword) return null;
    if (p.length < 4) return 'اكتب كلمة مرور مؤقتة للعميل (4 أحرف أو أرقام على الأقل).';
    if (DawadiyaStore.knownDefaultPasswords.contains(p)) {
      return 'كلمة المرور $p سهلة ومعروفة، اختر غيرها.';
    }
    return null;
  }

  Future<String?> _askTempPassword(String message) async {
    final ctrl = TextEditingController();
    String? err;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('كلمة مرور مؤقتة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, style: const TextStyle(fontSize: 13.5)),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: InputDecoration(
                    labelText: 'كلمة المرور المؤقتة',
                    errorText: err,
                    border: const OutlineInputBorder()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final e = _tempPasswordError(ctrl.text.trim());
                if (e != null) {
                  setLocal(() => err = e);
                  return;
                }
                Navigator.pop(ctx, ctrl.text.trim());
              },
              child: const Text('متابعة'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- الإضافة السريعة ----------------
  Future<void> _openQuickAddPage(SessionInfo session) {
    final zoneCtrl = TextEditingController();
    final squareCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final meterCtrl = TextEditingController();
    final readingCtrl = TextEditingController();
    final balanceCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final tempPassCtrl = TextEditingController();
    final nameFocus = FocusNode();
    int added = 0;
    String tempHash = '';
    String tempHashFor = '';
    return _pushThemedPage('إضافة سريعة', 'إدخال متتابع للعدادات', (setLocal) {
      Future<void> save() async {
        final name = nameCtrl.text.trim();
        final num = meterCtrl.text.trim();
        if (name.isEmpty || num.isEmpty) {
          _showSnack('الاسم ورقم العداد مطلوبان.', isError: true);
          return;
        }
        if (_store.meters.any((m) => m.meterNumber.trim() == num)) {
          _showSnack('رقم العداد $num موجود مسبقاً.', isError: true);
          return;
        }
        final reading = double.tryParse(readingCtrl.text.trim().isEmpty
            ? '0'
            : readingCtrl.text.trim());
        final balance = double.tryParse(balanceCtrl.text.trim().isEmpty
            ? '0'
            : balanceCtrl.text.trim());
        if (reading == null || reading < 0 || balance == null || balance < 0) {
          _showSnack('القراءة والرصيد يجب أن تكون أرقاماً صحيحة.', isError: true);
          return;
        }
        final typed = tempPassCtrl.text.trim();
        final temp = typed.isEmpty ? kDefaultClientTempPassword : typed;
        final tempErr = _tempPasswordError(temp);
        if (tempErr != null) {
          _showSnack(tempErr, isError: true);
          return;
        }
        if (tempHashFor != temp) {
          tempHash = PasswordSecurityUtil.hashPassword(temp);
          tempHashFor = temp;
        }
        final quick = _newImportedMeter(
          defaultPasswordHash: tempHash,
          name: name,
          meterNumber: num,
          accountNumber: num,
          zone: zoneCtrl.text.trim(),
          square: squareCtrl.text.trim(),
          phone: phoneCtrl.text.trim(),
          lastReading: reading,
          openingBalance: balance,
        );
        _store.meters.add(quick);
        _sync?.sendNewMeter(quick);
        _addLog(
          category: 'meter_add',
          monthKey: _currentMonthLabel,
          title: 'إضافة سريعة — ${_actorLabel(session)}',
          details:
              'العميل $name (عداد $num) | ${zoneCtrl.text.trim()} • ${squareCtrl.text.trim()} | '
              'آخر قراءة $reading | رصيد سابق ${balance.toStringAsFixed(2)}.',
          actor: _actorLabel(session),
        );
        await _saveStore(persistOnly: true);
        added++;
        for (final c in [nameCtrl, meterCtrl, readingCtrl, balanceCtrl, phoneCtrl]) {
          c.clear();
        }
        setLocal(() {});
        if (mounted) setState(() {});
        nameFocus.requestFocus();
        _showSnack('تمت إضافة $name ✓');
      }

      InputDecoration deco(String l) => InputDecoration(
          labelText: l, isDense: true, border: const OutlineInputBorder());
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('المكان (يبقى محفوظاً للعملاء التاليين)',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: zoneCtrl,
                        decoration: deco('المنطقة').copyWith(
                          suffixIcon: _suggestionsButton(
                              zoneCtrl, _knownZones(), () => setLocal(() {})),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: squareCtrl,
                        decoration: deco('المربع').copyWith(
                          suffixIcon: _suggestionsButton(squareCtrl,
                              _knownSquares(zoneCtrl.text), () => setLocal(() {})),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: tempPassCtrl,
                  decoration: deco('كلمة مرور مؤقتة للعملاء').copyWith(
                      helperText: 'كل عميل يغيّرها أول دخول'),
                ),
              ],
            ),
          ),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                    controller: nameCtrl,
                    focusNode: nameFocus,
                    autofocus: true,
                    textInputAction: TextInputAction.next,
                    decoration: deco('اسم العميل')),
                const SizedBox(height: 8),
                TextField(
                    controller: meterCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textInputAction: TextInputAction.next,
                    decoration: deco('رقم العداد')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                          controller: readingCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          textInputAction: TextInputAction.next,
                          decoration: deco('آخر قراءة')),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                          controller: balanceCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          textInputAction: TextInputAction.next,
                          decoration: deco('المتأخرات')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onSubmitted: (_) => save(),
                    decoration: deco('الجوال (اختياري)')),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: save,
                  icon: const Icon(Icons.save),
                  label: const Text('حفظ والتالي'),
                ),
                if (added > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('تمت إضافة $added عداد في هذه الجلسة',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: DawadiyaColors.muted)),
                  ),
              ],
            ),
          ),
        ],
      );
    });
  }

  Future<String?> _askBackupPassword(String title, String hint) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(hint, style: TextStyle(fontSize: 13, color: DawadiyaColors.muted)),
            const SizedBox(height: 8),
            TextField(
              controller: ctrl,
              obscureText: true,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('متابعة')),
        ],
      ),
    );
    if (ok != true) return null;
    if (ctrl.text.trim().length < 4) {
      _showSnack('كلمة الحماية 4 أحرف على الأقل.', isError: true);
      return null;
    }
    return ctrl.text.trim();
  }

  int get _pendingApprovals =>
      _store.approvalRequests.where((r) => r['status'] == 'pending').length;
}
