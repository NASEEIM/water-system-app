// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// أرشيف العدادات (صفحة مستقلة) وشاشة التنبيه الجديد للعملاء
extension _ArchivePagePart on _DawadiyaControllerScreenState {
  // ======================================================== أرشيف العدادات

  Future<void> _openArchivedMetersPage() {
    var query = '';
    final searchCtrl = TextEditingController();
    return _pushThemedPage('أرشيف العدادات', 'العدادات المؤرشفة: استعادة أو حذف', (setLocal) {
      final session = _session;
      final isOwner = session?.isOwner ?? false;
      final q = query.trim().toLowerCase();
      final archived = [
        for (final m in _store.meters)
          if (m.isArchived &&
              (q.isEmpty ||
                  m.clientName.toLowerCase().contains(q) ||
                  m.meterNumber.contains(q)))
            m
      ]..sort((a, b) => b.archivedAt.compareTo(a.archivedAt));

      Widget card(MeterRecord m) {
        final unpaid = m.totalUnpaidAmount;
        return GlassCard(
          accent: DawadiyaColors.danger,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: DawadiyaColors.danger.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.inventory_2_outlined, color: DawadiyaColors.danger),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m.clientName,
                        style: TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 15.5, color: DawadiyaColors.text)),
                    Text('عداد ${m.meterNumber}',
                        style: TextStyle(color: DawadiyaColors.muted, fontSize: 13)),
                  ]),
                ),
                if (unpaid > 0)
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('متبقي',
                        style: TextStyle(color: DawadiyaColors.muted, fontSize: 11.5)),
                    Text('${unpaid.toStringAsFixed(2)} ر.ي',
                        style: const TextStyle(
                            color: DawadiyaColors.danger, fontWeight: FontWeight.w900)),
                  ]),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Icon(Icons.schedule, size: 14, color: DawadiyaColors.muted),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'انأرشف: ${_archivedAtLabel(m.archivedAt)}'
                    ' • بواسطة: ${m.archivedBy.isEmpty ? 'الإدارة' : m.archivedBy}',
                    style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: DawadiyaColors.success,
                        minimumSize: const Size.fromHeight(44)),
                    onPressed: session == null
                        ? null
                        : () async {
                            await _restoreArchivedMeter(session, m);
                            if (mounted) setState(() {});
                            setLocal(() {});
                          },
                    icon: const Icon(Icons.unarchive_outlined, size: 19),
                    label: const Text('استعادة'),
                  ),
                ),
                if (isOwner) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DawadiyaColors.danger,
                        side: const BorderSide(color: DawadiyaColors.danger),
                        minimumSize: const Size.fromHeight(44),
                      ),
                      onPressed: () async {
                        await _deleteMeterForever(m);
                        if (mounted) setState(() {});
                        setLocal(() {});
                      },
                      icon: const Icon(Icons.delete_forever, size: 19),
                      label: const Text('حذف نهائي'),
                    ),
                  ),
                ],
              ]),
            ],
          ),
        );
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          TextField(
            controller: searchCtrl,
            onChanged: (v) => setLocal(() => query = v),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'بحث بالاسم أو رقم العداد',
              hintStyle: const TextStyle(color: Colors.white60),
              prefixIcon: const Icon(Icons.search, color: Colors.white70),
              filled: true,
              fillColor: Colors.white.withOpacity(0.10),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
          if (archived.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('ما فيه عدادات مؤرشفة',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 15)),
            ),
          for (final m in archived) card(m),
        ],
      );
    });
  }

  /// السيرفر يرسل ISO والقديم نص جاهز: نعرض الاثنين بنفس الشكل
  String _archivedAtLabel(String raw) {
    if (raw.isEmpty) return '-';
    final d = DateTime.tryParse(raw);
    return d == null ? raw : formatFullTimestamp(d.toLocal());
  }

  int get _archivedCount => _store.meters.where((m) => m.isArchived).length;

  // ======================================================== تنبيه جديد للعملاء

  /// شاشة كاملة بنفس تصميم المالك: النوع، العنوان، التفاصيل، لمين، ومتى يطلع
  Future<Announcement?> _editAnnouncement() async {
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    var kind = 'maintenance';
    var audience = 'all';
    String? zone;
    String? square;
    var toStaff = false;
    var when = 'now'; // now | hour | day | date
    DateTime? at; // للتاريخ المحدد
    String? err;
    final zones = _knownZones();

    return Navigator.of(context).push<Announcement>(MaterialPageRoute(
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final squares = zone == null ? <String>[] : _knownSquares(zone!);

        Widget section({required IconData icon, required String title, required Widget child}) =>
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: DawadiyaColors.panel,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Icon(icon, color: DawadiyaColors.blue),
                    const SizedBox(width: 8),
                    Text(title,
                        style: TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 15.5, color: DawadiyaColors.text)),
                  ]),
                  const SizedBox(height: 10),
                  child,
                ],
              ),
            );

        Widget choice({
          required bool selected,
          required IconData icon,
          required Color color,
          required String title,
          String? sub,
          required VoidCallback onTap,
        }) =>
            Expanded(
              child: GestureDetector(
                onTap: onTap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                  decoration: BoxDecoration(
                    color: selected
                        ? color.withOpacity(0.14)
                        : DawadiyaColors.tint(const Color(0xFFF4F7FB)),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: selected ? color : DawadiyaColors.muted.withOpacity(0.25),
                        width: selected ? 2 : 1),
                  ),
                  child: Column(children: [
                    Stack(clipBehavior: Clip.none, children: [
                      Icon(icon, color: color, size: 30),
                      if (selected)
                        Positioned(
                          top: -6,
                          left: -14,
                          child: Icon(Icons.check_circle, color: color, size: 17),
                        ),
                    ]),
                    const SizedBox(height: 6),
                    Text(title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontWeight: FontWeight.w900, color: DawadiyaColors.text, fontSize: 14)),
                    if (sub != null)
                      Text(sub,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: DawadiyaColors.muted, fontSize: 11)),
                  ]),
                ),
              ),
            );

        Widget whenChip(String key, String label, IconData icon) {
          final sel = when == key;
          return Expanded(
            child: GestureDetector(
              onTap: () async {
                if (key == 'date') {
                  final now = DateTime.now();
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: at ?? now.add(const Duration(days: 1)),
                    firstDate: DateTime(now.year, now.month, now.day),
                    lastDate: now.add(const Duration(days: 60)),
                  );
                  if (d == null || !ctx.mounted) return;
                  final t = await showTimePicker(
                    context: ctx,
                    initialTime: at == null ? const TimeOfDay(hour: 6, minute: 0) : TimeOfDay.fromDateTime(at!),
                  );
                  if (t == null) return;
                  setD(() {
                    at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
                    when = 'date';
                  });
                } else {
                  setD(() => when = key);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: sel ? DawadiyaColors.blue : DawadiyaColors.tint(const Color(0xFFF4F7FB)),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: sel ? DawadiyaColors.blue : DawadiyaColors.muted.withOpacity(0.25)),
                ),
                child: Column(children: [
                  Icon(icon, size: 18, color: sel ? Colors.white : DawadiyaColors.blue),
                  const SizedBox(height: 3),
                  Text(label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: sel ? Colors.white : DawadiyaColors.text)),
                ]),
              ),
            ),
          );
        }

        DateTime? startsAt() => switch (when) {
              'hour' => DateTime.now().add(const Duration(hours: 1)),
              'day' => DateTime.now().add(const Duration(days: 1)),
              'date' => at,
              _ => null,
            };

        String whenText() {
          final s = startsAt();
          if (s == null) return 'يطلع للعملاء أول ما تنشره.';
          return 'يطلع للعملاء: ${formatFullTimestamp(s)}';
        }

        void publish() {
          final t = titleCtrl.text.trim();
          final b = bodyCtrl.text.trim();
          if (t.isEmpty || b.isEmpty) return setD(() => err = 'اكتب العنوان والتفاصيل.');
          if (audience != 'all' && zone == null) return setD(() => err = 'اختر المنطقة.');
          if (audience == 'square' && square == null) return setD(() => err = 'اختر المربع.');
          final s = startsAt();
          if (when == 'date' && (s == null || !s.isAfter(DateTime.now()))) {
            return setD(() => err = 'اختر تاريخ ووقت في المستقبل.');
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
              startsAt: s?.toUtc().toIso8601String() ?? '',
              createdAt: DateTime.now().toUtc().toIso8601String(),
              createdBy: _actorLabel(_session!),
            ),
          );
        }

        InputDecoration field(String hint) => InputDecoration(
              hintText: hint,
              filled: true,
              fillColor: DawadiyaColors.tint(const Color(0xFFF4F7FB)),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: DawadiyaColors.muted.withOpacity(0.25)),
              ),
            );

        return Scaffold(
          backgroundColor: DawadiyaColors.navy,
          body: WaterBackground(
            child: SafeArea(
              child: Column(children: [
                DawadiyaHeader(
                  title: 'تنبيه جديد للعملاء',
                  subtitle: 'أرسل تنبيهاً لعملائك بكل سهولة',
                  onBack: () => Navigator.of(ctx).pop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
                    children: [
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: DawadiyaColors.panel,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(children: [
                          choice(
                            selected: kind == 'outage',
                            icon: Icons.warning_rounded,
                            color: DawadiyaColors.danger,
                            title: 'عطل',
                            sub: 'أعطال وخدمات طارئة',
                            onTap: () => setD(() => kind = 'outage'),
                          ),
                          const SizedBox(width: 8),
                          choice(
                            selected: kind == 'maintenance',
                            icon: Icons.build_rounded,
                            color: DawadiyaColors.blue,
                            title: 'صيانة',
                            sub: 'أعمال الصيانة',
                            onTap: () => setD(() => kind = 'maintenance'),
                          ),
                          const SizedBox(width: 8),
                          choice(
                            selected: kind == 'info',
                            icon: Icons.campaign_rounded,
                            color: const Color(0xFF6A1B9A),
                            title: 'إعلان',
                            sub: 'معلومات وعروض',
                            onTap: () => setD(() => kind = 'info'),
                          ),
                        ]),
                      ),
                      section(
                        icon: Icons.title,
                        title: 'عنوان التنبيه *',
                        child: TextField(
                          controller: titleCtrl,
                          maxLength: 60,
                          decoration: field('أدخل عنوان التنبيه هنا...'),
                        ),
                      ),
                      section(
                        icon: Icons.edit_note,
                        title: 'تفاصيل التنبيه *',
                        child: TextField(
                          controller: bodyCtrl,
                          maxLines: 5,
                          maxLength: 2000,
                          decoration: field('أضف تفاصيل أكثر عن التنبيه...'),
                        ),
                      ),
                      section(
                        icon: Icons.groups_rounded,
                        title: 'لمين التنبيه؟',
                        child: Column(children: [
                          Row(children: [
                            choice(
                              selected: audience == 'all',
                              icon: Icons.groups,
                              color: DawadiyaColors.blue,
                              title: 'الكل',
                              sub: 'جميع العملاء',
                              onTap: () => setD(() => audience = 'all'),
                            ),
                            const SizedBox(width: 8),
                            choice(
                              selected: audience == 'zone',
                              icon: Icons.location_on,
                              color: DawadiyaColors.blue,
                              title: 'منطقة',
                              sub: zone ?? 'اختر المنطقة',
                              onTap: () => setD(() => audience = 'zone'),
                            ),
                            const SizedBox(width: 8),
                            choice(
                              selected: audience == 'square',
                              icon: Icons.grid_view_rounded,
                              color: DawadiyaColors.blue,
                              title: 'مربع',
                              sub: square ?? 'اختر المربع',
                              onTap: () => setD(() => audience = 'square'),
                            ),
                          ]),
                          if (audience != 'all') ...[
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              value: zone,
                              isExpanded: true,
                              decoration: field('المنطقة'),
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
                              decoration: field('المربع'),
                              items: [
                                for (final q in squares) DropdownMenuItem(value: q, child: Text(q))
                              ],
                              onChanged: (v) => setD(() => square = v),
                            ),
                          ],
                        ]),
                      ),
                      section(
                        icon: Icons.schedule,
                        title: 'يظهر للمستلمين بعد',
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            whenChip('now', 'الآن فوراً', Icons.bolt),
                            whenChip('hour', 'بعد ساعة', Icons.access_time),
                            whenChip('day', 'بعد يوم', Icons.today),
                            whenChip('date', 'محدد بتاريخ', Icons.event),
                          ]),
                          const SizedBox(height: 8),
                          Text(whenText(),
                              style: TextStyle(color: DawadiyaColors.muted, fontSize: 12.5)),
                        ]),
                      ),
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: DawadiyaColors.panel,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: SwitchListTile(
                          value: toStaff,
                          onChanged: (v) => setD(() => toStaff = v),
                          secondary: const Icon(Icons.badge_outlined, color: DawadiyaColors.blue),
                          title: Text('إظهار التنبيه للموظفين',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                          subtitle: Text('يظهر التنبيه أيضاً للمحصّلين في التطبيق',
                              style: TextStyle(color: DawadiyaColors.muted, fontSize: 12)),
                        ),
                      ),
                      if (err != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(err!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Color(0xFFFF8A80), fontWeight: FontWeight.w800)),
                        ),
                      Row(children: [
                        Expanded(
                          flex: 3,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                                backgroundColor: DawadiyaColors.blue,
                                minimumSize: const Size.fromHeight(52)),
                            onPressed: publish,
                            icon: const Icon(Icons.send_rounded),
                            label: const Text('نشر التنبيه',
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white54),
                              minimumSize: const Size.fromHeight(52),
                            ),
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.close),
                            label: const Text('إلغاء'),
                          ),
                        ),
                      ]),
                    ],
                  ),
                ),
              ]),
            ),
          ),
        );
      }),
    ));
  }
}
