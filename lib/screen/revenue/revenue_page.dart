// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// صفحة الإيرادات: الفلاتر، الملخص، وأرشيف الإيرادات
extension _RevenuePart on _DawadiyaControllerScreenState {
  /// السنوات المعروفة (من البيانات + السنة الحالية)
  List<int> _knownYears() {
    final ys = <int>{DateTime.now().year};
    for (final m in _collectKnownMonths()) {
      final y = parseYearFromMonthLabel(m);
      if (y != null) ys.add(y);
    }
    return ys.toList()..sort();
  }

  /// اسم الفترة: «مارس 2026» / «سنة 2026» / «مارس (كل السنوات)» / «كل السنوات»
  String _periodLabel(int? year, String? month) {
    if (year != null && month != null) return '$month $year';
    if (year != null) return 'سنة $year';
    if (month != null) return '$month (كل السنوات)';
    return 'كل السنوات';
  }

  /// أزرار الفلترة: السنة | الشهر (+ زر ثالث اختياري)
  Widget _yearMonthFilters({
    required int? year,
    required String? month,
    required void Function(int? year, String? month) onChanged,
    Widget? third,
  }) {
    const allYears = 'كل السنوات';
    const allMonths = 'كل الشهور';
    final yearLabel = year?.toString() ?? allYears;
    final monthLabel = month ?? allMonths;
    return Row(
      children: [
        Expanded(
          child: _filterPill(
            icon: Icons.event,
            label: yearLabel,
            onTap: () async {
              final v = await _pickFromList('السنة',
                  [allYears, for (final y in _knownYears().reversed) '$y'], yearLabel);
              if (v != null) onChanged(v == allYears ? null : int.tryParse(v), month);
            },
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _filterPill(
            icon: Icons.calendar_month,
            label: monthLabel,
            onTap: () async {
              final v = await _pickFromList(
                  'الشهر', [allMonths, ...kArabicMonthNames], monthLabel);
              if (v != null) onChanged(year, v == allMonths ? null : v);
            },
          ),
        ),
        if (third != null) ...[
          const SizedBox(width: 6),
          Expanded(child: third),
        ],
      ],
    );
  }

  /// مربع كبير فوق (حساب المشروع / مجموع المشروع / المتأخرات)
  Widget _revHero(IconData icon, String label, int halalas, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
        decoration: BoxDecoration(
          color: DawadiyaColors.tint(Color.alphaBlend(
              color.withOpacity(0.10), const Color(0xFFFFFFFF))),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withOpacity(0.35)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(height: 6),
            FittedBox(
              child: Text(halalasToRiyalsText(halalas),
                  style: TextStyle(
                      color: color, fontWeight: FontWeight.w900, fontSize: 19)),
            ),
            Text('ر.ي', style: TextStyle(color: color, fontSize: 11.5)),
            const SizedBox(height: 4),
            Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: DawadiyaColors.text,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5)),
          ],
        ),
      ),
    );
  }

  /// سطر في «تفاصيل الحسابات»
  Widget _revRow(IconData icon, String label, String value, Color color, {String? sub}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withOpacity(0.13),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        color: DawadiyaColors.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5)),
                if (sub != null)
                  Text(sub, style: TextStyle(color: DawadiyaColors.muted, fontSize: 12)),
              ],
            ),
          ),
          Text(value,
              style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 16)),
        ],
      ),
    );
  }

  Widget _buildRevenueArchiveTab(SessionInfo session) {
    final isAdmin = session.role == UserRoleType.admin;
    final year = _revYear, month = _revMonth;
    final period = _periodLabel(year, month);
    final r = RevenueSummary.compute(_store.meters, _store.maintenanceExpenses,
        year: year, monthName: month);
    String money(int h) => '${halalasToRiyalsText(h)} ر.ي';

    const categories = [
      'الكل',
      'حساب المشروع',
      'مجموع المشروع',
      'المتأخرات',
      'العدادات',
      'المسددة',
      'لم تدفع',
      'الدخل',
      'المتبقي',
      'المصروفات',
    ];
    if (!categories.contains(_revenueCategoryFilter)) _revenueCategoryFilter = 'الكل';
    bool show(String c) => _revenueCategoryFilter == 'الكل' || _revenueCategoryFilter == c;

    final net = r.netHalalas;
    final heroes = <Widget>[
      if (isAdmin && show('حساب المشروع'))
        _revHero(Icons.account_balance_wallet, 'حساب المشروع', net,
            net >= 0 ? DawadiyaColors.success : DawadiyaColors.danger),
      if (show('مجموع المشروع'))
        _revHero(Icons.receipt_long, 'مجموع المشروع', r.billedHalalas, DawadiyaColors.blue),
      if (show('المتأخرات'))
        _revHero(Icons.warning_amber_rounded, 'المتأخرات', r.arrearsHalalas,
            DawadiyaColors.danger),
    ];
    final rows = <Widget>[
      if (show('العدادات'))
        _revRow(Icons.groups, 'العدادات المشغّلة', '${r.activeMeters}', DawadiyaColors.blue,
            sub: 'المؤرشفة: ${r.archivedMeters}'),
      if (show('المسددة'))
        _revRow(Icons.event_available, 'عدادات سددت كل فواتيرها', '${r.paidMeters}',
            DawadiyaColors.success),
      if (show('لم تدفع'))
        _revRow(Icons.event_busy, 'عدادات عليها شهر أو أكثر ما تسدد', '${r.unpaidMeters}',
            DawadiyaColors.danger),
      if (show('الدخل'))
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _revIncomeOpen = !_revIncomeOpen),
          child: _revRow(Icons.trending_up, 'الدخل (المحصّل)', money(r.collectedHalalas),
              DawadiyaColors.success,
              sub: _revIncomeOpen ? 'اضغط لإخفاء التفصيل ▲' : 'اضغط تشوف كل محصّل كم استلم ▼'),
        ),
      if (show('الدخل') && _revIncomeOpen)
        ..._incomeByCollectorRows(year, month, money),
      if (show('الدخل') && r.walletHalalas > 0)
        _revRow(Icons.account_balance_wallet_outlined, 'رصيد محافظ العملاء (مقدماً)',
            money(r.walletHalalas), DawadiyaColors.success),
      if (show('المتبقي'))
        _revRow(Icons.savings, 'المتبقي على فواتير الفترة', money(r.remainingHalalas),
            DawadiyaColors.blue),
      if (isAdmin && show('المصروفات'))
        _revRow(Icons.build_circle, 'مصروفات الصيانة (${r.expenseCount})',
            money(r.expensesHalalas), DawadiyaColors.deep),
    ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _yearMonthFilters(
          year: year,
          month: month,
          onChanged: (y, m) => setState(() {
            _revYear = y;
            _revMonth = m;
          }),
          third: _filterPill(
            icon: Icons.sell_outlined,
            label: _revenueCategoryFilter,
            onTap: () async {
              final v = await _pickFromList('الأصناف', categories, _revenueCategoryFilter);
              if (v != null) setState(() => _revenueCategoryFilter = v);
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Icon(Icons.date_range, size: 18, color: DawadiyaColors.blue),
          const SizedBox(width: 6),
          Text(period,
              style: TextStyle(
                  color: DawadiyaColors.text, fontWeight: FontWeight.w900, fontSize: 16)),
        ]),
        const SizedBox(height: 10),
        // المبالغ اللي استلمها المحصّلين من العملاء ولسا ما سلّموها
        if (isAdmin && (_sync?.loggedIn ?? false)) ...[
          GlassCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.payments_outlined, color: Color(0xFF2E7D32), size: 30),
              title: Text('سجل التحصيل',
                  style: TextStyle(fontWeight: FontWeight.w900, color: DawadiyaColors.text)),
              subtitle: Text('كم استلم كل محصّل ومن مين، وكم باقي عنده',
                  style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              trailing: const Icon(Icons.chevron_left),
              onTap: _openCustodyAdminPage,
            ),
          ),
          const SizedBox(height: 10),
          GlassCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.insights_outlined, color: Color(0xFF1565C0), size: 30),
              title: Text('تقارير المحصّلين',
                  style: TextStyle(fontWeight: FontWeight.w900, color: DawadiyaColors.text)),
              subtitle: Text('كم قرأ كل محصّل، ومين ما انقرأ (مسافر/مقفول)، وكم استلم',
                  style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => _openCollectorReport(mine: false),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (heroes.isNotEmpty) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < heroes.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                heroes[i],
              ],
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (rows.isNotEmpty)
          GlassCard(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Icon(Icons.bar_chart, color: DawadiyaColors.blue),
                  const SizedBox(width: 6),
                  Text('تفاصيل الحسابات',
                      style: TextStyle(
                          color: DawadiyaColors.text,
                          fontWeight: FontWeight.w900,
                          fontSize: 15)),
                ]),
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  rows[i],
                ],
              ],
            ),
          ),
        if (isAdmin && (show('حساب المشروع') || show('المصروفات'))) ...[
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0B2A5B), Color(0xFF1565C0)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('حساب المشروع — $period',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                const Divider(color: Colors.white24),
                _cashLine('الدخل (المحصّل)', money(r.collectedHalalas)),
                if (r.walletHalalas > 0)
                  _cashLine('رصيد المحافظ (مقدماً)', money(r.walletHalalas)),
                _cashLine('مصروفات الصيانة', '− ${money(r.expensesHalalas)}'),
                const Divider(color: Colors.white24),
                Row(children: [
                  Expanded(
                    child: Text(net >= 0 ? 'الصافي في الصندوق' : 'العجز',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                  ),
                  Text(money(net.abs()),
                      style: TextStyle(
                          color: net >= 0 ? const Color(0xFFFFE082) : const Color(0xFFFF8A80),
                          fontWeight: FontWeight.w900,
                          fontSize: 22)),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: _openMaintenanceExpensesDialog,
            icon: const Icon(Icons.build_circle_outlined),
            label: const Text('قائمة مصروفات الصيانة'),
          ),
        ],
      ],
    );
  }

  Widget _cashLine(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13.5)),
          ),
          Text(value,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
        ]),
      );

  /// بطاقة إحصائية بأيقونة دائرية (الإيرادات والرقابة)
  Widget _revStat(IconData icon, String label, String value, Color color,
      {String? sub, bool danger = false, VoidCallback? onTap}) {
    return GlassCard(
      onTap: onTap,
      color: danger ? DawadiyaColors.dangerBg : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: danger ? DawadiyaColors.dangerText : DawadiyaColors.text)),
                FittedBox(
                  alignment: AlignmentDirectional.centerStart,
                  fit: BoxFit.scaleDown,
                  child: Text(value,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: danger ? DawadiyaColors.dangerText : color)),
                ),
                if (sub != null)
                  Text(sub,
                      style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              ],
            ),
          ),
          if (onTap != null) Icon(Icons.chevron_left, color: color),
        ],
      ),
    );
  }
}
