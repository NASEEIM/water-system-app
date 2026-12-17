import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:water_system_app/export/invoice_export.dart';
import 'package:water_system_app/main.dart';

// صورة PNG بحجم 1×1
final _tinyPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=');

void main() {
  test('ملف PDF صالح يُبنى من صورة الفاتورة', () async {
    final bytes = await InvoiceExporter.buildPdf(_tinyPng);
    expect(utf8.decode(bytes.sublist(0, 5), allowMalformed: true), '%PDF-');
    expect(bytes.length, greaterThan(500));
  });

  test('اسم الملف آمن', () {
    expect(InvoiceExporter.fileBaseName('10/01', 'يوليو 2026'),
        'invoice_10_01_يوليو_2026');
  });

  testWidgets('التقاط الفاتورة الرسمية كصورة PNG', (tester) async {
    final key = GlobalKey();
    final meter = MeterRecord(
      id: 'X',
      clientName: 'محمد',
      meterUsername: 'm1',
      meterNumber: '7001',
      billedMonths: ['يوليو 2026'],
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: RepaintBoundary(
            key: key,
            child: Container(
              color: Colors.white,
              child: OfficialWaterInvoiceSheet(
                meter: meter,
                monthLabel: 'يوليو 2026',
                unitPrice: 3.5,
                singlePageCompact: true,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final png = await tester.runAsync(
        () => InvoiceExporter.capturePng(key, pixelRatio: 1.0));
    expect(png, isNotNull);
    // توقيع ملف PNG
    expect(png!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
  });

  testWidgets('الفاتورة داخل نافذة: الأسماء الطويلة ما تكسر الكلمات ولا ترمي أخطاء', (tester) async {
    final meter = MeterRecord(
      id: 'Y',
      clientName: 'يحيى محمد علي عبدالله الحاج',
      meterUsername: 'm2',
      meterNumber: '319',
      billedMonths: ['سبتمبر 2026'],
    )
      ..zoneName = 'الوسطى'
      ..squareName = 'الوسطي';
    meter.recordReading('سبتمبر 2026', 15, tariff: 150, collectorName: 'المسؤول');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (ctx) {
          return AlertDialog(
            content: SizedBox(
              width: 720,
              child: SingleChildScrollView(
                child: OfficialWaterInvoiceSheet(
                  meter: meter,
                  monthLabel: 'سبتمبر 2026',
                  unitPrice: 150,
                  singlePageCompact: true,
                ),
              ),
            ),
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('الوسطى'), findsOneWidget);
    expect(find.text('المدفوعات السابقة'), findsOneWidget);
  });
}
