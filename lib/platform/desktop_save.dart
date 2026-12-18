import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// الكمبيوتر: «حفظ باسم» بدل المشاركة. المستخدم يختار المجلد ويسمّي الملف.
/// يرجّع المسار اللي انحفظ فيه، أو null لو ألغى.
Future<String?> saveFileWithDialog(Uint8List bytes, String fileName, {String title = 'حفظ الملف'}) async {
  final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';
  final path = await FilePicker.platform.saveFile(
    dialogTitle: title,
    fileName: fileName,
    type: ext.isEmpty ? FileType.any : FileType.custom,
    allowedExtensions: ext.isEmpty ? null : [ext],
  );
  if (path == null || path.isEmpty) return null;
  final out = ext.isNotEmpty && !path.toLowerCase().endsWith('.$ext') ? '$path.$ext' : path;
  await File(out).writeAsBytes(bytes, flush: true);
  return out;
}
