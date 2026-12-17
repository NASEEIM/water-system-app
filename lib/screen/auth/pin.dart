// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// رمز التحقق (إجباري للمالك، اختياري للباقي)
extension _PinPart on _DawadiyaControllerScreenState {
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
