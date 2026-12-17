// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// واجهة العميل: البطاقة والفواتير

extension _ClientHomePart on _DawadiyaControllerScreenState {
  Widget _buildStaffShell(SessionInfo s) {
    const items = [
      DawadiyaNavItem(Icons.receipt_long, 'سجل العمليات'),
      DawadiyaNavItem(Icons.home_rounded, 'الرئيسية'),
      DawadiyaNavItem(Icons.headset_mic, 'الدعم الفني'),
      DawadiyaNavItem(Icons.settings, 'الإعدادات'),
    ];
    Widget body;
    switch (_staffTab) {
      case 0:
        body = _buildStaffOperationsPage(s);
        break;
      case 2:
        body = _buildSupportPage();
        break;
      case 3:
        body = _buildSettingsPage(s);
        break;
      default:
        body = Column(children: [
          DawadiyaHeader(
            title: 'القراءات',
            subtitle: 'الموظف: ${s.staffAccount?.name ?? s.displayName}',
          ),
          Expanded(child: _buildStaffWorkspace(s)),
        ]);
    }
    return _shellScaffold(
      body: body,
      items: items,
      index: _staffTab,
      onTab: (i) => setState(() => _staffTab = i),
    );
  }

  // ---------------- الرئيسية للعميل: سجل الفواتير ----------------
  Widget _buildClientHomePage(MeterRecord meter) {
    // كل الأشهر المفوترة تظهر للعميل، حتى لو كان مبلغها صفراً
    final months = MeterRecord.sortMonthsChronologically(meter.billedMonths)
        .reversed
        .toList();
    String stateOf(String m) {
      if (meter.amountForMonth(m) <= 0) return 'paid';
      if (meter.remainingForMonth(m) <= 0) return 'paid';
      if (meter.paidForMonth(m) > 0) return 'partial';
      return 'unpaid';
    }

    final visible = _invoiceFilter == 'all'
        ? months
        : months.where((m) => stateOf(m) == _invoiceFilter).toList();

    Widget filterChip(String key, String label, IconData icon, Color color) {
      final selected = _invoiceFilter == key;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
          selected: selected,
          showCheckmark: false,
          avatar: Icon(icon,
              size: 18, color: selected ? Colors.white : color),
          label: Text(label),
          labelStyle: TextStyle(
            fontWeight: FontWeight.bold,
            color: selected ? Colors.white : DawadiyaColors.text,
          ),
          selectedColor: DawadiyaColors.blue,
          backgroundColor: DawadiyaColors.tint(Colors.white),
          shape: const StadiumBorder(),
          onSelected: (_) => setState(() => _invoiceFilter = key),
        ),
      );
    }

    final due = meter.totalUnpaidAmount;
    return Column(
      children: [
        const DawadiyaHeader(
            title: 'فواتيري', subtitle: 'جميع فواتير المياه الخاصة بك'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
            children: [
              GlassCard(
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 28,
                      backgroundColor: DawadiyaColors.deep,
                      child: Icon(Icons.person, color: Colors.white, size: 30),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(meter.clientName,
                              style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                  color: DawadiyaColors.text)),
                          Text('رقم العداد: ${meter.meterNumber}',
                              style: const TextStyle(fontSize: 14.5)),
                        ],
                      ),
                    ),
                    Column(
                      children: [
                        Text('عدد الفواتير',
                            style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
                        Text('${months.length}',
                            style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                                color: DawadiyaColors.text)),
                      ],
                    ),
                  ],
                ),
              ),
              GlassCard(
                color: due > 0 ? DawadiyaColors.tint(const Color(0xFFFFF3E0)) : DawadiyaColors.tint(const Color(0xFFE8F5E9)),
                child: Row(
                  children: [
                    Icon(due > 0 ? Icons.error_outline : Icons.check_circle,
                        color: due > 0
                            ? DawadiyaColors.warning
                            : DawadiyaColors.success),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        due > 0
                            ? 'المبلغ المستحق عليك: ${due.toStringAsFixed(2)} ر.ي'
                            : 'لا توجد مستحقات عليك',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 15.5),
                      ),
                    ),
                    if (meter.walletBalance > 0)
                      Text('المحفظة: ${meter.walletBalance.toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 13)),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    filterChip('all', 'الكل', Icons.grid_view, DawadiyaColors.blue),
                    filterChip('paid', 'تم الدفع', Icons.check_circle,
                        DawadiyaColors.success),
                    filterChip('partial', 'مدفوع جزئياً', Icons.schedule,
                        DawadiyaColors.warning),
                    filterChip('unpaid', 'غير مدفوع', Icons.error,
                        DawadiyaColors.danger),
                  ],
                ),
              ),
              if (visible.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('لا توجد فواتير في هذا التصنيف',
                        style: TextStyle(color: Colors.white, fontSize: 15)),
                  ),
                ),
              for (final m in visible) _clientInvoiceCard(meter, m, stateOf(m)),
              if (meter.openingBalance > 0 &&
                  (_invoiceFilter == 'all' ||
                      _invoiceFilter ==
                          (meter.openingRemaining <= 0
                              ? 'paid'
                              : (meter.openingPaid > 0 ? 'partial' : 'unpaid'))))
                GlassCard(
                  accent: meter.openingRemaining <= 0
                      ? DawadiyaColors.success
                      : DawadiyaColors.danger,
                  child: Row(
                    children: [
                      const Icon(Icons.history_edu,
                          color: DawadiyaColors.deep, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('رصيد سابق (من قبل التطبيق)',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: DawadiyaColors.text)),
                            Text(
                              'المبلغ ${meter.openingBalance.toStringAsFixed(2)} • '
                              'المدفوع ${meter.openingPaid.toStringAsFixed(2)} • '
                              'المتبقي ${meter.openingRemaining.toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ..._clientPaymentEntries(meter, withTitle: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _clientInvoiceCard(MeterRecord meter, String month, String state) {
    final color = state == 'paid'
        ? DawadiyaColors.success
        : state == 'partial'
            ? DawadiyaColors.warning
            : DawadiyaColors.danger;
    final label = state == 'paid'
        ? 'تم الدفع'
        : state == 'partial'
            ? 'مدفوع جزئياً'
            : 'غير مدفوع';
    final icon = state == 'paid'
        ? Icons.check_circle
        : state == 'partial'
            ? Icons.schedule
            : Icons.error;
    final note = meter.replacementNotes[month];
    Widget col(String title, String value) => Expanded(
          child: Column(
            children: [
              Text(title,
                  style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
              const SizedBox(height: 2),
              FittedBox(
                child: Text(value,
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: DawadiyaColors.text)),
              ),
            ],
          ),
        );
    return GlassCard(
      accent: color,
      onTap: () => _openOfficialInvoiceDialog(meter, month),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text('فاتورة $month',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16.5,
                        color: DawadiyaColors.text)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16, color: color),
                    const SizedBox(width: 4),
                    Text(label,
                        style: TextStyle(
                            color: color, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 18),
          Row(
            children: [
              col('المبلغ', '${meter.amountForMonth(month).toStringAsFixed(2)} ر.ي'),
              col('المدفوع', meter.paidForMonth(month).toStringAsFixed(2)),
              col('المتبقي', meter.remainingForMonth(month).toStringAsFixed(2)),
            ],
          ),
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: DawadiyaColors.ice,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('تنبيه: $note',
                  style: const TextStyle(
                      fontSize: 12.5, color: DawadiyaColors.deep)),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              // فاتورة عليها مبلغ: زر سداد مباشر
              if (state != 'paid' && meter.remainingForMonth(month) > 0)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: DawadiyaColors.success,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _openPayInvoiceSheet(meter, month),
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: const Text('سداد'),
                ),
              const Spacer(),
              const Text('عرض الفاتورة وحفظها',
                  style: TextStyle(
                      color: DawadiyaColors.blue, fontWeight: FontWeight.bold)),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_left, color: DawadiyaColors.blue),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------- سجل الدفعات (داخل فواتيري) ----------------
  List<Widget> _clientPaymentEntries(MeterRecord meter, {bool withTitle = false}) {
    final months = MeterRecord.sortMonthsChronologically(
            meter.monthPayments.keys.toList())
        .reversed
        .toList();
    final entries = <Widget>[];
    for (final m in months) {
      for (final p in (meter.monthPayments[m] ?? const []).reversed) {
        final amt = (p['amt'] is num) ? (p['amt'] as num).toDouble() : 0.0;
        final wc = (p['wc'] is num) ? (p['wc'] as num).toDouble() : 0.0;
        final fromWallet = (p['wd'] is num) && (p['wd'] as num) > 0;
        entries.add(GlassCard(
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: DawadiyaColors.ice,
                child: Icon(
                    fromWallet ? Icons.account_balance_wallet : Icons.payments,
                    color: DawadiyaColors.blue),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('سداد فاتورة $m',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: DawadiyaColors.text)),
                    Text('${p['date'] ?? ''}',
                        style: TextStyle(
                            fontSize: 12.5, color: DawadiyaColors.muted)),
                    if (p['method'] == 'collector')
                      Text('نقداً للمحصّل ${'${p['by'] ?? ''}'.replaceFirst(RegExp(r'^[^:]+:\s*'), '')}',
                          style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
                    if ('${p['note'] ?? ''}'.isNotEmpty)
                      Text('ملاحظة: ${p['note']}',
                          style: TextStyle(fontSize: 12.5, color: DawadiyaColors.text)),
                    if (wc > 0)
                      Text('أُضيف للمحفظة: ${wc.toStringAsFixed(2)} ر.ي',
                          style: const TextStyle(
                              fontSize: 12.5, color: DawadiyaColors.success)),
                  ],
                ),
              ),
              Text('${(amt + wc).toStringAsFixed(2)} ر.ي',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15.5,
                      color: DawadiyaColors.success)),
            ],
          ),
        ));
      }
    }
    if (entries.isEmpty || !withTitle) return entries;
    return [
      const Padding(
        padding: EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Text('سجل الدفعات',
            style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
      ),
      ...entries,
    ];
  }

  // ---------------- سجل العمليات (الموظف) ----------------
  Widget _buildStaffOperationsPage(SessionInfo s) {
    final actor = _actorLabel(s);
    final mine = _store.logs.where((l) => l.actor == actor).take(200).toList();
    return Column(
      children: [
        const DawadiyaHeader(
            title: 'سجل العمليات', subtitle: 'القراءات التي أدخلتها'),
        Expanded(
          child: mine.isEmpty
              ? const Center(
                  child: Text('لا توجد عمليات بعد',
                      style: TextStyle(color: Colors.white, fontSize: 15)))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
                  itemCount: mine.length,
                  itemBuilder: (_, i) {
                    final l = mine[i];
                    return GlassCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.title,
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: DawadiyaColors.text)),
                          const SizedBox(height: 4),
                          Text(l.details, style: const TextStyle(fontSize: 13)),
                          const SizedBox(height: 4),
                          Text(l.timestamp,
                              style: TextStyle(
                                  fontSize: 12, color: DawadiyaColors.muted)),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ---------------- الدعم الفني ----------------
  Widget _buildSupportPage() {
    final cfg = _store.supportConfig;
    return Column(
      children: [
        const DawadiyaHeader(
            title: 'الدعم الفني', subtitle: 'نحن هنا لمساعدتك'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
            children: [
              // المحصّل: المساعد الذكي لأسئلة الميدان (الباقي، المربعات، مكان العداد)
              if (_session?.role == UserRoleType.staff)
                SettingsTile(
                  icon: Icons.smart_toy_outlined,
                  title: 'المساعد الذكي 🤖',
                  subtitle: 'كم باقي في مربعك، وين عداد، كم قريت اليوم',
                  onTap: _openAssistant,
                ),
              // العميل: المساعد والبلاغات
              if (_session?.role == UserRoleType.client &&
                  _session?.clientMeter != null) ...[
                SettingsTile(
                  icon: Icons.smart_toy_outlined,
                  title: 'المساعد الذكي 🤖',
                  subtitle: 'اسأل عن فواتيرك ومتأخراتك، أو بلّغ عن مشكلة',
                  onTap: _openAssistant,
                ),
                SettingsTile(
                  icon: Icons.report_problem_outlined,
                  title: 'رفع بلاغ',
                  subtitle: 'انقطاع، تسريب، عطل عداد، اعتراض على فاتورة',
                  onTap: () => _newReportDialog(_session!.clientMeter!),
                ),
                SettingsTile(
                  icon: Icons.assignment_outlined,
                  title: 'بلاغاتي',
                  subtitle: 'حالة بلاغاتك ورد الإدارة',
                  onTap: _openMyReports,
                ),
              ],
              SettingsTile(
                icon: Icons.chat,
                title: 'واتساب المشروع',
                subtitle: cfg.whatsappNumber.trim().isEmpty
                    ? 'لم يُضف رقم بعد'
                    : cfg.whatsappNumber,
                onTap: _openSupportDialog,
              ),
              SettingsTile(
                icon: Icons.phone,
                title: 'رقم الدعم الفني',
                subtitle: cfg.supportPhone.trim().isEmpty
                    ? 'لم يُضف رقم بعد'
                    : cfg.supportPhone,
                onTap: _openSupportDialog,
              ),
              if (_store.kuraimiAccount.isNotEmpty ||
                  _store.jaibWalletAccount.isNotEmpty ||
                  _store.customPaymentAccount.isNotEmpty)
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('حسابات السداد',
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                              color: DawadiyaColors.text)),
                      const SizedBox(height: 6),
                      if (_store.kuraimiAccount.isNotEmpty)
                        Text('• بنك الكريمي: ${_store.kuraimiAccount}'),
                      if (_store.jaibWalletAccount.isNotEmpty)
                        Text('• محفظة جيب: ${_store.jaibWalletAccount}'),
                      if (_store.customPaymentAccount.isNotEmpty)
                        Text('• حساب آخر: ${_store.customPaymentAccount}'),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
