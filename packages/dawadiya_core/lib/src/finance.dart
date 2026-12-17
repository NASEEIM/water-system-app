// المالية والتنبيهات والنسخ
part of '../dawadiya_core.dart';

/// ملخص مالي للمشروع: كم دخل، وكم كلفت الصيانة، وكم تبقى.
/// كل الحسابات بالهللة حتى لا تضيع ولا هللة.
/// يشمل كل العدادات (حتى المؤرشفة) لأن فلوسها دخلت الصندوق فعلاً.
class ProjectFinance {
  /// المحصّل من الفواتير والرصيد السابق
  final int collectedHalalas;

  /// أرصدة محافظ العملاء (مدفوع مقدماً ولم يُخصم بعد) — في نطاق «كل الشهور» فقط
  final int walletHalalas;

  /// مصروفات الصيانة
  final int expensesHalalas;

  /// إجمالي الفواتير
  final int billedHalalas;

  /// المتأخرات (لم تُحصّل بعد)
  final int arrearsHalalas;

  final int expenseCount;

  const ProjectFinance({
    required this.collectedHalalas,
    required this.walletHalalas,
    required this.expensesHalalas,
    required this.billedHalalas,
    required this.arrearsHalalas,
    required this.expenseCount,
  });

  /// كل ما دخل الصندوق
  int get cashInHalalas => collectedHalalas + walletHalalas;

  /// المتبقي بعد الصيانة (قد يكون سالباً إذا الصيانة أكثر من الدخل)
  int get remainingHalalas => cashInHalalas - expensesHalalas;

  /// month == null يعني كل الشهور
  static ProjectFinance compute(
    List<MeterRecord> meters,
    List<MaintenanceExpense> expenses, {
    String? month,
  }) {
    var collected = 0, wallet = 0, billed = 0, arrears = 0, exp = 0, count = 0;
    for (final m in meters) {
      if (month == null) {
        collected += riyalsToHalalas(m.totalPaidAmount) + riyalsToHalalas(m.openingPaid);
        wallet += riyalsToHalalas(m.walletBalance);
        billed += riyalsToHalalas(m.totalBilledAmount);
        arrears += riyalsToHalalas(m.totalUnpaidAmount);
      } else {
        collected += riyalsToHalalas(m.paidForMonth(month));
        billed += riyalsToHalalas(m.amountForMonth(month));
        arrears += riyalsToHalalas(m.remainingForMonth(month));
      }
    }
    for (final e in expenses) {
      if (month != null && e.monthKey != month) continue;
      exp += riyalsToHalalas(e.amount);
      count++;
    }
    return ProjectFinance(
      collectedHalalas: collected,
      walletHalalas: wallet,
      expensesHalalas: exp,
      billedHalalas: billed,
      arrearsHalalas: arrears,
      expenseCount: count,
    );
  }
}

/// ملخص الإيرادات لفترة: سنة (أو كل السنوات) + شهر (أو كل الشهور).
/// كل المبالغ بالهللة. الفلوس تشمل العدادات المؤرشفة (دخلت الصندوق)،
/// وأعداد العدادات (المشغّلة/المسددة/لم تدفع) للعدادات المشغّلة بس.
class RevenueSummary {
  final int activeMeters;
  final int archivedMeters;

  /// عدادات سددت كل فواتيرها في الفترة (فاتورة فيها مبلغ)
  final int paidMeters;

  /// عدادات عليها فاتورة وحدة أو أكثر باقي عليها مبلغ في الفترة (يشمل الجزئي)
  final int unpaidMeters;

  /// المحصّل من فواتير الفترة (ومن الرصيد السابق في «كل السنوات»)
  final int collectedHalalas;

  /// أرصدة المحافظ (مدفوع مقدماً) — في «كل السنوات» بس
  final int walletHalalas;

  /// مجموع فواتير الفترة
  final int billedHalalas;

  /// المتبقي على فواتير الفترة نفسها
  final int remainingHalalas;

  /// كل اللي ما تحصّل لين نهاية الفترة (الرصيد السابق + كل الشهور لين آخر شهر في الفترة)
  final int arrearsHalalas;

  final int expensesHalalas;
  final int expenseCount;

  const RevenueSummary({
    required this.activeMeters,
    required this.archivedMeters,
    required this.paidMeters,
    required this.unpaidMeters,
    required this.collectedHalalas,
    required this.walletHalalas,
    required this.billedHalalas,
    required this.remainingHalalas,
    required this.arrearsHalalas,
    required this.expensesHalalas,
    required this.expenseCount,
  });

  /// كل اللي دخل الصندوق في الفترة
  int get cashInHalalas => collectedHalalas + walletHalalas;

  /// الصافي بعد الصيانة (قد يكون سالباً)
  int get netHalalas => cashInHalalas - expensesHalalas;

  /// هل الشهر [label] (مثل «مارس 2026») داخل الفترة؟ null = الكل
  static bool inScope(String label, {int? year, String? monthName}) {
    if (year == null && monthName == null) return true;
    final parts = label.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) return false;
    final y = int.tryParse(parts.last);
    if (y == null) return false;
    final name = parts.sublist(0, parts.length - 1).join(' ');
    if (year != null && y != year) return false;
    if (monthName != null && name != monthName) return false;
    return true;
  }

  static int _h(num v) => riyalsToHalalas(v);

  /// اسم «من استلم» من سطر الدفعة: المحصّل باسمه، والمحفظة والتحويلات لحالها
  static String collectorOf(Map p) {
    final method = '${p['method'] ?? ''}';
    if (method == 'wallet' || _h((p['wd'] as num?) ?? 0) > 0) return 'المحفظة';
    if (method == 'تحويل' || method == 'transfer' || method == 'deposit') return 'تحويلات';
    final by = '${p['by'] ?? ''}'.trim();
    final i = by.indexOf(':');
    final name = (i >= 0 ? by.substring(i + 1) : by).trim();
    return name.isEmpty ? 'غير معروف' : name;
  }

  /// الدخل لكل محصّل في الفترة (نفس حساب «الدخل (المحصّل)»)، مع تفاصيل كل دفعة
  static Map<String, List<Map<String, dynamic>>> collectedByCollector(
    List<MeterRecord> meters, {
    int? year,
    String? monthName,
  }) {
    final allTime = year == null && monthName == null;
    final out = <String, List<Map<String, dynamic>>>{};
    void add(MeterRecord m, String month, Map p) {
      final amt = _h((p['amt'] as num?) ?? 0);
      if (amt <= 0) return;
      out.putIfAbsent(collectorOf(p), () => []).add({
        'client': m.clientName,
        'meter': m.meterNumber,
        'month': month,
        'halalas': amt,
        'date': '${p['date'] ?? ''}',
      });
    }

    for (final m in meters) {
      m.monthPayments.forEach((k, list) {
        if (!inScope(k, year: year, monthName: monthName)) return;
        for (final p in list) {
          add(m, k, p);
        }
      });
      if (allTime) {
        for (final p in m.openingPayments) {
          add(m, 'رصيد سابق', p);
        }
      }
    }
    return out;
  }

  static RevenueSummary compute(
    List<MeterRecord> meters,
    List<MaintenanceExpense> expenses, {
    int? year,
    String? monthName,
  }) {
    final allTime = year == null && monthName == null;
    bool scoped(String k) => inScope(k, year: year, monthName: monthName);

    // آخر شهر في الفترة (للمتأخرات التراكمية). null = بدون حد
    int? endRank;
    if (year != null) {
      endRank = monthSortRank('${monthName ?? kArabicMonthNames.last} $year');
    }
    bool upToEnd(String k) {
      if (endRank == null) return true;
      final r = monthSortRank(k);
      return r == null || r <= endRank;
    }

    var active = 0, archived = 0, paid = 0, unpaid = 0;
    var collected = 0, wallet = 0, billed = 0, remaining = 0, arrears = 0;

    for (final m in meters) {
      final billedKeys = {...m.billedMonths, ...m.customMonthAmounts.keys};
      final allKeys = {...billedKeys, ...m.paidMonths, ...m.monthPayments.keys};

      for (final k in allKeys) {
        if (scoped(k)) collected += _h(m.paidForMonth(k));
      }
      for (final k in billedKeys) {
        if (scoped(k)) {
          billed += _h(m.amountForMonth(k));
          remaining += _h(m.remainingForMonth(k));
        }
        if (upToEnd(k)) arrears += _h(m.remainingForMonth(k));
      }
      // الرصيد السابق قبل أي شهر، فيدخل في المتأخرات دايماً
      arrears += _h(m.openingRemaining);
      if (allTime) {
        collected += _h(m.openingPaid);
        wallet += _h(m.walletBalance);
        billed += _h(m.openingBalance);
        remaining += _h(m.openingRemaining);
      }

      if (m.isArchived) {
        archived++;
        continue;
      }
      active++;
      var hasUnpaid = allTime && _h(m.openingRemaining) > 0;
      var hasPaid = false;
      // شهر بدون مبلغ (مثل ديسمبر الافتراضي أو استهلاك صفر) ما ينحسب لا مسدد ولا متأخر
      for (final k in billedKeys) {
        if (!scoped(k) || _h(m.amountForMonth(k)) <= 0) continue;
        if (_h(m.remainingForMonth(k)) > 0) {
          hasUnpaid = true;
        } else {
          hasPaid = true;
        }
      }
      if (hasUnpaid) {
        unpaid++;
      } else if (hasPaid) {
        paid++;
      }
    }

    var exp = 0, count = 0;
    for (final e in expenses) {
      if (!scoped(e.monthKey)) continue;
      exp += _h(e.amount);
      count++;
    }

    return RevenueSummary(
      activeMeters: active,
      archivedMeters: archived,
      paidMeters: paid,
      unpaidMeters: unpaid,
      collectedHalalas: collected,
      walletHalalas: wallet,
      billedHalalas: billed,
      remainingHalalas: remaining,
      arrearsHalalas: arrears,
      expensesHalalas: exp,
      expenseCount: count,
    );
  }
}

/// تنبيه للعملاء (عطل، صيانة، إعلان) من المالك أو المسؤول
class Announcement {
  final String id;
  String kind; // outage | maintenance | info
  String title;
  String body;
  String audience; // all | zone | square
  String zone;
  String square;
  bool toStaff;
  String until; // ISO، فاضي = لين ينشال
  String startsAt; // ISO، فاضي = يطلع على طول (نشر مجدول)
  final String createdAt;
  String createdBy;
  String endedAt;
  String endedBy;

  Announcement({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    this.audience = 'all',
    this.zone = '',
    this.square = '',
    this.toStaff = false,
    this.until = '',
    this.startsAt = '',
    required this.createdAt,
    this.createdBy = '',
    this.endedAt = '',
    this.endedBy = '',
  });

  static const kinds = {'outage', 'maintenance', 'info'};
  static const kindLabels = {
    'outage': 'عطل',
    'maintenance': 'صيانة',
    'info': 'إعلان',
  };

  bool isActiveAt(DateTime now) {
    if (endedAt.isNotEmpty) return false;
    if (isScheduledAt(now)) return false;
    final u = DateTime.tryParse(until);
    return u == null || u.isAfter(now);
  }

  /// منشور بس وقته ما جا (يطلع للعملاء في [startsAt])
  bool isScheduledAt(DateTime now) {
    if (endedAt.isNotEmpty) return false;
    final s = DateTime.tryParse(startsAt);
    return s != null && s.isAfter(now);
  }

  /// هل يخص هذا العداد؟ (الكل، أو منطقته، أو مربعه)
  bool targetsMeter(MeterRecord m) {
    String n(String s) => s.trim().toLowerCase();
    switch (audience) {
      case 'zone':
        return n(m.zoneName) == n(zone);
      case 'square':
        return n(m.zoneName) == n(zone) && n(m.squareName) == n(square);
      default:
        return true;
    }
  }

  String get audienceLabel => switch (audience) {
        'zone' => 'منطقة $zone',
        'square' => 'مربع $square ($zone)',
        _ => 'كل العملاء',
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'body': body,
        'audience': audience,
        'zone': zone,
        'square': square,
        'toStaff': toStaff,
        'until': until,
        if (startsAt.isNotEmpty) 'startsAt': startsAt,
        'createdAt': createdAt,
        'createdBy': createdBy,
        'endedAt': endedAt,
        'endedBy': endedBy,
      };

  factory Announcement.fromJson(Map<String, dynamic> j) => Announcement(
        id: (j['id'] ?? '').toString(),
        kind: (j['kind'] ?? 'info').toString(),
        title: (j['title'] ?? '').toString(),
        body: (j['body'] ?? '').toString(),
        audience: (j['audience'] ?? 'all').toString(),
        zone: (j['zone'] ?? '').toString(),
        square: (j['square'] ?? '').toString(),
        toStaff: j['toStaff'] == true,
        until: (j['until'] ?? '').toString(),
        startsAt: (j['startsAt'] ?? '').toString(),
        createdAt: (j['createdAt'] ?? '').toString(),
        createdBy: (j['createdBy'] ?? '').toString(),
        endedAt: (j['endedAt'] ?? '').toString(),
        endedBy: (j['endedBy'] ?? '').toString(),
      );
}

/// نسخة من التطبيق جاهزة للتحديث
class AppReleaseInfo {
  final int versionCode;
  final String versionName;
  final String notes;
  final int size;
  final String sha256;
  final bool forced;
  final int minVersionCode;

  const AppReleaseInfo({
    required this.versionCode,
    required this.versionName,
    this.notes = '',
    this.size = 0,
    this.sha256 = '',
    this.forced = false,
    this.minVersionCode = 0,
  });

  factory AppReleaseInfo.fromJson(Map<String, dynamic> j) => AppReleaseInfo(
        versionCode: (j['versionCode'] as num?)?.toInt() ?? 0,
        versionName: (j['versionName'] ?? '').toString(),
        notes: (j['notes'] ?? '').toString(),
        size: (j['size'] as num?)?.toInt() ?? 0,
        sha256: (j['sha256'] ?? '').toString(),
        forced: j['forced'] == true,
        minVersionCode: (j['minVersionCode'] as num?)?.toInt() ?? 0,
      );

  /// فيه تحديث لهذي النسخة؟
  bool isNewerThan(int current) => versionCode > current;

  /// لازم يحدّث قبل ما يستخدم التطبيق
  bool mustUpdate(int current) => current < minVersionCode;
}
