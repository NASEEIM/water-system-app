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
    await BiometricLogin.passwordUsed(_bioKey(s), pass);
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
    if (!_bioOffered && mounted && _session == s) {
      _bioOffered = true;
      final key = _bioKey(s);
      if (await BiometricLogin.find(key) == null && await BiometricLogin.available()) {
        if (!mounted) return;
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.fingerprint, size: 44, color: DawadiyaColors.blue),
            title: const Text('تبي تدخل بالبصمة المرة الجاية؟'),
            content: const Text(
                'دخول سريع بدون ما تكتب كلمة المرور. فعّلها بس إذا محد غيرك يعرف رمز قفل جوالك.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تفعيل')),
            ],
          ),
        );
        if (yes == true && await BiometricLogin.authenticate('أكّد بصمتك لتفعيل الدخول السريع')) {
          await BiometricLogin.upsert(BiometricAccount(
            key: key,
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
        }
      }
    }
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
    if (!await BiometricLogin.authenticate('الدخول إلى مياه الداودية')) return;
    if (!mounted) return;
    switch (acc.type) {
      case 'client':
        _clientNameCtrl.text = acc.clientName;
        _meterNumCtrl.text = acc.meterNumber;
        _passCtrl.text = acc.password;
        await _handleCustomerLogin();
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
            title: Text(choice == 'request' ? 'طلب للمسؤول' : 'الاستعادة بالرمز'),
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
                    TextField(
                        controller: codeCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: const InputDecoration(
                            labelText: 'رمز الاستعادة', border: OutlineInputBorder())),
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
