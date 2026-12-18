// تصدير الفاتورة الرسمية كصورة (PNG) أو ملف PDF ومشاركتها/حفظها.
//
// الفكرة: نلتقط الفاتورة المعروضة على الشاشة كما هي (نفس الشكل والخط العربي)
// بدقة عالية، ثم:
//   * صورة: نحفظها PNG.
//   * PDF: نضع نفس الصورة داخل صفحة A4، فيطابق الملف الفاتورة تماماً
//     دون الحاجة لخطوط عربية داخل ملف الـ PDF.

import '../platform/desktop_save.dart';
import '../platform/platform_utils.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

class InvoiceExporter {
  /// يلتقط الفاتورة الموجودة داخل RepaintBoundary المرتبط بـ [key].
  static Future<Uint8List> capturePng(GlobalKey key,
      {double pixelRatio = 3.0}) async {
    final context = key.currentContext;
    if (context == null) {
      throw StateError('الفاتورة غير ظاهرة على الشاشة.');
    }
    final boundary = context.findRenderObject() as RenderRepaintBoundary;
    final ui.Image image = await boundary.toImage(pixelRatio: pixelRatio);
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) {
      throw StateError('تعذر إنشاء صورة الفاتورة.');
    }
    return data.buffer.asUint8List();
  }

  /// يبني ملف PDF بصفحة A4 تحتوي صورة الفاتورة.
  static Future<Uint8List> buildPdf(Uint8List png, {String title = 'فاتورة'}) async {
    final doc = pw.Document(title: title, creator: 'Dawadiya Water');
    final image = pw.MemoryImage(png);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(16),
        build: (_) => pw.Center(
          child: pw.Image(image, fit: pw.BoxFit.contain),
        ),
      ),
    );
    return doc.save();
  }

  /// اسم ملف آمن (حروف وأرقام فقط) — مثال: invoice_1001_2026-07
  static String fileBaseName(String meterNumber, String periodKey) {
    String clean(String s) =>
        s.replaceAll(RegExp(r'[^A-Za-z0-9؀-ۿ_-]+'), '_');
    return 'invoice_${clean(meterNumber)}_${clean(periodKey)}';
  }

  /// يحفظ الملف مؤقتاً ثم يفتح نافذة المشاركة (واتساب، حفظ في الملفات، طباعة…)
  static Future<void> shareBytes(
    Uint8List bytes, {
    required String fileName,
    required String mimeType,
    String? text,
  }) async {
    if (kIsWeb) {
      downloadInBrowser(bytes, fileName, mimeType);
      return;
    }
    if (isWindowsDesktop) {
      await saveFileWithDialog(bytes, fileName, title: 'حفظ الفاتورة');
      return;
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: mimeType, name: fileName)],
      text: text,
    );
  }

  static Future<void> exportImage(
    GlobalKey key, {
    required String meterNumber,
    required String periodKey,
  }) async {
    final png = await capturePng(key);
    await shareBytes(
      png,
      fileName: '${fileBaseName(meterNumber, periodKey)}.png',
      mimeType: 'image/png',
      text: 'فاتورة مياه — عداد $meterNumber — $periodKey',
    );
  }

  static Future<void> exportPdf(
    GlobalKey key, {
    required String meterNumber,
    required String periodKey,
  }) async {
    final png = await capturePng(key);
    final pdfBytes =
        await buildPdf(png, title: 'فاتورة عداد $meterNumber — $periodKey');
    await shareBytes(
      pdfBytes,
      fileName: '${fileBaseName(meterNumber, periodKey)}.pdf',
      mimeType: 'application/pdf',
      text: 'فاتورة مياه — عداد $meterNumber — $periodKey',
    );
  }
}
