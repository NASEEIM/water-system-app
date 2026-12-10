// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _SettingsPasswordsPart on _DawadiyaControllerScreenState {
  // ---------------- الإعدادات ----------------
  Widget _buildSettingsPage(SessionInfo s) {
    final isClient = s.role == UserRoleType.client;
    final name = isClient
        ? (s.clientMeter?.clientName ?? s.displayName)
        : (s.staffAccount?.name ?? s.displayName);
    final sub = isClient
        ? 'رقم العداد: ${s.clientMeter?.meterNumber ?? ''}'
        : 'موظف قراءات';
    final soon = Text('قريباً',
        style: TextStyle(color: DawadiyaColors.muted, fontWeight: FontWeight.bold));
    return Column(
      children: [
        DawadiyaHeader(
            title: isClient ? 'الإعدادات' : 'إعدادات الموظف',
            subtitle: 'إدارة حسابك'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
            children: [
              GlassCard(
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 30,
                      backgroundColor: DawadiyaColors.deep,
                      child: Icon(Icons.person, color: Colors.white, size: 32),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name,
                              style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                  color: DawadiyaColors.text)),
                          Text(sub),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (isClient && s.clientMeter != null) ...[
                SettingsTile(
                  icon: Icons.badge,
                  title: 'معلوماتي الخاصة',
                  subtitle: 'الجوال وخلفية بطاقتي',
                  onTap: () => _openMyInfoPage(s.clientMeter!),
                ),
                SettingsTile(
                  icon: Icons.account_balance_wallet,
                  title: 'محفظتي',
                  subtitle: 'الرصيد وشحن المحفظة',
                  trailing: Text(
                      '${s.clientMeter!.walletBalance.toStringAsFixed(2)} ر.ي',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, color: DawadiyaColors.blue)),
                  onTap: () => _openWalletPage(s.clientMeter!),
                ),
              ],
              if (s.role == UserRoleType.staff && s.staffAccount != null)
                SettingsTile(
                  icon: Icons.phone_android,
                  title: 'رقم جوالي',
                  subtitle: s.staffAccount!.phone.isEmpty
                      ? 'لم يُضف — يظهر في الفواتير التي تقرأها'
                      : '${s.staffAccount!.phone} — يظهر في الفواتير التي تقرأها',
                  onTap: () => _editStaffPhone(s.staffAccount!),
                ),
              SettingsTile(
                icon: Icons.lock,
                title: 'الخصوصية والأمان',
                subtitle: isClient
                    ? 'كلمة المرور، البصمة، رمز الاستعادة، البريد'
                    : 'كلمة المرور، البصمة، الجلسات',
                onTap: () => _openAccountSecurityPage(s),
              ),
              if (isClient && s.clientMeter != null)
                SettingsTile(
                  icon: Icons.notifications,
                  title: 'الإشعارات',
                  subtitle: 'إشعارات المحفظة والفواتير داخل التطبيق',
                  trailing: s.clientMeter!.unreadNotifications > 0
                      ? CircleAvatar(
                          radius: 12,
                          backgroundColor: DawadiyaColors.danger,
                          child: Text('${s.clientMeter!.unreadNotifications}',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12)),
                        )
                      : null,
                  onTap: () => _openClientNotifications(s.clientMeter!),
                )
              else
                SettingsTile(
                  icon: Icons.notifications,
                  title: 'الإشعارات',
                  subtitle: 'تنبيهات التطبيق',
                  trailing: soon,
                ),
              _darkModeTile(),
              SettingsTile(
                icon: Icons.info,
                title: 'معلومات التطبيق',
                subtitle: '$kProjectName • الإصدار ${_appVersionLabel()}',
                trailing: const SizedBox.shrink(),
              ),
              SettingsTile(
                icon: Icons.logout,
                title: 'تسجيل الخروج',
                subtitle: 'سيتم تسجيل خروجك من التطبيق',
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
          ),
        ),
      ],
    );
  }

  Future<void> _editStaffPhone(StaffAccount st) async {
    final ctrl = TextEditingController(text: st.phone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('رقم جوالي'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                  labelText: 'رقم الجوال', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Text(
              'سيظهر رقمك واسمك في خانة "المحصل" بفواتير الأشهر التي تسجّل قراءتها.',
              style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
            ),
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
    st.phone = ctrl.text.trim();
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'تحديث رقم جوال الموظف — ${st.name}',
      details: 'قام الموظف ${st.name} بتحديث رقم جواله إلى ${st.phone.isEmpty ? '(فارغ)' : st.phone}.',
      actor: 'موظف: ${st.name}',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم حفظ رقم جوالك.');
  }

  Future<bool> _openChangeOwnPasswordDialog(SessionInfo s,
      {bool forced = false}) async {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;
    var changed = false;
    await showDialog(
      context: context,
      barrierDismissible: !forced,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          icon: forced
              ? const Icon(Icons.lock_reset, size: 36, color: DawadiyaColors.blue)
              : null,
          title: Text(forced ? 'غيّر كلمة المرور المؤقتة' : 'تغيير كلمة المرور'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (forced) ...[
                  const Text(
                    'هذي أول مرة تدخل، أو أُعطيت كلمة مرور مؤقتة. لحماية حسابك لازم تختار كلمة مرور جديدة تعرفها انت بس قبل ما تكمل.',
                    style: TextStyle(fontSize: 13.5),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: oldCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                      labelText: forced ? 'كلمة المرور المؤقتة' : 'كلمة المرور الحالية',
                      border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                      labelText: 'كلمة المرور الجديدة',
                      helperText: s.role == UserRoleType.client
                          ? '6 أرقام أو أحرف على الأقل، وما تكون سهلة'
                          : '8 أحرف على الأقل وتحتوي حروفاً وأرقاماً',
                      helperMaxLines: 3,
                      border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'تأكيد كلمة المرور الجديدة',
                      border: OutlineInputBorder()),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!,
                      style: const TextStyle(color: DawadiyaColors.danger)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(forced ? 'خروج' : 'إلغاء')),
            FilledButton(
              onPressed: () async {
                final oldP = oldCtrl.text;
                final newP = newCtrl.text.trim();
                if (newP != confirmCtrl.text.trim()) {
                  setLocal(() => error = 'كلمتا المرور غير متطابقتين.');
                  return;
                }
                if (newP == oldP.trim()) {
                  setLocal(() => error = 'اختر كلمة مرور جديدة غير الحالية.');
                  return;
                }
                if (DawadiyaStore.knownDefaultPasswords.contains(newP)) {
                  setLocal(() => error = 'كلمة المرور هذي سهلة ومعروفة، اختر غيرها.');
                  return;
                }
                final rule = s.role == UserRoleType.client
                    ? clientPasswordProblem(newP,
                        meterNumber: s.clientMeter?.meterNumber ?? '',
                        phone: s.clientMeter?.phone ?? '')
                    : staffPasswordProblem(newP);
                if (rule != null) {
                  setLocal(() => error = rule);
                  return;
                }
                if (s.role == UserRoleType.admin && s.adminAccount != null) {
                  final acc = s.adminAccount!;
                  if (!PasswordSecurityUtil.verifyPassword(oldP, acc.password)) {
                    setLocal(() => error = 'كلمة المرور الحالية غير صحيحة.');
                    return;
                  }
                  acc.password = PasswordSecurityUtil.hashPassword(newP);
                  acc.passwordChanged = true;
                } else if (s.role == UserRoleType.admin) {
                  if (!PasswordSecurityUtil.verifyPassword(
                      oldP, _store.adminPassword)) {
                    setLocal(() => error = 'كلمة المرور الحالية غير صحيحة.');
                    return;
                  }
                  _store.adminPassword = PasswordSecurityUtil.hashPassword(newP);
                  _store.ownerPasswordChanged = true;
                } else if (s.role == UserRoleType.client) {
                  final m = s.clientMeter;
                  if (m == null ||
                      !PasswordSecurityUtil.verifyPassword(oldP, m.password)) {
                    setLocal(() => error = 'كلمة المرور الحالية غير صحيحة.');
                    return;
                  }
                  m.password = PasswordSecurityUtil.hashPassword(newP);
                  m.passwordChanged = true;
                } else {
                  StaffAccount? st;
                  for (final a in _store.staffAccounts) {
                    if (a.username == s.username) st = a;
                  }
                  if (st == null ||
                      !PasswordSecurityUtil.verifyPassword(oldP, st.password)) {
                    setLocal(() => error = 'كلمة المرور الحالية غير صحيحة.');
                    return;
                  }
                  st.password = PasswordSecurityUtil.hashPassword(newP);
                  st.passwordChanged = true;
                }
                _sync?.send('change_password',
                    {'oldPassword': oldP, 'newPassword': newP});
                // المسؤولون والمالك: تغيير كلمة مرورهم ما يظهر في سجل الرقابة
                if (s.role != UserRoleType.admin) _addLog(
                  category: 'password',
                  monthKey: _selectedMonthFilter,
                  title: 'تغيير كلمة المرور',
                  details: 'قام ${s.displayName} بتغيير كلمة المرور الخاصة به.',
                  actor: s.role == UserRoleType.client
                      ? s.displayName
                      : _actorLabel(s),
                );
                await _saveStore();
                changed = true;
                _lastLoginPassword = newP;
                await BiometricLogin.passwordUsed(_bioKey(s), newP);
                if (ctx.mounted) Navigator.pop(ctx);
                _showSnack('تم تغيير كلمة المرور بنجاح.');
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    return changed;
  }

  /// هل الحساب الحالي لسا على كلمة مؤقتة؟
  bool _mustChangePassword(SessionInfo s) {
    switch (s.role) {
      case UserRoleType.client:
        return !(s.clientMeter?.passwordChanged ?? true);
      case UserRoleType.staff:
        for (final st in _store.staffAccounts) {
          if (st.username.trim().toLowerCase() == s.username.trim().toLowerCase()) {
            return !st.passwordChanged;
          }
        }
        return false;
      case UserRoleType.none:
        return false;
      case UserRoleType.admin:
        final acc = s.adminAccount;
        if (acc != null) return !acc.passwordChanged;
        return !_store.ownerPasswordChanged;
    }
  }

  /// بعد الدخول: لو الكلمة مؤقتة لازم يغيّرها، ولو رفض يطلع
  Future<void> _enforcePasswordChange() async {
    await _enforcePasswordChangeOnly();
    // بعد الدخول: التنبيهات الشغّالة تطلع من جديد، والتحديث لو فيه
    if (_session != null) {
      await _afterLoginSecurity();
      _announcementsShown.clear();
      _maybeShowAnnouncements();
      _checkForUpdate();
    }
  }

  Future<void> _enforcePasswordChangeOnly() async {
    final s = _session;
    if (s == null || !_mustChangePassword(s)) return;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted || _session != s) return;
    final ok = await _openChangeOwnPasswordDialog(s, forced: true);
    if (!ok && mounted) {
      _showSnack('لازم تغيّر كلمة المرور المؤقتة قبل استخدام التطبيق.', isError: true);
      await _logout();
    }
  }
}
