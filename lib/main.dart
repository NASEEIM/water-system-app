import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DawadiyaApp());
}

const List<String> kMonths2026 = [
  'يناير 2026',
  'فبراير 2026',
  'مارس 2026',
  'أبريل 2026',
  'مايو 2026',
  'يونيو 2026',
  'يوليو 2026',
  'أغسطس 2026',
  'سبتمبر 2026',
  'أكتوبر 2026',
  'نوفمبر 2026',
  'ديسمبر 2026',
];

const List<String> kArabicWeekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

String formatFullTimestamp(DateTime dt) {
  final dayName = kArabicWeekdays[(dt.weekday - 1).clamp(0, 6)];
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$dayName • $y-$m-$d • $hh:$mm';
}

String utcGreeting() {
  final utcHour = DateTime.now().toUtc().hour;
  return utcHour < 12 ? 'صباح الخير' : 'مساء الخير';
}

bool isValidMultilingualUsername(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty || trimmed.length > 64) return false;
  if (trimmed.contains(' ')) return false;
  return RegExp(r'^[a-zA-Z0-9\u0600-\u06FF@#_.-]+$').hasMatch(trimmed);
}

bool isValidAdminUsername(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty || trimmed.length > 64) return false;
  if (trimmed.contains(' ')) return false;
  return RegExp(r'^[a-zA-Z0-9\u0600-\u06FF@#_.-]+$').hasMatch(trimmed);
}

bool isStrongPassword(String password) {
  if (password.length < 8) return false;
  final hasLetter = RegExp(r'[a-zA-Z\u0600-\u06FF]').hasMatch(password);
  final hasDigit = RegExp(r'[0-9]').hasMatch(password);
  return hasLetter && hasDigit;
}

class PasswordSecurityUtil {
  static const String _hashPrefix = 'DAWADIYA_PBKDF2_V1\$';

  static String _fnv1a64Hex(String input) {
    BigInt hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final BigInt prime = BigInt.parse('100000001b3', radix: 16);
    final BigInt mask = BigInt.parse('ffffffffffffffff', radix: 16);
    final bytes = utf8.encode(input);
    for (final b in bytes) {
      hash = ((hash ^ BigInt.from(b)) * prime) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  static String _stretchDigest(String password, String salt, int rounds) {
    String acc = '$salt:$password:dawadiya_2026_pepper';
    for (int i = 0; i < rounds; i++) {
      final h1 = _fnv1a64Hex('$i|$acc|$salt');
      final h2 = _fnv1a64Hex('$salt|$h1|$password|$i');
      final h3 = _fnv1a64Hex('$h2|$acc|$i');
      final h4 = _fnv1a64Hex('$password|$h3|$h1');
      acc = '$h1$h2$h3$h4';
    }
    return acc;
  }

  static bool isHashed(String stored) => stored.startsWith(_hashPrefix);

  static String hashPassword(String plainPassword) {
    final now = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
    final salt = _fnv1a64Hex('salt_\$now_\${plainPassword.length}');
    final digest = _stretchDigest(plainPassword, salt, 600);
    return '$_hashPrefix$salt\$$digest';
  }

  static bool verifyPassword(String plainPassword, String stored) {
    if (stored.isEmpty) return false;
    if (!isHashed(stored)) {
      return plainPassword == stored;
    }
    final rest = stored.substring(_hashPrefix.length);
    final idx = rest.indexOf('\$');
    if (idx <= 0) return false;
    final salt = rest.substring(0, idx);
    final expectedDigest = rest.substring(idx + 1);
    final actualDigest = _stretchDigest(plainPassword, salt, 600);
    return actualDigest == expectedDigest;
  }
}

class DepositReceiptSubmission {
  final String id;
  final String clientId;
  final String clientName;
  final String meterNumber;
  final String phone;
  final String channel;
  final double amount;
  final String receiptLabel;
  final String timestamp;
  String status;

  DepositReceiptSubmission({
    required this.id,
    required this.clientId,
    required this.clientName,
    required this.meterNumber,
    required this.phone,
    required this.channel,
    required this.amount,
    required this.receiptLabel,
    required this.timestamp,
    this.status = 'قيد المراجعة',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'clientId': clientId,
        'clientName': clientName,
        'meterNumber': meterNumber,
        'phone': phone,
        'channel': channel,
        'amount': amount,
        'receiptLabel': receiptLabel,
        'timestamp': timestamp,
        'status': status,
      };

  factory DepositReceiptSubmission.fromJson(Map<String, dynamic> json) =>
      DepositReceiptSubmission(
        id: (json['id'] ?? '').toString(),
        clientId: (json['clientId'] ?? '').toString(),
        clientName: (json['clientName'] ?? '').toString(),
        meterNumber: (json['meterNumber'] ?? '').toString(),
        phone: (json['phone'] ?? '').toString(),
        channel: (json['channel'] ?? 'تحويل بنكي').toString(),
        amount: (json['amount'] ?? 0).toDouble(),
        receiptLabel: (json['receiptLabel'] ?? '').toString(),
        timestamp: (json['timestamp'] ?? formatFullTimestamp(DateTime.now()))
            .toString(),
        status: (json['status'] ?? 'قيد المراجعة').toString(),
      );
}

class SupportAndAiConfig {
  final String supportPhone;
  final String whatsappNumber;
  final bool aiEnabled;
  final String aiProvider;
  final String invoiceQueryPromptTemplate;

  const SupportAndAiConfig({
    this.supportPhone = '',
    this.whatsappNumber = '',
    this.aiEnabled = false,
    this.aiProvider = 'webhook_ai',
    this.invoiceQueryPromptTemplate =
        'أجب باختصار ودقة عن استعلام العميل بخصوص فاتورة العداد وبيانات السداد من قاعدة بيانات الداودية.',
  });

  Map<String, dynamic> toJson() => {
        'supportPhone': supportPhone,
        'whatsappNumber': whatsappNumber,
        'aiEnabled': aiEnabled,
        'aiProvider': aiProvider,
        'invoiceQueryPromptTemplate': invoiceQueryPromptTemplate,
      };

  factory SupportAndAiConfig.fromJson(Map<String, dynamic> json) {
    return SupportAndAiConfig(
      supportPhone: (json['supportPhone'] ?? '').toString(),
      whatsappNumber: (json['whatsappNumber'] ?? '').toString(),
      aiEnabled: json['aiEnabled'] == true,
      aiProvider: (json['aiProvider'] ?? 'webhook_ai').toString(),
      invoiceQueryPromptTemplate: (json['invoiceQueryPromptTemplate'] ??
              'أجب باختصار ودقة عن استعلام العميل بخصوص فاتورة العداد وبيانات السداد من قاعدة بيانات الداودية.')
          .toString(),
    );
  }
}

enum StaffJobRole { collector, maintenance }

String staffJobRoleLabel(StaffJobRole role) {
  switch (role) {
    case StaffJobRole.collector:
      return 'محصّل';
    case StaffJobRole.maintenance:
      return 'موظف صيانة';
  }
}

class StaffAccount {
  String name;
  String employeeNumber;
  String username;
  String password;
  StaffJobRole jobRole;
  bool isActive;
  bool canManageMeters;
  bool canRecordPayments;
  bool canViewArchive;
  bool canManageMaintenance;

  StaffAccount({
    required this.name,
    required this.employeeNumber,
    required this.username,
    required this.password,
    this.jobRole = StaffJobRole.collector,
    this.isActive = true,
    this.canManageMeters = true,
    this.canRecordPayments = true,
    this.canViewArchive = true,
    this.canManageMaintenance = false,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'employeeNumber': employeeNumber,
        'username': username,
        'password': password,
        'jobRole': jobRole.name,
        'isActive': isActive,
        'canManageMeters': canManageMeters,
        'canRecordPayments': canRecordPayments,
        'canViewArchive': canViewArchive,
        'canManageMaintenance': canManageMaintenance,
      };

  factory StaffAccount.fromJson(Map<String, dynamic> json) {
    final roleStr = (json['jobRole'] ?? 'collector').toString();
    final role = roleStr == 'maintenance'
        ? StaffJobRole.maintenance
        : StaffJobRole.collector;
    return StaffAccount(
      name: (json['name'] ?? json['username'] ?? '').toString(),
      employeeNumber: (json['employeeNumber'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      password: (json['password'] ?? '').toString(),
      jobRole: role,
      isActive: json['isActive'] is bool ? json['isActive'] as bool : true,
      canManageMeters: json['canManageMeters'] is bool
          ? json['canManageMeters'] as bool
          : (role == StaffJobRole.collector),
      canRecordPayments: json['canRecordPayments'] is bool
          ? json['canRecordPayments'] as bool
          : (role == StaffJobRole.collector),
      canViewArchive: json['canViewArchive'] is bool
          ? json['canViewArchive'] as bool
          : (role == StaffJobRole.collector),
      canManageMaintenance: json['canManageMaintenance'] is bool
          ? json['canManageMaintenance'] as bool
          : (role == StaffJobRole.maintenance),
    );
  }
}

class AdminLoginSession {
  final String sessionId;
  final String deviceLabel;
  final String loginTime;
  String lastActivity;
  bool isActive;

  AdminLoginSession({
    required this.sessionId,
    required this.deviceLabel,
    required this.loginTime,
    required this.lastActivity,
    this.isActive = true,
  });

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'deviceLabel': deviceLabel,
        'loginTime': loginTime,
        'lastActivity': lastActivity,
        'isActive': isActive,
      };

  factory AdminLoginSession.fromJson(Map<String, dynamic> json) =>
      AdminLoginSession(
        sessionId: (json['sessionId'] ?? '').toString(),
        deviceLabel: (json['deviceLabel'] ?? 'جهاز المسؤول').toString(),
        loginTime: (json['loginTime'] ?? '').toString(),
        lastActivity: (json['lastActivity'] ?? '').toString(),
        isActive: json['isActive'] is bool ? json['isActive'] as bool : true,
      );
}

class SecurityEventLog {
  final String id;
  final String eventType;
  final String description;
  final String deviceInfo;
  final String timestamp;

  SecurityEventLog({
    required this.id,
    required this.eventType,
    required this.description,
    required this.deviceInfo,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'eventType': eventType,
        'description': description,
        'deviceInfo': deviceInfo,
        'timestamp': timestamp,
      };

  factory SecurityEventLog.fromJson(Map<String, dynamic> json) =>
      SecurityEventLog(
        id: (json['id'] ?? '').toString(),
        eventType: (json['eventType'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
        deviceInfo: (json['deviceInfo'] ?? '').toString(),
        timestamp: (json['timestamp'] ?? '').toString(),
      );
}

class MaintenanceSparePart {
  final String id;
  final String requestId;
  final String partName;
  final int quantity;
  final double unitCost;
  final String recordedAt;

  MaintenanceSparePart({
    required this.id,
    required this.requestId,
    required this.partName,
    required this.quantity,
    required this.unitCost,
    required this.recordedAt,
  });

  double get totalCost => quantity * unitCost;

  Map<String, dynamic> toJson() => {
        'id': id,
        'requestId': requestId,
        'partName': partName,
        'quantity': quantity,
        'unitCost': unitCost,
        'recordedAt': recordedAt,
      };

  factory MaintenanceSparePart.fromJson(Map<String, dynamic> json) =>
      MaintenanceSparePart(
        id: (json['id'] ?? '').toString(),
        requestId: (json['requestId'] ?? '').toString(),
        partName: (json['partName'] ?? '').toString(),
        quantity: (json['quantity'] ?? 1) as int,
        unitCost: (json['unitCost'] ?? 0).toDouble(),
        recordedAt: (json['recordedAt'] ?? '').toString(),
      );
}

class MaintenanceWageRecord {
  final String id;
  final String requestId;
  final String technicianUsername;
  final String technicianName;
  final double wageAmount;
  final double extraExpenses;
  final String notes;
  final String recordedAt;

  MaintenanceWageRecord({
    required this.id,
    required this.requestId,
    required this.technicianUsername,
    required this.technicianName,
    required this.wageAmount,
    this.extraExpenses = 0,
    this.notes = '',
    required this.recordedAt,
  });

  double get totalCost => wageAmount + extraExpenses;

  Map<String, dynamic> toJson() => {
        'id': id,
        'requestId': requestId,
        'technicianUsername': technicianUsername,
        'technicianName': technicianName,
        'wageAmount': wageAmount,
        'extraExpenses': extraExpenses,
        'notes': notes,
        'recordedAt': recordedAt,
      };

  factory MaintenanceWageRecord.fromJson(Map<String, dynamic> json) =>
      MaintenanceWageRecord(
        id: (json['id'] ?? '').toString(),
        requestId: (json['requestId'] ?? '').toString(),
        technicianUsername: (json['technicianUsername'] ?? '').toString(),
        technicianName: (json['technicianName'] ?? '').toString(),
        wageAmount: (json['wageAmount'] ?? 0).toDouble(),
        extraExpenses: (json['extraExpenses'] ?? 0).toDouble(),
        notes: (json['notes'] ?? '').toString(),
        recordedAt: (json['recordedAt'] ?? '').toString(),
      );
}

class MaintenanceInvoiceRecord {
  final String id;
  final String requestId;
  final String meterNumber;
  final String workSummary;
  final double partsCost;
  final double laborCost;
  final double extraCost;
  final String createdAt;

  MaintenanceInvoiceRecord({
    required this.id,
    required this.requestId,
    required this.meterNumber,
    required this.workSummary,
    required this.partsCost,
    required this.laborCost,
    required this.extraCost,
    required this.createdAt,
  });

  double get grandTotal => partsCost + laborCost + extraCost;

  Map<String, dynamic> toJson() => {
        'id': id,
        'requestId': requestId,
        'meterNumber': meterNumber,
        'workSummary': workSummary,
        'partsCost': partsCost,
        'laborCost': laborCost,
        'extraCost': extraCost,
        'createdAt': createdAt,
      };

  factory MaintenanceInvoiceRecord.fromJson(Map<String, dynamic> json) =>
      MaintenanceInvoiceRecord(
        id: (json['id'] ?? '').toString(),
        requestId: (json['requestId'] ?? '').toString(),
        meterNumber: (json['meterNumber'] ?? '').toString(),
        workSummary: (json['workSummary'] ?? '').toString(),
        partsCost: (json['partsCost'] ?? 0).toDouble(),
        laborCost: (json['laborCost'] ?? 0).toDouble(),
        extraCost: (json['extraCost'] ?? 0).toDouble(),
        createdAt: (json['createdAt'] ?? '').toString(),
      );
}

class MaintenanceRequestRecord {
  final String id;
  String meterNumber;
  String clientName;
  String zoneName;
  String squareName;
  String faultReason;
  String problemDescription;
  String status; // 'جديد', 'جاري التنفيذ', 'مكتمل'
  String assignedTechUsername;
  String assignedTechName;
  String createdAt;
  String completedAt;

  MaintenanceRequestRecord({
    required this.id,
    required this.meterNumber,
    this.clientName = '',
    this.zoneName = '',
    this.squareName = '',
    required this.faultReason,
    required this.problemDescription,
    this.status = 'جديد',
    this.assignedTechUsername = '',
    this.assignedTechName = '',
    required this.createdAt,
    this.completedAt = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'meterNumber': meterNumber,
        'clientName': clientName,
        'zoneName': zoneName,
        'squareName': squareName,
        'faultReason': faultReason,
        'problemDescription': problemDescription,
        'status': status,
        'assignedTechUsername': assignedTechUsername,
        'assignedTechName': assignedTechName,
        'createdAt': createdAt,
        'completedAt': completedAt,
      };

  factory MaintenanceRequestRecord.fromJson(Map<String, dynamic> json) =>
      MaintenanceRequestRecord(
        id: (json['id'] ?? '').toString(),
        meterNumber: (json['meterNumber'] ?? '').toString(),
        clientName: (json['clientName'] ?? '').toString(),
        zoneName: (json['zoneName'] ?? '').toString(),
        squareName: (json['squareName'] ?? '').toString(),
        faultReason: (json['faultReason'] ?? '').toString(),
        problemDescription: (json['problemDescription'] ?? '').toString(),
        status: (json['status'] ?? 'جديد').toString(),
        assignedTechUsername: (json['assignedTechUsername'] ?? '').toString(),
        assignedTechName: (json['assignedTechName'] ?? '').toString(),
        createdAt: (json['createdAt'] ?? '').toString(),
        completedAt: (json['completedAt'] ?? '').toString(),
      );
}

class MeterRecord {
  final String id;
  String clientName;
  String meterUsername;
  String meterNumber;
  String phone;
  String email;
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

  MeterRecord({
    required this.id,
    required this.clientName,
    required this.meterUsername,
    required this.meterNumber,
    this.phone = '',
    this.email = '',
    this.password = '1111',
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
  })  : billedMonths = billedMonths ?? ['ديسمبر 2026'],
        paidMonths = paidMonths ?? <String>{},
        createdAt = createdAt ?? formatFullTimestamp(DateTime.now()),
        customMonthAmounts = customMonthAmounts ?? <String, double>{},
        monthNotes = monthNotes ?? <String, String>{};

  double get consumption {
    final diff = currentReading - previousReading;
    return diff > 0 ? diff : 0;
  }

  double get baseAmount => consumption * tariffPerUnit;

  double standardAmountForMonth(String month) {
    if (!billedMonths.contains(month)) return 0;
    final perMonth = baseAmount > 0
        ? baseAmount / (billedMonths.isEmpty ? 1 : billedMonths.length)
        : 35.0;
    return double.parse(perMonth.toStringAsFixed(2));
  }

  double amountForMonth(String month) {
    if (customMonthAmounts.containsKey(month)) {
      return double.parse((customMonthAmounts[month] ?? 0).toStringAsFixed(2));
    }
    if (!billedMonths.contains(month)) return 0;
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

  double get totalPaidAmount {
    double sum = 0;
    for (final m in paidMonths) {
      sum += amountForMonth(m);
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  double get totalUnpaidAmount {
    final rem = totalBilledAmount - totalPaidAmount;
    return double.parse(rem.toStringAsFixed(2));
  }

  bool isMonthPaid(String month) => paidMonths.contains(month);

  List<String> get unpaidMonths =>
      billedMonths.where((m) => !paidMonths.contains(m)).toList();

  Map<String, dynamic> toJson() => {
        'id': id,
        'clientName': clientName,
        'meterUsername': meterUsername,
        'meterNumber': meterNumber,
        'phone': phone,
        'email': email,
        'password': password,
        'previousReading': previousReading,
        'currentReading': currentReading,
        'tariffPerUnit': tariffPerUnit,
        'billedMonths': billedMonths,
        'paidMonths': paidMonths.toList(),
        'lastPaidAmount': lastPaidAmount,
        'lastPaidDate': lastPaidDate,
        'createdMonth': createdMonth,
        'createdAt': createdAt,
        'walletBalance': walletBalance,
        'invoiceNote': invoiceNote,
        'customMonthAmounts': customMonthAmounts,
        'monthNotes': monthNotes,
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
    return MeterRecord(
      id: (json['id'] ?? '').toString(),
      clientName: (json['clientName'] ?? json['meterUsername'] ?? '').toString(),
      meterUsername: (json['meterUsername'] ?? '').toString(),
      meterNumber: (json['meterNumber'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      password: (json['password'] ?? '1111').toString(),
      previousReading: (json['previousReading'] ?? 0).toDouble(),
      currentReading: (json['currentReading'] ?? 0).toDouble(),
      tariffPerUnit: (json['tariffPerUnit'] ?? 3.5).toDouble(),
      billedMonths: (json['billedMonths'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          ['ديسمبر 2026'],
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
    );
  }
}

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
  String adminUsername = 'admin';
  String adminDisplayName = 'المسؤول العام';
  String adminPassword;
  String adminEmail;
  bool adminTwoFactorEnabled = false;
  String adminTwoFactorPin = '2026';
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
  List<MaintenanceRequestRecord> maintenanceRequests = [];
  List<MaintenanceInvoiceRecord> maintenanceInvoices = [];
  List<MaintenanceSparePart> maintenanceSpareParts = [];
  List<MaintenanceWageRecord> maintenanceWages = [];
  SupportAndAiConfig supportConfig = const SupportAndAiConfig();
  SecurityLockState securityLock = SecurityLockState();

  DawadiyaStore({
    String? adminPassword,
    String? adminEmail,
  })  : adminPassword = adminPassword ?? PasswordSecurityUtil.hashPassword('1234'),
        adminEmail = adminEmail ?? '';

  Map<String, dynamic> toJson() => {
        'adminUsername': adminUsername,
        'adminDisplayName': adminDisplayName,
        'adminPassword': adminPassword,
        'adminEmail': adminEmail,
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
        'maintenanceRequests':
            maintenanceRequests.map((e) => e.toJson()).toList(),
        'maintenanceInvoices':
            maintenanceInvoices.map((e) => e.toJson()).toList(),
        'maintenanceSpareParts':
            maintenanceSpareParts.map((e) => e.toJson()).toList(),
        'maintenanceWages': maintenanceWages.map((e) => e.toJson()).toList(),
        'supportConfig': supportConfig.toJson(),
        'securityLock': securityLock.toJson(),
      };

  factory DawadiyaStore.fromJson(Map<String, dynamic> json) {
    final rawPass =
        (json['adminPassword'] ?? json['ownerPassword'] ?? '1234').toString();
    final hashedPass = PasswordSecurityUtil.isHashed(rawPass)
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
    s.adminTwoFactorEnabled = json['adminTwoFactorEnabled'] is bool
        ? json['adminTwoFactorEnabled'] as bool
        : false;
    s.adminTwoFactorPin =
        (json['adminTwoFactorPin'] ?? '2026').toString();
    s.defaultUnitPrice = (json['defaultUnitPrice'] ?? 3.5).toDouble();
    s.kuraimiAccount = (json['kuraimiAccount'] ?? '').toString();
    s.jaibWalletAccount = (json['jaibWalletAccount'] ?? '').toString();
    s.customPaymentAccount = (json['customPaymentAccount'] ?? '').toString();
    if (json['staffAccounts'] is List) {
      s.staffAccounts = (json['staffAccounts'] as List)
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
    if (json['maintenanceRequests'] is List) {
      s.maintenanceRequests = (json['maintenanceRequests'] as List)
          .map((e) =>
              MaintenanceRequestRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['maintenanceInvoices'] is List) {
      s.maintenanceInvoices = (json['maintenanceInvoices'] as List)
          .map((e) =>
              MaintenanceInvoiceRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['maintenanceSpareParts'] is List) {
      s.maintenanceSpareParts = (json['maintenanceSpareParts'] as List)
          .map((e) =>
              MaintenanceSparePart.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['maintenanceWages'] is List) {
      s.maintenanceWages = (json['maintenanceWages'] as List)
          .map((e) =>
              MaintenanceWageRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList();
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

String arabicNumberToWords(int number) {
  if (number == 0) return 'صفر';
  if (number < 0) return 'سالب ${arabicNumberToWords(-number)}';

  const ones = [
    '',
    'واحد',
    'اثنان',
    'ثلاثة',
    'أربعة',
    'خمسة',
    'ستة',
    'سبعة',
    'ثمانية',
    'تسعة',
    'عشرة',
    'أحد عشر',
    'اثنا عشر',
    'ثلاثة عشر',
    'أربعة عشر',
    'خمسة عشر',
    'ستة عشر',
    'سبعة عشر',
    'ثمانية عشر',
    'تسعة عشر',
  ];
  const tens = [
    '',
    '',
    'عشرون',
    'ثلاثون',
    'أربعون',
    'خمسون',
    'ستون',
    'سبعون',
    'ثمانون',
    'تسعون',
  ];
  const hundreds = [
    '',
    'مائة',
    'مائتان',
    'ثلاثمائة',
    'أربعمائة',
    'خمسمائة',
    'ستمائة',
    'سبعمائة',
    'ثمانمائة',
    'تسعمائة',
  ];

  String underThousand(int n) {
    final parts = <String>[];
    final h = n ~/ 100;
    final rem = n % 100;
    if (h > 0) parts.add(hundreds[h]);
    if (rem > 0) {
      if (rem < 20) {
        parts.add(ones[rem]);
      } else {
        final t = rem ~/ 10;
        final o = rem % 10;
        if (o > 0) {
          parts.add('${ones[o]} و${tens[t]}');
        } else {
          parts.add(tens[t]);
        }
      }
    }
    return parts.join(' و');
  }

  final parts = <String>[];
  final thousands = number ~/ 1000;
  final remainder = number % 1000;

  if (thousands > 0) {
    if (thousands == 1) {
      parts.add('ألف');
    } else if (thousands == 2) {
      parts.add('ألفان');
    } else if (thousands >= 3 && thousands <= 10) {
      parts.add('${underThousand(thousands)} آلاف');
    } else {
      parts.add('${underThousand(thousands)} ألف');
    }
  }
  if (remainder > 0) {
    parts.add(underThousand(remainder));
  }
  return parts.join(' و');
}

// [تعديل #5] ضبط أحجام خطوط الفاتورة لتكون واضحة ومتناسقة دون تكسر أو قص
class OfficialWaterInvoiceSheet extends StatelessWidget {
  final MeterRecord meter;
  final String monthLabel;
  final double unitPrice;
  final bool singlePageCompact;

  const OfficialWaterInvoiceSheet({
    super.key,
    required this.meter,
    required this.monthLabel,
    required this.unitPrice,
    this.singlePageCompact = false,
  });

  Widget _cell(
    String text, {
    bool isHeader = false,
    Color? textColor,
    Color? bgColor,
    Alignment align = Alignment.center,
    double fontSize = 8.5,
    FontWeight? weight,
    EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 2, vertical: 2.5),
  }) {
    return Container(
      alignment: align,
      padding: padding,
      color: bgColor ?? (isHeader ? const Color(0xFFDCE8F5) : Colors.white),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 2,
          softWrap: true,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight:
                weight ?? (isHeader ? FontWeight.bold : FontWeight.w600),
            color: textColor ??
                (isHeader ? const Color(0xFF0F2D52) : Colors.black87),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final consumption = meter.consumption;
    final consumptionCost = meter.customMonthAmounts.containsKey(monthLabel)
        ? meter.customMonthAmounts[monthLabel]!
        : (consumption * unitPrice);
    final subFee = meter.subscriptionFee;
    final otherFee = meter.otherFees;
    final arrears = meter.previousArrears > 0
        ? meter.previousArrears
        : (meter.totalUnpaidAmount > consumptionCost
            ? meter.totalUnpaidAmount - consumptionCost
            : 0.0);
    final grandTotal = consumptionCost + subFee + otherFee + arrears;
    final paidVal =
        meter.isMonthPaid(monthLabel) ? grandTotal : meter.paidInPeriod;
    final balanceDue = grandTotal - paidVal;
    final intTotal = balanceDue.round();
    final wordsAmount =
        '${arabicNumberToWords(intTotal < 0 ? 0 : intTotal)} ريال يمني لاغير';

    const borderSide = BorderSide(color: Color(0xFF2B4C7E), width: 0.85);
    const tableBorder = TableBorder(
      top: borderSide,
      bottom: borderSide,
      left: borderSide,
      right: borderSide,
      horizontalInside: borderSide,
      verticalInside: borderSide,
    );

    final fHeader = singlePageCompact ? 7.5 : 8.5;
    final fBody = singlePageCompact ? 7.8 : 9.0;
    final cellPad = singlePageCompact
        ? const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2)
        : const EdgeInsets.symmetric(horizontal: 3, vertical: 3);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(singlePageCompact ? 5 : 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFF1B365D), width: 1.3),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'مشروع مياه الداودية',
                      style: TextStyle(
                        fontSize: singlePageCompact ? 9.5 : 11.5,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF102A43),
                      ),
                    ),
                    Text(
                      'الحديدة - القناوص - الداودية',
                      style: TextStyle(
                        fontSize: singlePageCompact ? 8.0 : 9.5,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF102A43),
                      ),
                    ),
                    Text(
                      '733448205-783366926',
                      style: TextStyle(
                        fontSize: singlePageCompact ? 7.8 : 9.0,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF102A43),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 3,
                child: Column(
                  children: [
                    Container(
                      width: singlePageCompact ? 26 : 36,
                      height: singlePageCompact ? 26 : 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFE3F2FD),
                        border: Border.all(
                          color: const Color(0xFF1565C0),
                          width: 1.3,
                        ),
                      ),
                      child: Icon(
                        Icons.water_drop,
                        color: const Color(0xFF1565C0),
                        size: singlePageCompact ? 15 : 20,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: singlePageCompact ? 6 : 10,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: const Color(0xFF1B365D),
                          width: 1.0,
                        ),
                        borderRadius: BorderRadius.circular(4),
                        color: const Color(0xFFF0F6FC),
                      ),
                      child: Text(
                        'فاتورة المياه',
                        style: TextStyle(
                          fontSize: singlePageCompact ? 8.5 : 10.5,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF0F2D52),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Aldawdia Water Project',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: singlePageCompact ? 8.2 : 10.0,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF102A43),
                      ),
                    ),
                    Text(
                      'Alhodidah - Alqanawis - Aldawdia',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: singlePageCompact ? 7.2 : 8.5,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF102A43),
                      ),
                    ),
                    Text(
                      '733448205-783366926',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: singlePageCompact ? 7.2 : 8.5,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF102A43),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: singlePageCompact ? 3 : 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'الرقم : ${meter.receiptSerial.isEmpty ? '-' : meter.receiptSerial}  |  تاريخ الإصدار: $monthLabel',
                  style: TextStyle(
                    fontSize: singlePageCompact ? 7.8 : 9.2,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF102A43),
                  ),
                ),
              ),
              if (meter.disconnectionWarning)
                Text(
                  'إنذار فصل الخدمة',
                  style: TextStyle(
                    fontSize: singlePageCompact ? 7.8 : 9.2,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFFC62828),
                    decoration: TextDecoration.underline,
                  ),
                ),
            ],
          ),
          SizedBox(height: singlePageCompact ? 3 : 5),
          Table(
            border: tableBorder,
            columnWidths: const {
              0: FlexColumnWidth(1.1),
              1: FlexColumnWidth(1.1),
              2: FlexColumnWidth(1.8),
              3: FlexColumnWidth(1.2),
              4: FlexColumnWidth(1.0),
              5: FlexColumnWidth(1.2),
              6: FlexColumnWidth(1.2),
              7: FlexColumnWidth(1.0),
            },
            children: [
              TableRow(
                children: [
                  _cell('رقم المشترك',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.meterNumber.isEmpty ? '-' : meter.meterNumber,
                      fontSize: fBody, padding: cellPad),
                  _cell('اسم المشترك',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.clientName.isEmpty ? '-' : meter.clientName,
                      fontSize: fBody, padding: cellPad),
                  _cell('رقم العداد',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.meterNumber.isEmpty ? '-' : meter.meterNumber,
                      fontSize: fBody, padding: cellPad),
                  _cell('رقم الحساب',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.accountNumber.isEmpty ? '-' : meter.accountNumber,
                      fontSize: fBody, padding: cellPad),
                ],
              ),
              TableRow(
                children: [
                  _cell('المنطقة',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.zoneName.isEmpty ? '-' : meter.zoneName,
                      fontSize: fBody, padding: cellPad),
                  _cell('المربع',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(
                    meter.squareName.trim().isNotEmpty
                        ? meter.squareName
                        : (meter.zoneName.isEmpty ? '-' : meter.zoneName),
                    fontSize: fBody,
                    padding: cellPad,
                  ),
                  _cell('رقم التلفون',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.phone.isEmpty ? '0' : meter.phone,
                      fontSize: fBody, padding: cellPad),
                  _cell('الحالة',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(
                    meter.isMonthPaid(monthLabel) ? 'مسدد' : 'غير مسدد',
                    fontSize: fBody,
                    padding: cellPad,
                    textColor: meter.isMonthPaid(monthLabel)
                        ? const Color(0xFF1B5E20)
                        : const Color(0xFFC62828),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(height: singlePageCompact ? 3 : 5),
          Table(
            border: tableBorder,
            columnWidths: const {
              0: FlexColumnWidth(1.15),
              1: FlexColumnWidth(1.1),
              2: FlexColumnWidth(1.0),
              3: FlexColumnWidth(1.0),
              4: FlexColumnWidth(1.2),
              5: FlexColumnWidth(1.1),
              6: FlexColumnWidth(1.0),
              7: FlexColumnWidth(1.0),
              8: FlexColumnWidth(1.1),
            },
            children: [
              TableRow(
                children: [
                  _cell('القراءة السابقة',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('القراءة الحالية',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('الاستهلاك',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('سعر الوحدة',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('تكلفة الاستهلاك',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('رسوم الاشتراك',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('رسوم أخرى',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('المتأخرات',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('الإجمالي',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                ],
              ),
              TableRow(
                children: [
                  _cell(meter.previousReading.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell(meter.currentReading.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell(consumption.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell(unitPrice.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell(consumptionCost.toStringAsFixed(0),
                      fontSize: fBody, padding: cellPad),
                  _cell(subFee.toStringAsFixed(0),
                      fontSize: fBody, padding: cellPad),
                  _cell(otherFee.toStringAsFixed(0),
                      fontSize: fBody, padding: cellPad),
                  _cell(arrears.toStringAsFixed(0),
                      fontSize: fBody, padding: cellPad),
                  _cell(
                    grandTotal.toStringAsFixed(0),
                    fontSize: fBody,
                    padding: cellPad,
                    weight: FontWeight.bold,
                    textColor: const Color(0xFF0F2D52),
                  ),
                ],
              ),
              TableRow(
                children: [
                  _cell('المتبقـي عدات السـابقة',
                      isHeader: true,
                      fontSize: singlePageCompact ? 7.0 : 8.0,
                      padding: cellPad),
                  _cell(arrears.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell('المحصل',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.collectorName.isEmpty ? '-' : meter.collectorName,
                      fontSize: singlePageCompact ? 7.2 : 8.2,
                      padding: cellPad),
                  _cell('رقم التلفون',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.collectorPhone.isEmpty ? '-' : meter.collectorPhone,
                      fontSize: singlePageCompact ? 7.2 : 8.2,
                      padding: cellPad),
                  _cell('المدفوعات +',
                      isHeader: true,
                      fontSize: fHeader,
                      padding: cellPad,
                      textColor: const Color(0xFFC62828)),
                  _cell(paidVal.toStringAsFixed(0),
                      fontSize: fBody, padding: cellPad),
                  _cell(
                    balanceDue.toStringAsFixed(0),
                    fontSize: fBody,
                    padding: cellPad,
                    bgColor: const Color(0xFFFFEBEE),
                    textColor: const Color(0xFFC62828),
                    weight: FontWeight.bold,
                  ),
                ],
              ),
            ],
          ),
          SizedBox(height: singlePageCompact ? 3 : 5),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: singlePageCompact ? 4 : 6,
              vertical: singlePageCompact ? 2 : 3.5,
            ),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFF2B4C7E), width: 0.85),
              color: const Color(0xFFF8FAFC),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'عليكم مبلغ وقدره : ',
                      style: TextStyle(
                        fontSize: singlePageCompact ? 7.8 : 9.0,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF1565C0),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        wordsAmount,
                        style: TextStyle(
                          fontSize: singlePageCompact ? 7.8 : 9.0,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFC62828)),
                        color: const Color(0xFFFFEBEE),
                      ),
                      child: Text(
                        'عليكم: ${balanceDue.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontSize: singlePageCompact ? 7.8 : 9.0,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFFC62828),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'ملاحظات: ${meter.invoiceNote.trim().isNotEmpty ? meter.invoiceNote.trim() : 'نرجوا منكم التكرم بسداد ما عليكم من مديونية مالم سيتم الفصل من قبل ادارة المشروع'}',
                  style: TextStyle(
                    fontSize: singlePageCompact ? 7.4 : 8.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFC62828),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: singlePageCompact ? 2 : 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'عدد الدفعات : 1',
                style: TextStyle(
                  fontSize: singlePageCompact ? 7.2 : 8.2,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'تاريخ المركز الرئيسي : 01337573  |  الموظف: مدير المركز',
                    style: TextStyle(
                      fontSize: singlePageCompact ? 7.2 : 8.2,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class DawadiyaApp extends StatelessWidget {
  const DawadiyaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'الداودية',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0E6BA8),
        scaffoldBackgroundColor: const Color(0xFFF3F7FA),
        fontFamily: 'Roboto',
      ),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const DawadiyaControllerScreen(),
    );
  }
}

class QuranMarqueeBanner extends StatefulWidget {
  final String text;
  const QuranMarqueeBanner({super.key, required this.text});

  @override
  State<QuranMarqueeBanner> createState() => _QuranMarqueeBannerState();
}

class _QuranMarqueeBannerState extends State<QuranMarqueeBanner> {
  final ScrollController _scrollController = ScrollController();
  Timer? _timer;
  double _position = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 35), (_) {
      if (!_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      _position += 1.15;
      if (_position >= maxExtent) {
        _position = 0;
      }
      _scrollController.jumpTo(_position);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repeatedText =
        '${widget.text}     ✦     ${widget.text}     ✦     ${widget.text}';
    return Container(
      height: 40,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0A2540), Color(0xFF145374), Color(0xFF0A2540)],
        ),
        border: Border(
          bottom: BorderSide(
            color: const Color(0xFFFFD54F).withOpacity(0.55),
            width: 1.2,
          ),
        ),
      ),
      child: SingleChildScrollView(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              repeatedText,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                color: Color(0xFFFFF1A8),
                fontSize: 14.5,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RoyalBackground extends StatelessWidget {
  final Widget child;
  const RoyalBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Color(0xFFEAF2F8),
            Color(0xFFF6F9FC),
            Color(0xFFE2ECF5),
          ],
        ),
      ),
      child: child,
    );
  }
}

enum UserRoleType { none, admin, staff, client }

class SessionInfo {
  final UserRoleType role;
  final String displayName;
  final String username;
  final String sessionId;
  final StaffAccount? staffAccount;
  final MeterRecord? clientMeter;

  const SessionInfo({
    required this.role,
    required this.displayName,
    required this.username,
    this.sessionId = '',
    this.staffAccount,
    this.clientMeter,
  });
}

class DawadiyaControllerScreen extends StatefulWidget {
  const DawadiyaControllerScreen({super.key});

  @override
  State<DawadiyaControllerScreen> createState() =>
      _DawadiyaControllerScreenState();
}

class _DawadiyaControllerScreenState extends State<DawadiyaControllerScreen> {
  static const String _storageKey = 'dawadiya_system_store_v2026_v19';
  DawadiyaStore _store = DawadiyaStore();
  bool _loading = true;
  SessionInfo? _session;
  Timer? _lockTicker;

  final TextEditingController _clientNameCtrl = TextEditingController();
  final TextEditingController _meterNumCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  bool _changePassAfterAuth = false;

  int _navIndex = 0;
  String _selectedMonthFilter = 'ديسمبر 2026';
  bool _revenueAllMonths = false;
  String _revenueSpecificMonth = 'ديسمبر 2026';
  String _revenueCategoryFilter = 'جميع الأصناف';
  String _searchQuery = '';
  String _auditMonthFilter = 'الكل';
  String _auditSectionFilter = 'الكل';

  // Admin Profile Control Center active view:
  // 'dashboard' (Operational), 'profile', 'security', 'staff', 'maintenance', 'settings', 'permissions', 'backup', 'notifications'
  String _adminActiveModule = 'dashboard';
  int _maintenanceSubTab = 0;
  String _maintenanceSearchQuery = '';
  void initState() {
    super.initState();
    _loadStore();
    _lockTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _store.securityLock.isLocked) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _lockTicker?.cancel();
    _clientNameCtrl.dispose();
    _meterNumCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _store = DawadiyaStore.fromJson(decoded);
      } catch (_) {
        _store = DawadiyaStore();
      }
    } else {
      _addLog(
        category: 'general',
        monthKey: 'ديسمبر 2026',
        title: 'تهيئة نظام الداودية (2026)',
        details:
            'تم تهيئة نظام الداودية لعام 2026 مع الحفظ المحلي وإدارة المسؤول والموظفين والعملاء وسجل الرقابة.',
        actor: 'النظام',
      );
      await _saveStore(persistOnly: true);
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _saveStore({bool persistOnly = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(_store.toJson()));
    if (!persistOnly && mounted) {
      setState(() {});
    }
  }

  void _addLog({
    required String category,
    required String monthKey,
    required String title,
    required String details,
    required String actor,
  }) {
    _store.logs.insert(
      0,
      AuditLogEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        category: category,
        monthKey: monthKey,
        title: title,
        details: details,
        actor: actor,
        timestamp: formatFullTimestamp(DateTime.now()),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60);
    final secs = d.inSeconds.remainder(60);
    if (hours > 0) {
      return '$hours ساعة و $mins دقيقة و $secs ثانية';
    }
    return '$mins دقيقة و $secs ثانية';
  }

  Duration _lockDurationForLevel(int level) {
    switch (level) {
      case 1:
        return const Duration(minutes: 30);
      case 2:
        return const Duration(minutes: 60);
      case 3:
        return const Duration(hours: 12);
      default:
        return const Duration(hours: 24);
    }
  }

  Future<void> _recordFailedAttempt(String label) async {
    final lock = _store.securityLock;
    lock.failedAttempts += 1;
    if (lock.failedAttempts < 3) {
      final remaining = 3 - lock.failedAttempts;
      await _saveStore();
      _showSnack(
        'بيانات الدخول غير صحيحة. محاولة رقم ${lock.failedAttempts} من 3 — متبقي لك $remaining محاولات (يسري الحظر على جميع الحسابات).',
        isError: true,
      );
    } else {
      lock.escalationLevel = (lock.escalationLevel + 1).clamp(1, 4);
      final dur = _lockDurationForLevel(lock.escalationLevel);
      lock.lockedUntil = DateTime.now().add(dur);
      lock.failedAttempts = 0;

      _addLog(
        category: 'general',
        monthKey: _selectedMonthFilter,
        title: 'تنبيه أمني: حظر شامل لمحاولات الدخول',
        details:
            'تم تجاوز المحاولات الخاطئة (المستوى ${lock.escalationLevel}) للمدخل "$label" وتم حظر جميع محاولات الدخول مؤقتاً لمدة ${_formatDuration(dur)}.',
        actor: 'النظام الأمني',
      );
      await _saveStore();
      _showSnack(
        'تم تجاوز المحاولات المسموحة! تم حظر جميع محاولات الدخول لمدة ${_formatDuration(dur)}.',
        isError: true,
      );
    }
  }

  Future<void> _handleCustomerLogin() async {
    final lock = _store.securityLock;
    if (lock.isLocked) {
      _showSnack(
        'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(lock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final cName = _clientNameCtrl.text.trim();
    final mNum = _meterNumCtrl.text.trim();
    final p = _passCtrl.text;

    if (cName.isEmpty || mNum.isEmpty || p.isEmpty) {
      _showSnack('يرجى إدخال اسم العميل، رقم العداد، وكلمة المرور.',
          isError: true);
      return;
    }

    MeterRecord? matchedMeter;
    for (final m in _store.meters) {
      if (m.meterNumber.trim() == mNum &&
          m.clientName.trim() == cName &&
          m.password == p) {
        matchedMeter = m;
        break;
      }
    }

    if (matchedMeter == null) {
      await _recordFailedAttempt('عميل: $cName / $mNum');
      return;
    }

    lock.failedAttempts = 0;
    lock.lockedUntil = null;
    await _saveStore(persistOnly: true);

    final session = SessionInfo(
      role: UserRoleType.client,
      displayName: matchedMeter.clientName,
      username: matchedMeter.meterUsername,
      clientMeter: matchedMeter,
    );

    if (_changePassAfterAuth) {
      final newPass = await _promptNewPassword(session.displayName);
      if (newPass != null && newPass.isNotEmpty) {
        matchedMeter.password = newPass;
        _addLog(
          category: 'password',
          monthKey: _selectedMonthFilter,
          title: 'تغيير كلمة المرور بعد التحقق',
          details:
              'قام العميل (${matchedMeter.clientName} - عداد ${matchedMeter.meterNumber}) بتغيير كلمة المرور وحفظها.',
          actor: matchedMeter.clientName,
        );
        await _saveStore();
      }
    }

    _passCtrl.clear();
    setState(() {
      _session = session;
      _navIndex = 0;
    });

    _showSnack('مرحبا ${session.displayName} ${utcGreeting()}');
  }

  void _addSecurityEvent({
    required String eventType,
    required String description,
    String deviceInfo = 'الجهاز الحالي (Android)',
  }) {
    _store.securityEvents.insert(
      0,
      SecurityEventLog(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        eventType: eventType,
        description: description,
        deviceInfo: deviceInfo,
        timestamp: formatFullTimestamp(DateTime.now()),
      ),
    );
  }

  Future<bool> _verifyAdminIdentityDialog({String reason = 'تأكيد هوية المسؤول'}) async {
    final passCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.verified_user, color: Color(0xFF0A2540)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  reason,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'لأمان حساب المسؤول، يرجى إدخال كلمة المرور الحالية للمتابعة.',
                style: TextStyle(fontSize: 13, color: Colors.black87),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة مرور المسؤول الحالية',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_store.adminTwoFactorEnabled) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'رمز التحقق بخطوتين (2FA)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(
                  err!,
                  style: const TextStyle(
                    color: Color(0xFFB3261E),
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final passOk = PasswordSecurityUtil.verifyPassword(
                  passCtrl.text,
                  _store.adminPassword,
                );
                final pinOk = !_store.adminTwoFactorEnabled ||
                    pinCtrl.text.trim() == _store.adminTwoFactorPin.trim();
                if (!passOk || !pinOk) {
                  setLocal(() {
                    err = !passOk
                        ? 'كلمة مرور المسؤول غير صحيحة.'
                        : 'رمز التحقق بخطوتين (2FA) غير صحيح.';
                  });
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('تأكيد الهوية'),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  Future<void> _openEmployeeSwipeLogin() async {
    await _loadStore();
    if (!mounted) return;

    if (_store.securityLock.isLocked) {
      _showSnack(
        'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String? errorMsg;
    bool submitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isLockedNow = _store.securityLock.isLocked;
          return Padding(
            padding: EdgeInsets.only(
              left: 18,
              right: 18,
              top: 18,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.badge_outlined, color: Color(0xFF0E6BA8)),
                    SizedBox(width: 8),
                    Text(
                      'دخول الموظف (محصّل / فني صيانة)',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0A2540),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'أدخل اسم المستخدم (عربي أو إنجليزي أو كلاهما مع أرقام ورموز) وكلمة المرور.',
                  style: TextStyle(fontSize: 12.5, color: Colors.black54),
                ),
                const SizedBox(height: 14),
                if (isLockedNow)
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEDEA),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFB3261E)),
                    ),
                    child: Text(
                      'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
                      style: const TextStyle(
                        color: Color(0xFFB3261E),
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                TextField(
                  controller: userCtrl,
                  enabled: !isLockedNow,
                  decoration: const InputDecoration(
                    labelText: 'اسم المستخدم',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  enabled: !isLockedNow,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور',
                    prefixIcon: Icon(Icons.lock_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorMsg!,
                    style: const TextStyle(
                      color: Color(0xFFB3261E),
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: (submitting || isLockedNow)
                      ? null
                      : () async {
                          setLocal(() {
                            submitting = true;
                            errorMsg = null;
                          });
                          await _loadStore();
                          if (_store.securityLock.isLocked) {
                            setLocal(() {
                              submitting = false;
                              errorMsg =
                                  'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}';
                            });
                            return;
                          }
                          final u = userCtrl.text.trim();
                          final p = passCtrl.text;

                          if (!isValidMultilingualUsername(u) || p.isEmpty) {
                            await _recordFailedAttempt(
                                'موظف (إدخال ناقص/غير صالح): $u');
                            setLocal(() {
                              submitting = false;
                              errorMsg = _store.securityLock.isLocked
                                  ? 'تم حظر جميع محاولات الدخول مؤقتاً: ${_formatDuration(_store.securityLock.remainingLock)}'
                                  : 'يرجى إدخال اسم مستخدم صحيح وكلمة المرور.';
                            });
                            return;
                          }

                          StaffAccount? matchedStaff;
                          for (final st in _store.staffAccounts) {
                            if (st.username.trim() == u &&
                                PasswordSecurityUtil.verifyPassword(
                                    p, st.password)) {
                              matchedStaff = st;
                              break;
                            }
                          }

                          if (matchedStaff == null) {
                            await _recordFailedAttempt('موظف: $u');
                            setLocal(() {
                              submitting = false;
                              errorMsg = _store.securityLock.isLocked
                                  ? 'تم حظر جميع محاولات الدخول مؤقتاً: ${_formatDuration(_store.securityLock.remainingLock)}'
                                  : 'بيانات دخول الموظف غير صحيحة أو غير مسجلة.';
                            });
                            return;
                          }

                          if (!matchedStaff.isActive) {
                            setLocal(() {
                              submitting = false;
                              errorMsg =
                                  'تم إيقاف حساب هذا الموظف مؤقتاً من قبل المسؤول.';
                            });
                            return;
                          }

                          _store.securityLock.failedAttempts = 0;
                          _store.securityLock.lockedUntil = null;
                          _addLog(
                            category: 'staff_ops',
                            monthKey: _selectedMonthFilter,
                            title: 'تسجيل دخول موظف (${staffJobRoleLabel(matchedStaff.jobRole)})',
                            details:
                                'دخول الموظف: ${matchedStaff.name} (${matchedStaff.username}) بوظيفة ${staffJobRoleLabel(matchedStaff.jobRole)}.',
                            actor: 'موظف: ${matchedStaff.name}',
                          );
                          await _saveStore(persistOnly: true);

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (!mounted) return;
                          setState(() {
                            _session = SessionInfo(
                              role: UserRoleType.staff,
                              displayName: matchedStaff!.name.trim().isNotEmpty
                                  ? matchedStaff.name.trim()
                                  : matchedStaff.username.trim(),
                              username: matchedStaff.username.trim(),
                              staffAccount: matchedStaff,
                            );
                            _navIndex = 0;
                          });
                          _showSnack(
                            'مرحبا ${_session!.displayName} (${staffJobRoleLabel(matchedStaff.jobRole)}) ${utcGreeting()}',
                          );
                        },
                  icon: const Icon(Icons.login),
                  label: const Text('دخول إلى واجهة الموظف'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openAdminLoginSheet() async {
    await _loadStore();
    if (!mounted) return;

    if (_store.securityLock.isLocked) {
      _showSnack(
        'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final twoFactorCtrl = TextEditingController();
    String? errMsg;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isLockedNow = _store.securityLock.isLocked;
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.admin_panel_settings, color: Color(0xFF0A2540)),
                SizedBox(width: 8),
                Text('دخول المسؤول'),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isLockedNow)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        'تم حظر جميع محاولات الدخول مؤقتاً. المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
                        style: const TextStyle(
                          color: Color(0xFFB3261E),
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  TextField(
                    controller: userCtrl,
                    enabled: !isLockedNow,
                    decoration: const InputDecoration(
                      labelText: 'اسم المستخدم الخاص بالمسؤول',
                      hintText: 'يدعم العربية والإنجليزية والأرقام و @ # _ -',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    enabled: !isLockedNow,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'كلمة المرور الخاصة بالمسؤول',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_store.adminTwoFactorEnabled) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: twoFactorCtrl,
                      enabled: !isLockedNow,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'رمز التحقق بخطوتين (2FA)',
                        prefixIcon: Icon(Icons.phonelink_lock),
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  if (errMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errMsg!,
                      style: const TextStyle(
                        color: Color(0xFFB3261E),
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: isLockedNow
                    ? null
                    : () async {
                        final u = userCtrl.text.trim();
                        final p = passCtrl.text;
                        final usernameMatch = u == _store.adminUsername.trim();
                        final passwordMatch =
                            PasswordSecurityUtil.verifyPassword(
                                p, _store.adminPassword);
                        final twoFactorMatch = !_store.adminTwoFactorEnabled ||
                            twoFactorCtrl.text.trim() ==
                                _store.adminTwoFactorPin.trim();

                        if (usernameMatch && passwordMatch && twoFactorMatch) {
                          _store.securityLock.failedAttempts = 0;
                          _store.securityLock.lockedUntil = null;
                          final nowStr = formatFullTimestamp(DateTime.now());
                          final newSessionId =
                              'ADM-${DateTime.now().microsecondsSinceEpoch}';
                          _store.adminSessions.insert(
                            0,
                            AdminLoginSession(
                              sessionId: newSessionId,
                              deviceLabel: 'جهاز المسؤول الحالي (Android)',
                              loginTime: nowStr,
                              lastActivity: nowStr,
                              isActive: true,
                            ),
                          );
                          _addSecurityEvent(
                            eventType: 'تسجيل دخول ناجح',
                            description:
                                'تم تسجيل دخول المسؤول (${_store.adminUsername}) بنجاح.',
                          );
                          _addLog(
                            category: 'admin_ops',
                            monthKey: _selectedMonthFilter,
                            title: 'تسجيل دخول المسؤول',
                            details:
                                'تسجيل دخول المسؤول (${_store.adminUsername}) وبدء جلسة آمنة.',
                            actor: 'المسؤول',
                          );
                          await _saveStore(persistOnly: true);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (!mounted) return;
                          setState(() {
                            _session = SessionInfo(
                              role: UserRoleType.admin,
                              displayName: _store.adminDisplayName,
                              username: _store.adminUsername,
                              sessionId: newSessionId,
                            );
                            _adminActiveModule = 'dashboard';
                            _navIndex = 0;
                          });
                          _showSnack(
                              'مرحبا ${_store.adminDisplayName} ${utcGreeting()}');
                        } else {
                          _addSecurityEvent(
                            eventType: 'محاولة دخول فاشلة',
                            description:
                                'محاولة دخول فاشلة لحساب المسؤول باسم: "$u".',
                          );
                          await _recordFailedAttempt('مسؤول: $u');
                          setLocal(() {
                            if (_store.securityLock.isLocked) {
                              errMsg =
                                  'تم حظر جميع محاولات الدخول مؤقتاً: ${_formatDuration(_store.securityLock.remainingLock)}';
                            } else if (usernameMatch &&
                                passwordMatch &&
                                !twoFactorMatch) {
                              errMsg = 'رمز التحقق بخطوتين (2FA) غير صحيح.';
                            } else {
                              errMsg =
                                  'اسم المستخدم أو كلمة المرور الخاصة بالمسؤول غير صحيحة.';
                            }
                          });
                        }
                      },
                child: const Text('دخول المسؤول'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openForgotPasswordEmailDialog() async {
    if (_store.securityLock.isLocked) {
      _showSnack(
        'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final accountCtrl = TextEditingController(text: _meterNumCtrl.text.trim());
    final emailCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل كلمة المرور عبر البريد الإلكتروني'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: accountCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم المستخدم أو رقم العداد',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني المسجل للعميل',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newPassCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور الجديدة',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final acc = accountCtrl.text.trim();
              final mail = emailCtrl.text.trim().toLowerCase();
              final np = newPassCtrl.text.trim();
              if (acc.isEmpty || mail.isEmpty || np.isEmpty) {
                _showSnack(
                  'أدخل اسم المستخدم/العداد، البريد الإلكتروني، وكلمة المرور الجديدة.',
                  isError: true,
                );
                return;
              }
              MeterRecord? target;
              for (final m in _store.meters) {
                final idMatch = m.meterUsername == acc || m.meterNumber == acc;
                final mailMatch = m.email.trim().toLowerCase() == mail;
                if (idMatch && mailMatch) {
                  target = m;
                  break;
                }
              }
              if (target == null) {
                _showSnack(
                  'لم يتم العثور على حساب عميل مطابق لهذا البريد الإلكتروني.',
                  isError: true,
                );
                return;
              }
              target.password = np;
              _addLog(
                category: 'password',
                monthKey: _selectedMonthFilter,
                title: 'تعديل كلمة المرور عبر البريد الإلكتروني',
                details:
                    'تم تحديث كلمة مرور العميل (${target.clientName} - عداد ${target.meterNumber}) عبر البريد الإلكتروني (${target.email}).',
                actor: target.clientName,
              );
              await _saveStore();
              if (mounted) Navigator.pop(ctx);
              _showSnack(
                'تم تعديل كلمة المرور بنجاح عبر البريد الإلكتروني. يمكنك تسجيل الدخول الآن.',
              );
            },
            child: const Text('تحديث كلمة المرور'),
          ),
        ],
      ),
    );
  }

  Future<String?> _promptNewPassword(String userLabel) async {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('تغيير كلمة المرور — $userLabel'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'كلمة المرور الجديدة',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor:
            isError ? const Color(0xFFB3261E) : const Color(0xFF0E6BA8),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _actorLabel(SessionInfo session) {
    if (session.role == UserRoleType.admin) {
      return 'المسؤول';
    }
    return 'موظف: ${session.displayName}';
  }

  Future<void> _logout() async {
    final current = _session;
    if (current != null && current.role == UserRoleType.admin) {
      for (final s in _store.adminSessions) {
        if (s.sessionId == current.sessionId) {
          s.isActive = false;
          s.lastActivity = formatFullTimestamp(DateTime.now());
        }
      }
      _addSecurityEvent(
        eventType: 'تسجيل خروج',
        description: 'تم تسجيل خروج المسؤول (${current.username}) من الجلسة.',
      );
      _addLog(
        category: 'admin_ops',
        monthKey: _selectedMonthFilter,
        title: 'تسجيل خروج المسؤول',
        details: 'قام المسؤول (${current.username}) بتسجيل الخروج من النظام.',
        actor: 'المسؤول',
      );
      await _saveStore(persistOnly: true);
    } else if (current != null && current.role == UserRoleType.staff) {
      _addLog(
        category: 'staff_ops',
        monthKey: _selectedMonthFilter,
        title: 'تسجيل خروج موظف',
        details: 'قام الموظف (${current.displayName}) بتسجيل الخروج.',
        actor: 'موظف: ${current.displayName}',
      );
      await _saveStore(persistOnly: true);
    }
    if (!mounted) return;
    setState(() {
      _session = null;
      _adminActiveModule = 'dashboard';
      _navIndex = 0;
      _passCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: RoyalBackground(
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    return SafeArea(
      top: true,
      bottom: false,
      child: Column(
        children: [
          const QuranMarqueeBanner(
            text:
                'تعالى: ﴿وَجَعَلْنَا مِنَ الْمَاءِ كُلَّ شَيْءٍ حَيٍّ أَفَلَا يُؤْمِنُونَ﴾',
          ),
          Expanded(
            child: _session == null
                ? _buildLoginScaffold()
                : _buildMainScaffold(),
          ),
        ],
      ),
    );
  }

  // [تعديل #4] إلغاء السحب لليسار لفتح قائمة الموظف والاكتفاء بالزر العلوي فقط
  Widget _buildLoginScaffold() {
    final isLocked = _store.securityLock.isLocked;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A2540),
        foregroundColor: Colors.white,
        centerTitle: true,
        leadingWidth: 112,
        leading: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: TextButton.icon(
            onPressed: isLocked ? null : _openEmployeeSwipeLogin,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 6),
            ),
            icon: const Icon(Icons.badge_outlined, size: 18),
            label: const Text(
              'دخول الموظف',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
            ),
          ),
        ),
        title: const Text(
          'الداودية — إدارة المياه',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        actions: [
          IconButton(
            tooltip: 'دخول المسؤول',
            icon: const Icon(Icons.admin_panel_settings),
            onPressed: isLocked ? null : _openAdminLoginSheet,
          ),
        ],
      ),
      body: RoyalBackground(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E6BA8).withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.water_drop,
                      size: 46,
                      color: Color(0xFF0E6BA8),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'الداودية',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0A2540),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'مرحبا عزيزي العميل يمكنك ادخال اسم العميل ورقم العداد وكلمة المرور',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.5,
                      color: Color(0xFF334E68),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Card(
                    elevation: 3,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (isLocked)
                            Container(
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(bottom: 14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFEDEA),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFB3261E),
                                ),
                              ),
                              child: Text(
                                'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
                                style: const TextStyle(
                                  color: Color(0xFFB3261E),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          TextField(
                            controller: _clientNameCtrl,
                            enabled: !isLocked,
                            decoration: const InputDecoration(
                              labelText: 'اسم العميل',
                              prefixIcon: Icon(Icons.person_outline),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _meterNumCtrl,
                            enabled: !isLocked,
                            decoration: const InputDecoration(
                              labelText: 'رقم العداد',
                              prefixIcon: Icon(Icons.speed_outlined),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _passCtrl,
                            enabled: !isLocked,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور',
                              prefixIcon: Icon(Icons.lock_outline),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          CheckboxListTile(
                            value: _changePassAfterAuth,
                            onChanged: isLocked
                                ? null
                                : (v) => setState(
                                      () => _changePassAfterAuth = v ?? false,
                                    ),
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text(
                              'تغيير كلمة المرور بعد التحقق',
                              style: TextStyle(fontSize: 13.5),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: isLocked
                                  ? null
                                  : _openForgotPasswordEmailDialog,
                              child: const Text(
                                'نسيت كلمة المرور؟ تعديل عبر البريد الإلكتروني',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 48,
                            child: FilledButton.icon(
                              onPressed: isLocked ? null : _handleCustomerLogin,
                              icon: const Icon(Icons.login),
                              label: const Text(
                                'دخول إلى النظام',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'اضغط على «دخول الموظف» بالأعلى لفتح واجهة الموظف',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _openSupportDialog,
                      icon: const Icon(Icons.support_agent),
                      label: const Text(
                        'الدعم الفني',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openSupportDialog() {
    final cfg = _store.supportConfig;
    MeterRecord? matchedByPhone;
    if (_session?.role == UserRoleType.client &&
        _session?.clientMeter != null &&
        _session!.clientMeter!.phone.trim().isNotEmpty) {
      matchedByPhone = _session!.clientMeter;
    } else if (_store.meters.isNotEmpty) {
      for (final m in _store.meters) {
        if (m.phone.trim().isNotEmpty) {
          matchedByPhone = m;
          break;
        }
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.support_agent, color: Color(0xFF0E6BA8)),
            SizedBox(width: 8),
            Text('الدعم الفني وواتساب الداودية'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              cfg.whatsappNumber.trim().isNotEmpty
                  ? 'رقم واتساب التطبيق: ${cfg.whatsappNumber}'
                  : (cfg.supportPhone.trim().isEmpty
                      ? 'رقم الدعم الفني / واتساب: لم يتم إرفاق رقم بعد.'
                      : 'رقم الدعم الفني: ${cfg.supportPhone}'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              matchedByPhone != null
                  ? 'التعرف التلقائي عبر رقم الجوال: تم التعرف على العميل (${matchedByPhone.clientName} — عداد ${matchedByPhone.meterNumber}) برقم الجوال (${matchedByPhone.phone}).'
                  : 'التعرف التلقائي عبر رقم الجوال: سيتعرف واتساب التطبيق على العميل تلقائياً بمجرد إرفاق رقم جواله في ملفه الشخصي.',
              style: const TextStyle(fontSize: 12.5, color: Colors.black87),
            ),
            const SizedBox(height: 10),
            Text(
              'حالة الرد الذكي / الذكاء الاصطناعي للاستعلام عن الفواتير: ${cfg.aiEnabled ? 'مفعّل' : 'جاهز للربط لاحقاً'}',
              style: const TextStyle(fontSize: 12.5, color: Colors.black54),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  // [تعديل #3] حذف زر الخروج الموضح من الشريط العلوي في كل الأقسام (العميل، الموظف، المسؤول)
  Widget _buildMainScaffold() {
    final s = _session!;
    final isClient = s.role == UserRoleType.client;
    final isAdmin = s.role == UserRoleType.admin;

    if (!isAdmin && !isClient) {
      _navIndex = 0;
    }

    final navDestinations = isClient
        ? <NavigationDestination>[
            const NavigationDestination(
              icon: Icon(Icons.receipt_long),
              label: 'فواتيري والعداد',
            ),
            const NavigationDestination(
              icon: Icon(Icons.account_balance_wallet),
              label: 'الملف الشخصي والمحفظة',
            ),
          ]
        : isAdmin
            ? <NavigationDestination>[
                const NavigationDestination(
                  icon: Icon(Icons.speed),
                  label: 'العدادات والسداد',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.analytics),
                  label: 'الإيرادات والأرشيف',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.history),
                  label: 'سجل الرقابة',
                ),
              ]
            : const <NavigationDestination>[];

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A2540),
        foregroundColor: Colors.white,
        title: Text(
          'الداودية — ${isAdmin ? 'المسؤول' : (isClient ? s.displayName : 'موظف: ${s.displayName}')}',
          softWrap: true,
          overflow: TextOverflow.visible,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'الدعم الفني',
            icon: const Icon(Icons.support_agent),
            onPressed: _openSupportDialog,
          ),
        ],
      ),
      body: RoyalBackground(
        child: isClient
            ? _buildClientMainBody(s.clientMeter)
            : _buildAdminStaffBody(s),
      ),
      bottomNavigationBar: navDestinations.length < 2
          ? null
          : NavigationBar(
              selectedIndex: _navIndex.clamp(0, navDestinations.length - 1),
              onDestinationSelected: (idx) => setState(() => _navIndex = idx),
              destinations: navDestinations,
            ),
    );
  }

  Widget _buildClientMainBody(MeterRecord? meter) {
    if (meter == null) {
      return const Center(child: Text('لا توجد بيانات مرتبطة بهذا العداد.'));
    }
    if (_navIndex == 1) {
      return _buildClientProfileAndWalletTab(meter);
    }
    return _buildClientInvoicesTab(meter);
  }

  Widget _buildClientInvoicesTab(MeterRecord meter) {
    final hasKuraimi = _store.kuraimiAccount.trim().isNotEmpty;
    final hasJaib = _store.jaibWalletAccount.trim().isNotEmpty;
    final hasCustom = _store.customPaymentAccount.trim().isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'مرحبا ${meter.clientName} ${utcGreeting()}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0A2540),
                  ),
                ),
                const Divider(height: 20),
                Text('اسم العميل: ${meter.clientName}'),
                Text('العداد (اسم المستخدم): ${meter.meterUsername}'),
                Text('رقم العداد: ${meter.meterNumber}'),
                Text(
                    'سعر الوحدة المعتمد: ${_store.defaultUnitPrice.toStringAsFixed(2)} ر.س'),
                Text('القراءة السابقة: ${meter.previousReading}'),
                Text('القراءة الحالية: ${meter.currentReading}'),
                Text('الاستهلاك: ${meter.consumption} م³'),
                Text(
                  'إجمالي الفواتير: ${meter.totalBilledAmount.toStringAsFixed(2)} ر.س',
                ),
                Text(
                  'المسدد: ${meter.totalPaidAmount.toStringAsFixed(2)} ر.س',
                ),
                Text(
                  'المتبقي المستحق: ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.س',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: meter.totalUnpaidAmount < 0
                        ? const Color(0xFF0E6BA8)
                        : const Color(0xFFB3261E),
                  ),
                ),
                Text(
                  'رصيد المحفظة: ${meter.walletBalance.toStringAsFixed(2)} ر.س',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1B5E20),
                  ),
                ),
                if (meter.invoiceNote.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('ملاحظة الفاتورة: ${meter.invoiceNote}'),
                ],
                const SizedBox(height: 12),
                const Text(
                  'حسابات الدفع المعتمدة من المسؤول:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                if (!hasKuraimi && !hasJaib && !hasCustom)
                  const Text(
                    'لم يقم المسؤول بإضافة حسابات الدفع بعد.',
                    style: TextStyle(fontSize: 12.5, color: Colors.black54),
                  )
                else ...[
                  if (hasKuraimi)
                    Text('• حساب بنك الكريمي: ${_store.kuraimiAccount}'),
                  if (hasJaib)
                    Text('• حساب محفظة جيب: ${_store.jaibWalletAccount}'),
                  if (hasCustom)
                    Text('• حساب آخر للدفع: ${_store.customPaymentAccount}'),
                ],
                const SizedBox(height: 12),
                const Text(
                  'حالة الأشهر المفوترة:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: meter.billedMonths.map((m) {
                    final paid = meter.isMonthPaid(m);
                    final note = meter.monthNotes[m];
                    return ActionChip(
                      label: Text(
                        '$m: ${paid ? 'مسدد' : 'غير مسدد'} (${meter.amountForMonth(m).toStringAsFixed(2)} ر.س)${note != null && note.isNotEmpty ? ' • $note' : ''}',
                      ),
                      backgroundColor: paid
                          ? Colors.green.withOpacity(0.15)
                          : Colors.orange.withOpacity(0.18),
                      onPressed: () => _openOfficialInvoiceDialog(meter, m),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => _openOfficialInvoiceDialog(
                      meter,
                      meter.billedMonths.isNotEmpty
                          ? meter.billedMonths.last
                          : 'ديسمبر 2026',
                    ),
                    icon: const Icon(Icons.receipt_long),
                    label: const Text(
                        'عرض الفاتورة الرسمية القابلة للتعديل والطباعة'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildClientProfileAndWalletTab(MeterRecord meter) {
    final phoneCtrl = TextEditingController(text: meter.phone);
    final emailCtrl = TextEditingController(text: meter.email);
    final newPassCtrl = TextEditingController();
    final rechargeAmtCtrl = TextEditingController();
    final receiptLabelCtrl = TextEditingController();
    String rechargeChannel = 'جيب';

    final myReceipts = _store.depositSubmissions
        .where(
            (d) => d.clientId == meter.id || d.meterNumber == meter.meterNumber)
        .toList();

    return StatefulBuilder(
      builder: (ctx, setLocal) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'محفظة العميل الخاصة',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0A2540),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'الرصيد الحالي في المحفظة: ${meter.walletBalance.toStringAsFixed(2)} ر.س',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1B5E20),
                    ),
                  ),
                  const Text(
                    'ملاحظة: إضافة/اعتماد الرصيد في المحفظة يتم فقط من قِبل المسؤول بعد التحقق.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'إضافة مبلغ للمحفظة عبر:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment<String>(value: 'جيب', label: Text('جيب')),
                      ButtonSegment<String>(
                        value: 'الكريمي',
                        label: Text('الكريمي'),
                      ),
                      ButtonSegment<String>(
                        value: 'تحويل بنكي',
                        label: Text('تحويل بنكي'),
                      ),
                    ],
                    selected: {rechargeChannel},
                    onSelectionChanged: (sel) {
                      setLocal(() => rechargeChannel = sel.first);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: rechargeAmtCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'المبلغ المراد إضافته للمحفظة',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: receiptLabelCtrl,
                    decoration: InputDecoration(
                      labelText: rechargeChannel == 'تحويل بنكي'
                          ? 'إرفاق / وصف صورة الإيداع البنكي (مثال: إيصال_إيداع_01.jpg)'
                          : 'رقم العملية / مرجع الإيداع (اختياري)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () async {
                      final amt = double.tryParse(rechargeAmtCtrl.text.trim());
                      if (amt == null || amt <= 0) {
                        _showSnack('يرجى إدخال مبلغ صحيح أكبر من صفر.',
                            isError: true);
                        return;
                      }
                      final label = receiptLabelCtrl.text.trim().isEmpty
                          ? (rechargeChannel == 'تحويل بنكي'
                              ? 'صورة_إيداع_بنكي_${DateTime.now().millisecondsSinceEpoch}.jpg'
                              : 'إشعار_$rechargeChannel')
                          : receiptLabelCtrl.text.trim();

                      final sub = DepositReceiptSubmission(
                        id: DateTime.now().microsecondsSinceEpoch.toString(),
                        clientId: meter.id,
                        clientName: meter.clientName,
                        meterNumber: meter.meterNumber,
                        phone: meter.phone,
                        channel: rechargeChannel,
                        amount: double.parse(amt.toStringAsFixed(2)),
                        receiptLabel: label,
                        timestamp: formatFullTimestamp(DateTime.now()),
                        status: 'قيد المراجعة',
                      );
                      _store.depositSubmissions.insert(0, sub);
                      _addLog(
                        category: 'general',
                        monthKey: _selectedMonthFilter,
                        title:
                            'طلب شحن محفظة ($rechargeChannel) — ${meter.clientName}',
                        details:
                            'العميل ${meter.clientName} (عداد ${meter.meterNumber}) أرسل طلب إضافة ${amt.toStringAsFixed(2)} ر.س عبر $rechargeChannel (المرفق: $label) بانتظار اعتماد المسؤول.',
                        actor: meter.clientName,
                      );
                      rechargeAmtCtrl.clear();
                      receiptLabelCtrl.clear();
                      await _saveStore();
                      _showSnack(
                        'تم إرسال طلب الشحن وصورة/إشعار الإيداع إلى قائمة المسؤول للاعتماد.',
                      );
                    },
                    icon: const Icon(Icons.upload_file),
                    label: Text(
                      rechargeChannel == 'تحويل بنكي'
                          ? 'رفع صورة الإيداع وإرسال للمسؤول'
                          : 'إرسال طلب الشحن للمسؤول',
                    ),
                  ),
                  if (myReceipts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'طلبات الإيداع والشحن الخاصة بك:',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    ...myReceipts.map(
                      (r) => Text(
                        '• ${r.channel}: ${r.amount.toStringAsFixed(2)} ر.س | المرفق: ${r.receiptLabel} | الحالة: ${r.status}',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'الملف الشخصي للعميل',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0A2540),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText:
                          'رقم الجوال (للتعرف عليه عند التواصل مع واتساب التطبيق)',
                      prefixIcon: Icon(Icons.phone_android),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText:
                          'البريد الإلكتروني (لتعديل كلمة المرور عند نسيانها)',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newPassCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText:
                          'كلمة مرور جديدة (اختياري لتعديل كلمة المرور)',
                      prefixIcon: Icon(Icons.lock_reset),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      meter.phone = phoneCtrl.text.trim();
                      meter.email = emailCtrl.text.trim();
                      final np = newPassCtrl.text.trim();
                      if (np.isNotEmpty) {
                        meter.password = np;
                      }
                      newPassCtrl.clear();
                      _addLog(
                        category: 'general',
                        monthKey: _selectedMonthFilter,
                        title:
                            'تحديث الملف الشخصي للعميل — ${meter.clientName}',
                        details:
                            'تم تحديث بيانات العميل (${meter.clientName} — عداد ${meter.meterNumber}) | الجوال: ${meter.phone.isEmpty ? 'غير مرفق' : meter.phone} | البريد: ${meter.email.isEmpty ? 'غير مرفق' : meter.email}.',
                        actor: meter.clientName,
                      );
                      await _saveStore();
                      _showSnack('تم حفظ بيانات الملف الشخصي بنجاح.');
                    },
                    icon: const Icon(Icons.save),
                    label: const Text('حفظ بيانات الملف الشخصي'),
                  ),
                  const Divider(height: 24),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB3261E),
                      side: const BorderSide(color: Color(0xFFB3261E)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: _logout,
                    icon: const Icon(Icons.logout),
                    label: const Text(
                      'تسجيل الخروج من الحساب',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdminStaffBody(SessionInfo session) {
    if (session.role != UserRoleType.admin) {
      return _buildStaffWorkspace(session);
    }
    if (_navIndex == 0) {
      return _buildMetersAndPaymentsTab(session);
    } else if (_navIndex == 1) {
      return _buildRevenueArchiveTab(session);
    } else {
      return _buildAuditTab();
    }
  }

  Widget _buildMetersAndPaymentsTab(SessionInfo session) {
    final canAddMeter = session.role == UserRoleType.admin;
    final filteredMeters = _store.meters.where((m) {
      final matchesMonth = _selectedMonthFilter == 'جميع الشهور' ||
          m.billedMonths.contains(_selectedMonthFilter) ||
          m.createdMonth == _selectedMonthFilter;
      final q = _searchQuery.trim().toLowerCase();
      final matchesQuery = q.isEmpty ||
          m.clientName.toLowerCase().contains(q) ||
          m.meterNumber.toLowerCase().contains(q) ||
          m.meterUsername.toLowerCase().contains(q);
      return matchesMonth && matchesQuery;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
          child: Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  if (session.role == UserRoleType.staff && session.staffAccount != null) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'الموظف: ${session.displayName} • الوظيفة: ${staffJobRoleLabel(session.staffAccount!.jobRole)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: Color(0xFF0A2540),
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _logout,
                          icon: const Icon(Icons.logout, size: 18, color: Color(0xFFB3261E)),
                          label: const Text(
                            'خروج',
                            style: TextStyle(color: Color(0xFFB3261E), fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 14),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _selectedMonthFilter,
                          decoration: const InputDecoration(
                            labelText: 'فلترة الشهر (2026)',
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          items: ['جميع الشهور', ...kMonths2026]
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(m),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _selectedMonthFilter = v);
                            }
                          },
                        ),
                      ),
                      if (canAddMeter) ...[
                        const SizedBox(width: 10),
                        FilledButton.icon(
                          onPressed: () => _openAddMeterDialog(
                            session,
                            defaultMonth: _selectedMonthFilter == 'جميع الشهور'
                                ? 'ديسمبر 2026'
                                : _selectedMonthFilter,
                          ),
                          icon: const Icon(Icons.add),
                          label: const Text('إضافة عداد'),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    decoration: const InputDecoration(
                      labelText:
                          'بحث باسم العميل أو رقم العداد أو اسم المستخدم',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: filteredMeters.isEmpty
              ? const Center(
                  child: Text('لا توجد عدادات مطابقة للفلترة أو البحث الحالي.'),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                  itemCount: filteredMeters.length,
                  itemBuilder: (ctx, i) {
                    final m = filteredMeters[i];
                    final activeMonth = _selectedMonthFilter == 'جميع الشهور'
                        ? (m.billedMonths.isNotEmpty
                            ? m.billedMonths.last
                            : 'ديسمبر 2026')
                        : _selectedMonthFilter;
                    final monthPaid = m.isMonthPaid(activeMonth);
                    final monthAmt = m.amountForMonth(activeMonth);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    'العميل: ${m.clientName} — رقم العداد: ${m.meterNumber}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                Chip(
                                  label: Text(monthPaid ? 'مسدد' : 'غير مسدد'),
                                  backgroundColor: monthPaid
                                      ? Colors.green.withOpacity(0.15)
                                      : Colors.red.withOpacity(0.14),
                                ),
                              ],
                            ),
                            Text('العداد (اسم المستخدم): ${m.meterUsername}'),
                            Text(
                              'القراءة السابقة: ${m.previousReading} | الحالية: ${m.currentReading} | الاستهلاك: ${m.consumption} م³',
                            ),
                            Text(
                              'الشهر المحدد ($activeMonth): ${monthAmt.toStringAsFixed(2)} ر.س | المتبقي الكلي: ${m.totalUnpaidAmount.toStringAsFixed(2)} ر.س',
                            ),
                            Text(
                              'رصيد المحفظة: ${m.walletBalance.toStringAsFixed(2)} ر.س',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1B5E20),
                              ),
                            ),
                            if ((m.monthNotes[activeMonth] ?? '').isNotEmpty)
                              Text(
                                'ملاحظة ($activeMonth): ${m.monthNotes[activeMonth]}',
                                style: const TextStyle(
                                    fontSize: 12.5, color: Colors.black87),
                              ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _openEditMeterDialog(session, m),
                                  icon: const Icon(Icons.edit, size: 18),
                                  label: const Text('تعديل العداد / الأشهر'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => _openOfficialInvoiceDialog(
                                    m,
                                    activeMonth,
                                    canEdit: true,
                                  ),
                                  icon:
                                      const Icon(Icons.receipt_long, size: 18),
                                  label: const Text('الفاتورة الرسمية'),
                                ),
                                FilledButton.icon(
                                  onPressed: () => _handlePaymentAction(
                                    session,
                                    m,
                                    activeMonth,
                                  ),
                                  icon: Icon(
                                    monthPaid
                                        ? Icons.undo
                                        : Icons.payments_outlined,
                                    size: 18,
                                  ),
                                  label: Text(
                                    monthPaid
                                        ? 'إلغاء سداد ($activeMonth)'
                                        : 'تسديد ($activeMonth)',
                                  ),
                                ),
                                if (session.role == UserRoleType.admin)
                                  IconButton(
                                    tooltip: 'حذف العداد',
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: Color(0xFFB3261E),
                                    ),
                                    onPressed: () =>
                                        _deleteMeter(session, m, activeMonth),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _openOfficialInvoiceDialog(
    MeterRecord meter,
    String monthLabel, {
    bool canEdit = false,
  }) async {
    final serialCtrl = TextEditingController(text: meter.receiptSerial);
    final accCtrl = TextEditingController(text: meter.accountNumber);
    final zoneCtrl = TextEditingController(text: meter.zoneName);
    final squareCtrl = TextEditingController(text: meter.squareName);
    final collectorCtrl = TextEditingController(text: meter.collectorName);
    final collectorPhoneCtrl = TextEditingController(text: meter.collectorPhone);
    final subFeeCtrl =
        TextEditingController(text: meter.subscriptionFee.toStringAsFixed(0));
    final otherFeeCtrl =
        TextEditingController(text: meter.otherFees.toStringAsFixed(0));
    final arrearsCtrl =
        TextEditingController(text: meter.previousArrears.toStringAsFixed(0));
    final paidPeriodCtrl =
        TextEditingController(text: meter.paidInPeriod.toStringAsFixed(0));
    final noteCtrl = TextEditingController(text: meter.invoiceNote);
    bool warning = meter.disconnectionWarning;
    bool editMode = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'فاتورة المياه الرسمية — الداودية',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
                ),
              ),
              if (canEdit)
                TextButton.icon(
                  onPressed: () => setLocal(() => editMode = !editMode),
                  icon: Icon(editMode ? Icons.visibility : Icons.edit, size: 18),
                  label: Text(editMode ? 'معاينة الفاتورة' : 'تعديل الحقول'),
                ),
            ],
          ),
          content: SizedBox(
            width: 720,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canEdit && editMode) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: serialCtrl,
                            decoration: const InputDecoration(
                              labelText: 'رقم الفاتورة / الإيصال',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: accCtrl,
                            decoration: const InputDecoration(
                              labelText: 'رقم الحساب',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: zoneCtrl,
                            decoration: const InputDecoration(
                              labelText: 'المنطقة',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: squareCtrl,
                            decoration: const InputDecoration(
                              labelText: 'المربع',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: collectorCtrl,
                            decoration: const InputDecoration(
                              labelText: 'اسم المحصل',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: collectorPhoneCtrl,
                            decoration: const InputDecoration(
                              labelText: 'رقم تلفون المحصل',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: subFeeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'رسوم الاشتراك',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: otherFeeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'رسوم أخرى',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: arrearsCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'المتأخرات',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: paidPeriodCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'المدفوعات +',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'الملاحظات أسفل الفاتورة',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    SwitchListTile(
                      value: warning,
                      onChanged: (v) => setLocal(() => warning = v),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('إظهار عبارة: إنذار فصل الخدمة'),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        meter.receiptSerial = serialCtrl.text.trim();
                        meter.accountNumber = accCtrl.text.trim();
                        meter.zoneName = zoneCtrl.text.trim();
                        meter.squareName = squareCtrl.text.trim();
                        meter.collectorName = collectorCtrl.text.trim();
                        meter.collectorPhone = collectorPhoneCtrl.text.trim();
                        meter.subscriptionFee =
                            double.tryParse(subFeeCtrl.text.trim()) ?? 0;
                        meter.otherFees =
                            double.tryParse(otherFeeCtrl.text.trim()) ?? 0;
                        meter.previousArrears =
                            double.tryParse(arrearsCtrl.text.trim()) ?? 0;
                        meter.paidInPeriod =
                            double.tryParse(paidPeriodCtrl.text.trim()) ?? 0;
                        meter.invoiceNote = noteCtrl.text.trim();
                        meter.disconnectionWarning = warning;
                        await _saveStore();
                        setLocal(() => editMode = false);
                        _showSnack('تم حفظ وتحديث بيانات الفاتورة الرسمية.');
                      },
                      icon: const Icon(Icons.save),
                      label: const Text('حفظ التعديلات على الفاتورة'),
                    ),
                    const Divider(height: 20),
                  ],
                  OfficialWaterInvoiceSheet(
                    meter: meter,
                    monthLabel: monthLabel,
                    unitPrice: _store.defaultUnitPrice,
                    singlePageCompact: true,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteMeter(
    SessionInfo session,
    MeterRecord meter,
    String activeMonth,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد حذف العداد'),
        content: Text(
          'هل أنت متأكد من حذف العداد رقم ${meter.meterNumber} الخاص بالعميل (${meter.clientName})؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB3261E)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    _store.meters.removeWhere((e) => e.id == meter.id);
    _addLog(
      category: 'meter_delete',
      monthKey: activeMonth,
      title: 'حذف عداد — ${_actorLabel(session)}',
      details:
          'تم حذف العداد رقم ${meter.meterNumber} للعميل: ${meter.clientName} (اسم المستخدم: ${meter.meterUsername}) بواسطة ${_actorLabel(session)}.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    _showSnack('تم حذف العداد وتوثيقه في سجل الرقابة.');
  }

  // [تعديل #1] حذف حقل البريد الإلكتروني من نافذة إضافة العداد وحساب العميل والفاتورة
  Future<void> _openAddMeterDialog(
    SessionInfo session, {
    required String defaultMonth,
  }) async {
    if (session.role != UserRoleType.admin) {
      _showSnack('إضافة العدادات متاحة للمسؤول/المالك فقط.', isError: true);
      return;
    }

    final clientNameCtrl = TextEditingController();
    final meterUserCtrl = TextEditingController();
    final meterNumCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController(text: '1111');

    final receiptSerialCtrl = TextEditingController();
    final accountNumCtrl = TextEditingController();
    final zoneCtrl = TextEditingController();
    final squareCtrl = TextEditingController();
    final collectorCtrl = TextEditingController();
    final collectorPhoneCtrl = TextEditingController();
    final prevCtrl = TextEditingController();
    final currCtrl = TextEditingController();
    final unitPriceCtrl =
        TextEditingController(text: _store.defaultUnitPrice.toString());
    final subFeeCtrl = TextEditingController();
    final otherFeeCtrl = TextEditingController();
    final arrearsCtrl = TextEditingController();
    final paidPeriodCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    String chosenMonth = defaultMonth;
    final selectedMonths = <String>{defaultMonth};
    bool disconnectionWarning = false;

    const fieldLabelStyle = TextStyle(fontSize: 10.5);
    const fieldTextStyle = TextStyle(fontSize: 11.5);
    const fieldPad = EdgeInsets.symmetric(horizontal: 8, vertical: 8);

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final prevVal = double.tryParse(prevCtrl.text.trim()) ?? 0.0;
          final currVal = double.tryParse(currCtrl.text.trim()) ?? 0.0;
          final priceVal = double.tryParse(unitPriceCtrl.text.trim()) ??
              _store.defaultUnitPrice;
          final subVal = double.tryParse(subFeeCtrl.text.trim()) ?? 0.0;
          final otherVal = double.tryParse(otherFeeCtrl.text.trim()) ?? 0.0;
          final arrearsVal = double.tryParse(arrearsCtrl.text.trim()) ?? 0.0;
          final paidVal = double.tryParse(paidPeriodCtrl.text.trim()) ?? 0.0;

          final draftMeter = MeterRecord(
            id: 'draft',
            clientName: clientNameCtrl.text.trim(),
            meterUsername: meterUserCtrl.text.trim(),
            meterNumber: meterNumCtrl.text.trim(),
            phone: phoneCtrl.text.trim(),
            email: '',
            password:
                passCtrl.text.trim().isEmpty ? '1111' : passCtrl.text.trim(),
            previousReading: prevVal,
            currentReading: currVal,
            tariffPerUnit: priceVal,
            billedMonths: selectedMonths.toList(),
            createdMonth: chosenMonth,
            accountNumber: accountNumCtrl.text.trim(),
            zoneName: zoneCtrl.text.trim(),
            squareName: squareCtrl.text.trim(),
            collectorName: collectorCtrl.text.trim(),
            collectorPhone: collectorPhoneCtrl.text.trim(),
            subscriptionFee: subVal,
            otherFees: otherVal,
            previousArrears: arrearsVal,
            paidInPeriod: paidVal,
            receiptSerial: receiptSerialCtrl.text.trim(),
            invoiceNote: noteCtrl.text.trim(),
            disconnectionWarning: disconnectionWarning,
          );

          void refreshDraft() => setLocal(() {});

          return AlertDialog(
            title: const Text(
              'أضف عداد وحساب عميل + الفاتورة',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 780,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'بيانات العميل والعداد:',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: clientNameCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'اسم المشترك / العميل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: meterNumCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رقم العداد',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: meterUserCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'اسم المستخدم للعميل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: accountNumCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رقم الحساب',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            style: fieldTextStyle,
                            keyboardType: TextInputType.phone,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رقم التلفون / الجوال',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: passCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'كلمة مرور العميل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: receiptSerialCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رقم الفاتورة / الإيصال',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: zoneCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'المنطقة',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: squareCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'المربع',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: collectorCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'المحصل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: collectorPhoneCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'تلفون المحصل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: prevCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'القراءة السابقة',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: currCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'القراءة الحالية',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: unitPriceCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'سعر الوحدة',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: subFeeCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رسوم الاشتراك',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: otherFeeCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رسوم أخرى',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: arrearsCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'المتأخرات',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: paidPeriodCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'المدفوعات +',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: chosenMonth,
                      style: fieldTextStyle.copyWith(color: Colors.black87),
                      decoration: const InputDecoration(
                        labelText: 'تاريخ الإصدار / الشهر',
                        labelStyle: fieldLabelStyle,
                        contentPadding: fieldPad,
                        border: OutlineInputBorder(),
                      ),
                      items: kMonths2026
                          .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setLocal(() {
                            chosenMonth = v;
                            selectedMonths.add(v);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      style: fieldTextStyle,
                      onChanged: (_) => refreshDraft(),
                      decoration: const InputDecoration(
                        labelText: 'الملاحظات',
                        labelStyle: fieldLabelStyle,
                        contentPadding: fieldPad,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    SwitchListTile(
                      value: disconnectionWarning,
                      onChanged: (v) => setLocal(() => disconnectionWarning = v),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'إظهار إنذار فصل الخدمة على الفاتورة',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'الأشهر المرفقة للفاتورة:',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      children: kMonths2026.map((m) {
                        final active = selectedMonths.contains(m);
                        return FilterChip(
                          label: Text(m, style: const TextStyle(fontSize: 10.5)),
                          selected: active,
                          onSelected: (sel) {
                            setLocal(() {
                              if (sel) {
                                selectedMonths.add(m);
                              } else if (selectedMonths.length > 1) {
                                selectedMonths.remove(m);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const Divider(height: 18),
                    const Text(
                      'معاينة الفاتورة الرسمية (صفحة واحدة A4 — حساب تلقائي):',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    OfficialWaterInvoiceSheet(
                      meter: draftMeter,
                      monthLabel: chosenMonth,
                      unitPrice: priceVal,
                      singlePageCompact: true,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.save),
                onPressed: () async {
                  final cName = clientNameCtrl.text.trim();
                  final mUser = meterUserCtrl.text.trim().isEmpty
                      ? meterNumCtrl.text.trim()
                      : meterUserCtrl.text.trim();
                  final mNum = meterNumCtrl.text.trim();
                  if (cName.isEmpty || mNum.isEmpty) {
                    _showSnack(
                      'يرجى إدخال اسم المشترك/العميل ورقم العداد.',
                      isError: true,
                    );
                    return;
                  }
                  final prev = double.tryParse(prevCtrl.text.trim()) ?? 0;
                  final curr = double.tryParse(currCtrl.text.trim()) ?? 0;
                  final effectivePrice =
                      priceVal > 0 ? priceVal : _store.defaultUnitPrice;
                  final cons = (curr - prev) > 0 ? (curr - prev) : 0.0;
                  final computedMonthCost = cons * effectivePrice;

                  final rec = MeterRecord(
                    id: DateTime.now().microsecondsSinceEpoch.toString(),
                    clientName: cName,
                    meterUsername: mUser,
                    meterNumber: mNum,
                    phone: phoneCtrl.text.trim(),
                    email: '',
                    password: passCtrl.text.trim().isEmpty
                        ? '1111'
                        : passCtrl.text.trim(),
                    previousReading: prev,
                    currentReading: curr,
                    tariffPerUnit: effectivePrice,
                    billedMonths: selectedMonths.toList(),
                    createdMonth: chosenMonth,
                    accountNumber: accountNumCtrl.text.trim(),
                    zoneName: zoneCtrl.text.trim(),
                    squareName: squareCtrl.text.trim(),
                    collectorName: collectorCtrl.text.trim(),
                    collectorPhone: collectorPhoneCtrl.text.trim(),
                    subscriptionFee: subVal,
                    otherFees: otherVal,
                    previousArrears: arrearsVal,
                    paidInPeriod: paidVal,
                    receiptSerial: receiptSerialCtrl.text.trim(),
                    invoiceNote: noteCtrl.text.trim(),
                    disconnectionWarning: disconnectionWarning,
                  );

                  if (computedMonthCost > 0) {
                    rec.customMonthAmounts[chosenMonth] =
                        double.parse(computedMonthCost.toStringAsFixed(2));
                  }

                  _store.meters.add(rec);
                  _addLog(
                    category: 'meter_add',
                    monthKey: chosenMonth,
                    title: 'تسجيل عداد وفاتورة — ${_actorLabel(session)}',
                    details:
                        'تم تسجيل العداد رقم ${rec.meterNumber} للعميل: ${rec.clientName} (العداد: ${rec.meterUsername}) وربط الفاتورة في شهر $chosenMonth بواسطة ${_actorLabel(session)} | المستحق: ${rec.totalUnpaidAmount.toStringAsFixed(2)} ر.س',
                    actor: _actorLabel(session),
                  );
                  await _saveStore();
                  if (mounted) Navigator.pop(ctx);
                  _showSnack(
                      'تم حفظ الفاتورة وربطها بالعداد الجديد وبيانات المشترك بنجاح.');
                },
                label: const Text('حفظ الفاتورة'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openEditMeterDialog(
    SessionInfo session,
    MeterRecord meter,
  ) async {
    final nameCtrl = TextEditingController(text: meter.clientName);
    final prevCtrl =
        TextEditingController(text: meter.previousReading.toString());
    final currCtrl = TextEditingController(text: meter.currentReading.toString());
    final passCtrl = TextEditingController(text: meter.password);
    final invoiceNoteCtrl = TextEditingController(text: meter.invoiceNote);

    final monthsSet = meter.billedMonths.toSet();
    String monthToAdd = kMonths2026.firstWhere(
      (m) => !monthsSet.contains(m),
      orElse: () => 'ديسمبر 2026',
    );
    String focusMonth =
        monthsSet.isNotEmpty ? monthsSet.last : 'ديسمبر 2026';

    final manualAmountCtrl = TextEditingController(
      text: meter.customMonthAmounts.containsKey(focusMonth)
          ? meter.customMonthAmounts[focusMonth]!.toStringAsFixed(2)
          : '',
    );

    final monthNoteControllers = <String, TextEditingController>{
      for (final m in kMonths2026)
        m: TextEditingController(text: meter.monthNotes[m] ?? ''),
    };

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final pVal =
              double.tryParse(prevCtrl.text.trim()) ?? meter.previousReading;
          final cVal =
              double.tryParse(currCtrl.text.trim()) ?? meter.currentReading;
          final cons = (cVal - pVal) > 0 ? (cVal - pVal) : 0.0;
          final count = monthsSet.isEmpty ? 1 : monthsSet.length;
          final tariff = _store.defaultUnitPrice;
          final expectedMonthPrice = cons > 0
              ? double.parse(((cons * tariff) / count).toStringAsFixed(2))
              : 35.0;

          final typedManual = double.tryParse(manualAmountCtrl.text.trim());
          final hasManualPrice =
              manualAmountCtrl.text.trim().isNotEmpty && typedManual != null;
          final priceDiffers =
              hasManualPrice && (typedManual - expectedMonthPrice).abs() > 0.009;

          return AlertDialog(
            title: Text('تعديل بيانات العداد رقم ${meter.meterNumber}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم العداد / اسم العميل',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: prevCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'القراءة السابقة',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: currCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'القراءة الحالية',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    decoration: InputDecoration(
                      labelText:
                          'كلمة مرور حساب العميل (${meter.meterUsername})',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'إضافة شهر / فاتورة للعداد:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: monthToAdd,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                          ),
                          items: kMonths2026
                              .map((m) =>
                                  DropdownMenuItem(value: m, child: Text(m)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setLocal(() => monthToAdd = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          setLocal(() {
                            monthsSet.add(monthToAdd);
                            focusMonth = monthToAdd;
                            manualAmountCtrl.text =
                                meter.customMonthAmounts.containsKey(focusMonth)
                                    ? meter.customMonthAmounts[focusMonth]!
                                        .toStringAsFixed(2)
                                    : '';
                          });
                        },
                        child: const Text('+ إضافة شهر'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: kMonths2026.map((m) {
                      final inc = monthsSet.contains(m);
                      return FilterChip(
                        label: Text(m, style: const TextStyle(fontSize: 11.5)),
                        selected: inc,
                        onSelected: (sel) {
                          setLocal(() {
                            if (sel) {
                              monthsSet.add(m);
                              focusMonth = m;
                              manualAmountCtrl.text =
                                  meter.customMonthAmounts.containsKey(m)
                                      ? meter.customMonthAmounts[m]!
                                          .toStringAsFixed(2)
                                      : '';
                            } else if (monthsSet.length > 1) {
                              monthsSet.remove(m);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const Divider(height: 20),
                  const Text(
                    'المبلغ اليدوي / التسعيرة المخصصة للفاتورة:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: focusMonth,
                    decoration: const InputDecoration(
                      labelText: 'الشهر المستهدف للمبلغ اليدوي',
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    items: monthsSet
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setLocal(() {
                          focusMonth = v;
                          manualAmountCtrl.text =
                              meter.customMonthAmounts.containsKey(v)
                                  ? meter.customMonthAmounts[v]!
                                      .toStringAsFixed(2)
                                  : '';
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: manualAmountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setLocal(() {}),
                    decoration: InputDecoration(
                      labelText:
                          'أدخل المبلغ يدوياً (أو اتركه فارغاً للتسعيرة المخصصة: ${expectedMonthPrice.toStringAsFixed(2)} ر.س)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (priceDiffers) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF4E5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFED6C02)),
                      ),
                      child: Text(
                        'تنبيه (${_actorLabel(session)}): المبلغ المدخل يدوياً (${typedManual!.toStringAsFixed(2)} ر.س) مختلف عن التسعيرة المخصصة (${expectedMonthPrice.toStringAsFixed(2)} ر.س).',
                        style: const TextStyle(
                          color: Color(0xFF9A3412),
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: invoiceNoteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظة عامة للفاتورة (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'ملاحظات لكل فاتورة / شهر:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  ...monthsSet.map(
                    (m) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextField(
                        controller: monthNoteControllers[m],
                        decoration: InputDecoration(
                          labelText: 'ملاحظة فاتورة ($m)',
                          border: const OutlineInputBorder(),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () async {
                  final oldPass = meter.password;
                  final newPass = passCtrl.text.trim().isEmpty
                      ? meter.password
                      : passCtrl.text.trim();
                  meter.clientName = nameCtrl.text.trim().isEmpty
                      ? meter.clientName
                      : nameCtrl.text.trim();
                  meter.previousReading = pVal;
                  meter.currentReading = cVal;
                  meter.tariffPerUnit = _store.defaultUnitPrice;
                  meter.password = newPass;
                  meter.billedMonths = monthsSet.toList();
                  meter.invoiceNote = invoiceNoteCtrl.text.trim();

                  if (hasManualPrice && typedManual > 0) {
                    meter.customMonthAmounts[focusMonth] =
                        double.parse(typedManual.toStringAsFixed(2));
                  } else if (manualAmountCtrl.text.trim().isEmpty) {
                    meter.customMonthAmounts.remove(focusMonth);
                  }

                  for (final m in kMonths2026) {
                    final noteText = monthNoteControllers[m]?.text.trim() ?? '';
                    if (noteText.isEmpty) {
                      meter.monthNotes.remove(m);
                    } else {
                      meter.monthNotes[m] = noteText;
                    }
                  }

                  final targetMonth = meter.billedMonths.isNotEmpty
                      ? meter.billedMonths.last
                      : 'ديسمبر 2026';

                  if (oldPass != newPass) {
                    _addLog(
                      category: 'password',
                      monthKey: targetMonth,
                      title: 'تعديل كلمة مرور عميل — ${_actorLabel(session)}',
                      details:
                          'تم تحديث كلمة مرور العداد رقم ${meter.meterNumber} (${meter.clientName} / ${meter.meterUsername}).',
                      actor: _actorLabel(session),
                    );
                  }

                  _addLog(
                    category: 'meter_edit',
                    monthKey: targetMonth,
                    title:
                        'تحديث بيانات العداد رقم ${meter.meterNumber} — ${_actorLabel(session)}',
                    details:
                        'العميل: ${meter.clientName} | المستحق: ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.س${priceDiffers ? ' | تنبيه: سعر يدوي مختلف عن التسعيرة المخصصة' : ''}',
                    actor: _actorLabel(session),
                  );

                  await _saveStore();
                  if (mounted) Navigator.pop(ctx);
                  _showSnack('تم حفظ وتوثيق تعديلات العداد.');
                },
                child: const Text('حفظ وتوثيق'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _handlePaymentAction(
    SessionInfo session,
    MeterRecord meter,
    String month,
  ) async {
    final alreadyPaid = meter.isMonthPaid(month);
    if (alreadyPaid) {
      final prevAmt = meter.amountForMonth(month);
      meter.paidMonths.remove(month);
      _addLog(
        category: 'payment',
        monthKey: month,
        title: 'إلغاء سداد فاتورة — ${_actorLabel(session)}',
        details:
            'تم إلغاء سداد شهر $month للعميل ${meter.clientName} (عداد رقم ${meter.meterNumber}) بمبلغ ${prevAmt.toStringAsFixed(2)} ر.س.',
        actor: _actorLabel(session),
      );
      await _saveStore();
      _showSnack('تم إلغاء سداد شهر $month.');
      return;
    }

    final dueAmount = meter.amountForMonth(month);
    final hasWallet = meter.walletBalance > 0;
    String paymentMethod = 'كاش';
    final amountCtrl = TextEditingController(
      text: dueAmount > 0 ? dueAmount.toStringAsFixed(2) : '',
    );

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isWalletMode = paymentMethod == 'من رصيد المحفظة';
          final maxAllowed =
              isWalletMode ? meter.walletBalance : double.infinity;
          final entered = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
          final diff = entered - dueAmount;

          String statusPreview = isWalletMode
              ? 'رصيد المحفظة المتاح: ${meter.walletBalance.toStringAsFixed(2)} ر.س — اكتب المبلغ المراد خصمه من المحفظة.'
              : 'أدخل المبلغ لتحديد حالة السداد.';
          Color statusColor = Colors.black87;

          if (amountCtrl.text.trim().isNotEmpty) {
            if (isWalletMode && entered > meter.walletBalance) {
              statusPreview =
                  'المبلغ أكبر من رصيد المحفظة المتاح (${meter.walletBalance.toStringAsFixed(2)} ر.س).';
              statusColor = const Color(0xFFB3261E);
            } else if (diff.abs() < 0.009) {
              statusPreview =
                  'المبلغ كامل (${dueAmount.toStringAsFixed(2)} ر.س) — سيتم تسديد الفاتورة بالكامل.';
              statusColor = const Color(0xFF1B5E20);
            } else if (diff > 0) {
              statusPreview = isWalletMode
                  ? 'سيتم خصم ${entered.toStringAsFixed(2)} ر.س من المحفظة وتسديد الفاتورة.'
                  : 'المبلغ زائد بمقدار +${diff.toStringAsFixed(2)} ر.س — سيتم تسديد الفاتورة وإضافة الزائد إلى رصيد المحفظة.';
              statusColor = const Color(0xFF0E6BA8);
            } else {
              statusPreview =
                  'المبلغ ناقص — سيبقى الفرق مسجلاً بعلامة السالب (${diff.toStringAsFixed(2)} ر.س).';
              statusColor = const Color(0xFFB3261E);
            }
          }

          return AlertDialog(
            title: Text('تسديد فاتورة — $month'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'العميل: ${meter.clientName} | رقم العداد: ${meter.meterNumber}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                      'قيمة الفاتورة المستحقة: ${dueAmount.toStringAsFixed(2)} ر.س'),
                  Text(
                    'رصيد محفظة العميل: ${meter.walletBalance.toStringAsFixed(2)} ر.س',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1B5E20),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'اختر طريقة السداد:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('كاش'),
                        selected: paymentMethod == 'كاش',
                        onSelected: (_) {
                          setLocal(() {
                            paymentMethod = 'كاش';
                            if (dueAmount > 0) {
                              amountCtrl.text = dueAmount.toStringAsFixed(2);
                            }
                          });
                        },
                      ),
                      ChoiceChip(
                        label: const Text('حوالة بنكية'),
                        selected: paymentMethod == 'حوالة بنكية',
                        onSelected: (_) {
                          setLocal(() {
                            paymentMethod = 'حوالة بنكية';
                            if (dueAmount > 0) {
                              amountCtrl.text = dueAmount.toStringAsFixed(2);
                            }
                          });
                        },
                      ),
                      if (hasWallet)
                        ChoiceChip(
                          label: const Text('من رصيد المحفظة'),
                          selected: paymentMethod == 'من رصيد المحفظة',
                          onSelected: (_) {
                            setLocal(() {
                              paymentMethod = 'من رصيد المحفظة';
                              final suggested = dueAmount <= meter.walletBalance
                                  ? dueAmount
                                  : meter.walletBalance;
                              amountCtrl.text = suggested.toStringAsFixed(2);
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'اكتب المبلغ',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: statusColor.withOpacity(0.5)),
                    ),
                    child: Text(
                      statusPreview,
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () async {
                  if (amountCtrl.text.trim().isEmpty ||
                      double.tryParse(amountCtrl.text.trim()) == null) {
                    _showSnack('يرجى كتابة المبلغ أولاً.', isError: true);
                    return;
                  }
                  if (isWalletMode && entered > maxAllowed + 0.0001) {
                    _showSnack(
                      'المبلغ يتجاوز رصيد المحفظة المتاح (${meter.walletBalance.toStringAsFixed(2)} ر.س).',
                      isError: true,
                    );
                    return;
                  }

                  final paidAmt = double.parse(entered.toStringAsFixed(2));
                  final delta =
                      double.parse((paidAmt - dueAmount).toStringAsFixed(2));

                  if (isWalletMode) {
                    meter.walletBalance = double.parse(
                      (meter.walletBalance - paidAmt).toStringAsFixed(2),
                    );
                  }

                  if (!meter.billedMonths.contains(month)) {
                    meter.billedMonths.add(month);
                  }
                  meter.paidMonths.add(month);
                  meter.lastPaidAmount = paidAmt;
                  meter.lastPaidDate = formatFullTimestamp(DateTime.now());

                  String outcomeDesc;
                  if (delta.abs() < 0.009) {
                    outcomeDesc =
                        'سداد كامل (${paidAmt.toStringAsFixed(2)} ر.س)';
                  } else if (delta > 0) {
                    if (!isWalletMode) {
                      meter.walletBalance = double.parse(
                        (meter.walletBalance + delta).toStringAsFixed(2),
                      );
                    }
                    outcomeDesc = isWalletMode
                        ? 'تم خصم ${paidAmt.toStringAsFixed(2)} ر.س من المحفظة (المتبقي في المحفظة: ${meter.walletBalance.toStringAsFixed(2)} ر.س)'
                        : 'سداد زائد (${paidAmt.toStringAsFixed(2)} ر.س) — تمت إضافة +${delta.toStringAsFixed(2)} ر.س إلى رصيد المحفظة (الرصيد الحالي: ${meter.walletBalance.toStringAsFixed(2)} ر.س)';
                  } else {
                    meter.customMonthAmounts[month] = paidAmt;
                    outcomeDesc =
                        'سداد ناقص (${paidAmt.toStringAsFixed(2)} ر.س من أصل ${dueAmount.toStringAsFixed(2)} ر.س) — الفرق المتبقي بالسالب: ${delta.toStringAsFixed(2)} ر.س';
                  }

                  _addLog(
                    category: 'payment',
                    monthKey: month,
                    title:
                        'تسديد فاتورة ($paymentMethod) — ${_actorLabel(session)}',
                    details:
                        'العميل: ${meter.clientName} (عداد ${meter.meterNumber}) | الشهر: $month | الطريقة: $paymentMethod | $outcomeDesc',
                    actor: _actorLabel(session),
                  );

                  await _saveStore();
                  if (mounted) Navigator.pop(ctx);
                  _showSnack('تم تسجيل السداد ($paymentMethod) بنجاح.');
                },
                child: const Text('تأكيد التسديد'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildRevenueArchiveTab(SessionInfo session) {
    final isAdmin = session.role == UserRoleType.admin;
    final totalMetersCount = _store.meters.length;

    final paidMetersForMonth = _store.meters
        .where((m) => m.isMonthPaid(_revenueSpecificMonth))
        .toList();
    final unpaidMetersForMonth = _store.meters
        .where(
          (m) =>
              m.billedMonths.contains(_revenueSpecificMonth) &&
              !m.isMonthPaid(_revenueSpecificMonth),
        )
        .toList();

    double monthIncome = 0;
    double monthRemaining = 0;
    for (final m in _store.meters) {
      final amt = m.amountForMonth(_revenueSpecificMonth);
      if (m.isMonthPaid(_revenueSpecificMonth)) {
        monthIncome += amt;
      } else if (m.billedMonths.contains(_revenueSpecificMonth)) {
        monthRemaining += amt;
      }
    }

    double projectTotalBilled = 0;
    double projectTotalArrears = 0;
    if (_revenueAllMonths) {
      for (final m in _store.meters) {
        projectTotalBilled += m.totalBilledAmount;
        projectTotalArrears += m.totalUnpaidAmount;
      }
    } else {
      for (final m in _store.meters) {
        final amt = m.amountForMonth(_revenueSpecificMonth);
        projectTotalBilled += amt;
        if (m.billedMonths.contains(_revenueSpecificMonth) &&
            !m.isMonthPaid(_revenueSpecificMonth)) {
          projectTotalArrears += amt;
        }
      }
    }

    const categories = [
      'جميع الأصناف',
      'مجموع عدد العدادات المسجلة',
      'الحسابات المسددة',
      'العدادات التي لم تدفع',
      'مجموع الدخل لهذا الشهر',
      'مجموع المتبقي لهذا الشهر',
      'مجموع المشروع بالكامل',
      'مجموع المتأخرات بالكامل',
    ];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'أرشيف الحسابات والإيرادات — الداودية',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0A2540),
                        ),
                      ),
                    ),
                    if (isAdmin)
                      TextButton.icon(
                        onPressed: _logout,
                        icon: const Icon(Icons.logout, size: 18, color: Color(0xFFB3261E)),
                        label: const Text(
                          'خروج',
                          style: TextStyle(color: Color(0xFFB3261E), fontWeight: FontWeight.bold),
                        ),
                      ),
                  ],
                ),
                if (isAdmin) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _openAdminControlCenterDialog,
                        icon: const Icon(Icons.admin_panel_settings, size: 18),
                        label: const Text('مركز تحكم المسؤول والأمان'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _openMaintenanceSystemDialog(session),
                        icon: const Icon(Icons.build_circle_outlined, size: 18),
                        label: const Text('نظام الصيانة والقطع والفواتير'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _revenueSpecificMonth,
                  decoration: const InputDecoration(
                    labelText: 'الشهر (2026)',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  items: kMonths2026
                      .map((m) => DropdownMenuItem(
                            value: m,
                            child: Text(
                              m,
                              softWrap: true,
                              overflow: TextOverflow.visible,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _revenueSpecificMonth = v);
                    }
                  },
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  menuMaxHeight: 480,
                  value: _revenueCategoryFilter,
                  decoration: const InputDecoration(
                    labelText: 'الصنف / الفلترة',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  selectedItemBuilder: (context) {
                    return categories
                        .map((c) => Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                c,
                                softWrap: true,
                                overflow: TextOverflow.visible,
                                style: const TextStyle(fontSize: 13.5),
                              ),
                            ))
                        .toList();
                  },
                  items: categories
                      .map((c) => DropdownMenuItem(
                            value: c,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Text(
                                c,
                                softWrap: true,
                                overflow: TextOverflow.visible,
                                style: const TextStyle(fontSize: 13.5),
                              ),
                            ),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _revenueCategoryFilter = v);
                    }
                  },
                ),
                const SizedBox(height: 14),
                if (_revenueCategoryFilter == 'جميع الأصناف' ||
                    _revenueCategoryFilter == 'مجموع عدد العدادات المسجلة')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'مجموع عدد العدادات المسجلة بالنظام: $totalMetersCount',
                      softWrap: true,
                      overflow: TextOverflow.visible,
                    ),
                  ),
                if (_revenueCategoryFilter == 'جميع الأصناف' ||
                    _revenueCategoryFilter == 'الحسابات المسددة')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'مجموع عدد الحسابات المسددة ($_revenueSpecificMonth): ${paidMetersForMonth.length}',
                      softWrap: true,
                      overflow: TextOverflow.visible,
                    ),
                  ),
                if (_revenueCategoryFilter == 'جميع الأصناف' ||
                    _revenueCategoryFilter == 'العدادات التي لم تدفع') ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'مجموع عدد العدادات التي لم تدفع ($_revenueSpecificMonth): ${unpaidMetersForMonth.length}',
                      softWrap: true,
                      overflow: TextOverflow.visible,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFB3261E),
                      ),
                    ),
                  ),
                  if (unpaidMetersForMonth.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    ...unpaidMetersForMonth.map(
                      (u) => Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          '• صاحب العداد: ${u.clientName} — رقم العداد: ${u.meterNumber} (${u.amountForMonth(_revenueSpecificMonth).toStringAsFixed(2)} ر.س)',
                          softWrap: true,
                          overflow: TextOverflow.visible,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                  ],
                ],
                if (_revenueCategoryFilter == 'جميع الأصناف' ||
                    _revenueCategoryFilter == 'مجموع الدخل لهذا الشهر') ...[
                  const Divider(height: 18),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'مجموع الدخل لهذا الشهر ($_revenueSpecificMonth): ${monthIncome.toStringAsFixed(2)} ر.س',
                      softWrap: true,
                      overflow: TextOverflow.visible,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
                if (_revenueCategoryFilter == 'جميع الأصناف' ||
                    _revenueCategoryFilter == 'مجموع المتبقي لهذا الشهر')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      'مجموع المتبقي لهذا الشهر ($_revenueSpecificMonth): ${monthRemaining.toStringAsFixed(2)} ر.س',
                      softWrap: true,
                      overflow: TextOverflow.visible,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment<bool>(
                      value: false,
                      label: Text(
                        'شهر منفصل',
                        softWrap: true,
                        overflow: TextOverflow.visible,
                      ),
                    ),
                    ButtonSegment<bool>(
                      value: true,
                      label: Text(
                        'جميع الشهور',
                        softWrap: true,
                        overflow: TextOverflow.visible,
                      ),
                    ),
                  ],
                  selected: {_revenueAllMonths},
                  onSelectionChanged: (sel) {
                    setState(() => _revenueAllMonths = sel.first);
                  },
                ),
                const SizedBox(height: 10),
                if (_revenueCategoryFilter == 'جميع الأصناف' ||
                    _revenueCategoryFilter == 'مجموع المشروع بالكامل')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'مجموع المشروع بالكامل (${_revenueAllMonths ? 'جميع الشهور' : _revenueSpecificMonth}): ${projectTotalBilled.toStringAsFixed(2)} ر.س',
                      softWrap: true,
                      overflow: TextOverflow.visible,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                if (_revenueCategoryFilter == 'جميع الأصناف' ||
                    _revenueCategoryFilter == 'مجموع المتأخرات بالكامل')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'مجموع المتأخرات بالكامل (${_revenueAllMonths ? 'جميع الشهور' : _revenueSpecificMonth}): ${projectTotalArrears.toStringAsFixed(2)} ر.س',
                      softWrap: true,
                      overflow: TextOverflow.visible,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFB3261E),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (isAdmin) ...[
          const SizedBox(height: 12),
          _buildAdminDepositApprovalsCard(),
          const SizedBox(height: 12),
          _buildAdminManagementCard(session),
        ],
      ],
    );
  }

  Widget _buildAdminDepositApprovalsCard() {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'قائمة صور الإيداعات وشحن المحافظ (للمسؤول فقط)',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0A2540),
              ),
            ),
            const SizedBox(height: 8),
            if (_store.depositSubmissions.isEmpty)
              const Text(
                'لا توجد إيداعات أو طلبات شحن واردة حالياً.',
                style: TextStyle(fontSize: 13, color: Colors.black54),
              )
            else
              ..._store.depositSubmissions.map((sub) {
                final isPending = sub.status == 'قيد المراجعة';
                return Card(
                  color: const Color(0xFFF7FAFD),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'العميل: ${sub.clientName} — عداد رقم ${sub.meterNumber}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'الوسيلة: ${sub.channel} | المبلغ: ${sub.amount.toStringAsFixed(2)} ر.س | المرفق: ${sub.receiptLabel}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        Text(
                          'الحالة: ${sub.status} • ${sub.timestamp}',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54),
                        ),
                        if (isPending) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              FilledButton(
                                onPressed: () async {
                                  MeterRecord? targetMeter;
                                  for (final m in _store.meters) {
                                    if (m.id == sub.clientId ||
                                        m.meterNumber == sub.meterNumber) {
                                      targetMeter = m;
                                      break;
                                    }
                                  }
                                  if (targetMeter != null) {
                                    targetMeter.walletBalance = double.parse(
                                      (targetMeter.walletBalance + sub.amount)
                                          .toStringAsFixed(2),
                                    );
                                  }
                                  sub.status = 'معتمد';
                                  _addLog(
                                    category: 'general',
                                    monthKey: _revenueSpecificMonth,
                                    title:
                                        'اعتماد إيداع وإضافة رصيد محفظة — المسؤول',
                                    details:
                                        'اعتمد المسؤول إيداع العميل ${sub.clientName} (${sub.amount.toStringAsFixed(2)} ر.س عبر ${sub.channel} — ${sub.receiptLabel}) وأضافه للمحفظة.',
                                    actor: 'المسؤول',
                                  );
                                  await _saveStore();
                                  _showSnack(
                                      'تم اعتماد الإيداع وإضافة المبلغ إلى محفظة العميل.');
                                },
                                child: const Text('اعتماد وإضافة للمحفظة'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: () async {
                                  sub.status = 'مرفوض';
                                  await _saveStore();
                                  _showSnack('تم رفض طلب الإيداع.');
                                },
                                child: const Text('رفض'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminManagementCard(SessionInfo session) {
    final unitPriceCtrl =
        TextEditingController(text: _store.defaultUnitPrice.toString());
    final kuraimiCtrl = TextEditingController(text: _store.kuraimiAccount);
    final jaibCtrl = TextEditingController(text: _store.jaibWalletAccount);
    final customPayCtrl =
        TextEditingController(text: _store.customPaymentAccount);

    final adminEmailCtrl = TextEditingController(text: _store.adminEmail);
    final adminPassCtrl = TextEditingController();

    final empNameCtrl = TextEditingController();
    final empNumCtrl = TextEditingController();
    final empUserCtrl = TextEditingController();
    final empPassCtrl = TextEditingController();

    final phoneCtrl =
        TextEditingController(text: _store.supportConfig.supportPhone);
    final waCtrl =
        TextEditingController(text: _store.supportConfig.whatsappNumber);
    final providerCtrl =
        TextEditingController(text: _store.supportConfig.aiProvider);
    bool aiEnabled = _store.supportConfig.aiEnabled;

    return StatefulBuilder(
      builder: (ctx, setLocal) => Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'قائمة المسؤول — الأسعار وحسابات الدفع للعميل',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: unitPriceCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'سعر الوحدة الواحدة (ر.س) — يُطبق على العدادات',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: kuraimiCtrl,
                decoration: const InputDecoration(
                  labelText: 'حساب بنك الكريمي (يُعرض للعميل للدفع)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: jaibCtrl,
                decoration: const InputDecoration(
                  labelText: 'حساب محفظة جيب (يُعرض للعميل للدفع)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: customPayCtrl,
                decoration: const InputDecoration(
                  labelText: 'حساب آخر للدفع يوضحه المسؤول ويظهر للعميل',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () async {
                  final parsed = double.tryParse(unitPriceCtrl.text.trim());
                  if (parsed == null || parsed <= 0) {
                    _showSnack('أدخل سعر وحدات صحيحاً أكبر من صفر.',
                        isError: true);
                    return;
                  }
                  _store.defaultUnitPrice = parsed;
                  for (final m in _store.meters) {
                    m.tariffPerUnit = parsed;
                  }
                  _store.kuraimiAccount = kuraimiCtrl.text.trim();
                  _store.jaibWalletAccount = jaibCtrl.text.trim();
                  _store.customPaymentAccount = customPayCtrl.text.trim();
                  _addLog(
                    category: 'general',
                    monthKey: _revenueSpecificMonth,
                    title: 'تحديث سعر الوحدات وحسابات الدفع — المسؤول',
                    details:
                        'تم تعيين سعر الوحدة: ${parsed.toStringAsFixed(2)} ر.س وتحديث حسابات الدفع للعملاء.',
                    actor: 'المسؤول',
                  );
                  await _saveStore();
                  _showSnack(
                      'تم حفظ سعر الوحدات وتطبيقه على العدادات وحفظ حسابات الدفع.');
                },
                child: const Text('حفظ وتطبيق السعر وحسابات الدفع'),
              ),
              const Divider(height: 28),
              const Text(
                'إعدادات حساب المسؤول (البريد الإلكتروني وكلمة المرور)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: adminEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني الخاص بالمسؤول',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: adminPassCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور الجديدة الخاصة بالمسؤول',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final newEmail = adminEmailCtrl.text.trim();
                  final newPass = adminPassCtrl.text.trim();
                  if (newEmail.isEmpty && newPass.isEmpty) {
                    _showSnack(
                        'أدخل بريداً إلكترونياً أو كلمة مرور جديدة للمسؤول.',
                        isError: true);
                    return;
                  }
                  if (newEmail.isNotEmpty) {
                    _store.adminEmail = newEmail;
                  }
                  if (newPass.isNotEmpty) {
                    _store.adminPassword = newPass;
                  }
                  adminPassCtrl.clear();
                  _addLog(
                    category: 'password',
                    monthKey: _revenueSpecificMonth,
                    title: 'تحديث بيانات حساب المسؤول',
                    details:
                        'تم تحديث بيانات حساب المسؤول${newEmail.isNotEmpty ? ' (البريد: $newEmail)' : ''}${newPass.isNotEmpty ? ' وكلمة المرور' : ''}.',
                    actor: 'المسؤول',
                  );
                  await _saveStore();
                  _showSnack('تم تحديث بيانات حساب المسؤول وحفظها.');
                },
                icon: const Icon(Icons.admin_panel_settings_outlined),
                label: const Text('حفظ بيانات المسؤول'),
              ),
              const Divider(height: 28),
              Text(
                'إدارة الموظفين (العدد الحالي: ${_store.staffAccounts.length})',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: empNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم الموظف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: empNumCtrl,
                decoration: const InputDecoration(
                  labelText: 'رقم الموظف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: empUserCtrl,
                decoration: const InputDecoration(
                  labelText: 'الاسم المستخدم الخاص بالموظف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: empPassCtrl,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () async {
                  final name = empNameCtrl.text.trim();
                  final empNo = empNumCtrl.text.trim();
                  final u = empUserCtrl.text.trim();
                  final p = empPassCtrl.text.trim();

                  if (name.isEmpty ||
                      empNo.isEmpty ||
                      !isValidMultilingualUsername(u) ||
                      p.isEmpty) {
                    _showSnack(
                      'أدخل اسم الموظف، رقم الموظف، اسم مستخدم صالح (عربي/إنجليزي/أرقام)، وكلمة المرور.',
                      isError: true,
                    );
                    return;
                  }

                  _store.staffAccounts.add(
                    StaffAccount(
                      name: name,
                      employeeNumber: empNo,
                      username: u,
                      password: p,
                    ),
                  );
                  _addLog(
                    category: 'general',
                    monthKey: _selectedMonthFilter,
                    title: 'إضافة موظف — ${_actorLabel(session)}',
                    details:
                        'تمت إضافة الموظف: $name (رقم الموظف: $empNo | اسم المستخدم: $u) وتحديث المخزن المحلي فوراً.',
                    actor: _actorLabel(session),
                  );
                  empNameCtrl.clear();
                  empNumCtrl.clear();
                  empUserCtrl.clear();
                  empPassCtrl.clear();
                  await _saveStore();
                  setLocal(() {});
                  _showSnack(
                      'تمت إضافة الموظف وحفظ بياناته فوراً في المخزن المحلي.');
                },
                icon: const Icon(Icons.person_add),
                label: const Text('إضافة موظف'),
              ),
              const SizedBox(height: 12),
              if (_store.staffAccounts.isEmpty)
                const Text(
                  'لا يوجد موظفون مضافون حالياً.',
                  style: TextStyle(fontSize: 13, color: Colors.black54),
                )
              else
                ...List.generate(_store.staffAccounts.length, (idx) {
                  final st = _store.staffAccounts[idx];
                  return Card(
                    color: const Color(0xFFF7FAFD),
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text('${st.name} (رقم: ${st.employeeNumber})'),
                      subtitle: Text('اسم المستخدم: ${st.username}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'تغيير كلمة مرور الموظف',
                            icon: const Icon(Icons.key),
                            onPressed: () async {
                              final newPass = await _promptNewPassword(
                                  '${st.name} (${st.username})');
                              if (newPass != null && newPass.isNotEmpty) {
                                st.password = newPass;
                                _addLog(
                                  category: 'password',
                                  monthKey: _selectedMonthFilter,
                                  title: 'تغيير كلمة مرور موظف — المسؤول',
                                  details:
                                      'تم تغيير كلمة مرور الموظف (${st.name} / ${st.username}) وتحديثها فوراً.',
                                  actor: 'المسؤول',
                                );
                                await _saveStore();
                                setLocal(() {});
                                _showSnack(
                                    'تم تحديث كلمة مرور الموظف وحفظها فوراً.');
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'حذف موظف',
                            icon: const Icon(Icons.delete_outline,
                                color: Color(0xFFB3261E)),
                            onPressed: () async {
                              final removed =
                                  _store.staffAccounts.removeAt(idx);
                              _addLog(
                                category: 'general',
                                monthKey: _selectedMonthFilter,
                                title: 'حذف موظف — المسؤول',
                                details:
                                    'تم حذف الموظف (${removed.name} / ${removed.username}) من المخزن المحلي.',
                                actor: 'المسؤول',
                              );
                              await _saveStore();
                              setLocal(() {});
                              _showSnack('تم حذف الموظف.');
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              const Divider(height: 28),
              const Text(
                'إعدادات الدعم الفني وواتساب التطبيق (خاص بالمسؤول)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(
                  labelText: 'رقم الدعم الفني',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: waCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'رقم واتساب الخاص بالتطبيق',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: providerCtrl,
                decoration: const InputDecoration(
                  labelText: 'معيار / مزوّد الرد الذكي (AI / Webhook)',
                  border: OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                value: aiEnabled,
                onChanged: (v) => setLocal(() => aiEnabled = v),
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'تفعيل معيار الرد الذكي للاستعلام عن الفواتير عبر الجوال'),
              ),
              OutlinedButton(
                onPressed: () async {
                  _store.supportConfig = SupportAndAiConfig(
                    supportPhone: phoneCtrl.text.trim(),
                    whatsappNumber: waCtrl.text.trim(),
                    aiEnabled: aiEnabled,
                    aiProvider: providerCtrl.text.trim().isEmpty
                        ? 'webhook_ai'
                        : providerCtrl.text.trim(),
                  );
                  await _saveStore();
                  _showSnack('تم حفظ إعدادات الدعم الفني والواتساب.');
                },
                child: const Text('حفظ إعدادات الدعم الفني'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // [تعديل #2] تحسين المساحة والتمرير في سجل الرقابة لتصفح مريح
  Widget _buildAuditTab() {
    final monthScopedLogs = _store.logs.where((e) {
      return _auditMonthFilter == 'الكل' || e.monthKey == _auditMonthFilter;
    }).toList();

    final addedLogs =
        monthScopedLogs.where((e) => e.category == 'meter_add').toList();
    final deletedLogs =
        monthScopedLogs.where((e) => e.category == 'meter_delete').toList();

    final displayedEntries = monthScopedLogs.where((e) {
      if (_auditSectionFilter == 'تسجيل العدادات') {
        return e.category == 'meter_add';
      } else if (_auditSectionFilter == 'حذف العدادات') {
        return e.category == 'meter_delete';
      } else if (_auditSectionFilter == 'تعديلات كلمات المرور') {
        return e.category == 'password';
      }
      return true;
    }).toList();

    final monthLabel =
        _auditMonthFilter == 'الكل' ? 'جميع الشهور' : _auditMonthFilter;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
      children: [
        Card(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: _auditMonthFilter,
                  decoration: const InputDecoration(
                    labelText: 'أرشفة سجل الرقابة حسب الشهر (2026)',
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                  items: ['الكل', ...kMonths2026]
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _auditMonthFilter = v);
                  },
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F6FC),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'رقابة تسجيل العدادات ($monthLabel): عدد المسجلة ${addedLogs.length}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                      ...addedLogs.map(
                        (l) => Text(
                          '• ${l.details} (${l.actor})',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'رقابة حذف العدادات ($monthLabel): عدد المحذوفة ${deletedLogs.length}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: Color(0xFFB3261E),
                        ),
                      ),
                      ...deletedLogs.map(
                        (l) => Text(
                          '• ${l.details} (${l.actor})',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      label: const Text('الكل', style: TextStyle(fontSize: 12)),
                      selected: _auditSectionFilter == 'الكل',
                      onSelected: (_) =>
                          setState(() => _auditSectionFilter = 'الكل'),
                    ),
                    ChoiceChip(
                      label: const Text('رقابة تسجيل العدادات',
                          style: TextStyle(fontSize: 12)),
                      selected: _auditSectionFilter == 'تسجيل العدادات',
                      onSelected: (_) =>
                          setState(() => _auditSectionFilter = 'تسجيل العدادات'),
                    ),
                    ChoiceChip(
                      label: const Text('رقابة حذف العدادات',
                          style: TextStyle(fontSize: 12)),
                      selected: _auditSectionFilter == 'حذف العدادات',
                      onSelected: (_) =>
                          setState(() => _auditSectionFilter = 'حذف العدادات'),
                    ),
                    ChoiceChip(
                      label: const Text('تعديلات كلمات المرور',
                          style: TextStyle(fontSize: 12)),
                      selected: _auditSectionFilter == 'تعديلات كلمات المرور',
                      onSelected: (_) => setState(
                          () => _auditSectionFilter = 'تعديلات كلمات المرور'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        if (displayedEntries.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('لا توجد سجلات مطابقة.')),
          )
        else
          ...displayedEntries.map(
            (item) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'الشهر: ${item.monthKey} | المنفّذ: ${item.actor}',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.details,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.timestamp,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }


  Widget _buildStaffWorkspace(SessionInfo session) {
    final staff = session.staffAccount;
    if (staff == null) {
      return _buildMetersAndPaymentsTab(session);
    }
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: const Color(0xFFEAF2F8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${staff.name} (${staff.username}) • ${staffJobRoleLabel(staff.jobRole)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Color(0xFF0A2540),
                  ),
                ),
              ),
              if (staff.canManageMaintenance || staff.jobRole == StaffJobRole.maintenance)
                TextButton.icon(
                  onPressed: () => _openMaintenanceSystemDialog(session),
                  icon: const Icon(Icons.build, size: 18),
                  label: const Text('الصيانة'),
                ),
              TextButton.icon(
                onPressed: _logout,
                icon: const Icon(Icons.logout, size: 18, color: Color(0xFFB3261E)),
                label: const Text(
                  'خروج',
                  style: TextStyle(color: Color(0xFFB3261E), fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _buildMetersAndPaymentsTab(session)),
      ],
    );
  }

  Future<void> _openMaintenanceSystemDialog(SessionInfo session) async {
    int subTab = _maintenanceSubTab;
    String searchQ = _maintenanceSearchQuery;
    final meterCtrl = TextEditingController();
    final clientCtrl = TextEditingController();
    final zoneCtrl = TextEditingController();
    final squareCtrl = TextEditingController();
    final faultCtrl = TextEditingController(text: 'عطل عداد / تسرب');
    final descCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final filteredReqs = _store.maintenanceRequests.where((r) {
            final q = searchQ.trim().toLowerCase();
            if (q.isEmpty) return true;
            return r.meterNumber.toLowerCase().contains(q) ||
                r.clientName.toLowerCase().contains(q) ||
                r.faultReason.toLowerCase().contains(q) ||
                r.status.toLowerCase().contains(q);
          }).toList();

          double totalPartsCost = 0;
          for (final p in _store.maintenanceSpareParts) {
            totalPartsCost += p.totalCost;
          }
          double totalWagesCost = 0;
          for (final w in _store.maintenanceWages) {
            totalWagesCost += w.totalCost;
          }
          double totalInvoicesCost = 0;
          for (final inv in _store.maintenanceInvoices) {
            totalInvoicesCost += inv.grandTotal;
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.build_circle_outlined, color: Color(0xFF0A2540)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'نظام الصيانة وقطع الغيار والأجور والفواتير',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 760,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment<int>(value: 0, label: Text('الطلبات')),
                        ButtonSegment<int>(value: 1, label: Text('قطع وأجور')),
                        ButtonSegment<int>(value: 2, label: Text('الفواتير')),
                      ],
                      selected: {subTab},
                      onSelectionChanged: (s) {
                        setLocal(() {
                          subTab = s.first;
                          _maintenanceSubTab = subTab;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    if (subTab == 0) ...[
                      TextField(
                        decoration: const InputDecoration(
                          labelText: 'بحث برقم العداد أو اسم العميل أو الحالة',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) {
                          setLocal(() {
                            searchQ = v;
                            _maintenanceSearchQuery = v;
                          });
                        },
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'إضافة طلب صيانة جديد:',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: meterCtrl,
                              decoration: const InputDecoration(
                                labelText: 'رقم العداد',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: clientCtrl,
                              decoration: const InputDecoration(
                                labelText: 'اسم العميل',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: zoneCtrl,
                              decoration: const InputDecoration(
                                labelText: 'المنطقة',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: squareCtrl,
                              decoration: const InputDecoration(
                                labelText: 'المربع',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: faultCtrl,
                        decoration: const InputDecoration(
                          labelText: 'سبب العطل',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: descCtrl,
                        decoration: const InputDecoration(
                          labelText: 'وصف المشكلة',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: () async {
                          final mNum = meterCtrl.text.trim();
                          final desc = descCtrl.text.trim();
                          if (mNum.isEmpty || desc.isEmpty) {
                            _showSnack('يرجى إدخال رقم العداد ووصف المشكلة.', isError: true);
                            return;
                          }
                          MeterRecord? matched;
                          for (final m in _store.meters) {
                            if (m.meterNumber.trim() == mNum) {
                              matched = m;
                              break;
                            }
                          }
                          final req = MaintenanceRequestRecord(
                            id: 'MNT-${DateTime.now().microsecondsSinceEpoch}',
                            meterNumber: mNum,
                            clientName: clientCtrl.text.trim().isNotEmpty
                                ? clientCtrl.text.trim()
                                : (matched?.clientName ?? 'غير محدد'),
                            zoneName: zoneCtrl.text.trim().isNotEmpty
                                ? zoneCtrl.text.trim()
                                : (matched?.zoneName ?? ''),
                            squareName: squareCtrl.text.trim().isNotEmpty
                                ? squareCtrl.text.trim()
                                : (matched?.squareName ?? ''),
                            faultReason: faultCtrl.text.trim().isEmpty
                                ? 'صيانة عامة'
                                : faultCtrl.text.trim(),
                            problemDescription: desc,
                            status: 'جديد',
                            assignedTechUsername:
                                session.role == UserRoleType.staff ? session.username : '',
                            assignedTechName:
                                session.role == UserRoleType.staff ? session.displayName : '',
                            createdAt: formatFullTimestamp(DateTime.now()),
                          );
                          _store.maintenanceRequests.insert(0, req);
                          _addLog(
                            category: 'general',
                            monthKey: _selectedMonthFilter,
                            title: 'إنشاء طلب صيانة (${req.id}) — ${_actorLabel(session)}',
                            details:
                                'تم فتح طلب صيانة للعداد ${req.meterNumber} (${req.clientName}) — السبب: ${req.faultReason}.',
                            actor: _actorLabel(session),
                          );
                          meterCtrl.clear();
                          clientCtrl.clear();
                          zoneCtrl.clear();
                          squareCtrl.clear();
                          descCtrl.clear();
                          await _saveStore();
                          setLocal(() {});
                          _showSnack('تم تسجيل طلب الصيانة بنجاح.');
                        },
                        icon: const Icon(Icons.add_task),
                        label: const Text('تسجيل طلب الصيانة'),
                      ),
                      const Divider(height: 20),
                      Text(
                        'طلبات الصيانة المسجلة (${filteredReqs.length}):',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      if (filteredReqs.isEmpty)
                        const Text('لا توجد طلبات صيانة مطابقة حالياً.')
                      else
                        ...filteredReqs.map((r) => Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${r.id} • عداد: ${r.meterNumber} (${r.clientName})',
                                      style: const TextStyle(fontWeight: FontWeight.bold),
                                    ),
                                    Text('السبب: ${r.faultReason} | الحالة: ${r.status}'),
                                    Text('الوصف: ${r.problemDescription}'),
                                    if (r.assignedTechName.isNotEmpty)
                                      Text('الفني المكلّف: ${r.assignedTechName}'),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      children: [
                                        for (final stLabel in ['جديد', 'جاري التنفيذ', 'مكتمل'])
                                          ChoiceChip(
                                            label: Text(stLabel, style: const TextStyle(fontSize: 11.5)),
                                            selected: r.status == stLabel,
                                            onSelected: (_) async {
                                              r.status = stLabel;
                                              if (stLabel == 'مكتمل') {
                                                r.completedAt = formatFullTimestamp(DateTime.now());
                                              }
                                              await _saveStore();
                                              setLocal(() {});
                                            },
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            )),
                    ] else if (subTab == 1) ...[
                      Text(
                        'إجمالي قطع الغيار: ${totalPartsCost.toStringAsFixed(2)} ر.س | إجمالي الأجور: ${totalWagesCost.toStringAsFixed(2)} ر.س',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      _MaintenancePartsAndWagesForm(
                        requests: _store.maintenanceRequests,
                        staffAccounts: _store.staffAccounts,
                        session: session,
                        onSavePart: (part) async {
                          _store.maintenanceSpareParts.insert(0, part);
                          await _saveStore();
                          setLocal(() {});
                        },
                        onSaveWage: (wage) async {
                          _store.maintenanceWages.insert(0, wage);
                          await _saveStore();
                          setLocal(() {});
                        },
                      ),
                      const Divider(height: 18),
                      const Text('سجل قطع الغيار:', style: TextStyle(fontWeight: FontWeight.bold)),
                      ..._store.maintenanceSpareParts.map(
                        (p) => Text(
                          '• [${p.requestId}] ${p.partName} × ${p.quantity} = ${p.totalCost.toStringAsFixed(2)} ر.س (${p.recordedAt})',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text('سجل أجور الفنيين:', style: TextStyle(fontWeight: FontWeight.bold)),
                      ..._store.maintenanceWages.map(
                        (w) => Text(
                          '• [${w.requestId}] ${w.technicianName}: أجر ${w.wageAmount.toStringAsFixed(2)} + إضافي ${w.extraExpenses.toStringAsFixed(2)} = ${w.totalCost.toStringAsFixed(2)} ر.س',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ] else ...[
                      Text(
                        'إجمالي فواتير الصيانة الصادرة: ${totalInvoicesCost.toStringAsFixed(2)} ر.س',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      _MaintenanceInvoiceCreator(
                        requests: _store.maintenanceRequests,
                        spareParts: _store.maintenanceSpareParts,
                        wages: _store.maintenanceWages,
                        onCreateInvoice: (inv) async {
                          _store.maintenanceInvoices.insert(0, inv);
                          _addLog(
                            category: 'general',
                            monthKey: _selectedMonthFilter,
                            title: 'إصدار فاتورة صيانة (${inv.id})',
                            details:
                                'فاتورة صيانة للطلب ${inv.requestId} (عداد ${inv.meterNumber}) بإجمالي ${inv.grandTotal.toStringAsFixed(2)} ر.س.',
                            actor: _actorLabel(session),
                          );
                          await _saveStore();
                          setLocal(() {});
                          _showSnack('تم إصدار وحفظ فاتورة الصيانة.');
                        },
                      ),
                      const Divider(height: 18),
                      ..._store.maintenanceInvoices.map(
                        (inv) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text('${inv.id} • عداد ${inv.meterNumber}'),
                            subtitle: Text(
                              'قطع: ${inv.partsCost.toStringAsFixed(2)} | أجور: ${inv.laborCost.toStringAsFixed(2)} | إضافات: ${inv.extraCost.toStringAsFixed(2)}\n${inv.workSummary}',
                            ),
                            trailing: Text(
                              '${inv.grandTotal.toStringAsFixed(2)} ر.س',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openAdminControlCenterDialog() async {
    if (_session?.role != UserRoleType.admin) return;
    final verified = await _verifyAdminIdentityDialog(
      reason: 'الدخول إلى مركز تحكم المسؤول والأمان',
    );
    if (!verified || !mounted) return;

    String activeSection = _adminActiveModule;
    final dispNameCtrl = TextEditingController(text: _store.adminDisplayName);
    final adminUserCtrl = TextEditingController(text: _store.adminUsername);
    final adminEmailCtrl = TextEditingController(text: _store.adminEmail);
    final adminPassCtrl = TextEditingController();
    final pinCtrl = TextEditingController(text: _store.adminTwoFactorPin);
    bool twoFaEnabled = _store.adminTwoFactorEnabled;

    final staffNameCtrl = TextEditingController();
    final staffEmpNoCtrl = TextEditingController();
    final staffUserCtrl = TextEditingController();
    final staffPassCtrl = TextEditingController();
    StaffJobRole staffRole = StaffJobRole.collector;
    bool canManageMeters = true;
    bool canRecordPayments = true;
    bool canViewArchive = true;
    bool canManageMaintenance = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.shield, color: Color(0xFF0A2540)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'مركز تحكم المسؤول (الأمان، الموظفون، النسخ الاحتياطي)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 780,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('حساب المسؤول'),
                        selected: activeSection == 'profile',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'profile';
                          _adminActiveModule = 'profile';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('الأمان والجلسات (2FA)'),
                        selected: activeSection == 'security',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'security';
                          _adminActiveModule = 'security';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('الموظفون والصلاحيات'),
                        selected: activeSection == 'staff',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'staff';
                          _adminActiveModule = 'staff';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('النسخ الاحتياطي'),
                        selected: activeSection == 'backup',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'backup';
                          _adminActiveModule = 'backup';
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (activeSection == 'profile' || activeSection == 'dashboard') ...[
                    TextField(
                      controller: dispNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'الاسم الظاهر للمسؤول',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: adminUserCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم مستخدم المسؤول',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: adminEmailCtrl,
                      decoration: const InputDecoration(
                        labelText: 'البريد الإلكتروني للمسؤول',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: adminPassCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'كلمة مرور جديدة للمسؤول (اختياري)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () async {
                        final u = adminUserCtrl.text.trim();
                        if (!isValidAdminUsername(u)) {
                          _showSnack('اسم مستخدم المسؤول غير صالح.', isError: true);
                          return;
                        }
                        _store.adminDisplayName = dispNameCtrl.text.trim().isEmpty
                            ? 'المسؤول العام'
                            : dispNameCtrl.text.trim();
                        _store.adminUsername = u;
                        _store.adminEmail = adminEmailCtrl.text.trim();
                        final np = adminPassCtrl.text.trim();
                        if (np.isNotEmpty) {
                          if (!isStrongPassword(np)) {
                            _showSnack(
                              'كلمة المرور يجب أن تكون 8 أحرف على الأقل وتحتوي على حرف ورقم.',
                              isError: true,
                            );
                            return;
                          }
                          _store.adminPassword = PasswordSecurityUtil.hashPassword(np);
                          adminPassCtrl.clear();
                        }
                        _addSecurityEvent(
                          eventType: 'تحديث بيانات المسؤول',
                          description: 'تم تحديث بيانات حساب المسؤول وحفظها.',
                        );
                        await _saveStore();
                        setLocal(() {});
                        _showSnack('تم حفظ بيانات حساب المسؤول بنجاح.');
                      },
                      icon: const Icon(Icons.save),
                      label: const Text('حفظ بيانات المسؤول'),
                    ),
                  ] else if (activeSection == 'security') ...[
                    SwitchListTile(
                      value: twoFaEnabled,
                      onChanged: (v) => setLocal(() => twoFaEnabled = v),
                      title: const Text('تفعيل التحقق بخطوتين (2FA) لحساب المسؤول'),
                    ),
                    TextField(
                      controller: pinCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'رمز التحقق بخطوتين (PIN)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () async {
                              _store.adminTwoFactorEnabled = twoFaEnabled;
                              if (pinCtrl.text.trim().isNotEmpty) {
                                _store.adminTwoFactorPin = pinCtrl.text.trim();
                              }
                              _addSecurityEvent(
                                eventType: 'إعدادات التحقق بخطوتين',
                                description:
                                    'تم تحديث حالة 2FA إلى: ${twoFaEnabled ? 'مفعّل' : 'معطّل'}.',
                              );
                              await _saveStore();
                              _showSnack('تم حفظ إعدادات الأمان (2FA).');
                            },
                            child: const Text('حفظ إعدادات 2FA'),
                          ),
                        ),
                        if (_store.securityLock.isLocked) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () async {
                              _store.securityLock.failedAttempts = 0;
                              _store.securityLock.lockedUntil = null;
                              _addSecurityEvent(
                                eventType: 'فك الحظر المؤقت',
                                description: 'قام المسؤول بفك الحظر المؤقت عن تسجيل الدخول.',
                              );
                              await _saveStore();
                              setLocal(() {});
                              _showSnack('تم فك الحظر المؤقت بنجاح.');
                            },
                            child: const Text('فك الحظر الآن'),
                          ),
                        ],
                      ],
                    ),
                    const Divider(height: 18),
                    const Text('الجلسات المسجلة:', style: TextStyle(fontWeight: FontWeight.bold)),
                    ..._store.adminSessions.take(8).map(
                          (s) => ListTile(
                            dense: true,
                            title: Text('${s.deviceLabel} (${s.isActive ? 'نشطة' : 'منتهية'})'),
                            subtitle: Text('دخول: ${s.loginTime} • آخر نشاط: ${s.lastActivity}'),
                            trailing: s.isActive
                                ? TextButton(
                                    onPressed: () async {
                                      s.isActive = false;
                                      await _saveStore();
                                      setLocal(() {});
                                    },
                                    child: const Text('إنهاء'),
                                  )
                                : null,
                          ),
                        ),
                    const Divider(height: 14),
                    const Text('سجل الأحداث الأمنية:', style: TextStyle(fontWeight: FontWeight.bold)),
                    ..._store.securityEvents.take(10).map(
                          (ev) => Text(
                            '• [${ev.eventType}] ${ev.description} (${ev.timestamp})',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                  ] else if (activeSection == 'staff') ...[
                    TextField(
                      controller: staffNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم الموظف',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: staffEmpNoCtrl,
                            decoration: const InputDecoration(
                              labelText: 'رقم الموظف',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<StaffJobRole>(
                            value: staffRole,
                            decoration: const InputDecoration(
                              labelText: 'الوظيفة',
                              border: OutlineInputBorder(),
                            ),
                            items: StaffJobRole.values
                                .map((r) => DropdownMenuItem(
                                      value: r,
                                      child: Text(staffJobRoleLabel(r)),
                                    ))
                                .toList(),
                            onChanged: (r) {
                              if (r != null) {
                                setLocal(() {
                                  staffRole = r;
                                  canManageMaintenance = r == StaffJobRole.maintenance;
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: staffUserCtrl,
                            decoration: const InputDecoration(
                              labelText: 'اسم المستخدم',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: staffPassCtrl,
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    CheckboxListTile(
                      value: canManageMeters,
                      onChanged: (v) => setLocal(() => canManageMeters = v ?? true),
                      dense: true,
                      title: const Text('صلاحية إدارة العدادات'),
                    ),
                    CheckboxListTile(
                      value: canRecordPayments,
                      onChanged: (v) => setLocal(() => canRecordPayments = v ?? true),
                      dense: true,
                      title: const Text('صلاحية تسجيل السداد'),
                    ),
                    CheckboxListTile(
                      value: canViewArchive,
                      onChanged: (v) => setLocal(() => canViewArchive = v ?? true),
                      dense: true,
                      title: const Text('صلاحية عرض الأرشيف'),
                    ),
                    CheckboxListTile(
                      value: canManageMaintenance,
                      onChanged: (v) => setLocal(() => canManageMaintenance = v ?? false),
                      dense: true,
                      title: const Text('صلاحية إدارة الصيانة'),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        final nm = staffNameCtrl.text.trim();
                        final empNo = staffEmpNoCtrl.text.trim();
                        final u = staffUserCtrl.text.trim();
                        final p = staffPassCtrl.text.trim();
                        if (nm.isEmpty || empNo.isEmpty || !isValidMultilingualUsername(u) || p.isEmpty) {
                          _showSnack('أدخل جميع بيانات الموظف بشكل صحيح.', isError: true);
                          return;
                        }
                        _store.staffAccounts.add(
                          StaffAccount(
                            name: nm,
                            employeeNumber: empNo,
                            username: u,
                            password: PasswordSecurityUtil.hashPassword(p),
                            jobRole: staffRole,
                            isActive: true,
                            canManageMeters: canManageMeters,
                            canRecordPayments: canRecordPayments,
                            canViewArchive: canViewArchive,
                            canManageMaintenance: canManageMaintenance,
                          ),
                        );
                        _addLog(
                          category: 'general',
                          monthKey: _selectedMonthFilter,
                          title: 'إضافة موظف بصلاحيات (${staffJobRoleLabel(staffRole)})',
                          details: 'تمت إضافة الموظف $nm ($u) بوظيفة ${staffJobRoleLabel(staffRole)}.',
                          actor: 'المسؤول',
                        );
                        staffNameCtrl.clear();
                        staffEmpNoCtrl.clear();
                        staffUserCtrl.clear();
                        staffPassCtrl.clear();
                        await _saveStore();
                        setLocal(() {});
                        _showSnack('تمت إضافة الموظف وحفظ صلاحياته.');
                      },
                      icon: const Icon(Icons.person_add),
                      label: const Text('إضافة موظف'),
                    ),
                    const Divider(height: 16),
                    ..._store.staffAccounts.map(
                      (st) => SwitchListTile(
                        value: st.isActive,
                        onChanged: (val) async {
                          st.isActive = val;
                          await _saveStore();
                          setLocal(() {});
                        },
                        title: Text('${st.name} • ${staffJobRoleLabel(st.jobRole)}'),
                        subtitle: Text('المستخدم: ${st.username} • صيانة: ${st.canManageMaintenance ? 'نعم' : 'لا'}'),
                      ),
                    ),
                  ] else ...[
                    const Text(
                      'تصدير واستعادة نسخة احتياطية JSON لكامل بيانات النظام:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: () {
                        final jsonStr = const JsonEncoder.withIndent('  ').convert(_store.toJson());
                        showDialog(
                          context: context,
                          builder: (dCtx) => AlertDialog(
                            title: const Text('النسخة الاحتياطية (JSON)'),
                            content: SizedBox(
                              width: 600,
                              child: SingleChildScrollView(child: SelectableText(jsonStr)),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dCtx),
                                child: const Text('إغلاق'),
                              ),
                            ],
                          ),
                        );
                      },
                      icon: const Icon(Icons.download),
                      label: const Text('عرض / تصدير نسخة احتياطية JSON'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final restoreCtrl = TextEditingController();
                        await showDialog(
                          context: context,
                          builder: (rCtx) => AlertDialog(
                            title: const Text('استعادة نسخة احتياطية JSON'),
                            content: TextField(
                              controller: restoreCtrl,
                              maxLines: 8,
                              decoration: const InputDecoration(
                                labelText: 'الصق محتوى JSON هنا',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(rCtx),
                                child: const Text('إلغاء'),
                              ),
                              FilledButton(
                                onPressed: () async {
                                  try {
                                    final decoded = jsonDecode(restoreCtrl.text.trim()) as Map<String, dynamic>;
                                    _store = DawadiyaStore.fromJson(decoded);
                                    _addLog(
                                      category: 'general',
                                      monthKey: _selectedMonthFilter,
                                      title: 'استعادة نسخة احتياطية — المسؤول',
                                      details: 'تمت استعادة بيانات النظام من نسخة احتياطية JSON.',
                                      actor: 'المسؤول',
                                    );
                                    await _saveStore();
                                    if (rCtx.mounted) Navigator.pop(rCtx);
                                    setLocal(() {});
                                    _showSnack('تمت استعادة النسخة الاحتياطية بنجاح.');
                                  } catch (_) {
                                    _showSnack('صيغة JSON غير صحيحة.', isError: true);
                                  }
                                },
                                child: const Text('استعادة'),
                              ),
                            ],
                          ),
                        );
                      },
                      icon: const Icon(Icons.restore),
                      label: const Text('استعادة من نسخة JSON'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MaintenancePartsAndWagesForm extends StatefulWidget {
  final List<MaintenanceRequestRecord> requests;
  final List<StaffAccount> staffAccounts;
  final SessionInfo session;
  final Future<void> Function(MaintenanceSparePart part) onSavePart;
  final Future<void> Function(MaintenanceWageRecord wage) onSaveWage;

  const _MaintenancePartsAndWagesForm({
    required this.requests,
    required this.staffAccounts,
    required this.session,
    required this.onSavePart,
    required this.onSaveWage,
  });

  @override
  State<_MaintenancePartsAndWagesForm> createState() =>
      _MaintenancePartsAndWagesFormState();
}

class _MaintenancePartsAndWagesFormState
    extends State<_MaintenancePartsAndWagesForm> {
  String? _selectedReqId;
  final _partNameCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _unitCostCtrl = TextEditingController();
  final _wageCtrl = TextEditingController();
  final _extraCtrl = TextEditingController(text: '0');
  final _wageNotesCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.requests.isNotEmpty) {
      _selectedReqId = widget.requests.first.id;
    }
  }

  @override
  void dispose() {
    _partNameCtrl.dispose();
    _qtyCtrl.dispose();
    _unitCostCtrl.dispose();
    _wageCtrl.dispose();
    _extraCtrl.dispose();
    _wageNotesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.requests.isEmpty) {
      return const Text('أضف طلب صيانة أولاً لتسجيل قطع الغيار أو الأجور.');
    }
    final reqId = _selectedReqId ?? widget.requests.first.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          value: reqId,
          decoration: const InputDecoration(
            labelText: 'اختر طلب الصيانة',
            border: OutlineInputBorder(),
          ),
          items: widget.requests
              .map((r) => DropdownMenuItem(
                    value: r.id,
                    child: Text('${r.id} — عداد ${r.meterNumber} (${r.clientName})'),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _selectedReqId = v),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextField(
                controller: _partNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم قطعة الغيار',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: _qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'الكمية',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: _unitCostCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'السعر',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        OutlinedButton(
          onPressed: () async {
            final name = _partNameCtrl.text.trim();
            final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
            final cost = double.tryParse(_unitCostCtrl.text.trim()) ?? 0;
            if (name.isEmpty || qty <= 0 || cost < 0) return;
            await widget.onSavePart(
              MaintenanceSparePart(
                id: 'PRT-${DateTime.now().microsecondsSinceEpoch}',
                requestId: reqId,
                partName: name,
                quantity: qty,
                unitCost: cost,
                recordedAt: formatFullTimestamp(DateTime.now()),
              ),
            );
            _partNameCtrl.clear();
            _unitCostCtrl.clear();
          },
          child: const Text('+ إضافة قطعة غيار'),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _wageCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'أجر الفني',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _extraCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'مصاريف إضافية',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _wageNotesCtrl,
          decoration: const InputDecoration(
            labelText: 'ملاحظات الأجر (اختياري)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 6),
        FilledButton(
          onPressed: () async {
            final w = double.tryParse(_wageCtrl.text.trim()) ?? 0;
            final ex = double.tryParse(_extraCtrl.text.trim()) ?? 0;
            if (w <= 0 && ex <= 0) return;
            await widget.onSaveWage(
              MaintenanceWageRecord(
                id: 'WAG-${DateTime.now().microsecondsSinceEpoch}',
                requestId: reqId,
                technicianUsername: widget.session.username,
                technicianName: widget.session.displayName,
                wageAmount: w,
                extraExpenses: ex,
                notes: _wageNotesCtrl.text.trim(),
                recordedAt: formatFullTimestamp(DateTime.now()),
              ),
            );
            _wageCtrl.clear();
            _wageNotesCtrl.clear();
          },
          child: const Text('+ تسجيل أجر الفني'),
        ),
      ],
    );
  }
}

class _MaintenanceInvoiceCreator extends StatefulWidget {
  final List<MaintenanceRequestRecord> requests;
  final List<MaintenanceSparePart> spareParts;
  final List<MaintenanceWageRecord> wages;
  final Future<void> Function(MaintenanceInvoiceRecord inv) onCreateInvoice;

  const _MaintenanceInvoiceCreator({
    required this.requests,
    required this.spareParts,
    required this.wages,
    required this.onCreateInvoice,
  });

  @override
  State<_MaintenanceInvoiceCreator> createState() =>
      _MaintenanceInvoiceCreatorState();
}

class _MaintenanceInvoiceCreatorState extends State<_MaintenanceInvoiceCreator> {
  String? _selectedReqId;
  final _extraCtrl = TextEditingController(text: '0');
  final _summaryCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.requests.isNotEmpty) {
      _selectedReqId = widget.requests.first.id;
    }
  }

  @override
  void dispose() {
    _extraCtrl.dispose();
    _summaryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.requests.isEmpty) {
      return const Text('لا توجد طلبات صيانة لإصدار فاتورة لها.');
    }
    final reqId = _selectedReqId ?? widget.requests.first.id;
    final req = widget.requests.firstWhere(
      (r) => r.id == reqId,
      orElse: () => widget.requests.first,
    );
    double partsSum = 0;
    for (final p in widget.spareParts.where((x) => x.requestId == reqId)) {
      partsSum += p.totalCost;
    }
    double laborSum = 0;
    for (final w in widget.wages.where((x) => x.requestId == reqId)) {
      laborSum += w.totalCost;
    }
    final extra = double.tryParse(_extraCtrl.text.trim()) ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          value: reqId,
          decoration: const InputDecoration(
            labelText: 'اختر طلب الصيانة للفاتورة',
            border: OutlineInputBorder(),
          ),
          items: widget.requests
              .map((r) => DropdownMenuItem(
                    value: r.id,
                    child: Text('${r.id} — عداد ${r.meterNumber}'),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _selectedReqId = v),
        ),
        const SizedBox(height: 8),
        Text(
          'قطع الغيار: ${partsSum.toStringAsFixed(2)} | الأجور: ${laborSum.toStringAsFixed(2)} | الإجمالي: ${(partsSum + laborSum + extra).toStringAsFixed(2)} ر.س',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _extraCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'رسوم إضافية على الفاتورة',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _summaryCtrl,
          decoration: const InputDecoration(
            labelText: 'ملخص الأعمال المنفذة',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () async {
            await widget.onCreateInvoice(
              MaintenanceInvoiceRecord(
                id: 'INV-MNT-${DateTime.now().microsecondsSinceEpoch}',
                requestId: reqId,
                meterNumber: req.meterNumber,
                workSummary: _summaryCtrl.text.trim().isEmpty
                    ? req.faultReason
                    : _summaryCtrl.text.trim(),
                partsCost: partsSum,
                laborCost: laborSum,
                extraCost: extra,
                createdAt: formatFullTimestamp(DateTime.now()),
              ),
            );
            _summaryCtrl.clear();
          },
          icon: const Icon(Icons.receipt_long),
          label: const Text('إصدار وحفظ فاتورة الصيانة'),
        ),
      ],
    );
  }
}
