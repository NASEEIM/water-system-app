// أدوات تفرق بين الجوال والمتصفح (نسخة الكمبيوتر):
// في المتصفح ما فيه ملفات على الجهاز ولا بصمة ولا تحديث APK، فنتعامل معها بهدوء.

import 'dart:io' show File;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/widgets.dart';

import 'web_download.dart';

/// هل الملف موجود على الجهاز؟ (في المتصفح دايماً لا)
bool fileExists(String path) {
  if (kIsWeb || path.trim().isEmpty) return false;
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

/// جوال أندرويد أو آيفون (مو متصفح ولا كمبيوتر)
bool get isMobileDevice =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// برنامج الويندوز المثبّت (مو المتصفح)
bool get isWindowsDesktop => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// نسخة الكمبيوتر: شاشة عريضة (قائمة جانبية بدل الشريط السفلي)
bool isWideScreen(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

/// تنزيل ملف في المتصفح (Excel، PDF، صورة الفاتورة)
void downloadInBrowser(Uint8List bytes, String fileName, String mimeType) =>
    downloadBytes(bytes, fileName, mimeType);

/// في الشاشات العريضة: المحتوى في الوسط بعرض مريح للقراءة
class WideCenter extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const WideCenter({super.key, required this.child, this.maxWidth = 900});

  @override
  Widget build(BuildContext context) {
    if (!isWideScreen(context)) return child;
    return Center(
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
    );
  }
}
