// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// دخل المحصّلين: القائمة المختصرة وصفحة كل محصّل
extension _CollectorIncomePart on _DawadiyaControllerScreenState {
  /// تفصيل الدخل: كل محصّل كم استلم في الفترة (تضغطه تشوف من مين)
  List<Widget> _incomeByCollectorRows(int? year, String? month, String Function(int) money) {
    final by = RevenueSummary.collectedByCollector(_store.meters, year: year, monthName: month);
    final list = by.entries
        .map((e) => MapEntry(e.key, e.value.fold<int>(0, (a, x) => a + (x['halalas'] as int))))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (list.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 52, bottom: 8),
          child: Text('ما فيه دخل في هذي الفترة.',
              style: TextStyle(color: DawadiyaColors.muted, fontSize: 12.5)),
        ),
      ];
    }
    return [
      for (final e in list)
        InkWell(
          onTap: () => _openCollectorIncome(e.key),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(52, 6, 0, 6),
            child: Row(children: [
              Icon(
                  e.key == 'المحفظة'
                      ? Icons.account_balance_wallet_outlined
                      : e.key == 'تحويلات'
                          ? Icons.account_balance_outlined
                          : Icons.person_outline,
                  size: 18,
                  color: DawadiyaColors.blue),
              const SizedBox(width: 6),
              Expanded(
                child: Text(e.key,
                    style: TextStyle(
                        color: DawadiyaColors.text, fontWeight: FontWeight.w700, fontSize: 13.5)),
              ),
              Text(money(e.value),
                  style: const TextStyle(
                      color: DawadiyaColors.success, fontWeight: FontWeight.w800, fontSize: 14)),
              const Icon(Icons.chevron_left, size: 18, color: DawadiyaColors.blue),
            ]),
          ),
        ),
    ];
  }

  /// صفحة محصّل: كم استلم هذا الشهر وهذي السنة، ومن مين (بفلتر الشهر والسنة)
  Future<void> _openCollectorIncome(String who) async {
    int? year = _revYear ?? DateTime.now().year;
    String? month = _revMonth;
    final years = <int>{
      DateTime.now().year,
      for (final m in _store.meters)
        for (final k in m.monthPayments.keys)
          if (int.tryParse(k.split(' ').last) != null) int.parse(k.split(' ').last),
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    String money(int h) => '${halalasToRiyalsText(h)} ر.ي';
    int sum(List<Map<String, dynamic>> l) => l.fold<int>(0, (a, x) => a + (x['halalas'] as int));
    await _pushThemedPage(who, 'المبالغ اللي استلمها', (setLocal) {
      final period = RevenueSummary.collectedByCollector(_store.meters, year: year, monthName: month)[who] ??
          const <Map<String, dynamic>>[];
      final yearList =
          RevenueSummary.collectedByCollector(_store.meters, year: year)[who] ?? const <Map<String, dynamic>>[];
      final sorted = [...period]..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
      Widget tile(String label, int h, Color c) => Expanded(
            child: GlassCard(
              child: Column(children: [
                Text(label, style: TextStyle(color: DawadiyaColors.muted, fontSize: 12.5)),
                const SizedBox(height: 4),
                FittedBox(
                  child: Text(money(h),
                      style: TextStyle(color: c, fontWeight: FontWeight.w900, fontSize: 18)),
                ),
              ]),
            ),
          );
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: year,
                decoration: const InputDecoration(labelText: 'السنة', isDense: true),
                items: [for (final y in years) DropdownMenuItem(value: y, child: Text('$y'))],
                onChanged: (v) => setLocal(() => year = v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String?>(
                value: month,
                decoration: const InputDecoration(labelText: 'الشهر', isDense: true),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('كل الأشهر')),
                  for (final m in kArabicMonthNames) DropdownMenuItem<String?>(value: m, child: Text(m)),
                ],
                onChanged: (v) => setLocal(() => month = v),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            tile(month == null ? 'كل الأشهر' : 'شهر $month', sum(period), DawadiyaColors.success),
            const SizedBox(width: 8),
            tile('سنة $year', sum(yearList), DawadiyaColors.blue),
          ]),
          const SizedBox(height: 6),
          Text('من مين استلم (${sorted.length})',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (sorted.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('ما فيه مبالغ في هذي الفترة.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
            ),
          for (final x in sorted)
            GlassCard(
              child: Row(children: [
                const Icon(Icons.person, color: DawadiyaColors.blue),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${x['client']} (${x['meter']})',
                        style: TextStyle(color: DawadiyaColors.text, fontWeight: FontWeight.w800)),
                    Text('فاتورة ${x['month']} • ${'${x['date']}'.split(' ').first}',
                        style: TextStyle(color: DawadiyaColors.muted, fontSize: 12)),
                  ]),
                ),
                Text(money(x['halalas'] as int),
                    style: const TextStyle(color: DawadiyaColors.success, fontWeight: FontWeight.w900)),
              ]),
            ),
        ],
      );
    });
  }
}
