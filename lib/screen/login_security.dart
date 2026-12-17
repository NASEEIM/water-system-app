// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _LoginSecurityPart on _DawadiyaControllerScreenState {
  String _bioKey(SessionInfo s) {
    switch (s.role) {
      case UserRoleType.client:
        return 'c:${s.clientMeter?.meterNumber ?? s.username}';
      case UserRoleType.staff:
        return 's:${s.username.trim().toLowerCase()}';
      default:
        return 'a:${s.username.trim().toLowerCase()}';
    }
  }

  Future<void> _refreshBioAccounts() async {
    final list = await BiometricLogin.accounts();
    if (mounted) setState(() => _bioAccounts = list);
  }

  /// بعد الدخول: رمز الاستعادة (لو ما عنده) ثم عرض البصمة (لو الجوال يدعمها)
  Future<void> _afterLoginSecurity() async {
    final s = _session;
    final pass = _lastLoginPassword;
    if (s == null || pass == null || !mounted) return;
    final key = _bioKey(s);
    // نفس الحساب؟ (الجلسة تتجدد مع كل مزامنة، فنقارن بالحساب مو بالنسخة)
    bool sameAccount() => _session != null && _bioKey(_session!) == key;
    await BiometricLogin.passwordUsed(key, pass);
    final sync = _sync;
    final linked = sync != null && sync.loggedIn;
    if (linked && !_recoveryOffered) {
      final needs = s.role == UserRoleType.client
          ? (s.clientMeter?.recoveryCode ?? '').isEmpty
          : s.isOwner && _store.ownerRecoveryCode.isEmpty;
      if (needs) {
        _recoveryOffered = true;
        await _promptRecoveryCode(password: pass, fromLogin: true);
      }
    }
    if (_bioOffered || !mounted || !sameAccount()) return;
    _bioOffered = true;
    if (await BiometricLogin.find(key) != null) return;
    if (await BiometricLogin.problem() != null) return; // الجوال ما يدعمها: ما نزعجه
    if (!mounted || !sameAccount()) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.fingerprint, size: 44, color: DawadiyaColors.blue),
        title: const Text('تبي تدخل بالبصمة المرة الجاية؟'),
        content: const Text('دخول سريع بدون ما تكتب كلمة المرور. '
            'تقدر توقفها أي وقت من «الخصوصية والأمان».'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تفعيل')),
        ],
      ),
    );
    if (yes == true && sameAccount()) await _enableBiometric(_session!, pass);
  }

  /// يفعّل البصمة لهذا الحساب على هذا الجوال
  Future<bool> _enableBiometric(SessionInfo s, String pass) async {
    final why = await BiometricLogin.problem();
    if (why != null) {
      _showSnack(why, isError: true);
      return false;
    }
    if (!await BiometricLogin.authenticate('أكّد بصمتك لتفعيل الدخول السريع')) {
      if (BiometricLogin.lastError.isNotEmpty) _showSnack(BiometricLogin.lastError, isError: true);
      return false;
    }
    await BiometricLogin.upsert(BiometricAccount(
      key: _bioKey(s),
      type: s.role == UserRoleType.client
          ? 'client'
          : s.role == UserRoleType.staff
              ? 'staff'
              : 'admin',
      label: s.role == UserRoleType.client
          ? '${s.displayName} (عداد ${s.clientMeter?.meterNumber ?? ''})'
          : s.isOwner
              ? 'المالك'
              : s.displayName,
      username: s.username,
      meterNumber: s.clientMeter?.meterNumber ?? '',
      clientName: s.clientMeter?.clientName ?? '',
      password: pass,
      lastPasswordAt: DateTime.now().toIso8601String(),
      isOwner: s.isOwner,
    ));
    await _refreshBioAccounts();
    _showSnack('تم تفعيل الدخول بالبصمة ✅');
    return true;
  }

  /// كلمة المرور الحالية محفوظة على الجوال (مشفّرة) بعد آخر دخول؟
  bool _checkOwnPassword(SessionInfo s, String p) {
    String hash = '';
    switch (s.role) {
      case UserRoleType.client:
        hash = s.clientMeter?.password ?? '';
      case UserRoleType.staff:
        hash = s.staffAccount?.password ?? '';
      case UserRoleType.admin:
        hash = s.adminAccount?.password ?? _store.adminPassword;
      case UserRoleType.none:
        hash = '';
    }
    return hash.isNotEmpty && PasswordSecurityUtil.verifyPassword(p, hash);
  }

  /// مفتاح «الدخول بالبصمة» في الخصوصية والأمان (لكل الحسابات)
  Widget _biometricTile(StateSetter setLocal) {
    final s = _session;
    if (s == null) return const SizedBox.shrink();
    final key = _bioKey(s);
    return FutureBuilder<BiometricAccount?>(
      future: BiometricLogin.find(key),
      builder: (ctx, snap) {
        final on = snap.data != null;
        return GlassCard(
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.fingerprint, color: DawadiyaColors.blue, size: 30),
            title: Text('الدخول بالبصمة',
                style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
            subtitle: Text(on ? 'مفعّل على هذا الجوال' : 'دخول سريع بدون كتابة كلمة المرور',
                style: const TextStyle(fontSize: 12.5)),
            value: on,
            onChanged: (v) async {
              if (!v) {
                await BiometricLogin.remove(key);
                await _refreshBioAccounts();
                setLocal(() {});
                _showSnack('تم إيقاف الدخول بالبصمة.');
                return;
              }
              var pass = _lastLoginPassword ?? '';
              if (pass.isEmpty || !_checkOwnPassword(s, pass)) {
                final ctrl = TextEditingController();
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('تفعيل البصمة'),
                    content: TextField(
                      controller: ctrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                          labelText: 'كلمة المرور الحالية', border: OutlineInputBorder()),
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
                      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('متابعة')),
                    ],
                  ),
                );
                if (ok != true) return;
                pass = ctrl.text;
                if (!_checkOwnPassword(s, pass)) {
                  _showSnack('كلمة المرور غير صحيحة.', isError: true);
                  return;
                }
              }
              await _enableBiometric(s, pass);
              setLocal(() {});
            },
          ),
        );
      },
    );
  }

  /// الخصوصية والأمان للعميل والموظف
  Future<void> _openAccountSecurityPage(SessionInfo s) {
    final isClient = s.role == UserRoleType.client;
    final meter = s.clientMeter;
    final emailCtrl = TextEditingController(text: meter?.email ?? '');
    return _pushThemedPage('الخصوصية والأمان', 'حماية حسابك', (setLocal) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          SettingsTile(
            icon: Icons.lock,
            title: 'تغيير كلمة المرور',
            subtitle: 'يتطلب كلمة المرور الحالية',
            onTap: () => _openChangeOwnPasswordDialog(_session!),
          ),
          _biometricTile(setLocal),
          if (isClient && meter != null) ...[
            SettingsTile(
              icon: Icons.key_outlined,
              title: 'رمز الاستعادة',
              subtitle: meter.recoveryCode.isNotEmpty
                  ? 'مفعّل ✅ — تقدر تغيّره'
                  : 'غير مفعّل — يحميك لو نسيت كلمة المرور',
              onTap: () async {
                await _promptRecoveryCode();
                setLocal(() {});
              },
            ),
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'البريد الإلكتروني',
                      helperText: 'لاستعادة كلمة المرور (قريباً)',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () async {
                      final e = emailCtrl.text.trim();
                      if (e.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
                        _showSnack('البريد الإلكتروني غير صحيح.', isError: true);
                        return;
                      }
                      meter.email = e;
                      await _saveStore();
                      _showSnack('تم حفظ البريد.');
                    },
                    icon: const Icon(Icons.save),
                    label: const Text('حفظ البريد'),
                  ),
                ],
              ),
            ),
          ],
          if (!isClient)
            SettingsTile(
              icon: Icons.devices,
              title: 'الجلسات',
              subtitle: 'الجوالات المسجّل دخولها بحسابك',
              onTap: _openSessionsPage,
            ),
        ],
      );
    });
  }

  Future<void> _loginWithBiometric() async {
    await _refreshBioAccounts();
    if (_bioAccounts.isEmpty || !mounted) return;
    BiometricAccount? acc = _bioAccounts.length == 1 ? _bioAccounts.first : null;
    acc ??= await showModalBottomSheet<BiometricAccount>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text('اختر الحساب', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            for (final a in _bioAccounts)
              ListTile(
                leading: const Icon(Icons.fingerprint),
                title: Text(a.label),
                onTap: () => Navigator.pop(ctx, a),
                trailing: IconButton(
                  tooltip: 'إيقاف البصمة لهذا الحساب',
                  icon: const Icon(Icons.close),
                  onPressed: () async {
                    await BiometricLogin.remove(a.key);
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _refreshBioAccounts();
                    _showSnack('تم إيقاف البصمة لـ ${a.label}.');
                  },
                ),
              ),
          ],
        ),
      ),
    );
    if (acc == null || !mounted) return;
    if (acc.needsPassword) {
      _showSnack('المالك يدخل بكلمة المرور مرة كل 7 أيام.');
      await _openAdminLoginSheet(prefillUser: acc.username);
      return;
    }
    if (!await BiometricLogin.authenticate('الدخول إلى مياه الداودية')) {
      if (BiometricLogin.lastError.isNotEmpty) _showSnack(BiometricLogin.lastError, isError: true);
      return;
    }
    if (!mounted) return;
    switch (acc.type) {
      case 'client':
        _clientNameCtrl.text = acc.clientName;
        _meterNumCtrl.text = acc.meterNumber;
        _passCtrl.text = acc.password;
        await _handleCustomerLogin();
        if (_session == null && mounted) {
          // الكلمة المحفوظة قديمة (تغيّرت من جوال ثاني أو أعطاه المسؤول كلمة مؤقتة)
          _passCtrl.clear();
          _showSnack('يمكن كلمة المرور تغيّرت. اكتب الكلمة الجديدة وسجّل دخول، والبصمة تتحدث تلقائياً.',
              isError: true);
        }
      case 'staff':
        await _openEmployeeSwipeLogin(prefillUser: acc.username, prefillPass: acc.password);
      default:
        await _openAdminLoginSheet(prefillUser: acc.username, prefillPass: acc.password);
    }
  }

  /// رمز الاستعادة (6 أرقام) للعميل والمالك
  Future<void> _promptRecoveryCode({String? password, bool fromLogin = false}) async {
    final s = _session;
    final sync = _sync;
    if (s == null || sync == null || !sync.loggedIn) {
      _showSnack('رمز الاستعادة يحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    final passCtrl = TextEditingController(text: password ?? '');
    final codeCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? err;
    final saved = await showDialog<String>(
      context: context,
      barrierDismissible: !fromLogin,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          icon: const Icon(Icons.key, size: 38, color: DawadiyaColors.blue),
          title: const Text('رمز الاستعادة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'اختر 6 أرقام تحفظها عندك (اكتبها في ورقة). لو نسيت كلمة المرور، '
                  'تقدر تسوي كلمة جديدة بنفسك بهذا الرمز.',
                  style: TextStyle(fontSize: 13.5),
                ),
                const SizedBox(height: 12),
                if (password == null) ...[
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                        labelText: 'كلمة المرور الحالية', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                ],
                TextField(
                  controller: codeCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رمز الاستعادة (6 أرقام)', border: OutlineInputBorder()),
                ),
                TextField(
                  controller: confirmCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'أعد كتابة الرمز', border: OutlineInputBorder()),
                ),
                if (err != null) Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(fromLogin ? 'لاحقاً' : 'إلغاء')),
            FilledButton(
              onPressed: () {
                final code = codeCtrl.text.trim();
                final problem = recoveryCodeProblem(code);
                if (problem != null) {
                  setD(() => err = problem);
                  return;
                }
                if (code != confirmCtrl.text.trim()) {
                  setD(() => err = 'الرمزين مو متطابقين.');
                  return;
                }
                if (passCtrl.text.isEmpty) {
                  setD(() => err = 'اكتب كلمة المرور الحالية.');
                  return;
                }
                Navigator.pop(ctx, code);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (saved == null) return;
    final err2 = await sync.sendNow('set_recovery_code', {'code': saved, 'password': passCtrl.text});
    if (err2 != null) {
      _showSnack(err2, isError: true);
      return;
    }
    if (s.role == UserRoleType.client) {
      s.clientMeter?.recoveryCode = 'SET';
    } else {
      _store.ownerRecoveryCode = 'SET';
    }
    await _saveStore(persistOnly: true);
    if (mounted) setState(() {});
    _showSnack('تم حفظ رمز الاستعادة ✅ احفظه في مكان آمن.');
  }

  /// نسيت كلمة المرور (مع السيرفر): رمز الاستعادة، أو طلب للمسؤول
  Future<void> _openForgotPasswordServer() async {
    final sync = _sync;
    if (sync == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text('نسيت كلمة المرور',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            ListTile(
              leading: const Icon(Icons.key),
              title: const Text('عندي رمز استعادة'),
              subtitle: const Text('تسوي كلمة جديدة على طول'),
              onTap: () => Navigator.pop(ctx, 'code'),
            ),
            ListTile(
              leading: const Icon(Icons.alternate_email),
              title: const Text('أرسل لي كود على بريدي'),
              subtitle: const Text('لو أكّدت بريدك في التطبيق قبل'),
              onTap: () => Navigator.pop(ctx, 'email'),
            ),
            ListTile(
              leading: const Icon(Icons.support_agent),
              title: const Text('ما عندي رمز'),
              subtitle: const Text('يوصل طلب للمسؤول، يتأكد منك ويعطيك كلمة مؤقتة'),
              onTap: () => Navigator.pop(ctx, 'request'),
            ),
            ListTile(
              leading: const Icon(Icons.admin_panel_settings),
              title: const Text('أنا المالك وعندي رمز استعادة'),
              onTap: () => Navigator.pop(ctx, 'owner'),
            ),
            const ListTile(
              leading: Icon(Icons.badge_outlined),
              title: Text('موظف أو مسؤول؟'),
              subtitle: Text('كلّم المالك أو المسؤول يعطيك كلمة مؤقتة.'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final nameCtrl = TextEditingController(text: _clientNameCtrl.text.trim());
    final numCtrl = TextEditingController(text: _meterNumCtrl.text.trim());
    final userCtrl = TextEditingController(text: choice == 'owner' ? _store.adminUsername : '');
    final codeCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String? err;
    var busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          void fail(String m) => setD(() {
                busy = false;
                err = m;
              });

          Future<void> submit() async {
            setD(() {
              busy = true;
              err = null;
            });
            ApiResponse r;
            if (choice == 'request') {
              if (nameCtrl.text.trim().isEmpty || numCtrl.text.trim().isEmpty) {
                fail('اكتب الاسم ورقم العداد.');
                return;
              }
              r = await sync.api.forgot({
                'meterNumber': numCtrl.text.trim(),
                'clientName': nameCtrl.text.trim(),
                'phone': phoneCtrl.text.trim(),
                'note': noteCtrl.text.trim(),
              });
            } else {
              final np = newCtrl.text.trim();
              if (np != confirmCtrl.text.trim()) {
                fail('كلمتا المرور غير متطابقتين.');
                return;
              }
              final rule = choice == 'owner'
                  ? staffPasswordProblem(np)
                  : clientPasswordProblem(np, meterNumber: numCtrl.text.trim());
              if (rule != null) {
                fail(rule);
                return;
              }
              r = await sync.api.recover({
                'type': choice == 'owner' ? 'owner' : 'client',
                'meterNumber': numCtrl.text.trim(),
                'clientName': nameCtrl.text.trim(),
                'username': userCtrl.text.trim(),
                'code': codeCtrl.text.trim(),
                'newPassword': np,
              });
            }
            if (!ctx.mounted) return;
            if (!r.ok) {
              fail(r.isNetworkError ? 'ما فيه اتصال بالسيرفر.' : r.error);
              return;
            }
            Navigator.pop(ctx);
            if (choice == 'request') {
              _showSnack('وصل طلبك للمسؤول ✅ بيتواصل معك ويعطيك كلمة مؤقتة.');
            } else {
              _showSnack('تم تغيير كلمة المرور ✅ ادخل بالكلمة الجديدة، وسوِّ رمز استعادة جديد.');
            }
          }

          return AlertDialog(
            title: Text(choice == 'request'
                ? 'طلب للمسؤول'
                : choice == 'email'
                    ? 'الاستعادة بالبريد'
                    : 'الاستعادة بالرمز'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (choice == 'owner')
                    TextField(
                        controller: userCtrl,
                        decoration: const InputDecoration(
                            labelText: 'اسم مستخدم المالك', border: OutlineInputBorder()))
                  else ...[
                    TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                            labelText: 'اسم العميل', border: OutlineInputBorder())),
                    const SizedBox(height: 8),
                    TextField(
                        controller: numCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'رقم العداد', border: OutlineInputBorder())),
                  ],
                  const SizedBox(height: 8),
                  if (choice == 'request') ...[
                    TextField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                            labelText: 'رقم جوال نتواصل معك عليه', border: OutlineInputBorder())),
                    const SizedBox(height: 8),
                    TextField(
                        controller: noteCtrl,
                        decoration: const InputDecoration(
                            labelText: 'ملاحظة (اختياري)', border: OutlineInputBorder())),
                  ] else ...[
                    if (choice == 'email')
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          icon: const Icon(Icons.send),
                          label: const Text('أرسل الكود على بريدي'),
                          onPressed: busy
                              ? null
                              : () async {
                                  if (nameCtrl.text.trim().isEmpty || numCtrl.text.trim().isEmpty) {
                                    setD(() => err = 'اكتب الاسم ورقم العداد أول.');
                                    return;
                                  }
                                  setD(() {
                                    busy = true;
                                    err = null;
                                  });
                                  final r = await sync.api.emailReset({
                                    'meterNumber': numCtrl.text.trim(),
                                    'clientName': nameCtrl.text.trim(),
                                  });
                                  setD(() {
                                    busy = false;
                                    err = r.ok
                                        ? null
                                        : (r.isNetworkError ? 'ما فيه اتصال بالسيرفر.' : r.error);
                                  });
                                  if (r.ok) {
                                    _showSnack('لو بريدك مؤكد، وصلك كود الحين (شوف الرسائل غير المرغوبة).');
                                  }
                                },
                        ),
                      ),
                    TextField(
                        controller: codeCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: InputDecoration(
                            labelText: choice == 'email' ? 'الكود اللي وصلك على البريد' : 'رمز الاستعادة',
                            border: const OutlineInputBorder())),
                    TextField(
                        controller: newCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: 'كلمة المرور الجديدة', border: OutlineInputBorder())),
                    const SizedBox(height: 8),
                    TextField(
                        controller: confirmCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: 'أعد كتابة الكلمة', border: OutlineInputBorder())),
                  ],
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
                onPressed: busy ? null : submit,
                child: Text(choice == 'request' ? 'إرسال الطلب' : 'تغيير كلمة المرور'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ======================================================== البلاغات
}
