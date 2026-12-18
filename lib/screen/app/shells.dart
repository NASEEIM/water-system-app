// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// هياكل الواجهات حسب الدور (عميل، موظف، مسؤول)

extension _ShellsPart on _DawadiyaControllerScreenState {
  Widget _buildMainScaffold() {
    final s = _session!;
    final isClient = s.role == UserRoleType.client;
    final isAdmin = s.role == UserRoleType.admin;
    if (isClient) return _buildClientShell(s);
    if (!isAdmin) return _buildStaffShell(s);
    return _buildAdminShell(s);
  }

  // ===================================================================
  // واجهة العميل والموظف بالهوية الجديدة (شريط سفلي)
  // ===================================================================
  Widget _shellScaffold({
    required Widget body,
    required List<DawadiyaNavItem> items,
    required int index,
    required ValueChanged<int> onTab,
  }) {
    // نسخة الكمبيوتر (شاشة عريضة): قائمة جانبية، والمحتوى في الوسط
    if (isWideScreen(context)) {
      return Scaffold(
        backgroundColor: DawadiyaColors.navy,
        body: WaterBackground(
          child: SafeArea(
            child: Row(children: [
              _sideNav(items, index, onTab),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: _withSupportBubble(_isOfflineSession
                        ? Column(children: [_offlineBanner(), Expanded(child: body)])
                        : body),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: DawadiyaColors.navy,
      extendBody: true,
      body: WaterBackground(
        child: SafeArea(
          bottom: false,
          child: _withSupportBubble(_isOfflineSession
              ? Column(children: [_offlineBanner(), Expanded(child: body)])
              : body),
        ),
      ),
      bottomNavigationBar: DawadiyaBottomNav(
        items: items,
        index: index,
        onChanged: onTab,
      ),
    );
  }

  /// القائمة الجانبية لنسخة الكمبيوتر
  Widget _sideNav(List<DawadiyaNavItem> items, int index, ValueChanged<int> onTab) {
    return Container(
      width: 210,
      margin: const EdgeInsets.fromLTRB(0, 12, 12, 12),
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
      decoration: BoxDecoration(
        color: DawadiyaTheme.isDark ? const Color(0xF0162238) : Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 18),
          child: Column(children: [
            Icon(Icons.water_drop_rounded, color: DawadiyaColors.blue, size: 40),
            SizedBox(height: 6),
            Text('مياه الداودية',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: DawadiyaColors.blue)),
          ]),
        ),
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: i == index ? DawadiyaColors.blue : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onTab(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                  child: Row(children: [
                    Icon(items[i].icon, color: i == index ? Colors.white : DawadiyaColors.blue),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(items[i].label,
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: i == index
                                  ? Colors.white
                                  : (DawadiyaTheme.isDark ? Colors.white : DawadiyaColors.navy))),
                    ),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _buildClientShell(SessionInfo s) {
    final meter = s.clientMeter;
    if (meter == null) {
      return const Scaffold(
          body: Center(child: Text('لا توجد بيانات مرتبطة بهذا العداد.')));
    }
    const items = [
      DawadiyaNavItem(Icons.home_rounded, 'الرئيسية'),
      DawadiyaNavItem(Icons.receipt_long, 'فواتيري'),
      DawadiyaNavItem(Icons.headset_mic, 'الدعم الفني'),
      DawadiyaNavItem(Icons.settings, 'الإعدادات'),
    ];
    Widget body;
    switch (_clientTab) {
      case 1:
        body = _buildClientHomePage(meter);
        break;
      case 2:
        body = _buildSupportPage();
        break;
      case 3:
        body = _buildSettingsPage(s);
        break;
      default:
        body = _buildClientDashboard(meter);
    }
    return _shellScaffold(
      body: body,
      items: items,
      index: _clientTab,
      onTab: (i) => setState(() => _clientTab = i),
    );
  }

  // صورة/خلفية العميل الصغيرة (دائرة)
  Widget _clientAvatar(MeterRecord meter, {double radius = 28}) {
    final hasBg = meter.avatarImagePath.isNotEmpty || meter.avatarPreset.isNotEmpty;
    if (!hasBg) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: DawadiyaColors.deep,
        child: Icon(Icons.person, color: Colors.white, size: radius * 1.05),
      );
    }
    return SizedBox(
      width: radius * 2,
      height: radius * 2,
      child: ProfileBackground(
        imagePath: meter.avatarImagePath,
        presetId: meter.avatarPreset,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }

  // بطاقة العميل بخلفيته المختارة
  Widget _clientHeroCard(MeterRecord meter, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ProfileBackground(
        imagePath: meter.avatarImagePath,
        presetId: meter.avatarPreset,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                    color: Colors.white, shape: BoxShape.circle),
                child: const CircleAvatar(
                  radius: 26,
                  backgroundColor: DawadiyaColors.deep,
                  child: Icon(Icons.person, color: Colors.white, size: 28),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(meter.clientName,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            shadows: [Shadow(color: DawadiyaColors.muted, blurRadius: 6)])),
                    Text('رقم العداد: ${meter.meterNumber}',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            shadows: [Shadow(color: DawadiyaColors.muted, blurRadius: 6)])),
                  ],
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
        ),
      ),
    );
  }
}
