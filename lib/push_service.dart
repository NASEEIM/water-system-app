// إشعارات الجوال من السيرفر (Firebase Cloud Messaging): توصل حتى والتطبيق مقفول.
// الإعدادات عامة (موجودة داخل أي تطبيق أندرويد)، والمفتاح السري في السيرفر بس.
import 'dart:async';

import 'package:dawadiya_core/api_client.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'local_notify.dart';

class PushService {
  static const _options = FirebaseOptions(
    apiKey: 'AIzaSyBje8Z8fprfvA9nSI_XwQUU592jPwtk7Bk',
    appId: '1:542744301898:android:6f11276892c995aef4b1b3',
    messagingSenderId: '542744301898',
    projectId: 'dawadiya-water',
    storageBucket: 'dawadiya-water.firebasestorage.app',
  );

  static bool _inited = false;
  static String _token = '';
  static String _registeredFor = '';

  /// شغّالة: الإشعارات توصل من السيرفر مباشرة (ما نكرر إشعارات محلية)
  static bool active = false;

  /// لما يوصل إشعار والتطبيق مفتوح: نسحب التحديثات بدل ما نكرر الإشعار
  static void Function()? onForeground;

  static Future<bool> _init() async {
    if (_inited) return true;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      await Firebase.initializeApp(options: _options);
      FirebaseMessaging.onMessage.listen((m) {
        final n = m.notification;
        if (onForeground != null) {
          onForeground!();
        } else if (n != null) {
          LocalNotify.show(LocalNotify.popBase + 9, n.title ?? 'مياه الداودية', n.body ?? '');
        }
      });
      FirebaseMessaging.instance.onTokenRefresh.listen((t) {
        _token = t;
        _registeredFor = '';
      });
      _inited = true;
    } catch (_) {
      // بدون Firebase (اختبارات أو جوال بدون خدمات Google): نكمل بالإشعارات المحلية
    }
    return _inited;
  }

  /// بعد دخول العميل: يسجّل الجوال في السيرفر (مرة لكل حساب)
  static Future<void> register(DawadiyaApiClient api, String account) async {
    if (account.isEmpty || _registeredFor == account) return;
    if (!await _init()) return;
    try {
      await LocalNotify.requestPermission();
      final t = await FirebaseMessaging.instance.getToken();
      if (t == null || t.isEmpty) return;
      _token = t;
      final r = await api.pushRegister(t);
      if (r.ok) {
        _registeredFor = account;
        active = r.body['push'] == true;
      }
    } catch (_) {}
  }

  /// عند الخروج: الجوال ما يستقبل إشعارات الحساب بعدها
  static Future<void> unregister(DawadiyaApiClient api) async {
    if (_token.isEmpty || _registeredFor.isEmpty) return;
    try {
      await api.pushUnregister(_token);
    } catch (_) {}
    _registeredFor = '';
    active = false;
  }
}
