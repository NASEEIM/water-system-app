// استيراد العدادات من ملف Excel — التحليل والتحقق (بدون واجهة) ليسهل اختباره.

import 'package:excel/excel.dart';

/// أعمدة نموذج Excel بالترتيب
const List<String> kImportColumns = [
  'اسم العميل',
  'رقم العداد',
  'رقم الحساب',
  'المنطقة',
  'المربع',
  'الجوال',
  'آخر قراءة',
  'الرصيد السابق',
  'كلمة المرور (اختياري)',
];

class ImportedMeterRow {
  final int rowNumber; // رقم السطر في الملف (للمراجعة)
  final String clientName;
  final String meterNumber;
  final String accountNumber;
  final String zone;
  final String square;
  final String phone;
  final double lastReading;
  final double openingBalance;
  final String password;

  const ImportedMeterRow({
    required this.rowNumber,
    required this.clientName,
    required this.meterNumber,
    required this.accountNumber,
    required this.zone,
    required this.square,
    required this.phone,
    required this.lastReading,
    required this.openingBalance,
    required this.password,
  });
}

class ImportResult {
  final List<ImportedMeterRow> ready;
  final List<String> problems; // "سطر 5: رقم العداد مكرر"
  const ImportResult(this.ready, this.problems);
}

/// يبني ملف النموذج (عناوين + مثال)
List<int> buildImportTemplate() {
  final excel = Excel.createExcel();
  final sheet = excel['Sheet1'];
  sheet.appendRow(kImportColumns.map((c) => TextCellValue(c)).toList());
  sheet.appendRow([
    TextCellValue('أحمد محمد'),
    TextCellValue('1001'),
    TextCellValue('1001'),
    TextCellValue('الأولى'),
    TextCellValue('1'),
    TextCellValue('777000000'),
    TextCellValue('450'),
    TextCellValue('1700'),
    TextCellValue(''),
  ]);
  return excel.save() ?? <int>[];
}

String _cell(List<Data?> row, int i) {
  if (i >= row.length) return '';
  final v = row[i]?.value;
  if (v == null) return '';
  var t = v.toString().trim();
  // الأرقام الصحيحة قد تُقرأ كـ 1001.0
  if (RegExp(r'^\d+\.0+$').hasMatch(t)) t = t.split('.').first;
  return t;
}

double? _num(String t) {
  if (t.isEmpty) return 0;
  return double.tryParse(t.replaceAll(',', '.').replaceAll('٫', '.'));
}

String _digits(String t) {
  // تحويل الأرقام العربية الهندية إلى أرقام إنجليزية
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in t.split('')) {
    final i = ar.indexOf(ch);
    b.write(i >= 0 ? '$i' : ch);
  }
  return b.toString();
}

/// يحلل الملف ويتحقق من كل سطر. [existingMeterNumbers]: أرقام موجودة مسبقاً.
ImportResult parseMeterImport(List<int> bytes, Set<String> existingMeterNumbers) {
  final excel = Excel.decodeBytes(bytes);
  if (excel.tables.isEmpty) {
    return const ImportResult([], ['الملف فارغ.']);
  }
  final sheet = excel.tables[excel.tables.keys.first]!;
  final ready = <ImportedMeterRow>[];
  final problems = <String>[];
  final seen = <String>{};
  for (int r = 0; r < sheet.rows.length; r++) {
    final row = sheet.rows[r];
    final name = _cell(row, 0);
    final meter = _digits(_cell(row, 1));
    // تجاهل سطر العناوين والأسطر الفارغة
    if (r == 0 && name == kImportColumns.first) continue;
    if (name.isEmpty && meter.isEmpty) continue;
    final line = r + 1;
    if (name.isEmpty) {
      problems.add('سطر $line: اسم العميل فارغ');
      continue;
    }
    if (!RegExp(r'^\d+$').hasMatch(meter)) {
      problems.add('سطر $line: رقم العداد يجب أن يكون أرقاماً ($name)');
      continue;
    }
    if (existingMeterNumbers.contains(meter)) {
      problems.add('سطر $line: رقم العداد $meter موجود مسبقاً في التطبيق');
      continue;
    }
    if (!seen.add(meter)) {
      problems.add('سطر $line: رقم العداد $meter مكرر في الملف');
      continue;
    }
    final reading = _num(_digits(_cell(row, 6)));
    final balance = _num(_digits(_cell(row, 7)));
    if (reading == null || reading < 0) {
      problems.add('سطر $line: آخر قراءة غير صحيحة ($name)');
      continue;
    }
    if (balance == null || balance < 0) {
      problems.add('سطر $line: الرصيد السابق غير صحيح ($name)');
      continue;
    }
    final account = _digits(_cell(row, 2));
    ready.add(ImportedMeterRow(
      rowNumber: line,
      clientName: name,
      meterNumber: meter,
      accountNumber: RegExp(r'^\d*$').hasMatch(account) ? account : '',
      zone: _cell(row, 3),
      square: _cell(row, 4),
      phone: _digits(_cell(row, 5)).replaceAll(RegExp(r'[^\d]'), ''),
      lastReading: reading,
      openingBalance: double.parse(balance.toStringAsFixed(2)),
      password: _cell(row, 8),
    ));
  }
  return ImportResult(ready, problems);
}
