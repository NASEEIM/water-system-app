// الحسابات والجلسات والمصروفات
part of '../dawadiya_core.dart';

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
      // عدد تكرارات خيالي في بصمة مزوّرة يوقّف السيرفر: نرفضه
      if (iters <= 0 || iters > 200000) return false;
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
  // تحويل لسداد فاتورة شهر معيّن: لما ينعتمد يتسدد الشهر مباشرة
  final String forMonth;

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
    this.forMonth = '',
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
        if (forMonth.isNotEmpty) 'forMonth': forMonth,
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
        forMonth: (json['forMonth'] ?? '').toString(),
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
  // رمز التحقق (اختياري، بصمة)
  String pin = '';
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
        'pin': pin,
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
    )..pin = (json['pin'] ?? '').toString();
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
  // تاريخ إضافة المسؤول (UTC): سجل الرقابة يظهر له من هذا التاريخ وبعده
  String createdAt;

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
    this.createdAt = '',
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
        if (createdAt.isNotEmpty) 'createdAt': createdAt,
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
        createdAt: (j['createdAt'] ?? '').toString(),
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
