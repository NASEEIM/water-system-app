import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'root_certs.dart';

/// عميل الاتصال بالسيرفر. على الويندوز نضيف شهادات الجذر داخل البرنامج
/// (عشان ما يقول «ما فيه نت» وهو فيه نت). الجوال والمتصفح: العادي.
http.Client? appHttpClient() {
  if (kIsWeb || !Platform.isWindows) return null;
  final ctx = SecurityContext(withTrustedRoots: true);
  for (final pem in kBundledRootCerts) {
    try {
      ctx.setTrustedCertificatesBytes(pem.codeUnits);
    } catch (_) {
      // موجودة أصلاً في ويندوز: عادي
    }
  }
  return IOClient(HttpClient(context: ctx));
}
