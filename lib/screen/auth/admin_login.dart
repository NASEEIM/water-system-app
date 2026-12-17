// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// دخول المسؤول والمالك والتحقق من الهوية
extension _AdminLoginPart on _DawadiyaControllerScreenState {
  Future<bool> _verifyAdminIdentityDialog(
      {String reason = 'تأكيد هوية المسؤول'}) async {
    final passCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.verified_user, color: DawadiyaColors.text),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  reason,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'لأمان حساب المسؤول، يرجى إدخال كلمة المرور الحالية للمتابعة.',
                style: TextStyle(fontSize: 13, color: DawadiyaColors.text),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة مرور المسؤول الحالية',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_store.adminTwoFactorEnabled) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'رمز التحقق بخطوتين (2FA)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(
                  err!,
                  style: const TextStyle(
                    color: Color(0xFFB3261E),
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final passOk = PasswordSecurityUtil.verifyPassword(
                  passCtrl.text,
                  _store.adminPassword,
                );
                final pinOk = !_store.adminTwoFactorEnabled ||
                    PasswordSecurityUtil.verifyPassword(
                        pinCtrl.text.trim(), _store.adminTwoFactorPin);
                if (!passOk || !pinOk) {
                  setLocal(() {
                    err = !passOk
                        ? 'كلمة مرور المسؤول غير صحيحة.'
                        : 'رمز التحقق بخطوتين (2FA) غير صحيح.';
                  });
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('تأكيد الهوية'),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  Future<void> _openAdminLoginSheet({String prefillUser = '', String prefillPass = ''}) async {
    await _loadStore();
    if (!mounted) return;

    if (_store.securityLock.isLocked) {
      _showSnack(
        'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final userCtrl = TextEditingController(text: prefillUser);
    final passCtrl = TextEditingController(text: prefillPass);
    final twoFactorCtrl = TextEditingController();
    String? errMsg;
    // الجوال موثّق لهذا الاسم (دخل قبل برمز التحقق): ما نطلب الرمز.
    // بعد أي غلط نظهر الخانة (يمكن التوثيق انلغى من السيرفر)
    var showPinAnyway = false;
    bool trustedFor(String u) => _sync?.hasTrust(u) ?? false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isLockedNow = _store.securityLock.isLocked;
          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.admin_panel_settings, color: DawadiyaColors.text),
                SizedBox(width: 8),
                Text('دخول المسؤول'),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isLockedNow)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        'تم حظر جميع محاولات الدخول مؤقتاً. المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
                        style: const TextStyle(
                          color: Color(0xFFB3261E),
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  TextField(
                    controller: userCtrl,
                    enabled: !isLockedNow,
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'اسم المستخدم الخاص بالمسؤول',
                      hintText: 'يدعم العربية والإنجليزية والأرقام و @ # _ -',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    enabled: !isLockedNow,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'كلمة المرور الخاصة بالمسؤول',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  // رمز التحقق (PIN): ينطلب أول مرة على كل جوال بس.
                  // بعدها الجوال موثّق، ويرجع ينطلب لو تغيّرت الكلمة أو انقفلت الجلسات.
                  if (!trustedFor(userCtrl.text) || showPinAnyway) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: twoFactorCtrl,
                      enabled: !isLockedNow,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'رمز التحقق (PIN)',
                        helperText: trustedFor(userCtrl.text)
                            ? 'لو الجوال انلغى توثيقه اكتب رمزك هنا'
                            : 'أول دخول على هذا الجوال؟ اكتب رمزك (ولو ما عندك رمز اتركه فاضي)',
                        helperMaxLines: 2,
                        prefixIcon: const Icon(Icons.phonelink_lock),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.verified_user, size: 18, color: Color(0xFF2E7D32)),
                          const SizedBox(width: 6),
                          const Expanded(
                            child: Text('هذا الجوال موثّق، ما يحتاج رمز التحقق',
                                style: TextStyle(fontSize: 12.5, color: Color(0xFF2E7D32))),
                          ),
                          TextButton(
                            onPressed: () => setLocal(() => showPinAnyway = true),
                            child: const Text('اكتب الرمز'),
                          ),
                        ],
                      ),
                    ),
                  if (errMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errMsg!,
                      style: const TextStyle(
                        color: Color(0xFFB3261E),
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: isLockedNow
                    ? null
                    : () async {
                        final u = userCtrl.text.trim();
                        final p = passCtrl.text;
                        _lastLoginPassword = p;
                        final aLock = _lockFor('a:$u');
                        if (aLock.isLocked) {
                          setLocal(() => errMsg = _lockedMsg(aLock));
                          return;
                        }
                        if (!await _serverLogin(
                            type: 'admin',
                            password: p,
                            username: u,
                            pin: twoFactorCtrl.text.trim(),
                            onError: (m) => setLocal(() {
                                  errMsg = m;
                                  // يمكن توثيق الجوال انلغى: نظهر خانة الرمز
                                  showPinAnyway = true;
                                }))) {
                          return;
                        }
                        // البيانات المحفوظة قديمة (كلمة تغيّرت من جهاز ثاني): ننتظر التحديث
                        if (_sync?.hasLoginPull == true) await _matchAfterLogin<bool>(() {
                          if (u == _store.adminUsername.trim() &&
                              PasswordSecurityUtil.verifyPassword(p, _store.adminPassword)) {
                            return true;
                          }
                          for (final a in _store.adminAccounts) {
                            if (a.isActive &&
                                a.username.trim().toLowerCase() == u.toLowerCase() &&
                                PasswordSecurityUtil.verifyPassword(p, a.password)) {
                              return true;
                            }
                          }
                          return null;
                        });
                        // المالك: الحساب الأساسي. المسؤولون: من قائمة المالك.
                        AdminAccount? matchedAdmin;
                        for (final a in _store.adminAccounts) {
                          if (a.isActive &&
                              a.username.trim().toLowerCase() == u.toLowerCase() &&
                              PasswordSecurityUtil.verifyPassword(p, a.password)) {
                            matchedAdmin = a;
                            break;
                          }
                        }
                        final ownerUser = matchedAdmin == null &&
                            u == _store.adminUsername.trim();
                        final ownerPass = ownerUser &&
                            PasswordSecurityUtil.verifyPassword(
                                p, _store.adminPassword);
                        final usernameMatch = ownerUser || matchedAdmin != null;
                        final passwordMatch = ownerPass || matchedAdmin != null;
                        // السيرفر تحقق من الرمز (لو مربوط وشغّال)، والمحلي للدخول بدون نت
                        final serverChecked = _sync != null && _sync!.enabled && _sync!.online;
                        // بدون نت: المسؤول لازم يدخل رمزه (المحفوظ من آخر دخول بالنت)
                        // أو الجوال موثّق لهذا الحساب (دخل قبل برمز التحقق)
                        final deviceTrusted = trustedFor(u) && twoFactorCtrl.text.trim().isEmpty;
                        final adminPinOk = matchedAdmin != null &&
                            (!(_sync?.enabled ?? false) ||
                                deviceTrusted ||
                                (matchedAdmin.pin.isNotEmpty &&
                                    PasswordSecurityUtil.verifyPassword(
                                        twoFactorCtrl.text.trim(), matchedAdmin.pin)));
                        final twoFactorMatch = serverChecked ||
                            adminPinOk ||
                            (matchedAdmin == null &&
                                (!_store.adminTwoFactorEnabled ||
                                    deviceTrusted ||
                                    PasswordSecurityUtil.verifyPassword(
                                        twoFactorCtrl.text.trim(), _store.adminTwoFactorPin)));

                        if (usernameMatch && passwordMatch && twoFactorMatch) {
                          aLock.failedAttempts = 0;
                          aLock.escalationLevel = 0;
                          aLock.lockedUntil = null;
                          if (matchedAdmin != null &&
                              PasswordSecurityUtil.needsUpgrade(matchedAdmin.password)) {
                            matchedAdmin.password = PasswordSecurityUtil.hashPassword(p);
                          } else if (matchedAdmin == null &&
                              PasswordSecurityUtil.needsUpgrade(_store.adminPassword)) {
                            _store.adminPassword = PasswordSecurityUtil.hashPassword(p);
                          }
                          final now = DateTime.now();
                          final nowStr = formatFullTimestamp(now);
                          final account = matchedAdmin?.username ?? _store.adminUsername;
                          final displayName = matchedAdmin?.name ?? _store.adminDisplayName;
                          // قاعدة الجلستين: الجلسات الأقدم لنفس الحساب لا تُطرد فوراً،
                          // وتنتهي بعد 24 ساعة من دخول هذه الجلسة الجديدة.
                          for (final old in _store.adminSessions) {
                            if (old.isActive &&
                                (old.account.isEmpty ? account == _store.adminUsername : old.account == account) &&
                                old.endsAt.isEmpty) {
                              old.endsAt = now.add(const Duration(hours: 24)).toIso8601String();
                            }
                          }
                          final newSessionId =
                              'ADM-${now.microsecondsSinceEpoch}';
                          _store.adminSessions.insert(
                            0,
                            AdminLoginSession(
                              sessionId: newSessionId,
                              deviceLabel: 'جوال Android',
                              loginTime: nowStr,
                              lastActivity: nowStr,
                              isActive: true,
                              account: account,
                            ),
                          );
                          if (_store.adminSessions.length > 50) {
                            _store.adminSessions.removeRange(50, _store.adminSessions.length);
                          }
                          _addSecurityEvent(
                            eventType: 'تسجيل دخول ناجح',
                            description:
                                'تسجيل دخول ${matchedAdmin == null ? 'المالك' : 'المسؤول ${matchedAdmin.name}'} ($account).',
                          );
                          await _saveStore(persistOnly: true);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (!mounted) return;
                          setState(() {
                            _session = SessionInfo(
                              role: UserRoleType.admin,
                              displayName: displayName,
                              username: account,
                              sessionId: newSessionId,
                              adminAccount: matchedAdmin,
                            );
                            _focusedMeter = null;
                            _lastBackPressAt = null;
                            _adminActiveModule = 'dashboard';
                            _navIndex = 0;
                          });
                          _showSnack('مرحبا $displayName ${utcGreeting()}');
                          await _enforcePasswordChange();
                          if (matchedAdmin == null && _store.backupOverdue) {
                            Future.delayed(const Duration(seconds: 3), () {
                              if (mounted) {
                                _showSnack(
                                    'تذكير: مر أسبوع أو أكثر بدون نسخة احتياطية. خذ نسخة من الإعدادات ← الخصوصية والأمان.');
                              }
                            });
                          }
                        } else {
                          _addSecurityEvent(
                            eventType: 'محاولة دخول فاشلة',
                            description:
                                'محاولة دخول فاشلة لحساب المسؤول باسم: "$u".',
                          );
                          await _recordFailedAttempt('مسؤول: $u', key: 'a:$u');
                          setLocal(() {
                            if (aLock.isLocked) {
                              errMsg = _lockedMsg(aLock);
                            } else if (usernameMatch &&
                                passwordMatch &&
                                !twoFactorMatch) {
                              errMsg = 'رمز التحقق بخطوتين (2FA) غير صحيح.';
                            } else {
                              errMsg =
                                  'اسم المستخدم أو كلمة المرور الخاصة بالمسؤول غير صحيحة.';
                            }
                          });
                        }
                      },
                child: const Text('دخول المسؤول'),
              ),
            ],
          );
        },
      ),
    );
  }
}
