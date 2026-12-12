// تنسيق الأرقام والتواريخ وكلمات المرور
part of '../dawadiya_core.dart';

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

/// التحية بتوقيت اليمن/السعودية (UTC+3): صباح من 4 الفجر إلى 11:59 الظهر.
String utcGreeting([DateTime? now]) {
  final h = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 3)).hour;
  return (h >= 4 && h < 12) ? 'صباح الخير' : 'مساء الخير';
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

/// قواعد كلمة مرور العميل: 4 أحرف أو أرقام على الأقل، وما تكون سهلة
/// (أرقام متكررة أو متسلسلة، أو رقم العداد، أو رقم الجوال). null = مقبولة.
String? clientPasswordProblem(String p, {String meterNumber = '', String phone = ''}) {
  final v = p.trim();
  if (v.length < 4) return 'كلمة المرور 4 أرقام أو أحرف على الأقل.';
  if (DawadiyaStore.knownDefaultPasswords.contains(v)) {
    return 'كلمة المرور هذي سهلة ومعروفة، اختر غيرها.';
  }
  if (RegExp(r'^(.)\1+$').hasMatch(v)) return 'لا تكرر نفس الرقم، اختر كلمة أصعب.';
  const seq = '01234567890';
  const rev = '09876543210';
  if (seq.contains(v) || rev.contains(v)) return 'الأرقام المتسلسلة سهلة التخمين، اختر غيرها.';
  String digits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');
  final mn = meterNumber.trim();
  if (mn.isNotEmpty && (v == mn || (v.length >= 4 && mn.endsWith(v)))) {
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

/// كلمة المرور المؤقتة الافتراضية للعميل الجديد (يغيّرها إجبارياً أول دخول)
const String kDefaultClientTempPassword = '1111';

/// توحيد الاسم العربي للمقارنة في دخول العميل: الحروف المتشابهة بس
/// (ى/ي، ة/ه، أ/إ/آ/ا، التشكيل والتطويل والمسافات). أي حرف ثاني يبقى مختلف.
String normalizeArabicName(String s) {
  var t = s.trim();
  t = t.replaceAll(RegExp('[\u064B-\u0652\u0670\u0640]'), '');
  t = t.replaceAll(RegExp('[أإآٱ]'), 'ا');
  t = t.replaceAll('ى', 'ي');
  t = t.replaceAll('ة', 'ه');
  t = t.replaceAll('ؤ', 'و').replaceAll('ئ', 'ي');
  t = t.replaceAll(RegExp(r'\s+'), ' ');
  return t.toLowerCase();
}
