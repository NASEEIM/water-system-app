// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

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
    var showResolved = false;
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

      Widget card(Map<String, dynamic> r) => GlassCard(
            accent: r['status'] == 'new'
                ? DawadiyaColors.danger
                : r['status'] == 'in_progress'
                    ? DawadiyaColors.warning
                    : DawadiyaColors.success,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${r['kindLabel']} — ${_reportStatusLabel(r['status'])}',
                    style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                Text(
                    '${r['clientName']} • عداد ${r['meterNumber']} • ${r['zone'] ?? ''} ${r['square'] ?? ''}',
                    style: const TextStyle(fontSize: 12.5)),
                Text(
                    '${r['date'] ?? ''}${'${r['phone'] ?? ''}'.isEmpty ? '' : ' • ${r['phone']}'}',
                    style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 6),
                Text('${r['text']}', style: TextStyle(color: DawadiyaColors.text)),
                if ('${r['reply'] ?? ''}'.isNotEmpty)
                  Text('الرد: ${r['reply']}', style: const TextStyle(color: DawadiyaColors.blue)),
                Wrap(
                  spacing: 6,
                  children: [
                    if (r['hasImage'] == true)
                      TextButton.icon(
                        onPressed: () async {
                          final bytes = await sync.api.reportImage('${r['id']}');
                          if (!mounted) return;
                          if (bytes == null) {
                            _showSnack('ما قدرنا نجيب الصورة.', isError: true);
                            return;
                          }
                          await showDialog<void>(
                            context: context,
                            builder: (c) => AlertDialog(
                              content: Image.memory(Uint8List.fromList(bytes)),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(c), child: const Text('إغلاق'))
                              ],
                            ),
                          );
                        },
                        icon: const Icon(Icons.image),
                        label: const Text('الصورة'),
                      ),
                    if (r['kind'] == 'password' && r['status'] != 'resolved')
                      TextButton.icon(
                        onPressed: () => tempPassword(r),
                        icon: const Icon(Icons.key),
                        label: const Text('إعطاء كلمة مؤقتة'),
                      ),
                    if (r['status'] == 'new' && r['kind'] != 'password')
                      TextButton(
                          onPressed: () => update(r, 'in_progress'), child: const Text('قيد العمل')),
                    if (r['status'] != 'resolved')
                      TextButton(
                          onPressed: () => update(r, 'resolved'), child: const Text('تم الحل')),
                  ],
                ),
              ],
            ),
          );

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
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
          if (open.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('ما فيه بلاغات مفتوحة 🎉',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
            ),
          for (final r in open) card(r),
          if (done.isNotEmpty)
            TextButton(
              onPressed: () => setLocal(() => showResolved = !showResolved),
              child: Text(showResolved ? 'إخفاء المحلولة' : 'المحلولة (${done.length})'),
            ),
          if (showResolved)
            for (final r in done) card(r),
        ],
      );
    });
  }

  // ======================================================== ترقيم وتصدير
}
