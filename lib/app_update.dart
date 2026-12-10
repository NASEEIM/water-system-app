// تحديث التطبيق من داخله: يسأل السيرفر عن آخر نسخة منشورة، وينزّل ملف
// التطبيق مباشرة (بدون أي ضغط)، ويتأكد إنه سليم، ثم يفتح شاشة التثبيت.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AppUpdater {
  AppUpdater(this.baseUrl);

  final String baseUrl;
  int currentVersionCode = 0;
  String currentVersionName = '';
  AppReleaseInfo? latest;

  Uri _uri(String path) {
    final b = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final abi = deviceAbi;
    final q = abi.isEmpty ? '' : '${path.contains('?') ? '&' : '?'}abi=$abi';
    return Uri.parse('$b$path$q');
  }

  /// نوع معالج الجوال، عشان ينزل نسخته بس (أصغر بكثير)
  static String get deviceAbi {
    final v = Platform.version;
    if (v.contains('android_arm64')) return 'arm64-v8a';
    if (v.contains('android_arm')) return 'armeabi-v7a';
    if (v.contains('android_x64')) return 'x86_64';
    return '';
  }

  Future<void> loadCurrent() async {
    try {
      final info = await PackageInfo.fromPlatform();
      currentVersionName = info.version;
      // رقم النسخة من اسمها (1.0.N): نسخ كل معالج يزيد أندرويد رقمها الداخلي
      final fromName = int.tryParse(info.version.split('.').last) ?? 0;
      final build = int.tryParse(info.buildNumber) ?? 0;
      currentVersionCode = fromName > 0 ? fromName : build % 1000;
    } catch (_) {}
  }

  /// يرجع آخر نسخة منشورة (أو null لو ما فيه اتصال)
  Future<AppReleaseInfo?> check() async {
    if (currentVersionCode == 0) await loadCurrent();
    try {
      final res = await http.get(_uri('/api/app/latest')).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      latest = AppReleaseInfo.fromJson(j);
      return latest;
    } catch (_) {
      return null;
    }
  }

  bool get hasUpdate => latest != null && latest!.isNewerThan(currentVersionCode);
  bool get mustUpdate =>
      latest != null && latest!.versionCode > 0 && latest!.mustUpdate(currentVersionCode);

  /// ينزّل النسخة ويتأكد من بصمتها. يرجع مسار الملف أو رسالة خطأ.
  Future<({String? path, String? error})> download(
    AppReleaseInfo r, {
    required void Function(double progress) onProgress,
  }) async {
    final client = http.Client();
    try {
      final req = http.Request('GET', _uri('/api/app/apk/${r.versionCode}'));
      final res = await client.send(req).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) {
        return (path: null, error: 'النسخة غير متاحة الآن، جرّب بعد شوي.');
      }
      final total = res.contentLength ?? r.size;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/dawadiya-update-${r.versionCode}.apk');
      final sink = file.openWrite();
      final digestOut = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestOut);
      var received = 0;
      await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        hasher.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress(received / total);
      }
      await sink.close();
      hasher.close();
      if (r.sha256.isNotEmpty && digestOut.value.toString() != r.sha256) {
        try {
          await file.delete();
        } catch (_) {}
        return (path: null, error: 'الملف ما نزل كامل أو تغيّر، جرّب مرة ثانية.');
      }
      return (path: file.path, error: null);
    } on TimeoutException {
      return (path: null, error: 'النت ضعيف، انقطع التنزيل. جرّب مرة ثانية.');
    } catch (_) {
      return (path: null, error: 'تعذّر التنزيل. تأكد من النت وجرّب مرة ثانية.');
    } finally {
      client.close();
    }
  }

  /// يفتح شاشة التثبيت في أندرويد
  Future<String?> install(String path) async {
    final r = await OpenFilex.open(path, type: 'application/vnd.android.package-archive');
    if (r.type == ResultType.done) return null;
    if (r.type == ResultType.permissionDenied) {
      return 'اسمح للتطبيق بتثبيت التحديثات من الإعدادات، وارجع اضغط «تحديث».';
    }
    return 'تعذّر فتح شاشة التثبيت: ${r.message}';
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
