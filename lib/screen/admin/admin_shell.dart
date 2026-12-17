// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// هيكل واجهة المسؤول (الشريط السفلي والصفحات)
extension _AdminShellPart on _DawadiyaControllerScreenState {
  // ---------------- واجهة المسؤول بنفس الهوية ----------------
  Widget _buildAdminShell(SessionInfo s) {
    const items = [
      DawadiyaNavItem(Icons.format_list_bulleted_rounded, 'العدادات'),
      DawadiyaNavItem(Icons.analytics, 'الإيرادات'),
      DawadiyaNavItem(Icons.history, 'الرقابة'),
      DawadiyaNavItem(Icons.settings, 'الإعدادات'),
    ];
    final idx = _navIndex.clamp(0, items.length - 1);
    final pending = _store.depositSubmissions
        .where((d) => d.status == 'قيد المراجعة')
        .length;
    const titles = ['العدادات والسداد', 'الإيرادات والأرشيف', 'سجل الرقابة', 'الإعدادات'];
    Widget content;
    switch (idx) {
      case 1:
        content = _buildRevenueArchiveTab(s);
        break;
      case 2:
        content = _buildAuditTab();
        break;
      case 3:
        content = _isOfflineSession
            ? _offlineBlockedPage('الإعدادات والحسابات')
            : _buildAdminSettingsPage(s, pending);
        break;
      default:
        content = _buildMetersAndPaymentsTab(s);
    }
    final Widget body = Column(
      children: [
        DawadiyaHeader(
          title: titles[idx],
          subtitle: _focusedMeter != null
              ? 'عداد ${_focusedMeter!.meterNumber} — ${_focusedMeter!.clientName}'
              : (s.isOwner
                  ? 'المالك'
                  : (s.adminAccount?.name ?? s.displayName)),
          onBack: _focusedMeter != null
              ? () => setState(() => _focusedMeter = null)
              : null,
          trailing: pending > 0 && idx != 3
              ? Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: ActionChip(
                    avatar: const Icon(Icons.account_balance_wallet,
                        size: 18, color: Colors.white),
                    backgroundColor: DawadiyaColors.danger,
                    label: Text('$pending طلب شحن',
                        style: const TextStyle(color: Colors.white)),
                    onPressed: _openAdminWalletRequestsModal,
                  ),
                )
              : null,
        ),
        Expanded(
          child: idx == 3
              ? content
              : idx == 0
                  // العدادات: خلفية فاتحة كاملة والبطاقات طايرة عليها (بدون الحاوية)
                  ? Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            DawadiyaColors.tint(const Color(0xFFEFF6FF)),
                            DawadiyaColors.tint(const Color(0xFFE1EEFB)),
                          ],
                        ),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: content,
                    )
                  : Container(
                  margin: EdgeInsets.fromLTRB(8, 0, 8, isWideScreen(context) ? 16 : 92),
                  decoration: BoxDecoration(
                    color: DawadiyaColors.panel,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: content,
                ),
        ),
      ],
    );
    return _shellScaffold(
      body: body,
      items: items,
      index: idx,
      onTab: (i) => setState(() {
        _navIndex = i;
        _focusedMeter = null;
      }),
    );
  }

  Widget _backupReminderCard() {
    final last = _store.lastBackupAt;
    final days = last == null ? null : DateTime.now().difference(last).inDays;
    return GlassCard(
      color: DawadiyaColors.tint(const Color(0xFFFFF3E0)),
      child: Row(
        children: [
          const Icon(Icons.backup_outlined, color: DawadiyaColors.warning, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              days == null
                  ? 'لم تُؤخذ أي نسخة احتياطية بعد. خذ نسخة من: الخصوصية والأمان ← النسخ الاحتياطي.'
                  : 'آخر نسخة احتياطية قبل $days يوم. خذ نسخة جديدة من: الخصوصية والأمان ← النسخ الاحتياطي.',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: DawadiyaColors.text),
            ),
          ),
        ],
      ),
    );
  }
}
