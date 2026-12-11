// تحديث التطبيق من داخله: يسأل السيرفر عن آخر نسخة منشورة، وينزّل ملف
// التطبيق مباشرة (بدون أي ضغط)، ويتأكد إنه سليم، ثم يفتح شاشة التثبيت.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  static const _dm = MethodChannel('dawadiya/download');
  static const _kDlId = 'update_download_id';
  static const _kDlCode = 'update_download_code';

  /// تنزيل جاري الآن (عشان ما ينزل مرتين)
  Future<({String? path, String? error})>? _running;
  int _runningCode = 0;

  /// ينزّل بمدير التنزيلات في أندرويد: يكمل لو طلع من التطبيق، ويظهر في
  /// الإشعارات، ويكمل من حيث وقف لو انقطع النت. لو ما توفر نرجع للتنزيل العادي.
  Future<({String? path, String? error})> download(
    AppReleaseInfo r, {
    required void Function(double progress) onProgress,
  }) {
    if (_running != null && _runningCode == r.versionCode) {
      _progressListeners.add(onProgress);
      return _running!;
    }
    _runningCode = r.versionCode;
    _progressListeners
      ..clear()
      ..add(onProgress);
    final f = _downloadManaged(r).whenComplete(() {
      _running = null;
      _runningCode = 0;
    });
    _running = f;
    return f;
  }

  final List<void Function(double)> _progressListeners = [];
  void _progress(double p) {
    for (final l in List.of(_progressListeners)) {
      try {
        l(p);
      } catch (_) {}
    }
  }

  /// نسخة نزلت كاملة من قبل (مثلاً التطبيق انقفل وهي تنزل) وجاهزة للتثبيت
  Future<String?> readyFile(AppReleaseInfo r) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getInt(_kDlCode) != r.versionCode) return null;
      final id = prefs.getInt(_kDlId);
      if (id == null) return null;
      final q = await _dm.invokeMapMethod<String, dynamic>('query', {'id': id});
      if (q == null || q['status'] != 'success') return null;
      final res = await _verifyAndCopy(r, (q['path'] ?? '').toString());
      return res.path;
    } catch (_) {
      return null;
    }
  }

  Future<({String? path, String? error})> _downloadManaged(AppReleaseInfo r) async {
    int? id;
    late SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if (prefs.getInt(_kDlCode) == r.versionCode) id = prefs.getInt(_kDlId);
      if (id != null) {
        final q = await _dm.invokeMapMethod<String, dynamic>('query', {'id': id});
        final st = q?['status'];
        if (st == 'success') {
          final res = await _verifyAndCopy(r, (q!['path'] ?? '').toString());
          if (res.path != null) return res;
          id = null;
        } else if (st != 'running' && st != 'pending' && st != 'paused') {
          if (st == 'failed') await _dm.invokeMethod('remove', {'id': id});
          id = null;
        }
      }
      id ??= await _dm.invokeMethod<int>('enqueue', {
        'url': _uri('/api/app/apk/${r.versionCode}').toString(),
        'title': 'تحديث مياه الداودية',
        'description': 'النسخة 1.0.${r.versionCode}',
        'fileName': 'dawadiya-update-${r.versionCode}.apk',
      });
      if (id == null) return _downloadDirect(r);
      await prefs.setInt(_kDlId, id);
      await prefs.setInt(_kDlCode, r.versionCode);
    } on MissingPluginException {
      return _downloadDirect(r);
    } on PlatformException {
      return _downloadDirect(r);
    }
    // نتابع التقدّم لين يخلص (مدير التنزيلات يعيد المحاولة بنفسه لو انقطع النت)
    var stalled = 0;
    var last = -1;
    while (true) {
      await Future<void>.delayed(const Duration(seconds: 1));
      Map<String, dynamic>? q;
      try {
        q = await _dm.invokeMapMethod<String, dynamic>('query', {'id': id});
      } catch (_) {}
      final st = q?['status'] ?? 'missing';
      final done = (q?['done'] as num?)?.toInt() ?? 0;
      final total = (q?['total'] as num?)?.toInt() ?? 0;
      final size = total > 0 ? total : r.size;
      if (size > 0) _progress((done / size).clamp(0, 1).toDouble());
      if (st == 'success') {
        return _verifyAndCopy(r, (q!['path'] ?? '').toString());
      }
      if (st == 'failed' || st == 'missing') {
        try {
          await _dm.invokeMethod('remove', {'id': id});
        } catch (_) {}
        await prefs.remove(_kDlId);
        return (path: null, error: 'تعذّر التنزيل. تأكد من النت واضغط «حاول مرة ثانية» (يكمل من حيث وقف).');
      }
      // ننتظر النت مهما طال (يكمل لحاله)، بس نوقف المتابعة بعد ساعتين بلا تقدّم
      stalled = done == last ? stalled + 1 : 0;
      last = done;
      if (stalled > 7200) {
        return (path: null, error: 'النت مقطوع من فترة. التنزيل بيكمل لحاله لما يرجع النت.');
      }
    }
  }

  /// يتأكد من بصمة الملف وينسخه لمكان التثبيت
  Future<({String? path, String? error})> _verifyAndCopy(AppReleaseInfo r, String src) async {
    try {
      final f = File(src.replaceFirst('file://', ''));
      if (!await f.exists()) return (path: null, error: 'الملف ما انحفظ، جرّب مرة ثانية.');
      if (r.sha256.isNotEmpty) {
        final d = await sha256.bind(f.openRead()).first;
        if (d.toString() != r.sha256) {
          try {
            await f.delete();
          } catch (_) {}
          return (path: null, error: 'الملف ما نزل كامل أو تغيّر، جرّب مرة ثانية.');
        }
      }
      final dir = await getTemporaryDirectory();
      final out = await f.copy('${dir.path}/dawadiya-update-${r.versionCode}.apk');
      _progress(1);
      return (path: out.path, error: null);
    } catch (_) {
      return (path: null, error: 'تعذّر تجهيز الملف، جرّب مرة ثانية.');
    }
  }

  /// التنزيل العادي (لو مدير التنزيلات مو متوفر)
  Future<({String? path, String? error})> _downloadDirect(AppReleaseInfo r) async {
    final onProgress = _progress;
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
