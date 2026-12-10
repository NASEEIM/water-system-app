// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _AnnouncementsPart on _DawadiyaControllerScreenState {
  /// التنبيهات الشغّالة اللي تخص المستخدم الحالي
  List<Announcement> _myActiveAnnouncements() {
    final sync = _sync;
    final s = _session;
    if (sync == null || s == null) return const [];
    final now = DateTime.now().toUtc();
    return [
      for (final a in sync.announcements)
        if (a.isActiveAt(now) &&
            (s.role != UserRoleType.client ||
                s.clientMeter == null ||
                a.targetsMeter(s.clientMeter!)) &&
            (s.role != UserRoleType.staff || a.toStaff))
          a
    ];
  }

  List<Widget> _topBanners(SessionInfo s) {
    final out = <Widget>[];
    final u = _updater;
    if (u != null && u.hasUpdate) {
      out.add(Material(
        color: const Color(0xFF2E7D32),
        child: InkWell(
          onTap: () => _startUpdate(u.latest!),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.system_update, color: Colors.white),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('فيه تحديث جديد للتطبيق',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: Colors.white, foregroundColor: const Color(0xFF2E7D32)),
                  onPressed: () => _startUpdate(u.latest!),
                  child: const Text('تحديث'),
                ),
              ],
            ),
          ),
        ),
      ));
    }
    if (s.role != UserRoleType.admin) {
      for (final a in _myActiveAnnouncements().take(3)) {
        out.add(Material(
          color: _announcementColor(a.kind),
          child: InkWell(
            onTap: () => _showAnnouncementDialog(a),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                children: [
                  Icon(_announcementIcon(a.kind), color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('${Announcement.kindLabels[a.kind]}: ${a.title}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                  const Icon(Icons.chevron_left, color: Colors.white),
                ],
              ),
            ),
          ),
        ));
      }
    }
    return out;
  }

  Future<void> _showAnnouncementDialog(Announcement a) {
    final color = _announcementColor(a.kind);
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(_announcementIcon(a.kind), color: color, size: 40),
        title: Text(a.title, textAlign: TextAlign.center),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                    color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(20)),
                child: Text(Announcement.kindLabels[a.kind] ?? '',
                    style: TextStyle(color: color, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 12),
              Text(a.body, style: const TextStyle(fontSize: 15, height: 1.5)),
              if (DateTime.tryParse(a.until) != null) ...[
                const SizedBox(height: 10),
                Text('ينتهي: ${formatFullTimestamp(DateTime.parse(a.until).toLocal())}',
                    style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام')),
        ],
      ),
    );
  }

  /// التنبيه الشغّال يطلع لكل حساب كل مرة يفتح التطبيق أو يدخل،
  /// لين المالك أو المسؤول ينهيه
  Future<void> _maybeShowAnnouncements() async {
    final sync = _sync;
    final s = _session;
    if (sync == null || s == null || s.role == UserRoleType.admin) return;
    if (_announcementOpen || _forcedUpdateOpen || !mounted) return;
    final account = s.role == UserRoleType.client
        ? 'c:${s.clientMeter?.id ?? s.username}'
        : 's:${s.username.toLowerCase()}';
    final toShow = [
      for (final a in _myActiveAnnouncements())
        if (!_announcementsShown.contains('$account|${a.id}')) a
    ];
    if (toShow.isEmpty) return;
    _announcementOpen = true;
    try {
      for (final a in toShow) {
        if (!mounted || _session != s) break;
        _announcementsShown.add('$account|${a.id}');
        await _showAnnouncementDialog(a);
      }
    } finally {
      _announcementOpen = false;
    }
  }

  String _announcementShareText(Announcement a) =>
      '${a.kind == 'outage' ? '🔴' : a.kind == 'maintenance' ? '🟠' : '🔵'} '
      '${Announcement.kindLabels[a.kind]} — مشروع مياه الداودية\n'
      '${a.title}\n\n${a.body}'
      '${a.audience == 'all' ? '' : '\n\n(${a.audienceLabel})'}';

  Future<void> _openAnnouncementsPage() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('تنبيه العملاء يحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    await sync.pull();
    if (!mounted) return;
    await _pushThemedPage('تنبيه العملاء', 'يظهر لكل عميل يفتح التطبيق', (setLocal) {
      final now = DateTime.now().toUtc();
      final active = [for (final a in sync.announcements) if (a.isActiveAt(now)) a];
      final ended = [for (final a in sync.announcements) if (!a.isActiveAt(now)) a];
      Widget card(Announcement a, bool isActive) => GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(_announcementIcon(a.kind), color: _announcementColor(a.kind)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(a.title,
                          style: TextStyle(
                              fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(a.body, style: TextStyle(color: DawadiyaColors.text)),
                const SizedBox(height: 6),
                Text(
                  '${a.audienceLabel}${a.toStaff ? ' + الموظفين' : ''} • '
                  '${a.createdBy}${isActive ? '' : ' • انتهى'}',
                  style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                ),
                if (isActive)
                  Wrap(
                    spacing: 6,
                    children: [
                      TextButton.icon(
                        onPressed: () => Share.share(_announcementShareText(a)),
                        icon: const Icon(Icons.share),
                        label: const Text('مشاركة عبر واتساب'),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: const Text('إنهاء التنبيه'),
                              content: Text('يختفي "${a.title}" من عند العملاء الحين.'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(c, false),
                                    child: const Text('إلغاء')),
                                FilledButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: const Text('إنهاء')),
                              ],
                            ),
                          );
                          if (ok != true) return;
                          a.endedAt = DateTime.now().toUtc().toIso8601String();
                          sync.send('end_announcement', {'id': a.id});
                          setLocal(() {});
                        },
                        icon: const Icon(Icons.stop_circle_outlined, color: DawadiyaColors.danger),
                        label: const Text('إنهاء'),
                      ),
                    ],
                  ),
              ],
            ),
          );
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          FilledButton.icon(
            onPressed: () async {
              final a = await _editAnnouncement();
              if (a == null) return;
              sync.announcements.insert(0, a);
              sync.send('save_announcement', {'announcement': a.toJson()});
              setLocal(() {});
              _showSnack('تم نشر التنبيه ✅');
              if (!mounted) return;
              final share = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('ترسله في الواتساب بعد؟'),
                  content: const Text(
                      'يفتح الواتساب والرسالة جاهزة، وترسلها لقروب المشروع أو قائمة البث.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
                    FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('مشاركة')),
                  ],
                ),
              );
              if (share == true) await Share.share(_announcementShareText(a));
            },
            icon: const Icon(Icons.add_alert),
            label: const Text('تنبيه جديد'),
          ),
          const SizedBox(height: 10),
          if (active.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('ما فيه تنبيهات شغّالة.',
                  textAlign: TextAlign.center, style: TextStyle(color: DawadiyaColors.muted)),
            ),
          for (final a in active) card(a, true),
          if (ended.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('تنبيهات منتهية', style: TextStyle(color: DawadiyaColors.muted)),
            for (final a in ended.take(20)) card(a, false),
          ],
        ],
      );
    });
  }

  Future<Announcement?> _editAnnouncement() async {
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    var kind = 'outage';
    var audience = 'all';
    String? zone;
    String? square;
    var toStaff = false;
    String? err;
    final zones = _knownZones();
    return showDialog<Announcement>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final squares = zone == null ? <String>[] : _knownSquares(zone!);
          return AlertDialog(
            title: const Text('تنبيه جديد للعملاء'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'outage', label: Text('عطل')),
                      ButtonSegment(value: 'maintenance', label: Text('صيانة')),
                      ButtonSegment(value: 'info', label: Text('إعلان')),
                    ],
                    selected: {kind},
                    onSelectionChanged: (v) => setD(() => kind = v.first),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    maxLength: 120,
                    decoration: const InputDecoration(
                        labelText: 'العنوان', hintText: 'انقطاع المياه', border: OutlineInputBorder()),
                  ),
                  TextField(
                    controller: bodyCtrl,
                    maxLines: 4,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                        labelText: 'التفاصيل',
                        hintText: 'عطل في المضخة، والإصلاح المتوقع الساعة 6 مساءً',
                        border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 4),
                  const Text('لمين التنبيه؟', style: TextStyle(fontWeight: FontWeight.bold)),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'all', label: Text('الكل')),
                      ButtonSegment(value: 'zone', label: Text('منطقة')),
                      ButtonSegment(value: 'square', label: Text('مربع')),
                    ],
                    selected: {audience},
                    onSelectionChanged: (v) => setD(() => audience = v.first),
                  ),
                  if (audience != 'all') ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: zone,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'المنطقة', border: OutlineInputBorder()),
                      items: [
                        for (final z in zones) DropdownMenuItem(value: z, child: Text(z))
                      ],
                      onChanged: (v) => setD(() {
                        zone = v;
                        square = null;
                      }),
                    ),
                  ],
                  if (audience == 'square') ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: square,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'المربع', border: OutlineInputBorder()),
                      items: [
                        for (final q in squares) DropdownMenuItem(value: q, child: Text(q))
                      ],
                      onChanged: (v) => setD(() => square = v),
                    ),
                  ],
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: toStaff,
                    onChanged: (v) => setD(() => toStaff = v ?? false),
                    title: const Text('يظهر للموظفين بعد'),
                  ),
                  Text(
                    'التنبيه يطلع لكل عميل كل مرة يفتح التطبيق، لين تضغط «إنهاء».',
                    style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                  ),
                  if (err != null)
                    Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final t = titleCtrl.text.trim();
                  final b = bodyCtrl.text.trim();
                  if (t.isEmpty || b.isEmpty) {
                    setD(() => err = 'اكتب العنوان والتفاصيل.');
                    return;
                  }
                  if (audience != 'all' && zone == null) {
                    setD(() => err = 'اختر المنطقة.');
                    return;
                  }
                  if (audience == 'square' && square == null) {
                    setD(() => err = 'اختر المربع.');
                    return;
                  }
                  Navigator.pop(
                    ctx,
                    Announcement(
                      id: 'ANN${DateTime.now().microsecondsSinceEpoch}',
                      kind: kind,
                      title: t,
                      body: b,
                      audience: audience,
                      zone: audience == 'all' ? '' : zone!,
                      square: audience == 'square' ? square! : '',
                      toStaff: toStaff,
                      until: '',
                      createdAt: DateTime.now().toUtc().toIso8601String(),
                      createdBy: _actorLabel(_session!),
                    ),
                  );
                },
                child: const Text('نشر'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ======================================================== تحديث التطبيق
}
