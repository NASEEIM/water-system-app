// إشعارات الجوال المحلية: تذكيرات يجدولها التطبيق وتطلع في وقتها حتى
// لو الجوال بدون نت والتطبيق مقفول (مثل المنبّه).

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class LocalNotify {
  static final _p = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  // مجموعات الأرقام: كل نوع يلغي مجموعته ويعيد جدولتها
  static const clientBase = 1000; // تذكيرات العميل (متأخرات + تنبيهات مجدولة)
  static const offlineBase = 2000; // مهلة العمل بدون نت
  static const popBase = 3000; // إشعارات جديدة من الإدارة (تطلع فوراً)

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'dawadiya_reminders',
      'تذكيرات مياه الداودية',
      channelDescription: 'تذكير السداد والتنبيهات المجدولة ومهلة العمل بدون نت',
      importance: Importance.high,
      priority: Priority.high,
      // المبالغ ما تطلع على شاشة القفل: تبان بعد فتح القفل بس
      visibility: NotificationVisibility.private,
    ),
  );

  static Future<bool> init() async {
    if (_ready) return true;
    try {
      tzdata.initializeTimeZones();
      await _p.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ));
      _ready = true;
    } catch (_) {
      // الاختبارات أو جوال ما يدعمها: نكمل بدون إشعارات
    }
    return _ready;
  }

  /// أندرويد 13+: يطلب إذن الإشعارات (مرة وحدة عند أول دخول)
  static Future<void> requestPermission() async {
    if (!await init()) return;
    try {
      await _p
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }

  static Future<void> show(int id, String title, String body) async {
    if (!await init()) return;
    try {
      await _p.show(id, title, body, _details);
    } catch (_) {}
  }

  /// يجدول إشعار في وقت معيّن (يتجاهل الأوقات اللي فاتت)
  static Future<void> schedule(int id, String title, String body, DateTime when) async {
    if (!await init()) return;
    if (!when.isAfter(DateTime.now())) return;
    try {
      await _p.zonedSchedule(
        id,
        title,
        body,
        tz.TZDateTime.from(when.toUtc(), tz.UTC),
        _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (_) {}
  }

  static Future<void> cancelGroup(int base, {int size = 100}) async {
    if (!await init()) return;
    try {
      for (var i = base; i < base + size; i++) {
        await _p.cancel(i);
      }
    } catch (_) {}
  }
}

/// تذكيرات العميل: تنحسب من بيانات عداده كل ما يتزامن، وتنلغى لما يسدد.
class ClientReminderPlan {
  final String title;
  final String body;
  final DateTime when;
  const ClientReminderPlan(this.title, this.body, this.when);

  /// الساعة 10 الصبح بعد [days] يوم (بتوقيت الجوال)
  static DateTime morningAfter(DateTime now, int days) {
    final d = DateTime(now.year, now.month, now.day).add(Duration(days: days));
    return DateTime(d.year, d.month, d.day, 10);
  }

  static List<ClientReminderPlan> build({
    required DateTime now,
    required double unpaid,
    required List<String> unpaidMonths,
    required List<({String title, String kind, DateTime startsAt})> upcoming,
    String Function(double)? money,
  }) {
    final out = <ClientReminderPlan>[];
    final fmt = money ?? (v) => v.toStringAsFixed(0);
    if (unpaid > 0.009) {
      final months = unpaidMonths.length;
      final what = months == 1
          ? 'فاتورة ${unpaidMonths.first} لسا ما تسددت'
          : months > 1
              ? 'عليك $months فواتير ما تسددت'
              : 'عليك مبلغ ما تسدد';
      for (final d in const [3, 10, 20]) {
        out.add(ClientReminderPlan(
          'تذكير السداد',
          '$what. المتبقي ${fmt(unpaid)} ر.ي. افتح التطبيق وسدّد من محفظتك أو عند المحصّل.',
          morningAfter(now, d),
        ));
      }
    }
    for (final a in upcoming) {
      if (!a.startsAt.isAfter(now)) continue;
      final label = reminderKindLabel(a.kind);
      out.add(ClientReminderPlan('$label: ${a.title}', 'افتح التطبيق للتفاصيل.', a.startsAt));
    }
    return out;
  }
}

String reminderKindLabel(String kind) => switch (kind) {
      'outage' => 'عطل',
      'maintenance' => 'صيانة',
      _ => 'تنبيه',
    };
