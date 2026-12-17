import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:water_system_app/logic/meter_import.dart';

List<int> _sheet(List<List<String>> rows) {
  final excel = Excel.createExcel();
  final sheet = excel['Sheet1'];
  for (final r in rows) {
    sheet.appendRow(r.map((c) => TextCellValue(c)).toList());
  }
  return excel.save()!;
}

void main() {
  test('النموذج يُقرأ: سطر العناوين يُتجاهل والمثال يُقبل', () {
    final res = parseMeterImport(buildImportTemplate(), {});
    expect(res.problems, isEmpty);
    expect(res.ready.length, 1);
    expect(res.ready.first.clientName, 'أحمد محمد');
    expect(res.ready.first.openingBalance, 1700);
    expect(res.ready.first.lastReading, 450);
  });

  test('اكتشاف المشاكل: مكرر، موجود مسبقاً، رقم غير صالح، اسم فارغ', () {
    final bytes = _sheet([
      kImportColumns,
      ['أحمد', '1001', '', 'الأولى', '1', '', '10', '0', ''],
      ['خالد', '1001', '', 'الأولى', '1', '', '10', '0', ''], // مكرر في الملف
      ['سالم', '2000', '', 'الأولى', '2', '', '5', '0', ''], // موجود في التطبيق
      ['ناصر', '12a', '', '', '', '', '0', '0', ''], // رقم غير صالح
      ['', '3000', '', '', '', '', '0', '0', ''], // اسم فارغ
      ['فهد', '١٢٣', '', 'الثانية', '3', '٧٧٧', '٢٠', '٥٠٫٥', ''], // أرقام عربية
      ['', '', '', '', '', '', '', '', ''], // سطر فارغ
    ]);
    final res = parseMeterImport(bytes, {'2000'});
    expect(res.ready.map((r) => r.meterNumber).toList(), ['1001', '123']);
    expect(res.problems.length, 4);
    final fahd = res.ready.last;
    expect(fahd.lastReading, 20);
    expect(fahd.openingBalance, 50.5);
    expect(fahd.phone, '777');
  });
}
