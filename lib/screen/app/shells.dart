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
    return Scaffold(
      backgroundColor: DawadiyaColors.navy,
      extendBody: true,
      body: WaterBackground(
        child: SafeArea(
          bottom: false,
          child: _isOfflineSession
              ? Column(children: [_offlineBanner(), Expanded(child: body)])
              : body,
        ),
      ),
      bottomNavigationBar: DawadiyaBottomNav(
        items: items,
        index: index,
        onChanged: onTab,
      ),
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
