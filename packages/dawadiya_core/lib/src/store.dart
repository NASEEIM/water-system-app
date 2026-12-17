// المخزن العام والسجل والأقفال
part of '../dawadiya_core.dart';

class AuditLogEntry {
  final String id;
  final String category;
  final String monthKey;
  final String title;
  final String details;
  final String actor;
  final String timestamp;

  AuditLogEntry({
    required this.id,
    required this.category,
    required this.monthKey,
    required this.title,
    required this.details,
    required this.actor,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'monthKey': monthKey,
        'title': title,
        'details': details,
        'actor': actor,
        'timestamp': timestamp,
      };

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) => AuditLogEntry(
        id: (json['id'] ?? '').toString(),
        category: (json['category'] ?? 'general').toString(),
        monthKey: (json['monthKey'] ?? 'ديسمبر 2026').toString(),
        title: (json['title'] ?? '').toString(),
        details: (json['details'] ?? '').toString(),
        actor: (json['actor'] ?? 'النظام').toString(),
        timestamp: (json['timestamp'] ?? formatFullTimestamp(DateTime.now()))
            .toString(),
      );
}

class SecurityLockState {
  int failedAttempts;
  int escalationLevel;
  DateTime? lockedUntil;

  SecurityLockState({
    this.failedAttempts = 0,
    this.escalationLevel = 0,
    this.lockedUntil,
  });

  bool get isLocked =>
      lockedUntil != null && DateTime.now().isBefore(lockedUntil!);

  Duration get remainingLock {
    if (!isLocked) return Duration.zero;
    return lockedUntil!.difference(DateTime.now());
  }

  Map<String, dynamic> toJson() => {
        'failedAttempts': failedAttempts,
        'escalationLevel': escalationLevel,
        'lockedUntil': lockedUntil?.toIso8601String(),
      };

  factory SecurityLockState.fromJson(Map<String, dynamic> json) =>
      SecurityLockState(
        failedAttempts: (json['failedAttempts'] ?? 0) as int,
        escalationLevel: (json['escalationLevel'] ?? 0) as int,
        lockedUntil: json['lockedUntil'] != null
            ? DateTime.tryParse(json['lockedUntil'].toString())
            : null,
      );
}

class DawadiyaStore {
  // حساب المالك (أعلى رتبة). ما فيه كلمة مرور جاهزة: تجي من السيرفر
  // (كلمة مؤقتة) ويغيّرها المالك أول دخول.
  String adminUsername = 'owner';
  bool ownerPasswordChanged = false;
  // رمز استعادة المالك (مشفّر)
  String ownerRecoveryCode = '';
  // رقم الفاتورة الجاية (عدّاد واحد لكل فواتير المشروع)
  int nextInvoiceNumber = 1;
  String adminDisplayName = 'المالك';
  String adminPassword;
  String adminEmail;
  String adminPhone = '';
  String adminAvatarPath = '';
  // سجل أرقام الفاتورة: كل تغيير يسري من شهر معيّن، والأشهر السابقة تبقى بأرقامها
  List<Map<String, dynamic>> invoicePhonesHistory = [];
  // قفل محاولات الدخول لكل حساب على حدة (بدل القفل الشامل)
  Map<String, SecurityLockState> accountLocks = {};
  // تنبيه المديونية التلقائي في الفاتورة
  bool debtAlertEnabled = false;
  String debtAlertText =
      'نرجوا منكم التكرم بسداد ما عليكم من مديونية مالم سيتم الفصل من قبل ادارة المشروع';
  double debtAlertThreshold = 10000;
  // آخر نسخة احتياطية (للتذكير الأسبوعي للمالك)
  DateTime? lastBackupAt;
  bool get backupOverdue =>
      lastBackupAt == null ||
      DateTime.now().difference(lastBackupAt!) > const Duration(days: 7);
  // المسؤولون تحت المالك
  List<AdminAccount> adminAccounts = [];
  // طلبات موافقة المالك على العمليات الحساسة
  List<Map<String, dynamic>> approvalRequests = [];

  /// البيانات القديمة اللي كان فيها حساب المسؤول الوحيد باسم admin
  /// يصير اسمه owner (المالك). ما يُضاف أي حساب بكلمة مرور جاهزة.
  void ensureOwnerAndDefaultAdmin() {
    if (adminAccounts.isNotEmpty) return;
    if (adminUsername.trim().toLowerCase() == 'admin') {
      adminUsername = 'owner';
      if (adminDisplayName.trim() == 'المسؤول العام') adminDisplayName = 'المالك';
    }
  }

  /// كلمات المرور الجاهزة القديمة: أي حساب لسا عليها لازم يغيّرها
  static const knownDefaultPasswords = ['1234', '2026', '1111', '0000', '12345'];
  static bool isKnownDefault(String hash) =>
      hash.isEmpty ||
      knownDefaultPasswords.any((p) => PasswordSecurityUtil.verifyPassword(p, hash));

  /// أرقام الهواتف التي تظهر في فاتورة [month]
  List<String> invoicePhonesFor(String month) {
    final rank = monthSortRank(month) ?? 1 << 30;
    Map<String, dynamic>? best;
    for (final h in invoicePhonesHistory) {
      final r = (h['fromRank'] as num?)?.toInt() ?? 0;
      if (r <= rank &&
          (best == null || r >= ((best['fromRank'] as num?)?.toInt() ?? 0))) {
        best = h;
      }
    }
    if (best == null) return const [];
    return (best['phones'] as List? ?? const [])
        .map((e) => e.toString())
        .where((e) => e.trim().isNotEmpty)
        .toList();
  }

  List<String> get currentInvoicePhones =>
      invoicePhonesHistory.isEmpty
          ? const []
          : invoicePhonesFor('${kArabicMonthNames[11]} 9999');
  bool adminTwoFactorEnabled = false;
  String adminTwoFactorPin = '';
  double defaultUnitPrice = 3.5;
  String kuraimiAccount = '';
  String jaibWalletAccount = '';
  String customPaymentAccount = '';
  List<StaffAccount> staffAccounts = [];
  List<MeterRecord> meters = [];
  List<AuditLogEntry> logs = [];
  List<DepositReceiptSubmission> depositSubmissions = [];
  List<AdminLoginSession> adminSessions = [];
  List<SecurityEventLog> securityEvents = [];
  List<MaintenanceExpense> maintenanceExpenses = [];
  SupportAndAiConfig supportConfig = const SupportAndAiConfig();
  SecurityLockState securityLock = SecurityLockState();
  // قوالب رسائل العميل اللي عدّلها المالك: المفتاح ← {title, body} (الباقي يبقى الأصلي)
  Map<String, Map<String, String>> messageTemplates = {};
  // المناسبات المجدولة: {id, name, text, start: yyyy-mm-dd, end: yyyy-mm-dd}
  List<Map<String, dynamic>> occasions = [];

  DawadiyaStore({
    String? adminPassword,
    String? adminEmail,
  })  : adminPassword = adminPassword ?? '',
        adminEmail = adminEmail ?? '';

  Map<String, dynamic> toJson() => {
        'adminUsername': adminUsername,
        'adminDisplayName': adminDisplayName,
        'adminPassword': adminPassword,
        'ownerPasswordChanged': ownerPasswordChanged,
        'ownerRecoveryCode': ownerRecoveryCode,
        'nextInvoiceNumber': nextInvoiceNumber,
        'adminEmail': adminEmail,
        'adminPhone': adminPhone,
        'adminAvatarPath': adminAvatarPath,
        'invoicePhonesHistory': invoicePhonesHistory,
        'adminAccounts': adminAccounts.map((e) => e.toJson()).toList(),
        'accountLocks': accountLocks.map((k, v) => MapEntry(k, v.toJson())),
        'lastBackupAt': lastBackupAt?.toIso8601String(),
        'debtAlertEnabled': debtAlertEnabled,
        'debtAlertText': debtAlertText,
        'debtAlertThreshold': debtAlertThreshold,
        'approvalRequests': approvalRequests,
        'adminTwoFactorEnabled': adminTwoFactorEnabled,
        'adminTwoFactorPin': adminTwoFactorPin,
        'defaultUnitPrice': defaultUnitPrice,
        'kuraimiAccount': kuraimiAccount,
        'jaibWalletAccount': jaibWalletAccount,
        'customPaymentAccount': customPaymentAccount,
        'staffAccounts': staffAccounts.map((e) => e.toJson()).toList(),
        'meters': meters.map((e) => e.toJson()).toList(),
        'logs': logs.map((e) => e.toJson()).toList(),
        'depositSubmissions': depositSubmissions.map((e) => e.toJson()).toList(),
        'adminSessions': adminSessions.map((e) => e.toJson()).toList(),
        'securityEvents': securityEvents.map((e) => e.toJson()).toList(),
        'maintenanceExpenses':
            maintenanceExpenses.map((e) => e.toJson()).toList(),
        'supportConfig': supportConfig.toJson(),
        'securityLock': securityLock.toJson(),
        'messageTemplates': messageTemplates,
        'occasions': occasions,
      };

  factory DawadiyaStore.fromJson(Map<String, dynamic> json) {
    final rawPass =
        (json['adminPassword'] ?? json['ownerPassword'] ?? '').toString();
    final hashedPass = rawPass.isEmpty || PasswordSecurityUtil.isHashed(rawPass)
        ? rawPass
        : PasswordSecurityUtil.hashPassword(rawPass);

    final s = DawadiyaStore(
      adminPassword: hashedPass,
      adminEmail: (json['adminEmail'] ?? '').toString(),
    );
    s.adminUsername =
        (json['adminUsername'] ?? json['ownerUsername'] ?? 'admin').toString();
    s.adminDisplayName =
        (json['adminDisplayName'] ?? 'المسؤول العام').toString();
    s.adminPhone = (json['adminPhone'] ?? '').toString();
    s.ownerPasswordChanged = json['ownerPasswordChanged'] == true;
    s.ownerRecoveryCode = (json['ownerRecoveryCode'] ?? '').toString();
    s.nextInvoiceNumber = (json['nextInvoiceNumber'] as num?)?.toInt() ?? 1;
    s.adminAvatarPath = (json['adminAvatarPath'] ?? '').toString();
    s.lastBackupAt = DateTime.tryParse((json['lastBackupAt'] ?? '').toString());
    s.debtAlertEnabled = json['debtAlertEnabled'] == true;
    if ((json['debtAlertText'] ?? '').toString().trim().isNotEmpty) {
      s.debtAlertText = json['debtAlertText'].toString();
    }
    s.debtAlertThreshold =
        (json['debtAlertThreshold'] as num?)?.toDouble() ?? 10000;
    if (json['accountLocks'] is Map) {
      s.accountLocks = (json['accountLocks'] as Map).map((k, v) => MapEntry(
          k.toString(),
          SecurityLockState.fromJson(Map<String, dynamic>.from(v as Map))));
    }
    if (json['adminAccounts'] is List) {
      s.adminAccounts = (json['adminAccounts'] as List)
          .whereType<Map>()
          .map((e) => AdminAccount.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['approvalRequests'] is List) {
      s.approvalRequests = (json['approvalRequests'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (json['invoicePhonesHistory'] is List) {
      s.invoicePhonesHistory = (json['invoicePhonesHistory'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    s.adminTwoFactorEnabled = json['adminTwoFactorEnabled'] is bool
        ? json['adminTwoFactorEnabled'] as bool
        : false;
    s.adminTwoFactorPin = (json['adminTwoFactorPin'] ?? '').toString();
    if (s.adminTwoFactorPin.isNotEmpty &&
        !PasswordSecurityUtil.isHashed(s.adminTwoFactorPin)) {
      s.adminTwoFactorPin = PasswordSecurityUtil.hashPassword(s.adminTwoFactorPin);
    }
    s.defaultUnitPrice = (json['defaultUnitPrice'] ?? 3.5).toDouble();
    s.kuraimiAccount = (json['kuraimiAccount'] ?? '').toString();
    s.jaibWalletAccount = (json['jaibWalletAccount'] ?? '').toString();
    s.customPaymentAccount = (json['customPaymentAccount'] ?? '').toString();
    if (json['staffAccounts'] is List) {
      s.staffAccounts = (json['staffAccounts'] as List)
          .where((e) =>
              e is Map &&
              (e['jobRole'] ?? 'collector').toString() != 'maintenance')
          .map((e) => StaffAccount.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['meters'] is List) {
      s.meters = (json['meters'] as List)
          .map((e) => MeterRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['logs'] is List) {
      s.logs = (json['logs'] as List)
          .map((e) => AuditLogEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['depositSubmissions'] is List) {
      s.depositSubmissions = (json['depositSubmissions'] as List)
          .map((e) =>
              DepositReceiptSubmission.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['adminSessions'] is List) {
      s.adminSessions = (json['adminSessions'] as List)
          .map((e) => AdminLoginSession.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['securityEvents'] is List) {
      s.securityEvents = (json['securityEvents'] as List)
          .map((e) => SecurityEventLog.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['maintenanceExpenses'] is List) {
      s.maintenanceExpenses = (json['maintenanceExpenses'] as List)
          .map((e) => MaintenanceExpense.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['messageTemplates'] is Map) {
      s.messageTemplates = {
        for (final e in (json['messageTemplates'] as Map).entries)
          if (e.value is Map)
            e.key.toString(): {
              for (final f in (e.value as Map).entries) f.key.toString(): '${f.value ?? ''}'
            }
      };
    }
    if (json['occasions'] is List) {
      s.occasions = [
        for (final o in json['occasions'] as List)
          if (o is Map) Map<String, dynamic>.from(o)
      ];
    }
    if (json['supportConfig'] is Map) {
      s.supportConfig = SupportAndAiConfig.fromJson(
        Map<String, dynamic>.from(json['supportConfig']),
      );
    }
    if (json['securityLock'] is Map) {
      s.securityLock = SecurityLockState.fromJson(
        Map<String, dynamic>.from(json['securityLock']),
      );
    }
    return s;
  }
}
