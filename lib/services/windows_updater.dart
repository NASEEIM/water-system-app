import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as cg;
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/net_client.dart';
import '../platform/update_key.dart';

class WindowsRelease {
  final int versionCode;
  final String versionName;
  final int size;
  final String sha256;
  final bool forced;
  final String sig;
  const WindowsRelease(this.versionCode, this.versionName, this.size, this.sha256,
      {this.forced = false, this.sig = ''});
}

/// تحديث برنامج الويندوز: يسأل السيرفر عن آخر نسخة، ينزّل ملف التثبيت،
/// يتأكد من بصمته، ويشغّله بصمت (يقفل البرنامج ويثبّت ويفتحه من جديد).
class WindowsUpdater {
  final String baseUrl;
  WindowsUpdater(String url) : baseUrl = url.replaceAll(RegExp(r'/+$'), '');

  http.Client _client() => appHttpClient() ?? http.Client();

  /// نسخة أحدث من المثبّتة؟ (null = لا، أو ما فيه نت)
  Future<WindowsRelease?> check() async {
    final c = _client();
    try {
      final res = await c.get(Uri.parse('$baseUrl/api/app/windows/latest')).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final code = (j['versionCode'] as num?)?.toInt() ?? 0;
      final mine = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
      // ما عرفنا رقم النسخة المثبّتة: ما نعرض تحديث (عشان ما يتكرر كل فتحة)
      if (mine <= 0 || code <= mine) return null;
      // بدون ختم ما نعرض التحديث أصلاً (ما راح يتثبّت)
      if (kWindowsUpdatePublicKey.isEmpty || '${j['sig'] ?? ''}'.isEmpty) return null;
      return WindowsRelease(code, '${j['versionName'] ?? ''}', (j['size'] as num?)?.toInt() ?? 0, '${j['sha256'] ?? ''}',
          forced: j['forced'] == true, sig: '${j['sig'] ?? ''}');
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }

  /// ينزّل الملف ويرجع مساره (null = فشل أو البصمة ما تطابق)
  Future<String?> download(WindowsRelease r, void Function(double) onProgress) async {
    final c = _client();
    try {
      final res = await c.send(http.Request('GET', Uri.parse('$baseUrl/api/app/windows')));
      if (res.statusCode != 200) return null;
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}Dawadiya-Setup-${r.versionCode}.exe');
      final sink = f.openWrite();
      final total = res.contentLength ?? r.size;
      var got = 0;
      final hashSink = _DigestSink();
      final hasher = sha256.startChunkedConversion(hashSink);
      await for (final chunk in res.stream) {
        sink.add(chunk);
        hasher.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress(got / total);
      }
      await sink.close();
      hasher.close();
      final hex = hashSink.value.toString();
      // الملف لازم يطابق البصمة، والبصمة لازم عليها ختم GitHub (المفتاح الخاص مو على السيرفر)
      if (hex != r.sha256 || !await verifySignature(hex, r.sig)) {
        await f.delete();
        return null;
      }
      return f.path;
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }

  /// يتأكد من الختم الرقمي (Ed25519) على بصمة الملف
  static Future<bool> verifySignature(String sha256Hex, String sigB64) async {
    if (kWindowsUpdatePublicKey.isEmpty || sigB64.isEmpty) return false;
    try {
      final pub = base64Decode(kWindowsUpdatePublicKey);
      final sig = base64Decode(sigB64);
      return await cg.Ed25519().verify(
        utf8.encode(sha256Hex),
        signature: cg.Signature(sig, publicKey: cg.SimplePublicKey(pub, type: cg.KeyPairType.ed25519)),
      );
    } catch (_) {
      return false;
    }
  }

  /// يشغّل التثبيت بصمت ويقفل البرنامج (ملف التثبيت يفتحه من جديد بعد ما يخلص)
  static Future<void> installAndExit(String path) async {
    await Process.start(path, ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'],
        mode: ProcessStartMode.detached);
    exit(0);
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
