// الأرقام بالحروف
part of '../dawadiya_core.dart';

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
