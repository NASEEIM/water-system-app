// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _StoreCorePart on _DawadiyaControllerScreenState {
  List<String> _collectKnownMonths({bool includeNextYearAfterDecember = false}) {
    final extra = <String>[
      _selectedMonthFilter,
      _revenueSpecificMonth,
      _auditMonthFilter,
      for (final m in _store.meters) ...[
        ...m.billedMonths,
        ...m.paidMonths,
        ...m.customMonthAmounts.keys,
        ...m.monthPreviousReadings.keys,
        ...m.monthCurrentReadings.keys,
        m.createdMonth,
      ],
      for (final e in _store.maintenanceExpenses) e.monthKey,
      for (final l in _store.logs) l.monthKey,
    ];
    return availableMonthsSequence(
      maxYear: 2026,
      extraMonths: extra,
      includeNextYearAfterDecember: includeNextYearAfterDecember,
    );
  }

  Future<void> _loadStore() async {
    // البيانات محفوظة مشفّرة (وتُنقل البيانات القديمة غير المشفّرة تلقائياً)
    final raw = await SecureDataStore.read(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _store = DawadiyaStore.fromJson(decoded);
        for (final m in _store.meters) {
          m.normalizeMonthsSequence();
        }
      } catch (_) {
        _store = DawadiyaStore();
      }
      _store.ensureOwnerAndDefaultAdmin();
      // القفل الشامل القديم لم يعد مستخدماً (القفل الآن لكل حساب)
      _store.securityLock.lockedUntil = null;
      _store.securityLock.failedAttempts = 0;
    } else {
      _store.ensureOwnerAndDefaultAdmin();
      _addLog(
        category: 'general',
        monthKey: 'ديسمبر 2026',
        title: 'تهيئة نظام الداودية (2026)',
        details:
            'تم تهيئة نظام الداودية لعام 2026 مع الحفظ المحلي وإدارة المسؤول والموظفين والعملاء وسجل الرقابة.',
        actor: 'النظام',
      );
      await _saveStore(persistOnly: true);
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _saveStore({bool persistOnly = false}) async {
    for (final m in _store.meters) {
      m.normalizeMonthsSequence();
    }
    await SecureDataStore.write(_storageKey, jsonEncode(_store.toJson()));
    if (!persistOnly && mounted) {
      setState(() {});
    }
    // إرسال التعديلات غير المالية للسيرفر (إن كان الربط مفعّلاً)
    if (!persistOnly) _sync?.afterLocalSave();
  }

  /// دخول عبر السيرفر. يرجع true إذا يكمل الدخول المحلي بعده
  /// (نجح السيرفر، أو ما فيه اتصال فنكمل بالبيانات المحفوظة على الجوال).
  Future<bool> _serverLogin({
    required String type,
    required String password,
    String username = '',
    String pin = '',
    String meterNumber = '',
    String clientName = '',
    void Function(String msg)? onError,
  }) async {
    final sync = _sync;
    if (sync == null || !sync.enabled) return true;
    _showSnack('جاري الاتصال بالسيرفر...');
    final r = await sync.login(
      type: type,
      password: password,
      username: username,
      pin: pin,
      meterNumber: meterNumber,
      clientName: clientName,
    );
    if (r.offline) {
      _showSnack('لا يوجد اتصال بالسيرفر — دخول بالبيانات المحفوظة على الجوال.');
      return true;
    }
    if (r.error != null) {
      final who = type == 'client'
          ? 'عميل (عداد $meterNumber)'
          : type == 'staff'
              ? 'موظف «$username»'
              : 'مسؤول «$username»';
      _addSecurityEvent(
        eventType: r.error!.contains('إيقاف') ? 'إيقاف دخول مؤقت' : 'محاولة دخول فاشلة',
        description: 'محاولة دخول فاشلة لحساب $who من هذا الجوال: ${r.error}',
      );
      await _saveStore(persistOnly: true);
      if (onError != null) {
        onError(r.error!);
      } else {
        _showSnack(r.error!, isError: true);
      }
      return false;
    }
    // نجح السيرفر: نثبّت كلمة المرور محلياً ليكمل الدخول بنفس خطوات التطبيق
    final hash = PasswordSecurityUtil.hashPassword(password);
    if (type == 'client') {
      for (final m in _store.meters) {
        if (m.meterNumber.trim() == meterNumber) m.password = hash;
      }
    } else if (type == 'staff') {
      for (final st in _store.staffAccounts) {
        if (st.username.trim().toLowerCase() == username.toLowerCase()) st.password = hash;
      }
    } else if (sync.role == 'owner') {
      _store.adminPassword = hash;
      if (pin.isNotEmpty) _store.adminTwoFactorPin = PasswordSecurityUtil.hashPassword(pin);
    } else {
      for (final a in _store.adminAccounts) {
        if (a.username.trim().toLowerCase() == username.toLowerCase()) a.password = hash;
      }
    }
    await _saveStore(persistOnly: true);
    return true;
  }

  /// بعد مسح بيانات التجربة: نشيل سجلات العملاء والعدادات والمحافظ
  void _clearTestLogs() {
    const meterCats = {
      'meter_add', 'meter_archive', 'meter_edit', 'meter_replace', 'payment', 'wallet_recharge'
    };
    _store.logs.removeWhere((e) =>
        meterCats.contains(e.category) ||
        _isAdminOwnPasswordLog(e) ||
        (e.category == 'password' &&
            !(e.actor == 'المالك' || e.actor.startsWith('المسؤول') || e.actor.startsWith('موظف'))));
  }

  void _addLog({
    required String category,
    required String monthKey,
    required String title,
    required String details,
    required String actor,
  }) {
    _store.logs.insert(
      0,
      AuditLogEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        category: category,
        monthKey: monthKey,
        title: title,
        details: details,
        actor: actor,
        timestamp: formatFullTimestamp(DateTime.now()),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60);
    final secs = d.inSeconds.remainder(60);
    if (hours > 0) {
      return '$hours ساعة و $mins دقيقة و $secs ثانية';
    }
    return '$mins دقيقة و $secs ثانية';
  }

  Duration _lockDurationForLevel(int level) {
    switch (level) {
      case 1:
        return const Duration(minutes: 30);
      case 2:
        return const Duration(minutes: 60);
      case 3:
        return const Duration(hours: 12);
      default:
        return const Duration(hours: 24);
    }
  }

  SecurityLockState _lockFor(String key) => _store.accountLocks
      .putIfAbsent(key.trim().toLowerCase(), () => SecurityLockState());

  String _lockedMsg(SecurityLockState l) =>
      'تم إيقاف الدخول لهذا الحساب مؤقتاً بسبب محاولات خاطئة. الوقت المتبقي: ${_formatDuration(l.remainingLock)}';

  /// محاولة فاشلة: القفل يخص هذا الحساب فقط (لا يتأثر باقي المستخدمين)
  Future<void> _recordFailedAttempt(String label, {required String key}) async {
    final lock = _lockFor(key);
    lock.failedAttempts += 1;
    if (lock.failedAttempts < 5) {
      final remaining = 5 - lock.failedAttempts;
      await _saveStore(persistOnly: true);
      _showSnack(
        'بيانات الدخول غير صحيحة. متبقي $remaining محاولات قبل إيقاف الدخول لهذا الحساب مؤقتاً.',
        isError: true,
      );
    } else {
      lock.escalationLevel = (lock.escalationLevel + 1).clamp(1, 4);
      final dur = _lockDurationForLevel(lock.escalationLevel);
      lock.lockedUntil = DateTime.now().add(dur);
      lock.failedAttempts = 0;
      _addSecurityEvent(
        eventType: 'إيقاف مؤقت لحساب',
        description:
            'تجاوز المحاولات الخاطئة للحساب "$label" (المستوى ${lock.escalationLevel})، وأوقف الدخول له ${_formatDuration(dur)}.',
      );
      await _saveStore(persistOnly: true);
      _showSnack(_lockedMsg(lock), isError: true);
    }
  }
}
