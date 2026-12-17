// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// الرئيسية للعميل والإشعارات
extension _ClientDashboardPart on _DawadiyaControllerScreenState {
  // ---------------- الرئيسية للعميل: ملخص ----------------
  Widget _buildClientDashboard(MeterRecord meter) {
    final months = MeterRecord.sortMonthsChronologically(meter.billedMonths);
    final lastMonth = months.isEmpty ? null : months.last;
    final due = meter.totalUnpaidAmount;
    final unread = meter.unreadNotifications;
    String? lastReadMonth;
    for (final m in months.reversed) {
      if (meter.monthCurrentReadings.containsKey(m)) {
        lastReadMonth = m;
        break;
      }
    }

    Widget stat(IconData icon, String label, String value, Color color,
            {VoidCallback? onTap}) =>
        Expanded(
          child: GlassCard(
            margin: const EdgeInsets.only(bottom: 10),
            onTap: onTap,
            child: Column(
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(height: 4),
                Text(label,
                    style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
                FittedBox(
                  child: Text(value,
                      style: TextStyle(
                          fontSize: 19, fontWeight: FontWeight.w900, color: color)),
                ),
              ],
            ),
          ),
        );

    return Column(
      children: [
        DawadiyaHeader(
          title: 'الرئيسية',
          subtitle: kProjectName,
          trailing: Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                tooltip: 'الإشعارات',
                onPressed: () => _openClientNotifications(meter),
                icon: const Icon(Icons.notifications, color: Colors.white, size: 28),
              ),
              if (unread > 0)
                Positioned(
                  right: 4,
                  top: 4,
                  child: CircleAvatar(
                    radius: 9,
                    backgroundColor: DawadiyaColors.danger,
                    child: Text('$unread',
                        style: const TextStyle(fontSize: 11, color: Colors.white)),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
            children: [
              _clientHeroCard(meter),
              Row(
                children: [
                  stat(
                    due > 0 ? Icons.error_outline : Icons.check_circle,
                    'المستحق عليك',
                    '${due.toStringAsFixed(2)} ر.ي',
                    due > 0 ? DawadiyaColors.danger : DawadiyaColors.success,
                    onTap: () => setState(() => _clientTab = 1),
                  ),
                  const SizedBox(width: 10),
                  stat(
                    Icons.account_balance_wallet,
                    'رصيد محفظتي',
                    '${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                    DawadiyaColors.blue,
                    onTap: () => _openWalletPage(meter),
                  ),
                ],
              ),
              if (lastMonth != null)
                GlassCard(
                  onTap: () => _openOfficialInvoiceDialog(meter, lastMonth),
                  child: Row(
                    children: [
                      const Icon(Icons.receipt_long,
                          color: DawadiyaColors.blue, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('آخر فاتورة: $lastMonth',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: DawadiyaColors.text)),
                            Text(
                              'المبلغ ${meter.amountForMonth(lastMonth).toStringAsFixed(2)} ر.ي • '
                              'المتبقي ${meter.remainingForMonth(lastMonth).toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_left, color: DawadiyaColors.blue),
                    ],
                  ),
                ),
              if (lastReadMonth != null)
                GlassCard(
                  child: Row(
                    children: [
                      const Icon(Icons.speed, color: DawadiyaColors.blue, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('آخر قراءة: $lastReadMonth',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: DawadiyaColors.text)),
                            Text(
                              'القراءة ${meter.monthCurrentReadings[lastReadMonth]!.toStringAsFixed(0)} • '
                              'الاستهلاك ${meter.consumptionForMonth(lastReadMonth, meter.monthCurrentReadings[lastReadMonth]!).toStringAsFixed(0)} م³',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (meter.notifications.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 6, 4, 8),
                  child: Text('آخر الإشعارات',
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16)),
                ),
                for (final n in meter.notifications.take(3)) _notificationCard(n),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _notificationCard(Map<String, dynamic> n) {
    final unread = n['read'] != true;
    return GlassCard(
      color: unread ? DawadiyaColors.tint(const Color(0xFFE3F2FD)) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(unread ? Icons.notifications_active : Icons.notifications_none,
              color: DawadiyaColors.blue),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${n['title'] ?? ''}',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                Text('${n['body'] ?? ''}', style: const TextStyle(fontSize: 13)),
                Text('${n['date'] ?? ''}',
                    style: TextStyle(fontSize: 11.5, color: DawadiyaColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openClientNotifications(MeterRecord meter) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(14),
          children: [
            const Center(
              child: Text('الإشعارات',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 10),
            if (meter.notifications.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: Text('لا توجد إشعارات')),
              ),
            for (final n in meter.notifications) _notificationCard(n),
          ],
        ),
      ),
    );
    if (meter.unreadNotifications > 0) {
      setState(meter.markNotificationsRead);
      // تنرسل «مقروءة» للسيرفر، عشان ما ترجع جديدة بعد الدخول مرة ثانية
      await _saveStore();
    }
  }
}
