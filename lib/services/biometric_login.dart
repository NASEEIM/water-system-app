// الدخول السريع بالبصمة: بعد ما يدخل الشخص بكلمة مروره مرة، يقدر يفعّل البصمة
// على هذا الجوال. بيانات الدخول تنحفظ مشفّرة في حماية الجوال، والبصمة تفتحها.
// المالك يرجع يكتب كلمة المرور كل 7 أيام.

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import 'secure_store.dart';

class BiometricAccount {
  final String key; // c:<رقم العداد> أو s:<مستخدم> أو a:<مستخدم>
  final String type; // client | staff | admin
  final String label; // الاسم اللي يطلع في القائمة
  final String username;
  final String meterNumber;
  final String clientName;
  String password;
  String lastPasswordAt; // آخر مرة دخل بكلمة المرور
  final bool isOwner;

  BiometricAccount({
    required this.key,
    required this.type,
    required this.label,
    this.username = '',
    this.meterNumber = '',
    this.clientName = '',
    required this.password,
    required this.lastPasswordAt,
    this.isOwner = false,
  });

  Map<String, dynamic> toJson() => {
        'key': key,
        'type': type,
        'label': label,
        'username': username,
        'meterNumber': meterNumber,
        'clientName': clientName,
        'password': password,
        'lastPasswordAt': lastPasswordAt,
        'isOwner': isOwner,
      };

  factory BiometricAccount.fromJson(Map<String, dynamic> j) => BiometricAccount(
        key: (j['key'] ?? '').toString(),
        type: (j['type'] ?? '').toString(),
        label: (j['label'] ?? '').toString(),
        username: (j['username'] ?? '').toString(),
        meterNumber: (j['meterNumber'] ?? '').toString(),
        clientName: (j['clientName'] ?? '').toString(),
        password: (j['password'] ?? '').toString(),
        lastPasswordAt: (j['lastPasswordAt'] ?? '').toString(),
        isOwner: j['isOwner'] == true,
      );

  /// المالك: لازم كلمة المرور كل 7 أيام
  bool get needsPassword {
    if (!isOwner) return false;
    final t = DateTime.tryParse(lastPasswordAt);
    return t == null || DateTime.now().difference(t) > const Duration(days: 7);
  }
}

class BiometricLogin {
  static const _key = 'dawadiya_biometric_v1';
  static final LocalAuthentication _auth = LocalAuthentication();

  static Future<bool> available() async {
    try {
      final supported = await _auth.isDeviceSupported();
      final can = await _auth.canCheckBiometrics;
      if (!supported || !can) return false;
      final list = await _auth.getAvailableBiometrics();
      return list.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<List<BiometricAccount>> accounts() async {
    try {
      final raw = await SecureDataStore.read(_key);
      if (raw == null || raw.isEmpty) return [];
      return [
        for (final e in jsonDecode(raw) as List)
          BiometricAccount.fromJson(Map<String, dynamic>.from(e as Map))
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> _save(List<BiometricAccount> list) =>
      SecureDataStore.write(_key, jsonEncode([for (final a in list) a.toJson()]));

  static Future<BiometricAccount?> find(String key) async {
    for (final a in await accounts()) {
      if (a.key == key) return a;
    }
    return null;
  }

  static Future<void> upsert(BiometricAccount acc) async {
    final list = await accounts()..removeWhere((a) => a.key == acc.key);
    list.insert(0, acc);
    await _save(list);
  }

  static Future<void> remove(String key) async {
    final list = await accounts()..removeWhere((a) => a.key == key);
    await _save(list);
  }

  /// بعد تغيير كلمة المرور أو الدخول بها: نحدّث المحفوظ
  static Future<void> passwordUsed(String key, String password) async {
    final list = await accounts();
    var changed = false;
    for (final a in list) {
      if (a.key == key) {
        a.password = password;
        a.lastPasswordAt = DateTime.now().toIso8601String();
        changed = true;
      }
    }
    if (changed) await _save(list);
  }

  /// الجوال عليه بصمة أو رمز قفل نقدر نفتح فيه قفل المسؤول؟
  static Future<bool> deviceCanLock() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// ليش البصمة ما تشتغل على هذا الجوال؟ (null = تشتغل)
  static Future<String?> problem() async {
    try {
      if (!await _auth.isDeviceSupported()) return 'جوالك ما يدعم البصمة.';
      if (!await _auth.canCheckBiometrics) {
        return 'ما فيه بصمة مسجّلة في جوالك. سجّلها من إعدادات الجوال ← الأمان ← البصمة.';
      }
      if ((await _auth.getAvailableBiometrics()).isEmpty) {
        return 'ما فيه بصمة مسجّلة في جوالك. سجّلها من إعدادات الجوال ← الأمان ← البصمة.';
      }
      return null;
    } catch (e) {
      return 'تعذّر تشغيل البصمة على هذا الجوال ($e).';
    }
  }

  /// آخر سبب فشل للبصمة (للعرض)
  static String lastError = '';

  /// يطلب البصمة. true = نجحت
  static Future<bool> authenticate(String reason) async {
    lastError = '';
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        // البصمة أول، ولو ما رضت (إصبع مبلول مثلاً) يقبل رمز قفل الجوال
        options: const AuthenticationOptions(biometricOnly: false, stickyAuth: true),
      );
      if (!ok) lastError = '';
      return ok;
    } on PlatformException catch (e) {
      lastError = switch (e.code) {
        'NotEnrolled' => 'ما فيه بصمة مسجّلة في جوالك. سجّلها من إعدادات الجوال.',
        'LockedOut' => 'محاولات كثيرة. انتظر شوي وجرّب البصمة مرة ثانية.',
        'PermanentlyLockedOut' => 'البصمة مقفلة. افتح قفل الجوال بالرمز وبعدها جرّب.',
        'PasscodeNotSet' => 'لازم تحط رمز قفل للجوال قبل البصمة.',
        'NotAvailable' => 'البصمة غير متاحة على هذا الجوال الحين.',
        _ => 'تعذّرت البصمة: ${e.message ?? e.code}',
      };
      return false;
    } catch (e) {
      lastError = 'تعذّرت البصمة: $e';
      return false;
    }
  }
}
