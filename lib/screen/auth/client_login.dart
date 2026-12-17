// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// دخول العميل وسجل أحداث الأمان
extension _ClientLoginPart on _DawadiyaControllerScreenState {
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

    final matchedMeter = await _matchAfterLogin<MeterRecord>(() {
      for (final m in _store.meters) {
        if (m.meterNumber.trim() == mNum &&
            normalizeArabicName(m.clientName) == normalizeArabicName(cName) &&
            PasswordSecurityUtil.verifyPassword(p, m.password)) {
          return m;
        }
      }
      return null;
    });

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
}
