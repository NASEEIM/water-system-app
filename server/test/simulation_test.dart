// محاكاة سنة كاملة للمشروع على السيرفر الحقيقي وقاعدة PostgreSQL حقيقية:
// 50 عميل × 12 شهر: قراءات، سداد كامل/جزئي/زائد/بدون، متأخرات، تغيير سعر،
// رسوم، تبديل عداد، أرشفة، إيداعات، مصروفات صيانة، تكرار العمليات،
// عمليات متزامنة، وصلاحيات. في النهاية نتأكد إن ولا هللة ضاعت ونطبع تقرير.

import 'dart:convert';
import 'dart:math';

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

late Pool<void> pool;
late Handler handler;

var _op = 0;
String op() => 'sim-${DateTime.now().microsecondsSinceEpoch}-${_op++}';

int ops = 0; // كل طلب للسيرفر
final issues = <String>[];
final checks = <String, int>{}; // اسم الفحص ← عدد مرات نجاحه

void ok(String name) => checks[name] = (checks[name] ?? 0) + 1;
void check(bool cond, String name, String detail) {
  if (cond) {
    ok(name);
  } else {
    issues.add('$name: $detail');
  }
}

Future<(int, Map<String, dynamic>)> call(String method, String path,
    {Map<String, dynamic>? body, String? token}) async {
  ops++;
  final res = await handler(Request(
    method,
    Uri.parse('http://localhost$path'),
    body: body == null ? null : jsonEncode(body),
    headers: {
      'content-type': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
    },
  ));
  return (res.statusCode, jsonDecode(await res.readAsString()) as Map<String, dynamic>);
}

Future<String> login(Map<String, dynamic> body) async {
  final (s, j) = await call('POST', '/api/auth/login', body: body);
  if (s != 200) throw StateError('login failed $s $j');
  return j['token'] as String;
}

Future<(int, Map<String, dynamic>)> cmd(String token, String type, Map<String, dynamic> body,
        {String? opId}) =>
    call('POST', '/api/commands/$type', token: token, body: {'opId': opId ?? op(), ...body});

int hh(num v) => riyalsToHalalas(v);
String rs(int h) => '${halalasToRiyalsText(h)} ر.ي';
double r2(num v) => double.parse(v.toStringAsFixed(2));

class Sim {
  final String id;
  final String number;
  final String name;
  double reading;
  final int openingH;
  final Map<String, int> expectedBillH = {};
  final Map<String, double> priceUsed = {};
  String? replacedFrom; // بعد تبديل العداد نفحص الثوابت فقط
  bool archived = false;
  Sim(this.id, this.number, this.name, this.reading, this.openingH);
}

void main() {
  setUpAll(() async {
    pool = openPool(DbConfig.fromEnv(), maxConnections: 16);
    await pool.execute('DROP SCHEMA public CASCADE');
    await pool.execute('CREATE SCHEMA public');
    await DawadiyaApi.bootstrap(pool, ownerPassword: 'owner-pass', seedTestAccounts: true);
    final r = await pool.execute('SELECT doc::text FROM store_settings WHERE id = 1');
    final store = DawadiyaStore.fromJson(jsonDecode(r.first[0] as String) as Map<String, dynamic>);
    store.staffAccounts.add(StaffAccount(
        name: 'علي المحصل', employeeNumber: '1', username: 'ali',
        password: PasswordSecurityUtil.hashPassword('5555'), phone: '777000111', passwordChanged: true));
    await pool.execute(Sql.named('UPDATE store_settings SET doc = @d::jsonb WHERE id = 1'),
        parameters: {'d': jsonEncode(store.toJson()..['meters'] = [])});
    handler = DawadiyaApi(pool, TokenSigner('sim-secret-sim-secret-sim-secret-12345')).handler;
  });

  tearDownAll(() async => pool.close());

  test('محاكاة سنة كاملة: أكثر من 1000 عملية بدون ضياع هللة', () async {
    final rnd = Random(2026);
    final owner = await login({'type': 'admin', 'username': 'owner', 'password': 'owner-pass'});
    final admin = await login({'type': 'admin', 'username': 'admin', 'password': '1234'});
    final staff = await login({'type': 'staff', 'username': 'ali', 'password': '5555'});

    final months = [for (var i = 0; i < 12; i++) '${kArabicMonthNames[i]} 2026'];

    // دفتر الفلوس المستقل (ما نعتمد على حسابات السيرفر)
    var cashPaidH = 0; // سداد نقدي (مو من المحفظة)
    var depositsH = 0; // إيداعات معتمدة دخلت المحافظ
    var cancelledH = 0; // سداد أُلغي ورجع
    var walletPaidH = 0;
    final expensesH = <String, int>{}; // رقم المصروف ← المبلغ
    final expenseMonth = <String, String>{};
    final stats = <String, int>{};
    void stat(String k, [int n = 1]) => stats[k] = (stats[k] ?? 0) + n;

    // ---------------------------------------------------- إعداد
    var price = 150.0;
    var (s, j) = await cmd(admin, 'set_unit_price', {'price': price});
    check(s == 200, 'سعر الوحدة', '$s $j');

    final sims = <Sim>[];
    for (var i = 0; i < 50; i++) {
      final number = '${2001 + i}';
      final start = (100 + rnd.nextInt(900)).toDouble();
      final openingH = i % 5 == 0 ? hh(1000.50 + i) : 0;
      final id = 'M-sim-$number';
      (s, j) = await cmd(admin, 'create_meter', {
        'id': id,
        'meterNumber': number,
        'clientName': 'عميل $number',
        'zoneName': ['الوسطى', 'الشمالية', 'الجنوبية'][i % 3],
        'password': PasswordSecurityUtil.hashPassword('4321'),
        'previousReading': start,
        'readingMonth': months.first,
        if (openingH > 0) 'openingBalance': openingH / 100,
      });
      check(s == 200, 'إضافة عداد', '$number → $s $j');
      sims.add(Sim(id, number, 'عميل $number', start, openingH));
      stat('عدادات');
    }
    // تكرار رقم عداد مرفوض
    (s, _) = await cmd(admin, 'create_meter',
        {'meterNumber': '2001', 'clientName': 'مكرر', 'password': '5799'});
    check(s == 409, 'رفض رقم عداد مكرر', 'status $s');

    Future<Map<String, dynamic>> doc(String id) async {
      final (s, j) = await call('GET', '/api/meters/$id', token: admin);
      if (s != 200) throw StateError('meter $id $s $j');
      return Map<String, dynamic>.from(j['meter'] as Map);
    }

    // ---------------------------------------------------- 12 شهر
    for (var mi = 0; mi < 12; mi++) {
      final month = months[mi];
      if (mi == 6) {
        price = 175.5; // تغيير السعر من يوليو
        (s, j) = await cmd(admin, 'set_unit_price', {'price': price});
        check(s == 200, 'تغيير سعر الوحدة في نص السنة', '$s $j');
        stat('تغيير سعر');
      }

      for (final m in sims) {
        if (m.archived) continue;
        // تبديل العداد في سبتمبر لثلاثة عملاء
        if (mi == 8 && sims.indexOf(m) % 17 == 3) {
          (s, j) = await cmd(admin, 'replace_meter', {
            'meterId': m.id,
            'fromMonth': month,
            'newDeviceSerial': 'NEW-${m.number}',
            'startReading': 0,
            'oldFinalReading': m.reading,
          });
          check(s == 200, 'تبديل عداد', '${m.number} → $s $j');
          if (s == 200) {
            m.replacedFrom = month;
            m.reading = 0;
            stat('تبديل عداد');
          }
        }

        // قراءة أقل من السابقة: لازم ترفض
        if (rnd.nextInt(20) == 0 && m.reading > 5) {
          (s, _) = await cmd(admin, 'record_reading',
              {'meterId': m.id, 'month': month, 'reading': m.reading - 5});
          check(s == 409, 'رفض قراءة أقل من السابقة', '${m.number} $month → $s');
          stat('محاولات خاطئة مرفوضة');
        }

        final cons = (5 + rnd.nextInt(40)) + (rnd.nextBool() ? 0.5 : 0);
        final newReading = m.reading + cons;
        final who = rnd.nextBool() ? staff : admin;
        (s, j) = await cmd(who, 'record_reading',
            {'meterId': m.id, 'month': month, 'reading': newReading});
        check(s == 200, 'تسجيل قراءة', '${m.number} $month → $s $j');
        if (s != 200) continue;
        stat('قراءات');
        if (m.replacedFrom == null) {
          m.expectedBillH[month] = hh(r2(cons * price));
          m.priceUsed[month] = price;
        }
        m.reading = newReading;

        // رسوم اشتراك/أخرى لبعض الشهور
        if (rnd.nextInt(10) == 0) {
          final sub = 500.0;
          final other = r2(rnd.nextInt(25000) / 100);
          (s, j) = await cmd(admin, 'set_month_fees',
              {'meterId': m.id, 'month': month, 'sub': sub, 'other': other});
          check(s == 200, 'رسوم شهر', '${m.number} $month → $s $j');
          if (s == 200 && m.replacedFrom == null) {
            m.expectedBillH[month] = m.expectedBillH[month]! + hh(sub) + hh(other);
          }
          stat('رسوم');
        }

        // السداد
        final d = await doc(m.id);
        final bill = MeterRecord.fromJson({...d, 'password': ''}).amountForMonth(month);
        final billH = hh(bill);
        final kind = rnd.nextInt(100);
        int? payH;
        String? prefer = month;
        if (kind < 45) {
          payH = billH; // كامل
          stat('سداد كامل');
        } else if (kind < 65) {
          payH = (billH * (0.4 + rnd.nextDouble() * 0.3)).round(); // جزئي
          stat('سداد جزئي');
        } else if (kind < 80) {
          stat('بدون سداد (متأخرات)');
        } else if (kind < 90) {
          payH = billH + 5025; // زائد → المحفظة
          stat('سداد زائد للمحفظة');
        } else {
          payH = 10000 + rnd.nextInt(90000); // مبلغ مقطوع بدون شهر → الأقدم أولاً
          prefer = null;
          stat('سداد مبلغ مقطوع');
        }
        if (payH != null && payH > 0) {
          final body = {
            'meterId': m.id,
            'amount': payH / 100,
            if (prefer != null) 'month': prefer,
            'method': 'cash',
          };
          final opId = op();
          (s, j) = await cmd(admin, 'pay', body, opId: opId);
          check(s == 200, 'سداد', '${m.number} $month ${rs(payH)} → $s $j');
          if (s == 200) cashPaidH += payH;
          // نفس العملية مرة ثانية (مثل انقطاع النت): لازم ما تنحسب مرتين
          if (rnd.nextInt(8) == 0) {
            final (s2, j2) = await cmd(admin, 'pay', body, opId: opId);
            check(s2 == 200 && j2['replayed'] == true, 'تكرار نفس العملية لا يُحسب مرتين',
                '${m.number} → $s2 $j2');
            stat('عمليات مكررة');
          }
        }

        // موظف يحاول يسدد: ممنوع
        if (rnd.nextInt(25) == 0) {
          (s, _) = await cmd(staff, 'pay', {'meterId': m.id, 'amount': 10});
          check(s == 403, 'الموظف ممنوع من السداد', 'status $s');
          stat('محاولات خاطئة مرفوضة');
        }
        // قراءة شهر عليه دفعات: مقفلة
        if (rnd.nextInt(25) == 0 && payH != null) {
          (s, _) = await cmd(admin, 'record_reading',
              {'meterId': m.id, 'month': month, 'reading': newReading + 1});
          check(s == 409, 'قراءة الشهر المدفوع مقفلة', '${m.number} $month → $s');
          stat('محاولات خاطئة مرفوضة');
        }
      }

      // مصروفات صيانة الشهر (2-5)، وبعضها من المالك وبعضها من المسؤول
      final n = 2 + rnd.nextInt(4);
      for (var k = 0; k < n; k++) {
        final id = 'EXP-sim-$mi-$k';
        final amt = 1000 + rnd.nextInt(800000); // بالهللة
        (s, j) = await cmd(k.isEven ? admin : owner, 'save_expense', {
          'expense': MaintenanceExpense(
            id: id,
            itemName: ['مضخة', 'خط مياه', 'عداد', 'خزان', 'محبس'][rnd.nextInt(5)],
            amount: amt / 100,
            monthKey: month,
            createdAt: '2026',
            performedBy: 'فني ${k + 1}',
          ).toJson(),
        });
        check(s == 200, 'إضافة مصروف صيانة', '$id → $s $j');
        if (s == 200) {
          expensesH[id] = amt;
          expenseMonth[id] = month;
          stat('مصروفات صيانة');
        }
      }
      // تعديل مصروف وحذف مصروف
      if (mi % 3 == 1) {
        final id = 'EXP-sim-$mi-0';
        (s, j) = await cmd(admin, 'save_expense', {
          'expense': MaintenanceExpense(
                  id: id, itemName: 'مضخة (معدّل)', amount: 2500.75, monthKey: month, createdAt: '2026')
              .toJson(),
        });
        check(s == 200, 'تعديل مصروف', '$s $j');
        if (s == 200) expensesH[id] = 250075;
        stat('تعديل مصروف');
      }
      if (mi % 4 == 2) {
        final id = 'EXP-sim-$mi-1';
        (s, j) = await cmd(owner, 'delete_expense', {'id': id});
        check(s == 200, 'حذف مصروف', '$s $j');
        if (s == 200) {
          expensesH.remove(id);
          expenseMonth.remove(id);
        }
        stat('حذف مصروف');
      }
    }

    // مصروف بمبلغ غلط أو بدون اسم أو من موظف: مرفوض
    for (final bad in [
      {'id': 'EXP-bad-1', 'itemName': 'x', 'amount': -5, 'monthKey': months[0], 'createdAt': ''},
      {'id': 'EXP-bad-2', 'itemName': '', 'amount': 50, 'monthKey': months[0], 'createdAt': ''},
      {'id': 'EXP-bad-3', 'itemName': 'x', 'amount': 10.123, 'monthKey': months[0], 'createdAt': ''},
    ]) {
      (s, _) = await cmd(admin, 'save_expense', {'expense': bad});
      check(s == 400, 'رفض مصروف غير صحيح', '${bad['id']} → $s');
    }
    (s, _) = await cmd(staff, 'save_expense', {
      'expense': {'id': 'EXP-staff', 'itemName': 'x', 'amount': 5, 'monthKey': months[0], 'createdAt': ''}
    });
    check(s == 403, 'الموظف ممنوع من المصروفات', 'status $s');
    (s, _) = await cmd(admin, 'delete_expense', {'id': 'EXP-not-there'});
    check(s == 404, 'حذف مصروف غير موجود', 'status $s');

    // جوالين يضيفون مصروفات بنفس اللحظة: ولا واحد يمسح الثاني
    final race = await Future.wait([
      for (var k = 0; k < 30; k++)
        cmd(k.isEven ? admin : owner, 'save_expense', {
          'expense': MaintenanceExpense(
                  id: 'EXP-race-$k', itemName: 'سباق $k', amount: 100.25, monthKey: months[11], createdAt: '2026')
              .toJson(),
        }),
    ]);
    for (var k = 0; k < 30; k++) {
      check(race[k].$1 == 200, 'مصروفات متزامنة من جوالين', 'EXP-race-$k → ${race[k].$1}');
      if (race[k].$1 == 200) {
        expensesH['EXP-race-$k'] = 10025;
        expenseMonth['EXP-race-$k'] = months[11];
      }
    }
    stat('مصروفات متزامنة', 30);

    // 20 دفعة بنفس اللحظة على نفس العداد
    final hot = sims[1];
    final before = MeterRecord.fromJson({...await doc(hot.id), 'password': ''});
    final hotBefore = hh(before.totalPaidAmount) + hh(before.openingPaid) + hh(before.walletBalance);
    final par = await Future.wait([
      for (var k = 0; k < 20; k++)
        cmd(admin, 'pay', {'meterId': hot.id, 'amount': 12.34, 'method': 'cash'}),
    ]);
    var parOk = 0;
    for (final p in par) {
      if (p.$1 == 200) parOk++;
    }
    check(parOk == 20, 'دفعات متزامنة على نفس العداد', 'نجح $parOk من 20');
    cashPaidH += parOk * 1234;
    final after = MeterRecord.fromJson({...await doc(hot.id), 'password': ''});
    final hotAfter = hh(after.totalPaidAmount) + hh(after.openingPaid) + hh(after.walletBalance);
    check(hotAfter - hotBefore == parOk * 1234, 'الدفعات المتزامنة كلها انحسبت',
        'الفرق ${rs(hotAfter - hotBefore)} المتوقع ${rs(parOk * 1234)}');
    stat('دفعات متزامنة', 20);

    // نفس العملية تنرسل مرتين بنفس اللحظة
    final dupId = op();
    final dup = await Future.wait([
      cmd(admin, 'pay', {'meterId': sims[2].id, 'amount': 77.77, 'method': 'cash'}, opId: dupId),
      cmd(admin, 'pay', {'meterId': sims[2].id, 'amount': 77.77, 'method': 'cash'}, opId: dupId),
    ]);
    final applied = dup.where((d) => d.$1 == 200 && d.$2['replayed'] == false).length;
    check(applied == 1, 'نفس العملية مرتين بنفس اللحظة تنحسب مرة', 'انحسبت $applied');
    cashPaidH += 7777 * applied;

    // ---------------------------------------------------- إيداعات العملاء
    for (var i = 0; i < 12; i++) {
      final m = sims[10 + i];
      final client = await login({
        'type': 'client', 'meterNumber': m.number, 'clientName': m.name, 'password': '4321'});
      // أول دخول بكلمة مؤقتة: أي عملية مرفوضة لين يغيّرها
      (s, _) = await cmd(client, 'submit_deposit',
          {'id': 'DEP-early-$i', 'amount': 10, 'channel': 'x', 'receiptLabel': 'x'});
      check(s == 403, 'الكلمة المؤقتة تمنع العمليات لين تتغير', 'status $s');
      (s, j) = await cmd(client, 'change_password', {'oldPassword': '4321', 'newPassword': 'cl$i-9x7'});
      check(s == 200, 'العميل يغيّر كلمته المؤقتة', '$s $j');
      final amtH = 20000 + rnd.nextInt(30000);
      (s, j) = await cmd(client, 'submit_deposit', {
        'id': 'DEP-sim-$i',
        'amount': amtH / 100,
        'channel': 'الكريمي',
        'receiptLabel': 'TX-$i',
      });
      check(s == 200, 'العميل يرفع إيداع', '$s $j');
      stat('إيداعات مرفوعة');
      final approve = i % 4 != 3;
      (s, j) = await cmd(admin, approve ? 'confirm_deposit' : 'reject_deposit',
          {'depositId': 'DEP-sim-$i', if (!approve) 'note': 'الإيصال غير واضح'});
      check(s == 200, approve ? 'اعتماد إيداع' : 'رفض إيداع', '$s $j');
      if (s == 200 && approve) depositsH += amtH;
      stat(approve ? 'إيداعات معتمدة' : 'إيداعات مرفوضة');
      // اعتماد نفس الطلب مرة ثانية: مرفوض
      (s, _) = await cmd(admin, 'confirm_deposit', {'depositId': 'DEP-sim-$i'});
      check(s == 409, 'الإيداع لا يُعتمد مرتين', 'status $s');

      if (approve) {
        // العميل يسدد من محفظته
        final dd = MeterRecord.fromJson({...await doc(m.id), 'password': ''});
        final wH = hh(dd.walletBalance);
        final dueH = hh(dd.totalUnpaidAmount);
        final useH = min(wH, dueH);
        if (useH > 0) {
          (s, j) = await cmd(client, 'pay', {'meterId': m.id, 'amount': useH / 100, 'fromWallet': true});
          check(s == 200, 'العميل يسدد من محفظته', '$s $j');
          if (s == 200) walletPaidH += useH;
          stat('سداد من المحفظة');
        }
        // أكثر من رصيده: مرفوض
        (s, _) = await cmd(client, 'pay',
            {'meterId': m.id, 'amount': (wH - useH) / 100 + 1000, 'fromWallet': true});
        check(s == 409, 'السداد أكثر من رصيد المحفظة مرفوض', 'status $s');
      }
      // العميل يحاول يعدّل عداد غيره
      (s, _) = await cmd(client, 'patch_meter',
          {'meterId': sims[0].id, 'fields': {'phone': '700000000'}});
      check(s == 403, 'العميل ممنوع من عداد غيره', 'status $s');
      // العميل يحاول يسدد نقداً بدون محفظة
      (s, _) = await cmd(client, 'pay', {'meterId': m.id, 'amount': 5});
      check(s == 403, 'العميل ما يسدد إلا من محفظته', 'status $s');
    }

    // ---------------------------------------------------- إلغاء سداد شهر (المالك)
    for (final m in sims.take(40)) {
      if (stats['إلغاء سداد'] != null && stats['إلغاء سداد']! >= 4) break;
      final d = await doc(m.id);
      final rec = MeterRecord.fromJson({...d, 'password': ''});
      final month = months[3];
      final pays = rec.monthPayments[month];
      if (pays == null || pays.isEmpty) continue;
      var cash = 0;
      var wcH = 0;
      for (final p in pays) {
        num g(String k) => (p[k] is num) ? p[k] as num : 0;
        cash += hh(g('amt')) - hh(g('wd')) + hh(g('wc'));
        wcH += hh(g('wc'));
      }
      if (wcH > hh(rec.walletBalance)) continue; // استخدم الزيادة: الإلغاء مرفوض
      (s, j) = await cmd(staff, 'cancel_month_payments', {'meterId': m.id, 'month': month});
      check(s == 403, 'الموظف ممنوع من إلغاء السداد', 'status $s');
      // المسؤول والمالك يلغون مباشرة (بالتناوب)
      (s, j) = await cmd(cancelledH.isEven ? admin : owner, 'cancel_month_payments',
          {'meterId': m.id, 'month': month});
      check(s == 200, 'إلغاء سداد شهر', '$s $j');
      if (s == 200) {
        cancelledH += cash;
        stat('إلغاء سداد');
      }
    }

    // ---------------------------------------------------- أرشفة واستعادة
    for (final m in sims.sublist(45, 48)) {
      (s, _) = await cmd(staff, 'archive_meter', {'meterId': m.id});
      check(s == 403, 'الموظف ممنوع من الأرشفة', 'status $s');
      (s, j) = await cmd(admin, 'archive_meter', {'meterId': m.id});
      check(s == 200, 'المسؤول يؤرشف', '$s $j');
      m.archived = true;
      stat('أرشفة');
      (s, _) = await cmd(staff, 'record_reading',
          {'meterId': m.id, 'month': StaffAssistantData.currentMonth(), 'reading': 999999});
      check(s == 409 || s == 404, 'القراءة على عداد مؤرشف مرفوضة', 'status $s');
    }
    (s, _) = await cmd(staff, 'restore_meter', {'meterId': sims[45].id});
    check(s == 403, 'الموظف ممنوع من الاسترجاع', 'status $s');
    (s, j) = await cmd(admin, 'restore_meter', {'meterId': sims[45].id});
    check(s == 200, 'المسؤول يستعيد عداد', '$s $j');
    sims[45].archived = false;
    stat('استعادة');

    // ---------------------------------------------------- الفحص النهائي
    final (ms, mj) = await call('GET', '/api/meters', token: admin);
    expect(ms, 200);
    final meters = [
      for (final e in (mj['meters'] as List))
        MeterRecord.fromJson({...Map<String, dynamic>.from((e as Map)['doc'] as Map), 'password': ''})
    ];
    check(meters.length == 50, 'عدد العدادات', '${meters.length}');
    final (ss, sj) = await call('GET', '/api/settings', token: admin);
    expect(ss, 200);
    final store = DawadiyaStore.fromJson(Map<String, dynamic>.from(sj['settings'] as Map));

    final byId = {for (final m in meters) m.id: m};
    for (final sim in sims) {
      final m = byId[sim.id]!;
      // الفاتورة = الاستهلاك × سعر شهرها + الرسوم (قبل تبديل العداد)
      for (final e in sim.expectedBillH.entries) {
        final got = hh(m.amountForMonth(e.key));
        check(got == e.value, 'فاتورة الشهر صحيحة',
            '${sim.number} ${e.key}: السيرفر ${rs(got)} المتوقع ${rs(e.value)}');
        check(m.unitPriceForMonth(e.key, 0) == sim.priceUsed[e.key], 'سعر الشهر محفوظ بسعره',
            '${sim.number} ${e.key}: ${m.unitPriceForMonth(e.key, 0)} بدل ${sim.priceUsed[e.key]}');
      }
      // المتأخرات = الفواتير + الرصيد السابق − المدفوع
      final billed = hh(m.totalBilledAmount) + hh(m.openingBalance);
      final paid = hh(m.totalPaidAmount) + hh(m.openingPaid);
      check(hh(m.totalUnpaidAmount) == billed - paid, 'المتأخرات = الفواتير − المدفوع',
          '${sim.number}: متأخرات ${rs(hh(m.totalUnpaidAmount))} بدل ${rs(billed - paid)}');
      check(m.walletBalance >= 0, 'المحفظة ما تصير سالبة', '${sim.number}: ${m.walletBalance}');
      check(paid <= billed, 'ما فيه شهر مدفوع أكثر من فاتورته', '${sim.number}');
      check(m.isArchived == sim.archived, 'حالة الأرشفة', sim.number);
    }

    final fin = ProjectFinance.compute(meters, store.maintenanceExpenses);
    final expectedCash = cashPaidH + depositsH - cancelledH;
    check(fin.cashInHalalas == expectedCash, 'ما ضاعت ولا هللة: كل ما دخل الصندوق',
        'السيرفر ${rs(fin.cashInHalalas)} الدفتر ${rs(expectedCash)}');
    final expTotal = expensesH.values.fold<int>(0, (a, b) => a + b);
    check(fin.expensesHalalas == expTotal, 'مجموع مصروفات الصيانة',
        'السيرفر ${rs(fin.expensesHalalas)} الدفتر ${rs(expTotal)}');
    check(store.maintenanceExpenses.length == expensesH.length, 'عدد المصروفات',
        '${store.maintenanceExpenses.length} بدل ${expensesH.length}');
    check(fin.remainingHalalas == expectedCash - expTotal, 'المتبقي = الدخل − الصيانة',
        '${rs(fin.remainingHalalas)} بدل ${rs(expectedCash - expTotal)}');

    // مجموع الشهور = المجموع الكلي
    var monthsCollected = 0, monthsExp = 0;
    for (final mo in months) {
      final f = ProjectFinance.compute(meters, store.maintenanceExpenses, month: mo);
      monthsCollected += f.collectedHalalas;
      monthsExp += f.expensesHalalas;
    }
    final openingPaidAll = meters.fold<int>(0, (a, m) => a + hh(m.openingPaid));
    check(monthsCollected + openingPaidAll == fin.collectedHalalas, 'مجموع الشهور = المجموع الكلي',
        '${rs(monthsCollected + openingPaidAll)} بدل ${rs(fin.collectedHalalas)}');
    check(monthsExp == fin.expensesHalalas, 'مصروفات الشهور = المصروفات الكلية', '');

    // سجل العمليات ما تلاعب فيه أحد
    final (vs, vj) = await call('GET', '/api/events/verify', token: owner);
    check(vs == 200 && vj['ok'] == true, 'سجل العمليات سليم', '$vs $vj');

    // حذف عداد مؤرشف نهائياً ثم مسح بيانات التجربة: السجل يبقى سليم
    (s, j) = await cmd(owner, 'delete_meter',
        {'meterId': sims[46].id, 'meterNumber': sims[46].number, 'password': 'owner-pass'});
    check(s == 200, 'المالك يحذف عداد مؤرشف نهائياً', '$s $j');
    (s, j) = await cmd(owner, 'wipe_test_data', {'confirm': 'مسح', 'password': 'owner-pass'});
    check(s == 200 && j['meters'] == 49, 'مسح بيانات التجربة', '$s $j');
    final (vs2, vj2) = await call('GET', '/api/events/verify', token: owner);
    check(vs2 == 200 && vj2['ok'] == true, 'السجل سليم بعد الحذف والمسح', '$vs2 $vj2');

    // ---------------------------------------------------- التقرير
    final totalChecks = checks.values.fold<int>(0, (a, b) => a + b);
    final buf = StringBuffer()
      ..writeln('')
      ..writeln('=============== تقرير المحاكاة ===============')
      ..writeln('طلبات للسيرفر: $ops')
      ..writeln('فحوصات ناجحة: $totalChecks')
      ..writeln('مشاكل: ${issues.length}')
      ..writeln('--- العمليات')
      ..writeln([for (final e in stats.entries) '${e.key}: ${e.value}'].join('\n'))
      ..writeln('--- حساب المشروع (كل الشهور)')
      ..writeln('إجمالي الفواتير: ${rs(fin.billedHalalas)}')
      ..writeln('المحصّل من الفواتير: ${rs(fin.collectedHalalas)}')
      ..writeln('أرصدة المحافظ: ${rs(fin.walletHalalas)}')
      ..writeln('كل ما دخل الصندوق: ${rs(fin.cashInHalalas)}')
      ..writeln('كلفة الصيانة (${fin.expenseCount}): ${rs(fin.expensesHalalas)}')
      ..writeln('المتبقي: ${rs(fin.remainingHalalas)}')
      ..writeln('المتأخرات: ${rs(fin.arrearsHalalas)}')
      ..writeln('--- الدفتر المستقل')
      ..writeln('سداد نقدي ${rs(cashPaidH)} + إيداعات ${rs(depositsH)} − ملغى ${rs(cancelledH)} = ${rs(expectedCash)}')
      ..writeln('سداد من المحافظ: ${rs(walletPaidH)}')
      ..writeln('--- كل شهر');
    for (final mo in months) {
      final f = ProjectFinance.compute(meters, store.maintenanceExpenses, month: mo);
      buf.writeln('$mo | دخل ${rs(f.collectedHalalas)} | صيانة ${rs(f.expensesHalalas)} | '
          'متبقي ${rs(f.remainingHalalas)} | متأخر ${rs(f.arrearsHalalas)}');
    }
    buf.writeln('--- الفحوصات');
    for (final e in checks.entries) {
      buf.writeln('✅ ${e.key} × ${e.value}');
    }
    if (issues.isNotEmpty) {
      buf.writeln('--- المشاكل (أول 40)');
      for (final i in issues.take(40)) {
        buf.writeln('❌ $i');
      }
    }
    buf.writeln('==============================================');
    // ignore: avoid_print
    print(buf);

    expect(ops, greaterThan(1000));
    expect(issues, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 15)));
}
