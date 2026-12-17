// الحساب الجاري للعداد: صورة الفاتورة المجمّدة، توزيع الدفعات (الأقدم أولاً)، والمتأخرات
part of '../dawadiya_core.dart';

/// دوال الحساب الجاري، تُستعمل مثل أي دالة في العداد (مثلاً meter.applyPayment)
extension MeterLedger on MeterRecord {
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
    var sinceH = prev == null ? paidNow : paidNow - riyalsToHalalas(MeterRecord._d(prev['paidToDate']));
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
      arrears = MeterRecord._d(s['arrears']);
      paidSince = MeterRecord._d(s['paidSince']);
      amount = amountForMonth(month); // الرسوم قد تُعدّل قبل السداد
      total = double.parse(
          halalasToRiyalsText(riyalsToHalalas(arrears) + riyalsToHalalas(amount)));
      final next = _nextSnapshot(month);
      paidAfter = next != null
          ? MeterRecord._d(next['paidSince'])
          : double.parse(halalasToRiyalsText(
              riyalsToHalalas(paidToDate) - riyalsToHalalas(MeterRecord._d(s['paidToDate']))));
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
        'key': MeterRecord.kOpeningKey,
        'label': MeterRecord.kOpeningLabel,
        'remaining': openingRemaining,
      });
    }
    final months = MeterRecord.sortMonthsChronologically(
        {...billedMonths, ...customMonthAmounts.keys}.toList());
    for (final m in months) {
      final rem = remainingForMonth(m);
      if (rem > 0) items.add({'key': m, 'label': m, 'remaining': rem});
    }
    return items;
  }

  double remainingFor(String key) =>
      key == MeterRecord.kOpeningKey ? openingRemaining : remainingForMonth(key);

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
      if (key == MeterRecord.kOpeningKey) {
        openingPayments.add(entry);
      } else {
        if (!billedMonths.contains(key)) billedMonths.add(key);
        monthPayments.putIfAbsent(key, () => <Map<String, dynamic>>[]).add(entry);
        syncPaidStatus(key);
      }
      parts.add({
        'key': key,
        'label': key == MeterRecord.kOpeningKey ? MeterRecord.kOpeningLabel : key,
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
          (billedMonths.isNotEmpty ? MeterRecord.sortMonthsChronologically(billedMonths).last : MeterRecord.kOpeningKey);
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
      if (target == MeterRecord.kOpeningKey) {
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
}
