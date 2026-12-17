// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// صفحة بنفس هوية التطبيق (تُستعمل في كل الأقسام)
extension _ThemedPagePart on _DawadiyaControllerScreenState {
  // صفحة داخلية بنفس الهوية (معلوماتي، محفظتي)
  Future<void> _pushThemedPage(String title, String subtitle,
      Widget Function(StateSetter setLocal) builder) {
    return Navigator.of(context).push(MaterialPageRoute(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Scaffold(
          backgroundColor: DawadiyaColors.navy,
          body: WaterBackground(
            child: SafeArea(
              child: Column(
                children: [
                  DawadiyaHeader(
                    title: title,
                    subtitle: subtitle,
                    onBack: () => Navigator.of(ctx).pop(),
                  ),
                  Expanded(child: WideCenter(child: builder(setLocal))),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
  }
}
