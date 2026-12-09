// رموز الدخول (JWT بتوقيع HS256) بدون مكتبات خارجية.

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

class TokenClaims {
  final String sessionId;
  final String username; // للعميل: رقم العداد
  final String role; // owner | admin | staff | client
  final String displayName;
  final String? meterId; // للعميل
  final DateTime expiresAt;

  const TokenClaims({
    required this.sessionId,
    required this.username,
    required this.role,
    required this.displayName,
    this.meterId,
    required this.expiresAt,
  });

  bool get isOwner => role == 'owner';
  bool get isAdmin => role == 'admin' || role == 'owner';
  bool get isStaff => role == 'staff';
  bool get isClient => role == 'client';

  /// الاسم الظاهر في السجل
  String get actorLabel {
    switch (role) {
      case 'owner':
        return 'المالك';
      case 'admin':
        return 'المسؤول: $displayName';
      case 'staff':
        return 'موظف: $displayName';
      default:
        return 'عميل: $displayName';
    }
  }

  Map<String, dynamic> toJson() => {
        'sid': sessionId,
        'sub': username,
        'role': role,
        'name': displayName,
        if (meterId != null) 'meter': meterId,
        'exp': expiresAt.millisecondsSinceEpoch ~/ 1000,
      };

  static TokenClaims fromJson(Map<String, dynamic> j) => TokenClaims(
        sessionId: j['sid'] as String,
        username: j['sub'] as String,
        role: j['role'] as String,
        displayName: (j['name'] ?? '') as String,
        meterId: j['meter'] as String?,
        expiresAt: DateTime.fromMillisecondsSinceEpoch((j['exp'] as int) * 1000,
            isUtc: true),
      );
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _unb64(String s) {
  final pad = (4 - s.length % 4) % 4;
  return base64Url.decode(s + '=' * pad);
}

class TokenSigner {
  final List<int> _key;
  TokenSigner(String secret) : _key = utf8.encode(secret);

  static String randomSecret() {
    final r = Random.secure();
    return _b64(List<int>.generate(48, (_) => r.nextInt(256)));
  }

  String sign(TokenClaims c) {
    final header = _b64(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})));
    final body = _b64(utf8.encode(jsonEncode(c.toJson())));
    final sig = _b64(Hmac(sha256, _key).convert(utf8.encode('$header.$body')).bytes);
    return '$header.$body.$sig';
  }

  /// يرجع البيانات إذا كان الرمز صحيحاً وغير منتهي، وإلا null
  TokenClaims? verify(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    final expected =
        _b64(Hmac(sha256, _key).convert(utf8.encode('${parts[0]}.${parts[1]}')).bytes);
    if (!_constantEq(expected, parts[2])) return null;
    try {
      final claims = TokenClaims.fromJson(
          jsonDecode(utf8.decode(_unb64(parts[1]))) as Map<String, dynamic>);
      if (DateTime.now().toUtc().isAfter(claims.expiresAt)) return null;
      return claims;
    } catch (_) {
      return null;
    }
  }

  static bool _constantEq(String a, String b) {
    if (a.length != b.length) return false;
    var r = 0;
    for (var i = 0; i < a.length; i++) {
      r |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return r == 0;
  }
}

String newId(String prefix) {
  final r = Random.secure();
  final bytes = List<int>.generate(12, (_) => r.nextInt(256));
  return '$prefix${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
}
