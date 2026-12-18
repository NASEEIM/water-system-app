// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// واجهة التحديث: الإجباري، وشريط التحديث الاختياري السفلي

extension _AppUpdateUiPart on _DawadiyaControllerScreenState {
  Future<void> _checkForUpdate() async {
    // نسخة الكمبيوتر (المتصفح) تتحدث لحالها من السيرفر، ما فيها APK
    // التحديث بملف APK للجوال بس (المتصفح يتحدث لحاله، والويندوز من صفحة التحميل)
    if (isWindowsDesktop) {
      await _checkWindowsUpdate();
      return;
    }
    if (!isMobileDevice) return;
    final sync = _sync;
    if (sync == null || !sync.enabled) return;
    final u = _updater?.baseUrl == sync.baseUrl ? _updater! : AppUpdater(sync.baseUrl);
    _updater = u;
    final r = await u.check();
    if (r == null || !mounted) return;
    setState(() {});
    // نسخة نزلت من قبل بالخلفية: جاهزة للتثبيت على طول
    if (u.hasUpdate && !u.mustUpdate && !_updatePromptShown) {
      final ready = await u.readyFile(r);
      if (ready != null && mounted) {
        _updatePromptShown = true;
        _showUpdateBar(_UpdateBar(r, stage: 'ready', path: ready));
        return;
      }
    }
    if (u.mustUpdate) {
      await _showForcedUpdate(r);
    } else if (u.hasUpdate && !_updatePromptShown) {
      // اختياري: شريط صغير تحت، والمستخدم يكمّل شغله
      _updatePromptShown = true;
      _showUpdateBar(_UpdateBar(r));
    }
  }

  // ------------------------------------------------ شريط التحديث الاختياري

  void _showUpdateBar(_UpdateBar? bar) {
    _updBar.value = bar;
    if (bar == null) {
      _updBarEntry?.remove();
      _updBarEntry = null;
      return;
    }
    if (_updBarEntry != null || !mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _updBarEntry = OverlayEntry(
      builder: (_) => Positioned(
        left: 12,
        right: 12,
        bottom: 96 + MediaQuery.of(context).padding.bottom,
        child: ValueListenableBuilder<_UpdateBar?>(
          valueListenable: _updBar,
          builder: (_, b, __) => b == null ? const SizedBox.shrink() : _updateBarView(b),
        ),
      ),
    );
    overlay.insert(_updBarEntry!);
  }

  Widget _updateBarView(_UpdateBar b) {
    final r = b.release;
    String title;
    Widget action;
    switch (b.stage) {
      case 'downloading':
        title = 'جاري تنزيل التحديث ${(b.progress * 100).clamp(0, 100).toStringAsFixed(0)}%';
        action = SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
              value: b.progress > 0 ? b.progress : null, strokeWidth: 3, color: Colors.white),
        );
      case 'ready':
        title = 'التحديث جاهز ✅';
        action = FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E7D32)),
          onPressed: () async {
            final e = await _updater?.install(b.path!);
            if (e != null) _showSnack(e, isError: true);
          },
          child: const Text('تثبيت'),
        );
      case 'error':
        title = 'ما اكتمل التنزيل';
        action = TextButton(
          onPressed: () => _runBarDownload(r),
          child: const Text('حاول مرة ثانية', style: TextStyle(color: Colors.white)),
        );
      default:
        title = 'فيه تحديث جديد${r.versionName.isEmpty ? '' : ' (${r.versionName})'}';
        action = FilledButton(
          onPressed: () => _runBarDownload(r),
          child: const Text('تحميل'),
        );
    }
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
        decoration: BoxDecoration(
          color: const Color(0xEE0B2A66),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: const Color(0x5582B1FF)),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 16)],
        ),
        child: Row(children: [
          if (b.stage != 'downloading')
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'إخفاء',
              onPressed: () => _showUpdateBar(null),
              icon: const Icon(Icons.close, color: Colors.white70, size: 20),
            ),
          const Icon(Icons.system_update_rounded, color: Color(0xFF90CAF9)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
          action,
        ]),
      ),
    );
  }

  Future<void> _runBarDownload(AppReleaseInfo r) async {
    final u = _updater;
    if (u == null) return;
    _updBar.value = _UpdateBar(r, stage: 'downloading');
    final res = await u.download(r, onProgress: (p) {
      final cur = _updBar.value;
      if (cur != null && cur.stage == 'downloading') {
        _updBar.value = _UpdateBar(r, stage: 'downloading', progress: p);
      }
    });
    if (!mounted) return;
    if (res.path != null && res.error == null) {
      _showUpdateBar(_UpdateBar(r, stage: 'ready', path: res.path));
      _updBar.value = _UpdateBar(r, stage: 'ready', path: res.path);
    } else {
      _updBar.value = _UpdateBar(r, stage: 'error');
    }
  }

  Future<void> _showForcedUpdate(AppReleaseInfo r) async {
    if (_forcedUpdateOpen || !mounted) return;
    _forcedUpdateOpen = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            icon: const Icon(Icons.system_update, size: 42, color: Color(0xFF2E7D32)),
            title: const Text('لازم تحدّث التطبيق'),
            content: Text(
                '${r.notes.isEmpty ? 'فيه تحديث مهم للتطبيق.' : r.notes}\n\n'
                'اضغط «تحديث»، وبعدها «تثبيت»، ثم «فتح». بياناتك تبقى مثل ما هي.'),
            actions: [
              FilledButton.icon(
                onPressed: () => _startUpdate(r),
                icon: const Icon(Icons.download),
                label: const Text('تحديث'),
              ),
            ],
          ),
        ),
      );
    } finally {
      _forcedUpdateOpen = false;
    }
  }

  Future<void> _startUpdate(AppReleaseInfo r) async {
    final u = _updater;
    if (u == null) return;
    var progress = 0.0;
    String? error;
    String? path;
    StateSetter? setD;
    var started = false;
    var open = true;
    final forced = u.mustUpdate;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        setD = set;
        if (!started) {
          started = true;
          Future(() async {
            final res = await u.download(r, onProgress: (p) => setD?.call(() => progress = p));
            path = res.path;
            error = res.error;
            if (!open) {
              // المستخدم كمّل شغله والتنزيل خلص بالخلفية
              if (path != null && mounted) await _showUpdateReady(r, path!);
              return;
            }
            if (path != null) {
              final e = await u.install(path!);
              if (e != null) error = e;
            }
            setD?.call(() {});
          });
        }
        final done = path != null && error == null;
        return PopScope(
          canPop: error != null || done,
          child: AlertDialog(
            title: Text(error != null
                ? 'ما اكتمل التحديث'
                : done
                    ? 'اضغط «تثبيت» ثم «فتح»'
                    : 'جاري تنزيل التحديث'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error == null && !done) ...[
                  LinearProgressIndicator(value: progress > 0 ? progress : null),
                  const SizedBox(height: 10),
                  Text('${(progress * 100).clamp(0, 100).toStringAsFixed(0)}%'),
                  const SizedBox(height: 8),
                  const Text(
                    'تقدر تطلع من التطبيق، التنزيل يكمل ويظهر في الإشعارات. '
                    'ولو انقطع النت يكمل من حيث وقف.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF5B6B7A)),
                  ),
                ],
                if (done)
                  const Text(
                      'فتحنا لك شاشة التثبيت. لو طلب منك «السماح من هذا المصدر» فعّله وارجع. '
                      'بعد التثبيت اضغط «فتح».'),
                if (error != null) Text(error!),
              ],
            ),
            actions: [
              if (error == null && !done && !forced)
                TextButton(
                  onPressed: () {
                    open = false;
                    Navigator.pop(ctx);
                    _showSnack('التحديث ينزل بالخلفية، بنعلمك لما يجهز.');
                  },
                  child: const Text('كمّل بالخلفية'),
                ),
              if (error != null || done)
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
              if (error != null)
                FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _startUpdate(r);
                  },
                  child: const Text('حاول مرة ثانية'),
                ),
              if (done)
                FilledButton(
                  onPressed: () => u.install(path!),
                  child: const Text('فتح شاشة التثبيت'),
                ),
            ],
          ),
        );
      }),
    );
  }

  Future<void> _showUpdateReady(AppReleaseInfo r, String path) async {
    final u = _updater;
    if (u == null || !mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.download_done_rounded, size: 40, color: Color(0xFF2E7D32)),
        title: const Text('التحديث جاهز للتثبيت'),
        content: const Text('نزل التحديث كامل. اضغط «تثبيت» ثم «فتح». بياناتك تبقى مثل ما هي.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تثبيت')),
        ],
      ),
    );
    if (go == true) {
      final e = await u.install(path);
      if (e != null) _showSnack(e, isError: true);
    }
  }

  /// للمالك: النسخ الجاهزة على السيرفر، ونشرها للكل
  Future<void> _openReleasesPage() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('تحديثات التطبيق تحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    var releases = <Map<String, dynamic>>[];
    var windows = <Map<String, dynamic>>[];
    var loading = true;
    final u = _updater ?? AppUpdater(sync.baseUrl);
    await u.loadCurrent();
    Future<void> load(StateSetter setLocal) async {
      final r = await sync.api.releases();
      releases = [
        for (final e in (r.body['releases'] as List?) ?? const [])
          Map<String, dynamic>.from(e as Map)
      ];
      windows = [
        for (final e in (r.body['windows'] as List?) ?? const [])
          Map<String, dynamic>.from(e as Map)
      ];
      loading = false;
      setLocal(() {});
    }

    var first = true;
    await _pushThemedPage('تحديثات التطبيق', 'نسختك: ${u.currentVersionName}', (setLocal) {
      if (first) {
        first = false;
        load(setLocal);
      }
      Future<void> act(String type, Map<String, dynamic> body) async {
        sync.send(type, body);
        await sync.flush();
        await load(setLocal);
        _checkForUpdate();
      }

      Future<void> publish(int code, bool forced) async {
        final notesCtrl = TextEditingController();
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(forced ? 'نشر إجباري' : 'نشر عادي'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(forced
                    ? 'كل اللي عنده نسخة أقدم ما يقدر يستخدم التطبيق لين يحدّث.'
                    : 'يطلع للكل شريط «فيه تحديث جديد» ويحدّثون متى ما بغوا.'),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'وش الجديد؟ (اختياري)', border: OutlineInputBorder()),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('نشر')),
            ],
          ),
        );
        if (ok != true) return;
        await act('publish_release',
            {'versionCode': code, 'forced': forced, 'notes': notesCtrl.text.trim()});
        _showSnack('تم نشر النسخة ✅');
      }

      Future<void> confirmDelete(Map<String, dynamic> r) async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('حذف نسخة ${r['versionName']}'),
            content: const Text('تنحذف من السيرفر نهائياً، وما تقدر تنشرها بعدين.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
                onPressed: () => Navigator.pop(c, true),
                child: const Text('حذف'),
              ),
            ],
          ),
        );
        if (ok == true) {
          await act('delete_release', {'versionCode': (r['versionCode'] as num).toInt()});
          _showSnack('انحذفت النسخة.');
        }
      }

      Widget releaseCard(Map<String, dynamic> r) {
        final code = (r['versionCode'] as num).toInt();
        final status = r['status'];
        final published = status == 'published';
        final archived = status == 'archived';
        return GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'نسخة ${r['versionName']}${code == u.currentVersionCode ? ' (اللي عندك)' : ''}',
                style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text),
              ),
              Text(
                published
                    ? (r['forced'] == true ? 'منشورة — إجباري 🔴' : 'منشورة — عادي 🟢')
                    : archived
                        ? 'مؤرشفة 📦'
                        : 'جاهزة، ما انتشرت',
                style: TextStyle(color: DawadiyaColors.muted),
              ),
              Text('الحجم: ${((r['size'] as num) / (1024 * 1024)).toStringAsFixed(1)} ميجا',
                  style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
              Wrap(
                spacing: 6,
                children: [
                  if (!archived && (!published || r['forced'] == true))
                    TextButton(onPressed: () => publish(code, false), child: const Text('نشر عادي')),
                  if (!archived && r['forced'] != true)
                    TextButton(onPressed: () => publish(code, true), child: const Text('نشر إجباري')),
                  if (published)
                    TextButton(
                        onPressed: () => act('unpublish_release', {'versionCode': code}),
                        child: const Text('إيقاف النشر')),
                  if (!published && !archived)
                    TextButton.icon(
                        onPressed: () => act('archive_release', {'versionCode': code}),
                        icon: const Icon(Icons.archive_outlined, size: 18),
                        label: const Text('أرشفة')),
                  if (archived)
                    TextButton.icon(
                        onPressed: () => act('unarchive_release', {'versionCode': code}),
                        icon: const Icon(Icons.unarchive_outlined, size: 18),
                        label: const Text('إرجاع')),
                  if (!published)
                    TextButton.icon(
                        onPressed: () => confirmDelete(r),
                        icon: const Icon(Icons.delete_outline,
                            size: 18, color: DawadiyaColors.danger),
                        label: const Text('حذف',
                            style: TextStyle(color: DawadiyaColors.danger))),
                ],
              ),
            ],
          ),
        );
      }

      // نسخ الويندوز: تنزل «جاهزة» والمالك ينشرها (مثل الأندرويد)
      Widget windowsCard(Map<String, dynamic> r) {
        final code = (r['versionCode'] as num).toInt();
        final published = r['status'] == 'published';
        final archived = r['status'] == 'archived';
        final signed = r['signed'] == true;
        return GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('💻 ويندوز ${r['versionName']}',
                  style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
              Text(
                  published
                      ? 'منشورة 🟢 (في صفحة التحميل والتحديث)'
                      : archived
                          ? 'مؤرشفة 📦'
                          : 'جاهزة، ما انتشرت',
                  style: TextStyle(color: DawadiyaColors.muted)),
              Text(
                  '${signed ? 'مختومة ✅' : 'بدون ختم ⚠️ (التحديث التلقائي يرفضها)'} • '
                  '${((r['size'] as num) / (1024 * 1024)).toStringAsFixed(1)} ميجا',
                  style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
              Wrap(spacing: 6, children: [
                if (!published && !archived)
                  TextButton(
                      onPressed: () async {
                        await act('publish_windows', {'versionCode': code});
                        _showSnack('تم نشر نسخة الويندوز ✅');
                      },
                      child: const Text('نشر')),
                if (published)
                  TextButton(
                      onPressed: () => act('unpublish_windows', {'versionCode': code}),
                      child: const Text('إيقاف النشر')),
                if (!published && !archived)
                  TextButton.icon(
                      onPressed: () => act('archive_windows', {'versionCode': code}),
                      icon: const Icon(Icons.archive_outlined, size: 18),
                      label: const Text('أرشفة')),
                if (archived)
                  TextButton.icon(
                      onPressed: () => act('unarchive_windows', {'versionCode': code}),
                      icon: const Icon(Icons.unarchive_outlined, size: 18),
                      label: const Text('إرجاع')),
                if (!published)
                  TextButton.icon(
                      onPressed: () => act('delete_windows', {'versionCode': code}),
                      icon: const Icon(Icons.delete_outline, size: 18, color: DawadiyaColors.danger),
                      label: const Text('حذف', style: TextStyle(color: DawadiyaColors.danger))),
              ]),
            ],
          ),
        );
      }

      final current = [for (final r in releases) if (r['status'] != 'archived') r];
      final archivedList = [for (final r in releases) if (r['status'] == 'archived') r];
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          if (loading) const Center(child: CircularProgressIndicator()),
          if (!loading && releases.isEmpty)
            GlassCard(
              child: Text(
                'ما فيه نسخ على السيرفر للحين. كل ما ينبني تحديث جديد، يوصل هنا «جاهز» وتقرر انت تنشره.',
                style: TextStyle(color: DawadiyaColors.text),
              ),
            ),
          for (final r in current) releaseCard(r),
          if (windows.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text('💻 نسخ الكمبيوتر (ويندوز)',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Colors.white)),
            ),
            for (final r in windows)
              if (r['status'] != 'archived') windowsCard(r),
            if (windows.any((r) => r['status'] == 'archived'))
              GlassCard(
                child: Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.inventory_2_outlined, color: DawadiyaColors.blue),
                    title: Text(
                        'نسخ الويندوز المؤرشفة (${windows.where((r) => r['status'] == 'archived').length})',
                        style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                    subtitle: const Text('اضغط لعرضها', style: TextStyle(fontSize: 12)),
                    children: [
                      for (final r in windows)
                        if (r['status'] == 'archived') windowsCard(r),
                    ],
                  ),
                ),
              ),
          ],
          if (archivedList.isNotEmpty) ...[
            const SizedBox(height: 6),
            GlassCard(
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.inventory_2_outlined, color: DawadiyaColors.blue),
                  title: Text('التحديثات المؤرشفة (${archivedList.length})',
                      style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                  subtitle: const Text('اضغط لعرضها', style: TextStyle(fontSize: 12)),
                  children: [for (final r in archivedList) releaseCard(r)],
                ),
              ),
            ),
          ],
        ],
      );
    });
  }

  bool get _isOwnerSession =>
      _session?.role == UserRoleType.admin && _session?.adminAccount == null;

  /// للمسؤول: حالة المزامنة وزر «تحديث» بس (التشغيل والإيقاف للمالك)
  Future<void> _openSyncStatus() async {
    final sync = _sync;
    if (sync == null) return;
    var busy = false;
    String? note;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('المزامنة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(sync.enabled ? 'مربوط بالسيرفر 🟢' : 'غير مربوط 🔴',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text('آخر مزامنة: ${sync.lastSyncAt.isEmpty ? '-' : sync.lastSyncAt}'),
              Text('عمليات تنتظر الإرسال: ${sync.pending}'),
              if (sync.lastError.isNotEmpty) Text(sync.lastError),
              if (note != null) ...[
                const SizedBox(height: 6),
                Text(note!),
              ],
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
            FilledButton.icon(
              onPressed: busy || !sync.loggedIn
                  ? null
                  : () async {
                      setD(() {
                        busy = true;
                        note = 'جاري التحديث...';
                      });
                      await sync.pull(full: true);
                      setD(() {
                        busy = false;
                        note = sync.lastError.isEmpty
                            ? 'تم التحديث ✅'
                            : 'ما اكتمل التحديث: ${sync.lastError}';
                      });
                      if (mounted) setState(() {});
                    },
              icon: const Icon(Icons.refresh),
              label: const Text('تحديث'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openServerSettings() async {
    final sync = _sync;
    if (sync == null) return;
    if (!_isOwnerSession) {
      await _openSyncStatus();
      return;
    }
    final urlCtrl = TextEditingController(text: sync.baseUrl);
    bool enable = sync.enabled;
    String? status;
    bool testing = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('الربط بالسيرفر'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: enable,
                  onChanged: (v) => setD(() => enable = v),
                  title: const Text('تفعيل الربط بالسيرفر'),
                  subtitle: const Text(
                      'كل الأجهزة تشتغل على نفس البيانات، والعمليات تُحفظ في السيرفر.'),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: urlCtrl,
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'عنوان السيرفر',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: testing
                      ? null
                      : () async {
                          setD(() {
                            testing = true;
                            status = 'جاري الفحص... (أول مرة قد تأخذ دقيقة)';
                          });
                          await sync.configure(enable: sync.enabled, url: urlCtrl.text);
                          final alive = await sync.testConnection();
                          setD(() {
                            testing = false;
                            status = alive ? 'السيرفر يعمل ✅' : 'تعذّر الوصول للسيرفر ❌';
                          });
                        },
                  icon: const Icon(Icons.wifi_tethering),
                  label: const Text('فحص الاتصال'),
                ),
                if (status != null) ...[
                  const SizedBox(height: 6),
                  Text(status!, textAlign: TextAlign.center),
                ],
                if (sync.loggedIn) ...[
                  const Divider(height: 22),
                  Text('آخر مزامنة: ${sync.lastSyncAt.isEmpty ? '-' : sync.lastSyncAt}'),
                  Text('عمليات تنتظر الإرسال: ${sync.pending}'),
                  if (sync.lastError.isNotEmpty) Text(sync.lastError),
                ],
                const SizedBox(height: 10),
                Text(
                  'تنبيه: عند الربط تُستبدل بيانات هذا الجوال ببيانات السيرفر بعد تسجيل الدخول.',
                  style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                ),
              ],
            ),
          ),
          actions: [
            if (sync.loggedIn)
              TextButton(
                onPressed: () async {
                  await sync.pull(full: true);
                  if (ctx.mounted) Navigator.pop(ctx, false);
                },
                child: const Text('تحديث'),
              ),
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إغلاق')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await sync.configure(enable: enable, url: urlCtrl.text);
    if (mounted) setState(() {});
    _showSnack(enable
        ? 'تم تفعيل الربط بالسيرفر. سجّل الدخول ليتم جلب البيانات.'
        : 'تم إيقاف الربط بالسيرفر. التطبيق يعمل على بيانات الجوال.');
  }
}

/// حالة شريط التحديث: available | downloading | ready | error
class _UpdateBar {
  final AppReleaseInfo release;
  final String stage;
  final double progress;
  final String? path;
  const _UpdateBar(this.release, {this.stage = 'available', this.progress = 0, this.path});
}
