// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// إعدادات المشروع: السعر، حد الإنذار، الجوالات، الحسابات، رابط التحميل
extension _ProjectSettingsPart on _DawadiyaControllerScreenState {
  /// أدوات التجربة: إضافة بيانات تجريبية ومسحها (للمالك)
  Future<void> _openTestTools() {
    return _pushThemedPage('أدوات التجربة', 'قبل التشغيل الحقيقي', (setLocal) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          SettingsTile(
            icon: Icons.science_outlined,
            title: 'بيانات تجريبية',
            subtitle: 'يضيف عدادات وسنة كاملة للتجربة',
            onTap: _openDemoSeed,
          ),
          SettingsTile(
            icon: Icons.delete_sweep,
            title: 'مسح بيانات التجربة',
            subtitle: 'يحذف العدادات والمصروفات والتنبيهات، والحسابات تبقى',
            onTap: _wipeTestData,
          ),
        ],
      );
    });
  }

  // ---------------- إعدادات المشروع ----------------
  Future<void> _openProjectSettingsPage() {
    return _pushThemedPage('إعدادات المشروع', 'السعر وحسابات الدفع', (setLocal) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          SettingsTile(
            icon: Icons.water_drop,
            title: 'سعر الوحدة',
            subtitle: 'الحالي: ${_store.defaultUnitPrice.toStringAsFixed(2)} ر.ي للمتر المكعب',
            onTap: () async {
              await _editUnitPrice();
              setLocal(() {});
            },
          ),
          // ترقيم الفواتير جنب السعر (كلها إعدادات الفوترة). للمالك بس.
          if (_isOwnerSession)
            SettingsTile(
              icon: Icons.confirmation_number_outlined,
              title: 'ترقيم الفواتير',
              subtitle: 'رقم الفاتورة الجاية: ${_store.nextInvoiceNumber}',
              onTap: () async {
                await _editInvoiceStart();
                setLocal(() {});
              },
            ),
          SettingsTile(
            icon: Icons.phone_in_talk,
            title: 'الأرقام الظاهرة بالفاتورة',
            subtitle: _store.currentInvoicePhones.isEmpty
                ? 'لا توجد أرقام — اضغط للإضافة'
                : _store.currentInvoicePhones.join(' - '),
            onTap: () async {
              await _editInvoicePhones();
              setLocal(() {});
            },
          ),
          SettingsTile(
            icon: Icons.notification_important_outlined,
            title: 'حد إنذار الفصل',
            subtitle: _store.debtAlertEnabled
                ? 'مفعّل — إذا المتأخرات ${_store.debtAlertThreshold.toStringAsFixed(0)} ر.ي فأكثر'
                : 'معطّل — اضغط للإعداد',
            onTap: () async {
              await _editDebtAlert();
              setLocal(() {});
            },
          ),
          SettingsTile(
            icon: Icons.upload_file,
            title: 'استيراد العدادات من Excel',
            subtitle: 'تنزيل النموذج، ثم استيراد كل العدادات دفعة واحدة',
            onTap: _openExcelImportPage,
          ),
          SettingsTile(
            icon: Icons.inventory_2_outlined,
            title: 'أرشيف العدادات ($_archivedCount)',
            subtitle: _isOwnerSession
                ? 'استعادة العدادات المؤرشفة أو حذفها نهائياً'
                : 'استعادة العدادات المؤرشفة',
            onTap: () async {
              await _openArchivedMetersPage();
              setLocal(() {});
            },
          ),
          SettingsTile(
            icon: Icons.account_balance,
            title: 'حسابات الدفع والتحويل',
            subtitle: 'الكريمي، جيب، وحساب آخر — تظهر للعميل عند الشحن والسداد',
            onTap: () async {
              await _editPaymentAccounts();
              setLocal(() {});
            },
          ),
        ],
      );
    });
  }

  Future<void> _editUnitPrice() async {
    final ctrl = TextEditingController(
        text: _store.defaultUnitPrice.toStringAsFixed(2));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('سعر الوحدة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'السعر (ر.ي) لكل متر مكعب',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text('يُطبق على القراءات الجديدة فقط؛ الفواتير الصادرة لا تتغير.',
                style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final parsed = double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
    if (parsed == null || parsed <= 0) {
      _showSnack('أدخل سعراً صحيحاً أكبر من صفر.', isError: true);
      return;
    }
    // المسؤول يغيّر السعر مباشرة ويُسجَّل في الرقابة ليراه المالك
    await _applyUnitPrice(parsed);
  }

  Future<void> _applyUnitPrice(double parsed) async {
    if (_needsNet('تغيير سعر الوحدة')) return;
    final old = _store.defaultUnitPrice;
    _store.defaultUnitPrice = parsed;
    _sync?.send('set_unit_price', {'price': parsed});
    for (final m in _store.meters) {
      m.tariffPerUnit = parsed;
    }
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'تعديل سعر الوحدة',
      details: 'سعر الوحدة: ${old.toStringAsFixed(2)} ← ${parsed.toStringAsFixed(2)} ر.ي (يُطبق تلقائياً على القراءات الجديدة وإضافة العدادات).',
      actor: _session != null ? _actorLabel(_session!) : 'المسؤول',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم حفظ سعر الوحدة: ${parsed.toStringAsFixed(2)} ر.ي — يُطبق تلقائياً على القراءات الجديدة.');
  }

  /// الأرقام الظاهرة بالفاتورة: التغيير يسري من الشهر القادم، والفواتير
  /// السابقة تبقى بأرقامها. أول إضافة تسري على كل الفواتير.
  /// إعداد تنبيه المديونية: نص + مبلغ. يظهر بالفاتورة تلقائياً متى وصل
  /// المستحق على العميل للمبلغ، ويختفي تلقائياً إذا سدّد ونزل عنه.
  Future<void> _editDebtAlert() async {
    final textCtrl = TextEditingController(text: _store.debtAlertText);
    final amountCtrl = TextEditingController(
        text: _store.debtAlertThreshold.toStringAsFixed(0));
    bool enabled = _store.debtAlertEnabled;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('حد إنذار الفصل'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: enabled,
                  onChanged: (v) => setD(() => enabled = v),
                  title: const Text('تفعيل إنذار الفصل'),
                ),
                TextField(
                  controller: textCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'نص الإنذار (يظهر في ملاحظات الفاتورة)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'يظهر إذا المتأخرات وصلت (ر.ي)',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                Text(
                    '«إنذار فصل الخدمة» يطلع في الفاتورة يوم صدورها إذا متأخرات العميل (من الفواتير السابقة) وصلت هذا المبلغ. يُحفظ مع الفاتورة، ويختفي منها إذا سدّد كل اللي عليه.',
                    style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final amount = double.tryParse(amountCtrl.text.trim()) ?? 0;
    if (enabled && (amount <= 0 || textCtrl.text.trim().isEmpty)) {
      _showSnack('اكتب نص الإنذار ومبلغاً أكبر من صفر.', isError: true);
      return;
    }
    _store.debtAlertEnabled = enabled;
    _store.debtAlertText = textCtrl.text.trim();
    if (amount > 0) _store.debtAlertThreshold = amount;
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'إعداد حد إنذار الفصل',
      details: enabled
          ? 'مفعّل عند ${_store.debtAlertThreshold.toStringAsFixed(0)} ر.ي: ${_store.debtAlertText}'
          : 'تم تعطيل إنذار الفصل.',
      actor: _session != null ? _actorLabel(_session!) : 'المسؤول',
    );
    await _saveStore();
    _showSnack('تم حفظ حد إنذار الفصل.');
  }

  Future<void> _editInvoicePhones() async {
    final current = _store.currentInvoicePhones;
    final ctrls = List.generate(
        3, (i) => TextEditingController(text: i < current.length ? current[i] : ''));
    final first = _store.invoicePhonesHistory.isEmpty;
    final now = DateTime.now();
    final nextRank = now.year * 12 + now.month; // الشهر القادم (0-based + 1)
    final nextLabel =
        '${kArabicMonthNames[nextRank % 12]} ${nextRank ~/ 12}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('الأرقام الظاهرة بالفاتورة'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < 3; i++) ...[
                TextField(
                  controller: ctrls[i],
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'رقم ${i + 1}${i == 0 ? '' : ' (اختياري)'}',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                first
                    ? 'ستظهر الأرقام في كل الفواتير.'
                    : 'الأرقام الجديدة تظهر في فواتير $nextLabel وما بعدها، والفواتير السابقة تبقى بأرقامها.',
                style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final phones =
        ctrls.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();
    if (phones.join(',') == current.join(',')) return;
    _store.invoicePhonesHistory.add({
      'phones': phones,
      'fromRank': first ? 0 : nextRank,
      'by': 'المسؤول',
      'date': formatFullTimestamp(DateTime.now()),
    });
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'تغيير أرقام الفاتورة — المسؤول',
      details: 'الأرقام: ${current.isEmpty ? '(لا شيء)' : current.join(' - ')} ← '
          '${phones.isEmpty ? '(لا شيء)' : phones.join(' - ')}'
          '${first ? ' (لكل الفواتير)' : ' — تسري من $nextLabel'}.',
      actor: 'المسؤول',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack(first
        ? 'تم حفظ الأرقام وتظهر في الفواتير.'
        : 'تم الحفظ. الأرقام الجديدة تظهر من فواتير $nextLabel.');
  }

  Future<void> _editPaymentAccounts() async {
    if (!(_session?.isOwner ?? false)) {
      _showSnack('حسابات الدفع يعدّلها المالك بس (حماية لفلوس العملاء).', isError: true);
      return;
    }
    if (_needsNet('تعديل حسابات الدفع')) return;
    final kuraimi = TextEditingController(text: _store.kuraimiAccount);
    final jaib = TextEditingController(text: _store.jaibWalletAccount);
    final other = TextEditingController(text: _store.customPaymentAccount);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حسابات الدفع والتحويل'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: kuraimi,
                decoration: const InputDecoration(
                    labelText: 'حساب بنك الكريمي', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: jaib,
                decoration: const InputDecoration(
                    labelText: 'حساب محفظة جيب', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: other,
                decoration: const InputDecoration(
                    labelText: 'حساب آخر (تحويل بنكي)', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    _store.kuraimiAccount = kuraimi.text.trim();
    _store.jaibWalletAccount = jaib.text.trim();
    _store.customPaymentAccount = other.text.trim();
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'تحديث حسابات الدفع والتحويل — المسؤول',
      details: 'تم تحديث حسابات الدفع التي تظهر للعملاء.',
      actor: 'المسؤول',
    );
    await _saveStore();
    _showSnack('تم حفظ حسابات الدفع.');
  }

  /// رابط صفحة التحميل + QR: العميل يمسحه وينزل التطبيق
  Future<void> _openDownloadLink() async {
    const link = '$kDefaultServerUrl/download';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تحميل التطبيق'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(10),
              child: QrImageView(data: link, size: 220, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 10),
            const SelectableText(link, textDirection: TextDirection.ltr),
            const SizedBox(height: 6),
            Text('يمسحه العميل بكاميرا جواله، أو ترسل له الرابط واتساب.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: DawadiyaColors.muted)),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(const ClipboardData(text: link));
              if (ctx.mounted) Navigator.pop(ctx);
              _showSnack('نسخت الرابط ✅');
            },
            icon: const Icon(Icons.copy),
            label: const Text('نسخ الرابط'),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تم')),
        ],
      ),
    );
  }
}
