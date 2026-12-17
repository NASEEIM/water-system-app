// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// إعدادات المسؤول وملفه الشخصي
extension _AdminSettingsPart on _DawadiyaControllerScreenState {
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
        SettingsTile(
          icon: Icons.forum_outlined,
          title: 'الرسائل والمناسبات',
          subtitle: _isOwnerSession
              ? 'رسالة جماعية، قوالب السداد والفواتير، تهاني المناسبات'
              : 'رسالة جماعية للعملاء (تطبيق، جوال، بريد)',
          onTap: () => _serverMode
              ? MessagesPage.open(context)
              : _showSnack('الرسائل تحتاج الربط بالسيرفر.', isError: true),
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
}
