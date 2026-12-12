// التقارير اليومية والأسبوعية والشهرية لتيليجرام: كل شي يخص المشروع،
// بجداول (رسائل تيليجرام الغنية). كل تقرير له قناته.
part of 'ops.dart';

enum ReportKind { daily, weekly, monthly }

/// فترة التقرير بتوقيت UTC (البداية داخلة، النهاية لا)
class ReportPeriod {
  final ReportKind kind;
  final DateTime startUtc;
  final DateTime endUtc;
  const ReportPeriod(this.kind, this.startUtc, this.endUtc);

  /// يوم الرياض اللي يبدأ في [dayStartUtc]
  factory ReportPeriod.day(DateTime dayStartUtc) =>
      ReportPeriod(ReportKind.daily, dayStartUtc, dayStartUtc.add(const Duration(days: 1)));

  /// أسبوع (سبت ← جمعة) يبدأ في [weekStartUtc]
  factory ReportPeriod.week(DateTime weekStartUtc) =>
      ReportPeriod(ReportKind.weekly, weekStartUtc, weekStartUtc.add(const Duration(days: 7)));

  /// شهر [month] من سنة [year] بتوقيت الرياض
  factory ReportPeriod.month(int year, int month) => ReportPeriod(
        ReportKind.monthly,
        DateTime.utc(year, month, 1).subtract(const Duration(hours: 3)),
        DateTime.utc(year, month + 1, 1).subtract(const Duration(hours: 3)),
      );

  /// الفترة اللي قبلها (للمقارنة)
  ReportPeriod get previous {
    switch (kind) {
      case ReportKind.daily:
        return ReportPeriod.day(startUtc.subtract(const Duration(days: 1)));
      case ReportKind.weekly:
        return ReportPeriod.week(startUtc.subtract(const Duration(days: 7)));
      case ReportKind.monthly:
        final r = _riyadh(startUtc);
        return ReportPeriod.month(r.month == 1 ? r.year - 1 : r.year, r.month == 1 ? 12 : r.month - 1);
    }
  }

  /// شهر الفواتير اللي يخص الفترة (شهر آخر يوم فيها) مثل «ديسمبر 2026»
  String get billingMonth {
    final last = _riyadh(endUtc.subtract(const Duration(minutes: 1)));
    return '${kArabicMonthNames[last.month - 1]} ${last.year}';
  }

  String get title {
    switch (kind) {
      case ReportKind.daily:
        return '📅 التقرير اليومي — ${_dayText(startUtc)}';
      case ReportKind.weekly:
        return '🗓️ التقرير الأسبوعي — من ${_dayText(startUtc)} إلى '
            '${_dayText(endUtc.subtract(const Duration(days: 1)))}';
      case ReportKind.monthly:
        final r = _riyadh(startUtc);
        return '📆 التقرير الشهري — ${kArabicMonthNames[r.month - 1]} ${r.year}';
    }
  }

  String get previousLabel => switch (kind) {
        ReportKind.daily => 'أمس',
        ReportKind.weekly => 'الأسبوع اللي قبله',
        ReportKind.monthly => 'الشهر اللي قبله',
      };
}

DateTime _riyadh(DateTime utc) => utc.toUtc().add(const Duration(hours: 3));

/// «السبت 12-12-2026»
String _dayText(DateTime utc) {
  final s = riyadhStamp(utc);
  final i = s.indexOf(' الساعة');
  return i > 0 ? s.substring(0, i) : s;
}

String _clock(DateTime utc) {
  final s = riyadhStamp(utc);
  final i = s.indexOf(' الساعة ');
  return i > 0 ? s.substring(i + 8) : s;
}

/// داخل خانة الجدول: بدون | ولا أسطر
String _cell(Object? v) {
  final t = '${v ?? ''}'
      .replaceAll('|', '¦')
      .replaceAll(RegExp(r'[\r\n]+'), ' ')
      // نص من المستخدمين ما يصير رابط أو تنسيق في تيليجرام
      // (روابط [..](..) ووسوم <..> وكود `..`): نبدّل الرموز بشبيهاتها
      .replaceAll('[', '［').replaceAll(']', '］')
      .replaceAll('<', '‹').replaceAll('>', '›').replaceAll('`', 'ˋ')
      .trim();
  return t.isEmpty ? '-' : t;
}

String _num(num v) {
  if (v == v.roundToDouble()) {
    final s = v.toInt().abs().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
    return v < 0 ? '-$s' : s;
  }
  return v.toStringAsFixed(2);
}

String _who(String actor) => actor
    .replaceFirst('موظف: ', '')
    .replaceFirst('المسؤول: ', '')
    .replaceFirst('عميل: ', '');

const _reportKindLabels = {
  'outage': 'انقطاع الموية',
  'leak': 'تسريب',
  'meter': 'عطل في العداد',
  'bill': 'اعتراض على فاتورة',
  'other': 'أخرى',
  'password': 'نسيت كلمة المرور',
};

String _reportStatus(String s) => switch (s) {
      'new' => 'جديد',
      'seen' => 'انشاف',
      'in_progress' => 'قيد المتابعة',
      'resolved' => 'انحل',
      _ => s,
    };

/// جزء من التقرير: نص، أو جدول (ينقسم على كم رسالة لو طويل)
abstract class _Unit {}

class _Text extends _Unit {
  final String md;
  _Text(this.md);
}

class _Table extends _Unit {
  final String title;
  final List<String> header;
  final List<List<String>> rows;
  final bool collapsed;
  final String empty;
  _Table(this.title, this.header, this.rows, {this.collapsed = false, this.empty = 'ما فيه شي.'});
}

/// أرقام الفترة (للملخص والمقارنة)
class _Totals {
  int metersRead = 0, readingEdits = 0;
  int metersPaid = 0, cashCount = 0, walletCount = 0, cancelCount = 0;
  double cash = 0, fromWallet = 0, cancelAmount = 0;
  int depositsNew = 0, depositsConfirmed = 0, depositsRejected = 0;
  double depositsAmount = 0;
  int metersNew = 0, metersReplaced = 0, metersArchived = 0, metersRestored = 0, metersDeleted = 0;
  int expensesCount = 0;
  double expenses = 0;
  int reportsNew = 0, reportsResolved = 0;
  int failedLogins = 0, failedDevices = 0, sensitive = 0;
  int offlineOps = 0;

  double get paid => cash + fromWallet;
  double get inflow => cash + depositsAmount;
  double get net => inflow - expenses;
}

class _MeterActivity {
  double? reading;
  double? oldReading;
  String readingMonth = '';
  double bill = 0;
  double paid = 0;
  final Set<String> by = {};
  final List<String> status = [];
  void add(String s) {
    if (!status.contains(s)) status.add(s);
  }
}

class _Collector {
  int readings = 0, pays = 0;
  double amount = 0;
  final Set<String> meters = {};
}

/// يجمع أحداث الفترة
/// عمليات انسجلت في الجوال بدون نت ووصلت للسيرفر بعدين
class _OfflineBatch {
  int count = 0;
  DateTime? oldest;
  DateTime? arrived;
  Duration longest = Duration.zero;
}

Future<
    ({
      _Totals t,
      Map<String, _MeterActivity> meters,
      Map<String, _Collector> collectors,
      List<List<Object?>> events,
      Map<String, _OfflineBatch> offline,
    })> _collect(Session db, ReportPeriod p) async {
  final range = {'s': p.startUtc.toIso8601String(), 'e': p.endUtc.toIso8601String()};
  final r = await db.execute(
    Sql.named('SELECT id, at, actor, role, type, coalesce(meter_id, \'\'), payload::text FROM events '
        'WHERE at >= @s::timestamptz AND at < @e::timestamptz ORDER BY id'),
    parameters: range,
  );
  final t = _Totals();
  final meters = <String, _MeterActivity>{};
  final collectors = <String, _Collector>{};
  final events = <List<Object?>>[];
  final paidMeters = <String>{}, readMeters = <String>{};
  _MeterActivity m(String id) => meters.putIfAbsent(id, _MeterActivity.new);
  _Collector col(String actor) => collectors.putIfAbsent(_who(actor), _Collector.new);

  for (final row in r) {
    final at = (row[1] as DateTime).toUtc();
    final actor = row[2] as String;
    final role = row[3] as String;
    final type = row[4] as String;
    final meterId = row[5] as String;
    final p0 = jsonDecode(row[6] as String);
    final pl = p0 is Map ? Map<String, dynamic>.from(p0) : <String, dynamic>{};
    events.add([at, actor, role, type, meterId, pl]);
    final staffLike = role == 'staff' || role == 'admin' || role == 'owner';
    switch (type) {
      case 'record_reading':
        final a = m(meterId);
        a.reading = _d(pl['reading']);
        a.readingMonth = '${pl['month'] ?? ''}';
        a.bill = _d(pl['amount']);
        if (pl['oldReading'] != null) {
          a.oldReading = _d(pl['oldReading']);
          t.readingEdits++;
          a.add('✏️ تعديل قراءة');
        } else {
          a.add('📖 قراءة');
        }
        a.by.add(_who(actor));
        readMeters.add(meterId);
        if (staffLike) {
          final c = col(actor);
          c.readings++;
          c.meters.add(meterId);
        }
      case 'pay':
        final amount = _d(pl['amount']);
        final wallet = pl['fromWallet'] == true;
        if (wallet) {
          t.walletCount++;
          t.fromWallet += amount;
        } else {
          t.cashCount++;
          t.cash += amount;
        }
        final a = m(meterId);
        a.paid += amount;
        a.add(wallet ? '👛 سداد من المحفظة' : '💰 سداد');
        if (!wallet) a.by.add(_who(actor));
        paidMeters.add(meterId);
        if (staffLike && !wallet) {
          final c = col(actor);
          c.pays++;
          c.amount += amount;
          c.meters.add(meterId);
        }
      case 'cancel_month_payments':
        t.cancelCount++;
        t.cancelAmount += _d(pl['amount']);
        m(meterId).add('↩️ إلغاء سداد');
      case 'submit_deposit':
        t.depositsNew++;
      case 'confirm_deposit':
        t.depositsConfirmed++;
        t.depositsAmount += _d(pl['amount']);
        m(meterId).add('💳 شحن');
      case 'reject_deposit':
        t.depositsRejected++;
      case 'create_meter':
        t.metersNew++;
        m(meterId).add('🆕 جديد');
      case 'replace_meter':
        t.metersReplaced++;
        m(meterId).add('🔄 تبديل');
      case 'archive_meter':
        t.metersArchived++;
        m(meterId).add('📦 أرشفة');
      case 'restore_meter':
        t.metersRestored++;
        m(meterId).add('♻️ استرجاع');
      case 'delete_meter':
        t.metersDeleted++;
      case 'patch_meter':
        m(meterId).add('📝 تعديل بيانات');
      case 'save_expense':
        if (pl['edit'] != true) {
          t.expensesCount++;
          t.expenses += _d(pl['amount']);
        } else {
          t.expenses += _d(pl['amount']) - _d(pl['oldAmount']);
        }
      case 'delete_expense':
        t.expensesCount--;
        t.expenses -= _d(pl['amount']);
      case 'create_report':
        t.reportsNew++;
        m(meterId).add('📝 بلاغ');
      case 'update_report':
        if (pl['status'] == 'resolved') t.reportsResolved++;
    }
    if (securityEventTypes.contains(type) && (type != 'record_reading' || pl['oldReading'] != null)) {
      t.sensitive++;
    }
  }
  meters.remove('');
  t.metersRead = readMeters.length;
  t.metersPaid = paidMeters.length;
  if (t.expensesCount < 0) t.expensesCount = 0;
  final f = await db.execute(
    Sql.named('SELECT count(*), count(DISTINCT nullif(device_id, \'\')) FROM login_failures '
        'WHERE at >= @s::timestamptz AND at < @e::timestamptz'),
    parameters: range,
  );
  t.failedLogins = f.first[0] as int;
  t.failedDevices = f.first[1] as int;

  // رقم العملية فيه وقت تسجيلها في الجوال (op-<ميكروثانية>-...): لو وصلت بعده بأكثر
  // من 10 دقايق، فهي انسجلت بدون نت
  final offline = <String, _OfflineBatch>{};
  final ops = await db.execute(
    Sql.named("SELECT actor, op_id, at FROM processed_ops WHERE op_id LIKE 'op-%' "
        'AND at >= @s::timestamptz AND at < @e::timestamptz'),
    parameters: range,
  );
  for (final o in ops) {
    final micros = int.tryParse('${o[1]}'.split('-').elementAtOrNull(1) ?? '');
    if (micros == null) continue;
    final made = DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true);
    final arrived = (o[2] as DateTime).toUtc();
    final delay = arrived.difference(made);
    if (delay < const Duration(minutes: 10) || delay > const Duration(days: 60)) continue;
    final bt = offline.putIfAbsent(_who('${o[0]}'), _OfflineBatch.new);
    bt.count++;
    t.offlineOps++;
    if (bt.oldest == null || made.isBefore(bt.oldest!)) bt.oldest = made;
    if (bt.arrived == null || arrived.isAfter(bt.arrived!)) bt.arrived = arrived;
    if (delay > bt.longest) bt.longest = delay;
  }
  return (t: t, meters: meters, collectors: collectors, events: events, offline: offline);
}

String _change(num now, num before) {
  if (now == before) return '=';
  if (before == 0) return '↑ جديد';
  final pct = ((now - before) / before.abs() * 100).round();
  return pct > 0 ? '↑ $pct%' : '↓ ${pct.abs()}%';
}

/// يبني التقرير ويرجعه رسائل جاهزة (كل رسالة ضمن حدود تيليجرام)
Future<List<String>> buildPeriodReport(Session db, ReportPeriod p, {String backupsDir = '/backups'}) async {
  final now = await _collect(db, p);
  final before = await _collect(db, p.previous);
  final t = now.t, b = before.t;

  // العدادات والإعدادات الحالية
  final meterRows = await db.execute('SELECT id, doc::text FROM meters');
  final all = <String, MeterRecord>{};
  for (final r in meterRows) {
    try {
      all[r[0] as String] = MeterRecord.fromJson(jsonDecode(r[1] as String) as Map<String, dynamic>);
    } catch (_) {}
  }
  final active = [for (final m in all.values) if (!m.isArchived) m];
  DawadiyaStore? store;
  try {
    final s = await db.execute('SELECT doc::text FROM store_settings WHERE id = 1');
    if (s.isNotEmpty) {
      store = DawadiyaStore.fromJson(jsonDecode(s.first[0] as String) as Map<String, dynamic>);
    }
  } catch (_) {}

  final units = <_Unit>[_Text('# ${p.title}')];

  // ١) الملخص
  final cmp = p.kind != ReportKind.daily;
  List<String> row(String label, num count, [double? amount, num? prevCount, double? prevAmount]) => [
        label,
        _num(count),
        amount == null ? '-' : money(amount),
        if (cmp) amount != null ? money(prevAmount ?? 0) : _num(prevCount ?? 0),
        if (cmp) amount != null ? _change(amount, prevAmount ?? 0) : _change(count, prevCount ?? 0),
      ];
  final pending = await db.execute(
      "SELECT count(*), coalesce(sum((doc->>'amount')::numeric), 0) FROM deposits WHERE status = 'pending'");
  final openReports = await db.execute("SELECT count(*) FROM reports WHERE status <> 'resolved'");
  final totalArrears = active.fold<double>(0, (s, m) => s + m.totalUnpaidAmount);
  final arrearsCount = active.where((m) => m.totalUnpaidAmount > 0.009).length;
  final notRead = [
    for (final m in active)
      if (!m.monthCurrentReadings.containsKey(p.billingMonth)) m
  ];
  units.add(_Table(
    '📋 الملخص',
    ['البند', 'العدد', 'المبلغ', if (cmp) p.previousLabel, if (cmp) 'التغيّر'],
    [
      row('📖 عدادات انقرت', t.metersRead, null, b.metersRead),
      row('✏️ قراءات انعدلت', t.readingEdits, null, b.readingEdits),
      row('💰 عدادات سدّدت', t.metersPaid, t.paid, b.metersPaid, b.paid),
      row('💵 سداد نقد وتحويل', t.cashCount, t.cash, b.cashCount, b.cash),
      row('👛 سداد من المحافظ', t.walletCount, t.fromWallet, b.walletCount, b.fromWallet),
      row('↩️ إلغاء سداد', t.cancelCount, t.cancelAmount, b.cancelCount, b.cancelAmount),
      row('🆕 طلبات شحن جديدة', t.depositsNew, null, b.depositsNew),
      row('✅ شحن معتمد', t.depositsConfirmed, t.depositsAmount, b.depositsConfirmed, b.depositsAmount),
      row('❌ شحن مرفوض', t.depositsRejected, null, b.depositsRejected),
      row('🆕 عدادات جديدة', t.metersNew, null, b.metersNew),
      row('🔄 عدادات تبدّلت', t.metersReplaced, null, b.metersReplaced),
      row('📦 عدادات انأرشفت', t.metersArchived, null, b.metersArchived),
      row('♻️ عدادات استُرجعت', t.metersRestored, null, b.metersRestored),
      row('🗑️ عدادات انحذفت', t.metersDeleted, null, b.metersDeleted),
      row('🔧 مصروفات صيانة', t.expensesCount, t.expenses, b.expensesCount, b.expenses),
      row('🏦 الداخل (نقد + شحن)', t.cashCount + t.depositsConfirmed, t.inflow,
          b.cashCount + b.depositsConfirmed, b.inflow),
      row('📊 الصافي بعد الصيانة', 0, t.net, 0, b.net),
      row('📝 بلاغات جديدة', t.reportsNew, null, b.reportsNew),
      row('✔️ بلاغات انحلت', t.reportsResolved, null, b.reportsResolved),
      row('🔐 دخول فاشل', t.failedLogins, null, b.failedLogins),
      row('🛡️ عمليات حساسة', t.sensitive, null, b.sensitive),
      row('📶 عمليات وصلت متأخرة (بدون نت)', t.offlineOps, null, b.offlineOps),
    ],
  ));
  // نسبة التحصيل لشهر الفواتير: المسدّد من المطلوب
  var billed = 0.0, collected = 0.0;
  for (final m in active) {
    billed += m.amountForMonth(p.billingMonth);
    collected += m.paidForMonth(p.billingMonth);
  }
  final rate = billed > 0 ? (collected / billed * 100).clamp(0, 100).round() : 0;
  units.add(_Table('📌 الوضع الحين', ['البند', 'العدد', 'المبلغ'], [
    ['📈 نسبة تحصيل ${p.billingMonth}', '$rate%', '${money(collected)} من ${money(billed)}'],
    ['🚰 العدادات المشغّلة', _num(active.length), '-'],
    ['📦 في الأرشيف', _num(all.length - active.length), '-'],
    ['📖 ما انقرت لـ ${p.billingMonth}', _num(notRead.length), '-'],
    ['⏳ عليهم متأخرات', _num(arrearsCount), money(totalArrears)],
    ['💳 شحن ينتظر الاعتماد', _num(pending.first[0] as int), money(_d(pending.first[1]))],
    ['📝 بلاغات مفتوحة', _num(openReports.first[0] as int), '-'],
  ]));

  // ٢) العدادات اللي صار عليها شي في الفترة (كل عداد بتفاصيله)
  final touched = now.meters.entries.where((e) => all.containsKey(e.key)).toList()
    ..sort((a, c) {
      final ma = all[a.key]!, mc = all[c.key]!;
      final z = '${ma.zoneName} ${ma.squareName}'.compareTo('${mc.zoneName} ${mc.squareName}');
      return z != 0 ? z : ma.meterNumber.compareTo(mc.meterNumber);
    });
  units.add(_Table(
    '🚰 العدادات في هذي الفترة (${touched.length})',
    ['العداد', 'العميل', 'المنطقة', 'المربع', 'القراءة', 'الفاتورة', 'المسدّد', 'الباقي', 'بواسطة', 'وش صار'],
    [
      for (final e in touched)
        () {
          final m = all[e.key]!;
          final a = e.value;
          return [
            _cell(m.meterNumber),
            _cell(m.clientName),
            _cell(m.zoneName),
            _cell(m.squareName),
            a.reading == null
                ? '-'
                : a.oldReading == null
                    ? _num(a.reading!)
                    : '${_num(a.reading!)} (كانت ${_num(a.oldReading!)})',
            a.bill > 0 ? money(a.bill) : '-',
            a.paid > 0 ? money(a.paid) : '-',
            m.totalUnpaidAmount > 0.009 ? money(m.totalUnpaidAmount) : '✅ 0',
            _cell(a.by.join('، ')),
            _cell(a.status.join(' ')),
          ];
        }(),
    ],
    empty: 'ما صار شي على العدادات في هذي الفترة.',
  ));

  // ٣) المحصّلين
  final cols = now.collectors.entries.toList()..sort((a, c) => c.value.amount.compareTo(a.value.amount));
  final staffNames = {for (final s in store?.staffAccounts ?? const []) s.name};
  for (final n in staffNames) {
    if (!now.collectors.containsKey(n)) cols.add(MapEntry(n, _Collector()));
  }
  units.add(_Table(
    '👷 المحصّلين والإدارة',
    ['الاسم', 'القراءات', 'السدادات', 'المحصّل', 'عدد العدادات'],
    [
      for (final c in cols)
        [_cell(c.key), _num(c.value.readings), _num(c.value.pays), money(c.value.amount), _num(c.value.meters.length)]
    ],
  ));

  // العُهد: مبالغ استلمها المحصّلين من العملاء ولسا ما سلّموها للإدارة
  try {
    final held = await db.execute('''
      SELECT collector_name, count(*), sum(halalas)::bigint, min(at) FROM cash_custody
      WHERE status = 'held' GROUP BY collector_name ORDER BY min(at)
    ''');
    final nowUtc = DateTime.now().toUtc();
    units.add(_Table(
      '💵 مبالغ عند المحصّلين (ما انسلّمت للإدارة)',
      ['المحصّل', 'العمليات', 'المبلغ', 'أقدمها من'],
      [
        for (final r in held)
          () {
            final days = nowUtc.difference((r[3] as DateTime).toUtc()).inDays;
            return [
              _cell(r[0]),
              _num((r[1] as num).toInt()),
              money(double.parse(halalasToRiyalsText((r[2] as num).toInt()))),
              days >= 3 ? '⚠️ $days يوم' : days == 0 ? 'اليوم' : '$days يوم',
            ];
          }()
      ],
      empty: 'ما فيه مبالغ معلّقة، كل شي انسلّم ✅',
    ));
  } catch (_) {}

  // المحصّلين اللي اشتغلوا بدون نت ورفعوا بعدين
  final off = now.offline.entries.toList()..sort((a, c) => c.value.count.compareTo(a.value.count));
  String ago(Duration d) => d.inDays >= 1
      ? '${d.inDays} يوم'
      : d.inHours >= 1
          ? '${d.inHours} ساعة'
          : '${d.inMinutes} دقيقة';
  units.add(_Table(
    '📶 عمليات انسجلت بدون نت ووصلت بعدين',
    ['الاسم', 'العمليات', 'أقدمها انسجل', 'وصلت', 'أطول تأخير'],
    [
      for (final e in off)
        [
          _cell(e.key),
          _num(e.value.count),
          '${_dayText(e.value.oldest!)} ${_clock(e.value.oldest!)}',
          '${_dayText(e.value.arrived!)} ${_clock(e.value.arrived!)}',
          ago(e.value.longest),
        ]
    ],
    empty: 'كل العمليات وصلت أول بأول ✅',
  ));

  // ٤) المناطق والمربعات
  final zones = <String, ({String zone, String square, List<MeterRecord> ms})>{};
  for (final m in active) {
    final k = '${m.zoneName}|${m.squareName}';
    zones.putIfAbsent(k, () => (zone: m.zoneName, square: m.squareName, ms: <MeterRecord>[])).ms.add(m);
  }
  final zoneKeys = zones.keys.toList()..sort();
  units.add(_Table(
    '📍 المناطق والمربعات',
    ['المنطقة', 'المربع', 'العدادات', 'انقرت', 'ما انقرت', 'سدّدت', 'المحصّل', 'المتأخرات'],
    [
      for (final k in zoneKeys)
        () {
          final z = zones[k]!;
          var read = 0, paid = 0;
          var amount = 0.0, arrears = 0.0;
          for (final m in z.ms) {
            final a = now.meters[m.id];
            if (a != null && a.reading != null) read++;
            if (a != null && a.paid > 0) {
              paid++;
              amount += a.paid;
            }
            arrears += m.totalUnpaidAmount;
          }
          final missing = z.ms.where((m) => !m.monthCurrentReadings.containsKey(p.billingMonth)).length;
          return [
            _cell(z.zone),
            _cell(z.square),
            _num(z.ms.length),
            _num(read),
            _num(missing),
            _num(paid),
            money(amount),
            money(arrears),
          ];
        }(),
    ],
  ));

  // ٥) ما انقرت لشهر الفواتير
  notRead.sort((a, c) => '${a.zoneName} ${a.squareName} ${a.meterNumber}'
      .compareTo('${c.zoneName} ${c.squareName} ${c.meterNumber}'));
  units.add(_Table(
    '📖 عدادات ما انقرت لـ ${p.billingMonth} (${notRead.length})',
    ['العداد', 'العميل', 'المنطقة', 'المربع', 'المحصّل', 'آخر قراءة'],
    [
      for (final m in notRead)
        [
          _cell(m.meterNumber),
          _cell(m.clientName),
          _cell(m.zoneName),
          _cell(m.squareName),
          _cell(m.collectorName),
          _num(m.currentReading),
        ]
    ],
    collapsed: true,
    empty: 'كل العدادات انقرت ✅',
  ));

  // ٦) المتأخرات
  final late = [for (final m in active) if (m.totalUnpaidAmount > 0.009) m]
    ..sort((a, c) => c.totalUnpaidAmount.compareTo(a.totalUnpaidAmount));
  units.add(_Table(
    '⏳ المتأخرات (${late.length} عداد — ${money(totalArrears)})',
    ['العداد', 'العميل', 'المنطقة', 'المربع', 'الجوال', 'الشهور', 'المبلغ'],
    [
      for (final m in late)
        [
          _cell(m.meterNumber),
          _cell(m.clientName),
          _cell(m.zoneName),
          _cell(m.squareName),
          _cell(m.phone),
          _num(m.unpaidMonths.length),
          money(m.totalUnpaidAmount),
        ]
    ],
    collapsed: true,
    empty: 'ما فيه متأخرات ✅',
  ));

  String meterText(String id) {
    final m = all[id];
    return m == null ? '-' : '${m.meterNumber} — ${m.clientName}';
  }

  // ٧) الشحن والمحافظ
  final deps = [
    for (final e in now.events)
      if (const {'submit_deposit', 'confirm_deposit', 'reject_deposit'}.contains(e[3])) e
  ];
  units.add(_Table(
    '💳 الشحن والمحافظ',
    ['العداد والعميل', 'العملية', 'المبلغ', 'بواسطة', 'الوقت'],
    [
      for (final e in deps)
        [
          _cell(meterText(e[4] as String)),
          switch (e[3]) {
            'submit_deposit' => '🆕 طلب (${_cell((e[5] as Map)['channel'])})',
            'confirm_deposit' => '✅ اعتماد',
            _ => '❌ رفض',
          },
          (e[5] as Map)['amount'] == null ? '-' : money(_d((e[5] as Map)['amount'])),
          _cell(_who(e[1] as String)),
          '${_dayText(e[0] as DateTime)} ${_clock(e[0] as DateTime)}',
        ]
    ],
    collapsed: deps.length > 15,
  ));

  // ٨) الصيانة: العمليات في الفترة، ومصروفات شهر الفواتير كاملة
  final exp = [
    for (final e in now.events)
      if (const {'save_expense', 'delete_expense', 'upload_expense_image'}.contains(e[3])) e
  ];
  units.add(_Table(
    '🔧 عمليات الصيانة في هذي الفترة',
    ['البند', 'العملية', 'المبلغ', 'الشهر', 'بواسطة', 'الوقت'],
    [
      for (final e in exp)
        () {
          final pl = e[5] as Map;
          return [
            _cell(pl['itemName'] ?? (e[3] == 'upload_expense_image' ? 'صورة فاتورة' : '')),
            switch (e[3]) {
              'save_expense' => pl['edit'] == true ? '✏️ تعديل' : '🆕 جديد',
              'delete_expense' => '🗑️ حذف',
              _ => '🖼️ صورة',
            },
            pl['amount'] == null
                ? '-'
                : pl['oldAmount'] != null
                    ? '${money(_d(pl['amount']))} (كان ${money(_d(pl['oldAmount']))})'
                    : money(_d(pl['amount'])),
            _cell(pl['monthKey']),
            _cell(_who(e[1] as String)),
            '${_dayText(e[0] as DateTime)} ${_clock(e[0] as DateTime)}',
          ];
        }(),
    ],
  ));
  final monthExp = [
    for (final e in store?.maintenanceExpenses ?? const <MaintenanceExpense>[])
      if (e.monthKey == p.billingMonth) e
  ];
  units.add(_Table(
    '🧾 مصروفات صيانة ${p.billingMonth} (${money(monthExp.fold<double>(0, (s, e) => s + e.amount))})',
    ['البند', 'المبلغ', 'نفّذها', 'ملاحظات', 'صور'],
    [
      for (final e in monthExp)
        [
          _cell(e.itemName),
          money(e.amount),
          _cell(e.performedBy),
          _cell(e.notes.length > 60 ? '${e.notes.substring(0, 60)}…' : e.notes),
          _num(e.replacedPartsImages.length + e.maintenanceInvoiceImages.length),
        ]
    ],
    collapsed: monthExp.length > 15,
  ));

  // ٩) البلاغات
  final reps = [
    for (final e in now.events)
      if (e[3] == 'create_report' || e[3] == 'update_report') e
  ];
  units.add(_Table(
    '📝 البلاغات',
    ['العداد والعميل', 'العملية', 'النوع / الحالة', 'بواسطة', 'الوقت'],
    [
      for (final e in reps)
        [
          _cell(meterText(e[4] as String)),
          e[3] == 'create_report' ? '🆕 بلاغ جديد' : '🔁 تحديث',
          e[3] == 'create_report'
              ? _cell(_reportKindLabels[(e[5] as Map)['kind']] ?? (e[5] as Map)['kind'])
              : _cell(_reportStatus('${(e[5] as Map)['status']}')),
          _cell(_who(e[1] as String)),
          '${_dayText(e[0] as DateTime)} ${_clock(e[0] as DateTime)}',
        ]
    ],
  ));

  // ١٠) الأمان والعمليات الحساسة
  final sens = <List<String>>[];
  for (final e in now.events) {
    final type = e[3] as String;
    if (!securityEventTypes.contains(type)) continue;
    final pl = Map<String, dynamic>.from(e[5] as Map);
    final m = all[e[4] as String];
    final text = securityText(
      type: type,
      actor: e[1] as String,
      role: e[2] as String,
      payload: pl,
      meterNumber: m?.meterNumber ?? '',
      clientName: m?.clientName ?? '',
      atUtc: e[0] as DateTime,
    );
    if (text == null) continue;
    final first = text.split('\n').first.replaceFirst('🛡️ ', '');
    final detail = text
        .split('\n')
        .skip(1)
        .where((l) => !l.startsWith('بواسطة:') && !l.startsWith('الوقت:'))
        .join(' • ');
    sens.add([
      _cell(first),
      _cell(detail),
      _cell(_who(e[1] as String)),
      '${_dayText(e[0] as DateTime)} ${_clock(e[0] as DateTime)}',
    ]);
  }
  units.add(_Text('**🔐 محاولات الدخول الفاشلة:** ${_num(t.failedLogins)} (من ${_num(t.failedDevices)} جهاز)'));
  units.add(_Table('🛡️ العمليات الحساسة (${sens.length})', ['العملية', 'التفاصيل', 'بواسطة', 'الوقت'], sens,
      collapsed: sens.length > 10, empty: 'ما فيه عمليات حساسة ✅'));

  // ١١) السيرفر
  final dbSize = await db.execute('SELECT pg_database_size(current_database())');
  final version = await db.execute(
      "SELECT version_name FROM app_releases WHERE status = 'published' ORDER BY version_code DESC LIMIT 1");
  final backup = _backupLines(backupsDir)
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .map((l) => l.replaceFirst(RegExp(r'^•\s*'), ''))
      .toList();
  units.add(_Table('🖥️ السيرفر', ['البند', 'الحالة'], [
    ['العدادات', '${_num(active.length)} مشغّل من ${_num(all.length)}'],
    ['حجم القاعدة', _sizeText(dbSize.first[0] as int)],
    ['نسخة التطبيق', version.isEmpty ? '-' : '${version.first[0]}'],
    for (final l in backup)
      () {
        final i = l.indexOf(':');
        return i > 0 ? [_cell(l.substring(0, i)), _cell(l.substring(i + 1))] : [_cell(l), '-'];
      }(),
  ]));

  return _pack(units, p.title);
}

/// يوزّع الأجزاء على رسائل: كل رسالة ضمن 30 ألف حرف و450 سطر (حد تيليجرام 32768 و500)
List<String> _pack(List<_Unit> units, String title, {int maxChars = 30000, int maxBlocks = 440}) {
  final out = <String>[];
  var buf = StringBuffer();
  var blocks = 0;

  void flush() {
    final s = buf.toString().trim();
    if (s.isNotEmpty) out.add(s);
    buf = StringBuffer();
    blocks = 0;
  }

  void put(String md, int nBlocks) {
    if (buf.isNotEmpty && (buf.length + md.length > maxChars || blocks + nBlocks > maxBlocks)) {
      flush();
      buf.writeln('**$title (تابع)**');
      buf.writeln();
      blocks = 1;
    }
    buf.writeln(md);
    buf.writeln();
    blocks += nBlocks;
  }

  String head(List<String> h) => '| ${h.join(' | ')} |\n|${List.filled(h.length, '---').join('|')}|';

  for (final u in units) {
    if (u is _Text) {
      put(u.md, 1);
      continue;
    }
    final tb = u as _Table;
    if (tb.rows.isEmpty) {
      put('**${tb.title}**\n\n${tb.empty}', 2);
      continue;
    }
    // نقسم الجدول على قطع، كل قطعة جدول كامل بعنوانه
    const perPart = 120;
    final parts = (tb.rows.length / perPart).ceil();
    for (var i = 0; i < parts; i++) {
      final rows = tb.rows.skip(i * perPart).take(perPart).toList();
      final name = parts > 1 ? '${tb.title} — جزء ${i + 1} من $parts' : tb.title;
      final body = StringBuffer(head(tb.header));
      for (final r in rows) {
        body.write('\n| ${r.join(' | ')} |');
      }
      final md = tb.collapsed
          ? '<details><summary>**$name**</summary>\n\n$body\n\n</details>'
          : '### $name\n\n$body';
      // لو القطعة لحالها أكبر من رسالة: نصغّرها (نادر جداً)
      if (md.length > maxChars) {
        var text = md;
        while (text.length > maxChars) {
          final cut = text.lastIndexOf('\n', maxChars - 50);
          put(text.substring(0, cut), rows.length + 2);
          text = '${head(tb.header)}${text.substring(cut)}';
        }
        put(text, rows.length + 2);
      } else {
        put(md, rows.length + 3);
      }
    }
  }
  flush();
  return out;
}

/// نسخة نصية عادية لو الرسائل الغنية ما اشتغلت (جوالات قديمة أو خطأ)
String plainFromRich(String md) {
  final out = <String>[];
  for (var line in md.split('\n')) {
    line = line
        .replaceAll(RegExp(r'</?details[^>]*>'), '')
        .replaceAll('<summary>', '')
        .replaceAll('</summary>', '')
        .replaceAll('**', '')
        .replaceFirst(RegExp(r'^#+\s*'), '');
    if (RegExp(r'^\|[-| :]+\|$').hasMatch(line.trim())) continue;
    if (line.trim().startsWith('|')) {
      final cells = line.trim().substring(1, line.trim().length - 1).split('|').map((c) => c.trim());
      line = '• ${cells.join(' — ')}';
    }
    out.add(line);
  }
  return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}
