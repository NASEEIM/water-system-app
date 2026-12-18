// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// تبويب العدادات: البحث والفلاتر والبطاقات

extension _MetersTabPart on _DawadiyaControllerScreenState {
  Widget _buildAdminStaffBody(SessionInfo session) {
    if (session.role != UserRoleType.admin) {
      return _buildStaffWorkspace(session);
    }
    if (_navIndex == 0) {
      return _buildMetersAndPaymentsTab(session);
    } else if (_navIndex == 1) {
      return _buildRevenueArchiveTab(session);
    } else {
      return _buildAuditTab();
    }
  }

  Widget _buildMetersAndPaymentsTab(SessionInfo session) {
    final bool isAdmin = session.role == UserRoleType.admin;
    final bool isStaff = session.role == UserRoleType.staff;
    final bool canAddMeter = isAdmin;

    final monthsList = _collectKnownMonths();
    if (_selectedMonthFilter != 'جميع الشهور' &&
        !monthsList.contains(_selectedMonthFilter)) {
      _selectedMonthFilter =
          monthsList.isNotEmpty ? monthsList.last : 'ديسمبر 2026';
    }

    final selectedIdx = monthsList.indexOf(_selectedMonthFilter);
    final filteredMeters = _store.meters.where((m) {
      if (m.isArchived) return false;
      if (_focusedMeter != null && m.id != _focusedMeter!.id) return false;
      // العداد يظهر في أي شهر كان موجود فيه (انضاف قبله أو فيه)، مو بس لو له فاتورة فيه.
      // قبل: عداد آخر قراءته نوفمبر يختفي من «ديسمبر» وتطلع الصفحة فاضية.
      final createdIdx = monthsList.indexOf(m.createdMonth);
      final matchesMonth = _selectedMonthFilter == 'جميع الشهور' ||
          m.billedMonths.contains(_selectedMonthFilter) ||
          createdIdx < 0 ||
          selectedIdx < 0 ||
          createdIdx <= selectedIdx;
      final q = _searchQuery.trim().toLowerCase();
      final matchesQuery = q.isEmpty ||
          m.clientName.toLowerCase().contains(q) ||
          m.meterNumber.toLowerCase().contains(q) ||
          m.meterUsername.toLowerCase().contains(q);
      if (_adminZone != null && m.zoneName.trim() != _adminZone) return false;
      if (_adminSquare != null && m.squareName.trim() != _adminSquare) {
        return false;
      }
      if (_onlyNeverLoggedIn && m.passwordChanged) return false;
      return matchesMonth && matchesQuery;
    }).toList()
      ..sort((a, b) {
        final na = int.tryParse(a.meterNumber);
        final nb = int.tryParse(b.meterNumber);
        if (na != null && nb != null) return na.compareTo(nb);
        return a.meterNumber.compareTo(b.meterNumber);
      });

    // قوائم المناطق والمربعات تُبنى تلقائياً من العدادات الموجودة
    final activeForFilters = _store.meters.where((m) => !m.isArchived);
    final adminZones = activeForFilters
        .map((m) => m.zoneName.trim())
        .where((z) => z.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (_adminZone != null && !adminZones.contains(_adminZone)) _adminZone = null;
    final adminSquares = activeForFilters
        .where((m) => _adminZone == null || m.zoneName.trim() == _adminZone)
        .map((m) => m.squareName.trim())
        .where((q) => q.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (_adminSquare != null && !adminSquares.contains(_adminSquare)) {
      _adminSquare = null;
    }

    final anyFilter = _adminZone != null || _adminSquare != null || _onlyNeverLoggedIn;
    final neverLoggedIn = activeForFilters.where((m) => !m.passwordChanged).length;
    return Column(
      children: [
        if (_metersControlsOpen)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Container(
            decoration: BoxDecoration(
              color: DawadiyaColors.tint(const Color(0xFFF3F8FF)).withOpacity(0.96),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withOpacity(0.7)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0A2A66).withOpacity(0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: Column(
                children: [
                  if (isStaff && session.staffAccount != null) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            _focusedMeter != null
                                ? 'الموظف: ${session.displayName} • عداد محدد: ${_focusedMeter!.meterNumber} (اضغط رجوع للعودة للقائمة)'
                                : 'الموظف: ${session.displayName} • الوظيفة: محصّل (إضافة قراءة جديدة فقط)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: DawadiyaColors.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 14),
                  ],
                  // الترتيب: إضافة عداد ← الشهور ← المنطقة ← المربع (بنفس الشكل)
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    // بدون هوامش الشاشة التلقائية (كانت تسوي فراغ كبير تحت الأزرار)
                    padding: EdgeInsets.zero,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 4.1,
                    children: [
                      if (canAddMeter)
                        _filterPill(
                          icon: Icons.add,
                          label: 'إضافة عداد',
                          onTap: () async {
                            final choice = await _pickAddMode();
                            if (choice == null) return;
                            if (choice.startsWith('إضافة سريعة')) {
                              await _openQuickAddPage(session);
                            } else {
                              await _openAddMeterDialog(
                                session,
                                defaultMonth: _selectedMonthFilter == 'جميع الشهور'
                                    ? 'ديسمبر 2026'
                                    : _selectedMonthFilter,
                              );
                            }
                          },
                        ),
                      _filterPill(
                        icon: Icons.calendar_month,
                        label: _selectedMonthFilter,
                        onTap: () async {
                          final v = await _pickFromList('فلترة الشهور والسنوات',
                              ['جميع الشهور', ...monthsList], _selectedMonthFilter);
                          if (v != null) setState(() => _selectedMonthFilter = v);
                        },
                      ),
                      if (isAdmin)
                        _filterPill(
                          icon: Icons.map_outlined,
                          label: _adminZone ?? 'كل المناطق',
                          onTap: () async {
                            final v = await _pickFromList('المنطقة',
                                ['كل المناطق', ...adminZones], _adminZone ?? 'كل المناطق');
                            if (v != null) {
                              setState(() {
                                _adminZone = v == 'كل المناطق' ? null : v;
                                _adminSquare = null;
                              });
                            }
                          },
                        ),
                      if (isAdmin)
                        _filterPill(
                          icon: Icons.grid_view,
                          label: _adminSquare ?? 'كل المربعات',
                          onTap: () async {
                            final v = await _pickFromList('المربع',
                                ['كل المربعات', ...adminSquares], _adminSquare ?? 'كل المربعات');
                            if (v != null) {
                              setState(() => _adminSquare = v == 'كل المربعات' ? null : v);
                            }
                          },
                        ),
                    ],
                  ),
                  // العملاء اللي لسا على الكلمة المؤقتة (ما دخلوا التطبيق ولا غيّروها)
                  if (isAdmin && (neverLoggedIn > 0 || _onlyNeverLoggedIn))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FilterChip(
                          selected: _onlyNeverLoggedIn,
                          avatar: const Icon(Icons.no_accounts_outlined, size: 18),
                          label: Text('ما دخلوا التطبيق للحين ($neverLoggedIn)'),
                          onSelected: (v) => setState(() => _onlyNeverLoggedIn = v),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
          child: Row(
            children: [
              Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: DawadiyaColors.tint(Colors.white),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: const Color(0xFFC9DDF4)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0A2A66).withOpacity(0.08),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: TextField(
              style: TextStyle(color: DawadiyaColors.text, fontSize: 15),
              decoration: InputDecoration(
                hintText: 'بحث باسم العميل أو رقم العداد...',
                hintStyle: TextStyle(color: DawadiyaColors.muted, fontSize: 14.5),
                prefixIcon: const Icon(Icons.search_rounded, color: DawadiyaColors.blue, size: 24),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
          ),
              ),
              const SizedBox(width: 8),
              // زر الفلتر منفصل: يطوي أزرار الفلترة عشان تبان عدادات أكثر
              Material(
                color: _metersControlsOpen
                    ? DawadiyaColors.blue
                    : DawadiyaColors.tint(Colors.white),
                shape: const CircleBorder(side: BorderSide(color: Color(0xFFC9DDF4))),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() => _metersControlsOpen = !_metersControlsOpen),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Icon(Icons.tune_rounded,
                            color: _metersControlsOpen ? Colors.white : DawadiyaColors.blue),
                        if (!_metersControlsOpen && anyFilter)
                          Positioned(
                            top: 11,
                            right: 11,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                  color: DawadiyaColors.danger, shape: BoxShape.circle),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filteredMeters.isEmpty
              ? const Center(
                  child:
                      Text('لا توجد عدادات نشطة مطابقة للفلترة أو البحث الحالي.'),
                )
              : Builder(builder: (context) {
                  Widget item(BuildContext ctx, int i) {
                    final m = filteredMeters[i];
                    final sortedMonths =
                        MeterRecord.sortMonthsChronologically(m.billedMonths);
                    final activeMonth = _selectedMonthFilter == 'جميع الشهور'
                        ? (sortedMonths.isNotEmpty
                            ? sortedMonths.last
                            : 'ديسمبر 2026')
                        : _selectedMonthFilter;
                    // شكل مختصر: اسم العميل ورقم العداد فقط، والتفاصيل في الفاتورة
                    return _meterListCard(
                      m,
                      onTap: isStaff
                          ? () => setState(() => _focusedMeter = m)
                          : () => _openAdminMeterActions(session, m, activeMonth),
                    );
                  }
                  // نسخة الكمبيوتر: البطاقات في أعمدة بدل قائمة وحدة
                  if (isWideScreen(context)) {
                    return GridView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 420,
                        mainAxisExtent: 76,
                        crossAxisSpacing: 12,
                      ),
                      itemCount: filteredMeters.length,
                      itemBuilder: item,
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
                    itemCount: filteredMeters.length,
                    itemBuilder: item,
                  );
                }),
        ),
      ],
    );
  }

  /// زر فلترة لامع بشكل كبسولة (نفس التصميم)
  Widget _filterPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2B86F0), Color(0xFF1565C0), Color(0xFF0D47A1)],
        ),
        border: Border.all(color: Colors.white.withOpacity(0.35)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1565C0).withOpacity(0.35),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 19, color: Colors.white),
                const SizedBox(width: 6),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.5)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// أيقونة قطرة الماء وداخلها عداد (نفس التصميم)
  Widget _meterDropIcon({double size = 54}) => SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          ShaderMask(
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF64B5F6), Color(0xFF1E88E5), Color(0xFF0D47A1)],
            ).createShader(r),
            child: Icon(Icons.water_drop_rounded, size: size, color: Colors.white),
          ),
          Positioned(
            bottom: size * 0.12,
            child: Container(
              width: size * 0.44,
              height: size * 0.44,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF0D47A1), width: 2),
              ),
              child: Icon(Icons.speed_rounded, size: size * 0.3, color: const Color(0xFF0D47A1)),
            ),
          ),
        ]),
      );

  /// بطاقة العداد المختصرة: قطرة صغيرة في مربع فاتح، الاسم ورقم العداد، فاصل، والسهم.
  /// قصيرة (تبان 6 تقريباً في الشاشة) وارتفاعها مريح للضغط.
  Widget _meterListCard(MeterRecord m, {required VoidCallback onTap, Widget? badge}) {
    Widget divider() => Container(
          width: 1,
          height: 30,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          color: const Color(0xFFD3E3F5),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: DawadiyaColors.tint(Colors.white),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withOpacity(0.8)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0A2A66).withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: DawadiyaColors.tint(const Color(0xFFE8F2FD)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: _meterDropIcon(size: 30),
                  ),
                  divider(),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          m.clientName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15.5,
                            color: DawadiyaColors.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'رقم العداد: ${m.meterNumber}',
                          style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
                        ),
                      ],
                    ),
                  ),
                  if (badge != null) ...[badge, const SizedBox(width: 4)],
                  divider(),
                  const Icon(Icons.chevron_left_rounded, color: DawadiyaColors.blue, size: 26),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// اختيار طريقة إضافة العداد بأزرار بنفس تنسيق أزرار الفلترة (واضحة في الوضعين)
  Future<String?> _pickAddMode() {
    Widget pill(BuildContext ctx, IconData icon, String label) => SizedBox(
          height: 52,
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: DawadiyaColors.blue,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
            onPressed: () => Navigator.pop(ctx, label),
            icon: Icon(icon, size: 20),
            label: Text(label,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          ),
        );
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('إضافة عداد',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text)),
              const SizedBox(height: 14),
              pill(ctx, Icons.add_circle_outline, 'إضافة عداد (كامل)'),
              const SizedBox(height: 10),
              pill(ctx, Icons.flash_on, 'إضافة سريعة (متتابعة)'),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _pickFromList(
      String title, List<String> options, String current) {
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            children: [
              Text(title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text)),
              const SizedBox(height: 6),
              for (final o in options)
                ListTile(
                  dense: true,
                  title: Text(o,
                      style: TextStyle(fontSize: 14.5, color: DawadiyaColors.text)),
                  trailing: o == current
                      ? const Icon(Icons.check, color: DawadiyaColors.blue)
                      : null,
                  onTap: () => Navigator.pop(ctx, o),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<String> _knownZones() => _store.meters
      .map((m) => m.zoneName.trim())
      .where((z) => z.isNotEmpty)
      .toSet()
      .toList()
    ..sort();

  List<String> _knownSquares(String zone) => _store.meters
      .where((m) => zone.trim().isEmpty || m.zoneName.trim() == zone.trim())
      .map((m) => m.squareName.trim())
      .where((q) => q.isNotEmpty)
      .toSet()
      .toList()
    ..sort();

  /// زر يعرض القيم الموجودة لاختيارها (يمنع كتابة نفس المربع بطريقتين)
  Widget? _suggestionsButton(
      TextEditingController ctrl, List<String> values, VoidCallback onPicked) {
    if (values.isEmpty) return null;
    return PopupMenuButton<String>(
      tooltip: 'اختر من الموجود',
      icon: const Icon(Icons.arrow_drop_down_circle_outlined),
      onSelected: (v) {
        ctrl.text = v;
        onPicked();
      },
      itemBuilder: (_) => [
        for (final v in values) PopupMenuItem(value: v, child: Text(v)),
      ],
    );
  }

  /// المالك فقط: تعيين كلمة مرور جديدة للعميل (تظهر له توصية التغيير بعدها)
  Future<void> _ownerResetCustomerPassword(MeterRecord m) async {
    if (_needsNet('تغيير كلمة مرور العميل')) return;
    if (!(_session?.isOwner ?? false)) return;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('كلمة مرور ${m.clientName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'كلمة المرور الجديدة (4 أرقام على الأقل)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text('أعطها للعميل، وسيُطلب منه تغييرها بعد الدخول.',
                style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final np = ctrl.text.trim();
    if (np.length < 4) {
      _showSnack('كلمة المرور 4 أرقام أو أحرف على الأقل.', isError: true);
      return;
    }
    m.password = PasswordSecurityUtil.hashPassword(np);
    m.passwordChanged = false;
    _sync?.send('patch_meter', {
      'meterId': m.id,
      'fields': {'password': m.password}
    }, meterId: m.id);
    _addLog(
      category: 'password',
      monthKey: _selectedMonthFilter,
      title: 'تعيين كلمة مرور عميل — المالك',
      details: 'عيّن المالك كلمة مرور جديدة للعميل ${m.clientName} (عداد ${m.meterNumber}).',
      actor: 'المالك',
    );
    await _saveStore();
    _showSnack('تم تعيين كلمة المرور الجديدة.');
  }

  /// صفحة العداد عند المسؤول: الاسم والرقم والمستحق + أزرار مربعة للإجراءات
  Future<void> _openAdminMeterActions(
      SessionInfo session, MeterRecord m, String activeMonth) async {
    final monthPaid = m.isMonthPaid(activeMonth);
    Widget tile(IconData icon, String label, Color color, VoidCallback onTap) {
      return Material(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(height: 6),
                Text(label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: color)),
              ],
            ),
          ),
        ),
      );
    }

    await showModalBottomSheet(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        void go(VoidCallback action) {
          Navigator.pop(ctx);
          action();
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(m.clientName,
                    style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: DawadiyaColors.text)),
                Text('رقم العداد: ${m.meterNumber}',
                    style: TextStyle(fontSize: 14, color: DawadiyaColors.muted)),
                const SizedBox(height: 6),
                Text(
                  'المستحق: ${m.totalUnpaidAmount.toStringAsFixed(2)} ر.ي • الشهر: $activeMonth',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: m.totalUnpaidAmount > 0
                        ? DawadiyaColors.danger
                        : DawadiyaColors.success,
                  ),
                ),
                const SizedBox(height: 14),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.15,
                  children: [
                    tile(Icons.add_chart, 'إضافة قراءة', DawadiyaColors.blue,
                        () => go(() => _openAddNewReadingDialog(session, m))),
                    tile(Icons.receipt_long, 'الفاتورة', DawadiyaColors.blue,
                        () => go(() => _openOfficialInvoiceDialog(m, activeMonth,
                            canEdit: true))),
                    tile(monthPaid ? Icons.undo : Icons.payments,
                        monthPaid ? 'إلغاء السداد' : 'تسديد',
                        DawadiyaColors.blue,
                        () => go(() => _handlePaymentAction(session, m, activeMonth))),
                    tile(Icons.calendar_month, 'مراجعة الشهور', DawadiyaColors.blue,
                        () => go(() => _openMeterMonthsHistoryDialog(m))),
                    tile(Icons.swap_horizontal_circle_outlined, 'استبدال العداد',
                        DawadiyaColors.blue,
                        () => go(() => _openMeterReplaceDialog(session, m))),
                    tile(Icons.archive_outlined, 'أرشفة', DawadiyaColors.danger,
                        () => go(() => _archiveMeter(session, m, activeMonth))),
                    if (session.isOwner)
                      tile(Icons.key, 'كلمة مرور العميل', DawadiyaColors.blue,
                          () => go(() => _ownerResetCustomerPassword(m))),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
