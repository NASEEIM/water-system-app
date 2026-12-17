// سجل العداد
part of '../dawadiya_core.dart';

class MeterRecord {
  final String id;
  String clientName;
  String meterUsername;
  String meterNumber;
  String phone;
  String email;
  // البريد اللي تأكد العميل منه بالكود (الإيميلات تروح له بس). فاضي = غير مؤكد
  String emailVerified = '';
  // رمز التحقق (اختياري): بصمة الرمز في السيرفر بس، والتطبيق يعرف إذا مفعّل
  String pin = '';
  // إشعارات انضافت في هذي العملية (للجوال والبريد بعد الحفظ؛ ما تنحفظ)
  final List<Map<String, dynamic>> pendingOut = [];
  String password;
  double previousReading;
  double currentReading;
  double tariffPerUnit;
  List<String> billedMonths;
  Set<String> paidMonths;
  double lastPaidAmount;
  String lastPaidDate;
  String createdMonth;
  String createdAt;

  double walletBalance;
  String invoiceNote;
  Map<String, double> customMonthAmounts;
  Map<String, String> monthNotes;
  Map<String, double> monthPreviousReadings;
  Map<String, double> monthCurrentReadings;
  Map<String, List<Map<String, dynamic>>> monthPayments;
  Map<String, double> meterResetStartReadings;
  // استهلاك الجهاز القديم في شهر الاستبدال (من آخر قراءة له حتى فكّه)،
  // يُضاف لفاتورة ذلك الشهر حتى لا يضيع أي استهلاك.
  Map<String, double> meterCarryOverConsumption;
  // ملاحظات الاستبدال لكل شهر — إلزامية عند عدّاد قديم غير مقروء، تظهر للعميل
  // وفي الفاتورة، ولا تُمسح عند إدخال القراءات.
  Map<String, String> replacementNotes;
  // إشعارات داخل التطبيق للعميل (شحن المحفظة، الفواتير ...)
  List<Map<String, dynamic>> notifications;
  // خلفية بطاقة العميل: صورة من الجوال أو خلفية صنعانية جاهزة
  String avatarImagePath;
  String avatarPreset;
  // هل غيّر العميل كلمة المرور الافتراضية؟ (توصية التغيير تظهر حتى يغيّرها)
  bool passwordChanged;
  // تنبيه السداد لكل شهر: لا تظهر عبارة المطالبة في الفاتورة إلا إذا فعّلها
  // المحصّل أو المسؤول لذلك الشهر.
  Map<String, Map<String, dynamic>> monthAlerts;
  // الرصيد السابق: ديون العميل من قبل التطبيق — يُدخل مرة واحدة عند الإضافة
  double openingBalance;
  List<Map<String, dynamic>> openingPayments;
  // رسوم كل شهر داخل مبلغ فاتورته: {'sub': رسوم الاشتراك, 'other': رسوم أخرى}
  Map<String, Map<String, double>> monthFees;
  // المحصّل الذي سجّل قراءة كل شهر: {'name':..., 'phone':...}
  Map<String, Map<String, String>> monthCollectors;
  // سعر الوحدة الذي صدرت به فاتورة كل شهر (لا يتغير بتغيير السعر لاحقاً)
  Map<String, double> monthUnitPrices = {};
  // «رقم الفاتورة» لكل شهر: عدّاد تصاعدي واحد لكل المشروع يعطيه السيرفر
  Map<String, String> monthInvoiceNumbers = {};
  // صورة الفاتورة يوم صدورها (كشف حساب متراكم مثل الفواتير الورقية):
  // {arrears, paidSince, amount, total, paidToDate, warning, issuedAt}
  // ما تتغير بعد الصدور، والدفعات تظهر في الفاتورة اللي بعدها.
  Map<String, Map<String, dynamic>> monthSnapshots = {};
  // عداد ما انقرأ في الشهر وسببه (مسافر / مقفول / غيره): {reason, note, by, at}
  // ينمسح تلقائياً لما تنسجل قراءة الشهر.
  Map<String, Map<String, dynamic>> monthSkips = {};

  static const List<String> kSkipReasons = ['مسافر', 'مقفول', 'العداد خربان', 'غير ذلك'];

  /// المحصّل ما قدر يقرأ العداد هذا الشهر. يرجع رسالة خطأ أو null.
  String? markSkipped(String month, String reason, {String note = '', required String by}) {
    if (!kSkipReasons.contains(reason)) return 'السبب غير صالح.';
    if (monthCurrentReadings.containsKey(month)) return 'العداد انقرأ هذا الشهر.';
    final n = note.trim();
    monthSkips[month] = {
      'reason': reason,
      if (n.isNotEmpty) 'note': n.length > 200 ? n.substring(0, 200) : n,
      'by': by,
      'at': formatFullTimestamp(DateTime.now()),
    };
    return null;
  }
  // رمز الاستعادة مشفّر (يستعيد فيه العميل حسابه لو نسي كلمة المرور)
  String recoveryCode = '';

  /// سعر الوحدة الظاهر في فاتورة [month]: المحفوظ مع الشهر، وإلا يُستنتج
  /// من قيمة الاستهلاك الفعلية، وإلا السعر الحالي.
  /// إلغاء كل دفعات شهر (للمالك) مع عكس أثرها على المحفظة.
  /// يرجع رسالة خطأ، أو null إذا تم الإلغاء.
  String? cancelMonthPayments(String month) {
    final payments = monthPayments[month] ?? const <Map<String, dynamic>>[];
    if (payments.isEmpty) return 'لا توجد دفعات على شهر $month.';
    int walletHalalas = riyalsToHalalas(walletBalance);
    for (final p in payments) {
      final wd = p['wd'];
      final wc = p['wc'];
      walletHalalas += riyalsToHalalas((wd is num) ? wd.toDouble() : 0.0);
      walletHalalas -= riyalsToHalalas((wc is num) ? wc.toDouble() : 0.0);
    }
    if (walletHalalas < 0) {
      return 'لا يمكن الإلغاء: العميل استخدم الزيادة التي أُضيفت سابقاً إلى محفظته.';
    }
    walletBalance = double.parse(halalasToRiyalsText(walletHalalas));
    monthPayments.remove(month);
    paidMonths.remove(month);
    return null;
  }

  /// إضافة مبلغ للمحفظة (اعتماد طلب شحن) بالهللة بدون أي فقد.
  void creditWallet(double amount, {required String channel, required String receipt}) {
    if (amount <= 0 || amount.isNaN || amount.isInfinite) {
      throw StateError('مبلغ الشحن غير صالح.');
    }
    walletBalance = double.parse(halalasToRiyalsText(
        riyalsToHalalas(walletBalance) + riyalsToHalalas(amount)));
    addNotification(
      'تم شحن محفظتك ✅',
      'تمت إضافة ${amount.toStringAsFixed(2)} ر.ي إلى محفظتك عبر $channel '
          '(رقم العملية: $receipt). رصيدك الآن ${walletBalance.toStringAsFixed(2)} ر.ي.',
    );
  }

  /// تسجيل قراءة شهر بنفس القواعد في التطبيق والسيرفر.
  /// يرجع رسالة الخطأ، أو null إذا نجح التسجيل.
  String? recordReading(
    String month,
    double value, {
    required double tariff,
    required String collectorName,
    String collectorPhone = '',
    double warnThreshold = 0,
  }) {
    if (isArchived) return 'العداد مؤرشف.';
    if (value < 0 || value.isNaN) return 'القراءة غير صالحة.';
    if (tariff <= 0) return 'سعر الوحدة غير صالح.';
    if (isMonthReadingLocked(month)) {
      return 'شهر $month عليه دفعات مسجلة، وقراءته مقفلة.';
    }
    if (hasReadingAfterMonth(month)) {
      return 'توجد قراءة لشهر لاحق، لا يمكن إدخال قراءة لشهر أقدم.';
    }
    final double prev = previousReadingForMonth(month);
    if (value != 0 && value < prev) {
      return 'القراءة الجديدة ($value) أقل من القديمة ($prev).';
    }
    final double cons = consumptionForMonth(month, value);
    final double amount = double.parse((cons * tariff).toStringAsFixed(2));
    previousReading = prev;
    if (value > 0) currentReading = value;
    tariffPerUnit = tariff;
    monthPreviousReadings[month] = prev;
    monthCurrentReadings[month] = value;
    if (!billedMonths.contains(month)) billedMonths.add(month);
    normalizeMonthsSequence();
    applyMonthAmount(month, amount);
    monthUnitPrices[month] = tariff;
    setMonthCollector(month, collectorName, collectorPhone);
    snapshotInvoice(month, warnThreshold: warnThreshold);
    monthSkips.remove(month);
    return null;
  }

  /// مجموع كل المدفوع على الديون من البداية (بدون شحن المحفظة).
  double get paidToDate =>
      double.parse((totalPaidAmount + openingPaid).toStringAsFixed(2));

  Map<String, dynamic>? _prevSnapshot(String month) {
    final target = monthSortRank(month);
    if (target == null) return null;
    Map<String, dynamic>? best;
    int? bestRank;
    monthSnapshots.forEach((k, v) {
      final r = monthSortRank(k);
      if (r != null && r < target && (bestRank == null || r > bestRank!)) {
        best = v;
        bestRank = r;
      }
    });
    return best;
  }

  Map<String, dynamic>? _nextSnapshot(String month) {
    final target = monthSortRank(month);
    if (target == null) return null;
    Map<String, dynamic>? best;
    int? bestRank;
    monthSnapshots.forEach((k, v) {
      final r = monthSortRank(k);
      if (r != null && r > target && (bestRank == null || r < bestRank!)) {
        best = v;
        bestRank = r;
      }
    });
    return best;
  }

  static double _d(dynamic v) =>
      (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0.0;

  /// يحفظ صورة فاتورة [month] الآن: المتأخرات = ما عليه قبل هذا الشهر،
  /// المدفوعات السابقة = ما دفعه من الفاتورة السابقة لين الحين.
  /// [warnThreshold] > 0: إنذار الفصل إذا المتأخرات وصلت الحد.
  void snapshotInvoice(String month, {double warnThreshold = 0}) {
    final amount = amountForMonth(month);
    final totalH = riyalsToHalalas(totalUnpaidAmount);
    final remH = riyalsToHalalas(remainingForMonth(month));
    var arrearsH = totalH - remH;
    if (arrearsH < 0) arrearsH = 0;
    final paidNow = riyalsToHalalas(paidToDate);
    final prev = _prevSnapshot(month);
    var sinceH = prev == null ? paidNow : paidNow - riyalsToHalalas(_d(prev['paidToDate']));
    if (sinceH < 0) sinceH = 0;
    monthSnapshots[month] = {
      'arrears': double.parse(halalasToRiyalsText(arrearsH)),
      'paidSince': double.parse(halalasToRiyalsText(sinceH)),
      'amount': amount,
      'total': double.parse(halalasToRiyalsText(arrearsH + riyalsToHalalas(amount))),
      'paidToDate': double.parse(halalasToRiyalsText(paidNow)),
      'warning': warnThreshold > 0 && arrearsH > 0 &&
          arrearsH >= riyalsToHalalas(warnThreshold),
      'issuedAt': formatFullTimestamp(DateTime.now()),
    };
  }

  /// أرقام فاتورة [month] كما صدرت. للفواتير القديمة بلا صورة نحسبها من الحالي.
  /// paidAfter = ما دُفع بعد صدورها (لين الفاتورة اللي بعدها)، due = عليكم.
  Map<String, double> invoiceFigures(String month) {
    final s = monthSnapshots[month];
    double arrears, paidSince, amount, total, paidAfter;
    if (s != null) {
      arrears = _d(s['arrears']);
      paidSince = _d(s['paidSince']);
      amount = amountForMonth(month); // الرسوم قد تُعدّل قبل السداد
      total = double.parse(
          halalasToRiyalsText(riyalsToHalalas(arrears) + riyalsToHalalas(amount)));
      final next = _nextSnapshot(month);
      paidAfter = next != null
          ? _d(next['paidSince'])
          : double.parse(halalasToRiyalsText(
              riyalsToHalalas(paidToDate) - riyalsToHalalas(_d(s['paidToDate']))));
    } else {
      arrears = arrearsBefore(month);
      paidSince = 0;
      amount = amountForMonth(month);
      total = double.parse(
          halalasToRiyalsText(riyalsToHalalas(arrears) + riyalsToHalalas(amount)));
      paidAfter = paidForMonth(month);
    }
    if (paidAfter < 0) paidAfter = 0;
    var dueH = riyalsToHalalas(total) - riyalsToHalalas(paidAfter);
    if (dueH < 0) dueH = 0;
    return {
      'arrears': arrears,
      'paidSince': paidSince,
      'amount': amount,
      'total': total,
      'paidAfter': paidAfter,
      'due': double.parse(halalasToRiyalsText(dueH)),
    };
  }

  bool invoiceWarning(String month) => monthSnapshots[month]?['warning'] == true;

  double unitPriceForMonth(String month, double fallback) {
    final saved = monthUnitPrices[month];
    if (saved != null && saved > 0) return saved;
    final prev = monthPreviousReadings[month];
    final curr = monthCurrentReadings[month];
    if (customMonthAmounts.containsKey(month) && prev != null && curr != null) {
      final cons = consumptionForMonth(month, curr);
      final cost = monthConsumptionCost(month);
      if (cons > 0 && cost > 0) {
        return double.parse((cost / cons).toStringAsFixed(2));
      }
    }
    return tariffPerUnit > 0 ? tariffPerUnit : fallback;
  }
  String physicalDeviceSerial; // الرقم التسلسلي لجسم العداد الفيزيائي
  List<Map<String, dynamic>> meterNumberHistory;
  String accountNumber;
  String zoneName;
  String squareName;
  String collectorName;
  String collectorPhone;
  double subscriptionFee;
  double otherFees;
  double previousArrears;
  double paidInPeriod;
  String receiptSerial;
  bool disconnectionWarning;

  bool isArchived;
  String archivedAt;
  String archivedBy;

  MeterRecord({
    required this.id,
    required this.clientName,
    required this.meterUsername,
    required this.meterNumber,
    this.phone = '',
    this.email = '',
    this.password = '',
    this.previousReading = 0,
    this.currentReading = 0,
    this.tariffPerUnit = 3.5,
    List<String>? billedMonths,
    Set<String>? paidMonths,
    this.lastPaidAmount = 0,
    this.lastPaidDate = '-',
    this.createdMonth = 'ديسمبر 2026',
    String? createdAt,
    this.walletBalance = 0.0,
    this.invoiceNote = '',
    Map<String, double>? customMonthAmounts,
    Map<String, String>? monthNotes,
    Map<String, double>? monthPreviousReadings,
    Map<String, double>? monthCurrentReadings,
    Map<String, List<Map<String, dynamic>>>? monthPayments,
    Map<String, double>? meterResetStartReadings,
    Map<String, double>? meterCarryOverConsumption,
    Map<String, String>? replacementNotes,
    List<Map<String, dynamic>>? notifications,
    this.avatarImagePath = '',
    this.avatarPreset = '',
    this.passwordChanged = false,
    Map<String, Map<String, dynamic>>? monthAlerts,
    this.openingBalance = 0.0,
    List<Map<String, dynamic>>? openingPayments,
    Map<String, Map<String, double>>? monthFees,
    Map<String, Map<String, String>>? monthCollectors,
    String? physicalDeviceSerial,
    List<Map<String, dynamic>>? meterNumberHistory,
    this.accountNumber = '',
    this.zoneName = '',
    this.squareName = '',
    this.collectorName = '',
    this.collectorPhone = '',
    this.subscriptionFee = 0.0,
    this.otherFees = 0.0,
    this.previousArrears = 0.0,
    this.paidInPeriod = 0.0,
    this.receiptSerial = '',
    this.disconnectionWarning = false,
    this.isArchived = false,
    this.archivedAt = '',
    this.archivedBy = '',
  })  : billedMonths = sortMonthsChronologically(
          billedMonths ?? ['ديسمبر 2026'],
        ),
        paidMonths = paidMonths ?? <String>{},
        createdAt = createdAt ?? formatFullTimestamp(DateTime.now()),
        customMonthAmounts = customMonthAmounts ?? <String, double>{},
        monthNotes = monthNotes ?? <String, String>{},
        monthPreviousReadings = monthPreviousReadings ?? <String, double>{},
        monthCurrentReadings = monthCurrentReadings ?? <String, double>{},
        monthPayments =
            monthPayments ?? <String, List<Map<String, dynamic>>>{},
        meterResetStartReadings =
            meterResetStartReadings ?? <String, double>{},
        meterCarryOverConsumption =
            meterCarryOverConsumption ?? <String, double>{},
        replacementNotes = replacementNotes ?? <String, String>{},
        notifications = notifications ?? <Map<String, dynamic>>[],
        monthAlerts = monthAlerts ?? <String, Map<String, dynamic>>{},
        openingPayments = openingPayments ?? <Map<String, dynamic>>[],
        monthFees = monthFees ?? <String, Map<String, double>>{},
        monthCollectors = monthCollectors ?? <String, Map<String, String>>{},
        physicalDeviceSerial = physicalDeviceSerial ?? '',
        meterNumberHistory = meterNumberHistory ?? <Map<String, dynamic>>[];

  static List<String> sortMonthsChronologically(List<String> rawMonths) {
    final unique = rawMonths.toSet().toList();
    unique.sort((a, b) {
      final rankA = monthSortRank(a);
      final rankB = monthSortRank(b);
      if (rankA != null && rankB != null) {
        return rankA.compareTo(rankB);
      }
      if (rankA == null && rankB == null) return a.compareTo(b);
      return rankA == null ? 1 : -1;
    });
    return unique;
  }

  void normalizeMonthsSequence() {
    billedMonths = sortMonthsChronologically(billedMonths);
  }

  double get consumption {
    final diff = currentReading - previousReading;
    return diff > 0 ? diff : 0;
  }

  double get baseAmount => consumption * tariffPerUnit;

  /// الرقم التسلسلي للجهاز الفيزيائي الحالي. إن لم يُستبدل الجهاز من قبل
  /// فهو نفس رقم العداد (حساب العميل)، وهذا هو الوضع الطبيعي لمعظم العملاء.
  String get currentDeviceSerial =>
      physicalDeviceSerial.isEmpty ? meterNumber : physicalDeviceSerial;

  bool hasRecordedReadingForMonth(String month) {
    return monthCurrentReadings.containsKey(month) ||
        customMonthAmounts.containsKey(month);
  }

  double previousReadingForMonth(String month) {
    if (monthPreviousReadings.containsKey(month)) {
      return monthPreviousReadings[month]!;
    }
    // تم استبدال العداد الفيزيائي قبل هذا الشهر: القراءة السابقة هي قراءة
    // بداية تشغيل الجهاز الجديد، وليست استمراراً لتاريخ العداد القديم.
    if (meterResetStartReadings.containsKey(month)) {
      return meterResetStartReadings[month]!;
    }
    final targetRank = monthSortRank(month);
    if (targetRank != null) {
      String? bestPrevMonth;
      int? bestPrevRank;
      for (final m in monthCurrentReadings.keys) {
        if ((monthCurrentReadings[m] ?? 0) <= 0) continue;
        final r = monthSortRank(m);
        if (r != null && r < targetRank) {
          if (bestPrevRank == null || r > bestPrevRank) {
            bestPrevRank = r;
            bestPrevMonth = m;
          }
        }
      }
      // استبدال جهاز حدث بعد آخر قراءة (قراءة شهر الاستبدال تُفرَّغ عند
      // الاستبدال، فأي قراءة لاحقة في نفس الشهر هي من الجهاز الجديد):
      // القراءة السابقة هي قراءة بداية الجهاز الجديد وليست قراءة القديم.
      String? latestResetMonth;
      int? latestResetRank;
      for (final m in meterResetStartReadings.keys) {
        final r = monthSortRank(m);
        if (r != null && r <= targetRank) {
          if (latestResetRank == null || r > latestResetRank) {
            latestResetRank = r;
            latestResetMonth = m;
          }
        }
      }
      if (latestResetMonth != null &&
          (bestPrevRank == null || latestResetRank! > bestPrevRank)) {
        return meterResetStartReadings[latestResetMonth]!;
      }
      if (bestPrevMonth != null) {
        return monthCurrentReadings[bestPrevMonth]!;
      }
    }
    return currentReading;
  }

  /// استبدال العداد الفيزيائي (تلف/تغيير) دون المساس بتاريخ الفواتير
  /// والدفعات السابقة. يُسجَّل الرقم القديم في سجل مستقل، وتبدأ القراءات
  /// التالية من قراءة بداية تشغيل الجهاز الجديد.
  /// يضبط علامة "مسدد" حسب المبلغ الفعلي: إذا زادت الفاتورة بعد السداد
  /// يصبح الشهر جزئياً، ولا يُعتبر مسدداً إلا إذا غطّت الدفعات كامل المبلغ.
  void syncPaidStatus(String month) {
    final amount = amountForMonth(month);
    final paid = paidForMonth(month);
    if (amount > 0 && paid + 0.001 >= amount) {
      paidMonths.add(month);
    } else if ((monthPayments[month] ?? const []).isNotEmpty) {
      paidMonths.remove(month);
    }
  }

  int get unreadNotifications =>
      notifications.where((n) => n['read'] != true).length;

  bool get hasVerifiedEmail =>
      emailVerified.isNotEmpty && emailVerified.toLowerCase() == email.trim().toLowerCase();

  void addNotification(String title, String body) {
    final n = {
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'title': title,
      'body': body,
      'date': formatFullTimestamp(DateTime.now()),
      'read': false,
    };
    notifications.insert(0, n);
    pendingOut.add(n);
    if (notifications.length > 100) {
      notifications.removeRange(100, notifications.length);
    }
  }

  /// يسجّل المحصّل الذي أدخل قراءة الشهر ليظهر اسمه ورقمه في فاتورة ذلك الشهر
  void setMonthCollector(String month, String name, String phone) {
    monthCollectors[month] = {'name': name, 'phone': phone};
  }

  String collectorNameFor(String month) =>
      (monthCollectors[month]?['name'] ?? '').trim().isNotEmpty
          ? monthCollectors[month]!['name']!.trim()
          : collectorName;

  String collectorPhoneFor(String month) {
    final p = monthCollectors.containsKey(month)
        ? (monthCollectors[month]!['phone'] ?? '').trim()
        : '';
    return p.isNotEmpty ? p : collectorPhone.trim();
  }

  double monthSubFee(String month) => monthFees[month]?['sub'] ?? 0.0;
  double monthOtherFee(String month) => monthFees[month]?['other'] ?? 0.0;

  /// قيمة الاستهلاك فقط في فاتورة الشهر (بدون الرسوم)
  double monthConsumptionCost(String month) {
    final h = riyalsToHalalas(amountForMonth(month)) -
        riyalsToHalalas(monthSubFee(month)) -
        riyalsToHalalas(monthOtherFee(month));
    return h > 0 ? double.parse(halalasToRiyalsText(h)) : 0.0;
  }

  /// يضبط مبلغ فاتورة الشهر = قيمة الاستهلاك + رسوم الاشتراك + الرسوم الأخرى.
  /// الرسوم لا تتكرر تلقائياً: تُضاف لشهر محدد فقط عندما يضيفها المسؤول.
  void applyMonthAmount(String month, double consumptionAmount) {
    final sub = monthFees[month]?['sub'] ?? 0.0;
    final other = monthFees[month]?['other'] ?? 0.0;
    monthFees[month] = {'sub': sub, 'other': other};
    customMonthAmounts[month] = double.parse(halalasToRiyalsText(
        riyalsToHalalas(consumptionAmount) +
            riyalsToHalalas(sub) +
            riyalsToHalalas(other)));
    syncPaidStatus(month);
  }

  /// تعديل رسوم شهر من المسؤول. لا يُسمح أن يصبح المبلغ أقل من المدفوع.
  void setMonthFees(String month, {required double sub, required double other}) {
    if (sub < 0 || other < 0) throw StateError('الرسوم لا يمكن أن تكون سالبة.');
    final consumption = monthConsumptionCost(month);
    final newTotal = riyalsToHalalas(consumption) +
        riyalsToHalalas(sub) +
        riyalsToHalalas(other);
    if (newTotal < riyalsToHalalas(paidForMonth(month))) {
      throw StateError(
          'لا يمكن أن تصبح الفاتورة أقل من المبلغ المدفوع عليها (${paidForMonth(month).toStringAsFixed(2)}).');
    }
    monthFees[month] = {'sub': sub, 'other': other};
    if (!billedMonths.contains(month)) billedMonths.add(month);
    customMonthAmounts[month] = double.parse(halalasToRiyalsText(newTotal));
    normalizeMonthsSequence();
    syncPaidStatus(month);
  }

  bool hasAlert(String month) => monthAlerts.containsKey(month);

  /// تفعيل/إلغاء تنبيه السداد لشهر. عند التفعيل يصل العميل إشعار.
  void setAlert(String month, bool on, String by) {
    if (on) {
      if (hasAlert(month)) return;
      monthAlerts[month] = {'by': by, 'date': formatFullTimestamp(DateTime.now())};
      addNotification('تنبيه سداد ⚠️',
          'نرجو منكم سداد مستحقات فاتورة $month. يمكنك عرض الفاتورة من "فواتيري".');
    } else {
      monthAlerts.remove(month);
    }
  }

  void markNotificationsRead() {
    for (final n in notifications) {
      n['read'] = true;
    }
  }

  /// شهر الاستبدال يحدده النظام تلقائياً: أول شهر بعد آخر شهر صدرت له فاتورة
  /// (قراءة أو مبلغ). الفاتورة الصادرة لا يمكن أن يدخلها الاستبدال.
  String replacementMonth({required String fallback}) {
    int? lastRank;
    for (final m in {...monthCurrentReadings.keys, ...customMonthAmounts.keys}) {
      final r = monthSortRank(m);
      if (r != null && (lastRank == null || r > lastRank)) lastRank = r;
    }
    if (lastRank == null) return fallback;
    final next = lastRank + 1;
    return '${kArabicMonthNames[next % 12]} ${next ~/ 12}';
  }

  /// استهلاك آخر شهر صدرت له قراءة قبل [month] — يُستخدم تقديراً عندما تكون
  /// شاشة العداد القديم تالفة ولا تُقرأ.
  double lastRecordedConsumptionBefore(String month) {
    final target = monthSortRank(month);
    String? best;
    int? bestRank;
    for (final m in monthCurrentReadings.keys) {
      if ((monthCurrentReadings[m] ?? 0) <= 0) continue;
      final r = monthSortRank(m);
      if (r != null && target != null && r < target &&
          (bestRank == null || r > bestRank)) {
        bestRank = r;
        best = m;
      }
    }
    if (best == null) return 0.0;
    final prev = monthPreviousReadings[best] ?? 0.0;
    final diff = monthCurrentReadings[best]! - prev;
    return (diff > 0 ? diff : 0.0) + (meterCarryOverConsumption[best] ?? 0.0);
  }

  /// اسم الشهر الذي أُخذت منه القراءة السابقة لـ [month] — أو null إذا كانت
  /// قراءة بداية تشغيل (عداد جديد أو بعد استبدال).
  String? previousReadingMonthLabel(String month) {
    final target = monthSortRank(month);
    if (target == null) return null;
    String? best;
    int? bestRank;
    for (final m in monthCurrentReadings.keys) {
      if ((monthCurrentReadings[m] ?? 0) <= 0) continue;
      final r = monthSortRank(m);
      if (r != null && r < target && (bestRank == null || r > bestRank)) {
        bestRank = r;
        best = m;
      }
    }
    for (final m in meterResetStartReadings.keys) {
      final r = monthSortRank(m);
      if (r != null && r <= target && (bestRank == null || r > bestRank)) {
        return null;
      }
    }
    return best;
  }

  /// قراءة الشهر مقفلة إذا سُجّلت عليه أي دفعة.
  /// (أول إدخال لقراءة شهر عليه دفعات مسموح لأنه لا يُنقص المبلغ أبداً.)
  bool isMonthReadingLocked(String month) =>
      monthCurrentReadings.containsKey(month) &&
      ((monthPayments[month] ?? const []).isNotEmpty ||
          paidMonths.contains(month));

  /// هل يوجد شهر بعد [month] سُجّلت له قراءة؟
  bool hasReadingAfterMonth(String month) {
    final rank = monthSortRank(month);
    if (rank == null) return false;
    for (final m in monthCurrentReadings.keys) {
      final r = monthSortRank(m);
      if (r != null && r > rank) return true;
    }
    return false;
  }

  /// استهلاك الشهر = (القراءة الحالية − السابقة) + استهلاك الجهاز القديم المرحَّل.
  double consumptionForMonth(String month, double currentReadingValue) {
    final carry = meterCarryOverConsumption[month] ?? 0.0;
    if (currentReadingValue == 0) return carry;
    final diff = currentReadingValue - previousReadingForMonth(month);
    return (diff > 0 ? diff : 0.0) + carry;
  }

  /// يتحقق من إمكانية الاستبدال ويرجع رسالة الخطأ، أو null إذا كان مسموحاً.
  String? validateDeviceReplacement({
    required String fromMonth,
    double? oldFinalReading,
    bool oldMeterUnreadable = false,
    String note = '',
  }) {
    if (oldFinalReading == null && !oldMeterUnreadable) {
      return 'أدخل القراءة الظاهرة على العداد القديم وقت التبديل، '
          'أو حدّد أن شاشته تالفة ولا تُقرأ.';
    }
    if (oldMeterUnreadable && note.trim().length < 5) {
      return 'العداد القديم غير مقروء: يجب كتابة ملاحظة توضيحية للعميل.';
    }
    if (hasReadingAfterMonth(fromMonth)) {
      return 'توجد قراءات مسجلة بعد شهر $fromMonth — اختر آخر شهر أو بعده.';
    }
    // قراءة مسجلة بالجهاز القديم في نفس الشهر دليل ثابت لا يُلغى:
    // آخر قراءة للجهاز القديم لا يمكن أن تكون أقل منها.
    final recorded = monthCurrentReadings[fromMonth];
    if (recorded != null && recorded > 0 &&
        oldFinalReading != null && oldFinalReading < recorded) {
      return 'شهر $fromMonth فيه قراءة مسجلة ($recorded) بالعداد القديم، '
          'ولا يمكن أن تكون آخر قراءة له أقل منها.';
    }
    if (oldFinalReading != null) {
      final prevOld = monthPreviousReadings[fromMonth] ??
          previousReadingForMonth(fromMonth);
      if (oldFinalReading < prevOld) {
        return 'آخر قراءة للعداد القديم ($oldFinalReading) أقل من آخر قراءة '
            'مسجلة له (${prevOld.toStringAsFixed(2)}).';
      }
    }
    return null;
  }

  /// استبدال العداد الفيزيائي (تلف/تغيير) دون المساس بتاريخ الفواتير
  /// والدفعات السابقة. يُسجَّل الرقم القديم في سجل مستقل، وتبدأ القراءات
  /// التالية من قراءة بداية تشغيل الجهاز الجديد.
  ///
  /// [oldFinalReading]: آخر قراءة على الجهاز القديم لحظة فكّه. الفرق بينها وبين
  /// آخر قراءة مسجلة له يُضاف لفاتورة شهر الاستبدال حتى لا يضيع استهلاك.
  /// إذا كان لشهر الاستبدال قراءة سابقة بالجهاز القديم تُلغى ليُعاد إدخالها.
  void replaceMeterDevice({
    required String newDeviceSerial,
    required double startReading,
    required String fromMonth,
    required String by,
    double? oldFinalReading,
    bool oldMeterUnreadable = false,
    String note = '',
  }) {
    final error = validateDeviceReplacement(
        fromMonth: fromMonth,
        oldFinalReading: oldFinalReading,
        oldMeterUnreadable: oldMeterUnreadable,
        note: note);
    if (error != null) throw StateError(error);

    // آخر قراءة معروفة للجهاز القديم قبل هذا الشهر
    final double prevOld =
        monthPreviousReadings[fromMonth] ?? previousReadingForMonth(fromMonth);
    // القراءة المسجلة بالجهاز القديم لهذا الشهر (إن وجدت) لا تُلغى، بل تصبح
    // جزءاً ثابتاً من استهلاك الشهر. لا يمكن أن ينقص المبلغ بالاستبدال.
    final double? recordedOld = (monthCurrentReadings[fromMonth] ?? 0) > 0
        ? monthCurrentReadings[fromMonth]
        : null;
    final double? effectiveOldFinal = oldFinalReading ?? recordedOld;
    // عداد قديم غير مقروء: يُقدَّر استهلاكه باستهلاك آخر شهر صدرت فاتورته
    final double estimated =
        oldMeterUnreadable && effectiveOldFinal == null
            ? lastRecordedConsumptionBefore(fromMonth)
            : 0.0;
    final double carried = effectiveOldFinal == null
        ? estimated
        : effectiveOldFinal - prevOld;

    // رقم العداد (حساب/هوية العميل) لا يتغيّر أبداً. يتغيّر فقط الرقم
    // التسلسلي للجهاز الفيزيائي المركَّب فعلياً.
    meterNumberHistory.add({
      'oldDeviceSerial': currentDeviceSerial,
      'newDeviceSerial': newDeviceSerial,
      'fromMonth': fromMonth,
      'startReading': startReading,
      'oldLastRecordedReading': prevOld,
      'oldFinalReading': effectiveOldFinal,
      'carriedConsumption': carried,
      'oldMeterUnreadable': oldMeterUnreadable && effectiveOldFinal == null,
      if (note.trim().isNotEmpty) 'note': note.trim(),
      if (recordedOld != null) 'recordedOldReadingThisMonth': recordedOld,
      'by': by,
      'date': formatFullTimestamp(DateTime.now()),
    });

    // قراءة الجهاز القديم لهذا الشهر محفوظة في السجل أعلاه وفي الاستهلاك
    // المرحَّل، وتُفرَّغ خانة الشهر لتستقبل قراءة الجهاز الجديد فقط.
    final double amountBefore = amountForMonth(fromMonth);
    monthPreviousReadings.remove(fromMonth);
    monthCurrentReadings.remove(fromMonth);

    meterResetStartReadings[fromMonth] = startReading;
    if (carried > 0) {
      meterCarryOverConsumption[fromMonth] =
          (meterCarryOverConsumption[fromMonth] ?? 0.0) + carried;
      if (!billedMonths.contains(fromMonth)) billedMonths.add(fromMonth);
      normalizeMonthsSequence();
      final double carriedAmount =
          double.parse((carried * tariffPerUnit).toStringAsFixed(2));
      // المبلغ لا ينقص أبداً بسبب الاستبدال
      customMonthAmounts[fromMonth] =
          carriedAmount > amountBefore ? carriedAmount : amountBefore;
    }
    final autoNote = 'تم استبدال العداد (الجهاز القديم $currentDeviceSerial ← الجديد '
        '$newDeviceSerial). '
        '${oldMeterUnreadable && effectiveOldFinal == null ? 'شاشة العداد القديم تالفة، فقُدّر استهلاكه (${carried.toStringAsFixed(2)} وحدة) حسب استهلاك الشهر السابق.' : 'استهلاك العداد القديم حتى فكّه: ${carried.toStringAsFixed(2)} وحدة، ويُضاف لفاتورة هذا الشهر.'}';
    replacementNotes[fromMonth] = note.trim().isEmpty
        ? autoNote
        : '$autoNote ملاحظة الإدارة: ${note.trim()}';
    syncPaidStatus(fromMonth);
    physicalDeviceSerial = newDeviceSerial;
    currentReading = startReading;
  }

  double standardAmountForMonth(String month) {
    if (!billedMonths.contains(month)) return 0.0;
    if (!monthCurrentReadings.containsKey(month)) {
      final carry = meterCarryOverConsumption[month] ?? 0.0;
      return double.parse((carry * tariffPerUnit).toStringAsFixed(2));
    }
    final cons = consumptionForMonth(month, monthCurrentReadings[month]!);
    return double.parse((cons * tariffPerUnit).toStringAsFixed(2));
  }

  double amountForMonth(String month) {
    if (customMonthAmounts.containsKey(month)) {
      return double.parse((customMonthAmounts[month] ?? 0).toStringAsFixed(2));
    }
    if (!billedMonths.contains(month)) return 0.0;
    return standardAmountForMonth(month);
  }

  double get totalBilledAmount {
    double sum = 0;
    final allKeys = {...billedMonths, ...customMonthAmounts.keys};
    for (final m in allKeys) {
      sum += amountForMonth(m);
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  /// مجموع ما سُدّد فعلياً على الشهر (يدعم الدفعات الجزئية).
  double paidForMonth(String month) {
    final list = monthPayments[month];
    if (list != null && list.isNotEmpty) {
      double sum = 0;
      for (final p in list) {
        final v = p['amt'];
        sum += (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0;
      }
      return double.parse(sum.toStringAsFixed(2));
    }
    // بيانات قديمة: شهر مسدد بالكامل بلا سجل دفعات
    return paidMonths.contains(month) ? amountForMonth(month) : 0.0;
  }

  /// المتبقي على الشهر = المستحق الثابت − المسدد.
  double remainingForMonth(String month) {
    final r = amountForMonth(month) - paidForMonth(month);
    return r > 0 ? double.parse(r.toStringAsFixed(2)) : 0.0;
  }

  bool isMonthPartial(String month) =>
      !paidMonths.contains(month) && paidForMonth(month) > 0;

  /// متأخرات باقي الأشهر (غير الشهر المحدد).
  double arrearsExcludingMonth(String month) {
    double sum = 0;
    final allKeys = {...billedMonths, ...customMonthAmounts.keys};
    for (final m in allKeys) {
      if (m == month) continue;
      sum += remainingForMonth(m);
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  double get totalPaidAmount {
    double sum = 0;
    final allKeys = {...billedMonths, ...customMonthAmounts.keys, ...paidMonths};
    for (final m in allKeys) {
      sum += paidForMonth(m);
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  double get totalUnpaidAmount {
    // الأشهر المفوترة (كل شهر بمتبقيه) + المتبقي من الرصيد السابق
    double sum = openingRemaining;
    final allKeys = {...billedMonths, ...customMonthAmounts.keys};
    for (final m in allKeys) {
      sum += remainingForMonth(m);
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  static const String kOpeningKey = '__opening__';
  static const String kOpeningLabel = 'رصيد سابق';

  double get openingPaid {
    int h = 0;
    for (final p in openingPayments) {
      final v = p['amt'];
      h += riyalsToHalalas(v is num ? v : 0);
    }
    return double.parse(halalasToRiyalsText(h));
  }

  double get openingRemaining {
    final r = riyalsToHalalas(openingBalance) - riyalsToHalalas(openingPaid);
    return r > 0 ? double.parse(halalasToRiyalsText(r)) : 0.0;
  }

  /// المتأخرات على فاتورة [month]: الرصيد السابق المتبقي + متبقي الأشهر قبله.
  double arrearsBefore(String month) {
    final target = monthSortRank(month);
    int h = riyalsToHalalas(openingRemaining);
    for (final m in {...billedMonths, ...customMonthAmounts.keys}) {
      final r = monthSortRank(m);
      if (r != null && target != null && r < target) {
        h += riyalsToHalalas(remainingForMonth(m));
      }
    }
    return double.parse(halalasToRiyalsText(h));
  }

  /// المستحقات المفتوحة بالأقدم أولاً: الرصيد السابق ثم الأشهر من الأقدم.
  /// (كشف حساب متراكم: أي دفعة تسدد الأقدم أولاً مثل الفواتير الورقية)
  List<Map<String, dynamic>> dueItems() {
    final items = <Map<String, dynamic>>[];
    if (openingRemaining > 0) {
      items.add({
        'key': kOpeningKey,
        'label': kOpeningLabel,
        'remaining': openingRemaining,
      });
    }
    final months = sortMonthsChronologically(
        {...billedMonths, ...customMonthAmounts.keys}.toList());
    for (final m in months) {
      final rem = remainingForMonth(m);
      if (rem > 0) items.add({'key': m, 'label': m, 'remaining': rem});
    }
    return items;
  }

  double remainingFor(String key) =>
      key == kOpeningKey ? openingRemaining : remainingForMonth(key);

  /// تسجيل دفعة حسب قاعدة المشروع:
  /// تُسدَّد الأقدم أولاً: الرصيد السابق ثم الأشهر من الأقدم للأحدث. الزائد بعد سداد كل المستحقات يذهب للمحفظة.
  /// [fromWallet]: الدفع من رصيد المحفظة (لا يتجاوز الرصيد ولا المستحقات).
  /// يرجع قائمة بما سُدِّد من كل بند.
  List<Map<String, dynamic>> applyPayment(
    double amount, {
    String? preferKey,
    required String method,
    required String by,
    bool fromWallet = false,
    String? ref,
    String note = '',
  }) {
    int left = riyalsToHalalas(amount);
    final noteT = note.trim();
    if (left <= 0) throw StateError('المبلغ يجب أن يكون أكبر من صفر.');
    if (fromWallet && left > riyalsToHalalas(walletBalance)) {
      throw StateError('المبلغ يتجاوز رصيد المحفظة.');
    }
    final date = formatFullTimestamp(DateTime.now());
    // الأقدم أولاً دائماً ([preferKey] للتوافق فقط: ما يغيّر الترتيب)
    final order = <String>[];
    for (final item in dueItems()) {
      final k = item['key'] as String;
      if (!order.contains(k)) order.add(k);
    }

    final parts = <Map<String, dynamic>>[];
    String? lastKey;
    for (final key in order) {
      if (left <= 0) break;
      final due = riyalsToHalalas(remainingFor(key));
      if (due <= 0) continue;
      final take = left < due ? left : due;
      final entry = {
        'amt': double.parse(halalasToRiyalsText(take)),
        'wd': fromWallet ? double.parse(halalasToRiyalsText(take)) : 0.0,
        'wc': 0.0,
        'method': method,
        'date': date,
        'by': by,
        if (ref != null) 'ref': ref,
        if (noteT.isNotEmpty) 'note': noteT,
      };
      if (key == kOpeningKey) {
        openingPayments.add(entry);
      } else {
        if (!billedMonths.contains(key)) billedMonths.add(key);
        monthPayments.putIfAbsent(key, () => <Map<String, dynamic>>[]).add(entry);
        syncPaidStatus(key);
      }
      parts.add({
        'key': key,
        'label': key == kOpeningKey ? kOpeningLabel : key,
        'amt': double.parse(halalasToRiyalsText(take)),
        'remaining': remainingFor(key),
      });
      lastKey = key;
      left -= take;
    }
    normalizeMonthsSequence();

    int wallet = riyalsToHalalas(walletBalance);
    final applied = riyalsToHalalas(amount) - left;
    if (fromWallet) {
      wallet -= applied;
    } else if (left > 0) {
      // لا توجد مستحقات أخرى: الزائد رصيد في المحفظة
      wallet += left;
      final target = lastKey ?? preferKey ??
          (billedMonths.isNotEmpty ? sortMonthsChronologically(billedMonths).last : kOpeningKey);
      final credit = {
        'amt': 0.0,
        'wd': 0.0,
        'wc': double.parse(halalasToRiyalsText(left)),
        'method': method,
        'date': date,
        'by': by,
        if (ref != null) 'ref': ref,
        if (noteT.isNotEmpty) 'note': noteT,
      };
      if (target == kOpeningKey) {
        openingPayments.add(credit);
      } else {
        monthPayments.putIfAbsent(target, () => <Map<String, dynamic>>[]).add(credit);
      }
      parts.add({'key': 'wallet', 'label': 'المحفظة', 'amt': double.parse(halalasToRiyalsText(left)), 'remaining': 0.0});
    }
    walletBalance = double.parse(halalasToRiyalsText(wallet));
    lastPaidAmount = amount;
    lastPaidDate = date;
    return parts;
  }

  /// يلغي دفعة واحدة بمرجعها [ref] (مثل مبلغ استلمه المحصّل وطلع غلط)،
  /// ويعكس أثرها على المحفظة. يرجع رسالة خطأ أو null.
  String? cancelPaymentRef(String ref) {
    if (ref.isEmpty) return 'مرجع الدفعة مطلوب.';
    int wallet = riyalsToHalalas(walletBalance);
    var found = false;
    final touched = <String>[];
    void scan(List<Map<String, dynamic>> list) {
      for (final p in list) {
        if (p['ref'] != ref) continue;
        found = true;
        final wd = p['wd'];
        final wc = p['wc'];
        wallet += riyalsToHalalas((wd is num) ? wd.toDouble() : 0.0);
        wallet -= riyalsToHalalas((wc is num) ? wc.toDouble() : 0.0);
      }
    }

    scan(openingPayments);
    monthPayments.forEach((k, v) {
      final before = found;
      found = false;
      scan(v);
      if (found) touched.add(k);
      found = found || before;
    });
    if (!found) return 'الدفعة غير موجودة.';
    if (wallet < 0) {
      return 'لا يمكن الإلغاء: العميل استخدم الزيادة التي أُضيفت لمحفظته.';
    }
    walletBalance = double.parse(halalasToRiyalsText(wallet));
    openingPayments.removeWhere((p) => p['ref'] == ref);
    for (final k in touched) {
      monthPayments[k]!.removeWhere((p) => p['ref'] == ref);
      if (monthPayments[k]!.isEmpty) {
        monthPayments.remove(k);
        paidMonths.remove(k);
      } else {
        final amount = amountForMonth(k);
        if (paidForMonth(k) + 0.001 < amount) paidMonths.remove(k);
      }
    }
    return null;
  }

  bool isMonthPaid(String month) => paidMonths.contains(month);

  List<String> get unpaidMonths =>
      billedMonths.where((m) => !paidMonths.contains(m)).toList();

  Map<String, dynamic> historyEntryForMonth(
      String month, double defaultUnitPrice) {
    final bool hasReading = monthCurrentReadings.containsKey(month);
    final double prev = previousReadingForMonth(month);
    final double curr = hasReading ? monthCurrentReadings[month]! : prev;
    final double cons = (!hasReading || curr == 0)
        ? 0.0
        : ((curr - prev) > 0 ? (curr - prev) : 0.0);
    final double amount = amountForMonth(month);
    final bool isPaid = isMonthPaid(month);
    final String note = monthNotes[month] ?? '';
    return {
      'month': month,
      'previousReading': prev,
      'currentReading': curr,
      'consumption': cons,
      'amount': amount,
      'isPaid': isPaid,
      'note': note,
      'unitPrice': tariffPerUnit > 0 ? tariffPerUnit : defaultUnitPrice,
    };
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'clientName': clientName,
        'meterUsername': meterUsername,
        'meterNumber': meterNumber,
        'phone': phone,
        'email': email,
        'emailVerified': emailVerified,
        'pin': pin,
        'password': password,
        'previousReading': previousReading,
        'currentReading': currentReading,
        'tariffPerUnit': tariffPerUnit,
        'billedMonths': sortMonthsChronologically(billedMonths),
        'paidMonths': paidMonths.toList(),
        'lastPaidAmount': lastPaidAmount,
        'lastPaidDate': lastPaidDate,
        'createdMonth': createdMonth,
        'createdAt': createdAt,
        'walletBalance': walletBalance,
        'invoiceNote': invoiceNote,
        'customMonthAmounts': customMonthAmounts,
        'monthNotes': monthNotes,
        'monthPreviousReadings': monthPreviousReadings,
        'monthCurrentReadings': monthCurrentReadings,
        'monthPayments': monthPayments,
        'meterResetStartReadings': meterResetStartReadings,
        'meterCarryOverConsumption': meterCarryOverConsumption,
        'replacementNotes': replacementNotes,
        'notifications': notifications,
        'avatarImagePath': avatarImagePath,
        'avatarPreset': avatarPreset,
        'passwordChanged': passwordChanged,
        'monthAlerts': monthAlerts,
        'openingBalance': openingBalance,
        'openingPayments': openingPayments,
        'monthFees': monthFees,
        'monthCollectors': monthCollectors,
        'monthUnitPrices': monthUnitPrices,
        'monthInvoiceNumbers': monthInvoiceNumbers,
        'monthSnapshots': monthSnapshots,
        'monthSkips': monthSkips,
        'recoveryCode': recoveryCode,
        'physicalDeviceSerial': physicalDeviceSerial,
        'meterNumberHistory': meterNumberHistory,
        'accountNumber': accountNumber,
        'zoneName': zoneName,
        'squareName': squareName,
        'collectorName': collectorName,
        'collectorPhone': collectorPhone,
        'subscriptionFee': subscriptionFee,
        'otherFees': otherFees,
        'previousArrears': previousArrears,
        'paidInPeriod': paidInPeriod,
        'receiptSerial': receiptSerial,
        'disconnectionWarning': disconnectionWarning,
        'isArchived': isArchived,
        'archivedAt': archivedAt,
        'archivedBy': archivedBy,
      };

  factory MeterRecord.fromJson(Map<String, dynamic> json) {
    final customMap = <String, double>{};
    if (json['customMonthAmounts'] is Map) {
      (json['customMonthAmounts'] as Map).forEach((k, v) {
        customMap[k.toString()] =
            (v is num) ? v.toDouble() : double.tryParse(v.toString()) ?? 0;
      });
    }
    final notesMap = <String, String>{};
    if (json['monthNotes'] is Map) {
      (json['monthNotes'] as Map).forEach((k, v) {
        notesMap[k.toString()] = v?.toString() ?? '';
      });
    }
    final prevReadingsMap = <String, double>{};
    if (json['monthPreviousReadings'] is Map) {
      (json['monthPreviousReadings'] as Map).forEach((k, v) {
        prevReadingsMap[k.toString()] =
            (v is num) ? v.toDouble() : double.tryParse(v.toString()) ?? 0;
      });
    }
    final currReadingsMap = <String, double>{};
    if (json['monthCurrentReadings'] is Map) {
      (json['monthCurrentReadings'] as Map).forEach((k, v) {
        currReadingsMap[k.toString()] =
            (v is num) ? v.toDouble() : double.tryParse(v.toString()) ?? 0;
      });
    }
    final paymentsMap = <String, List<Map<String, dynamic>>>{};
    if (json['monthPayments'] is Map) {
      (json['monthPayments'] as Map).forEach((k, v) {
        if (v is List) {
          paymentsMap[k.toString()] = v
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      });
    }
    final resetReadingsMap = <String, double>{};
    if (json['meterResetStartReadings'] is Map) {
      (json['meterResetStartReadings'] as Map).forEach((k, v) {
        resetReadingsMap[k.toString()] =
            (v is num) ? v.toDouble() : double.tryParse(v.toString()) ?? 0;
      });
    }
    final carryMap = <String, double>{};
    if (json['meterCarryOverConsumption'] is Map) {
      (json['meterCarryOverConsumption'] as Map).forEach((k, v) {
        carryMap[k.toString()] =
            (v is num) ? v.toDouble() : double.tryParse(v.toString()) ?? 0;
      });
    }
    final numberHistoryList = (json['meterNumberHistory'] is List)
        ? (json['meterNumberHistory'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];
    return MeterRecord(
      id: (json['id'] ?? '').toString(),
      clientName: (json['clientName'] ?? json['meterUsername'] ?? '').toString(),
      meterUsername: (json['meterUsername'] ?? '').toString(),
      meterNumber: (json['meterNumber'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      password: (json['password'] ?? '').toString(),
      previousReading: (json['previousReading'] ?? 0).toDouble(),
      currentReading: (json['currentReading'] ?? 0).toDouble(),
      tariffPerUnit: (json['tariffPerUnit'] ?? 3.5).toDouble(),
      billedMonths: sortMonthsChronologically(
        (json['billedMonths'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            ['ديسمبر 2026'],
      ),
      paidMonths: (json['paidMonths'] as List?)
              ?.map((e) => e.toString())
              .toSet() ??
          <String>{},
      lastPaidAmount: (json['lastPaidAmount'] ?? 0).toDouble(),
      lastPaidDate: (json['lastPaidDate'] ?? '-').toString(),
      createdMonth: (json['createdMonth'] ?? 'ديسمبر 2026').toString(),
      createdAt: (json['createdAt'] ?? formatFullTimestamp(DateTime.now()))
          .toString(),
      walletBalance: (json['walletBalance'] ?? 0.0).toDouble(),
      invoiceNote: (json['invoiceNote'] ?? '').toString(),
      customMonthAmounts: customMap,
      monthNotes: notesMap,
      monthPreviousReadings: prevReadingsMap,
      monthCurrentReadings: currReadingsMap,
      monthPayments: paymentsMap,
      meterResetStartReadings: resetReadingsMap,
      meterCarryOverConsumption: carryMap,
      notifications: (json['notifications'] is List)
          ? (json['notifications'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[],
      avatarImagePath: (json['avatarImagePath'] ?? '').toString(),
      avatarPreset: (json['avatarPreset'] ?? '').toString(),
      passwordChanged: json['passwordChanged'] == true,
      // بيانات قديمة: المتأخرات اليدوية تتحول إلى رصيد سابق حقيقي مرة واحدة
      openingBalance: json.containsKey('openingBalance')
          ? ((json['openingBalance'] ?? 0) as num).toDouble()
          : ((json['previousArrears'] ?? 0) as num).toDouble(),
      openingPayments: (json['openingPayments'] is List)
          ? (json['openingPayments'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[],
      monthCollectors: (json['monthCollectors'] is Map)
          ? (json['monthCollectors'] as Map).map((k, v) => MapEntry(
              k.toString(),
              v is Map
                  ? v.map((kk, vv) => MapEntry(kk.toString(), '${vv ?? ''}'))
                  : <String, String>{}))
          : <String, Map<String, String>>{},
      monthFees: (json['monthFees'] is Map)
          ? (json['monthFees'] as Map).map((k, v) => MapEntry(
              k.toString(),
              v is Map
                  ? v.map((kk, vv) => MapEntry(kk.toString(),
                      (vv is num) ? vv.toDouble() : double.tryParse('$vv') ?? 0.0))
                  : <String, double>{}))
          : <String, Map<String, double>>{},
      monthAlerts: (json['monthAlerts'] is Map)
          ? (json['monthAlerts'] as Map).map((k, v) => MapEntry(
              k.toString(),
              v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{}))
          : <String, Map<String, dynamic>>{},
      replacementNotes: (json['replacementNotes'] is Map)
          ? (json['replacementNotes'] as Map)
              .map((k, v) => MapEntry(k.toString(), (v ?? '').toString()))
          : <String, String>{},
      physicalDeviceSerial: (json['physicalDeviceSerial'] ?? '').toString(),
      meterNumberHistory: numberHistoryList,
      accountNumber: (json['accountNumber'] ?? '').toString(),
      zoneName: (json['zoneName'] ?? '').toString(),
      squareName: (json['squareName'] ?? '').toString(),
      collectorName: (json['collectorName'] ?? '').toString(),
      collectorPhone: (json['collectorPhone'] ?? '').toString(),
      subscriptionFee: (json['subscriptionFee'] ?? 0.0).toDouble(),
      otherFees: (json['otherFees'] ?? 0.0).toDouble(),
      previousArrears: (json['previousArrears'] ?? 0.0).toDouble(),
      paidInPeriod: (json['paidInPeriod'] ?? 0.0).toDouble(),
      receiptSerial: (json['receiptSerial'] ?? '').toString(),
      disconnectionWarning: json['disconnectionWarning'] == true,
      isArchived: json['isArchived'] == true,
      archivedAt: (json['archivedAt'] ?? '').toString(),
      archivedBy: (json['archivedBy'] ?? '').toString(),
    )
      ..monthUnitPrices = (json['monthUnitPrices'] is Map)
          ? (json['monthUnitPrices'] as Map).map((k, v) => MapEntry(k.toString(),
              (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0.0))
          : <String, double>{}
      ..monthInvoiceNumbers = (json['monthInvoiceNumbers'] is Map)
          ? (json['monthInvoiceNumbers'] as Map)
              .map((k, v) => MapEntry(k.toString(), (v ?? '').toString()))
          : <String, String>{}
      ..monthSnapshots = (json['monthSnapshots'] is Map)
          ? (json['monthSnapshots'] as Map).map((k, v) => MapEntry(k.toString(),
              v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{}))
          : <String, Map<String, dynamic>>{}
      ..monthSkips = (json['monthSkips'] is Map)
          ? (json['monthSkips'] as Map).map((k, v) => MapEntry(k.toString(),
              v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{}))
          : <String, Map<String, dynamic>>{}
      ..emailVerified = (json['emailVerified'] ?? '').toString()
      ..pin = (json['pin'] ?? '').toString()
      ..recoveryCode = (json['recoveryCode'] ?? '').toString();
  }
}
