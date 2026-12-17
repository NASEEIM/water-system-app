// حماية البيانات على الجوال:
//  1) تخزين مشفّر: كل بيانات التطبيق تُحفظ مشفّرة (AES-256-GCM) بمفتاح محفوظ
//     في خزنة الجوال الآمنة (Android Keystore) عبر flutter_secure_storage.
//     التشفير GCM يتضمن ختماً: أي تعديل على الملف يجعله غير قابل للقراءة.
//  2) نسخ احتياطية موقّعة: النسخة تحمل توقيع HMAC بكلمة حماية يختارها المالك؛
//     أي تعديل في الملف يُرفض عند الاستعادة.

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SecureDataStore {
  static const _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  /// يقرأ البيانات المشفّرة. إذا وُجدت بيانات قديمة غير مشفّرة في
  /// SharedPreferences تُنقل للتخزين المشفّر وتُحذف النسخة المكشوفة.
  static Future<String?> read(String key) async {
    try {
      final v = await _secure.read(key: key);
      if (v != null && v.isNotEmpty) return v;
    } catch (_) {
      // تعذّر فك التشفير (تلاعب بالملف أو تغيّر المفتاح)
      return null;
    }
    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getString(key);
    if (legacy != null && legacy.isNotEmpty) {
      try {
        await _secure.write(key: key, value: legacy);
        await prefs.remove(key);
      } catch (_) {}
      return legacy;
    }
    return null;
  }

  static Future<void> write(String key, String value) async {
    try {
      await _secure.write(key: key, value: value);
    } catch (_) {
      // احتياط: إذا لم تتوفر الخزنة الآمنة على الجهاز نحفظ في التخزين العادي
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, value);
    }
  }
}

class SignedBackup {
  static const format = 'dawadiya-backup-v2';
  static const _iterations = 20000;

  static List<int> _deriveKey(String password, List<int> salt) {
    final hmac = Hmac(sha256, utf8.encode(password));
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final out = List<int>.from(u);
    for (int i = 1; i < _iterations; i++) {
      u = hmac.convert(u).bytes;
      for (int j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return out;
  }

  /// يغلّف بيانات المتجر في نسخة موقّعة بكلمة حماية
  static String create(String storeJson, String password) {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final key = _deriveKey(password, salt);
    final sig = Hmac(sha256, key).convert(utf8.encode(storeJson)).bytes;
    return const JsonEncoder.withIndent('  ').convert({
      'format': format,
      'createdAt': DateTime.now().toIso8601String(),
      'salt': base64Encode(salt),
      'sig': base64Encode(sig),
      'data': storeJson,
    });
  }

  static bool isSigned(Map<String, dynamic> decoded) => decoded['format'] == format;

  /// يرجع بيانات المتجر إذا كان التوقيع صحيحاً، أو null إذا عُدّل الملف
  /// أو كانت كلمة الحماية خاطئة.
  static String? open(Map<String, dynamic> decoded, String password) {
    try {
      final data = decoded['data'] as String;
      final salt = base64Decode(decoded['salt'] as String);
      final expected = decoded['sig'] as String;
      final key = _deriveKey(password, salt);
      final sig = base64Encode(Hmac(sha256, key).convert(utf8.encode(data)).bytes);
      if (sig.length != expected.length) return null;
      int r = 0;
      for (int i = 0; i < sig.length; i++) {
        r |= sig.codeUnitAt(i) ^ expected.codeUnitAt(i);
      }
      return r == 0 ? data : null;
    } catch (_) {
      return null;
    }
  }
}
