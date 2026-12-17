// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// البلاغات: قائمة البلاغات وتفاصيلها والرد عليها

extension _ReportsPart on _DawadiyaControllerScreenState {
  Future<void> _newReportDialog(MeterRecord meter) async {
    if (_needsNet('رفع البلاغ')) return;
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('البلاغ يحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    var kind = 'outage';
    final textCtrl = TextEditingController();
    String imagePath = '';
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('بلاغ عن مشكلة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: kind,
                  decoration: const InputDecoration(
                      labelText: 'نوع المشكلة', border: OutlineInputBorder()),
                  items: [
                    for (final e in _reportKindLabels.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value))
                  ],
                  onChanged: (v) => setD(() => kind = v ?? kind),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: textCtrl,
                  maxLines: 4,
                  maxLength: 1500,
                  decoration: const InputDecoration(
                      labelText: 'التفاصيل (وين، من متى، وش صار)', border: OutlineInputBorder()),
                ),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        final p = await _pickImagePath(fromCamera: true);
                        if (p != null) setD(() => imagePath = p);
                      },
                      icon: const Icon(Icons.photo_camera),
                      label: const Text('صورة'),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final p = await _pickImagePath();
                        if (p != null) setD(() => imagePath = p);
                      },
                      icon: const Icon(Icons.photo_library),
                      label: const Text('من المعرض'),
                    ),
                    if (imagePath.isNotEmpty) const Icon(Icons.check_circle, color: Colors.green),
                  ],
                ),
                if (err != null) Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (textCtrl.text.trim().isEmpty) {
                  setD(() => err = 'اكتب تفاصيل المشكلة.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('إرسال البلاغ'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    var image = '';
    if (imagePath.isNotEmpty) {
      try {
        final bytes = await File(imagePath).readAsBytes();
        if (bytes.length <= 850 * 1024) {
          image = base64Encode(bytes);
        } else {
          _showSnack('الصورة كبيرة، انرسل البلاغ بدونها.');
        }
      } catch (_) {}
    }
    final id = 'RPT${DateTime.now().microsecondsSinceEpoch}';
    sync.send('create_report', {
      'id': id,
      'kind': kind,
      'text': textCtrl.text.trim(),
      if (image.isNotEmpty) 'imageBase64': image,
    });
    sync.reports.insert(0, {
      'id': id,
      'kind': kind,
      'kindLabel': _reportKindLabels[kind],
      'text': textCtrl.text.trim(),
      'status': 'new',
      'reply': '',
      'date': formatFullTimestamp(DateTime.now()),
    });
    _showSnack('وصل بلاغك للإدارة ✅ تقدر تتابعه من «بلاغاتي».');
  }

  Future<void> _openMyReports() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('البلاغات تحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    await sync.pull();
    if (!mounted) return;
    await _pushThemedPage('بلاغاتي', 'حالة بلاغاتك', (setLocal) {
      if (sync.reports.isEmpty) {
        return const Center(
            child: Text('ما عندك بلاغات', style: TextStyle(color: Colors.white, fontSize: 15)));
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          for (final r in sync.reports)
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${r['kindLabel']} — ${_reportStatusLabel(r['status'])}',
                      style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                  Text('${r['date'] ?? ''}', style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 6),
                  Text('${r['text']}', style: TextStyle(color: DawadiyaColors.text)),
                  if ('${r['reply'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('رد الإدارة: ${r['reply']}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, color: DawadiyaColors.blue)),
                  ],
                ],
              ),
            ),
        ],
      );
    });
  }

  Future<void> _openReportsPage() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('البلاغات تحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    await sync.pull();
    if (!mounted) return;
    var query = '';
    var statusFilter = 'all'; // all | open | new | in_progress | resolved
    String? kindFilter;
    await _pushThemedPage('البلاغات', 'بلاغات العملاء وطلبات نسيان كلمة المرور', (setLocal) {
      final open = [for (final r in sync.reports) if (r['status'] != 'resolved') r];
      final done = [for (final r in sync.reports) if (r['status'] == 'resolved') r];
      // بلاغات انقطاع كثيرة من نفس المنطقة خلال 24 ساعة
      final since = DateTime.now().toUtc().subtract(const Duration(hours: 24));
      final outages = <String, int>{};
      for (final r in open) {
        final at = DateTime.tryParse('${r['createdAt'] ?? ''}');
        if (r['kind'] == 'outage' && at != null && at.isAfter(since)) {
          final z = '${r['zone'] ?? ''}'.isEmpty ? 'بدون منطقة' : '${r['zone']}';
          outages[z] = (outages[z] ?? 0) + 1;
        }
      }

      Future<void> update(Map<String, dynamic> r, String status) async {
        final replyCtrl = TextEditingController(text: '${r['reply'] ?? ''}');
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(status == 'resolved' ? 'تم الحل' : 'قيد العمل'),
            content: TextField(
              controller: replyCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                  labelText: 'رد للعميل (اختياري)', border: OutlineInputBorder()),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
            ],
          ),
        );
        if (ok != true) return;
        final err = await sync.sendNow('update_report',
            {'id': r['id'], 'status': status, 'reply': replyCtrl.text.trim()});
        if (err != null) {
          _showSnack(err, isError: true);
          return;
        }
        await sync.pull();
        setLocal(() {});
      }

      Future<void> tempPassword(Map<String, dynamic> r) async {
        final ctrl = TextEditingController();
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('كلمة مرور مؤقتة'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('تأكد إنك تكلم ${r['clientName']} صاحب عداد ${r['meterNumber']} '
                    '(اتصل عليه) قبل ما تعطيه كلمة مؤقتة.'),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  decoration: const InputDecoration(
                      labelText: 'الكلمة المؤقتة (4 أو أكثر)', border: OutlineInputBorder()),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
            ],
          ),
        );
        if (ok != true) return;
        final err = await sync.sendNow('reset_client_password',
            {'meterId': r['meterId'], 'tempPassword': ctrl.text.trim()});
        if (err != null) {
          _showSnack(err, isError: true);
          return;
        }
        await sync.pull();
        setLocal(() {});
        _showSnack('تم. أعطِ العميل الكلمة المؤقتة، وبيغيّرها أول ما يدخل.');
      }

      Color stColor(Object? st) => st == 'new'
          ? const Color(0xFF64B5F6)
          : st == 'in_progress'
              ? const Color(0xFFFFA726)
              : const Color(0xFF43A047);
      IconData stIcon(Object? st) => st == 'new'
          ? Icons.campaign_rounded
          : st == 'in_progress'
              ? Icons.schedule_rounded
              : Icons.check_circle_rounded;
      IconData kindIcon(Object? k) => switch (k) {
            'outage' => Icons.format_color_reset_rounded,
            'leak' => Icons.plumbing_rounded,
            'meter' => Icons.speed_rounded,
            'bill' => Icons.receipt_long_rounded,
            'password' => Icons.key_rounded,
            _ => Icons.report_rounded,
          };
      const navy = Color(0xFF0B1A3A);
      const glass = Color(0x331E3A8A);
      const edge = Color(0x5582B1FF);

      Widget statTile(String label, int n, IconData icon, Color c) => Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF16275A), Color(0xFF0E1C45)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: edge),
              ),
              child: Column(children: [
                Row(children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.withOpacity(.18),
                      boxShadow: [BoxShadow(color: c.withOpacity(.35), blurRadius: 12)],
                    ),
                    child: Icon(icon, color: c, size: 20),
                  ),
                  const Spacer(),
                  Text('$n',
                      style: const TextStyle(
                          color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                ]),
                const SizedBox(height: 6),
                // العنوان كامل: يتصغّر شوي لو ضاق بدل ما ينقص
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label,
                      maxLines: 1,
                      style: const TextStyle(
                          color: Color(0xFFD6E2FF), fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
          );

      Widget chip(Object? st) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: stColor(st).withOpacity(.16),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: stColor(st).withOpacity(.7)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(stIcon(st), size: 16, color: stColor(st)),
              const SizedBox(width: 4),
              Text(_reportStatusLabel(st),
                  style: TextStyle(color: stColor(st), fontSize: 12, fontWeight: FontWeight.w800)),
            ]),
          );

      Future<void> details(Map<String, dynamic> r) async {
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: navy,
          shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
          builder: (c) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Icon(kindIcon(r['kind']), color: const Color(0xFF64B5F6), size: 28),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${r['kindLabel']}',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                    ),
                    chip(r['status']),
                  ]),
                  const SizedBox(height: 10),
                  Text('${r['clientName']} • عداد ${r['meterNumber']}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  Text(
                      '${r['zone'] ?? ''} ${r['square'] ?? ''} • ${r['date'] ?? ''}'
                      '${'${r['phone'] ?? ''}'.isEmpty ? '' : ' • ${r['phone']}'}',
                      style: const TextStyle(color: Color(0xFFB9C8EE), fontSize: 12.5)),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: glass,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: edge)),
                    child: Text('${r['text']}',
                        style: const TextStyle(color: Colors.white, height: 1.5)),
                  ),
                  if ('${r['reply'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('الرد: ${r['reply']}',
                        style: const TextStyle(color: Color(0xFF90CAF9))),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (r['hasImage'] == true)
                        OutlinedButton.icon(
                          onPressed: () async {
                            final bytes = await sync.api.reportImage('${r['id']}');
                            if (!mounted) return;
                            if (bytes == null) {
                              _showSnack('ما قدرنا نجيب الصورة.', isError: true);
                              return;
                            }
                            await showDialog<void>(
                              context: context,
                              builder: (d) => AlertDialog(
                                content: Image.memory(Uint8List.fromList(bytes)),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(d),
                                      child: const Text('إغلاق'))
                                ],
                              ),
                            );
                          },
                          icon: const Icon(Icons.image),
                          label: const Text('الصورة'),
                        ),
                      if (r['kind'] == 'password' && r['status'] != 'resolved')
                        FilledButton.icon(
                          onPressed: () async {
                            Navigator.pop(c);
                            await tempPassword(r);
                          },
                          icon: const Icon(Icons.key),
                          label: const Text('إعطاء كلمة مؤقتة'),
                        ),
                      if (r['status'] == 'new' && r['kind'] != 'password')
                        FilledButton.tonal(
                          onPressed: () async {
                            Navigator.pop(c);
                            await update(r, 'in_progress');
                          },
                          child: const Text('قيد المعالجة'),
                        ),
                      if (r['status'] != 'resolved')
                        FilledButton(
                          onPressed: () async {
                            Navigator.pop(c);
                            await update(r, 'resolved');
                          },
                          child: const Text('تم الحل'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      }

      Widget card(Map<String, dynamic> r) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: () => details(r),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFF1A2C63), Color(0xFF0F1D47)],
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: edge),
                  ),
                  child: Row(children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [Color(0xFF2B4FC9), Color(0xFF1A2E7A)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: const [
                          BoxShadow(color: Color(0x553D7BFF), blurRadius: 14)
                        ],
                      ),
                      child: Icon(kindIcon(r['kind']), color: const Color(0xFF8EC5FF), size: 32),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${r['clientName']} • ${r['meterNumber']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                        const SizedBox(height: 3),
                        Text('${r['kindLabel']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFD6E2FF), fontSize: 13)),
                        const SizedBox(height: 2),
                        Row(children: [
                          const Icon(Icons.place_outlined, size: 14, color: Color(0xFF9FB3E6)),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text('${r['zone'] ?? ''} ${r['square'] ?? ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Color(0xFF9FB3E6), fontSize: 12)),
                          ),
                        ]),
                      ]),
                    ),
                    Container(width: 1, height: 54, color: edge, margin: const EdgeInsets.symmetric(horizontal: 8)),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      chip(r['status']),
                      const SizedBox(height: 6),
                      Row(children: [
                        const Icon(Icons.calendar_month_outlined, size: 14, color: Color(0xFFB9C8EE)),
                        const SizedBox(width: 3),
                        Text('${r['date'] ?? ''}'.split(' ').first,
                            style: const TextStyle(color: Color(0xFFD6E2FF), fontSize: 11.5)),
                      ]),
                    ]),
                    const Icon(Icons.chevron_left, color: Color(0xFFB9C8EE)),
                  ]),
                ),
              ),
            ),
          );

      final all = sync.reports;
      final inProgress = all.where((r) => r['status'] != 'resolved').length;
      final q = query.trim().toLowerCase();
      final visible = [
        for (final r in all)
          if ((statusFilter == 'all' ||
                  (statusFilter == 'open' && r['status'] != 'resolved') ||
                  r['status'] == statusFilter) &&
              (kindFilter == null || r['kind'] == kindFilter) &&
              (q.isEmpty ||
                  '${r['clientName']} ${r['meterNumber']} ${r['text']} ${r['kindLabel']} ${r['phone'] ?? ''}'
                      .toLowerCase()
                      .contains(q)))
            r
      ]
        // المفتوحة أول، والمحلولة تحت
        ..sort((x, y) => (x['status'] == 'resolved' ? 1 : 0).compareTo(y['status'] == 'resolved' ? 1 : 0));

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          Row(children: [
            statTile('إجمالي البلاغات', all.length, Icons.forum_rounded, const Color(0xFF64B5F6)),
            const SizedBox(width: 8),
            statTile('قيد المعالجة', inProgress, Icons.schedule_rounded, const Color(0xFFFFA726)),
            const SizedBox(width: 8),
            statTile('تم الحل', done.length, Icons.check_circle_rounded, const Color(0xFF43A047)),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setLocal(() => query = v),
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'بحث بالاسم أو رقم العداد...',
                  hintStyle: const TextStyle(color: Color(0xFFB9C8EE)),
                  prefixIcon: const Icon(Icons.search, color: Colors.white),
                  filled: true,
                  fillColor: const Color(0xFF2547C9),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(width: 8),
            PopupMenuButton<String>(
              tooltip: 'فلاتر',
              onSelected: (v) => setLocal(() {
                if (v.startsWith('k:')) {
                  final k = v.substring(2);
                  kindFilter = k.isEmpty ? null : k;
                } else {
                  statusFilter = v;
                }
              }),
              itemBuilder: (_) => [
                for (final e in const {
                  'open': 'المفتوحة',
                  'new': 'جديد',
                  'in_progress': 'قيد المعالجة',
                  'resolved': 'تم الحل',
                  'all': 'الكل',
                }.entries)
                  CheckedPopupMenuItem(
                      value: e.key, checked: statusFilter == e.key, child: Text(e.value)),
                const PopupMenuDivider(),
                CheckedPopupMenuItem(
                    value: 'k:', checked: kindFilter == null, child: const Text('كل الأنواع')),
                for (final e in _reportKindLabels.entries)
                  CheckedPopupMenuItem(
                      value: 'k:${e.key}', checked: kindFilter == e.key, child: Text(e.value)),
                CheckedPopupMenuItem(
                    value: 'k:password',
                    checked: kindFilter == 'password',
                    child: const Text('نسيت كلمة المرور')),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E2F7A),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: edge),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.tune_rounded, color: Colors.white, size: 20),
                  if (statusFilter != 'all' || kindFilter != null)
                    const Padding(
                      padding: EdgeInsetsDirectional.only(start: 4),
                      child: Icon(Icons.circle, size: 8, color: Color(0xFFFFA726)),
                    ),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          for (final e in outages.entries)
            if (e.value >= 3)
              GlassCard(
                accent: DawadiyaColors.danger,
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber, color: DawadiyaColors.danger),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${e.value} بلاغات انقطاع من ${e.key} خلال 24 ساعة',
                          style: TextStyle(fontWeight: FontWeight.bold, color: DawadiyaColors.text)),
                    ),
                    TextButton(
                        onPressed: _openAnnouncementsPage, child: const Text('تنبيه العملاء')),
                  ],
                ),
              ),
          if (visible.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('ما فيه بلاغات هنا 🎉',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
            ),
          for (final r in visible) card(r),
        ],
      );
    });
  }

  // ======================================================== ترقيم وتصدير
}
