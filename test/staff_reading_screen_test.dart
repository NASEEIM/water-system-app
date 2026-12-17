import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:water_system_app/pages/staff_reading_screen.dart';

Widget _wrap(Widget child) => MaterialApp(home: child);

void main() {
  testWidgets('الاستهلاك يُحسب مباشرة والحفظ يرسل القراءة', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    double? saved;
    await tester.pumpWidget(_wrap(StaffReadingScreen(
      clientName: 'أحمد محمد',
      meterNumber: '12450',
      zoneName: 'الأولى',
      squareName: 'المربع 3',
      readingMonth: 'ديسمبر 2026',
      previousReading: 8120,
      previousReadingMonth: 'نوفمبر 2026',
      onSave: (v, a) async {
        saved = v;
        return null;
      },
    )));
    expect(find.text('مشروع مياه الداودية'), findsOneWidget);
    expect(find.text('8120'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '8457');
    await tester.pump();
    expect(find.text('337'), findsOneWidget);

    await tester.ensureVisible(find.text('حفظ القراءة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ القراءة'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1)); // العداد يثبت مع ✓ قبل الرجوع
    await tester.pumpAndSettle();
    expect(saved, 8457);
  });

  testWidgets('قراءة أقل من القديمة تُرفض', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    var called = false;
    await tester.pumpWidget(_wrap(StaffReadingScreen(
      clientName: 'أحمد',
      meterNumber: '1',
      zoneName: '',
      squareName: '',
      readingMonth: 'ديسمبر 2026',
      previousReading: 100,
      onSave: (v, a) async {
        called = true;
        return null;
      },
    )));
    await tester.enterText(find.byType(TextField), '90');
    await tester.pump();
    expect(find.textContaining('أقل من القديمة'), findsOneWidget);
    await tester.ensureVisible(find.text('حفظ القراءة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ القراءة'));
    await tester.pump();
    expect(called, isFalse);
  });

  testWidgets('قراءة محفوظة: للعرض بس بدون حفظ', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(StaffReadingScreen(
      clientName: 'أحمد',
      meterNumber: '1',
      zoneName: '',
      squareName: '',
      readingMonth: 'ديسمبر 2026',
      previousReading: 100,
      existingReading: 120,
      isLocked: true,
      onSave: (v, a) async => null,
    )));
    // القراءة المحفوظة نهائية: تطلع للعرض بس، وزر الحفظ يختفي
    expect(find.textContaining('وما تتعدل'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('حفظ القراءة'), findsNothing);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('20'), findsOneWidget);
  });

  testWidgets('الاستهلاك يشمل المرحّل من العداد القديم', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(StaffReadingScreen(
      clientName: 'محمد',
      meterNumber: '7001',
      zoneName: '',
      squareName: '',
      readingMonth: 'يوليو 2026',
      previousReading: 0,
      carriedConsumption: 30,
      onSave: (v, a) async => null,
    )));
    await tester.enterText(find.byType(TextField), '40');
    await tester.pump();
    expect(find.text('70'), findsOneWidget);
  });
}
