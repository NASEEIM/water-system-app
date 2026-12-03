import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DawadiyaWaterApp());
}

class DawadiyaWaterApp extends StatelessWidget {
  const DawadiyaWaterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'مشروع الدوادية - نظام إدارة المياه',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0277BD)),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: WelcomeAndLoginScreen(),
      ),
    );
  }
}

enum UserRole { owner, staff, client }

const int kStartYear = 2026;

const List<String> kArabicMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

String formatMonthLabel(int monthIndex1To12, {int year = kStartYear}) {
  final safeIdx = monthIndex1To12.clamp(1, 12) - 1;
  return '${kArabicMonths[safeIdx]} $year';
}

class MonthlyBillingRecord {
  final int year;
  final int monthNumber; // 1..12
  final String monthLabel; // مثال: يناير 2026
  double previousReading;
  double currentReading;
  double unitPriceUsed;
  double paidAmount;
  bool isPaid;
  String paymentDate;
  String notes;

  MonthlyBillingRecord({
    this.year = kStartYear,
    required this.monthNumber,
    String? monthLabel,
    required this.previousReading,
    required this.currentReading,
    required this.unitPriceUsed,
    required this.paidAmount,
    required this.isPaid,
    this.paymentDate = '',
    this.notes = '',
  }) : monthLabel = monthLabel ?? formatMonthLabel(monthNumber, year: year);

  double get consumption =>
      (currentReading - previousReading) < 0 ? 0 : (currentReading - previousReading);

  double get totalAmount => consumption * unitPriceUsed;

  double get unpaidAmount => (totalAmount - paidAmount).clamp(0, double.infinity);

  Map<String, dynamic> toJson() => {
        'year': year,
        'monthNumber': monthNumber,
        'monthLabel': monthLabel,
        'previousReading': previousReading,
        'currentReading': currentReading,
        'unitPriceUsed': unitPriceUsed,
        'paidAmount': paidAmount,
        'isPaid': isPaid,
        'paymentDate': paymentDate,
        'notes': notes,
      };

  factory MonthlyBillingRecord.fromJson(Map<String, dynamic> json) {
    final mNum = (json['monthNumber'] as num?)?.toInt() ?? 1;
    final yr = (json['year'] as num?)?.toInt() ?? kStartYear;
    return MonthlyBillingRecord(
      year: yr,
      monthNumber: mNum.clamp(1, 12),
      monthLabel: json['monthLabel']?.toString().isNotEmpty == true
          ? json['monthLabel'].toString()
          : formatMonthLabel(mNum, year: yr),
      previousReading: (json['previousReading'] as num?)?.toDouble() ?? 0,
      currentReading: (json['currentReading'] as num?)?.toDouble() ?? 0,
      unitPriceUsed: (json['unitPriceUsed'] as num?)?.toDouble() ?? 3.5,
      paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0,
      isPaid: json['isPaid'] as bool? ?? false,
      paymentDate: json['paymentDate']?.toString() ?? '',
      notes: json['notes']?.toString() ?? '',
    );
  }
}

class MeterAccount {
  final String meterNumber;
  final String meterName;
  final String contactNumber;
  final bool hasWhatsApp;
  double previousReading;
  double currentReading;
  double lastPaymentAmount;
  String lastPaymentDate;
  double remainingBalance;
  final List<String> inboxNotifications;
  final List<MonthlyBillingRecord> monthlyHistory;

  MeterAccount({
    required this.meterNumber,
    required this.meterName,
    this.contactNumber = '',
    required this.hasWhatsApp,
    required this.previousReading,
    required this.currentReading,
    required this.lastPaymentAmount,
    required this.lastPaymentDate,
    required this.remainingBalance,
    List<String>? inboxNotifications,
    List<MonthlyBillingRecord>? monthlyHistory,
  })  : inboxNotifications = inboxNotifications ?? [],
        monthlyHistory = monthlyHistory ?? [];

  double get consumption =>
      (currentReading - previousReading) < 0 ? 0 : (currentReading - previousReading);

  double get unpaidMonthsTotal =>
      monthlyHistory.fold<double>(0, (sum, m) => sum + m.unpaidAmount);

  int get unpaidMonthsCount =>
      monthlyHistory.where((m) => !m.isPaid && m.unpaidAmount > 0).length;

  Map<String, dynamic> toJson() => {
        'meterNumber': meterNumber,
        'meterName': meterName,
        'contactNumber': contactNumber,
        'hasWhatsApp': hasWhatsApp,
        'previousReading': previousReading,
        'currentReading': currentReading,
        'lastPaymentAmount': lastPaymentAmount,
        'lastPaymentDate': lastPaymentDate,
        'remainingBalance': remainingBalance,
        'inboxNotifications': inboxNotifications,
        'monthlyHistory': monthlyHistory.map((e) => e.toJson()).toList(),
      };

  factory MeterAccount.fromJson(Map<String, dynamic> json) {
    final rawInbox = json['inboxNotifications'] as List<dynamic>? ?? [];
    final rawHistory = json['monthlyHistory'] as List<dynamic>? ?? [];
    return MeterAccount(
      meterNumber: json['meterNumber']?.toString() ?? '',
      meterName: json['meterName']?.toString() ?? '',
      contactNumber: json['contactNumber']?.toString() ?? '',
      hasWhatsApp: json['hasWhatsApp'] as bool? ?? false,
      previousReading: (json['previousReading'] as num?)?.toDouble() ?? 0,
      currentReading: (json['currentReading'] as num?)?.toDouble() ?? 0,
      lastPaymentAmount: (json['lastPaymentAmount'] as num?)?.toDouble() ?? 0,
      lastPaymentDate: json['lastPaymentDate']?.toString() ?? '',
      remainingBalance: (json['remainingBalance'] as num?)?.toDouble() ?? 0,
      inboxNotifications: rawInbox.map((e) => e.toString()).toList(),
      monthlyHistory: rawHistory
          .map((e) => MonthlyBillingRecord.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }
}

class AuditLogEntry {
  final String timestamp;
  final String actorRole;
  final String actionType;
  final String details;

  AuditLogEntry({
    required this.timestamp,
    required this.actorRole,
    required this.actionType,
    required this.details,
  });

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp,
        'actorRole': actorRole,
        'actionType': actionType,
        'details': details,
      };

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) {
    return AuditLogEntry(
      timestamp: json['timestamp']?.toString() ?? '',
      actorRole: json['actorRole']?.toString() ?? '',
      actionType: json['actionType']?.toString() ?? '',
      details: json['details']?.toString() ?? '',
    );
  }
}

class AppState extends ChangeNotifier {
  static const String _storageKey = 'dawadiya_water_system_v7_state';

  double unitPrice = 3.5;
  bool isInitialized = false;

  Map<UserRole, String> rolePasswords = {
    UserRole.owner: '1234',
    UserRole.staff: '2222',
    UserRole.client: '1111',
  };

  List<MeterAccount> accounts = [];
  List<AuditLogEntry> auditLogs = [];

  AppState() {
    _seedDefaults();
    loadFromLocalStorage();
  }

  void _seedDefaults() {
    unitPrice = 3.5;
    rolePasswords = {
      UserRole.owner: '1234',
      UserRole.staff: '2222',
      UserRole.client: '1111',
    };
    // قائمة العدادات تبدأ فارغة بدون أسماء توضيحية
    accounts = [];
    auditLogs = [
      AuditLogEntry(
        timestamp: '2026-12-03 18:00',
        actorRole: 'المالك',
        actionType: 'تهيئة النظام',
        details: 'بدء النظام من عام $kStartYear بقائمة عدادات فارغة وتفعيل الحفظ المحلي.',
      ),
    ];
  }

  Future<void> loadFromLocalStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        unitPrice = (decoded['unitPrice'] as num?)?.toDouble() ?? 3.5;

        final rawPass = decoded['rolePasswords'] as Map<String, dynamic>? ?? {};
        rolePasswords = {
          UserRole.owner: rawPass[UserRole.owner.name]?.toString() ?? '1234',
          UserRole.staff: rawPass[UserRole.staff.name]?.toString() ?? '2222',
          UserRole.client: rawPass[UserRole.client.name]?.toString() ?? '1111',
        };

        final hasSavedAccounts = decoded.containsKey('accounts');
        if (hasSavedAccounts) {
          final rawAccounts = decoded['accounts'] as List<dynamic>? ?? [];
          accounts = rawAccounts
              .map((e) => MeterAccount.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
        }

        final rawLogs = decoded['auditLogs'] as List<dynamic>? ?? [];
        if (rawLogs.isNotEmpty) {
          auditLogs = rawLogs
              .map((e) => AuditLogEntry.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
        }
      }
    } catch (_) {
    } finally {
      isInitialized = true;
      notifyListeners();
    }
  }

  Future<void> _persistToLocalStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'unitPrice': unitPrice,
        'rolePasswords': {
          UserRole.owner.name: rolePasswords[UserRole.owner] ?? '1234',
          UserRole.staff.name: rolePasswords[UserRole.staff] ?? '2222',
          UserRole.client.name: rolePasswords[UserRole.client] ?? '1111',
        },
        'accounts': accounts.map((a) => a.toJson()).toList(),
        'auditLogs': auditLogs.map((l) => l.toJson()).toList(),
      });
      await prefs.setString(_storageKey, payload);
    } catch (_) {}
  }

  void _commitAndNotify() {
    _persistToLocalStorage();
    notifyListeners();
  }

  String _nowStamp() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}';
  }

  String roleLabel(UserRole role) {
    switch (role) {
      case UserRole.owner:
        return 'المالك';
      case UserRole.staff:
        return 'الموظف (إدارة / استقبال)';
      case UserRole.client:
        return 'العميل';
    }
  }

  bool verifyPassword(UserRole role, String input) {
    return rolePasswords[role] == input.trim();
  }

  void updatePassword(UserRole role, String newPassword) {
    final clean = newPassword.trim();
    if (clean.isEmpty) return;
    rolePasswords[role] = clean;
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(role),
        actionType: 'تغيير كلمة المرور',
        details: 'تم تحديث وحفظ كلمة المرور الخاصة بدور (${roleLabel(role)}).',
      ),
    );
    _commitAndNotify();
  }

  void updateUnitPrice(double newPrice, UserRole actor) {
    if (newPrice <= 0) return;
    final oldPrice = unitPrice;
    unitPrice = newPrice;
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'تعديل سعر الوحدة',
        details: 'تغيير سعر الوحدة من $oldPrice إلى $newPrice ر.س.',
      ),
    );
    _commitAndNotify();
  }

  void updateMeterReadings(
    MeterAccount account,
    double prev,
    double curr,
    UserRole actor,
  ) {
    account.previousReading = prev;
    account.currentReading = curr;
    final calculatedDue = account.consumption * unitPrice;
    account.remainingBalance = calculatedDue;
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'تحديث بيانات العداد',
        details:
            'العداد ${account.meterNumber} (${account.meterName}): السابقة $prev، الحالية $curr، الاستهلاك ${account.consumption.toStringAsFixed(1)}، المستحق ${calculatedDue.toStringAsFixed(2)} ر.س.',
      ),
    );
    _deliverNotice(
      account,
      'تحديث قراءة العداد رقم ${account.meterNumber} (${account.meterName}): الاستهلاك ${account.consumption.toStringAsFixed(1)} م³ والمستحق ${account.remainingBalance.toStringAsFixed(2)} ر.س.',
    );
    _commitAndNotify();
  }

  void recordCashPayment(
    MeterAccount account,
    double amount,
    UserRole actor,
  ) {
    if (amount <= 0) return;
    account.lastPaymentAmount = amount;
    account.lastPaymentDate = _nowStamp().split(' ').first;
    account.remainingBalance = (account.remainingBalance - amount).clamp(0, double.infinity);
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'تسجيل سداد كاش',
        details:
            'استلام مبلغ ${amount.toStringAsFixed(2)} ر.س نقداً للعداد ${account.meterNumber} (${account.meterName}) — المتبقي ${account.remainingBalance.toStringAsFixed(2)} ر.س.',
      ),
    );
    _deliverNotice(
      account,
      'تم تأكيد سداد مبلغ ${amount.toStringAsFixed(2)} ر.س للعداد ${account.meterNumber}. المتبقي: ${account.remainingBalance.toStringAsFixed(2)} ر.س.',
    );
    _commitAndNotify();
  }

  void addMonthlyRecord({
    required MeterAccount account,
    required int monthNumber,
    int year = kStartYear,
    required double prev,
    required double curr,
    required double unitPriceUsed,
    required double paidAmount,
    required bool isPaid,
    required String paymentDate,
    required String notes,
    required bool addUnpaidToBalance,
    required UserRole actor,
  }) {
    final safeMonth = monthNumber.clamp(1, 12);
    final label = formatMonthLabel(safeMonth, year: year);

    final record = MonthlyBillingRecord(
      year: year,
      monthNumber: safeMonth,
      monthLabel: label,
      previousReading: prev,
      currentReading: curr,
      unitPriceUsed: unitPriceUsed <= 0 ? unitPrice : unitPriceUsed,
      paidAmount: paidAmount,
      isPaid: isPaid ||
          (paidAmount >=
              (curr - prev).clamp(0, double.infinity) *
                  (unitPriceUsed <= 0 ? unitPrice : unitPriceUsed)),
      paymentDate: paymentDate.trim(),
      notes: notes.trim(),
    );

    account.monthlyHistory.removeWhere((m) => m.year == year && m.monthNumber == safeMonth);
    account.monthlyHistory.add(record);
    account.monthlyHistory.sort((a, b) {
      if (a.year != b.year) return a.year.compareTo(b.year);
      return a.monthNumber.compareTo(b.monthNumber);
    });

    account.previousReading = prev;
    account.currentReading = curr;

    if (paidAmount > 0) {
      account.lastPaymentAmount = paidAmount;
      account.lastPaymentDate =
          paymentDate.trim().isEmpty ? _nowStamp().split(' ').first : paymentDate.trim();
    }

    if (addUnpaidToBalance && record.unpaidAmount > 0) {
      account.remainingBalance += record.unpaidAmount;
    }

    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'إضافة / تحديث شهر ($label)',
        details:
            'العداد ${account.meterNumber} (${account.meterName}) — $label | الاستهلاك: ${record.consumption.toStringAsFixed(1)} م³ | المستحق للشهر: ${record.totalAmount.toStringAsFixed(2)} ر.س | المسدد: ${record.paidAmount.toStringAsFixed(2)} ر.س | المتبقي للشهر: ${record.unpaidAmount.toStringAsFixed(2)} ر.س | الحالة: ${record.isPaid ? "مسدد" : "غير مسدد"}.',
      ),
    );

    _deliverNotice(
      account,
      'تحديث سجل شهر $label للعداد ${account.meterNumber}: المستحق ${record.totalAmount.toStringAsFixed(2)} ر.س، المسدد ${record.paidAmount.toStringAsFixed(2)} ر.س، المتبقي: ${record.unpaidAmount.toStringAsFixed(2)} ر.س.',
    );

    _commitAndNotify();
  }

  void toggleMonthPaidStatus({
    required MeterAccount account,
    required MonthlyBillingRecord record,
    required bool markPaid,
    required UserRole actor,
  }) {
    final previousUnpaid = record.unpaidAmount;
    if (markPaid) {
      final remainingForMonth = record.unpaidAmount;
      record.paidAmount = record.totalAmount;
      record.isPaid = true;
      record.paymentDate =
          record.paymentDate.isEmpty ? _nowStamp().split(' ').first : record.paymentDate;
      record.notes = 'تم اعتماد السداد';
      if (remainingForMonth > 0) {
        account.lastPaymentAmount = remainingForMonth;
        account.lastPaymentDate = _nowStamp().split(' ').first;
        account.remainingBalance =
            (account.remainingBalance - remainingForMonth).clamp(0, double.infinity);
      }
    } else {
      record.isPaid = false;
      record.notes = 'غير مسدد';
      if (previousUnpaid == 0 && record.totalAmount > 0) {
        record.paidAmount = 0;
        account.remainingBalance += record.totalAmount;
      }
    }

    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'تحديث حالة سداد شهر',
        details:
            'العداد ${account.meterNumber} (${account.meterName}) — ${record.monthLabel}: ${record.isPaid ? "تم السداد" : "غير مسدد"} (الرصيد الكلي المتبقي: ${account.remainingBalance.toStringAsFixed(2)} ر.س).',
      ),
    );
    _commitAndNotify();
  }

  void addMeterAccount({
    required String meterNumber,
    required String meterName,
    required String contactNumber,
    required bool hasWhatsApp,
    required double prev,
    required double curr,
    required double lastPaid,
    required String lastPaidDate,
    required double balance,
    List<MonthlyBillingRecord>? initialMonths,
    required UserRole actor,
  }) {
    final cleanNum = meterNumber.trim();
    final cleanName = meterName.trim();
    final cleanContact = contactNumber.trim();
    final months = List<MonthlyBillingRecord>.from(initialMonths ?? [])
      ..sort((a, b) {
        if (a.year != b.year) return a.year.compareTo(b.year);
        return a.monthNumber.compareTo(b.monthNumber);
      });
    final extraUnpaid = months.fold<double>(0, (sum, m) => sum + m.unpaidAmount);

    accounts.add(
      MeterAccount(
        meterNumber: cleanNum,
        meterName: cleanName,
        contactNumber: cleanContact,
        hasWhatsApp: hasWhatsApp,
        previousReading: prev,
        currentReading: curr,
        lastPaymentAmount: lastPaid,
        lastPaymentDate: lastPaidDate.trim().isEmpty ? 'لم يتم الدفع بعد' : lastPaidDate.trim(),
        remainingBalance: balance + extraUnpaid,
        inboxNotifications: ['تم فتح حساب العداد رقم $cleanNum باسم $cleanName.'],
        monthlyHistory: months,
      ),
    );
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'إضافة عداد جديد',
        details:
            'إضافة العداد رقم $cleanNum — اسم العميل: $cleanName${cleanContact.isNotEmpty ? ' — رقم التواصل: $cleanContact' : ''} (عدد الأشهر المرفقة: ${months.length}).',
      ),
    );
    _commitAndNotify();
  }

  void deleteMeterAccount(MeterAccount account, UserRole actor) {
    accounts.removeWhere((a) => a == account);
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'حذف عداد',
        details: 'تم حذف العداد رقم ${account.meterNumber} — اسم العميل: ${account.meterName}.',
      ),
    );
    _commitAndNotify();
  }

  void _deliverNotice(MeterAccount account, String message) {
    if (account.hasWhatsApp) {
      account.inboxNotifications.insert(0, '[واتساب] $message');
    } else {
      account.inboxNotifications.insert(0, '[صندوق الإشعارات الداخلي] $message');
    }
  }

  MeterAccount? lookupMeter(String query) {
    final clean = query.trim();
    try {
      return accounts.firstWhere(
        (a) => a.meterNumber == clean || a.meterName == clean || a.contactNumber == clean,
      );
    } catch (_) {
      return null;
    }
  }
}

final AppState appState = AppState();

class WelcomeAndLoginScreen extends StatefulWidget {
  const WelcomeAndLoginScreen({super.key});

  @override
  State<WelcomeAndLoginScreen> createState() => _WelcomeAndLoginScreenState();
}

class _WelcomeAndLoginScreenState extends State<WelcomeAndLoginScreen> {
  UserRole selectedRole = UserRole.owner;
  final TextEditingController passwordController = TextEditingController();
  final TextEditingController newPasswordController = TextEditingController();
  bool changePasswordOnLogin = false;
  String? errorMessage;

  void _handleLogin() {
    final currentPass = passwordController.text;
    if (!appState.verifyPassword(selectedRole, currentPass)) {
      setState(() {
        errorMessage = 'كلمة المرور غير صحيحة.';
      });
      return;
    }

    if (changePasswordOnLogin && newPasswordController.text.trim().isNotEmpty) {
      appState.updatePassword(selectedRole, newPasswordController.text);
    }

    setState(() {
      errorMessage = null;
      passwordController.clear();
      newPasswordController.clear();
      changePasswordOnLogin = false;
    });

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: MainDashboardScreen(role: selectedRole),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مشروع الدوادية — إدارة المياه'),
        centerTitle: true,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.water_drop, size: 60, color: Color(0xFF0277BD)),
                const SizedBox(height: 12),
                const Text(
                  'مرحباً بك في مشروع الدوادية',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'نظام متكامل لإدارة العدادات، الفواتير، السداد، وسجل الرقابة',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: Colors.black54),
                ),
                const SizedBox(height: 24),
                Card(
                  elevation: 2,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'اختر نوع الحساب للدخول',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<UserRole>(
                          segments: const [
                            ButtonSegment(value: UserRole.owner, label: Text('المالك')),
                            ButtonSegment(value: UserRole.staff, label: Text('الموظف')),
                            ButtonSegment(value: UserRole.client, label: Text('العميل')),
                          ],
                          selected: {selectedRole},
                          onSelectionChanged: (set) {
                            setState(() {
                              selectedRole = set.first;
                              errorMessage = null;
                            });
                          },
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: passwordController,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'كلمة المرور',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.lock),
                          ),
                        ),
                        const SizedBox(height: 10),
                        CheckboxListTile(
                          value: changePasswordOnLogin,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('تغيير كلمة المرور بعد التحقق'),
                          onChanged: (val) {
                            setState(() {
                              changePasswordOnLogin = val ?? false;
                            });
                          },
                        ),
                        if (changePasswordOnLogin) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: newPasswordController,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور الجديدة',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.key),
                            ),
                          ),
                        ],
                        if (errorMessage != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            errorMessage!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.red, fontSize: 13),
                          ),
                        ],
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _handleLogin,
                          icon: const Icon(Icons.login),
                          label: const Text('دخول إلى النظام'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const Directionality(
                          textDirection: TextDirection.rtl,
                          child: ReceptionWhatsAppLookupScreen(),
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.chat),
                  label: const Text('واتساب الجيران — استعلام سريع برقم العداد'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MainDashboardScreen extends StatefulWidget {
  final UserRole role;
  const MainDashboardScreen({super.key, required this.role});

  @override
  State<MainDashboardScreen> createState() => _MainDashboardScreenState();
}

class _MainDashboardScreenState extends State<MainDashboardScreen> {
  int currentIndex = 0;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    appState.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _buildTabsForRole();

    return Scaffold(
      appBar: AppBar(
        title: Text('مشروع الدوادية — ${appState.roleLabel(widget.role)}'),
        actions: [
          IconButton(
            tooltip: 'واتساب الجيران',
            icon: const Icon(Icons.support_agent),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const Directionality(
                    textDirection: TextDirection.rtl,
                    child: ReceptionWhatsAppLookupScreen(),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: tabs[currentIndex].page,
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: (idx) => setState(() => currentIndex = idx),
        destinations: tabs
            .map(
              (t) => NavigationDestination(
                icon: Icon(t.icon),
                label: t.label,
              ),
            )
            .toList(),
      ),
    );
  }

  List<_NavTab> _buildTabsForRole() {
    if (widget.role == UserRole.owner) {
      return [
        _NavTab('الإعدادات والأسعار', Icons.settings, OwnerSettingsTab(actor: widget.role)),
        _NavTab('العدادات والسداد', Icons.speed, MetersAndPaymentsTab(actor: widget.role)),
        _NavTab('سجل الرقابة', Icons.history, const AuditLogTab()),
      ];
    } else if (widget.role == UserRole.staff) {
      return [
        _NavTab('العدادات والسداد', Icons.speed, MetersAndPaymentsTab(actor: widget.role)),
        _NavTab('سجل الرقابة', Icons.history, const AuditLogTab()),
      ];
    } else {
      return [
        _NavTab('حسابي والإشعارات', Icons.person, const ClientPortalTab()),
      ];
    }
  }
}

class _NavTab {
  final String label;
  final IconData icon;
  final Widget page;
  _NavTab(this.label, this.icon, this.page);
}

class OwnerSettingsTab extends StatefulWidget {
  final UserRole actor;
  const OwnerSettingsTab({super.key, required this.actor});

  @override
  State<OwnerSettingsTab> createState() => _OwnerSettingsTabState();
}

class _OwnerSettingsTabState extends State<OwnerSettingsTab> {
  late final TextEditingController priceController;
  UserRole targetRole = UserRole.staff;
  final TextEditingController rolePasswordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    priceController = TextEditingController(text: appState.unitPrice.toString());
  }

  @override
  Widget build(BuildContext context) {
    final totalBalance =
        appState.accounts.fold<double>(0, (sum, item) => sum + item.remainingBalance);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'إعدادات التسعير اليدوي للوحدة (م³)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 8),
                Text('سعر الوحدة الحالي: ${appState.unitPrice.toStringAsFixed(2)} ر.س'),
                Text('إجمالي المتبقي على جميع العدادات: ${totalBalance.toStringAsFixed(2)} ر.س'),
                const SizedBox(height: 12),
                TextField(
                  controller: priceController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'سعر الوحدة الجديد (ر.س)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () {
                    final parsed = double.tryParse(priceController.text.trim());
                    if (parsed != null && parsed > 0) {
                      appState.updateUnitPrice(parsed, widget.actor);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('تم تحديث سعر الوحدة وحفظه وتوثيقه.')),
                      );
                    }
                  },
                  child: const Text('حفظ سعر الوحدة وتوثيقه'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'إدارة كلمات مرور الأدوار',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<UserRole>(
                  value: targetRole,
                  decoration: const InputDecoration(
                    labelText: 'اختر الدور',
                    border: OutlineInputBorder(),
                  ),
                  items: UserRole.values
                      .map((r) => DropdownMenuItem(value: r, child: Text(appState.roleLabel(r))))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => targetRole = val);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: rolePasswordController,
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور الجديدة للدور المختار',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () {
                    if (rolePasswordController.text.trim().isNotEmpty) {
                      appState.updatePassword(targetRole, rolePasswordController.text);
                      rolePasswordController.clear();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('تم تحديث وحفظ كلمة المرور في الجهاز.')),
                      );
                    }
                  },
                  child: const Text('تحديث كلمة المرور'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class MetersAndPaymentsTab extends StatelessWidget {
  final UserRole actor;
  const MetersAndPaymentsTab({super.key, required this.actor});

  void _confirmDeleteMeter(BuildContext context, MeterAccount account) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تأكيد حذف العداد'),
          content: Text(
            'هل أنت متأكد من حذف العداد رقم ${account.meterNumber} الخاص بالعميل (${account.meterName})؟',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                appState.deleteMeterAccount(account, actor);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم حذف العداد وتوثيق العملية.')),
                );
              },
              child: const Text('حذف العداد'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditMeterDialog(BuildContext context, MeterAccount account) {
    final prevCtrl = TextEditingController(text: account.previousReading.toString());
    final currCtrl = TextEditingController(text: account.currentReading.toString());

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تعديل بيانات العداد رقم ${account.meterNumber} — ${account.meterName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: prevCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'القراءة السابقة'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: currCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'القراءة الحالية'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final p = double.tryParse(prevCtrl.text.trim());
                final c = double.tryParse(currCtrl.text.trim());
                if (p != null && c != null) {
                  appState.updateMeterReadings(account, p, c, actor);
                  Navigator.pop(ctx);
                }
              },
              child: const Text('حفظ وتوثيق'),
            ),
          ],
        ),
      ),
    );
  }

  void _showCashPaymentDialog(BuildContext context, MeterAccount account) {
    final amountCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تسجيل سداد كاش — ${account.meterName}'),
          content: TextField(
            controller: amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'المبلغ المستلم نقداً (ر.س)'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final amt = double.tryParse(amountCtrl.text.trim());
                if (amt != null && amt > 0) {
                  appState.recordCashPayment(account, amt, actor);
                  Navigator.pop(ctx);
                }
              },
              child: const Text('تأكيد السداد'),
            ),
          ],
        ),
      ),
    );
  }

  void _showMonthEntryDialog({
    required BuildContext context,
    required MeterAccount account,
    required void Function(MonthlyBillingRecord) onSaved,
  }) {
    int selectedMonth = 1; // 1 = يناير ... 12 = ديسمبر (من بداية سنة 2026)
    final prevCtrl = TextEditingController(
      text: account.monthlyHistory.isNotEmpty
          ? account.monthlyHistory.last.currentReading.toString()
          : account.previousReading.toString(),
    );
    final currCtrl = TextEditingController(text: account.currentReading.toString());
    final priceCtrl = TextEditingController(text: appState.unitPrice.toString());
    final paidCtrl = TextEditingController(text: '0');
    final dateCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    bool isPaid = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (stx, setInner) {
          final p = double.tryParse(prevCtrl.text.trim()) ?? 0;
          final c = double.tryParse(currCtrl.text.trim()) ?? 0;
          final pr = double.tryParse(priceCtrl.text.trim()) ?? appState.unitPrice;
          final paid = double.tryParse(paidCtrl.text.trim()) ?? 0;
          final cons = (c - p) < 0 ? 0.0 : (c - p);
          final total = cons * pr;
          final unpaid = (total - paid).clamp(0, double.infinity);

          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: Text('تسجيل شهر ومبلغ مستحق — ${account.meterName}'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<int>(
                      value: selectedMonth,
                      decoration: const InputDecoration(
                        labelText: 'اختر الشهر (يناير - ديسمبر $kStartYear)',
                        border: OutlineInputBorder(),
                      ),
                      items: List.generate(12, (idx) {
                        final mNum = idx + 1;
                        return DropdownMenuItem(
                          value: mNum,
                          child: Text(formatMonthLabel(mNum, year: kStartYear)),
                        );
                      }),
                      onChanged: (val) {
                        if (val != null) setInner(() => selectedMonth = val);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: prevCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setInner(() {}),
                      decoration: const InputDecoration(
                        labelText: 'القراءة السابقة للشهر',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: currCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setInner(() {}),
                      decoration: const InputDecoration(
                        labelText: 'القراءة الحالية للشهر',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: priceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setInner(() {}),
                      decoration: const InputDecoration(
                        labelText: 'سعر الوحدة (ر.س)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: paidCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setInner(() {}),
                      decoration: const InputDecoration(
                        labelText: 'المبلغ المسدد لهذا الشهر (ر.س)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: dateCtrl,
                      decoration: const InputDecoration(
                        labelText: 'تاريخ السداد (إن وُجد)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات المستحق / السداد',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.blueGrey.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'الشهر: ${formatMonthLabel(selectedMonth, year: kStartYear)}\n'
                        'الاستهلاك: ${cons.toStringAsFixed(1)} م³ | المستحق للشهر: ${total.toStringAsFixed(2)} ر.س\n'
                        'المسدد: ${paid.toStringAsFixed(2)} ر.س | المتبقي المستحق للشهر: ${unpaid.toStringAsFixed(2)} ر.س',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('تم سداد هذا الشهر بالكامل'),
                      value: isPaid,
                      onChanged: (v) => setInner(() => isPaid = v ?? false),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
                FilledButton(
                  onPressed: () {
                    final record = MonthlyBillingRecord(
                      year: kStartYear,
                      monthNumber: selectedMonth,
                      monthLabel: formatMonthLabel(selectedMonth, year: kStartYear),
                      previousReading: p,
                      currentReading: c,
                      unitPriceUsed: pr <= 0 ? appState.unitPrice : pr,
                      paidAmount: paid,
                      isPaid: isPaid || (unpaid == 0 && total > 0),
                      paymentDate: dateCtrl.text.trim(),
                      notes: notesCtrl.text.trim().isEmpty
                          ? (unpaid > 0 ? 'مبلغ مستحق للشهر' : 'مسدد')
                          : notesCtrl.text.trim(),
                    );
                    onSaved(record);
                    Navigator.pop(ctx);
                  },
                  child: const Text('حفظ الشهر'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showMonthlyLedgerDialog(BuildContext context, MeterAccount account) {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (stx, setInner) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('أشهر العداد ($kStartYear) — ${account.meterName}'),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'عدد الأشهر المسجلة: ${account.monthlyHistory.length} | الأشهر غير المسددة: ${account.unpaidMonthsCount} | المتبقي من الأشهر: ${account.unpaidMonthsTotal.toStringAsFixed(2)} ر.س',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () {
                        _showMonthEntryDialog(
                          context: stx,
                          account: account,
                          onSaved: (rec) {
                            appState.addMonthlyRecord(
                              account: account,
                              monthNumber: rec.monthNumber,
                              year: rec.year,
                              prev: rec.previousReading,
                              curr: rec.currentReading,
                              unitPriceUsed: rec.unitPriceUsed,
                              paidAmount: rec.paidAmount,
                              isPaid: rec.isPaid,
                              paymentDate: rec.paymentDate,
                              notes: rec.notes,
                              addUnpaidToBalance: true,
                              actor: actor,
                            );
                            setInner(() {});
                          },
                        );
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة شهر ومبلغ مستحق'),
                    ),
                    const SizedBox(height: 12),
                    if (account.monthlyHistory.isEmpty)
                      const Text('لا توجد أشهر مسجلة لهذا العداد حتى الآن.')
                    else
                      ...account.monthlyHistory.map(
                        (rec) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      rec.monthLabel,
                                      style: const TextStyle(fontWeight: FontWeight.bold),
                                    ),
                                    Chip(
                                      label: Text(rec.isPaid ? 'مسدد' : 'مستحق / غير مسدد'),
                                    ),
                                  ],
                                ),
                                Text(
                                  'قراءة: ${rec.previousReading} → ${rec.currentReading} | استهلاك: ${rec.consumption.toStringAsFixed(1)} م³',
                                ),
                                Text(
                                  'المستحق للشهر: ${rec.totalAmount.toStringAsFixed(2)} ر.س | المسدد: ${rec.paidAmount.toStringAsFixed(2)} ر.س | المتبقي: ${rec.unpaidAmount.toStringAsFixed(2)} ر.س',
                                ),
                                if (rec.notes.isNotEmpty) Text('ملاحظة: ${rec.notes}'),
                                const SizedBox(height: 6),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton(
                                    onPressed: () {
                                      appState.toggleMonthPaidStatus(
                                        account: account,
                                        record: rec,
                                        markPaid: !rec.isPaid,
                                        actor: actor,
                                      );
                                      setInner(() {});
                                    },
                                    child: Text(rec.isPaid ? 'تعليم كغير مسدد' : 'اعتماد سداد الشهر'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
            ],
          ),
        ),
      ),
    );
  }

  void _showAddMeterDialog(BuildContext context) {
    final numCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final contactCtrl = TextEditingController();
    final prevCtrl = TextEditingController(text: '0');
    final currCtrl = TextEditingController(text: '0');
    final lastPaidCtrl = TextEditingController(text: '0');
    final lastDateCtrl = TextEditingController();
    final balCtrl = TextEditingController(text: '0');
    final draftMonths = <MonthlyBillingRecord>[];
    bool hasWa = true;

    final tempAccount = MeterAccount(
      meterNumber: '',
      meterName: '',
      hasWhatsApp: true,
      previousReading: 0,
      currentReading: 0,
      lastPaymentAmount: 0,
      lastPaymentDate: '',
      remainingBalance: 0,
      monthlyHistory: draftMonths,
    );

    void recalcBalance() {
      final p = double.tryParse(prevCtrl.text.trim()) ?? 0;
      final c = double.tryParse(currCtrl.text.trim()) ?? 0;
      final paid = double.tryParse(lastPaidCtrl.text.trim()) ?? 0;
      final cons = (c - p) < 0 ? 0.0 : (c - p);
      final due = ((cons * appState.unitPrice) - paid).clamp(0, double.infinity);
      balCtrl.text = due.toStringAsFixed(2);
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (stx, setInner) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('أضف عداد'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: numCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'رقم العداد',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم العميل',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: contactCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'رقم تواصل',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: prevCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => recalcBalance(),
                    decoration: const InputDecoration(
                      labelText: 'القراءة السابقة',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: currCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => recalcBalance(),
                    decoration: const InputDecoration(
                      labelText: 'القراءة الحالية',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: lastPaidCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => recalcBalance(),
                    decoration: const InputDecoration(
                      labelText: 'آخر دفعة مسددة (ر.س)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: lastDateCtrl,
                    decoration: const InputDecoration(
                      labelText: 'تاريخ آخر دفعة',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: balCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'الرصيد المتبقي (ر.س)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () {
                      _showMonthEntryDialog(
                        context: stx,
                        account: tempAccount,
                        onSaved: (rec) {
                          draftMonths.removeWhere(
                            (m) => m.year == rec.year && m.monthNumber == rec.monthNumber,
                          );
                          draftMonths.add(rec);
                          draftMonths.sort((a, b) {
                            if (a.year != b.year) return a.year.compareTo(b.year);
                            return a.monthNumber.compareTo(b.monthNumber);
                          });
                          setInner(() {});
                        },
                      );
                    },
                    icon: const Icon(Icons.calendar_month),
                    label: Text('إضافة شهر / مبلغ مستحق (${draftMonths.length} شهر)'),
                  ),
                  if (draftMonths.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    ...draftMonths.map(
                      (m) => Text(
                        '• ${m.monthLabel}: مستحق ${m.totalAmount.toStringAsFixed(2)} | متبقي ${m.unpaidAmount.toStringAsFixed(2)} ر.س',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('لديه واتساب (إرسال الإشعارات عبر واتساب)'),
                    value: hasWa,
                    onChanged: (v) => setInner(() => hasWa = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  if (nameCtrl.text.trim().isNotEmpty && numCtrl.text.trim().isNotEmpty) {
                    appState.addMeterAccount(
                      meterNumber: numCtrl.text,
                      meterName: nameCtrl.text,
                      contactNumber: contactCtrl.text,
                      hasWhatsApp: hasWa,
                      prev: double.tryParse(prevCtrl.text) ?? 0,
                      curr: double.tryParse(currCtrl.text) ?? 0,
                      lastPaid: double.tryParse(lastPaidCtrl.text) ?? 0,
                      lastPaidDate: lastDateCtrl.text,
                      balance: double.tryParse(balCtrl.text) ?? 0,
                      initialMonths: draftMonths,
                      actor: actor,
                    );
                    Navigator.pop(ctx);
                  }
                },
                child: const Text('حفظ وإضافة العداد'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddMeterDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('أضف عداد'),
      ),
      body: appState.accounts.isEmpty
          ? const Center(
              child: Text(
                'لا توجد عدادات مضافة حالياً.\nاضغط «أضف عداد» لبدء الإضافة من عام $kStartYear.',
                textAlign: TextAlign.center,
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: appState.accounts.length,
              itemBuilder: (context, index) {
                final acc = appState.accounts[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'رقم العداد: ${acc.meterNumber} — ${acc.meterName}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                              ),
                            ),
                            Chip(
                              label: Text(acc.hasWhatsApp ? 'واتساب' : 'صندوق داخلي'),
                            ),
                            IconButton(
                              tooltip: 'حذف العداد',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _confirmDeleteMeter(context, acc),
                            ),
                          ],
                        ),
                        if (acc.contactNumber.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text('رقم تواصل: ${acc.contactNumber}'),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          'القراءة السابقة: ${acc.previousReading} | الحالية: ${acc.currentReading} | الاستهلاك: ${acc.consumption.toStringAsFixed(1)} م³',
                        ),
                        Text(
                          'آخر دفعة: ${acc.lastPaymentAmount.toStringAsFixed(2)} ر.س (${acc.lastPaymentDate}) | المتبقي: ${acc.remainingBalance.toStringAsFixed(2)} ر.س',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (acc.monthlyHistory.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'الأشهر المسجلة: ${acc.monthlyHistory.map((m) => m.monthLabel).join('، ')} | غير المسدد: ${acc.unpaidMonthsCount} شهر (${acc.unpaidMonthsTotal.toStringAsFixed(2)} ر.س)',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _showEditMeterDialog(context, acc),
                                icon: const Icon(Icons.edit),
                                label: const Text('تعديل العداد'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _showMonthlyLedgerDialog(context, acc),
                                icon: const Icon(Icons.calendar_month),
                                label: const Text('الأشهر ($kStartYear)'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: () => _showCashPaymentDialog(context, acc),
                          icon: const Icon(Icons.payments),
                          label: const Text('سداد كاش'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class AuditLogTab extends StatelessWidget {
  const AuditLogTab({super.key});

  @override
  Widget build(BuildContext context) {
    if (appState.auditLogs.isEmpty) {
      return const Center(child: Text('لا توجد سجلات رقابة حتى الآن.'));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: appState.auditLogs.length,
      itemBuilder: (context, index) {
        final entry = appState.auditLogs[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: const Icon(Icons.verified_user),
            title: Text('${entry.actionType} — ${entry.actorRole}'),
            subtitle: Text('${entry.details}\n${entry.timestamp}'),
            isThreeLine: true,
          ),
        );
      },
    );
  }
}

class ClientPortalTab extends StatefulWidget {
  const ClientPortalTab({super.key});

  @override
  State<ClientPortalTab> createState() => _ClientPortalTabState();
}

class _ClientPortalTabState extends State<ClientPortalTab> {
  MeterAccount? selectedAccount;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onAppStateChanged);
    if (appState.accounts.isNotEmpty) {
      selectedAccount = appState.accounts.first;
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onAppStateChanged);
    super.dispose();
  }

  void _onAppStateChanged() {
    if (!mounted) return;
    setState(() {
      if (appState.accounts.isEmpty) {
        selectedAccount = null;
      } else if (selectedAccount == null || !appState.accounts.contains(selectedAccount)) {
        selectedAccount = appState.accounts.first;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (appState.accounts.isEmpty || selectedAccount == null) {
      return const Center(child: Text('لا توجد عدادات مسجلة حالياً.'));
    }

    final acc = selectedAccount!;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<MeterAccount>(
          value: acc,
          decoration: const InputDecoration(
            labelText: 'اختر العداد لعرض التفاصيل',
            border: OutlineInputBorder(),
          ),
          items: appState.accounts
              .map(
                (a) => DropdownMenuItem(
                  value: a,
                  child: Text('رقم العداد ${a.meterNumber} — ${a.meterName}'),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) setState(() => selectedAccount = val);
          },
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'اسم العميل: ${acc.meterName} (رقم العداد: ${acc.meterNumber})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                if (acc.contactNumber.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('رقم تواصل: ${acc.contactNumber}'),
                ],
                const SizedBox(height: 8),
                Text('الاستهلاك الحالي: ${acc.consumption.toStringAsFixed(1)} م³'),
                Text(
                  'آخر دفعة: ${acc.lastPaymentAmount.toStringAsFixed(2)} ر.س بتاريخ ${acc.lastPaymentDate}',
                ),
                Text(
                  'الرصيد المتبقي: ${acc.remainingBalance.toStringAsFixed(2)} ر.س',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ),
        if (acc.monthlyHistory.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'تفاصيل الأشهر وحالة السداد ($kStartYear):',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 8),
          ...acc.monthlyHistory.map(
            (m) => Card(
              child: ListTile(
                leading: Icon(m.isPaid ? Icons.check_circle : Icons.pending),
                title: Text('${m.monthLabel} — ${m.isPaid ? "مسدد" : "مستحق / غير مسدد"}'),
                subtitle: Text(
                  'الاستهلاك: ${m.consumption.toStringAsFixed(1)} م³ | المستحق: ${m.totalAmount.toStringAsFixed(2)} ر.س | المسدد: ${m.paidAmount.toStringAsFixed(2)} ر.س | المتبقي: ${m.unpaidAmount.toStringAsFixed(2)} ر.س',
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        const Text(
          'صندوق الإشعارات الداخلي (للمستفيدين بدون واتساب والتنبيهات):',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 8),
        ...acc.inboxNotifications.map(
          (msg) => Card(
            child: ListTile(
              leading: const Icon(Icons.notifications_active),
              title: Text(msg),
            ),
          ),
        ),
      ],
    );
  }
}

class ReceptionWhatsAppLookupScreen extends StatefulWidget {
  const ReceptionWhatsAppLookupScreen({super.key});

  @override
  State<ReceptionWhatsAppLookupScreen> createState() => _ReceptionWhatsAppLookupScreenState();
}

class _ReceptionWhatsAppLookupScreenState extends State<ReceptionWhatsAppLookupScreen> {
  final TextEditingController meterController = TextEditingController();
  MeterAccount? foundAccount;
  bool searched = false;

  void _search() {
    setState(() {
      searched = true;
      foundAccount = appState.lookupMeter(meterController.text);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('واتساب الجيران — استعلام سريع')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'أدخل رقم العداد أو اسم العميل أو رقم التواصل للاستعلام الفوري:',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: meterController,
              decoration: const InputDecoration(
                labelText: 'رقم العداد أو اسم العميل أو رقم تواصل',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _search,
              icon: const Icon(Icons.chat),
              label: const Text('إرسال استعلام واتساب الجيران'),
            ),
            const SizedBox(height: 20),
            if (searched && foundAccount == null)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('لم يتم العثور على عداد مطابق.'),
                ),
              ),
            if (foundAccount != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'نتيجة الاستعلام — ${foundAccount!.meterName} (رقم العداد: ${foundAccount!.meterNumber})',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      if (foundAccount!.contactNumber.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text('رقم تواصل: ${foundAccount!.contactNumber}'),
                      ],
                      const Divider(),
                      Text(
                        'آخر دفعة: ${foundAccount!.lastPaymentAmount.toStringAsFixed(2)} ر.س (${foundAccount!.lastPaymentDate})',
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'المتبقي على العداد: ${foundAccount!.remainingBalance.toStringAsFixed(2)} ر.س',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      if (foundAccount!.unpaidMonthsCount > 0) ...[
                        const SizedBox(height: 6),
                        Text(
                          'أشهر غير مسددة: ${foundAccount!.unpaidMonthsCount} شهر (${foundAccount!.unpaidMonthsTotal.toStringAsFixed(2)} ر.س)',
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
