// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _LoginFlowsPart on _DawadiyaControllerScreenState {
  Future<void> _handleCustomerLogin() async {
    final cName = _clientNameCtrl.text.trim();
    final mNum = _meterNumCtrl.text.trim();
    final p = _passCtrl.text;

    if (cName.isEmpty || mNum.isEmpty || p.isEmpty) {
      _showSnack('يرجى إدخال اسم العميل، رقم العداد، وكلمة المرور.',
          isError: true);
      return;
    }
    final lock = _lockFor('c:$mNum');
    if (lock.isLocked) {
      _showSnack(_lockedMsg(lock), isError: true);
      return;
    }
    if (!await _serverLogin(
        type: 'client', password: p, meterNumber: mNum, clientName: cName)) {
      return;
    }
    _lastLoginPassword = p;

    MeterRecord? matchedMeter;
    for (final m in _store.meters) {
      if (m.meterNumber.trim() == mNum &&
          normalizeArabicName(m.clientName) == normalizeArabicName(cName) &&
          PasswordSecurityUtil.verifyPassword(p, m.password)) {
        matchedMeter = m;
        break;
      }
    }

    if (matchedMeter == null) {
      await _recordFailedAttempt('عميل: $cName / $mNum', key: 'c:$mNum');
      return;
    }

    lock.failedAttempts = 0;
    lock.escalationLevel = 0;
    lock.lockedUntil = null;
    // ترقية كلمة المرور القديمة (نص أو تشفير قديم) إلى التشفير الحالي القوي
    if (PasswordSecurityUtil.needsUpgrade(matchedMeter.password)) {
      matchedMeter.password = PasswordSecurityUtil.hashPassword(p);
    }
    await _saveStore(persistOnly: true);
    await _persistRememberedLogin(cName, mNum);

    final session = SessionInfo(
      role: UserRoleType.client,
      displayName: matchedMeter.clientName,
      username: matchedMeter.meterUsername,
      clientMeter: matchedMeter,
    );

    if (_changePassAfterAuth) {
      final newPass = await _promptNewPassword(session.displayName);
      if (newPass != null &&
          newPass != p &&
          clientPasswordProblem(newPass,
                  meterNumber: matchedMeter.meterNumber, phone: matchedMeter.phone) ==
              null) {
        matchedMeter.password = PasswordSecurityUtil.hashPassword(newPass);
        matchedMeter.passwordChanged = true;
        _sync?.send('change_password', {'oldPassword': p, 'newPassword': newPass});
        _addLog(
          category: 'password',
          monthKey: _selectedMonthFilter,
          title: 'تغيير كلمة المرور بعد التحقق',
          details:
              'قام العميل (${matchedMeter.clientName} - عداد ${matchedMeter.meterNumber}) بتغيير كلمة المرور وحفظها.',
          actor: matchedMeter.clientName,
        );
        await _saveStore();
      }
    }

    _passCtrl.clear();
    setState(() {
      _session = session;
      _focusedMeter = null;
      _lastBackPressAt = null;
      _navIndex = 0;
    });

    _showSnack('مرحبا ${session.displayName} ${utcGreeting()}');

    await _enforcePasswordChange();
  }

  void _addSecurityEvent({
    required String eventType,
    required String description,
    String deviceInfo = 'الجهاز الحالي (Android)',
  }) {
    _store.securityEvents.insert(
      0,
      SecurityEventLog(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        eventType: eventType,
        description: description,
        deviceInfo: deviceInfo,
        timestamp: formatFullTimestamp(DateTime.now()),
      ),
    );
  }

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

  Future<void> _openEmployeeSwipeLogin({String prefillUser = '', String prefillPass = ''}) async {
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
    String? errorMsg;
    bool submitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isLockedNow = _store.securityLock.isLocked;
          return Padding(
            padding: EdgeInsets.only(
              left: 18,
              right: 18,
              top: 18,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.badge_outlined, color: Color(0xFF0E6BA8)),
                    SizedBox(width: 8),
                    Text(
                      'دخول الموظف (محصّل)',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: DawadiyaColors.text,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'أدخل اسم المستخدم (عربي أو إنجليزي أو كلاهما مع أرقام ورموز) وكلمة المرور.',
                  style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
                ),
                const SizedBox(height: 14),
                if (isLockedNow)
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: DawadiyaColors.tint(const Color(0xFFFFEDEA)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFB3261E)),
                    ),
                    child: Text(
                      'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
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
                  decoration: const InputDecoration(
                    labelText: 'اسم المستخدم',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  enabled: !isLockedNow,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور',
                    prefixIcon: Icon(Icons.lock_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorMsg!,
                    style: const TextStyle(
                      color: Color(0xFFB3261E),
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: (submitting || isLockedNow)
                      ? null
                      : () async {
                          setLocal(() {
                            submitting = true;
                            errorMsg = null;
                          });
                          await _loadStore();
                          final u = userCtrl.text.trim();
                          final p = passCtrl.text;
                          _lastLoginPassword = p;
                          final sLock = _lockFor('s:$u');
                          if (sLock.isLocked) {
                            setLocal(() {
                              submitting = false;
                              errorMsg = _lockedMsg(sLock);
                            });
                            return;
                          }

                          if (!isValidMultilingualUsername(u) || p.isEmpty) {
                            setLocal(() {
                              submitting = false;
                              errorMsg = 'يرجى إدخال اسم مستخدم صحيح وكلمة المرور.';
                            });
                            return;
                          }
                          if (!await _serverLogin(
                              type: 'staff',
                              password: p,
                              username: u,
                              onError: (m) => setLocal(() {
                                    submitting = false;
                                    errorMsg = m;
                                  }))) {
                            return;
                          }

                          StaffAccount? matchedStaff;
                          for (final st in _store.staffAccounts) {
                            if (st.username.trim() == u &&
                                PasswordSecurityUtil.verifyPassword(
                                    p, st.password)) {
                              matchedStaff = st;
                              break;
                            }
                          }

                          if (matchedStaff == null) {
                            await _recordFailedAttempt('موظف: $u', key: 's:$u');
                            setLocal(() {
                              submitting = false;
                              errorMsg = sLock.isLocked
                                  ? _lockedMsg(sLock)
                                  : 'بيانات دخول الموظف غير صحيحة أو غير مسجلة.';
                            });
                            return;
                          }

                          if (!matchedStaff.isActive) {
                            setLocal(() {
                              submitting = false;
                              errorMsg =
                                  'تم إيقاف حساب هذا الموظف مؤقتاً من قبل المسؤول.';
                            });
                            return;
                          }

                          sLock.failedAttempts = 0;
                          sLock.escalationLevel = 0;
                          sLock.lockedUntil = null;
                          if (PasswordSecurityUtil.needsUpgrade(matchedStaff.password)) {
                            matchedStaff.password = PasswordSecurityUtil.hashPassword(p);
                          }
                          _addLog(
                            category: 'staff_ops',
                            monthKey: _selectedMonthFilter,
                            title: 'تسجيل دخول موظف (محصّل)',
                            details:
                                'دخول الموظف: ${matchedStaff.name} (${matchedStaff.username}) بوظيفة محصّل.',
                            actor: 'موظف: ${matchedStaff.name}',
                          );
                          await _saveStore(persistOnly: true);

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (!mounted) return;
                          setState(() {
                            _session = SessionInfo(
                              role: UserRoleType.staff,
                              displayName: matchedStaff!.name.trim().isNotEmpty
                                  ? matchedStaff.name.trim()
                                  : matchedStaff.username.trim(),
                              username: matchedStaff.username.trim(),
                              staffAccount: matchedStaff,
                            );
                            _focusedMeter = null;
                            _lastBackPressAt = null;
                            _navIndex = 0;
                          });
                          _showSnack(
                            'مرحبا ${_session!.displayName} (محصّل) ${utcGreeting()}',
                          );
                          await _enforcePasswordChange();
                        },
                  icon: const Icon(Icons.login),
                  label: const Text('دخول إلى واجهة الموظف'),
                ),
              ],
            ),
          );
        },
      ),
    );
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

  Future<void> _openForgotPasswordEmailDialog() async {
    if (_serverMode) {
      await _openForgotPasswordServer();
      return;
    }
    if (_store.securityLock.isLocked) {
      _showSnack(
        'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final accountCtrl = TextEditingController(text: _meterNumCtrl.text.trim());
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل كلمة المرور عبر البريد الإلكتروني'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: accountCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم المستخدم أو رقم العداد',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني المسجل للعميل',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'رقم الجوال المسجل (للتحقق)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newPassCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور الجديدة',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final acc = accountCtrl.text.trim();
              final mail = emailCtrl.text.trim().toLowerCase();
              final np = newPassCtrl.text.trim();
              if (acc.isEmpty || mail.isEmpty || np.isEmpty) {
                _showSnack(
                  'أدخل اسم المستخدم/العداد، البريد الإلكتروني، وكلمة المرور الجديدة.',
                  isError: true,
                );
                return;
              }
              final fLock = _lockFor('f:$acc');
              if (fLock.isLocked) {
                _showSnack(_lockedMsg(fLock), isError: true);
                return;
              }
              final phone = phoneCtrl.text.trim();
              MeterRecord? target;
              for (final m in _store.meters) {
                final idMatch = m.meterUsername == acc || m.meterNumber == acc;
                final mailMatch = m.email.trim().isNotEmpty &&
                    m.email.trim().toLowerCase() == mail;
                // إذا كان للعميل رقم جوال مسجل فيجب أن يطابق (تحقق إضافي)
                final phoneMatch = m.phone.trim().isEmpty || m.phone.trim() == phone;
                if (idMatch && mailMatch && phoneMatch) {
                  target = m;
                  break;
                }
              }
              if (target == null) {
                await _recordFailedAttempt('استعادة كلمة مرور: $acc', key: 'f:$acc');
                _showSnack(
                  'البيانات غير مطابقة لحساب مسجل (رقم العداد، البريد، والجوال).',
                  isError: true,
                );
                return;
              }
              final rule = clientPasswordProblem(np,
                  meterNumber: target.meterNumber, phone: target.phone);
              if (rule != null) {
                _showSnack(rule, isError: true);
                return;
              }
              target.password = PasswordSecurityUtil.hashPassword(np);
              target.passwordChanged = true;
              _addLog(
                category: 'password',
                monthKey: _selectedMonthFilter,
                title: 'تعديل كلمة المرور عبر البريد الإلكتروني',
                details:
                    'تم تحديث كلمة مرور العميل (${target.clientName} - عداد ${target.meterNumber}) عبر البريد الإلكتروني (${target.email}).',
                actor: target.clientName,
              );
              await _saveStore();
              if (mounted) Navigator.pop(ctx);
              _showSnack(
                'تم تعديل كلمة المرور بنجاح عبر البريد الإلكتروني. يمكنك تسجيل الدخول الآن.',
              );
            },
            child: const Text('تحديث كلمة المرور'),
          ),
        ],
      ),
    );
  }

  Future<String?> _promptNewPassword(String userLabel) async {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('تغيير كلمة المرور — $userLabel'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'كلمة المرور الجديدة',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}
