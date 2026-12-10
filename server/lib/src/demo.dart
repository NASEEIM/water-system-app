// بيانات تجريبية: يولّد عدادات وسنة كاملة من القراءات والسداد والمتأخرات
// والمحافظ والصيانة، عن طريق نفس أوامر السيرفر (نفس قواعد الحساب بالضبط)،
// وبعدها يفحص الحسابات بالهللة ويطلع تقرير.
part of 'app.dart';

class DemoProgress {
  bool running = false;
  int total = 0;
  int done = 0;
  int requests = 0;
  String stage = '';
  String? error;
  Map<String, dynamic>? report;
  DateTime? startedAt;

  Map<String, dynamic> toJson() => {
        'running': running,
        'total': total,
        'done': done,
        'requests': requests,
        'stage': stage,
        if (error != null) 'error': error,
        if (report != null) 'report': report,
        if (startedAt != null) 'startedAt': startedAt!.toUtc().toIso8601String(),
      };
}

extension DemoSeeder on DawadiyaApi {
  /// يولّد [count] عداد مع 12 شهر (يناير–ديسمبر [year]). يرجع التقرير.
  Future<Map<String, dynamic>> seedDemo({
    required int count,
    int year = 2026,
    int parallel = 8,
    int seed = 2026,
    DemoProgress? progress,
  }) async {
    final p = progress ?? DemoProgress();
    final watch = Stopwatch()..start();
    final rnd = Random(seed);
    final h = handler;
    final sessions = <String>[];
    var opN = 0;
    String op() => 'demo-${DateTime.now().microsecondsSinceEpoch}-${opN++}';

    Future<String> mint(String role, String username, String name, {String? meterId}) async {
      final sid = newId('S');
      final exp = DateTime.now().toUtc().add(const Duration(hours: 6));
      await pool.execute(
        Sql.named('''
          INSERT INTO sessions (id, username, role, expires_at, device_label, display_name)
          VALUES (@id, @u, @r, @e::timestamptz, 'بيانات تجريبية', @n)
        '''),
        parameters: {'id': sid, 'u': username, 'r': role, 'e': exp.toIso8601String(), 'n': name},
      );
      sessions.add(sid);
      return signer.sign(TokenClaims(
          sessionId: sid, username: username, role: role, displayName: name,
          meterId: meterId, expiresAt: exp));
    }

    Future<(int, Map<String, dynamic>)> cmd(String token, String type, Map<String, dynamic> body) async {
      p.requests++;
      final res = await h(Request('POST', Uri.parse('http://localhost/api/commands/$type'),
          body: jsonEncode({'opId': op(), ...body}),
          headers: {'content-type': 'application/json', 'authorization': 'Bearer $token'}));
      return (res.statusCode, jsonDecode(await res.readAsString()) as Map<String, dynamic>);
    }

    Never fail(String what, int s, Map<String, dynamic> j) =>
        throw StateError('$what → $s ${j['error'] ?? j}');

    MeterRecord meterOf(Map<String, dynamic> j) => MeterRecord.fromJson(
        {...Map<String, dynamic>.from((j['meter'] as Map)['doc'] as Map), 'password': ''});

    try {
      p
        ..running = true
        ..total = count * 12
        ..done = 0
        ..requests = 0
        ..error = null
        ..report = null
        ..startedAt = DateTime.now()
        ..stage = 'تجهيز';
      final storeRow = await pool.execute('SELECT doc::text FROM store_settings WHERE id = 1');
      final store0 = DawadiyaStore.fromJson(jsonDecode(storeRow.first[0] as String) as Map<String, dynamic>);
      final owner = await mint('owner', store0.adminUsername, store0.adminDisplayName);
      if (store0.defaultUnitPrice <= 0) {
        final (s, j) = await cmd(owner, 'set_unit_price', {'price': 150});
        if (s != 200) fail('سعر الوحدة', s, j);
      }
      final startN = 90001 +
          ((await pool.execute('SELECT count(*) FROM meters')).first[0] as int);
      final months = [for (var i = 0; i < 12; i++) '${kArabicMonthNames[i]} $year'];
      const zones = ['الشمالية', 'الجنوبية', 'الشرقية', 'الغربية', 'الوسطى'];

      // ملف كل عميل: ملتزم 40%، متأخر 35% (آخر 3-5 شهور بدون سداد)،
      // جزئي 15%، يدفع زيادة للمحفظة 10%
      final meters = <({String id, String number, String name, String profile, int lateFrom})>[];
      final reading = <String, double>{};
      p.stage = 'إضافة العدادات';
      for (var i = 0; i < count; i += parallel) {
        await Future.wait([
          for (var k = i; k < min(i + parallel, count); k++)
            () async {
              final number = '${startN + k}';
              final r = k % 20;
              final profile = r < 8 ? 'ملتزم' : r < 15 ? 'متأخر' : r < 18 ? 'جزئي' : 'زيادة';
              final id = 'DEMO-$number';
              final start = (100 + rnd.nextInt(900)).toDouble();
              final opening = k % 5 == 0 ? (1000 + rnd.nextInt(19000)).toDouble() : 0.0;
              final (s, j) = await cmd(owner, 'create_meter', {
                'id': id,
                'meterNumber': number,
                'clientName': 'عميل تجريبي $number',
                'zoneName': zones[k % zones.length],
                'squareName': 'مربع ${1 + (k ~/ zones.length) % 8}',
                'password': '246810',
                'previousReading': start,
                'readingMonth': months.first,
                if (opening > 0) 'openingBalance': opening,
              });
              if (s != 200) fail('إضافة عداد $number', s, j);
              reading[id] = start;
              meters.add((
                id: id,
                number: number,
                name: 'عميل تجريبي $number',
                profile: profile,
                lateFrom: profile == 'متأخر' ? 12 - (3 + rnd.nextInt(3)) : 99,
              ));
            }(),
        ]);
      }
      meters.sort((a, b) => a.number.compareTo(b.number));

      var cashH = 0;
      var depositsH = 0;
      var walletPaidH = 0;
      var expensesH = 0;
      var readings = 0;
      var invoices = 0;
      final byProfile = <String, int>{};
      for (final m in meters) {
        byProfile[m.profile] = (byProfile[m.profile] ?? 0) + 1;
      }

      for (var mi = 0; mi < 12; mi++) {
        final month = months[mi];
        p.stage = 'شهر $month';
        for (var i = 0; i < meters.length; i += parallel) {
          await Future.wait([
            for (final m in meters.sublist(i, min(i + parallel, meters.length)))
              () async {
                final cons = (5 + rnd.nextInt(40)) + (rnd.nextBool() ? 0.5 : 0);
                final newR = reading[m.id]! + cons;
                var (s, j) = await cmd(owner, 'record_reading',
                    {'meterId': m.id, 'month': month, 'reading': newR});
                if (s != 200) fail('قراءة ${m.number} $month', s, j);
                reading[m.id] = newR;
                readings++;
                invoices++;
                final billH = riyalsToHalalas(meterOf(j).amountForMonth(month));
                int payH = 0;
                switch (m.profile) {
                  case 'ملتزم':
                    payH = billH;
                  case 'متأخر':
                    payH = mi < m.lateFrom ? billH : (rnd.nextInt(4) == 0 ? billH ~/ 3 : 0);
                  case 'جزئي':
                    payH = (billH * (0.5 + rnd.nextDouble() * 0.3)).round();
                  case 'زيادة':
                    payH = billH + 2000 + rnd.nextInt(8000);
                }
                if (payH > 0) {
                  (s, j) = await cmd(owner, 'pay',
                      {'meterId': m.id, 'amount': payH / 100, 'month': month, 'method': 'cash'});
                  if (s != 200) fail('سداد ${m.number} $month', s, j);
                  cashH += payH;
                }
                p.done++;
              }(),
          ]);
        }
        // صيانة الشهر
        for (var k = 0; k < 3; k++) {
          final amt = 5000 + rnd.nextInt(500000);
          final (s, j) = await cmd(owner, 'save_expense', {
            'expense': MaintenanceExpense(
              id: 'DEMO-EXP-$year-$mi-$k-$startN',
              itemName: ['مضخة', 'خط مياه', 'عداد', 'خزان', 'محبس'][rnd.nextInt(5)],
              amount: amt / 100,
              monthKey: month,
              createdAt: '$year',
              performedBy: 'فني ${k + 1}',
            ).toJson(),
          });
          if (s != 200) fail('مصروف صيانة', s, j);
          expensesH += amt;
        }
      }

      // المحفظة: عملاء يشحنون، المسؤول يعتمد، والعميل يسدد من محفظته
      p.stage = 'المحافظ';
      final depositors = meters.where((m) => m.profile == 'متأخر').take(max(3, count ~/ 20)).toList();
      var walletClients = 0;
      for (final m in depositors) {
        final cl = await mint('client', m.number, m.name, meterId: m.id);
        var (s, j) = await cmd(cl, 'change_password', {'oldPassword': '246810', 'newPassword': 'dm-${m.number}x'});
        if (s != 200) fail('كلمة عميل ${m.number}', s, j);
        final amtH = 20000 + rnd.nextInt(40000);
        final depId = 'DEMO-DEP-${m.number}';
        (s, j) = await cmd(cl, 'submit_deposit',
            {'id': depId, 'amount': amtH / 100, 'channel': 'الكريمي', 'receiptLabel': 'TX-${m.number}'});
        if (s != 200) fail('شحن محفظة ${m.number}', s, j);
        (s, j) = await cmd(owner, 'confirm_deposit', {'depositId': depId});
        if (s != 200) fail('اعتماد شحن ${m.number}', s, j);
        depositsH += amtH;
        final mm = await _meterDoc(m.id);
        final useH = min(riyalsToHalalas(mm.walletBalance), riyalsToHalalas(mm.totalUnpaidAmount));
        if (useH > 0) {
          (s, j) = await cmd(cl, 'pay', {'meterId': m.id, 'amount': useH / 100, 'fromWallet': true});
          if (s != 200) fail('سداد من المحفظة ${m.number}', s, j);
          walletPaidH += useH;
        }
        walletClients++;
      }

      // ------------------------------------------------ الفحص
      p.stage = 'فحص الحسابات';
      final problems = <String>[];
      final rows = await pool.execute("SELECT doc::text FROM meters WHERE id LIKE 'DEMO-%'");
      final all = [
        for (final r in rows)
          MeterRecord.fromJson(jsonDecode(r[0] as String) as Map<String, dynamic>)
      ].where((m) {
        final n = int.tryParse(m.meterNumber);
        return n != null && n >= startN && n < startN + count;
      }).toList();
      if (all.length != count) problems.add('عدد العدادات ${all.length} بدل $count');

      // أرقام الفواتير: كلها موجودة، ما تتكرر، ومتسلسلة
      final nums = <int>[];
      for (final m in all) {
        for (final month in months) {
          final v = int.tryParse(m.monthInvoiceNumbers[month] ?? '');
          if (v == null) {
            problems.add('فاتورة بدون رقم: ${m.meterNumber} $month');
          } else {
            nums.add(v);
          }
        }
      }
      nums.sort();
      final unique = nums.toSet().length;
      if (unique != nums.length) problems.add('أرقام فواتير مكررة: ${nums.length - unique}');
      var gaps = 0;
      for (var i = 1; i < nums.length; i++) {
        if (nums[i] - nums[i - 1] != 1) gaps++;
      }
      if (gaps > 0) problems.add('فجوات في تسلسل أرقام الفواتير: $gaps');

      // الفلوس بالهللة: كل عداد = المفوتر + المتأخرات القديمة = المدفوع + المتبقي
      var collectedH = 0;
      var walletH = 0;
      var unpaidH = 0;
      var late3 = 0;
      for (final m in all) {
        var billedH = riyalsToHalalas(m.openingBalance);
        for (final month in months) {
          billedH += riyalsToHalalas(m.amountForMonth(month));
        }
        final paid = riyalsToHalalas(m.totalPaidAmount) + riyalsToHalalas(m.openingPaid);
        final unpaid = riyalsToHalalas(m.totalUnpaidAmount);
        if (billedH != paid + unpaid) {
          problems.add('حساب العداد ${m.meterNumber}: مفوتر ${halalasToRiyalsText(billedH)} ≠ '
              'مدفوع ${halalasToRiyalsText(paid)} + متبقي ${halalasToRiyalsText(unpaid)}');
        }
        if (riyalsToHalalas(m.walletBalance) < 0) problems.add('محفظة بالسالب: ${m.meterNumber}');
        collectedH += paid;
        walletH += riyalsToHalalas(m.walletBalance);
        unpaidH += unpaid;
        var lateMonths = 0;
        for (final month in months) {
          if (m.remainingForMonth(month) > 0.009) lateMonths++;
        }
        if (lateMonths >= 3) late3++;
      }
      // كل ريال دخل (نقد + شحن معتمد) = مسدد + باقي في المحافظ
      if (collectedH + walletH != cashH + depositsH) {
        problems.add('الفلوس الداخلة ${halalasToRiyalsText(cashH + depositsH)} ≠ '
            'المسدد ${halalasToRiyalsText(collectedH)} + المحافظ ${halalasToRiyalsText(walletH)}');
      }
      // مصروفات الصيانة
      final st = await pool.execute('SELECT doc::text FROM store_settings WHERE id = 1');
      final store = DawadiyaStore.fromJson(jsonDecode(st.first[0] as String) as Map<String, dynamic>);
      var expH = 0;
      for (final e in store.maintenanceExpenses) {
        if (e.id.startsWith('DEMO-EXP-$year-') && e.id.endsWith('-$startN')) {
          expH += riyalsToHalalas(e.amount);
        }
      }
      if (expH != expensesH) {
        problems.add('مصروفات الصيانة ${halalasToRiyalsText(expH)} بدل ${halalasToRiyalsText(expensesH)}');
      }
      final broken = await verifyEventChain(pool);
      if (broken != null) problems.add('سجل العمليات انكسر عند $broken');

      watch.stop();
      final report = {
        'meters': all.length,
        'months': 12,
        'readings': readings,
        'invoices': invoices,
        'invoiceFrom': nums.isEmpty ? 0 : nums.first,
        'invoiceTo': nums.isEmpty ? 0 : nums.last,
        'profiles': byProfile,
        'late3': late3,
        'walletClients': walletClients,
        'cash': halalasToRiyalsText(cashH),
        'deposits': halalasToRiyalsText(depositsH),
        'walletPaid': halalasToRiyalsText(walletPaidH),
        'collected': halalasToRiyalsText(collectedH),
        'wallets': halalasToRiyalsText(walletH),
        'unpaid': halalasToRiyalsText(unpaidH),
        'expenses': halalasToRiyalsText(expensesH),
        'requests': p.requests,
        'seconds': watch.elapsed.inSeconds,
        'msPerRequest': p.requests == 0 ? 0 : watch.elapsedMilliseconds ~/ p.requests,
        'problems': problems,
      };
      p
        ..report = report
        ..stage = problems.isEmpty ? 'خلص ✅' : 'خلص مع ملاحظات';
      return report;
    } catch (e) {
      p
        ..error = '$e'
        ..stage = 'توقف';
      rethrow;
    } finally {
      p.running = false;
      for (final sid in sessions) {
        await pool.execute(Sql.named('UPDATE sessions SET revoked = true WHERE id = @id'),
            parameters: {'id': sid});
      }
      _bumpChanges();
    }
  }

  Future<MeterRecord> _meterDoc(String id) async {
    final r = await pool.execute(Sql.named('SELECT doc::text FROM meters WHERE id = @id'),
        parameters: {'id': id});
    return MeterRecord.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
  }
}
