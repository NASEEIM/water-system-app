// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _AdminSettingsPart on _DawadiyaControllerScreenState {
  // ---------------- واجهة المسؤول بنفس الهوية ----------------
  Widget _buildAdminShell(SessionInfo s) {
    const items = [
      DawadiyaNavItem(Icons.format_list_bulleted_rounded, 'العدادات'),
      DawadiyaNavItem(Icons.analytics, 'الإيرادات'),
      DawadiyaNavItem(Icons.history, 'الرقابة'),
      DawadiyaNavItem(Icons.settings, 'الإعدادات'),
    ];
    final idx = _navIndex.clamp(0, items.length - 1);
    final pending = _store.depositSubmissions
        .where((d) => d.status == 'قيد المراجعة')
        .length;
    const titles = ['العدادات والسداد', 'الإيرادات والأرشيف', 'سجل الرقابة', 'الإعدادات'];
    Widget content;
    switch (idx) {
      case 1:
        content = _buildRevenueArchiveTab(s);
        break;
      case 2:
        content = _buildAuditTab();
        break;
      case 3:
        content = _isOfflineSession
            ? _offlineBlockedPage('الإعدادات والحسابات')
            : _buildAdminSettingsPage(s, pending);
        break;
      default:
        content = _buildMetersAndPaymentsTab(s);
    }
    final Widget body = Column(
      children: [
        DawadiyaHeader(
          title: titles[idx],
          subtitle: _focusedMeter != null
              ? 'عداد ${_focusedMeter!.meterNumber} — ${_focusedMeter!.clientName}'
              : (s.isOwner
                  ? 'المالك'
                  : (s.adminAccount?.name ?? s.displayName)),
          onBack: _focusedMeter != null
              ? () => setState(() => _focusedMeter = null)
              : null,
          trailing: pending > 0 && idx != 3
              ? Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: ActionChip(
                    avatar: const Icon(Icons.account_balance_wallet,
                        size: 18, color: Colors.white),
                    backgroundColor: DawadiyaColors.danger,
                    label: Text('$pending طلب شحن',
                        style: const TextStyle(color: Colors.white)),
                    onPressed: _openAdminWalletRequestsModal,
                  ),
                )
              : null,
        ),
        Expanded(
          child: idx == 3
              ? content
              : idx == 0
                  // العدادات: خلفية فاتحة كاملة والبطاقات طايرة عليها (بدون الحاوية)
                  ? Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            DawadiyaColors.tint(const Color(0xFFEFF6FF)),
                            DawadiyaColors.tint(const Color(0xFFE1EEFB)),
                          ],
                        ),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: content,
                    )
                  : Container(
                  margin: const EdgeInsets.fromLTRB(8, 0, 8, 92),
                  decoration: BoxDecoration(
                    color: DawadiyaColors.panel,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: content,
                ),
        ),
      ],
    );
    return _shellScaffold(
      body: body,
      items: items,
      index: idx,
      onTab: (i) => setState(() {
        _navIndex = i;
        _focusedMeter = null;
      }),
    );
  }

  Widget _backupReminderCard() {
    final last = _store.lastBackupAt;
    final days = last == null ? null : DateTime.now().difference(last).inDays;
    return GlassCard(
      color: DawadiyaColors.tint(const Color(0xFFFFF3E0)),
      child: Row(
        children: [
          const Icon(Icons.backup_outlined, color: DawadiyaColors.warning, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              days == null
                  ? 'لم تُؤخذ أي نسخة احتياطية بعد. خذ نسخة من: الخصوصية والأمان ← النسخ الاحتياطي.'
                  : 'آخر نسخة احتياطية قبل $days يوم. خذ نسخة جديدة من: الخصوصية والأمان ← النسخ الاحتياطي.',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: DawadiyaColors.text),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdminSettingsPage(SessionInfo s, int pending) {
    final hasAvatar = _store.adminAvatarPath.isNotEmpty &&
        File(_store.adminAvatarPath).existsSync();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
      children: [
        if (s.isOwner && _store.backupOverdue) _backupReminderCard(),
        GlassCard(
          onTap: s.isOwner
              ? () => _openAdminProfilePage()
              : (s.adminAccount != null
                  ? () => _openAdminSelfEdit(s, s.adminAccount!)
                  : null),
          child: Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: DawadiyaColors.deep,
                backgroundImage:
                    hasAvatar ? FileImage(File(_store.adminAvatarPath)) : null,
                child: hasAvatar
                    ? null
                    : const Icon(Icons.admin_panel_settings,
                        color: Colors.white, size: 32),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        s.isOwner
                            ? _store.adminDisplayName
                            : (s.adminAccount?.name ?? s.displayName),
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: DawadiyaColors.text)),
                    Text(
                        s.isOwner
                            ? '👑 المالك${_store.adminPhone.isEmpty ? '' : ' • ${_store.adminPhone}'}'
                            : 'مسؤول${(s.adminAccount?.phone ?? '').isEmpty ? '' : ' • ${s.adminAccount!.phone}'}',
                        style: TextStyle(color: DawadiyaColors.muted)),
                  ],
                ),
              ),
              const Icon(Icons.edit, color: DawadiyaColors.blue),
            ],
          ),
        ),
        if (s.isOwner) ...[

          // طلبات قديمة بس (إلغاء السداد صار مباشر للمسؤول)
          if (_pendingApprovals > 0)
          SettingsTile(
            icon: Icons.approval,
            title: 'طلبات الموافقة',
            subtitle: 'عمليات حساسة طلبها المسؤولون',
            trailing: _pendingApprovals > 0
                ? CircleAvatar(
                    radius: 13,
                    backgroundColor: DawadiyaColors.danger,
                    child: Text('$_pendingApprovals',
                        style: const TextStyle(color: Colors.white, fontSize: 12)),
                  )
                : null,
            onTap: _openApprovalsPage,
          ),
        ],
        SettingsTile(
          icon: Icons.report_problem_outlined,
          title: 'البلاغات',
          subtitle: 'انقطاع، تسريب، أعطال، اعتراضات، ونسيت كلمة المرور',
          trailing: (_sync?.newReportsCount ?? 0) > 0
              ? CircleAvatar(
                  radius: 13,
                  backgroundColor: DawadiyaColors.danger,
                  child: Text('${_sync!.newReportsCount}',
                      style: const TextStyle(color: Colors.white, fontSize: 12)),
                )
              : null,
          onTap: _openReportsPage,
        ),
        SettingsTile(
          icon: Icons.table_view_outlined,
          title: 'تصدير Excel',
          subtitle: 'العملاء، الفواتير، الصيانة، الدخل الشهري',
          onTap: _exportExcel,
        ),
        if (_isOwnerSession)
          SettingsTile(
            icon: Icons.confirmation_number_outlined,
            title: 'ترقيم الفواتير',
            subtitle: 'رقم الفاتورة الجاية: ${_store.nextInvoiceNumber}',
            onTap: _editInvoiceStart,
          ),
        SettingsTile(
          icon: Icons.smart_toy_outlined,
          title: 'المساعد الذكي',
          subtitle: 'اسأل عن الدخل والمتأخرين والمناطق والصيانة',
          onTap: _openAssistant,
        ),
        SettingsTile(
          icon: Icons.campaign_outlined,
          title: 'تنبيه العملاء',
          subtitle: 'أعطال، صيانة، إعلانات — للكل أو منطقة أو مربع',
          onTap: _openAnnouncementsPage,
        ),
        if (_isOwnerSession)
          SettingsTile(
            icon: Icons.delete_sweep,
            title: 'مسح بيانات التجربة',
            subtitle: 'يحذف العدادات والمصروفات والتنبيهات، والحسابات تبقى',
            onTap: _wipeTestData,
          ),
        if (_isOwnerSession)
          SettingsTile(
            icon: Icons.science_outlined,
            title: 'بيانات تجريبية',
            subtitle: 'يضيف عدادات وسنة كاملة للتجربة، وتنمسح بـ«مسح بيانات التجربة»',
            onTap: _openDemoSeed,
          ),
        if (_isOwnerSession)
          SettingsTile(
            icon: Icons.system_update,
            title: 'تحديثات التطبيق',
            subtitle: 'نشر نسخة جديدة للعملاء والموظفين',
            onTap: _openReleasesPage,
          ),
        SettingsTile(
          icon: Icons.qr_code_2,
          title: 'رابط تحميل التطبيق',
          subtitle: 'رابط وQR ترسله للعملاء أو تطبعه',
          onTap: _openDownloadLink,
        ),
        SettingsTile(
          icon: Icons.tune,
          title: 'إعدادات المشروع',
          subtitle: 'سعر الوحدة، حسابات الدفع والتحويل',
          onTap: _openProjectSettingsPage,
        ),
        SettingsTile(
          icon: Icons.groups,
          title: 'الفريق',
          subtitle: s.isOwner
              ? '${_store.adminAccounts.where((x) => !x.isDismissed).length} مسؤول • '
                  '${_store.staffAccounts.where((x) => !x.isDismissed).length} موظف — إضافة وتعديل وإقالة'
              : '${_store.staffAccounts.where((x) => !x.isDismissed).length} موظف — إضافة وتعديل وإقالة',
          onTap: _openTeamPage,
        ),
        SettingsTile(
          icon: Icons.build_circle_outlined,
          title: 'الصيانة',
          subtitle: 'مصروفات الصيانة وصور القطع والفواتير',
          onTap: _openMaintenanceExpensesDialog,
        ),
        SettingsTile(
          icon: Icons.account_balance_wallet,
          title: 'طلبات شحن المحافظ',
          subtitle: 'مراجعة الإيصالات واعتمادها أو رفضها',
          trailing: pending > 0
              ? CircleAvatar(
                  radius: 13,
                  backgroundColor: DawadiyaColors.danger,
                  child: Text('$pending',
                      style: const TextStyle(color: Colors.white, fontSize: 12)),
                )
              : null,
          onTap: _openAdminWalletRequestsModal,
        ),
        SettingsTile(
          icon: Icons.shield,
          title: 'الخصوصية والأمان',
          subtitle: 'اسم المستخدم، كلمة المرور، الجلسات، النسخ الاحتياطي',
          onTap: _openPrivacySecurityPage,
        ),
        SettingsTile(
          icon: Icons.cloud_sync_outlined,
          title: 'السيرفر والمزامنة',
          subtitle: _serverMode
              ? 'مربوط • تنتظر الإرسال: ${_sync?.pending ?? 0}'
              : (_isOwnerSession ? 'غير مربوط — اضغط للإعداد' : 'غير مربوط — المالك يفعّله'),
          onTap: _isOwnerSession ? _openServerSettings : _openSyncStatus,
        ),
        SettingsTile(
          icon: Icons.headset_mic,
          title: 'الدعم الفني',
          subtitle: 'أرقام الدعم وحسابات السداد',
          onTap: () => _pushThemedPage(
              'الدعم الفني', 'كما يراه العملاء', (_) => _buildSupportPage()),
        ),
        SettingsTile(
          icon: Icons.info,
          title: 'معلومات التطبيق',
          subtitle: '$kProjectName • الإصدار ${_appVersionLabel()}',
          trailing: const SizedBox.shrink(),
        ),
        SettingsTile(
          icon: Icons.logout,
          title: 'تسجيل الخروج',
          subtitle: 'إنهاء جلسة المسؤول',
          danger: true,
          onTap: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('تسجيل الخروج'),
                content: const Text('هل تريد تسجيل الخروج؟'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('خروج')),
                ],
              ),
            );
            if (ok == true) await _logout();
          },
        ),
      ],
    );
  }

  // ---------------- بطاقة المسؤول: صورة، اسم، جوال ----------------
  /// المسؤول يعدّل بياناته: الاسم والبريد ورقم الجوال
  /// (الرقم يُستخدم لاحقاً ليتعرّف عليه البوت الذكي عند الربط)
  Future<void> _openAdminSelfEdit(SessionInfo s, AdminAccount a) async {
    final nameCtrl = TextEditingController(text: a.name);
    final emailCtrl = TextEditingController(text: a.email);
    final phoneCtrl = TextEditingController(text: a.phone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('بياناتي'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                    labelText: 'الاسم',
                    prefixIcon: Icon(Icons.person),
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                    labelText: 'البريد الإلكتروني',
                    prefixIcon: Icon(Icons.email_outlined),
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                    labelText: 'رقم الجوال',
                    helperText: 'يُستخدم للتعرّف عليك عند ربط البوت الذكي',
                    prefixIcon: Icon(Icons.phone),
                    border: OutlineInputBorder()),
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
    final name = nameCtrl.text.trim();
    final email = emailCtrl.text.trim();
    if (name.isEmpty) {
      _showSnack('الاسم مطلوب.', isError: true);
      return;
    }
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _showSnack('البريد الإلكتروني غير صحيح.', isError: true);
      return;
    }
    a.name = name;
    a.email = email;
    a.phone = phoneCtrl.text.trim();
    _addSecurityEvent(
      eventType: 'تعديل بيانات مسؤول',
      description: 'عدّل المسؤول (${a.username}) اسمه/بريده/جواله.',
    );
    await _saveStore();
    _showSnack('تم حفظ بياناتك.');
  }

  Future<void> _openAdminProfilePage() {
    final nameCtrl = TextEditingController(text: _store.adminDisplayName);
    final phoneCtrl = TextEditingController(text: _store.adminPhone);
    return _pushThemedPage('ملف المسؤول', 'الصورة والاسم ورقم الجوال', (setLocal) {
      final hasAvatar = _store.adminAvatarPath.isNotEmpty &&
          File(_store.adminAvatarPath).existsSync();
      Future<void> pick(bool camera) async {
        final path = await _pickImagePath(fromCamera: camera);
        if (path == null || path.isEmpty) return;
        _store.adminAvatarPath = path;
        await _saveStore(persistOnly: true);
        setLocal(() {});
        if (mounted) setState(() {});
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 48,
                  backgroundColor: DawadiyaColors.deep,
                  backgroundImage:
                      hasAvatar ? FileImage(File(_store.adminAvatarPath)) : null,
                  child: hasAvatar
                      ? null
                      : const Icon(Icons.person, color: Colors.white, size: 48),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => pick(false),
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('من الألبوم'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => pick(true),
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('الكاميرا'),
                      ),
                    ),
                  ],
                ),
                if (hasAvatar)
                  TextButton(
                    onPressed: () async {
                      _store.adminAvatarPath = '';
                      await _saveStore(persistOnly: true);
                      setLocal(() {});
                      if (mounted) setState(() {});
                    },
                    child: const Text('إزالة الصورة'),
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
                  decoration: const InputDecoration(
                    labelText: 'الاسم الظاهر',
                    prefixIcon: Icon(Icons.badge_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'رقم الجوال',
                    prefixIcon: Icon(Icons.phone_android),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final n = nameCtrl.text.trim();
                    if (n.isEmpty) {
                      _showSnack('الاسم مطلوب.', isError: true);
                      return;
                    }
                    _store.adminDisplayName = n;
                    _store.adminPhone = phoneCtrl.text.trim();
                    _addLog(
                      category: 'admin_ops',
                      monthKey: _selectedMonthFilter,
                      title: 'تحديث ملف المسؤول',
                      details: 'تم تحديث اسم المسؤول ورقم جواله.',
                      actor: 'المسؤول',
                    );
                    await _saveStore();
                    setLocal(() {});
                    if (mounted) setState(() {});
                    _showSnack('تم الحفظ.');
                  },
                  icon: const Icon(Icons.save),
                  label: const Text('حفظ'),
                ),
              ],
            ),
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
