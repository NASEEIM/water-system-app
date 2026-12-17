// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// واجهة المحصّل: العدادات، القراءات، التحصيل

extension _StaffWorkspacePart on _DawadiyaControllerScreenState {
  String get _currentReadingMonth {
    final now = DateTime.now();
    return '${kArabicMonthNames[now.month - 1]} ${now.year}';
  }

  Future<void> _loadStaffFilters() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _staffZone = prefs.getString(_kStaffZoneKey);
      _staffSquare = prefs.getString(_kStaffSquareKey);
      _staffOnlyUnread = prefs.getBool(_kStaffUnreadKey) ?? false;
      _staffFiltersLoaded = true;
    });
  }

  Future<void> _saveStaffFilters() async {
    final prefs = await SharedPreferences.getInstance();
    if (_staffZone == null) {
      await prefs.remove(_kStaffZoneKey);
    } else {
      await prefs.setString(_kStaffZoneKey, _staffZone!);
    }
    if (_staffSquare == null) {
      await prefs.remove(_kStaffSquareKey);
    } else {
      await prefs.setString(_kStaffSquareKey, _staffSquare!);
    }
    await prefs.setBool(_kStaffUnreadKey, _staffOnlyUnread);
  }

  /// يحفظ قراءة الموظف. يرجع رسالة خطأ أو null عند النجاح.
  Future<String?> _saveStaffReading(
    SessionInfo session,
    MeterRecord meter,
    String month,
    double value, {
    bool addAlert = false,
  }) async {
    // القراءة بعد الحفظ = فاتورة طلعت للعميل: ما تتعدل من أي أحد
    if (meter.monthCurrentReadings.containsKey(month)) {
      return 'قراءة $month محفوظة وفاتورتها طلعت للعميل، وما تتعدل.';
    }
    // نفس قاعدة السيرفر بالضبط (من النواة المشتركة)
    final double prev = meter.previousReadingForMonth(month);
    final double tariff = _store.defaultUnitPrice;
    final double cons = meter.consumptionForMonth(month, value);
    final err = meter.recordReading(
      month,
      value,
      tariff: tariff,
      collectorName: session.staffAccount?.name.trim().isNotEmpty == true
          ? session.staffAccount!.name.trim()
          : session.displayName,
      collectorPhone: session.staffAccount?.phone ?? '',
      warnThreshold: _store.debtAlertEnabled ? _store.debtAlertThreshold : 0,
    );
    if (err != null) return err;
    _sync?.send('record_reading', {'meterId': meter.id, 'month': month, 'reading': value},
        meterId: meter.id);
    final double amount = meter.monthConsumptionCost(month);
    setState(() {
      if (addAlert) meter.setAlert(month, true, _actorLabel(session));
    });
    _addLog(
      category: 'meter_edit',
      monthKey: month,
      title: 'إدخال قراءة ($month) — ${_actorLabel(session)}',
      details:
          'العميل: ${meter.clientName} (عداد ${meter.meterNumber}) | الشهر: $month | '
          'القراءة القديمة: $prev | القراءة الجديدة: $value | '
          'الاستهلاك: ${cons.toStringAsFixed(2)} م³ | قيمة الفاتورة: ${amount.toStringAsFixed(2)}'
          '${addAlert ? ' | مع تنبيه سداد للعميل' : ''}.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    return null;
  }

  /// متوسط استهلاك العميل في آخر 3 شهور مقروءة قبل [month] (null لو ما فيه)
  double? _typicalConsumption(MeterRecord meter, String month) {
    final months = MeterRecord.sortMonthsChronologically(
            meter.monthCurrentReadings.keys.where((k) => k != month).toList())
        .reversed
        .take(3)
        .toList();
    final vals = <double>[
      for (final k in months)
        if ((meter.monthCurrentReadings[k] ?? 0) > 0)
          meter.consumptionForMonth(k, meter.monthCurrentReadings[k]!)
    ];
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  Future<void> _openStaffReadingScreen(
      SessionInfo session, MeterRecord meter, String month) async {
    final left = _sync?.offlineLeft;
    if (_isOfflineSession && left != null && left.isNegative) {
      _showSnack('مرّت 3 أيام بدون نت. شغّل النت عشان تنرسل القراءات المحفوظة وتكمل.', isError: true);
      return;
    }
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => StaffReadingScreen(
          clientName: meter.clientName,
          meterNumber: meter.meterNumber,
          zoneName: meter.zoneName,
          squareName: meter.squareName,
          readingMonth: month,
          previousReading: meter.previousReadingForMonth(month),
          previousReadingMonth: meter.previousReadingMonthLabel(month),
          existingReading: meter.monthCurrentReadings[month],
          carriedConsumption: meter.meterCarryOverConsumption[month] ?? 0,
          // القراءة بعد الحفظ نهائية (فاتورتها طلعت للعميل)
          isLocked: meter.monthCurrentReadings.containsKey(month) ||
              meter.isMonthReadingLocked(month),
          alertAlreadyOn: meter.hasAlert(month),
          showAlertOption: false, // الموظف للقراءات فقط
          onSave: (v, alert) =>
              _saveStaffReading(session, meter, month, v, addAlert: alert),
          // خانة المبلغ الثابتة (مع القراءة أو بعدها)
          onCollect: (_sync?.loggedIn ?? false) ? (amount) => _collectCashFor(meter, amount) : null,
          loadCollectedToday: () => _collectedTodayFor(meter),
          typicalConsumption: _typicalConsumption(meter, month),
        ),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تم حفظ قراءة ${meter.clientName} (عداد ${meter.meterNumber}).'),
        duration: const Duration(seconds: 6),

      ));
    }
  }

  /// المحصّل ما قدر يقرأ العداد: يختار السبب (مسافر / مقفول ...)
  Future<void> _openSkipDialog(SessionInfo session, MeterRecord meter, String month) async {
    final noteCtrl = TextEditingController();
    String? reason = meter.monthSkips[month]?['reason'] as String?;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          icon: const Icon(Icons.door_front_door_outlined, size: 34),
          title: Text('ما قدرت تقرأ عداد ${meter.clientName}؟'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final r in MeterRecord.kSkipReasons)
                    ChoiceChip(
                      label: Text(r),
                      selected: reason == r,
                      onSelected: (_) => setLocal(() => reason = r),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'ملاحظة (اختياري)',
                  counterText: '',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              Text('يبقى في «لم يُقرأ» مع السبب، وتقدر تقرأه بعدين عادي.',
                  style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: reason == null ? null : () => Navigator.pop(ctx, true),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || reason == null) return;
    final who = session.staffAccount?.name.trim().isNotEmpty == true
        ? session.staffAccount!.name.trim()
        : session.displayName;
    final err = meter.markSkipped(month, reason!, note: noteCtrl.text, by: who);
    if (err != null) {
      _showSnack(err, isError: true);
      return;
    }
    _sync?.send('mark_skipped', {
      'meterId': meter.id,
      'month': month,
      'reason': reason,
      if (noteCtrl.text.trim().isNotEmpty) 'note': noteCtrl.text.trim(),
    }, meterId: meter.id);
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('انحفظ: ${meter.clientName} — $reason');
  }

  Widget _buildStaffWorkspace(SessionInfo session) {
    if (!_staffFiltersLoaded) {
      _staffFiltersLoaded = true;
      Future.microtask(_loadStaffFilters);
    }
    final month = _currentReadingMonth;
    final active = _store.meters.where((m) => !m.isArchived).toList();

    String norm(String v) => v.trim();
    final zones = active
        .map((m) => norm(m.zoneName))
        .where((z) => z.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (_staffZone != null && !zones.contains(_staffZone)) _staffZone = null;
    final squares = active
        .where((m) => _staffZone == null || norm(m.zoneName) == _staffZone)
        .map((m) => norm(m.squareName))
        .where((q) => q.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (_staffSquare != null && !squares.contains(_staffSquare)) {
      _staffSquare = null;
    }

    final inArea = active.where((m) {
      if (_staffZone != null && norm(m.zoneName) != _staffZone) return false;
      if (_staffSquare != null && norm(m.squareName) != _staffSquare) {
        return false;
      }
      return true;
    }).toList();
    bool isRead(MeterRecord m) => m.monthCurrentReadings.containsKey(month);
    final readCount = inArea.where(isRead).length;

    final q = _staffSearch.trim().toLowerCase();
    final visible = inArea.where((m) {
      if (_staffOnlyUnread && isRead(m)) return false;
      if (q.isEmpty) return true;
      return m.clientName.toLowerCase().contains(q) ||
          m.meterNumber.toLowerCase().contains(q) ||
          m.accountNumber.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) {
        // غير المقروء أولاً، ثم حسب رقم العداد
        final ra = isRead(a) ? 1 : 0;
        final rb = isRead(b) ? 1 : 0;
        if (ra != rb) return ra - rb;
        final na = int.tryParse(a.meterNumber);
        final nb = int.tryParse(b.meterNumber);
        if (na != null && nb != null) return na.compareTo(nb);
        return a.meterNumber.compareTo(b.meterNumber);
      });

    final areaLabel = _staffSquare != null
        ? _staffSquare!
        : (_staffZone != null ? _staffZone! : 'كل المناطق');
    final progress = inArea.isEmpty ? 0.0 : readCount / inArea.length;

    // بدون عنوان عائم (كان ينقص ويطمس): أيقونة تكفي
    InputDecoration dd(String label, {IconData? icon}) => InputDecoration(
          hintText: icon == null ? label : null,
          prefixIcon: icon == null ? null : Icon(icon, size: 20),
          prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          isDense: true,
          filled: true,
          fillColor: DawadiyaColors.tint(Colors.white),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        );

    return Container(
      color: DawadiyaColors.panel,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [kDawadiyaNavy, kDawadiyaBlue],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('قراءات $month',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16)),
                    ),
                    // المبالغ اللي استلمها من العملاء ولسا ما سلّمها
                    if (_sync?.loggedIn ?? false)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: Colors.white.withOpacity(0.14),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: _openMyCustodyPage,
                        icon: const Icon(Icons.account_balance_wallet_outlined, size: 18),
                        label: const Text('تحصيلي'),
                      ),
                    if (_sync?.loggedIn ?? false)
                      IconButton(
                        tooltip: 'تقريري',
                        color: Colors.white,
                        onPressed: () => _openCollectorReport(mine: true),
                        icon: const Icon(Icons.insights_outlined),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        value: _staffZone,
                        isExpanded: true,
                        decoration: dd('المنطقة', icon: Icons.map_outlined),
                        items: [
                          const DropdownMenuItem<String?>(
                              value: null, child: Text('كل المناطق')),
                          ...zones.map((z) => DropdownMenuItem<String?>(
                              value: z, child: Text(z))),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _staffZone = v;
                            _staffSquare = null;
                          });
                          _saveStaffFilters();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        value: _staffSquare,
                        isExpanded: true,
                        decoration: dd('المربع', icon: Icons.grid_view_rounded),
                        items: [
                          const DropdownMenuItem<String?>(
                              value: null, child: Text('كل المربعات')),
                          ...squares.map((sq) => DropdownMenuItem<String?>(
                              value: sq, child: Text(sq))),
                        ],
                        onChanged: (v) {
                          setState(() => _staffSquare = v);
                          _saveStaffFilters();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  decoration: dd('بحث برقم العداد أو اسم العميل').copyWith(
                    prefixIcon: const Icon(Icons.search),
                  ),
                  keyboardType: TextInputType.text,
                  onChanged: (v) => setState(() => _staffSearch = v),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$areaLabel: قُرئ $readCount من ${inArea.length}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 8,
                              backgroundColor: Colors.white24,
                              color: const Color(0xFF66BB6A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilterChip(
                      selected: _staffOnlyUnread,
                      label: const Text('لم تُقرأ فقط'),
                      onSelected: (v) {
                        setState(() => _staffOnlyUnread = v);
                        _saveStaffFilters();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: visible.isEmpty
                ? Center(
                    child: Text(
                      _staffOnlyUnread && inArea.isNotEmpty
                          ? '✅ تمت قراءة كل عدادات $areaLabel لهذا الشهر'
                          : 'لا توجد عدادات مطابقة',
                      style: const TextStyle(fontSize: 15),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 110),
                    itemCount: visible.length,
                    itemBuilder: (ctx, i) {
                      final m = visible[i];
                      final read = isRead(m);
                      final skip = read ? null : m.monthSkips[month];
                      return _meterListCard(
                        m,
                        onTap: () => _openStaffReadingScreen(session, m, month),
                        badge: Row(mainAxisSize: MainAxisSize.min, children: [
                          // استلام مبلغ من العميل (نقداً)
                          if (_sync?.loggedIn ?? false)
                            IconButton(
                              tooltip: 'استلام مبلغ',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.payments_outlined, color: Color(0xFF2E7D32)),
                              onPressed: () => _openCollectCashDialog(session, m),
                            ),
                          // مسافر / مقفول: ما قدر يقرأ العداد
                          if (!read)
                            IconButton(
                              tooltip: 'ما قدرت أقرأه',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.door_front_door_outlined,
                                  color: skip == null ? DawadiyaColors.muted : const Color(0xFF6D4C41)),
                              onPressed: () => _openSkipDialog(session, m, month),
                            ),
                          Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: read
                                ? DawadiyaColors.tint(const Color(0xFFE8F5E9))
                                : skip != null
                                    ? DawadiyaColors.tint(const Color(0xFFEFEBE9))
                                    : DawadiyaColors.tint(const Color(0xFFFFF3E0)),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            read
                                ? 'قُرئ ${m.monthCurrentReadings[month]!.toStringAsFixed(0)}'
                                : skip != null
                                    ? '${skip['reason']}'
                                    : 'لم يُقرأ',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: read
                                  ? const Color(0xFF2E7D32)
                                  : skip != null
                                      ? const Color(0xFF6D4C41)
                                      : const Color(0xFFE65100),
                            ),
                          ),
                        ),
                        ]),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  /// بطاقة: كم دخل المشروع، وكم كلفت الصيانة، وكم تبقى
  Widget _financeSummaryCard(String? month) {
    final f = ProjectFinance.compute(_store.meters, _store.maintenanceExpenses,
        month: month);
    String money(int h) => '${halalasToRiyalsText(h)} ر.ي';
    final remaining = f.remainingHalalas;
    final dark = DawadiyaTheme.isDark;
    final green = dark ? const Color(0xFF81C784) : const Color(0xFF2E7D32);
    final red = dark ? const Color(0xFFEF9A9A) : const Color(0xFFB3261E);
    final blue = dark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0);
    Widget row(String label, String value, {Color? color, bool bold = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
              ),
              Text(value,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: color)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DawadiyaColors.tint(const Color(0xFFE8F5E9)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: green.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            month == null ? 'حساب المشروع (كل الشهور)' : 'حساب المشروع ($month)',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const Divider(),
          row('دخل المشروع (المحصّل)', money(f.collectedHalalas),
              color: green),
          if (month == null && f.walletHalalas > 0)
            row('رصيد محافظ العملاء (مدفوع مقدماً)', money(f.walletHalalas),
                color: green),
          row('كلفة الصيانة (${f.expenseCount})', '− ${money(f.expensesHalalas)}',
              color: red),
          const Divider(),
          row(remaining >= 0 ? 'المتبقي من الفلوس' : 'العجز (الصيانة أكثر من الدخل)',
              money(remaining.abs()),
              bold: true,
              color: remaining >= 0 ? blue : red),
          if (f.arrearsHalalas > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'متأخرات لم تُحصّل بعد: ${money(f.arrearsHalalas)}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}
