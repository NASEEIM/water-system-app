// النواة المشتركة لمشروع مياه الداودية: النماذج والحسابات والتشفير.
// كود Dart نقي (بدون Flutter) يستخدمه التطبيق والسيرفر معاً،
// حتى تكون الحسابات واحدة بالضبط في الطرفين ولا تضيع هللة.

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

int riyalsToHalalas(num amountInRiyals) {
  return (amountInRiyals * 100).round();
}

String halalasToRiyalsText(int halalas) {
  return (halalas / 100).toStringAsFixed(2);
}

const List<String> kArabicMonthNames = [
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

List<String> monthsForYear(int year) {
  return kArabicMonthNames.map((m) => '$m $year').toList();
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

int? parseYearFromMonthLabel(String label) {
  final parts = label.trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return null;
  return int.tryParse(parts.last);
}

int? monthSortRank(String label) {
  final trimmed = label.trim();
  final parts = trimmed.split(RegExp(r'\s+'));
  if (parts.length < 2) return null;
  final year = int.tryParse(parts.last);
  if (year == null) return null;
  final monthName = parts.sublist(0, parts.length - 1).join(' ');
  final mIdx = kArabicMonthNames.indexOf(monthName);
  if (mIdx < 0) return null;
  return year * 12 + mIdx;
}

List<String> availableMonthsSequence({
  int maxYear = 2026,
  Iterable<String> extraMonths = const [],
  bool includeNextYearAfterDecember = false,
}) {
  int highestYear = maxYear < 2026 ? 2026 : maxYear;
  for (final m in extraMonths) {
    final y = parseYearFromMonthLabel(m);
    if (y != null && y > highestYear) {
      highestYear = y;
    }
  }
  if (includeNextYearAfterDecember) {
    highestYear += 1;
  }

  final List<String> list = [];
  for (int y = 2026; y <= highestYear; y++) {
    list.addAll(monthsForYear(y));
  }
  return list;
}

const List<String> kArabicWeekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

/// «9:00 م» أو «5:01 ص» (بدون صفر قدام الساعة)
String formatClock12(DateTime dt) {
  final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$h:$mm ${dt.hour < 12 ? 'ص' : 'م'}';
}

/// «السبت 12-12-2026 الساعة 9:00 م»: نفس الطريقة اللي يفهمها الكل
String formatFullTimestamp(DateTime dt) {
  final dayName = kArabicWeekdays[(dt.weekday - 1).clamp(0, 6)];
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$dayName $d-$m-$y الساعة ${formatClock12(dt)}';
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

/// قواعد كلمة مرور العميل: 6 أحرف أو أرقام على الأقل، وما تكون سهلة
/// (أرقام متكررة أو متسلسلة، أو رقم العداد، أو رقم الجوال). null = مقبولة.
String? clientPasswordProblem(String p, {String meterNumber = '', String phone = ''}) {
  final v = p.trim();
  if (v.length < 6) return 'كلمة المرور 6 أحرف أو أرقام على الأقل.';
  if (DawadiyaStore.knownDefaultPasswords.contains(v)) {
    return 'كلمة المرور هذي سهلة ومعروفة، اختر غيرها.';
  }
  if (RegExp(r'^(.)\1+$').hasMatch(v)) return 'لا تكرر نفس الرقم، اختر كلمة أصعب.';
  const seq = '01234567890';
  const rev = '09876543210';
  if (seq.contains(v) || rev.contains(v)) return 'الأرقام المتسلسلة سهلة التخمين، اختر غيرها.';
  String digits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');
  if (meterNumber.trim().isNotEmpty && v == meterNumber.trim()) {
    return 'لا تستخدم رقم العداد ككلمة مرور.';
  }
  final ph = digits(phone);
  if (ph.length >= 6 && (v == ph || ph.endsWith(v))) {
    return 'لا تستخدم رقم جوالك ككلمة مرور.';
  }
  return null;
}

/// كلمة مرور المالك والمسؤول والموظف: 8 على الأقل مع حروف وأرقام
String? staffPasswordProblem(String p) {
  if (!isStrongPassword(p.trim())) {
    return 'كلمة المرور ضعيفة: 8 أحرف على الأقل مع حروف وأرقام.';
  }
  if (DawadiyaStore.knownDefaultPasswords.contains(p.trim())) {
    return 'كلمة المرور هذي سهلة ومعروفة، اختر غيرها.';
  }
  return null;
}

/// رمز الاستعادة: 6 أرقام بالضبط، ومو سهل
String? recoveryCodeProblem(String c) {
  final v = c.trim();
  if (!RegExp(r'^[0-9]{6}$').hasMatch(v)) return 'رمز الاستعادة 6 أرقام.';
  if (RegExp(r'^(.)\1+$').hasMatch(v) || '01234567890'.contains(v) || '09876543210'.contains(v)) {
    return 'رمز الاستعادة سهل، اختر أرقام ثانية.';
  }
  return null;
}

bool isStrongPassword(String password) {
  if (password.length < 8) return false;
  final hasLetter = RegExp(r'[a-zA-Z\u0600-\u06FF]').hasMatch(password);
  final hasDigit = RegExp(r'[0-9]').hasMatch(password);
  return hasLetter && hasDigit;
}

class PasswordSecurityUtil {
  // V1: تشفير قديم (يُقبل للتحقق فقط ثم يُرقّى تلقائياً)
  static const String _hashPrefix = 'DAWADIYA_PBKDF2_V1\$';
  // V2: PBKDF2-HMAC-SHA256 حقيقي بملح عشوائي وعدد تكرارات كبير (بطيء عمداً ضد التخمين)
  static const String _v2Prefix = 'DAWADIYA_PBKDF2_V2\$';
  // 10000 تكرار: حماية جيدة وسريعة على الجوال (60000 كانت تجمّد الواجهة)
  static const int _v2Iterations = 10000;
  // تشفيرات جاهزة لكلمات المرور الافتراضية (لا نحسبها عند كل تشغيل)
  static const String default1234 =
      r'DAWADIYA_PBKDF2_V2$10000$3Gr/8S5yw0qKA0eT6zy7iQ==$NuN7sj0RLhu2xrjPYcIT6XJIMjdRYAz3dzmrB++4vwE=';
  static const String default2026 =
      r'DAWADIYA_PBKDF2_V2$10000$llqy2Zs6ne/2xFObLoBCmQ==$KFoeXQ0quB/Ems+HrKY75KqeZ6WIXr6k0K1q8Q0C1HE=';
  static const String default1111 =
      r'DAWADIYA_PBKDF2_V2$10000$O3gi+Qk5ej16Y0UGypcDRQ==$q5ErULWZNZKvyTy+7TBvBZsdptLlTvt6n3ZC8Q/eFj0=';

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

  static List<int> _pbkdf2(List<int> password, List<int> salt, int iterations) {
    final hmac = Hmac(sha256, password);
    final block = <int>[...salt, 0, 0, 0, 1];
    var u = hmac.convert(block).bytes;
    final out = List<int>.from(u);
    for (int i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (int j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return out;
  }

  /// مقارنة بزمن ثابت (ضد تخمين الأسرار بقياس الوقت)
  static bool constantTimeEquals(String a, String b) => _constantTimeEquals(a, b);

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    int r = 0;
    for (int i = 0; i < a.length; i++) {
      r |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return r == 0;
  }

  static bool isHashed(String stored) =>
      stored.startsWith(_v2Prefix) || stored.startsWith(_hashPrefix);

  /// كلمة محفوظة كنص أو بالتشفير القديم: تُرقّى عند أول دخول ناجح
  static bool needsUpgrade(String stored) =>
      !stored.startsWith('$_v2Prefix$_v2Iterations\$');

  static String hashPassword(String plainPassword) {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final dk = _pbkdf2(utf8.encode(plainPassword), salt, _v2Iterations);
    return '$_v2Prefix$_v2Iterations\$${base64Encode(salt)}\$${base64Encode(dk)}';
  }

  static bool verifyPassword(String plainPassword, String stored) {
    if (stored.isEmpty) return false;
    if (stored.startsWith(_v2Prefix)) {
      final parts = stored.substring(_v2Prefix.length).split('\$');
      if (parts.length != 3) return false;
      final iters = int.tryParse(parts[0]) ?? 0;
      if (iters <= 0) return false;
      final dk = _pbkdf2(utf8.encode(plainPassword), base64Decode(parts[1]), iters);
      return _constantTimeEquals(base64Encode(dk), parts[2]);
    }
    if (!stored.startsWith(_hashPrefix)) {
      return _constantTimeEquals(plainPassword, stored);
    }
    final rest = stored.substring(_hashPrefix.length);
    final idx = rest.indexOf('\$');
    if (idx <= 0) return false;
    final salt = rest.substring(0, idx);
    final expectedDigest = rest.substring(idx + 1);
    final actualDigest = _stretchDigest(plainPassword, salt, 600);
    return _constantTimeEquals(actualDigest, expectedDigest);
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
  final String receiptImagePath;
  final String timestamp;
  String status;
  String reviewNote;

  DepositReceiptSubmission({
    required this.id,
    required this.clientId,
    required this.clientName,
    required this.meterNumber,
    required this.phone,
    required this.channel,
    required this.amount,
    required this.receiptLabel,
    this.receiptImagePath = '',
    required this.timestamp,
    this.status = 'قيد المراجعة',
    this.reviewNote = '',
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
        'receiptImagePath': receiptImagePath,
        'timestamp': timestamp,
        'status': status,
        'reviewNote': reviewNote,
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
        receiptImagePath: (json['receiptImagePath'] ?? '').toString(),
        timestamp: (json['timestamp'] ?? formatFullTimestamp(DateTime.now()))
            .toString(),
        status: (json['status'] ?? 'قيد المراجعة').toString(),
        reviewNote: (json['reviewNote'] ?? '').toString(),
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

class StaffAccount {
  String name;
  String employeeNumber;
  String username;
  String password;
  String phone;
  bool isActive;
  bool canManageMeters;
  bool canRecordPayments;
  bool canViewArchive;
  // false = كلمة مؤقتة من المالك/المسؤول، ولازم يغيّرها أول دخول
  bool passwordChanged;
  // الإقالة: فاضي = على رأس العمل
  String dismissedAt;
  String dismissedBy;
  bool get isDismissed => dismissedAt.isNotEmpty;

  StaffAccount({
    required this.name,
    required this.employeeNumber,
    required this.username,
    required this.password,
    this.phone = '',
    this.isActive = true,
    this.canManageMeters = false,
    this.canRecordPayments = true,
    this.canViewArchive = true,
    this.passwordChanged = false,
    this.dismissedAt = '',
    this.dismissedBy = '',
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'employeeNumber': employeeNumber,
        'username': username,
        'password': password,
        'phone': phone,
        'isActive': isActive,
        'canManageMeters': canManageMeters,
        'canRecordPayments': canRecordPayments,
        'canViewArchive': canViewArchive,
        'passwordChanged': passwordChanged,
        'dismissedAt': dismissedAt,
        'dismissedBy': dismissedBy,
      };

  factory StaffAccount.fromJson(Map<String, dynamic> json) {
    return StaffAccount(
      name: (json['name'] ?? json['username'] ?? '').toString(),
      employeeNumber: (json['employeeNumber'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      password: (json['password'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      isActive: json['isActive'] is bool ? json['isActive'] as bool : true,
      canManageMeters:
          json['canManageMeters'] is bool ? json['canManageMeters'] as bool : false,
      canRecordPayments: json['canRecordPayments'] is bool
          ? json['canRecordPayments'] as bool
          : true,
      canViewArchive:
          json['canViewArchive'] is bool ? json['canViewArchive'] as bool : true,
      passwordChanged: json['passwordChanged'] == true,
      dismissedAt: (json['dismissedAt'] ?? '').toString(),
      dismissedBy: (json['dismissedBy'] ?? '').toString(),
    );
  }
}

/// حساب مسؤول تحت المالك (المالك هو حساب adminUsername/adminPassword الأساسي)
class AdminAccount {
  final String id;
  String name;
  String username;
  String password; // مشفّرة
  String phone;
  String email;
  bool isActive;
  // false = كلمة مؤقتة من المالك، ولازم يغيّرها أول دخول
  bool passwordChanged;
  // الإقالة: فاضي = على رأس العمل
  String dismissedAt;
  String dismissedBy;
  bool get isDismissed => dismissedAt.isNotEmpty;
  // رمز التحقق (PIN) مشفّر: إجباري للمسؤول، يطلبه السيرفر مع كلمة المرور
  String pin;

  AdminAccount({
    required this.id,
    required this.name,
    required this.username,
    required this.password,
    this.phone = '',
    this.email = '',
    this.isActive = true,
    this.passwordChanged = false,
    this.dismissedAt = '',
    this.dismissedBy = '',
    this.pin = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'username': username,
        'password': password,
        'phone': phone,
        'email': email,
        'isActive': isActive,
        'passwordChanged': passwordChanged,
        'dismissedAt': dismissedAt,
        'dismissedBy': dismissedBy,
        if (pin.isNotEmpty) 'pin': pin,
      };

  factory AdminAccount.fromJson(Map<String, dynamic> j) => AdminAccount(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        username: (j['username'] ?? '').toString(),
        password: (j['password'] ?? '').toString(),
        phone: (j['phone'] ?? '').toString(),
        email: (j['email'] ?? '').toString(),
        isActive: j['isActive'] != false,
        passwordChanged: j['passwordChanged'] == true,
        dismissedAt: (j['dismissedAt'] ?? '').toString(),
        dismissedBy: (j['dismissedBy'] ?? '').toString(),
        pin: (j['pin'] ?? '').toString(),
      );
}

class AdminLoginSession {
  final String sessionId;
  final String deviceLabel;
  final String loginTime;
  String lastActivity;
  bool isActive;
  // صاحب الجلسة (اسم المستخدم) — المالك أو أحد المسؤولين
  String account;
  // موعد انتهاء الجلسة القديمة بعد دخول جلسة أحدث لنفس الحساب (24 ساعة)
  String endsAt;

  AdminLoginSession({
    required this.sessionId,
    required this.deviceLabel,
    required this.loginTime,
    required this.lastActivity,
    this.isActive = true,
    this.account = '',
    this.endsAt = '',
  });

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'deviceLabel': deviceLabel,
        'loginTime': loginTime,
        'lastActivity': lastActivity,
        'isActive': isActive,
        'account': account,
        'endsAt': endsAt,
      };

  factory AdminLoginSession.fromJson(Map<String, dynamic> json) =>
      AdminLoginSession(
        sessionId: (json['sessionId'] ?? '').toString(),
        deviceLabel: (json['deviceLabel'] ?? 'جهاز المسؤول').toString(),
        loginTime: (json['loginTime'] ?? '').toString(),
        lastActivity: (json['lastActivity'] ?? '').toString(),
        isActive: json['isActive'] is bool ? json['isActive'] as bool : true,
        account: (json['account'] ?? '').toString(),
        endsAt: (json['endsAt'] ?? '').toString(),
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

class MaintenanceExpense {
  final String id;
  String itemName;
  String notes;
  String performedBy;
  double amount;
  String monthKey;
  final String createdAt;
  List<String> replacedPartsImages;
  List<String> maintenanceInvoiceImages;

  MaintenanceExpense({
    required this.id,
    required this.itemName,
    required this.amount,
    required this.monthKey,
    required this.createdAt,
    this.notes = '',
    this.performedBy = '',
    List<String>? replacedPartsImages,
    List<String>? maintenanceInvoiceImages,
  })  : replacedPartsImages =
            replacedPartsImages != null ? List<String>.from(replacedPartsImages) : [],
        maintenanceInvoiceImages = maintenanceInvoiceImages != null
            ? List<String>.from(maintenanceInvoiceImages)
            : [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'itemName': itemName,
        'notes': notes,
        'performedBy': performedBy,
        'amount': amount,
        'monthKey': monthKey,
        'createdAt': createdAt,
        'replacedPartsImages': replacedPartsImages,
        'maintenanceInvoiceImages': maintenanceInvoiceImages,
      };

  factory MaintenanceExpense.fromJson(Map<String, dynamic> json) {
    List<String> parseImageList(dynamic raw) {
      if (raw is! List) return [];
      return raw
          .map((e) => (e ?? '').toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }

    return MaintenanceExpense(
      id: (json['id'] ?? '').toString(),
      itemName: (json['itemName'] ?? '').toString(),
      notes: (json['notes'] ?? '').toString(),
      performedBy: (json['performedBy'] ?? '').toString(),
      amount: (json['amount'] is num)
          ? (json['amount'] as num).toDouble()
          : (double.tryParse((json['amount'] ?? '0').toString()) ?? 0),
      monthKey: (json['monthKey'] ?? '').toString(),
      createdAt: (json['createdAt'] ?? '').toString(),
      replacedPartsImages: parseImageList(json['replacedPartsImages']),
      maintenanceInvoiceImages: parseImageList(json['maintenanceInvoiceImages']),
    );
  }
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
    return null;
  }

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

  void addNotification(String title, String body) {
    notifications.insert(0, {
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'title': title,
      'body': body,
      'date': formatFullTimestamp(DateTime.now()),
      'read': false,
    });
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

  String collectorPhoneFor(String month) =>
      monthCollectors.containsKey(month)
          ? (monthCollectors[month]!['phone'] ?? '').trim()
          : collectorPhone;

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

  /// المستحقات المفتوحة: آخر شهر أولاً ثم الأقدم، والرصيد السابق في النهاية.
  List<Map<String, dynamic>> dueItems() {
    final items = <Map<String, dynamic>>[];
    final months = sortMonthsChronologically(
            {...billedMonths, ...customMonthAmounts.keys}.toList())
        .reversed;
    for (final m in months) {
      final rem = remainingForMonth(m);
      if (rem > 0) items.add({'key': m, 'label': m, 'remaining': rem});
    }
    if (openingRemaining > 0) {
      items.add({
        'key': kOpeningKey,
        'label': kOpeningLabel,
        'remaining': openingRemaining,
      });
    }
    return items;
  }

  double remainingFor(String key) =>
      key == kOpeningKey ? openingRemaining : remainingForMonth(key);

  /// تسجيل دفعة حسب قاعدة المشروع:
  /// تُسدَّد [preferKey] أولاً (عادة آخر شهر)، ثم الأشهر الأحدث فالأقدم، ثم
  /// الرصيد السابق. الزائد بعد سداد كل المستحقات يذهب للمحفظة.
  /// [fromWallet]: الدفع من رصيد المحفظة (لا يتجاوز الرصيد ولا المستحقات).
  /// يرجع قائمة بما سُدِّد من كل بند.
  List<Map<String, dynamic>> applyPayment(
    double amount, {
    String? preferKey,
    required String method,
    required String by,
    bool fromWallet = false,
  }) {
    int left = riyalsToHalalas(amount);
    if (left <= 0) throw StateError('المبلغ يجب أن يكون أكبر من صفر.');
    if (fromWallet && left > riyalsToHalalas(walletBalance)) {
      throw StateError('المبلغ يتجاوز رصيد المحفظة.');
    }
    final date = formatFullTimestamp(DateTime.now());
    final order = <String>[];
    if (preferKey != null && remainingFor(preferKey) > 0) order.add(preferKey);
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
      ..recoveryCode = (json['recoveryCode'] ?? '').toString();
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

// نصوص رأس الفاتورة — ستُنقل لاحقاً إلى إعدادات المسؤول لتعديلها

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
