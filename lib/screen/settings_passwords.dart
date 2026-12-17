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
              // بطاقة الاسم: تفتح «معلوماتي» (العميل)
              GlassCard(
                onTap: isClient && s.clientMeter != null
                    ? () => _openMyInfoPage(s.clientMeter!)
                    : null,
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
                          if (isClient)
                            Text('معلوماتي: الجوال، البريد، خلفية البطاقة',
                                style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
                        ],
                      ),
                    ),
                    if (isClient) const Icon(Icons.chevron_left, color: DawadiyaColors.blue),
                  ],
                ),
              ),
              _settingsSection('حسابي'),
              if (isClient && s.clientMeter != null) ...[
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
              _settingsSection('الأمان'),
              SettingsTile(
                icon: Icons.lock,
                title: 'الخصوصية والأمان',
                subtitle: isClient
                    ? 'كلمة المرور، رمز التحقق، البصمة، رمز الاستعادة'
                    : 'كلمة المرور، رمز التحقق، البصمة، الجلسات',
                onTap: () => _openAccountSecurityPage(s),
              ),
              _settingsSection('التطبيق'),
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
              SettingsTile(
                icon: Icons.info,
                title: 'معلومات التطبيق',
                subtitle: '$kProjectName • الإصدار ${_appVersionLabel()}',
                trailing: const SizedBox.shrink(),
              ),
              const SizedBox(height: 8),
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
    final pinCtrl = TextEditingController();
    // تغيير الكلمة يحتاج رمز التحقق لو الحساب مفعّله (أي نوع حساب)
    final askPin = (_sync?.loggedIn ?? false) && _sync?.mustSetPin != true;
    String? error;
    var changed = false;
    var busy = false;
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
                          ? '4 أرقام أو أحرف على الأقل، وما تكون سهلة'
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
                if (askPin) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: pinCtrl,
                    obscureText: true,
                    maxLength: 6,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                        labelText: 'رمز التحقق (لو مفعّل عندك)',
                        counterText: '',
                        prefixIcon: Icon(Icons.phonelink_lock),
                        border: OutlineInputBorder()),
                  ),
                ],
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
              onPressed: busy ? null : () async {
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
                // المالك والمسؤول: السيرفر يتحقق من الكلمة والرمز أول (يحتاج نت)
                var sentNow = false;
                if (askPin) {
                  setLocal(() {
                    busy = true;
                    error = null;
                  });
                  final err = await _sync!.sendNow('change_password', {
                    'oldPassword': oldP,
                    'newPassword': newP,
                    'pin': pinCtrl.text.trim(),
                  });
                  if (!ctx.mounted) return;
                  setLocal(() => busy = false);
                  if (err != null) {
                    setLocal(() => error = err);
                    return;
                  }
                  sentNow = true;
                }
                if (s.role == UserRoleType.admin && s.adminAccount != null) {
                  final acc = s.adminAccount!;
                  if (!sentNow && !PasswordSecurityUtil.verifyPassword(oldP, acc.password)) {
                    setLocal(() => error = 'كلمة المرور الحالية غير صحيحة.');
                    return;
                  }
                  acc.password = PasswordSecurityUtil.hashPassword(newP);
                  acc.passwordChanged = true;
                } else if (s.role == UserRoleType.admin) {
                  if (!sentNow && !PasswordSecurityUtil.verifyPassword(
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
                if (!sentNow) {
                  _sync?.send('change_password',
                      {'oldPassword': oldP, 'newPassword': newP});
                }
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
                _sync?.mustChangePassword = false;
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
    // السيرفر قال الكلمة ضعيفة أو مؤقتة
    if (_sync?.mustChangePassword == true && _sync?.loggedIn == true) return true;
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
    if (s == null) return;
    if (_mustChangePassword(s)) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted || _session != s) return;
      final ok = await _openChangeOwnPasswordDialog(s, forced: true);
      if (!ok && mounted) {
        _showSnack('لازم تغيّر كلمة المرور قبل استخدام التطبيق.', isError: true);
        await _logout();
        return;
      }
    }
    // المسؤول (غير المالك) بدون رمز: تنبيه لطيف مرة في الجلسة
    if (s.role == UserRoleType.admin && !s.isOwner && mounted && _session == s &&
        (_sync?.loggedIn ?? false) && !await _myPinSet(s) && mounted) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.phonelink_lock, size: 36, color: DawadiyaColors.blue),
          title: const Text('فعّل رمز التحقق لحمايتك'),
          content: const Text('لو أحد عرف كلمة مرورك، ما يقدر يدخل من جوال ثاني بدون الرمز. '
              'تقدر تفعّله الحين أو بعدين من «الخصوصية والأمان».'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تفعيل')),
          ],
        ),
      );
      if (go == true && mounted) await _openSetPinDialog(s);
    }
    // رمز التحقق (PIN) إجباري للمالك
    if (s.role == UserRoleType.admin && _sync?.mustSetPin == true && mounted && _session == s) {
      final ok = await _openSetPinDialog(s, forced: true);
      if (!ok && mounted) {
        _showSnack('لازم تحط رمز التحقق قبل استخدام التطبيق.', isError: true);
        await _logout();
      }
    }
  }

  /// يحط رمز التحقق (PIN) للمالك أو المسؤول: 4 إلى 6 أرقام + كلمة المرور الحالية
  Future<bool> _openSetPinDialog(SessionInfo s, {bool forced = false}) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('رمز التحقق يحتاج اتصال بالسيرفر.', isError: true);
      return false;
    }
    final pinCtrl = TextEditingController();
    final pin2Ctrl = TextEditingController();
    final passCtrl = TextEditingController();
    String? error;
    var busy = false;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: !forced,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          icon: const Icon(Icons.phonelink_lock, size: 38, color: DawadiyaColors.blue),
          title: const Text('رمز التحقق (PIN)'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text(
                'رمز من 4 إلى 6 أرقام يطلبه التطبيق أول مرة تدخل من أي جوال، '
                'ومع تغيير كلمة المرور. حتى لو أحد عرف كلمة مرورك، ما يقدر يدخل من جواله بدونه.',
                style: TextStyle(fontSize: 13.5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pinCtrl,
                obscureText: true,
                maxLength: 6,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                    labelText: 'الرمز الجديد', counterText: '', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: pin2Ctrl,
                obscureText: true,
                maxLength: 6,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                    labelText: 'تأكيد الرمز', counterText: '', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                    labelText: 'كلمة المرور الحالية', border: OutlineInputBorder()),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: const TextStyle(color: DawadiyaColors.danger)),
              ],
            ]),
          ),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx, false),
                child: Text(forced ? 'خروج' : 'إلغاء')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final pin = pinCtrl.text.trim();
                      if (!RegExp(r'^[0-9]{4,6}$').hasMatch(pin)) {
                        setLocal(() => error = 'الرمز 4 إلى 6 أرقام.');
                        return;
                      }
                      if (pin != pin2Ctrl.text.trim()) {
                        setLocal(() => error = 'الرمزين غير متطابقين.');
                        return;
                      }
                      setLocal(() {
                        busy = true;
                        error = null;
                      });
                      final r = await sync.api.command(
                          'set_my_pin', {'pin': pin, 'password': passCtrl.text},
                          opId: 'pin-${DateTime.now().microsecondsSinceEpoch}');
                      if (!ctx.mounted) return;
                      if (!r.ok) {
                        setLocal(() {
                          busy = false;
                          error = r.isNetworkError ? 'ما فيه اتصال، جرّب مرة ثانية.' : r.error;
                        });
                        return;
                      }
                      sync.mustSetPin = false;
                      // هذا الجوال صار موثّق: ما يطلب الرمز في الدخول الجاي
                      await sync.saveTrustForSession(r.body['trustToken']);
                      if (s.role == UserRoleType.client) {
                        s.clientMeter?.pin = 'SET';
                        await _saveStore(persistOnly: true);
                      } else if (s.role == UserRoleType.staff) {
                        await _setLocalPinFlag(true);
                      } else if (s.isOwner) {
                        _store.adminTwoFactorPin = PasswordSecurityUtil.hashPassword(pin);
                        _store.adminTwoFactorEnabled = true;
                        await _saveStore(persistOnly: true);
                      } else {
                        // المسؤول: الرمز ينحفظ مشفّر في جواله عشان الدخول بدون نت يطلبه
                        for (final a in _store.adminAccounts) {
                          if (a.username.trim().toLowerCase() == sync.username.trim().toLowerCase()) {
                            a.pin = PasswordSecurityUtil.hashPassword(pin);
                          }
                        }
                        await _saveStore(persistOnly: true);
                      }
                      if (ctx.mounted) Navigator.pop(ctx, true);
                      _showSnack('تم حفظ رمز التحقق ✅ ينطلب أول مرة على أي جوال ثاني، ومع تغيير كلمة المرور.');
                    },
              child: const Text('حفظ الرمز'),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  /// عنوان صغير يفصل مجموعات الإعدادات
  Widget _settingsSection(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
        child: Text(t,
            style: const TextStyle(
                color: Color(0xFFBBDEFB), fontSize: 13.5, fontWeight: FontWeight.w800)),
      );

  // ------------------------------------------------ رمز التحقق الاختياري

  Future<bool> _localPinFlag() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool('pin_set_${_sync?.role}_${_sync?.username}') ?? false;
  }

  Future<void> _setLocalPinFlag(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('pin_set_${_sync?.role}_${_sync?.username}', v);
  }

  /// هل الحساب الحالي عنده رمز تحقق؟
  Future<bool> _myPinSet(SessionInfo s) async {
    if (s.isOwner) return _store.adminTwoFactorEnabled && _store.adminTwoFactorPin.isNotEmpty;
    if (s.role == UserRoleType.client) return (s.clientMeter?.pin ?? '').isNotEmpty;
    if (s.role == UserRoleType.admin) {
      final u = (_sync?.username ?? '').trim().toLowerCase();
      return _store.adminAccounts.any((a) => a.username.trim().toLowerCase() == u && a.pin.isNotEmpty);
    }
    return _localPinFlag();
  }

  /// سطر «رمز التحقق» في الخصوصية والأمان (لكل الحسابات)
  Widget _pinTile(SessionInfo s, StateSetter setLocal) {
    return FutureBuilder<bool>(
      future: _myPinSet(s),
      builder: (_, snap) {
        final on = snap.data == true;
        return SettingsTile(
          icon: Icons.phonelink_lock,
          title: 'رمز التحقق',
          subtitle: on
              ? 'مفعّل ✅ يُطلب في الجوال الجديد ومع تغيير كلمة المرور'
              : s.isOwner
                  ? 'إجباري للمالك'
                  : 'اختياري: حماية إضافية لو أحد عرف كلمة مرورك',
          onTap: () async {
            if (!on) {
              await _openSetPinDialog(s);
            } else {
              final act = await showModalBottomSheet<String>(
                context: context,
                builder: (c) => SafeArea(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(
                      leading: const Icon(Icons.edit),
                      title: const Text('تغيير الرمز'),
                      onTap: () => Navigator.pop(c, 'change'),
                    ),
                    if (!s.isOwner)
                      ListTile(
                        leading: const Icon(Icons.lock_open, color: DawadiyaColors.danger),
                        title: const Text('إلغاء رمز التحقق'),
                        onTap: () => Navigator.pop(c, 'remove'),
                      ),
                  ]),
                ),
              );
              if (act == 'change') await _openSetPinDialog(s);
              if (act == 'remove') await _removeMyPin(s);
            }
            setLocal(() {});
          },
        );
      },
    );
  }

  Future<void> _removeMyPin(SessionInfo s) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) return;
    final passCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إلغاء رمز التحقق'),
        content: TextField(
          controller: passCtrl,
          obscureText: true,
          decoration:
              const InputDecoration(labelText: 'كلمة المرور الحالية', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إلغاء الرمز')),
        ],
      ),
    );
    if (ok != true) return;
    final err = await sync.sendNow('remove_my_pin', {'password': passCtrl.text});
    if (err != null) {
      _showSnack(err, isError: true);
      return;
    }
    if (s.role == UserRoleType.client) {
      s.clientMeter?.pin = '';
    } else if (s.role == UserRoleType.staff) {
      await _setLocalPinFlag(false);
    } else {
      final u = sync.username.trim().toLowerCase();
      for (final a in _store.adminAccounts) {
        if (a.username.trim().toLowerCase() == u) a.pin = '';
      }
    }
    await _saveStore(persistOnly: true);
    _showSnack('انلغى رمز التحقق.');
  }
}
