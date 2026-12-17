// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// تغيير كلمة المرور وإجبار تغييرها
extension _PasswordChangePart on _DawadiyaControllerScreenState {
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
}
