// تنبيهات تيليجرام للمالك: الأمان (فوري) والتقرير اليومي (12:05 بعد منتصف الليل).
// كل شي يشتغل بس لما تنضبط المتغيرات في .env، وإلا ما يرسل ولا شي.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:postgres/postgres.dart';

part 'period_report.dart';

/// الإعدادات من البيئة
class OpsConfig {
  final String botToken;

  /// قناة الأمان (المالك بس)
  final String securityChat;

  /// قناة التقارير (اليومي)
  final String reportsChat;

  /// قناة التقرير الأسبوعي والشهري (فاضية = ما ينرسل)
  final String weeklyChat;
  final String monthlyChat;

  /// مجلد النسخ الاحتياطية (للقراءة بس)
  final String backupsDir;

  const OpsConfig({
    this.botToken = '',
    this.securityChat = '',
    this.reportsChat = '',
    this.weeklyChat = '',
    this.monthlyChat = '',
    this.backupsDir = '/backups',
  });

  factory OpsConfig.fromEnv(Map<String, String> env) => OpsConfig(
        botToken: (env['TELEGRAM_BOT_TOKEN'] ?? '').trim(),
        securityChat: (env['TG_SECURITY_CHAT'] ?? '').trim(),
        reportsChat: (env['TG_REPORTS_CHAT'] ?? '').trim(),
        weeklyChat: (env['TG_WEEKLY_CHAT'] ?? '').trim(),
        monthlyChat: (env['TG_MONTHLY_CHAT'] ?? '').trim(),
        backupsDir: (env['BACKUPS_DIR'] ?? '/backups').trim(),
      );

  bool get enabled => botToken.isNotEmpty;
}

/// توقيت الرياض (UTC+3 طول السنة)
DateTime riyadhNow() => DateTime.now().toUtc().add(const Duration(hours: 3));


/// «2026-12-11 14:05» بتوقيت الرياض
String riyadhStamp(DateTime utc) {
  final t = utc.toUtc().add(const Duration(hours: 3));
  return formatFullTimestamp(DateTime(t.year, t.month, t.day, t.hour, t.minute));
}

/// بداية يوم الرياض (00:00) لتاريخ [riyadhDay] بتوقيت UTC
DateTime riyadhDayStartUtc(DateTime riyadhDay) =>
    DateTime.utc(riyadhDay.year, riyadhDay.month, riyadhDay.day)
        .subtract(const Duration(hours: 3));

String money(num v) {
  final neg = v < 0;
  final fixed = v.abs().toStringAsFixed(2);
  final parts = fixed.split('.');
  final whole = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  final dec = parts[1] == '00' ? '' : '.${parts[1]}';
  return '${neg ? '-' : ''}$whole$dec ر.ي';
}

String _sizeText(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / 1024).toStringAsFixed(0)} KB';
}

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

/// أنواع العمليات اللي تنرسل فوراً لقناة الأمان
const securityEventTypes = {
  'record_reading',
  'save_expense',
  'delete_expense',
  'patch_settings',
  'save_announcement',
  'dismiss_account',
  'restore_account',
  'cancel_month_payments',
  'set_month_fees',
  'set_unit_price',
  'save_admin',
  'save_staff',
  'delete_staff',
  'delete_admin',
  'delete_meter',
  'archive_meter',
  'restore_meter',
  'wipe_test_data',
  'cancel_cash',
  'reset_client_password',
  'set_invoice_start',
  'decide_approval',
  'recover_password',
  'recover_failed',
  'change_password',
  'set_pin',
  'revoke_other_sessions',
  'delete_release',
  'seed_demo',
};

/// نص تنبيه الأمان لعملية من السجل، أو null إذا ما تستاهل تنبيه
String? securityText({
  required String type,
  required String actor,
  required String role,
  required Map<String, dynamic> payload,
  String meterNumber = '',
  String clientName = '',
  required DateTime atUtc,
}) {
  final who = '$actor (${_roleLabel(role)})';
  final meter = meterNumber.isEmpty
      ? ''
      : '\nالعداد: $meterNumber${clientName.isEmpty ? '' : ' — $clientName'}';
  String msg;
  switch (type) {
    case 'record_reading':
      // تنبيه بس لو القراءة انعدلت بعد ما انسجلت
      if (payload['oldReading'] == null) return null;
      msg = '✏️ تعديل قراءة مسجّلة\nالشهر: ${payload['month']}\n'
          'من ${payload['oldReading']} إلى ${payload['reading']} • الفاتورة: ${money(_d(payload['amount']))}$meter';
    case 'save_expense':
      final edit = payload['edit'] == true;
      msg = edit
          ? '🔧 تعديل مصروف صيانة: ${payload['itemName']}\n'
              'من ${money(_d(payload['oldAmount']))} إلى ${money(_d(payload['amount']))} (${payload['monthKey']})'
          : '🔧 مصروف صيانة جديد: ${payload['itemName']}\n${money(_d(payload['amount']))} (${payload['monthKey']})';
    case 'delete_expense':
      msg = '🗑️ حذف مصروف صيانة: ${payload['itemName']}\n${money(_d(payload['amount']))} (${payload['monthKey']})';
    case 'patch_settings':
      final w = payload['watched'];
      if (w is! Map || w.isEmpty) return null;
      final lines = [
        for (final e in w.entries)
          '• ${_settingLabel('${e.key}')}: ${_short((e.value as Map)['old'])} ← ${_short((e.value as Map)['new'])}'
      ];
      msg = '⚙️ تغيير إعدادات حساسة\n${lines.join('\n')}';
    case 'save_announcement':
      final starts = DateTime.tryParse('${payload['startsAt'] ?? ''}');
      msg = '📢 ${payload['edit'] == true ? 'تعديل' : 'نشر'} تنبيه للعملاء: ${payload['title']}\n'
          'لمين: ${payload['audience']}'
          '${starts == null ? '' : '\nيطلع للعملاء: ${riyadhStamp(starts)}'}';
    case 'dismiss_account':
      msg = '⛔ إقالة ${payload['kind'] == 'admin' ? 'مسؤول' : 'محصّل'}: ${payload['name']} (${payload['username']})';
    case 'restore_account':
      msg = '↩️ إرجاع ${payload['kind'] == 'admin' ? 'مسؤول' : 'محصّل'}: ${payload['name']} (${payload['username']})';
    case 'cancel_month_payments':
      msg = '↩️ إلغاء سداد\nالشهر: ${payload['month']}\nالمبلغ: ${money(_d(payload['amount']))}$meter';
    case 'set_month_fees':
      msg = '✏️ تعديل مبلغ فاتورة\nالشهر: ${payload['month']}\n'
          'اشتراك: ${money(_d(payload['sub']))} • أخرى: ${money(_d(payload['other']))}$meter';
    case 'set_unit_price':
      msg = '💲 تغيير سعر الوحدة\nمن ${money(_d(payload['old']))} إلى ${money(_d(payload['new']))}';
    case 'save_admin':
      msg = '👤 إضافة أو تعديل مسؤول\nاسم المستخدم: ${payload['username']}';
    case 'save_staff':
      final isNew = payload['new'] == true;
      final active = payload['isActive'] != false;
      msg = isNew
          ? '👤 إضافة محصّل جديد: ${payload['username']}'
          : '👤 تعديل محصّل: ${payload['username']}${active ? '' : ' (موقوف)'}';
    case 'delete_staff':
      msg = '🗑️ حذف محصّل: ${payload['username']}';
    case 'delete_admin':
      msg = '🗑️ حذف مسؤول نهائياً: ${payload['name'] ?? ''} (${payload['username']})';
    case 'archive_meter':
      msg = '📦 أرشفة عداد\nالعداد: ${payload['meterNumber']} — ${payload['clientName'] ?? ''}';
    case 'restore_meter':
      msg = '♻️ استعادة عداد من الأرشيف\nالعداد: ${payload['meterNumber']} — ${payload['clientName'] ?? ''}';
    case 'set_pin':
      msg = '🔐 تم وضع أو تغيير رمز التحقق (PIN)';
    case 'delete_meter':
      msg = '🗑️ حذف عداد نهائياً\nالعداد: ${payload['meterNumber']} — ${payload['clientName']}';
    case 'wipe_test_data':
      msg = '🧹 مسح البيانات التجريبية وتصفير سجل الرقابة\n'
          'العدادات: ${payload['meters'] ?? 0} • عمليات السجل: ${payload['events'] ?? 0}';
    case 'cancel_cash':
      msg = '↩️ إلغاء مبلغ سجّله محصّل$meter\nالمبلغ: ${payload['amount']} • المحصّل: ${payload['collector']}\nالسبب: ${payload['reason']}';
    case 'reset_client_password':
      msg = '🔑 كلمة مرور مؤقتة لعميل$meter';
    case 'set_invoice_start':
      msg = '🔢 تغيير بداية ترقيم الفواتير';
    case 'decide_approval':
      msg = '✅ قرار على طلب موافقة';
    case 'recover_password':
      msg = '🔑 استرجاع كلمة مرور بكود الاسترجاع';
    case 'recover_failed':
      msg = '⚠️ محاولة استرجاع كلمة مرور فاشلة';
    case 'change_password':
      // كلمات مرور العملاء ما تهم هنا
      if (role != 'owner' && role != 'admin') return null;
      msg = '🔑 تغيير كلمة مرور';
    case 'revoke_other_sessions':
      msg = '🚪 تسجيل خروج كل الأجهزة الثانية';
    case 'delete_release':
      msg = '🗑️ حذف نسخة من التطبيق: ${payload['versionCode'] ?? ''}';
    case 'seed_demo':
      msg = '🧪 توليد بيانات تجريبية (${payload['count']} عداد)';
    default:
      return null;
  }
  return '🛡️ $msg\nبواسطة: $who\nالوقت: ${riyadhStamp(atUtc)}';
}

String _settingLabel(String k) => switch (k) {
      'kuraimiAccount' => 'حساب الكريمي',
      'jaibWalletAccount' => 'حساب جيب',
      'customPaymentAccount' => 'حساب التحويل الثاني',
      'supportConfig' => 'إعدادات الدعم',
      'adminTwoFactorEnabled' => 'التحقق بخطوتين',
      _ => k,
    };

String _short(Object? v) {
  final t = v is Map || v is List ? jsonEncode(v) : '${v ?? ''}';
  if (t.trim().isEmpty) return '(فاضي)';
  return t.length > 120 ? '${t.substring(0, 120)}…' : t;
}

String _roleLabel(String role) => switch (role) {
      'owner' => 'المالك',
      'admin' => 'مسؤول',
      'staff' => 'محصّل',
      'client' => 'عميل',
      _ => role,
    };

/// التقرير اليومي ليوم الرياض اللي يبدأ في [dayStartUtc]
Future<String> buildDailyReport(Session db, DateTime dayStartUtc,
    {String backupsDir = '/backups'}) async {
  final end = dayStartUtc.add(const Duration(days: 1));
  final range = {'s': dayStartUtc.toIso8601String(), 'e': end.toIso8601String()};
  // «الجمعة 11-12-2026» (بدون الساعة)
  final stamp = riyadhStamp(dayStartUtc);
  final cut = stamp.indexOf(' الساعة');
  final dayLabel = cut > 0 ? stamp.substring(0, cut) : stamp;

  Future<List<List<Object?>>> q(String sql) async {
    final r = await db.execute(Sql.named(sql), parameters: range);
    return [for (final row in r) row.toList()];
  }

  // الفلوس
  final pays = await q('''
    SELECT (payload->>'fromWallet')::boolean, count(*), coalesce(sum((payload->>'amount')::numeric), 0)
    FROM events WHERE type = 'pay' AND at >= @s::timestamptz AND at < @e::timestamptz
    GROUP BY 1
  ''');
  var cashCount = 0, walletCount = 0;
  var cash = 0.0, fromWallet = 0.0;
  for (final r in pays) {
    if (r[0] == true) {
      walletCount = r[1] as int;
      fromWallet = _d(r[2]);
    } else {
      cashCount += r[1] as int;
      cash += _d(r[2]);
    }
  }
  final cancels = await q('''
    SELECT count(*), coalesce(sum((payload->>'amount')::numeric), 0) FROM events
    WHERE type = 'cancel_month_payments' AND at >= @s::timestamptz AND at < @e::timestamptz
  ''');
  final readings = await q('''
    SELECT count(*) FROM events WHERE type = 'record_reading'
    AND at >= @s::timestamptz AND at < @e::timestamptz
  ''');

  // طلبات الشحن
  final decided = await q('''
    SELECT type, actor, count(*), coalesce(sum((payload->>'amount')::numeric), 0) FROM events
    WHERE type IN ('confirm_deposit', 'reject_deposit')
    AND at >= @s::timestamptz AND at < @e::timestamptz
    GROUP BY 1, 2 ORDER BY 3 DESC
  ''');
  var confirmed = 0, rejected = 0;
  var confirmedAmount = 0.0;
  final byActor = <String, int>{};
  for (final r in decided) {
    final n = r[2] as int;
    if (r[0] == 'confirm_deposit') {
      confirmed += n;
      confirmedAmount += _d(r[3]);
    } else {
      rejected += n;
    }
    final a = '${r[1]}';
    byActor[a] = (byActor[a] ?? 0) + n;
  }
  final submitted = await q('''
    SELECT count(*) FROM events WHERE type = 'submit_deposit'
    AND at >= @s::timestamptz AND at < @e::timestamptz
  ''');
  final pending = await db.execute(
      "SELECT count(*), coalesce(sum((doc->>'amount')::numeric), 0) FROM deposits WHERE status = 'pending'");

  // البلاغات
  final newReports = await q('''
    SELECT count(*) FROM events WHERE type = 'create_report'
    AND at >= @s::timestamptz AND at < @e::timestamptz
  ''');
  final resolvedReports = await q('''
    SELECT count(*) FROM events WHERE type = 'update_report' AND payload->>'status' = 'resolved'
    AND at >= @s::timestamptz AND at < @e::timestamptz
  ''');
  final openReports = await db.execute("SELECT count(*) FROM reports WHERE status <> 'resolved'");

  // الأمان
  final failures = await q('''
    SELECT count(*), count(DISTINCT nullif(device_id, '')) FROM login_failures
    WHERE at >= @s::timestamptz AND at < @e::timestamptz
  ''');
  final security = await q('''
    SELECT count(*) FROM events WHERE type = ANY(@types)
    AND at >= @s::timestamptz AND at < @e::timestamptz
  '''.replaceFirst('@types', "ARRAY[${securityEventTypes.map((t) => "'$t'").join(',')}]"));

  // السيرفر
  final meters = await db.execute(
      "SELECT count(*) FILTER (WHERE NOT coalesce((doc->>'isArchived')::boolean, false)), count(*) FROM meters");
  final dbSize = await db.execute('SELECT pg_database_size(current_database())');
  final version = await db.execute(
      "SELECT version_name FROM app_releases WHERE status = 'published' ORDER BY version_code DESC LIMIT 1");

  final b = StringBuffer()
    ..writeln('📊 تقرير يوم $dayLabel')
    ..writeln()
    ..writeln('💰 الفلوس')
    ..writeln('• المحصّل (نقد وتحويل): ${money(cash)} — $cashCount عملية')
    ..writeln('• شحن محافظ معتمد: ${money(confirmedAmount)}')
    ..writeln('• سداد من المحافظ: ${money(fromWallet)} — $walletCount عملية')
    ..writeln('• إلغاء سداد: ${cancels.first[0]} (${money(_d(cancels.first[1]))})')
    ..writeln('• قراءات مسجّلة: ${readings.first[0]}')
    ..writeln()
    ..writeln('💳 طلبات الشحن')
    ..writeln('• جديدة: ${submitted.first[0]}')
    ..writeln('• ✅ اعتُمد: $confirmed (${money(confirmedAmount)})')
    ..writeln('• ❌ رُفض: $rejected')
    ..writeln('• ⏳ ينتظر الحين: ${pending.first[0]} (${money(_d(pending.first[1]))})');
  if (byActor.isNotEmpty) {
    b.writeln('• 👤 ${byActor.entries.map((e) => '${e.key} ${e.value}').join('، ')}');
  }
  b
    ..writeln()
    ..writeln('📝 البلاغات')
    ..writeln('• جديدة: ${newReports.first[0]} • انحلت: ${resolvedReports.first[0]} • مفتوحة: ${openReports.first[0]}')
    ..writeln()
    ..writeln('🛡️ الأمان')
    ..writeln('• محاولات دخول فاشلة: ${failures.first[0]} (من ${failures.first[1]} جهاز)')
    ..writeln('• عمليات حساسة: ${security.first[0]}')
    ..writeln()
    ..writeln('🖥️ السيرفر')
    ..writeln('• العدادات: ${meters.first[0]} مشغّل من ${meters.first[1]}')
    ..writeln('• حجم القاعدة: ${_sizeText((dbSize.first[0] as int))}')
    ..writeln('• نسخة التطبيق: ${version.isEmpty ? '-' : version.first[0]}');
  b.write(_backupLines(backupsDir));
  return b.toString().trimRight();
}

/// حالة النسخة الاحتياطية (يكتبها حاوي النسخ في status.json)
String _backupLines(String dir) {
  final b = StringBuffer();
  try {
    final f = File('$dir/status.json');
    if (!f.existsSync()) {
      b.writeln('• ⚠️ النسخة الاحتياطية: ما فيه معلومات');
      return b.toString();
    }
    final s = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    final at = DateTime.tryParse('${s['at'] ?? ''}');
    final ok = s['ok'] == true;
    final age = at == null ? null : DateTime.now().toUtc().difference(at.toUtc());
    final stale = age == null || age > const Duration(hours: 26);
    b.writeln(ok && !stale
        ? '• ✅ النسخة الاحتياطية: ${_sizeText(_d(s['size']).toInt())} (${riyadhStamp(at!)})'
        : '• ❌ النسخة الاحتياطية: ${ok ? 'قديمة' : 'فشلت'}${at == null ? '' : ' (${riyadhStamp(at)})'}');
    final tg = '${s['telegram'] ?? 'off'}';
    b.writeln(switch (tg) {
      'ok' => '• ✅ نسخة تيليجرام المشفّرة: ${_sizeText(_d(s['telegramSize']).toInt())}',
      'off' => '• ⚪ نسخة تيليجرام: غير مفعّلة',
      _ => '• ❌ نسخة تيليجرام: فشلت',
    });
    final free = _d(s['diskFreeKB']) * 1024;
    final total = _d(s['diskTotalKB']) * 1024;
    if (total > 0) {
      final pct = (free / total * 100).round();
      b.writeln('${pct < 10 ? '• ⚠️' : '•'} المساحة الباقية: ${_sizeText(free.toInt())} ($pct%)');
    }
  } catch (_) {
    b.writeln('• ⚠️ النسخة الاحتياطية: ما قدرت أقرأ الحالة');
  }
  return b.toString();
}

/// يرسل التنبيهات ويجدول التقرير اليومي
class OpsNotifier {
  final Pool<void> pool;
  final OpsConfig cfg;
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 15);

  OpsNotifier(this.pool, this.cfg);

  int _lastEventId = 0;
  Timer? _poll;
  Timer? _daily;
  final Map<String, DateTime> _recent = {};

  bool get enabled => cfg.enabled;

  Future<void> start() async {
    if (!enabled) return;
    final r = await pool.execute('SELECT coalesce(max(id), 0) FROM events');
    _lastEventId = r.first[0] as int;
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => _pollEvents());
    _scheduleDaily();
    unawaited(announceServer(true));
  }

  void stop() {
    _poll?.cancel();
    _daily?.cancel();
  }

  /// رسالة نصية. ما ترمي خطأ أبداً (التنبيه ما يوقف السيرفر)
  Future<bool> send(String chat, String text) async {
    if (!enabled || chat.isEmpty) return false;
    try {
      final req = await _http.postUrl(
          Uri.parse('https://api.telegram.org/bot${cfg.botToken}/sendMessage'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'chat_id': chat,
        'text': text.length > 4000 ? '${text.substring(0, 3990)}…' : text,
        'disable_web_page_preview': true,
      }));
      final res = await req.close().timeout(const Duration(seconds: 20));
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (e) {
      // الخطأ ممكن يحتوي الرابط، والرابط فيه مفتاح البوت: ما يطلع في السجلات
      stderr.writeln('تيليجرام: ${'$e'.replaceAll(cfg.botToken, '***')}');
      return false;
    }
  }

  /// رسالة غنية (جداول وعناوين). لو تيليجرام رفضها نرسلها نص عادي
  Future<bool> sendRich(String chat, String markdown) async {
    if (!enabled || chat.isEmpty) return false;
    try {
      final req = await _http.postUrl(
          Uri.parse('https://api.telegram.org/bot${cfg.botToken}/sendRichMessage'));
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({
        'chat_id': chat,
        'rich_message': {'markdown': markdown, 'is_rtl': true},
      })));
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 200) return true;
      stderr.writeln('تيليجرام (غني): ${res.statusCode} ${body.length > 300 ? body.substring(0, 300) : body}');
    } catch (e) {
      stderr.writeln('تيليجرام (غني): ${'$e'.replaceAll(cfg.botToken, '***')}');
    }
    // البديل: نص عادي مقسّم
    final plain = plainFromRich(markdown);
    var ok = true;
    for (var i = 0; i < plain.length; i += 3900) {
      ok = await send(chat, plain.substring(i, i + 3900 > plain.length ? plain.length : i + 3900)) && ok;
    }
    return ok;
  }

  /// جدول حالة السيرفر لقناة الأمان: لما يشتغل ولما يتوقف
  Future<bool> announceServer(bool up) => sendRich(cfg.securityChat, serverStatusMarkdown(up, DateTime.now()));

  String chatFor(ReportKind k) => switch (k) {
        ReportKind.daily => cfg.reportsChat.isEmpty ? cfg.securityChat : cfg.reportsChat,
        ReportKind.weekly => cfg.weeklyChat,
        ReportKind.monthly => cfg.monthlyChat,
      };

  /// يبني تقرير الفترة ويرسله لقناته (كم رسالة لو طويل). يرجع true إذا انرسل
  Future<bool> sendPeriodReport(ReportPeriod p) async {
    final chat = chatFor(p.kind);
    if (chat.isEmpty) return false;
    try {
      final parts = await buildPeriodReport(pool, p, backupsDir: cfg.backupsDir);
      var ok = true;
      for (var i = 0; i < parts.length; i++) {
        if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 1500));
        ok = await sendRich(chat, parts[i]) && ok;
      }
      return ok;
    } catch (e) {
      stderr.writeln('التقرير: $e');
      await send(cfg.securityChat, '⚠️ ${p.title} ما انرسل: $e');
      return false;
    }
  }

  /// تنبيه أمان مع منع التكرار لنفس المفتاح خلال [every]
  void security(String text, {String? dedupeKey, Duration every = const Duration(hours: 1)}) {
    if (!enabled) return;
    if (dedupeKey != null && !_firstIn(dedupeKey, every)) return;
    unawaited(send(cfg.securityChat, '🛡️ $text\nالوقت: ${riyadhStamp(DateTime.now())}'));
  }

  /// أول مرة لهذا المفتاح خلال [every]؟ (يمنع إغراق القناة وقت الهجوم)
  bool _firstIn(String key, Duration every) {
    final now = DateTime.now();
    final last = _recent[key];
    if (last != null && now.difference(last) < every) return false;
    _recent[key] = now;
    _recent.removeWhere((_, t) => now.difference(t) > const Duration(days: 1));
    return true;
  }

  bool _polling = false;
  Future<void> _pollEvents() async {
    if (_polling) return;
    _polling = true;
    try {
      final r = await pool.execute(
        Sql.named('''
          SELECT e.id, e.at, e.actor, e.role, e.type, e.payload::text,
                 coalesce(m.doc->>'meterNumber', ''), coalesce(m.doc->>'clientName', '')
          FROM events e LEFT JOIN meters m ON m.id = e.meter_id
          WHERE e.id > @id ORDER BY e.id LIMIT 200
        '''),
        parameters: {'id': _lastEventId},
      );
      for (final row in r) {
        _lastEventId = row[0] as int;
        final type = row[4] as String;
        if (!securityEventTypes.contains(type)) continue;
        // المحاولات الفاشلة: تنبيه وحدة كل ساعة بس (والعدد في التقرير اليومي)
        if (type == 'recover_failed' && !_firstIn('recover_failed', const Duration(hours: 1))) {
          continue;
        }
        final text = securityText(
          type: type,
          actor: row[2] as String,
          role: row[3] as String,
          payload: jsonDecode(row[5] as String) as Map<String, dynamic>,
          meterNumber: row[6] as String,
          clientName: row[7] as String,
          atUtc: (row[1] as DateTime).toUtc(),
        );
        if (text != null) await send(cfg.securityChat, text);
      }
    } catch (e) {
      stderr.writeln('تنبيهات الأمان: $e');
    } finally {
      _polling = false;
    }
  }

  /// كل 10 دقايق: إذا عدت 12:05 وتقرير أمس ما انرسل، نرسله.
  /// كذا إعادة تشغيل السيرفر (أو توقفه وقت التقرير) ما تضيّع تقرير.
  void _scheduleDaily() {
    _daily = Timer.periodic(const Duration(minutes: 10), (_) => _dailyIfDue());
    unawaited(_dailyIfDue());
  }

  bool _dailyRunning = false;

  /// اليومي بعد 12:05 لتقرير أمس، والأسبوعي يوم السبت لأسبوع (سبت ← جمعة) اللي فات،
  /// والشهري أول الشهر للشهر اللي فات. وإذا السيرفر كان طافي وقتها، يرسله أول ما يشتغل.
  Future<void> _dailyIfDue() async {
    if (_dailyRunning) return;
    final now = riyadhNow();
    if (now.hour == 0 && now.minute < 5) return;
    final today = now.toIso8601String().substring(0, 10);
    _dailyRunning = true;
    try {
      await pool.execute(
          'CREATE TABLE IF NOT EXISTS ops_state (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      Future<String?> state(String k) async {
        final r = await pool.execute(Sql.named('SELECT value FROM ops_state WHERE key = @k'),
            parameters: {'k': k});
        return r.isEmpty ? null : r.first[0] as String;
      }

      Future<void> mark(String k, String v) => pool.execute(
            Sql.named('INSERT INTO ops_state (key, value) VALUES (@k, @v) '
                'ON CONFLICT (key) DO UPDATE SET value = excluded.value'),
            parameters: {'k': k, 'v': v},
          );

      final todayStart = riyadhDayStartUtc(now);
      if (await state('daily_report') != today) {
        if (await sendPeriodReport(ReportPeriod.day(todayStart.subtract(const Duration(days: 1))))) {
          await mark('daily_report', today);
        }
      }
      // بداية الأسبوع الحالي (السبت)، والتقرير للأسبوع اللي قبله
      final sinceSat = (now.weekday - DateTime.saturday + 7) % 7;
      final weekStart = todayStart.subtract(Duration(days: sinceSat));
      final weekKey = _riyadh(weekStart).toIso8601String().substring(0, 10);
      if (cfg.weeklyChat.isNotEmpty && await state('weekly_report') != weekKey) {
        if (await sendPeriodReport(ReportPeriod.week(weekStart.subtract(const Duration(days: 7))))) {
          await mark('weekly_report', weekKey);
        }
      }
      final monthKey = today.substring(0, 7);
      if (cfg.monthlyChat.isNotEmpty && await state('monthly_report') != monthKey) {
        final y = now.month == 1 ? now.year - 1 : now.year;
        final m = now.month == 1 ? 12 : now.month - 1;
        if (await sendPeriodReport(ReportPeriod.month(y, m))) {
          await mark('monthly_report', monthKey);
        }
      }
    } catch (e) {
      stderr.writeln('جدولة التقرير: $e');
    } finally {
      _dailyRunning = false;
    }
  }

  /// تقرير أمس (حسب توقيت الرياض). يرجع true إذا انرسل
  Future<bool> sendDailyReport() async {
    try {
      final today = riyadhNow();
      final start = riyadhDayStartUtc(today).subtract(const Duration(days: 1));
      final text = await buildDailyReport(pool, start, backupsDir: cfg.backupsDir);
      return await send(cfg.reportsChat.isEmpty ? cfg.securityChat : cfg.reportsChat, text);
    } catch (e) {
      stderr.writeln('التقرير اليومي: $e');
      await send(cfg.securityChat, '⚠️ التقرير اليومي ما انرسل: $e');
      return false;
    }
  }
}

/// | السيرفر | الحالة | الوقت |
String serverStatusMarkdown(bool up, DateTime at) => '### 🖥️ حالة السيرفر\n\n'
    '| السيرفر | الحالة | الوقت |\n|---|---|---|\n'
    '| سيرفر المشروع | ${up ? '🟢 شغّال' : '🔴 متوقف'} | ${riyadhStamp(at)} |';
