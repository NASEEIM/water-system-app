// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// قلب البيانات: تحميل وحفظ المخزن والمزامنة مع السيرفر وتسجيل الدخول

extension _StoreCorePart on _DawadiyaControllerScreenState {
  List<String> _collectKnownMonths({bool includeNextYearAfterDecember = false}) {
    final extra = <String>[
      _selectedMonthFilter,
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
      maxYear: DateTime.now().year,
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
    // أول تشغيل: شاشة التحميل تبقى لين نرجّع الجلسة المحفوظة (ما تومض شاشة الدخول)
    if (mounted && _sync != null) {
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

  Future<void> _askNotificationsOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('notif_permission_asked') == true) return;
      await prefs.setBool('notif_permission_asked', true);
      await LocalNotify.requestPermission();
    } catch (_) {}
  }

  /// إشعار جديد من الإدارة (استلام مبلغ، شحن محفظة، فاتورة...) يطلع على الجوال
  /// مرة وحدة. أول مرة بعد التحديث نعلّم القديم كمقروء للجوال بدون ما نزعجه.
  Future<void> _popNewNotifications(MeterRecord meter) async {
    try {
      const key = 'notif_popped_ids';
      final prefs = await SharedPreferences.getInstance();
      final first = !prefs.containsKey(key);
      final seen = (prefs.getStringList(key) ?? const <String>[]).toSet();
      final fresh = [
        for (final n in meter.notifications)
          if (n['read'] != true && !seen.contains('${n['id']}')) n
      ];
      // لو إشعارات السيرفر شغّالة، هي توصل لحالها (ما نكررها)
      if (!first && !PushService.active) {
        for (var i = 0; i < fresh.length && i < 3; i++) {
          final n = fresh[i];
          await LocalNotify.show(LocalNotify.popBase + i, '${n['title'] ?? 'مياه الداودية'}',
              '${n['body'] ?? ''}');
        }
      }
      final ids = [
        for (final n in meter.notifications) '${n['id']}',
        ...seen,
      ].toSet().take(300).toList();
      await prefs.setStringList(key, ids);
    } catch (_) {}
  }

  /// يعيد جدولة تذكيرات الجوال بعد كل مزامنة (تطلع في وقتها حتى بدون نت)
  Future<void> _rescheduleReminders() async {
    final sync = _sync;
    final s = _session;
    if (sync == null || s == null) return;
    try {
      final now = DateTime.now();
      if (sync.role == 'client') {
        final meter = s.clientMeter;
        if (meter == null) return;
        final plan = ClientReminderPlan.build(
          now: now,
          unpaid: meter.totalUnpaidAmount,
          unpaidMonths: meter.unpaidMonths,
          upcoming: sync.upcoming,
          money: (v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2),
        );
        await LocalNotify.cancelGroup(LocalNotify.clientBase, size: 20);
        for (var i = 0; i < plan.length && i < 20; i++) {
          await LocalNotify.schedule(LocalNotify.clientBase + i, plan[i].title, plan[i].body, plan[i].when);
        }
        await _popNewNotifications(meter);
      } else {
        // تنبيه قبل ما تخلص مهلة العمل بدون نت (يوم للمحصّل، 3 ساعات للإدارة)
        final at = sync.lastOnlineAt;
        if (at == null) return;
        final end = at.add(ServerSync.offlineWindowFor(sync.role));
        final before = sync.role == 'staff' ? const Duration(days: 1) : const Duration(hours: 3);
        await LocalNotify.cancelGroup(LocalNotify.offlineBase, size: 5);
        await LocalNotify.schedule(
          LocalNotify.offlineBase,
          'شغّل النت',
          sync.role == 'staff'
              ? 'باقي يوم على مهلة العمل بدون نت. افتح النت عشان تنرسل القراءات المحفوظة.'
              : 'باقي 3 ساعات على مهلة العمل بدون نت. افتح النت عشان يتحدّث التطبيق.',
          end.subtract(before),
        );
      }
    } catch (_) {}
  }

  /// شغّال بدون نت الحين (الحساب مربوط بالسيرفر بس الاتصال مقطوع)
  bool get _isOfflineSession {
    final sync = _sync;
    return _session != null && sync != null && sync.enabled && sync.loggedIn && !sync.online;
  }

  /// العمليات المالية والحسابات والإعدادات تحتاج نت: يرجع true ويعلمه لو مقطوع
  bool _needsNet(String what) {
    if (!_isOfflineSession) return false;
    _showSnack('$what يحتاج إنترنت. بدون نت تقدر تشوف البيانات وتسجّل القراءات بس.',
        isError: true);
    return true;
  }

  String _offlineLeftText() {
    final left = _sync?.offlineLeft;
    if (left == null) return '';
    if (left.isNegative) return 'انتهت مهلة العمل بدون نت';
    if (left.inHours >= 48) return 'باقي ${left.inDays} يوم للعمل بدون نت';
    if (left.inHours >= 1) return 'باقي ${left.inHours} ساعة للعمل بدون نت';
    return 'باقي ${left.inMinutes.clamp(1, 59)} دقيقة للعمل بدون نت';
  }

  Widget _offlineBlockedPage(String what) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded, size: 54, color: Colors.white70),
              const SizedBox(height: 12),
              Text('$what تحتاج إنترنت',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text('بدون نت تقدر تشوف العدادات وتسجّل القراءات. شغّل النت وترجع لك.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
            ],
          ),
        ),
      );

  Widget _offlineBanner() {
    final sync = _sync!;
    final pending = sync.pending;
    final parts = <String>[
      if (sync.lastSyncAt.isNotEmpty) 'آخر تحديث: ${sync.lastSyncAt}',
      if (pending > 0) '$pending عملية تنتظر النت',
      _offlineLeftText(),
    ].where((e) => e.isNotEmpty).join(' • ');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E0),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF2C27B)),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, color: Color(0xFFB26A00), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              parts.isEmpty ? 'بدون نت' : 'بدون نت • $parts',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF7A4A00)),
            ),
          ),
          InkWell(
            onTap: () async {
              await sync.pull();
              if (mounted) setState(() {});
              if (!sync.online) _showSnack('لسا ما فيه نت.', isError: true);
            },
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.refresh_rounded, color: Color(0xFFB26A00), size: 20),
            ),
          ),
        ],
      ),
    );
  }

  /// يطابق الحساب بالبيانات المحفوظة. لو ما طابق والتحديث لسا يكمل بالخلفية
  /// (مثلاً كلمة المرور تغيّرت من جهاز ثاني) ننتظره ونطابق مرة ثانية.
  Future<T?> _matchAfterLogin<T>(T? Function() match) async {
    final first = match();
    if (first != null) return first;
    final pending = _sync?.takeLoginPull();
    if (pending == null) return null;
    await pending;
    return match();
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
      final who = type == 'client' ? meterNumber : username;
      String? why;
      if (!sync.canEnterOffline(type: type, username: who)) {
        final limit = switch (type) {
          'client' => '30 يوم',
          'staff' => '3 أيام',
          _ => '24 ساعة',
        };
        why = sync.lastOnlineAt == null || sync.role.isEmpty
            ? 'ما فيه اتصال بالنت. أول دخول على هذا الجهاز لازم يكون بالنت.'
                '${sync.lastNetError.isEmpty ? '' : '\n(السبب: ${sync.lastNetError})'}'
            : sync.clockRolledBack
                ? 'ساعة الجوال رجعت لورا، فالدخول بدون نت انقفل. صحّح التاريخ والوقت وشغّل النت وسجّل الدخول.'
                : sync.offlineFailures >= ServerSync.maxOfflineFailures
                    ? 'محاولات دخول خاطئة كثيرة بدون نت. شغّل النت وسجّل الدخول.'
                    : 'ما فيه اتصال بالنت. الدخول بدون نت مسموح $limit من آخر اتصال، '
                        'ولنفس الحساب اللي دخل آخر مرة على هذا الجوال. شغّل النت وسجّل الدخول.';
      } else if (type == 'client') {
        await _refreshBioAccounts();
        final hasBio = _bioAccounts.any((a) => a.type == 'client' && a.meterNumber == meterNumber);
        if (!_rememberMe && !hasBio) {
          why = 'ما فيه اتصال بالنت. للدخول بدون نت فعّل «تذكرني» أو الدخول بالبصمة وأنت متصل.';
        }
      }
      if (why != null) {
        if (onError != null) {
          onError(why);
        } else {
          _showSnack(why, isError: true);
        }
        return false;
      }
      _showSnack('بدون نت — تشتغل على آخر بيانات محفوظة، وكل شي يتحدّث لما يرجع النت.');
      return true;
    }
    // الحساب عنده رمز تحقق والجوال جديد: نطلب الرمز ونعيد الدخول
    if (r.error == 'رمز التحقق مطلوب.' && pin.isEmpty && mounted) {
      final ctrl = TextEditingController();
      final typed = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.phonelink_lock, size: 36, color: DawadiyaColors.blue),
          title: const Text('رمز التحقق'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('حسابك عليه رمز تحقق. اكتبه مرة وحدة، وهذا الجوال يتذكره.',
                textAlign: TextAlign.center),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              obscureText: true,
              maxLength: 6,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(counterText: '', border: OutlineInputBorder()),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('دخول')),
          ],
        ),
      );
      if (typed == null || typed.isEmpty) return false;
      return _serverLogin(
        type: type,
        password: password,
        username: username,
        pin: typed,
        meterNumber: meterNumber,
        clientName: clientName,
        onError: onError,
      );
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
    // أول دخول: نطلب إذن الإشعارات (للتذكيرات اللي تطلع حتى بدون نت)
    _askNotificationsOnce();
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
        if (a.username.trim().toLowerCase() == username.toLowerCase()) {
          a.password = hash;
          // رمز التحقق ينحفظ مشفّر عشان الدخول بدون نت يطلبه بعد
          if (pin.isNotEmpty) a.pin = PasswordSecurityUtil.hashPassword(pin);
        }
      }
    }
    await _saveStore(persistOnly: true);
    return true;
  }

  /// بعد مسح بيانات التجربة: نشيل سجلات العملاء والعدادات والمحافظ
  /// بعد مسح بيانات التجربة: سجل الرقابة يبدأ من جديد (يبقى سطر المسح بس)
  void _clearTestLogs() {
    _store.logs.clear();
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
    // بدون نت: نعدّ المحاولات الخاطئة في عدّاد ما ينفك بتغيير الساعة (10 = لازم نت)
    final sync = _sync;
    if (sync != null && sync.enabled && !sync.online) {
      await sync.noteOfflineFailure();
    }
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
