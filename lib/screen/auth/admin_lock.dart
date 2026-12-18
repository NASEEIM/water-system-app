// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// قفل المسؤول والمالك: لما يرجع للتطبيق بعد ما صغّره يفتح بالبصمة أو رمز الجوال.
/// العميل والموظف ما ينقفلون (قرار المالك). ولو تعطّلت البصمة ورمز الجوال:
/// «الدخول بكلمة المرور» يسجل خروج ويرجعه لشاشة الدخول، فما ينقفل برّا حسابه أبداً.
extension _AdminLockPart on _DawadiyaControllerScreenState {
  /// أقل مدة تصغير قبل القفل (عشان اختيار صورة أو الرد على رسالة سريعة ما يقفل)
  static const _lockAfter = Duration(seconds: 60);

  Future<void> _maybeLockAdmin(DateTime? pausedAt) async {
    if (_adminLocked || pausedAt == null || !isMobileDevice) return;
    if (_session?.role != UserRoleType.admin) return;
    if (DateTime.now().difference(pausedAt) < _lockAfter) return;
    // جوال بدون بصمة ولا رمز قفل: ما نقدر نقفل (ما فيه شي يفتح فيه)
    if (!await BiometricLogin.deviceCanLock()) return;
    if (!mounted) return;
    setState(() => _adminLocked = true);
    await _unlockAdmin();
  }

  Future<void> _unlockAdmin() async {
    if (_unlocking) return;
    _unlocking = true;
    try {
      final ok = await BiometricLogin.authenticate('افتح تطبيق مياه الداودية');
      if (ok && mounted) setState(() => _adminLocked = false);
    } finally {
      _unlocking = false;
    }
  }

  Widget _adminLockScreen() {
    return Scaffold(
      body: RoyalBackground(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_rounded, size: 72, color: Colors.white),
                  const SizedBox(height: 14),
                  const Text('التطبيق مقفل',
                      style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(_session?.displayName ?? '',
                      style: const TextStyle(color: Colors.white70, fontSize: 16)),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _unlockAdmin,
                      icon: const Icon(Icons.fingerprint),
                      label: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('افتح بالبصمة أو رمز الجوال', style: TextStyle(fontSize: 16)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () async {
                      setState(() => _adminLocked = false);
                      await _logout();
                      _showSnack('سجّل الدخول بكلمة المرور.');
                    },
                    child: const Text('الدخول بكلمة المرور بدلاً من ذلك',
                        style: TextStyle(color: Colors.white)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
