import 'dart:convert';
import 'dart:math';

enum AuthChallengeChannel {
  email,
  sms,
  totpApp,
}

class PasswordHashRecord {
  final String algorithm; // مثال: argon2id, scrypt, pbkdf2-hmac-sha256
  final String saltBase64;
  final String hashBase64;
  final int iterationsOrCost;
  final bool requiresReset; // لإجبار الحسابات القديمة على الترقية/التغيير عند الحاجة

  const PasswordHashRecord({
    required this.algorithm,
    required this.saltBase64,
    required this.hashBase64,
    required this.iterationsOrCost,
    this.requiresReset = false,
  });

  Map<String, dynamic> toJson() => {
        'algorithm': algorithm,
        'saltBase64': saltBase64,
        'hashBase64': hashBase64,
        'iterationsOrCost': iterationsOrCost,
        'requiresReset': requiresReset,
      };

  factory PasswordHashRecord.fromJson(Map<String, dynamic> json) {
    return PasswordHashRecord(
      algorithm: json['algorithm'] as String? ?? 'pbkdf2-hmac-sha256',
      saltBase64: json['saltBase64'] as String? ?? '',
      hashBase64: json['hashBase64'] as String? ?? '',
      iterationsOrCost: (json['iterationsOrCost'] as num?)?.toInt() ?? 100000,
      requiresReset: json['requiresReset'] as bool? ?? false,
    );
  }
}

class OtpChallengeSession {
  final String challengeId;
  final String userId;
  final AuthChallengeChannel channel;
  final String codeHash;
  final DateTime expiresAt;
  final int maxAttempts;
  int failedAttempts;
  bool isConsumed;

  OtpChallengeSession({
    required this.challengeId,
    required this.userId,
    required this.channel,
    required this.codeHash,
    required this.expiresAt,
    this.maxAttempts = 5,
    this.failedAttempts = 0,
    this.isConsumed = false,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class LoginLockoutState {
  final String accountKey;
  int failedAttempts;
  DateTime? lockedUntil;

  LoginLockoutState({
    required this.accountKey,
    this.failedAttempts = 0,
    this.lockedUntil,
  });

  bool isLocked(DateTime now) {
    if (lockedUntil == null) return false;
    if (now.isAfter(lockedUntil!)) {
      return false;
    }
    return true;
  }
}

class AuthSecurityService {
  final Random _secureRandom = Random.secure();
  final Map<String, OtpChallengeSession> _challenges = {};
  final Map<String, LoginLockoutState> _lockouts = {};

  /// رفض قبول كلمات مرور نصية صريحة أو رموز PIN افتراضية ضعيفة
  void assertNoPlaintextPasswordOrDefaultPin(
    String? candidateSecret, {
    Set<String> forbiddenDefaults = const {'2026', '0000', '1234', 'admin'},
  }) {
    if (candidateSecret == null || candidateSecret.trim().isEmpty) return;
    final trimmed = candidateSecret.trim();
    if (forbiddenDefaults.contains(trimmed)) {
      throw StateError('يُمنع استخدام رمز PIN أو كلمة مرور افتراضية شائعة.');
    }
  }

  /// توليد ملح عشوائي مستقل لكل حساب (16 بايت بترميز Base64)
  String generateIndependentSalt({int byteLength = 16}) {
    final bytes = List<int>.generate(
      byteLength,
      (_) => _secureRandom.nextInt(256),
    );
    return base64Encode(bytes);
  }

  /// تجزئة داخلية للرموز المؤقتة (OTP) فقط باستخدام ملح عشوائي
  /// ملاحظة أمنية: التشفير الحقيقي لكلمات المرور (Argon2id / scrypt / PBKDF2-HMAC-SHA256)
  /// يجب أن يتم على الخادم (Backend) ولا تُوضع مفاتيح سرية داخل التطبيق.
  String _hashOtpWithSalt(String otpCode, String salt) {
    final payload = utf8.encode('$salt:$otpCode');
    int h1 = 0x811c9dc5;
    int h2 = 0x01000193;
    for (final b in payload) {
      h1 ^= b;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 = ((h2 << 5) + h2) ^ b;
      h2 &= 0xffffffff;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  /// إنشاء جلسة OTP مؤقتة (بصلاحية قصيرة وعدد محاولات محدود ومنع إعادة الاستخدام)
  OtpChallengeSession issueOtpChallenge({
    required String userId,
    required AuthChallengeChannel channel,
    Duration ttl = const Duration(minutes: 5),
    int maxAttempts = 5,
    String? injectedCodeForTesting,
  }) {
    final otpCode = injectedCodeForTesting ??
        (_secureRandom.nextInt(900000) + 100000).toString();
    final salt = generateIndependentSalt(byteLength: 12);
    final challengeId = 'OTP_${DateTime.now().microsecondsSinceEpoch}_$userId';
    final now = DateTime.now();

    final session = OtpChallengeSession(
      challengeId: challengeId,
      userId: userId,
      channel: channel,
      codeHash: _hashOtpWithSalt(otpCode, salt),
      expiresAt: now.add(ttl),
      maxAttempts: maxAttempts,
    );

    _challenges[challengeId] = session;
    return session;
  }

  /// التحقق من رمز OTP مع منع إعادة الاستخدام أو تجاوز مدة الصلاحية أو المحاولات
  bool verifyOtpChallenge({
    required String challengeId,
    required String submittedCode,
    required String saltUsedForSession,
  }) {
    final session = _challenges[challengeId];
    if (session == null) {
      throw StateError('جلسة رمز التحقق غير موجودة.');
    }
    if (session.isConsumed) {
      throw StateError('تم استخدام رمز التحقق مسبقاً.');
    }
    if (session.isExpired) {
      session.isConsumed = true;
      throw StateError('انتهت صلاحية رمز التحقق.');
    }
    if (session.failedAttempts >= session.maxAttempts) {
      session.isConsumed = true;
      throw StateError('تم تجاوز الحد الأقصى لمحاولات رمز التحقق.');
    }

    final expectedHash = _hashOtpWithSalt(submittedCode.trim(), saltUsedForSession);
    if (expectedHash != session.codeHash) {
      session.failedAttempts += 1;
      if (session.failedAttempts >= session.maxAttempts) {
        session.isConsumed = true;
      }
      return false;
    }

    session.isConsumed = true;
    return true;
  }

  /// تسجيل محاولة دخول فاشلة وتطبيق قفل تدريجي للحساب
  LoginLockoutState recordFailedLogin(String accountKey, {DateTime? now}) {
    final currentTime = now ?? DateTime.now();
    final state = _lockouts.putIfAbsent(
      accountKey.trim().toLowerCase(),
      () => LoginLockoutState(accountKey: accountKey.trim().toLowerCase()),
    );

    if (state.lockedUntil != null && currentTime.isAfter(state.lockedUntil!)) {
      state.lockedUntil = null;
    }

    state.failedAttempts += 1;

    if (state.failedAttempts >= 8) {
      state.lockedUntil = currentTime.add(const Duration(minutes: 30));
    } else if (state.failedAttempts >= 5) {
      state.lockedUntil = currentTime.add(const Duration(minutes: 10));
    } else if (state.failedAttempts >= 3) {
      state.lockedUntil = currentTime.add(const Duration(minutes: 2));
    }

    return state;
  }

  /// التحقق مما إذا كان الحساب مقفلاً حالياً
  bool isAccountLocked(String accountKey, {DateTime? now}) {
    final currentTime = now ?? DateTime.now();
    final state = _lockouts[accountKey.trim().toLowerCase()];
    if (state == null) return false;
    return state.isLocked(currentTime);
  }

  /// تصفير عداد المحاولات الفاشلة بعد نجاح التحقق
  void clearFailedAttempts(String accountKey) {
    _lockouts.remove(accountKey.trim().toLowerCase());
  }
}
