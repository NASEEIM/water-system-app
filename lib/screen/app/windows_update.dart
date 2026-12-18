// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// تحديث برنامج الويندوز من داخل البرنامج (العميل ما يحتاج يرجع لصفحة التحميل)
extension _WindowsUpdatePart on _DawadiyaControllerScreenState {
  Future<void> _checkWindowsUpdate() async {
    if (_updatePromptShown) return;
    final url = _sync?.baseUrl ?? kDefaultServerUrl;
    final u = WindowsUpdater(url);
    final r = await u.check();
    if (r == null || !mounted) return;
    _updatePromptShown = true;
    final go = await showDialog<bool>(
      context: context,
      barrierDismissible: !r.forced,
      builder: (ctx) => PopScope(
        canPop: !r.forced,
        child: AlertDialog(
        icon: const Icon(Icons.system_update_rounded, size: 40, color: DawadiyaColors.blue),
        title: Text(r.forced ? 'تحديث مطلوب' : 'تحديث جديد للبرنامج'),
        content: Text('الإصدار ${r.versionName} جاهز.\n'
            '${r.forced ? 'هذا التحديث إجباري، ولازم تحدّث عشان تكمل.\n' : ''}'
            'التحديث ياخذ دقيقة: البرنامج يقفل ويتثبّت ويرجع يفتح لحاله، وبياناتك ما تتأثر.'),
        actions: [
          if (!r.forced) TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حدّث الحين')),
        ],
      ),
      ),
    );
    if (go != true || !mounted) return;
    // نرفع أي عمليات محفوظة قبل ما يقفل البرنامج
    try {
      await _sync?.flush();
    } catch (_) {}
    final progress = ValueNotifier<double>(0);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('جاري تنزيل التحديث'),
          content: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (_, p, __) => Column(mainAxisSize: MainAxisSize.min, children: [
              LinearProgressIndicator(value: p > 0 ? p : null),
              const SizedBox(height: 10),
              Text('${(p * 100).clamp(0, 100).toStringAsFixed(0)}%'),
            ]),
          ),
        ),
      ),
    );
    final path = await u.download(r, (p) => progress.value = p);
    if (!mounted) return;
    if (path == null) {
      Navigator.of(context, rootNavigator: true).pop();
      _showSnack('ما قدرنا ننزّل التحديث. تأكد من النت وجرّب بعدين.');
      _updatePromptShown = false;
      // إجباري: نرجع نعرضه لين يتحدّث
      if (r.forced) Future.delayed(const Duration(seconds: 5), _checkWindowsUpdate);
      return;
    }
    await WindowsUpdater.installAndExit(path);
  }
}
