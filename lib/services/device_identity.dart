// هوية الجوال: رقم عشوائي يتحفظ داخل التطبيق، ونوع الجوال (مثل Samsung A54).
// السيرفر يستخدمها لصفحة «الجلسات» وللقفل على الجهاز لو غلط كثير.

import 'dart:io';
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DeviceIdentity {
  static const _key = 'dawadiya_device_id_v1';
  static String? _id;
  static String? _label;

  /// الشركة المصنّعة (لشرح إعدادات البطارية حسب الجوال). فاضي في المتصفح والآيفون.
  static Future<String> manufacturer() async {
    if (kIsWeb) return '';
    try {
      if (Platform.isAndroid) {
        final a = await DeviceInfoPlugin().androidInfo;
        return a.manufacturer.toLowerCase();
      }
    } catch (_) {}
    return '';
  }

  static Future<String> id() async {
    if (_id != null) return _id!;
    try {
      final prefs = await SharedPreferences.getInstance();
      var v = prefs.getString(_key) ?? '';
      if (v.length < 16) {
        final r = Random.secure();
        v = List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
        await prefs.setString(_key, v);
      }
      _id = v;
    } catch (_) {
      _id = '';
    }
    return _id!;
  }

  static Future<String> label() async {
    if (_label != null) return _label!;
    var v = '';
    if (kIsWeb) {
      _label = 'متصفح (كمبيوتر)';
      return _label!;
    }
    // اسم الجوال من إعداداته (نفس «حول الهاتف»)، وإلا الشركة والموديل
    try {
      if (Platform.isAndroid) {
        final n = await const MethodChannel('dawadiya/device').invokeMethod<String>('deviceName');
        v = (n ?? '').trim();
      }
    } catch (_) {}
    if (v.isNotEmpty) {
      _label = v.length > 60 ? v.substring(0, 60) : v;
      return _label!;
    }
    try {
      if (Platform.isAndroid) {
        final a = await DeviceInfoPlugin().androidInfo;
        final brand = a.manufacturer.trim();
        final model = a.model.trim();
        v = model.toLowerCase().startsWith(brand.toLowerCase()) ? model : '$brand $model';
        v = v.isEmpty ? 'جوال Android' : v[0].toUpperCase() + v.substring(1);
      } else if (Platform.isIOS) {
        final i = await DeviceInfoPlugin().iosInfo;
        v = i.utsname.machine;
      } else if (Platform.isWindows) {
        final w = await DeviceInfoPlugin().windowsInfo;
        v = 'كمبيوتر ويندوز (${w.computerName})';
      }
    } catch (_) {}
    if (v.isEmpty) v = Platform.isWindows ? 'كمبيوتر ويندوز' : 'جوال';
    _label = v.length > 60 ? v.substring(0, 60) : v;
    return _label!;
  }
}
