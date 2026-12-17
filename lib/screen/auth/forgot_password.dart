// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// نسيت كلمة المرور
extension _ForgotPasswordPart on _DawadiyaControllerScreenState {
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
