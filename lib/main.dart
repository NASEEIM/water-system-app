import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:dawadiya_core/api_client.dart' show ApiResponse;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'billing_ledger.dart';
import 'permissions_and_meters.dart';
import 'auth_security.dart';
import 'invoice_export.dart';
import 'staff_reading_screen.dart';
import 'dawadiya_theme.dart';
import 'sanaani_backgrounds.dart';
import 'meter_import.dart';
import 'secure_store.dart';
import 'server_sync.dart';
import 'app_update.dart';
import 'assistant_screen.dart';
import 'biometric_login.dart';
import 'excel_export.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:typed_data';
import 'storage_sync.dart';

export 'package:dawadiya_core/dawadiya_core.dart';

class DawadiyaServices {
  static final BillingLedgerService billing = BillingLedgerService();
  static final MetersRegistryService meters = MetersRegistryService();
  static final AuthSecurityService auth = AuthSecurityService();
  static final BackendStorageSyncService sync = BackendStorageSyncService(
    apiBaseUrl: 'https://api.example.com',
  );
}


Map<String, dynamic> applyInvoicePayment({
  required InvoiceLedgerRecord invoice,
  required num paymentInRiyals,
  required String collectorName,
  PaymentMethod method = PaymentMethod.cash,
  String referenceCode = 'PAY-AUTO',
  String? note,
}) {
  final int paymentHalalas = riyalsToHalalas(paymentInRiyals);
  final PaymentRecord paymentRecord = DawadiyaServices.billing.recordPayment(
    invoice: invoice,
    paidAmountHalalas: paymentHalalas,
    method: method,
    staffId: collectorName,
    referenceCode: referenceCode,
    note: note,
  );
  final int remainingHalalas =
      DawadiyaServices.billing.remainingHalalas(invoice);

  return {
    'invoice': invoice,
    'payment': paymentRecord,
    'remainingHalalas': remainingHalalas,
    'remainingText': halalasToRiyalsText(remainingHalalas),
  };
}

const String kDarkModePrefKey = 'dark_mode';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final prefs = await SharedPreferences.getInstance();
    DawadiyaTheme.dark.value = prefs.getBool(kDarkModePrefKey) ?? false;
  } catch (_) {}
  runApp(const DawadiyaApp());
}

ThemeData buildDawadiyaTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorSchemeSeed: DawadiyaColors.blue,
    scaffoldBackgroundColor:
        dark ? const Color(0xFF0B1426) : const Color(0xFFF3F7FA),
    fontFamily: 'Roboto',
    // أزرار موحّدة في كل التطبيق: كبسولة بالأزرق، والثانوية بإطار أزرق
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: DawadiyaColors.blue,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: DawadiyaColors.blue,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: dark ? DawadiyaColors.sky : DawadiyaColors.blue,
        side: BorderSide(
            color: dark ? DawadiyaColors.sky : DawadiyaColors.blue, width: 1.3),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: dark ? DawadiyaColors.sky : DawadiyaColors.blue,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor:
            dark ? const Color(0xFF1E3358) : const Color(0xFFE3F2FD),
        selectedForegroundColor: dark ? DawadiyaColors.sky : DawadiyaColors.blue,
      ),
    ),
    dialogTheme: DialogTheme(
      backgroundColor: dark ? const Color(0xFF162238) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
  );
}

const String kInvoiceNameAr = 'مشروع مياه الداودية';
const String kInvoiceAddressAr = 'الحديدة - القناوص - الداودية';
const String kInvoiceNameEn = 'Aldawdia Water Project';
const String kInvoiceAddressEn = 'Alhodidah - Alqanawis - Aldawdia';

class OfficialWaterInvoiceSheet extends StatelessWidget {
  final MeterRecord meter;
  final String monthLabel;
  final double unitPrice;
  final bool singlePageCompact;
  // أرقام الهواتف الظاهرة في رأس الفاتورة (حسب شهر الفاتورة)
  final List<String> phones;

  const OfficialWaterInvoiceSheet({
    super.key,
    required this.meter,
    required this.monthLabel,
    required this.unitPrice,
    this.singlePageCompact = false,
    this.phones = const [],
    this.debtAlertText = '',
    this.debtAlertThreshold = 0,
  });
  // تنبيه المديونية التلقائي: يظهر إذا وصل المستحق للمبلغ المحدد (0 = معطّل)
  final String debtAlertText;
  final double debtAlertThreshold;

  Widget _cell(
    String text, {
    bool isHeader = false,
    Color? textColor,
    Color? bgColor,
    Alignment align = Alignment.center,
    double fontSize = 8.5,
    FontWeight? weight,
    EdgeInsets padding =
        const EdgeInsets.symmetric(horizontal: 2, vertical: 2.5),
  }) {
    return Container(
      alignment: align,
      padding: padding,
      color: bgColor ?? (isHeader ? const Color(0xFFDCE8F5) : Colors.white),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 2,
          softWrap: true,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight:
                weight ?? (isHeader ? FontWeight.bold : FontWeight.w600),
            color: textColor ??
                (isHeader ? const Color(0xFF0F2D52) : Colors.black87),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // الفاتورة دائماً بيضاء (للطباعة والحفظ) حتى في الوضع الليلي
    return Theme(
      data: buildDawadiyaTheme(Brightness.light),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.black, fontFamily: 'Roboto'),
        child: _buildSheet(context),
      ),
    );
  }

  Widget _buildSheet(BuildContext context) {
    // سعر الوحدة الخاص بشهر هذه الفاتورة (لا يتأثر بتغيير السعر لاحقاً)
    final double unitPrice = meter.unitPriceForMonth(monthLabel, this.unitPrice);
    final bool hasMonthReading =
        meter.monthCurrentReadings.containsKey(monthLabel);
    final double prevReadingDisplay = meter.previousReadingForMonth(monthLabel);
    final double currReadingDisplay = hasMonthReading
        ? meter.monthCurrentReadings[monthLabel]!
        : prevReadingDisplay;
    final double consumption = (!hasMonthReading || currReadingDisplay == 0)
        ? 0.0
        : ((currReadingDisplay - prevReadingDisplay) > 0
            ? (currReadingDisplay - prevReadingDisplay)
            : 0.0);

    // مبلغ فاتورة الشهر يشمل الرسوم؛ نعرض كل جزء في خانته
    final int consumptionCostHalalas =
        meter.customMonthAmounts.containsKey(monthLabel)
            ? riyalsToHalalas(meter.monthConsumptionCost(monthLabel))
            : riyalsToHalalas(consumption * unitPrice);
    final int subFeeHalalas = riyalsToHalalas(meter.monthSubFee(monthLabel));
    final int otherFeeHalalas = riyalsToHalalas(meter.monthOtherFee(monthLabel));
    // المتأخرات والمدفوعات تُحسب تلقائياً من السجلات (لا إدخال يدوي)
    final int arrearsHalalas =
        riyalsToHalalas(meter.arrearsBefore(monthLabel));
    final int grandTotalHalalas =
        consumptionCostHalalas + subFeeHalalas + otherFeeHalalas + arrearsHalalas;
    final int balanceDueHalalas =
        riyalsToHalalas(meter.remainingForMonth(monthLabel)) + arrearsHalalas;
    final int paidValHalalas = grandTotalHalalas - balanceDueHalalas;

    final consumptionCost =
        double.parse(halalasToRiyalsText(consumptionCostHalalas));
    final subFee = double.parse(halalasToRiyalsText(subFeeHalalas));
    final otherFee = double.parse(halalasToRiyalsText(otherFeeHalalas));
    final arrears = double.parse(halalasToRiyalsText(arrearsHalalas));
    final grandTotal = double.parse(halalasToRiyalsText(grandTotalHalalas));
    final paidVal = double.parse(halalasToRiyalsText(paidValHalalas));
    final balanceDue = double.parse(halalasToRiyalsText(balanceDueHalalas));
    final intTotal = (balanceDueHalalas / 100).round();
    final wordsAmount = '${arabicNumberToWords(intTotal)} ريال يمني لاغير';

    const borderSide = BorderSide(color: Color(0xFF2B4C7E), width: 0.85);
    const tableBorder = TableBorder(
      top: borderSide,
      bottom: borderSide,
      left: borderSide,
      right: borderSide,
      horizontalInside: borderSide,
      verticalInside: borderSide,
    );

    final fHeader = singlePageCompact ? 7.5 : 8.5;
    final fBody = singlePageCompact ? 7.8 : 9.0;
    final cellPad = singlePageCompact
        ? const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2)
        : const EdgeInsets.symmetric(horizontal: 3, vertical: 3);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(singlePageCompact ? 5 : 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFF1B365D), width: 1.3),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kInvoiceNameAr,
                      style: TextStyle(
                        fontSize: singlePageCompact ? 9.5 : 11.5,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF102A43),
                      ),
                    ),
                    Text(
                      kInvoiceAddressAr,
                      style: TextStyle(
                        fontSize: singlePageCompact ? 8.0 : 9.5,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF102A43),
                      ),
                    ),
                    if (phones.isNotEmpty)
                      Text(
                        phones.join(' - '),
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: singlePageCompact ? 7.8 : 9.0,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF102A43),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                flex: 3,
                child: Column(
                  children: [
                    Container(
                      width: singlePageCompact ? 26 : 36,
                      height: singlePageCompact ? 26 : 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFE3F2FD),
                        border: Border.all(
                          color: const Color(0xFF1565C0),
                          width: 1.3,
                        ),
                      ),
                      child: Icon(
                        Icons.water_drop,
                        color: const Color(0xFF1565C0),
                        size: singlePageCompact ? 15 : 20,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: singlePageCompact ? 6 : 10,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: const Color(0xFF1B365D),
                          width: 1.0,
                        ),
                        borderRadius: BorderRadius.circular(4),
                        color: const Color(0xFFF0F6FC),
                      ),
                      child: Text(
                        'فاتورة المياه',
                        style: TextStyle(
                          fontSize: singlePageCompact ? 8.5 : 10.5,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF0F2D52),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      kInvoiceNameEn,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: singlePageCompact ? 8.2 : 10.0,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF102A43),
                      ),
                    ),
                    Text(
                      kInvoiceAddressEn,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: singlePageCompact ? 7.2 : 8.5,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF102A43),
                      ),
                    ),
                    if (phones.isNotEmpty)
                      Text(
                        phones.join(' - '),
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: singlePageCompact ? 7.2 : 8.5,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF102A43),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: singlePageCompact ? 3 : 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'رقم الفاتورة : ${meter.monthInvoiceNumbers[monthLabel] ?? ''}  |  تاريخ الإصدار: $monthLabel',
                  style: TextStyle(
                    fontSize: singlePageCompact ? 7.8 : 9.2,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF102A43),
                  ),
                ),
              ),
              if (meter.disconnectionWarning)
                Text(
                  'إنذار فصل الخدمة',
                  style: TextStyle(
                    fontSize: singlePageCompact ? 7.8 : 9.2,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFFC62828),
                    decoration: TextDecoration.underline,
                  ),
                ),
            ],
          ),
          SizedBox(height: singlePageCompact ? 3 : 5),
          Table(
            border: tableBorder,
            columnWidths: const {
              0: FlexColumnWidth(1.1),
              1: FlexColumnWidth(1.1),
              2: FlexColumnWidth(1.8),
              3: FlexColumnWidth(1.2),
              4: FlexColumnWidth(1.0),
              5: FlexColumnWidth(1.2),
              6: FlexColumnWidth(1.2),
              7: FlexColumnWidth(1.0),
            },
            children: [
              TableRow(
                children: [
                  _cell('رقم المشترك',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.meterNumber.isEmpty ? '-' : meter.meterNumber,
                      fontSize: fBody, padding: cellPad),
                  _cell('اسم المشترك',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.clientName.isEmpty ? '-' : meter.clientName,
                      fontSize: fBody, padding: cellPad),
                  _cell('رقم العداد',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.meterNumber.isEmpty ? '-' : meter.meterNumber,
                      fontSize: fBody, padding: cellPad),
                  _cell('رقم الحساب',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.accountNumber.isEmpty ? '-' : meter.accountNumber,
                      fontSize: fBody, padding: cellPad),
                ],
              ),
              TableRow(
                children: [
                  _cell('المنطقة',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.zoneName.isEmpty ? '-' : meter.zoneName,
                      fontSize: fBody, padding: cellPad),
                  _cell('المربع',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(
                    meter.squareName.trim().isNotEmpty
                        ? meter.squareName
                        : (meter.zoneName.isEmpty ? '-' : meter.zoneName),
                    fontSize: fBody,
                    padding: cellPad,
                  ),
                  _cell('رقم التلفون',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.phone.isEmpty ? '0' : meter.phone,
                      fontSize: fBody, padding: cellPad),
                  _cell('الحالة',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(
                    meter.isMonthPaid(monthLabel)
                        ? 'مسدد'
                        : (meter.isMonthPartial(monthLabel)
                            ? 'مسدد جزئياً'
                            : 'غير مسدد'),
                    fontSize: fBody,
                    padding: cellPad,
                    textColor: meter.isMonthPaid(monthLabel)
                        ? const Color(0xFF1B5E20)
                        : (meter.isMonthPartial(monthLabel)
                            ? const Color(0xFFB26A00)
                            : const Color(0xFFC62828)),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(height: singlePageCompact ? 3 : 5),
          Table(
            border: tableBorder,
            columnWidths: const {
              0: FlexColumnWidth(1.15),
              1: FlexColumnWidth(1.1),
              2: FlexColumnWidth(1.0),
              3: FlexColumnWidth(1.0),
              4: FlexColumnWidth(1.2),
              5: FlexColumnWidth(1.1),
              6: FlexColumnWidth(1.0),
              7: FlexColumnWidth(1.0),
              8: FlexColumnWidth(1.1),
            },
            children: [
              TableRow(
                children: [
                  _cell('القراءة السابقة',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('القراءة الحالية',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('الاستهلاك',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('سعر الوحدة',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('تكلفة الاستهلاك',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('رسوم الاشتراك',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('رسوم أخرى',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('المتأخرات',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell('الإجمالي',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                ],
              ),
              TableRow(
                children: [
                  _cell(prevReadingDisplay.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell(currReadingDisplay.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell(consumption.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell(unitPrice.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell(consumptionCost.toStringAsFixed(0),
                      fontSize: fBody, padding: cellPad),
                  _cell(subFee.toStringAsFixed(0),
                      fontSize: fBody, padding: cellPad),
                  _cell(otherFee.toStringAsFixed(0),
                      fontSize: fBody, padding: cellPad),
                  _cell(arrears.toStringAsFixed(0),
                      fontSize: fBody, padding: cellPad),
                  _cell(
                    grandTotal.toStringAsFixed(0),
                    fontSize: fBody,
                    padding: cellPad,
                    weight: FontWeight.bold,
                    textColor: const Color(0xFF0F2D52),
                  ),
                ],
              ),
              TableRow(
                children: [
                  _cell('المتبقـي عدات السـابقة',
                      isHeader: true,
                      fontSize: singlePageCompact ? 7.0 : 8.0,
                      padding: cellPad),
                  _cell(arrears.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell('المحصل',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.collectorNameFor(monthLabel).isEmpty ? '-' : meter.collectorNameFor(monthLabel),
                      fontSize: singlePageCompact ? 7.2 : 8.2,
                      padding: cellPad),
                  _cell('رقم التلفون',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(
                      meter.collectorPhoneFor(monthLabel).isEmpty ? '-' : meter.collectorPhoneFor(monthLabel),
                      fontSize: singlePageCompact ? 7.2 : 8.2,
                      padding: cellPad),
                  _cell('المدفوعات +',
                      isHeader: true,
                      fontSize: fHeader,
                      padding: cellPad,
                      textColor: const Color(0xFFC62828)),
                  _cell(paidVal.toStringAsFixed(0),
                      fontSize: fBody, padding: cellPad),
                  _cell(
                    balanceDue.toStringAsFixed(0),
                    fontSize: fBody,
                    padding: cellPad,
                    bgColor: const Color(0xFFFFEBEE),
                    textColor: const Color(0xFFC62828),
                    weight: FontWeight.bold,
                  ),
                ],
              ),
            ],
          ),
          SizedBox(height: singlePageCompact ? 3 : 5),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: singlePageCompact ? 4 : 6,
              vertical: singlePageCompact ? 2 : 3.5,
            ),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFF2B4C7E), width: 0.85),
              color: const Color(0xFFF8FAFC),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'عليكم مبلغ وقدره : ',
                      style: TextStyle(
                        fontSize: singlePageCompact ? 7.8 : 9.0,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF1565C0),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        wordsAmount,
                        style: TextStyle(
                          fontSize: singlePageCompact ? 7.8 : 9.0,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFC62828)),
                        color: const Color(0xFFFFEBEE),
                      ),
                      child: Text(
                        'عليكم: ${balanceDue.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontSize: singlePageCompact ? 7.8 : 9.0,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFFC62828),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                if ((meter.replacementNotes[monthLabel] ?? '').isNotEmpty)
                  Text(
                    'تنبيه: ${meter.replacementNotes[monthLabel]}',
                    style: TextStyle(
                      fontSize: singlePageCompact ? 7.4 : 8.5,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF0A2540),
                    ),
                  ),
                if (meter.hasAlert(monthLabel) ||
                    (debtAlertThreshold > 0 &&
                        debtAlertText.trim().isNotEmpty &&
                        balanceDueHalalas > 0 &&
                        balanceDueHalalas >= riyalsToHalalas(debtAlertThreshold)))
                Text(
                  'ملاحظات: ${meter.hasAlert(monthLabel) && meter.invoiceNote.trim().isNotEmpty ? meter.invoiceNote.trim() : (debtAlertText.trim().isNotEmpty ? debtAlertText.trim() : 'نرجوا منكم التكرم بسداد ما عليكم من مديونية مالم سيتم الفصل من قبل ادارة المشروع')}',
                  style: TextStyle(
                    fontSize: singlePageCompact ? 7.4 : 8.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFC62828),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class DawadiyaApp extends StatelessWidget {
  const DawadiyaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: DawadiyaTheme.dark,
      builder: (context, dark, _) => MaterialApp(
      title: 'مياه الداودية',
      debugShowCheckedModeBanner: false,
      theme: buildDawadiyaTheme(Brightness.light),
      darkTheme: buildDawadiyaTheme(Brightness.dark),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const DawadiyaControllerScreen(),
    ),
    );
  }
}

class QuranMarqueeBanner extends StatefulWidget {
  final String text;
  const QuranMarqueeBanner({super.key, required this.text});

  @override
  State<QuranMarqueeBanner> createState() => _QuranMarqueeBannerState();
}

class _QuranMarqueeBannerState extends State<QuranMarqueeBanner> {
  final ScrollController _scrollController = ScrollController();
  Timer? _timer;
  double _position = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 35), (_) {
      if (!_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      _position += 1.15;
      if (_position >= maxExtent) {
        _position = 0;
      }
      _scrollController.jumpTo(_position);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repeatedText =
        '${widget.text}     ✦     ${widget.text}     ✦     ${widget.text}';
    return Container(
      height: 40,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [DawadiyaColors.text, Color(0xFF145374), DawadiyaColors.text],
        ),
        border: Border(
          bottom: BorderSide(
            color: const Color(0xFFFFD54F).withOpacity(0.55),
            width: 1.2,
          ),
        ),
      ),
      child: SingleChildScrollView(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              repeatedText,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                color: Color(0xFFFFF1A8),
                fontSize: 14.5,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RoyalBackground extends StatelessWidget {
  final Widget child;
  const RoyalBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Color(0xFFEAF2F8),
            Color(0xFFF6F9FC),
            Color(0xFFE2ECF5),
          ],
        ),
      ),
      child: child,
    );
  }
}

enum UserRoleType { none, admin, staff, client }

class SessionInfo {
  final UserRoleType role;
  final String displayName;
  final String username;
  final String sessionId;
  final StaffAccount? staffAccount;
  final MeterRecord? clientMeter;
  // للمسؤول: null = المالك، وإلا حساب المسؤول
  final AdminAccount? adminAccount;

  const SessionInfo({
    required this.role,
    required this.displayName,
    required this.username,
    this.sessionId = '',
    this.staffAccount,
    this.clientMeter,
    this.adminAccount,
  });

  bool get isOwner => role == UserRoleType.admin && adminAccount == null;
}

class DawadiyaControllerScreen extends StatefulWidget {
  const DawadiyaControllerScreen({super.key});

  @override
  State<DawadiyaControllerScreen> createState() =>
      _DawadiyaControllerScreenState();
}

class _DawadiyaControllerScreenState extends State<DawadiyaControllerScreen>
    with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (state == AppLifecycleState.resumed) {
      // رجع للتطبيق بعد فترة = فتحة جديدة: التنبيهات الشغّالة تطلع مرة ثانية
      final p = _pausedAt;
      if (p != null && DateTime.now().difference(p) > const Duration(minutes: 10)) {
        _announcementsShown.clear();
      }
      _pausedAt = null;
      _sync?.resume();
      _checkForUpdate();
      _maybeShowAnnouncements();
    }
  }

  static const String _storageKey = 'dawadiya_system_store_v2026_v20';
  DawadiyaStore _store = DawadiyaStore();
  bool _loading = true;
  SessionInfo? _session;
  Timer? _lockTicker;
  DateTime? _lastBackPressAt;
  MeterRecord? _focusedMeter;

  final TextEditingController _clientNameCtrl = TextEditingController();
  final TextEditingController _meterNumCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  bool _changePassAfterAuth = false;
  bool _rememberMe = false;
  static const _kRememberName = 'remember_client_name';
  static const _kRememberMeter = 'remember_meter_number';

  int _navIndex = 0;
  int _clientTab = 0; // الرئيسية
  int _staffTab = 1; // الرئيسية
  String _invoiceFilter = 'all';
  String _selectedMonthFilter = 'ديسمبر 2026';
  bool _revenueAllMonths = false;
  String _revenueSpecificMonth = 'ديسمبر 2026';
  String _revenueCategoryFilter = 'جميع الأصناف';
  String _searchQuery = '';
  // فلاتر شاشة الموظف (تُحفظ ويتذكرها التطبيق)
  String? _staffZone;
  String? _staffSquare;
  bool _staffOnlyUnread = false;
  String _staffSearch = '';
  bool _staffFiltersLoaded = false;
  // فلاتر قائمة العدادات عند المسؤول
  String? _adminZone;
  String? _adminSquare;
  String _auditMonthFilter = 'الكل';
  String _auditSectionFilter = 'الكل';

  String _adminActiveModule = 'dashboard';

  // الربط بالسيرفر (اختياري): null حتى يجهز
  ServerSync? _sync;
  AppUpdater? _updater;
  bool _updatePromptShown = false;
  bool _forcedUpdateOpen = false;
  bool _announcementOpen = false;
  // التنبيهات اللي طلعت في هذي الفتحة، لكل حساب لحاله
  final Set<String> _announcementsShown = {};
  // آخر كلمة مرور دخل فيها (للبصمة ورمز الاستعادة) — في الذاكرة بس
  String? _lastLoginPassword;
  bool _bioOffered = false;
  bool _recoveryOffered = false;
  List<BiometricAccount> _bioAccounts = [];
  DateTime? _pausedAt;

  Future<void> _initServerSync() async {
    final sync = ServerSync(
      getStore: () => _store,
      setStore: (s) => _store = s,
      persistStore: () => _saveStore(persistOnly: true),
      onChanged: () {
        _refreshSyncedReferences();
        if (mounted) setState(() {});
        _maybeShowAnnouncements();
      },
      notify: (msg, {bool isError = false}) => _showSnack(msg, isError: isError),
    );
    await sync.load();
    _sync = sync;
    if (sync.loggedIn) sync.pull();
    _checkForUpdate();
  }

  bool get _serverMode => _sync?.enabled == true;

  /// بعد جلب بيانات السيرفر تُستبدل كائنات العدادات والحسابات بنسخ جديدة،
  /// فنربط الجلسة والعداد المفتوح بالنسخ الجديدة حتى تظهر التحديثات.
  void _refreshSyncedReferences() {
    final s = _session;
    if (s != null) {
      MeterRecord? meter;
      if (s.clientMeter != null) {
        for (final m in _store.meters) {
          if (m.id == s.clientMeter!.id) meter = m;
        }
      }
      StaffAccount? staff;
      if (s.staffAccount != null) {
        for (final st in _store.staffAccounts) {
          if (st.username == s.staffAccount!.username) staff = st;
        }
      }
      AdminAccount? admin;
      if (s.adminAccount != null) {
        for (final a in _store.adminAccounts) {
          if (a.id == s.adminAccount!.id) admin = a;
        }
      }
      _session = SessionInfo(
        role: s.role,
        displayName: s.displayName,
        username: s.username,
        sessionId: s.sessionId,
        staffAccount: staff ?? s.staffAccount,
        clientMeter: meter ?? s.clientMeter,
        adminAccount: admin ?? s.adminAccount,
      );
    }
    final f = _focusedMeter;
    if (f != null) {
      for (final m in _store.meters) {
        if (m.id == f.id) _focusedMeter = m;
      }
    }
  }

  /// إعداد الربط بالسيرفر (من شاشة الدخول أو الإعدادات)
  // ======================================================== الأمان بعد الدخول

  String _bioKey(SessionInfo s) {
    switch (s.role) {
      case UserRoleType.client:
        return 'c:${s.clientMeter?.meterNumber ?? s.username}';
      case UserRoleType.staff:
        return 's:${s.username.trim().toLowerCase()}';
      default:
        return 'a:${s.username.trim().toLowerCase()}';
    }
  }

  Future<void> _refreshBioAccounts() async {
    final list = await BiometricLogin.accounts();
    if (mounted) setState(() => _bioAccounts = list);
  }

  /// بعد الدخول: رمز الاستعادة (لو ما عنده) ثم عرض البصمة (لو الجوال يدعمها)
  Future<void> _afterLoginSecurity() async {
    final s = _session;
    final pass = _lastLoginPassword;
    if (s == null || pass == null || !mounted) return;
    await BiometricLogin.passwordUsed(_bioKey(s), pass);
    final sync = _sync;
    final linked = sync != null && sync.loggedIn;
    if (linked && !_recoveryOffered) {
      final needs = s.role == UserRoleType.client
          ? (s.clientMeter?.recoveryCode ?? '').isEmpty
          : s.isOwner && _store.ownerRecoveryCode.isEmpty;
      if (needs) {
        _recoveryOffered = true;
        await _promptRecoveryCode(password: pass, fromLogin: true);
      }
    }
    if (!_bioOffered && mounted && _session == s) {
      _bioOffered = true;
      final key = _bioKey(s);
      if (await BiometricLogin.find(key) == null && await BiometricLogin.available()) {
        if (!mounted) return;
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.fingerprint, size: 44, color: DawadiyaColors.blue),
            title: const Text('تبي تدخل بالبصمة المرة الجاية؟'),
            content: const Text(
                'دخول سريع بدون ما تكتب كلمة المرور. فعّلها بس إذا محد غيرك يعرف رمز قفل جوالك.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تفعيل')),
            ],
          ),
        );
        if (yes == true && await BiometricLogin.authenticate('أكّد بصمتك لتفعيل الدخول السريع')) {
          await BiometricLogin.upsert(BiometricAccount(
            key: key,
            type: s.role == UserRoleType.client
                ? 'client'
                : s.role == UserRoleType.staff
                    ? 'staff'
                    : 'admin',
            label: s.role == UserRoleType.client
                ? '${s.displayName} (عداد ${s.clientMeter?.meterNumber ?? ''})'
                : s.isOwner
                    ? 'المالك'
                    : s.displayName,
            username: s.username,
            meterNumber: s.clientMeter?.meterNumber ?? '',
            clientName: s.clientMeter?.clientName ?? '',
            password: pass,
            lastPasswordAt: DateTime.now().toIso8601String(),
            isOwner: s.isOwner,
          ));
          await _refreshBioAccounts();
          _showSnack('تم تفعيل الدخول بالبصمة ✅');
        }
      }
    }
  }

  Future<void> _loginWithBiometric() async {
    await _refreshBioAccounts();
    if (_bioAccounts.isEmpty || !mounted) return;
    BiometricAccount? acc = _bioAccounts.length == 1 ? _bioAccounts.first : null;
    acc ??= await showModalBottomSheet<BiometricAccount>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text('اختر الحساب', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            for (final a in _bioAccounts)
              ListTile(
                leading: const Icon(Icons.fingerprint),
                title: Text(a.label),
                onTap: () => Navigator.pop(ctx, a),
                trailing: IconButton(
                  tooltip: 'إيقاف البصمة لهذا الحساب',
                  icon: const Icon(Icons.close),
                  onPressed: () async {
                    await BiometricLogin.remove(a.key);
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _refreshBioAccounts();
                    _showSnack('تم إيقاف البصمة لـ ${a.label}.');
                  },
                ),
              ),
          ],
        ),
      ),
    );
    if (acc == null || !mounted) return;
    if (acc.needsPassword) {
      _showSnack('المالك يدخل بكلمة المرور مرة كل 7 أيام.');
      await _openAdminLoginSheet(prefillUser: acc.username);
      return;
    }
    if (!await BiometricLogin.authenticate('الدخول إلى مياه الداودية')) return;
    if (!mounted) return;
    switch (acc.type) {
      case 'client':
        _clientNameCtrl.text = acc.clientName;
        _meterNumCtrl.text = acc.meterNumber;
        _passCtrl.text = acc.password;
        await _handleCustomerLogin();
      case 'staff':
        await _openEmployeeSwipeLogin(prefillUser: acc.username, prefillPass: acc.password);
      default:
        await _openAdminLoginSheet(prefillUser: acc.username, prefillPass: acc.password);
    }
  }

  /// رمز الاستعادة (6 أرقام) للعميل والمالك
  Future<void> _promptRecoveryCode({String? password, bool fromLogin = false}) async {
    final s = _session;
    final sync = _sync;
    if (s == null || sync == null || !sync.loggedIn) {
      _showSnack('رمز الاستعادة يحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    final passCtrl = TextEditingController(text: password ?? '');
    final codeCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? err;
    final saved = await showDialog<String>(
      context: context,
      barrierDismissible: !fromLogin,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          icon: const Icon(Icons.key, size: 38, color: DawadiyaColors.blue),
          title: const Text('رمز الاستعادة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'اختر 6 أرقام تحفظها عندك (اكتبها في ورقة). لو نسيت كلمة المرور، '
                  'تقدر تسوي كلمة جديدة بنفسك بهذا الرمز.',
                  style: TextStyle(fontSize: 13.5),
                ),
                const SizedBox(height: 12),
                if (password == null) ...[
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                        labelText: 'كلمة المرور الحالية', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                ],
                TextField(
                  controller: codeCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رمز الاستعادة (6 أرقام)', border: OutlineInputBorder()),
                ),
                TextField(
                  controller: confirmCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'أعد كتابة الرمز', border: OutlineInputBorder()),
                ),
                if (err != null) Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(fromLogin ? 'لاحقاً' : 'إلغاء')),
            FilledButton(
              onPressed: () {
                final code = codeCtrl.text.trim();
                final problem = recoveryCodeProblem(code);
                if (problem != null) {
                  setD(() => err = problem);
                  return;
                }
                if (code != confirmCtrl.text.trim()) {
                  setD(() => err = 'الرمزين مو متطابقين.');
                  return;
                }
                if (passCtrl.text.isEmpty) {
                  setD(() => err = 'اكتب كلمة المرور الحالية.');
                  return;
                }
                Navigator.pop(ctx, code);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (saved == null) return;
    final err2 = await sync.sendNow('set_recovery_code', {'code': saved, 'password': passCtrl.text});
    if (err2 != null) {
      _showSnack(err2, isError: true);
      return;
    }
    if (s.role == UserRoleType.client) {
      s.clientMeter?.recoveryCode = 'SET';
    } else {
      _store.ownerRecoveryCode = 'SET';
    }
    await _saveStore(persistOnly: true);
    if (mounted) setState(() {});
    _showSnack('تم حفظ رمز الاستعادة ✅ احفظه في مكان آمن.');
  }

  /// نسيت كلمة المرور (مع السيرفر): رمز الاستعادة، أو طلب للمسؤول
  Future<void> _openForgotPasswordServer() async {
    final sync = _sync;
    if (sync == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text('نسيت كلمة المرور',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            ListTile(
              leading: const Icon(Icons.key),
              title: const Text('عندي رمز استعادة'),
              subtitle: const Text('تسوي كلمة جديدة على طول'),
              onTap: () => Navigator.pop(ctx, 'code'),
            ),
            ListTile(
              leading: const Icon(Icons.support_agent),
              title: const Text('ما عندي رمز'),
              subtitle: const Text('يوصل طلب للمسؤول، يتأكد منك ويعطيك كلمة مؤقتة'),
              onTap: () => Navigator.pop(ctx, 'request'),
            ),
            ListTile(
              leading: const Icon(Icons.admin_panel_settings),
              title: const Text('أنا المالك وعندي رمز استعادة'),
              onTap: () => Navigator.pop(ctx, 'owner'),
            ),
            const ListTile(
              leading: Icon(Icons.badge_outlined),
              title: Text('موظف أو مسؤول؟'),
              subtitle: Text('كلّم المالك أو المسؤول يعطيك كلمة مؤقتة.'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final nameCtrl = TextEditingController(text: _clientNameCtrl.text.trim());
    final numCtrl = TextEditingController(text: _meterNumCtrl.text.trim());
    final userCtrl = TextEditingController(text: choice == 'owner' ? _store.adminUsername : '');
    final codeCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String? err;
    var busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          void fail(String m) => setD(() {
                busy = false;
                err = m;
              });

          Future<void> submit() async {
            setD(() {
              busy = true;
              err = null;
            });
            ApiResponse r;
            if (choice == 'request') {
              if (nameCtrl.text.trim().isEmpty || numCtrl.text.trim().isEmpty) {
                fail('اكتب الاسم ورقم العداد.');
                return;
              }
              r = await sync.api.forgot({
                'meterNumber': numCtrl.text.trim(),
                'clientName': nameCtrl.text.trim(),
                'phone': phoneCtrl.text.trim(),
                'note': noteCtrl.text.trim(),
              });
            } else {
              final np = newCtrl.text.trim();
              if (np != confirmCtrl.text.trim()) {
                fail('كلمتا المرور غير متطابقتين.');
                return;
              }
              final rule = choice == 'owner'
                  ? staffPasswordProblem(np)
                  : clientPasswordProblem(np, meterNumber: numCtrl.text.trim());
              if (rule != null) {
                fail(rule);
                return;
              }
              r = await sync.api.recover({
                'type': choice == 'owner' ? 'owner' : 'client',
                'meterNumber': numCtrl.text.trim(),
                'clientName': nameCtrl.text.trim(),
                'username': userCtrl.text.trim(),
                'code': codeCtrl.text.trim(),
                'newPassword': np,
              });
            }
            if (!ctx.mounted) return;
            if (!r.ok) {
              fail(r.isNetworkError ? 'ما فيه اتصال بالسيرفر.' : r.error);
              return;
            }
            Navigator.pop(ctx);
            if (choice == 'request') {
              _showSnack('وصل طلبك للمسؤول ✅ بيتواصل معك ويعطيك كلمة مؤقتة.');
            } else {
              _showSnack('تم تغيير كلمة المرور ✅ ادخل بالكلمة الجديدة، وسوِّ رمز استعادة جديد.');
            }
          }

          return AlertDialog(
            title: Text(choice == 'request' ? 'طلب للمسؤول' : 'الاستعادة بالرمز'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (choice == 'owner')
                    TextField(
                        controller: userCtrl,
                        decoration: const InputDecoration(
                            labelText: 'اسم مستخدم المالك', border: OutlineInputBorder()))
                  else ...[
                    TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                            labelText: 'اسم العميل', border: OutlineInputBorder())),
                    const SizedBox(height: 8),
                    TextField(
                        controller: numCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'رقم العداد', border: OutlineInputBorder())),
                  ],
                  const SizedBox(height: 8),
                  if (choice == 'request') ...[
                    TextField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                            labelText: 'رقم جوال نتواصل معك عليه', border: OutlineInputBorder())),
                    const SizedBox(height: 8),
                    TextField(
                        controller: noteCtrl,
                        decoration: const InputDecoration(
                            labelText: 'ملاحظة (اختياري)', border: OutlineInputBorder())),
                  ] else ...[
                    TextField(
                        controller: codeCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: const InputDecoration(
                            labelText: 'رمز الاستعادة', border: OutlineInputBorder())),
                    TextField(
                        controller: newCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: 'كلمة المرور الجديدة', border: OutlineInputBorder())),
                    const SizedBox(height: 8),
                    TextField(
                        controller: confirmCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: 'أعد كتابة الكلمة', border: OutlineInputBorder())),
                  ],
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              FilledButton(
                onPressed: busy ? null : submit,
                child: Text(choice == 'request' ? 'إرسال الطلب' : 'تغيير كلمة المرور'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ======================================================== البلاغات

  static const _reportKindLabels = {
    'outage': 'انقطاع الموية',
    'leak': 'تسريب',
    'meter': 'عطل في العداد',
    'bill': 'اعتراض على فاتورة',
    'other': 'أخرى',
  };

  static String _reportStatusLabel(Object? s) => switch (s) {
        'in_progress' => 'قيد العمل 🟠',
        'resolved' => 'تم الحل ✅',
        _ => 'جديد 🔴',
      };

  Future<void> _newReportDialog(MeterRecord meter) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('البلاغ يحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    var kind = 'outage';
    final textCtrl = TextEditingController();
    String imagePath = '';
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('بلاغ عن مشكلة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: kind,
                  decoration: const InputDecoration(
                      labelText: 'نوع المشكلة', border: OutlineInputBorder()),
                  items: [
                    for (final e in _reportKindLabels.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value))
                  ],
                  onChanged: (v) => setD(() => kind = v ?? kind),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: textCtrl,
                  maxLines: 4,
                  maxLength: 1500,
                  decoration: const InputDecoration(
                      labelText: 'التفاصيل (وين، من متى، وش صار)', border: OutlineInputBorder()),
                ),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        final p = await _pickImagePath(fromCamera: true);
                        if (p != null) setD(() => imagePath = p);
                      },
                      icon: const Icon(Icons.photo_camera),
                      label: const Text('صورة'),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final p = await _pickImagePath();
                        if (p != null) setD(() => imagePath = p);
                      },
                      icon: const Icon(Icons.photo_library),
                      label: const Text('من المعرض'),
                    ),
                    if (imagePath.isNotEmpty) const Icon(Icons.check_circle, color: Colors.green),
                  ],
                ),
                if (err != null) Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (textCtrl.text.trim().isEmpty) {
                  setD(() => err = 'اكتب تفاصيل المشكلة.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('إرسال البلاغ'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    var image = '';
    if (imagePath.isNotEmpty) {
      try {
        final bytes = await File(imagePath).readAsBytes();
        if (bytes.length <= 850 * 1024) {
          image = base64Encode(bytes);
        } else {
          _showSnack('الصورة كبيرة، انرسل البلاغ بدونها.');
        }
      } catch (_) {}
    }
    final id = 'RPT${DateTime.now().microsecondsSinceEpoch}';
    sync.send('create_report', {
      'id': id,
      'kind': kind,
      'text': textCtrl.text.trim(),
      if (image.isNotEmpty) 'imageBase64': image,
    });
    sync.reports.insert(0, {
      'id': id,
      'kind': kind,
      'kindLabel': _reportKindLabels[kind],
      'text': textCtrl.text.trim(),
      'status': 'new',
      'reply': '',
      'date': formatFullTimestamp(DateTime.now()),
    });
    _showSnack('وصل بلاغك للإدارة ✅ تقدر تتابعه من «بلاغاتي».');
  }

  Future<void> _openMyReports() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('البلاغات تحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    await sync.pull();
    if (!mounted) return;
    await _pushThemedPage('بلاغاتي', 'حالة بلاغاتك', (setLocal) {
      if (sync.reports.isEmpty) {
        return const Center(
            child: Text('ما عندك بلاغات', style: TextStyle(color: Colors.white, fontSize: 15)));
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          for (final r in sync.reports)
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${r['kindLabel']} — ${_reportStatusLabel(r['status'])}',
                      style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                  Text('${r['date'] ?? ''}', style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 6),
                  Text('${r['text']}', style: TextStyle(color: DawadiyaColors.text)),
                  if ('${r['reply'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('رد الإدارة: ${r['reply']}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, color: DawadiyaColors.blue)),
                  ],
                ],
              ),
            ),
        ],
      );
    });
  }

  Future<void> _openReportsPage() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('البلاغات تحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    await sync.pull();
    if (!mounted) return;
    var showResolved = false;
    await _pushThemedPage('البلاغات', 'بلاغات العملاء وطلبات نسيان كلمة المرور', (setLocal) {
      final open = [for (final r in sync.reports) if (r['status'] != 'resolved') r];
      final done = [for (final r in sync.reports) if (r['status'] == 'resolved') r];
      // بلاغات انقطاع كثيرة من نفس المنطقة خلال 24 ساعة
      final since = DateTime.now().toUtc().subtract(const Duration(hours: 24));
      final outages = <String, int>{};
      for (final r in open) {
        final at = DateTime.tryParse('${r['createdAt'] ?? ''}');
        if (r['kind'] == 'outage' && at != null && at.isAfter(since)) {
          final z = '${r['zone'] ?? ''}'.isEmpty ? 'بدون منطقة' : '${r['zone']}';
          outages[z] = (outages[z] ?? 0) + 1;
        }
      }

      Future<void> update(Map<String, dynamic> r, String status) async {
        final replyCtrl = TextEditingController(text: '${r['reply'] ?? ''}');
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(status == 'resolved' ? 'تم الحل' : 'قيد العمل'),
            content: TextField(
              controller: replyCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                  labelText: 'رد للعميل (اختياري)', border: OutlineInputBorder()),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
            ],
          ),
        );
        if (ok != true) return;
        final err = await sync.sendNow('update_report',
            {'id': r['id'], 'status': status, 'reply': replyCtrl.text.trim()});
        if (err != null) {
          _showSnack(err, isError: true);
          return;
        }
        await sync.pull();
        setLocal(() {});
      }

      Future<void> tempPassword(Map<String, dynamic> r) async {
        final ctrl = TextEditingController();
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('كلمة مرور مؤقتة'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('تأكد إنك تكلم ${r['clientName']} صاحب عداد ${r['meterNumber']} '
                    '(اتصل عليه) قبل ما تعطيه كلمة مؤقتة.'),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  decoration: const InputDecoration(
                      labelText: 'الكلمة المؤقتة (4 أو أكثر)', border: OutlineInputBorder()),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
            ],
          ),
        );
        if (ok != true) return;
        final err = await sync.sendNow('reset_client_password',
            {'meterId': r['meterId'], 'tempPassword': ctrl.text.trim()});
        if (err != null) {
          _showSnack(err, isError: true);
          return;
        }
        await sync.pull();
        setLocal(() {});
        _showSnack('تم. أعطِ العميل الكلمة المؤقتة، وبيغيّرها أول ما يدخل.');
      }

      Widget card(Map<String, dynamic> r) => GlassCard(
            accent: r['status'] == 'new'
                ? DawadiyaColors.danger
                : r['status'] == 'in_progress'
                    ? DawadiyaColors.warning
                    : DawadiyaColors.success,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${r['kindLabel']} — ${_reportStatusLabel(r['status'])}',
                    style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                Text(
                    '${r['clientName']} • عداد ${r['meterNumber']} • ${r['zone'] ?? ''} ${r['square'] ?? ''}',
                    style: const TextStyle(fontSize: 12.5)),
                Text(
                    '${r['date'] ?? ''}${'${r['phone'] ?? ''}'.isEmpty ? '' : ' • ${r['phone']}'}',
                    style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 6),
                Text('${r['text']}', style: TextStyle(color: DawadiyaColors.text)),
                if ('${r['reply'] ?? ''}'.isNotEmpty)
                  Text('الرد: ${r['reply']}', style: const TextStyle(color: DawadiyaColors.blue)),
                Wrap(
                  spacing: 6,
                  children: [
                    if (r['hasImage'] == true)
                      TextButton.icon(
                        onPressed: () async {
                          final bytes = await sync.api.reportImage('${r['id']}');
                          if (!mounted) return;
                          if (bytes == null) {
                            _showSnack('ما قدرنا نجيب الصورة.', isError: true);
                            return;
                          }
                          await showDialog<void>(
                            context: context,
                            builder: (c) => AlertDialog(
                              content: Image.memory(Uint8List.fromList(bytes)),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(c), child: const Text('إغلاق'))
                              ],
                            ),
                          );
                        },
                        icon: const Icon(Icons.image),
                        label: const Text('الصورة'),
                      ),
                    if (r['kind'] == 'password' && r['status'] != 'resolved')
                      TextButton.icon(
                        onPressed: () => tempPassword(r),
                        icon: const Icon(Icons.key),
                        label: const Text('إعطاء كلمة مؤقتة'),
                      ),
                    if (r['status'] == 'new' && r['kind'] != 'password')
                      TextButton(
                          onPressed: () => update(r, 'in_progress'), child: const Text('قيد العمل')),
                    if (r['status'] != 'resolved')
                      TextButton(
                          onPressed: () => update(r, 'resolved'), child: const Text('تم الحل')),
                  ],
                ),
              ],
            ),
          );

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          for (final e in outages.entries)
            if (e.value >= 3)
              GlassCard(
                accent: DawadiyaColors.danger,
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber, color: DawadiyaColors.danger),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${e.value} بلاغات انقطاع من ${e.key} خلال 24 ساعة',
                          style: TextStyle(fontWeight: FontWeight.bold, color: DawadiyaColors.text)),
                    ),
                    TextButton(
                        onPressed: _openAnnouncementsPage, child: const Text('تنبيه العملاء')),
                  ],
                ),
              ),
          if (open.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('ما فيه بلاغات مفتوحة 🎉',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
            ),
          for (final r in open) card(r),
          if (done.isNotEmpty)
            TextButton(
              onPressed: () => setLocal(() => showResolved = !showResolved),
              child: Text(showResolved ? 'إخفاء المحلولة' : 'المحلولة (${done.length})'),
            ),
          if (showResolved)
            for (final r in done) card(r),
        ],
      );
    });
  }

  // ======================================================== ترقيم وتصدير

  Future<void> _editInvoiceStart() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('ترقيم الفواتير يحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    final ctrl = TextEditingController(text: '${_store.nextInvoiceNumber}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('ترقيم الفواتير'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('كل فاتورة تنصدر تاخذ الرقم اللي بعد آخر فاتورة، لكل المشروع. '
                'حط الرقم اللي تبي تبدأ منه (مثلاً يكمّل دفتركم الحالي).'),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                  labelText: 'رقم الفاتورة الجاية', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final err = await sync.sendNow(
        'set_invoice_start', {'start': int.tryParse(ctrl.text.trim()) ?? 0});
    if (err != null) {
      _showSnack(err, isError: true);
      return;
    }
    await sync.pull();
    if (mounted) setState(() {});
    _showSnack('تم ✅ الفاتورة الجاية رقمها ${ctrl.text.trim()}.');
  }

  Future<void> _exportExcel() async {
    try {
      final bytes = ProjectExcelExport.build(_store);
      if (bytes.isEmpty) throw StateError('empty');
      final dir = await getTemporaryDirectory();
      final now = DateTime.now();
      final name = 'حسابات-الداودية-${now.year}-${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}.xlsx';
      final f = File('${dir.path}/$name');
      await f.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([
        XFile(f.path,
            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            name: name)
      ]);
    } catch (e) {
      _showSnack('تعذّر التصدير: $e', isError: true);
    }
  }

  // ======================================================== المساعد الذكي

  Future<void> _openAssistant() async {
    final sync = _sync;
    final s = _session;
    if (sync == null || !sync.loggedIn || s == null) {
      _showSnack('المساعد يحتاج اتصال بالسيرفر.', isError: true);
      return;
    }
    final st = await sync.api.assistantStatus();
    if (!mounted) return;
    if (st.isNetworkError) {
      _showSnack('ما فيه اتصال بالسيرفر، جرّب بعد شوي.', isError: true);
      return;
    }
    if (st.body['enabled'] != true) {
      _showSnack('المساعد الذكي غير مفعّل للحين.', isError: true);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AssistantScreen(
        api: sync.api,
        isClient: s.role == UserRoleType.client,
      ),
    ));
  }

  // ======================================================== حذف (المالك)

  /// تأكيد بكلمة مرور المالك وكلمة/رقم يكتبه بيده
  Future<String?> _ownerConfirm({
    required String title,
    required String message,
    required String typeLabel,
    required String mustType,
    required String button,
  }) async {
    final typeCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String? err;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          icon: const Icon(Icons.warning_amber, color: DawadiyaColors.danger, size: 38),
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, style: const TextStyle(fontSize: 13.5)),
                const SizedBox(height: 12),
                TextField(
                  controller: typeCtrl,
                  decoration: InputDecoration(
                      labelText: typeLabel, border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'كلمة مرور المالك', border: OutlineInputBorder()),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
              onPressed: () {
                if (typeCtrl.text.trim() != mustType) {
                  setD(() => err = 'اكتب «$mustType» بالضبط.');
                  return;
                }
                if (!PasswordSecurityUtil.verifyPassword(passCtrl.text, _store.adminPassword)) {
                  setD(() => err = 'كلمة مرور المالك غير صحيحة.');
                  return;
                }
                Navigator.pop(ctx, passCtrl.text);
              },
              child: Text(button),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteMeterForever(MeterRecord m) async {
    if (!(_session?.isOwner ?? false)) return;
    final pass = await _ownerConfirm(
      title: 'حذف العداد نهائياً',
      message:
          'بيُحذف عداد ${m.meterNumber} (${m.clientName}) بكل فواتيره ومدفوعاته، وتنشال فلوسه من حسابات المشروع. '
          'تنحفظ نسخة منه في سجل العمليات.',
      typeLabel: 'اكتب رقم العداد للتأكيد',
      mustType: m.meterNumber.trim(),
      button: 'حذف نهائي',
    );
    if (pass == null) return;
    final sync = _sync;
    if (sync != null && sync.loggedIn) {
      final err = await sync.sendNow('delete_meter',
          {'meterId': m.id, 'meterNumber': m.meterNumber.trim(), 'password': pass});
      if (err != null) {
        _showSnack(err, isError: true);
        return;
      }
      await sync.pull(full: true);
    } else {
      _store.meters.removeWhere((x) => x.id == m.id);
    }
    _addLog(
      category: 'meter_archive',
      monthKey: _currentMonthLabel,
      title: 'حذف عداد نهائياً — المالك',
      details: 'حذف المالك عداد ${m.meterNumber} (${m.clientName}) نهائياً.',
      actor: 'المالك',
    );
    await _saveStore(persistOnly: true);
    if (mounted) setState(() {});
    _showSnack('انحذف العداد ${m.meterNumber} نهائياً.');
  }

  Future<void> _wipeTestData() async {
    if (!_isOwnerSession) return;
    final pass = await _ownerConfirm(
      title: 'مسح بيانات التجربة',
      message:
          'بتنحذف كل العدادات وفواتيرها ومدفوعاتها، ومصروفات الصيانة، والتنبيهات، وطلبات الشحن. '
          'تبقى الحسابات (المالك والمسؤولين والموظفين) وإعدادات المشروع. ما يتراجع.',
      typeLabel: 'اكتب كلمة «مسح» للتأكيد',
      mustType: 'مسح',
      button: 'مسح الكل',
    );
    if (pass == null) return;
    final sync = _sync;
    if (sync != null && sync.loggedIn) {
      final err = await sync.sendNow('wipe_test_data', {'confirm': 'مسح', 'password': pass});
      if (err != null) {
        _showSnack(err, isError: true);
        return;
      }
      await sync.pull(full: true);
    } else {
      _store.meters.clear();
      _store.maintenanceExpenses.clear();
      _store.depositSubmissions.clear();
    }
    _clearTestLogs();
    _addLog(
      category: 'general',
      monthKey: _currentMonthLabel,
      title: 'مسح بيانات التجربة — المالك',
      details: 'مسح المالك العدادات والمصروفات والتنبيهات.',
      actor: 'المالك',
    );
    await _saveStore(persistOnly: true);
    if (mounted) setState(() {});
    _showSnack('تم مسح بيانات التجربة ✅');
  }

  // ======================================================== تنبيه العملاء

  /// التنبيهات الشغّالة اللي تخص المستخدم الحالي
  List<Announcement> _myActiveAnnouncements() {
    final sync = _sync;
    final s = _session;
    if (sync == null || s == null) return const [];
    final now = DateTime.now().toUtc();
    return [
      for (final a in sync.announcements)
        if (a.isActiveAt(now) &&
            (s.role != UserRoleType.client ||
                s.clientMeter == null ||
                a.targetsMeter(s.clientMeter!)) &&
            (s.role != UserRoleType.staff || a.toStaff))
          a
    ];
  }

  static Color _announcementColor(String kind) => switch (kind) {
        'outage' => const Color(0xFFC62828),
        'maintenance' => const Color(0xFFEF6C00),
        _ => const Color(0xFF1565C0),
      };

  static IconData _announcementIcon(String kind) => switch (kind) {
        'outage' => Icons.report_problem,
        'maintenance' => Icons.engineering,
        _ => Icons.campaign,
      };

  List<Widget> _topBanners(SessionInfo s) {
    final out = <Widget>[];
    final u = _updater;
    if (u != null && u.hasUpdate) {
      out.add(Material(
        color: const Color(0xFF2E7D32),
        child: InkWell(
          onTap: () => _startUpdate(u.latest!),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.system_update, color: Colors.white),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('فيه تحديث جديد للتطبيق',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: Colors.white, foregroundColor: const Color(0xFF2E7D32)),
                  onPressed: () => _startUpdate(u.latest!),
                  child: const Text('تحديث'),
                ),
              ],
            ),
          ),
        ),
      ));
    }
    if (s.role != UserRoleType.admin) {
      for (final a in _myActiveAnnouncements().take(3)) {
        out.add(Material(
          color: _announcementColor(a.kind),
          child: InkWell(
            onTap: () => _showAnnouncementDialog(a),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                children: [
                  Icon(_announcementIcon(a.kind), color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('${Announcement.kindLabels[a.kind]}: ${a.title}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                  const Icon(Icons.chevron_left, color: Colors.white),
                ],
              ),
            ),
          ),
        ));
      }
    }
    return out;
  }

  Future<void> _showAnnouncementDialog(Announcement a) {
    final color = _announcementColor(a.kind);
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(_announcementIcon(a.kind), color: color, size: 40),
        title: Text(a.title, textAlign: TextAlign.center),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                    color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(20)),
                child: Text(Announcement.kindLabels[a.kind] ?? '',
                    style: TextStyle(color: color, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 12),
              Text(a.body, style: const TextStyle(fontSize: 15, height: 1.5)),
              if (DateTime.tryParse(a.until) != null) ...[
                const SizedBox(height: 10),
                Text('ينتهي: ${formatFullTimestamp(DateTime.parse(a.until).toLocal())}',
                    style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام')),
        ],
      ),
    );
  }

  /// التنبيه الشغّال يطلع لكل حساب كل مرة يفتح التطبيق أو يدخل،
  /// لين المالك أو المسؤول ينهيه
  Future<void> _maybeShowAnnouncements() async {
    final sync = _sync;
    final s = _session;
    if (sync == null || s == null || s.role == UserRoleType.admin) return;
    if (_announcementOpen || _forcedUpdateOpen || !mounted) return;
    final account = s.role == UserRoleType.client
        ? 'c:${s.clientMeter?.id ?? s.username}'
        : 's:${s.username.toLowerCase()}';
    final toShow = [
      for (final a in _myActiveAnnouncements())
        if (!_announcementsShown.contains('$account|${a.id}')) a
    ];
    if (toShow.isEmpty) return;
    _announcementOpen = true;
    try {
      for (final a in toShow) {
        if (!mounted || _session != s) break;
        _announcementsShown.add('$account|${a.id}');
        await _showAnnouncementDialog(a);
      }
    } finally {
      _announcementOpen = false;
    }
  }

  String _announcementShareText(Announcement a) =>
      '${a.kind == 'outage' ? '🔴' : a.kind == 'maintenance' ? '🟠' : '🔵'} '
      '${Announcement.kindLabels[a.kind]} — مشروع مياه الداودية\n'
      '${a.title}\n\n${a.body}'
      '${a.audience == 'all' ? '' : '\n\n(${a.audienceLabel})'}';

  Future<void> _openAnnouncementsPage() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('تنبيه العملاء يحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    await sync.pull();
    if (!mounted) return;
    await _pushThemedPage('تنبيه العملاء', 'يظهر لكل عميل يفتح التطبيق', (setLocal) {
      final now = DateTime.now().toUtc();
      final active = [for (final a in sync.announcements) if (a.isActiveAt(now)) a];
      final ended = [for (final a in sync.announcements) if (!a.isActiveAt(now)) a];
      Widget card(Announcement a, bool isActive) => GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(_announcementIcon(a.kind), color: _announcementColor(a.kind)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(a.title,
                          style: TextStyle(
                              fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(a.body, style: TextStyle(color: DawadiyaColors.text)),
                const SizedBox(height: 6),
                Text(
                  '${a.audienceLabel}${a.toStaff ? ' + الموظفين' : ''} • '
                  '${a.createdBy}${isActive ? '' : ' • انتهى'}',
                  style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                ),
                if (isActive)
                  Wrap(
                    spacing: 6,
                    children: [
                      TextButton.icon(
                        onPressed: () => Share.share(_announcementShareText(a)),
                        icon: const Icon(Icons.share),
                        label: const Text('مشاركة عبر واتساب'),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: const Text('إنهاء التنبيه'),
                              content: Text('يختفي "${a.title}" من عند العملاء الحين.'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(c, false),
                                    child: const Text('إلغاء')),
                                FilledButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: const Text('إنهاء')),
                              ],
                            ),
                          );
                          if (ok != true) return;
                          a.endedAt = DateTime.now().toUtc().toIso8601String();
                          sync.send('end_announcement', {'id': a.id});
                          setLocal(() {});
                        },
                        icon: const Icon(Icons.stop_circle_outlined, color: DawadiyaColors.danger),
                        label: const Text('إنهاء'),
                      ),
                    ],
                  ),
              ],
            ),
          );
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          FilledButton.icon(
            onPressed: () async {
              final a = await _editAnnouncement();
              if (a == null) return;
              sync.announcements.insert(0, a);
              sync.send('save_announcement', {'announcement': a.toJson()});
              setLocal(() {});
              _showSnack('تم نشر التنبيه ✅');
              if (!mounted) return;
              final share = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('ترسله في الواتساب بعد؟'),
                  content: const Text(
                      'يفتح الواتساب والرسالة جاهزة، وترسلها لقروب المشروع أو قائمة البث.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
                    FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('مشاركة')),
                  ],
                ),
              );
              if (share == true) await Share.share(_announcementShareText(a));
            },
            icon: const Icon(Icons.add_alert),
            label: const Text('تنبيه جديد'),
          ),
          const SizedBox(height: 10),
          if (active.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('ما فيه تنبيهات شغّالة.',
                  textAlign: TextAlign.center, style: TextStyle(color: DawadiyaColors.muted)),
            ),
          for (final a in active) card(a, true),
          if (ended.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('تنبيهات منتهية', style: TextStyle(color: DawadiyaColors.muted)),
            for (final a in ended.take(20)) card(a, false),
          ],
        ],
      );
    });
  }

  Future<Announcement?> _editAnnouncement() async {
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    var kind = 'outage';
    var audience = 'all';
    String? zone;
    String? square;
    var toStaff = false;
    String? err;
    final zones = _knownZones();
    return showDialog<Announcement>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final squares = zone == null ? <String>[] : _knownSquares(zone!);
          return AlertDialog(
            title: const Text('تنبيه جديد للعملاء'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'outage', label: Text('عطل')),
                      ButtonSegment(value: 'maintenance', label: Text('صيانة')),
                      ButtonSegment(value: 'info', label: Text('إعلان')),
                    ],
                    selected: {kind},
                    onSelectionChanged: (v) => setD(() => kind = v.first),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    maxLength: 120,
                    decoration: const InputDecoration(
                        labelText: 'العنوان', hintText: 'انقطاع المياه', border: OutlineInputBorder()),
                  ),
                  TextField(
                    controller: bodyCtrl,
                    maxLines: 4,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                        labelText: 'التفاصيل',
                        hintText: 'عطل في المضخة، والإصلاح المتوقع الساعة 6 مساءً',
                        border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 4),
                  const Text('لمين التنبيه؟', style: TextStyle(fontWeight: FontWeight.bold)),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'all', label: Text('الكل')),
                      ButtonSegment(value: 'zone', label: Text('منطقة')),
                      ButtonSegment(value: 'square', label: Text('مربع')),
                    ],
                    selected: {audience},
                    onSelectionChanged: (v) => setD(() => audience = v.first),
                  ),
                  if (audience != 'all') ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: zone,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'المنطقة', border: OutlineInputBorder()),
                      items: [
                        for (final z in zones) DropdownMenuItem(value: z, child: Text(z))
                      ],
                      onChanged: (v) => setD(() {
                        zone = v;
                        square = null;
                      }),
                    ),
                  ],
                  if (audience == 'square') ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: square,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'المربع', border: OutlineInputBorder()),
                      items: [
                        for (final q in squares) DropdownMenuItem(value: q, child: Text(q))
                      ],
                      onChanged: (v) => setD(() => square = v),
                    ),
                  ],
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: toStaff,
                    onChanged: (v) => setD(() => toStaff = v ?? false),
                    title: const Text('يظهر للموظفين بعد'),
                  ),
                  Text(
                    'التنبيه يطلع لكل عميل كل مرة يفتح التطبيق، لين تضغط «إنهاء».',
                    style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                  ),
                  if (err != null)
                    Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final t = titleCtrl.text.trim();
                  final b = bodyCtrl.text.trim();
                  if (t.isEmpty || b.isEmpty) {
                    setD(() => err = 'اكتب العنوان والتفاصيل.');
                    return;
                  }
                  if (audience != 'all' && zone == null) {
                    setD(() => err = 'اختر المنطقة.');
                    return;
                  }
                  if (audience == 'square' && square == null) {
                    setD(() => err = 'اختر المربع.');
                    return;
                  }
                  Navigator.pop(
                    ctx,
                    Announcement(
                      id: 'ANN${DateTime.now().microsecondsSinceEpoch}',
                      kind: kind,
                      title: t,
                      body: b,
                      audience: audience,
                      zone: audience == 'all' ? '' : zone!,
                      square: audience == 'square' ? square! : '',
                      toStaff: toStaff,
                      until: '',
                      createdAt: DateTime.now().toUtc().toIso8601String(),
                      createdBy: _actorLabel(_session!),
                    ),
                  );
                },
                child: const Text('نشر'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ======================================================== تحديث التطبيق

  Future<void> _checkForUpdate() async {
    final sync = _sync;
    if (sync == null || !sync.enabled) return;
    final u = _updater?.baseUrl == sync.baseUrl ? _updater! : AppUpdater(sync.baseUrl);
    _updater = u;
    final r = await u.check();
    if (r == null || !mounted) return;
    setState(() {});
    if (u.mustUpdate) {
      await _showForcedUpdate(r);
    } else if (u.hasUpdate && !_updatePromptShown && _session != null) {
      _updatePromptShown = true;
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.system_update, size: 38, color: Color(0xFF2E7D32)),
          title: const Text('فيه تحديث جديد'),
          content: Text(r.notes.isEmpty
              ? 'نسخة جديدة من التطبيق جاهزة. التحديث سريع وبياناتك تبقى مثل ما هي.'
              : r.notes),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تحديث')),
          ],
        ),
      );
      if (go == true) await _startUpdate(r);
    }
  }

  Future<void> _showForcedUpdate(AppReleaseInfo r) async {
    if (_forcedUpdateOpen || !mounted) return;
    _forcedUpdateOpen = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            icon: const Icon(Icons.system_update, size: 42, color: Color(0xFF2E7D32)),
            title: const Text('لازم تحدّث التطبيق'),
            content: Text(
                '${r.notes.isEmpty ? 'فيه تحديث مهم للتطبيق.' : r.notes}\n\n'
                'اضغط «تحديث»، وبعدها «تثبيت»، ثم «فتح». بياناتك تبقى مثل ما هي.'),
            actions: [
              FilledButton.icon(
                onPressed: () => _startUpdate(r),
                icon: const Icon(Icons.download),
                label: const Text('تحديث'),
              ),
            ],
          ),
        ),
      );
    } finally {
      _forcedUpdateOpen = false;
    }
  }

  Future<void> _startUpdate(AppReleaseInfo r) async {
    final u = _updater;
    if (u == null) return;
    var progress = 0.0;
    String? error;
    String? path;
    StateSetter? setD;
    var started = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        setD = set;
        if (!started) {
          started = true;
          Future(() async {
            final res = await u.download(r, onProgress: (p) => setD?.call(() => progress = p));
            path = res.path;
            error = res.error;
            if (path != null) {
              final e = await u.install(path!);
              if (e != null) error = e;
            }
            setD?.call(() {});
          });
        }
        final done = path != null && error == null;
        return PopScope(
          canPop: error != null || done,
          child: AlertDialog(
            title: Text(error != null
                ? 'ما اكتمل التحديث'
                : done
                    ? 'اضغط «تثبيت» ثم «فتح»'
                    : 'جاري تنزيل التحديث'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error == null && !done) ...[
                  LinearProgressIndicator(value: progress > 0 ? progress : null),
                  const SizedBox(height: 10),
                  Text('${(progress * 100).clamp(0, 100).toStringAsFixed(0)}%'),
                ],
                if (done)
                  const Text(
                      'فتحنا لك شاشة التثبيت. لو طلب منك «السماح من هذا المصدر» فعّله وارجع. '
                      'بعد التثبيت اضغط «فتح».'),
                if (error != null) Text(error!),
              ],
            ),
            actions: [
              if (error != null || done)
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
              if (error != null)
                FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _startUpdate(r);
                  },
                  child: const Text('حاول مرة ثانية'),
                ),
              if (done)
                FilledButton(
                  onPressed: () => u.install(path!),
                  child: const Text('فتح شاشة التثبيت'),
                ),
            ],
          ),
        );
      }),
    );
  }

  /// للمالك: النسخ الجاهزة على السيرفر، ونشرها للكل
  Future<void> _openReleasesPage() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('تحديثات التطبيق تحتاج الربط بالسيرفر.', isError: true);
      return;
    }
    var releases = <Map<String, dynamic>>[];
    var loading = true;
    final u = _updater ?? AppUpdater(sync.baseUrl);
    await u.loadCurrent();
    Future<void> load(StateSetter setLocal) async {
      final r = await sync.api.releases();
      releases = [
        for (final e in (r.body['releases'] as List?) ?? const [])
          Map<String, dynamic>.from(e as Map)
      ];
      loading = false;
      setLocal(() {});
    }

    var first = true;
    await _pushThemedPage('تحديثات التطبيق', 'نسختك: ${u.currentVersionName}', (setLocal) {
      if (first) {
        first = false;
        load(setLocal);
      }
      Future<void> act(String type, Map<String, dynamic> body) async {
        sync.send(type, body);
        await sync.flush();
        await load(setLocal);
        _checkForUpdate();
      }

      Future<void> publish(int code, bool forced) async {
        final notesCtrl = TextEditingController();
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(forced ? 'نشر إجباري' : 'نشر عادي'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(forced
                    ? 'كل اللي عنده نسخة أقدم ما يقدر يستخدم التطبيق لين يحدّث.'
                    : 'يطلع للكل شريط «فيه تحديث جديد» ويحدّثون متى ما بغوا.'),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'وش الجديد؟ (اختياري)', border: OutlineInputBorder()),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('نشر')),
            ],
          ),
        );
        if (ok != true) return;
        await act('publish_release',
            {'versionCode': code, 'forced': forced, 'notes': notesCtrl.text.trim()});
        _showSnack('تم نشر النسخة ✅');
      }

      Future<void> confirmDelete(Map<String, dynamic> r) async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('حذف نسخة ${r['versionName']}'),
            content: const Text('تنحذف من السيرفر نهائياً، وما تقدر تنشرها بعدين.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
                onPressed: () => Navigator.pop(c, true),
                child: const Text('حذف'),
              ),
            ],
          ),
        );
        if (ok == true) {
          await act('delete_release', {'versionCode': (r['versionCode'] as num).toInt()});
          _showSnack('انحذفت النسخة.');
        }
      }

      Widget releaseCard(Map<String, dynamic> r) {
        final code = (r['versionCode'] as num).toInt();
        final status = r['status'];
        final published = status == 'published';
        final archived = status == 'archived';
        return GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'نسخة ${r['versionName']}${code == u.currentVersionCode ? ' (اللي عندك)' : ''}',
                style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text),
              ),
              Text(
                published
                    ? (r['forced'] == true ? 'منشورة — إجباري 🔴' : 'منشورة — عادي 🟢')
                    : archived
                        ? 'مؤرشفة 📦'
                        : 'جاهزة، ما انتشرت',
                style: TextStyle(color: DawadiyaColors.muted),
              ),
              Text('الحجم: ${((r['size'] as num) / (1024 * 1024)).toStringAsFixed(1)} ميجا',
                  style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
              Wrap(
                spacing: 6,
                children: [
                  if (!archived && (!published || r['forced'] == true))
                    TextButton(onPressed: () => publish(code, false), child: const Text('نشر عادي')),
                  if (!archived && r['forced'] != true)
                    TextButton(onPressed: () => publish(code, true), child: const Text('نشر إجباري')),
                  if (published)
                    TextButton(
                        onPressed: () => act('unpublish_release', {'versionCode': code}),
                        child: const Text('إيقاف النشر')),
                  if (!published && !archived)
                    TextButton.icon(
                        onPressed: () => act('archive_release', {'versionCode': code}),
                        icon: const Icon(Icons.archive_outlined, size: 18),
                        label: const Text('أرشفة')),
                  if (archived)
                    TextButton.icon(
                        onPressed: () => act('unarchive_release', {'versionCode': code}),
                        icon: const Icon(Icons.unarchive_outlined, size: 18),
                        label: const Text('إرجاع')),
                  if (!published)
                    TextButton.icon(
                        onPressed: () => confirmDelete(r),
                        icon: const Icon(Icons.delete_outline,
                            size: 18, color: DawadiyaColors.danger),
                        label: const Text('حذف',
                            style: TextStyle(color: DawadiyaColors.danger))),
                ],
              ),
            ],
          ),
        );
      }

      final current = [for (final r in releases) if (r['status'] != 'archived') r];
      final archivedList = [for (final r in releases) if (r['status'] == 'archived') r];
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          if (loading) const Center(child: CircularProgressIndicator()),
          if (!loading && releases.isEmpty)
            GlassCard(
              child: Text(
                'ما فيه نسخ على السيرفر للحين. كل ما ينبني تحديث جديد، يوصل هنا «جاهز» وتقرر انت تنشره.',
                style: TextStyle(color: DawadiyaColors.text),
              ),
            ),
          for (final r in current) releaseCard(r),
          if (archivedList.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('الأرشيف (${archivedList.length})',
                style: TextStyle(color: DawadiyaColors.muted, fontWeight: FontWeight.bold)),
            for (final r in archivedList) releaseCard(r),
          ],
        ],
      );
    });
  }

  bool get _isOwnerSession =>
      _session?.role == UserRoleType.admin && _session?.adminAccount == null;

  /// للمسؤول: حالة المزامنة وزر «تحديث» بس (التشغيل والإيقاف للمالك)
  Future<void> _openSyncStatus() async {
    final sync = _sync;
    if (sync == null) return;
    var busy = false;
    String? note;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('المزامنة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(sync.enabled ? 'مربوط بالسيرفر 🟢' : 'غير مربوط 🔴',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text('آخر مزامنة: ${sync.lastSyncAt.isEmpty ? '-' : sync.lastSyncAt}'),
              Text('عمليات تنتظر الإرسال: ${sync.pending}'),
              if (sync.lastError.isNotEmpty) Text(sync.lastError),
              if (note != null) ...[
                const SizedBox(height: 6),
                Text(note!),
              ],
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
            FilledButton.icon(
              onPressed: busy || !sync.loggedIn
                  ? null
                  : () async {
                      setD(() {
                        busy = true;
                        note = 'جاري التحديث...';
                      });
                      await sync.pull(full: true);
                      setD(() {
                        busy = false;
                        note = sync.lastError.isEmpty
                            ? 'تم التحديث ✅'
                            : 'ما اكتمل التحديث: ${sync.lastError}';
                      });
                      if (mounted) setState(() {});
                    },
              icon: const Icon(Icons.refresh),
              label: const Text('تحديث'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openServerSettings() async {
    final sync = _sync;
    if (sync == null) return;
    if (!_isOwnerSession) {
      await _openSyncStatus();
      return;
    }
    final urlCtrl = TextEditingController(text: sync.baseUrl);
    bool enable = sync.enabled;
    String? status;
    bool testing = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('الربط بالسيرفر'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: enable,
                  onChanged: (v) => setD(() => enable = v),
                  title: const Text('تفعيل الربط بالسيرفر'),
                  subtitle: const Text(
                      'كل الأجهزة تشتغل على نفس البيانات، والعمليات تُحفظ في السيرفر.'),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: urlCtrl,
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'عنوان السيرفر',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: testing
                      ? null
                      : () async {
                          setD(() {
                            testing = true;
                            status = 'جاري الفحص... (أول مرة قد تأخذ دقيقة)';
                          });
                          await sync.configure(enable: sync.enabled, url: urlCtrl.text);
                          final alive = await sync.testConnection();
                          setD(() {
                            testing = false;
                            status = alive ? 'السيرفر يعمل ✅' : 'تعذّر الوصول للسيرفر ❌';
                          });
                        },
                  icon: const Icon(Icons.wifi_tethering),
                  label: const Text('فحص الاتصال'),
                ),
                if (status != null) ...[
                  const SizedBox(height: 6),
                  Text(status!, textAlign: TextAlign.center),
                ],
                if (sync.loggedIn) ...[
                  const Divider(height: 22),
                  Text('آخر مزامنة: ${sync.lastSyncAt.isEmpty ? '-' : sync.lastSyncAt}'),
                  Text('عمليات تنتظر الإرسال: ${sync.pending}'),
                  if (sync.lastError.isNotEmpty) Text(sync.lastError),
                ],
                const SizedBox(height: 10),
                Text(
                  'تنبيه: عند الربط تُستبدل بيانات هذا الجوال ببيانات السيرفر بعد تسجيل الدخول.',
                  style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                ),
              ],
            ),
          ),
          actions: [
            if (sync.loggedIn)
              TextButton(
                onPressed: () async {
                  await sync.pull(full: true);
                  if (ctx.mounted) Navigator.pop(ctx, false);
                },
                child: const Text('تحديث'),
              ),
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إغلاق')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await sync.configure(enable: enable, url: urlCtrl.text);
    if (mounted) setState(() {});
    _showSnack(enable
        ? 'تم تفعيل الربط بالسيرفر. سجّل الدخول ليتم جلب البيانات.'
        : 'تم إيقاف الربط بالسيرفر. التطبيق يعمل على بيانات الجوال.');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadStore().then((_) => _initServerSync());
    _refreshBioAccounts();
    _loadRememberedLogin();
    _lockTicker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (mounted && _store.securityLock.isLocked) {
        setState(() {});
      }
      // انتهاء جلسة المسؤول القديمة بعد 24 ساعة من دخول جلسة أحدث
      if (t.tick % 30 == 0) _checkAdminSessionExpiry();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lockTicker?.cancel();
    _sync?.dispose();
    _clientNameCtrl.dispose();
    _meterNumCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  List<String> _collectKnownMonths({bool includeNextYearAfterDecember = false}) {
    final extra = <String>[
      _selectedMonthFilter,
      _revenueSpecificMonth,
      _auditMonthFilter,
      for (final m in _store.meters) ...[
        ...m.billedMonths,
        ...m.paidMonths,
        ...m.customMonthAmounts.keys,
        ...m.monthPreviousReadings.keys,
        ...m.monthCurrentReadings.keys,
        m.createdMonth,
      ],
      for (final e in _store.maintenanceExpenses) e.monthKey,
      for (final l in _store.logs) l.monthKey,
    ];
    return availableMonthsSequence(
      maxYear: 2026,
      extraMonths: extra,
      includeNextYearAfterDecember: includeNextYearAfterDecember,
    );
  }

  Future<void> _loadStore() async {
    // البيانات محفوظة مشفّرة (وتُنقل البيانات القديمة غير المشفّرة تلقائياً)
    final raw = await SecureDataStore.read(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _store = DawadiyaStore.fromJson(decoded);
        for (final m in _store.meters) {
          m.normalizeMonthsSequence();
        }
      } catch (_) {
        _store = DawadiyaStore();
      }
      _store.ensureOwnerAndDefaultAdmin();
      // القفل الشامل القديم لم يعد مستخدماً (القفل الآن لكل حساب)
      _store.securityLock.lockedUntil = null;
      _store.securityLock.failedAttempts = 0;
    } else {
      _store.ensureOwnerAndDefaultAdmin();
      _addLog(
        category: 'general',
        monthKey: 'ديسمبر 2026',
        title: 'تهيئة نظام الداودية (2026)',
        details:
            'تم تهيئة نظام الداودية لعام 2026 مع الحفظ المحلي وإدارة المسؤول والموظفين والعملاء وسجل الرقابة.',
        actor: 'النظام',
      );
      await _saveStore(persistOnly: true);
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _saveStore({bool persistOnly = false}) async {
    for (final m in _store.meters) {
      m.normalizeMonthsSequence();
    }
    await SecureDataStore.write(_storageKey, jsonEncode(_store.toJson()));
    if (!persistOnly && mounted) {
      setState(() {});
    }
    // إرسال التعديلات غير المالية للسيرفر (إن كان الربط مفعّلاً)
    if (!persistOnly) _sync?.afterLocalSave();
  }

  /// دخول عبر السيرفر. يرجع true إذا يكمل الدخول المحلي بعده
  /// (نجح السيرفر، أو ما فيه اتصال فنكمل بالبيانات المحفوظة على الجوال).
  Future<bool> _serverLogin({
    required String type,
    required String password,
    String username = '',
    String pin = '',
    String meterNumber = '',
    String clientName = '',
    void Function(String msg)? onError,
  }) async {
    final sync = _sync;
    if (sync == null || !sync.enabled) return true;
    _showSnack('جاري الاتصال بالسيرفر...');
    final r = await sync.login(
      type: type,
      password: password,
      username: username,
      pin: pin,
      meterNumber: meterNumber,
      clientName: clientName,
    );
    if (r.offline) {
      _showSnack('لا يوجد اتصال بالسيرفر — دخول بالبيانات المحفوظة على الجوال.');
      return true;
    }
    if (r.error != null) {
      if (onError != null) {
        onError(r.error!);
      } else {
        _showSnack(r.error!, isError: true);
      }
      return false;
    }
    // نجح السيرفر: نثبّت كلمة المرور محلياً ليكمل الدخول بنفس خطوات التطبيق
    final hash = PasswordSecurityUtil.hashPassword(password);
    if (type == 'client') {
      for (final m in _store.meters) {
        if (m.meterNumber.trim() == meterNumber) m.password = hash;
      }
    } else if (type == 'staff') {
      for (final st in _store.staffAccounts) {
        if (st.username.trim().toLowerCase() == username.toLowerCase()) st.password = hash;
      }
    } else if (sync.role == 'owner') {
      _store.adminPassword = hash;
      if (pin.isNotEmpty) _store.adminTwoFactorPin = PasswordSecurityUtil.hashPassword(pin);
    } else {
      for (final a in _store.adminAccounts) {
        if (a.username.trim().toLowerCase() == username.toLowerCase()) a.password = hash;
      }
    }
    await _saveStore(persistOnly: true);
    return true;
  }

  static bool _isAdminOwnPasswordLog(AuditLogEntry e) =>
      e.category == 'password' &&
      e.title == 'تغيير كلمة المرور' &&
      (e.actor == 'المالك' || e.actor.startsWith('المسؤول'));

  /// بعد مسح بيانات التجربة: نشيل سجلات العملاء والعدادات والمحافظ
  void _clearTestLogs() {
    const meterCats = {
      'meter_add', 'meter_archive', 'meter_edit', 'meter_replace', 'payment', 'wallet_recharge'
    };
    _store.logs.removeWhere((e) =>
        meterCats.contains(e.category) ||
        _isAdminOwnPasswordLog(e) ||
        (e.category == 'password' &&
            !(e.actor == 'المالك' || e.actor.startsWith('المسؤول') || e.actor.startsWith('موظف'))));
  }

  void _addLog({
    required String category,
    required String monthKey,
    required String title,
    required String details,
    required String actor,
  }) {
    _store.logs.insert(
      0,
      AuditLogEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        category: category,
        monthKey: monthKey,
        title: title,
        details: details,
        actor: actor,
        timestamp: formatFullTimestamp(DateTime.now()),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60);
    final secs = d.inSeconds.remainder(60);
    if (hours > 0) {
      return '$hours ساعة و $mins دقيقة و $secs ثانية';
    }
    return '$mins دقيقة و $secs ثانية';
  }

  Duration _lockDurationForLevel(int level) {
    switch (level) {
      case 1:
        return const Duration(minutes: 30);
      case 2:
        return const Duration(minutes: 60);
      case 3:
        return const Duration(hours: 12);
      default:
        return const Duration(hours: 24);
    }
  }

  SecurityLockState _lockFor(String key) => _store.accountLocks
      .putIfAbsent(key.trim().toLowerCase(), () => SecurityLockState());

  String _lockedMsg(SecurityLockState l) =>
      'تم إيقاف الدخول لهذا الحساب مؤقتاً بسبب محاولات خاطئة. الوقت المتبقي: ${_formatDuration(l.remainingLock)}';

  /// محاولة فاشلة: القفل يخص هذا الحساب فقط (لا يتأثر باقي المستخدمين)
  Future<void> _recordFailedAttempt(String label, {required String key}) async {
    final lock = _lockFor(key);
    lock.failedAttempts += 1;
    if (lock.failedAttempts < 5) {
      final remaining = 5 - lock.failedAttempts;
      await _saveStore(persistOnly: true);
      _showSnack(
        'بيانات الدخول غير صحيحة. متبقي $remaining محاولات قبل إيقاف الدخول لهذا الحساب مؤقتاً.',
        isError: true,
      );
    } else {
      lock.escalationLevel = (lock.escalationLevel + 1).clamp(1, 4);
      final dur = _lockDurationForLevel(lock.escalationLevel);
      lock.lockedUntil = DateTime.now().add(dur);
      lock.failedAttempts = 0;
      _addSecurityEvent(
        eventType: 'إيقاف مؤقت لحساب',
        description:
            'تجاوز المحاولات الخاطئة للحساب "$label" (المستوى ${lock.escalationLevel})، وأوقف الدخول له ${_formatDuration(dur)}.',
      );
      await _saveStore(persistOnly: true);
      _showSnack(_lockedMsg(lock), isError: true);
    }
  }

  Future<void> _handleCustomerLogin() async {
    final cName = _clientNameCtrl.text.trim();
    final mNum = _meterNumCtrl.text.trim();
    final p = _passCtrl.text;

    if (cName.isEmpty || mNum.isEmpty || p.isEmpty) {
      _showSnack('يرجى إدخال اسم العميل، رقم العداد، وكلمة المرور.',
          isError: true);
      return;
    }
    final lock = _lockFor('c:$mNum');
    if (lock.isLocked) {
      _showSnack(_lockedMsg(lock), isError: true);
      return;
    }
    if (!await _serverLogin(
        type: 'client', password: p, meterNumber: mNum, clientName: cName)) {
      return;
    }
    _lastLoginPassword = p;

    MeterRecord? matchedMeter;
    for (final m in _store.meters) {
      if (m.meterNumber.trim() == mNum &&
          m.clientName.trim() == cName &&
          PasswordSecurityUtil.verifyPassword(p, m.password)) {
        matchedMeter = m;
        break;
      }
    }

    if (matchedMeter == null) {
      await _recordFailedAttempt('عميل: $cName / $mNum', key: 'c:$mNum');
      return;
    }

    lock.failedAttempts = 0;
    lock.escalationLevel = 0;
    lock.lockedUntil = null;
    // ترقية كلمة المرور القديمة (نص أو تشفير قديم) إلى التشفير الحالي القوي
    if (PasswordSecurityUtil.needsUpgrade(matchedMeter.password)) {
      matchedMeter.password = PasswordSecurityUtil.hashPassword(p);
    }
    await _saveStore(persistOnly: true);
    await _persistRememberedLogin(cName, mNum);

    final session = SessionInfo(
      role: UserRoleType.client,
      displayName: matchedMeter.clientName,
      username: matchedMeter.meterUsername,
      clientMeter: matchedMeter,
    );

    if (_changePassAfterAuth) {
      final newPass = await _promptNewPassword(session.displayName);
      if (newPass != null &&
          newPass != p &&
          clientPasswordProblem(newPass,
                  meterNumber: matchedMeter.meterNumber, phone: matchedMeter.phone) ==
              null) {
        matchedMeter.password = PasswordSecurityUtil.hashPassword(newPass);
        matchedMeter.passwordChanged = true;
        _sync?.send('change_password', {'oldPassword': p, 'newPassword': newPass});
        _addLog(
          category: 'password',
          monthKey: _selectedMonthFilter,
          title: 'تغيير كلمة المرور بعد التحقق',
          details:
              'قام العميل (${matchedMeter.clientName} - عداد ${matchedMeter.meterNumber}) بتغيير كلمة المرور وحفظها.',
          actor: matchedMeter.clientName,
        );
        await _saveStore();
      }
    }

    _passCtrl.clear();
    setState(() {
      _session = session;
      _focusedMeter = null;
      _lastBackPressAt = null;
      _navIndex = 0;
    });

    _showSnack('مرحبا ${session.displayName} ${utcGreeting()}');

    await _enforcePasswordChange();
  }

  void _addSecurityEvent({
    required String eventType,
    required String description,
    String deviceInfo = 'الجهاز الحالي (Android)',
  }) {
    _store.securityEvents.insert(
      0,
      SecurityEventLog(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        eventType: eventType,
        description: description,
        deviceInfo: deviceInfo,
        timestamp: formatFullTimestamp(DateTime.now()),
      ),
    );
  }

  Future<bool> _verifyAdminIdentityDialog(
      {String reason = 'تأكيد هوية المسؤول'}) async {
    final passCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.verified_user, color: DawadiyaColors.text),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  reason,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'لأمان حساب المسؤول، يرجى إدخال كلمة المرور الحالية للمتابعة.',
                style: TextStyle(fontSize: 13, color: DawadiyaColors.text),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة مرور المسؤول الحالية',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_store.adminTwoFactorEnabled) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'رمز التحقق بخطوتين (2FA)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(
                  err!,
                  style: const TextStyle(
                    color: Color(0xFFB3261E),
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final passOk = PasswordSecurityUtil.verifyPassword(
                  passCtrl.text,
                  _store.adminPassword,
                );
                final pinOk = !_store.adminTwoFactorEnabled ||
                    PasswordSecurityUtil.verifyPassword(
                        pinCtrl.text.trim(), _store.adminTwoFactorPin);
                if (!passOk || !pinOk) {
                  setLocal(() {
                    err = !passOk
                        ? 'كلمة مرور المسؤول غير صحيحة.'
                        : 'رمز التحقق بخطوتين (2FA) غير صحيح.';
                  });
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('تأكيد الهوية'),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  Future<void> _openEmployeeSwipeLogin({String prefillUser = '', String prefillPass = ''}) async {
    await _loadStore();
    if (!mounted) return;

    if (_store.securityLock.isLocked) {
      _showSnack(
        'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final userCtrl = TextEditingController(text: prefillUser);
    final passCtrl = TextEditingController(text: prefillPass);
    String? errorMsg;
    bool submitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isLockedNow = _store.securityLock.isLocked;
          return Padding(
            padding: EdgeInsets.only(
              left: 18,
              right: 18,
              top: 18,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.badge_outlined, color: Color(0xFF0E6BA8)),
                    SizedBox(width: 8),
                    Text(
                      'دخول الموظف (محصّل)',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: DawadiyaColors.text,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'أدخل اسم المستخدم (عربي أو إنجليزي أو كلاهما مع أرقام ورموز) وكلمة المرور.',
                  style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
                ),
                const SizedBox(height: 14),
                if (isLockedNow)
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: DawadiyaColors.tint(const Color(0xFFFFEDEA)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFB3261E)),
                    ),
                    child: Text(
                      'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
                      style: const TextStyle(
                        color: Color(0xFFB3261E),
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                TextField(
                  controller: userCtrl,
                  enabled: !isLockedNow,
                  decoration: const InputDecoration(
                    labelText: 'اسم المستخدم',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  enabled: !isLockedNow,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور',
                    prefixIcon: Icon(Icons.lock_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorMsg!,
                    style: const TextStyle(
                      color: Color(0xFFB3261E),
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: (submitting || isLockedNow)
                      ? null
                      : () async {
                          setLocal(() {
                            submitting = true;
                            errorMsg = null;
                          });
                          await _loadStore();
                          final u = userCtrl.text.trim();
                          final p = passCtrl.text;
                          _lastLoginPassword = p;
                          final sLock = _lockFor('s:$u');
                          if (sLock.isLocked) {
                            setLocal(() {
                              submitting = false;
                              errorMsg = _lockedMsg(sLock);
                            });
                            return;
                          }

                          if (!isValidMultilingualUsername(u) || p.isEmpty) {
                            setLocal(() {
                              submitting = false;
                              errorMsg = 'يرجى إدخال اسم مستخدم صحيح وكلمة المرور.';
                            });
                            return;
                          }
                          if (!await _serverLogin(
                              type: 'staff',
                              password: p,
                              username: u,
                              onError: (m) => setLocal(() {
                                    submitting = false;
                                    errorMsg = m;
                                  }))) {
                            return;
                          }

                          StaffAccount? matchedStaff;
                          for (final st in _store.staffAccounts) {
                            if (st.username.trim() == u &&
                                PasswordSecurityUtil.verifyPassword(
                                    p, st.password)) {
                              matchedStaff = st;
                              break;
                            }
                          }

                          if (matchedStaff == null) {
                            await _recordFailedAttempt('موظف: $u', key: 's:$u');
                            setLocal(() {
                              submitting = false;
                              errorMsg = sLock.isLocked
                                  ? _lockedMsg(sLock)
                                  : 'بيانات دخول الموظف غير صحيحة أو غير مسجلة.';
                            });
                            return;
                          }

                          if (!matchedStaff.isActive) {
                            setLocal(() {
                              submitting = false;
                              errorMsg =
                                  'تم إيقاف حساب هذا الموظف مؤقتاً من قبل المسؤول.';
                            });
                            return;
                          }

                          sLock.failedAttempts = 0;
                          sLock.escalationLevel = 0;
                          sLock.lockedUntil = null;
                          if (PasswordSecurityUtil.needsUpgrade(matchedStaff.password)) {
                            matchedStaff.password = PasswordSecurityUtil.hashPassword(p);
                          }
                          _addLog(
                            category: 'staff_ops',
                            monthKey: _selectedMonthFilter,
                            title: 'تسجيل دخول موظف (محصّل)',
                            details:
                                'دخول الموظف: ${matchedStaff.name} (${matchedStaff.username}) بوظيفة محصّل.',
                            actor: 'موظف: ${matchedStaff.name}',
                          );
                          await _saveStore(persistOnly: true);

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (!mounted) return;
                          setState(() {
                            _session = SessionInfo(
                              role: UserRoleType.staff,
                              displayName: matchedStaff!.name.trim().isNotEmpty
                                  ? matchedStaff.name.trim()
                                  : matchedStaff.username.trim(),
                              username: matchedStaff.username.trim(),
                              staffAccount: matchedStaff,
                            );
                            _focusedMeter = null;
                            _lastBackPressAt = null;
                            _navIndex = 0;
                          });
                          _showSnack(
                            'مرحبا ${_session!.displayName} (محصّل) ${utcGreeting()}',
                          );
                          await _enforcePasswordChange();
                        },
                  icon: const Icon(Icons.login),
                  label: const Text('دخول إلى واجهة الموظف'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openAdminLoginSheet({String prefillUser = '', String prefillPass = ''}) async {
    await _loadStore();
    if (!mounted) return;

    if (_store.securityLock.isLocked) {
      _showSnack(
        'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final userCtrl = TextEditingController(text: prefillUser);
    final passCtrl = TextEditingController(text: prefillPass);
    final twoFactorCtrl = TextEditingController();
    String? errMsg;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isLockedNow = _store.securityLock.isLocked;
          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.admin_panel_settings, color: DawadiyaColors.text),
                SizedBox(width: 8),
                Text('دخول المسؤول'),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isLockedNow)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        'تم حظر جميع محاولات الدخول مؤقتاً. المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
                        style: const TextStyle(
                          color: Color(0xFFB3261E),
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  TextField(
                    controller: userCtrl,
                    enabled: !isLockedNow,
                    decoration: const InputDecoration(
                      labelText: 'اسم المستخدم الخاص بالمسؤول',
                      hintText: 'يدعم العربية والإنجليزية والأرقام و @ # _ -',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    enabled: !isLockedNow,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'كلمة المرور الخاصة بالمسؤول',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_store.adminTwoFactorEnabled) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: twoFactorCtrl,
                      enabled: !isLockedNow,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'رمز التحقق بخطوتين (2FA)',
                        prefixIcon: Icon(Icons.phonelink_lock),
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  if (errMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errMsg!,
                      style: const TextStyle(
                        color: Color(0xFFB3261E),
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: isLockedNow
                    ? null
                    : () async {
                        final u = userCtrl.text.trim();
                        final p = passCtrl.text;
                        _lastLoginPassword = p;
                        final aLock = _lockFor('a:$u');
                        if (aLock.isLocked) {
                          setLocal(() => errMsg = _lockedMsg(aLock));
                          return;
                        }
                        if (!await _serverLogin(
                            type: 'admin',
                            password: p,
                            username: u,
                            pin: twoFactorCtrl.text.trim(),
                            onError: (m) => setLocal(() => errMsg = m))) {
                          return;
                        }
                        // المالك: الحساب الأساسي. المسؤولون: من قائمة المالك.
                        AdminAccount? matchedAdmin;
                        for (final a in _store.adminAccounts) {
                          if (a.isActive &&
                              a.username.trim().toLowerCase() == u.toLowerCase() &&
                              PasswordSecurityUtil.verifyPassword(p, a.password)) {
                            matchedAdmin = a;
                            break;
                          }
                        }
                        final ownerUser = matchedAdmin == null &&
                            u == _store.adminUsername.trim();
                        final ownerPass = ownerUser &&
                            PasswordSecurityUtil.verifyPassword(
                                p, _store.adminPassword);
                        final usernameMatch = ownerUser || matchedAdmin != null;
                        final passwordMatch = ownerPass || matchedAdmin != null;
                        final twoFactorMatch = matchedAdmin != null ||
                            !_store.adminTwoFactorEnabled ||
                            PasswordSecurityUtil.verifyPassword(
                                twoFactorCtrl.text.trim(), _store.adminTwoFactorPin);

                        if (usernameMatch && passwordMatch && twoFactorMatch) {
                          aLock.failedAttempts = 0;
                          aLock.escalationLevel = 0;
                          aLock.lockedUntil = null;
                          if (matchedAdmin != null &&
                              PasswordSecurityUtil.needsUpgrade(matchedAdmin.password)) {
                            matchedAdmin.password = PasswordSecurityUtil.hashPassword(p);
                          } else if (matchedAdmin == null &&
                              PasswordSecurityUtil.needsUpgrade(_store.adminPassword)) {
                            _store.adminPassword = PasswordSecurityUtil.hashPassword(p);
                          }
                          final now = DateTime.now();
                          final nowStr = formatFullTimestamp(now);
                          final account = matchedAdmin?.username ?? _store.adminUsername;
                          final displayName = matchedAdmin?.name ?? _store.adminDisplayName;
                          // قاعدة الجلستين: الجلسات الأقدم لنفس الحساب لا تُطرد فوراً،
                          // وتنتهي بعد 24 ساعة من دخول هذه الجلسة الجديدة.
                          for (final old in _store.adminSessions) {
                            if (old.isActive &&
                                (old.account.isEmpty ? account == _store.adminUsername : old.account == account) &&
                                old.endsAt.isEmpty) {
                              old.endsAt = now.add(const Duration(hours: 24)).toIso8601String();
                            }
                          }
                          final newSessionId =
                              'ADM-${now.microsecondsSinceEpoch}';
                          _store.adminSessions.insert(
                            0,
                            AdminLoginSession(
                              sessionId: newSessionId,
                              deviceLabel: 'جوال Android',
                              loginTime: nowStr,
                              lastActivity: nowStr,
                              isActive: true,
                              account: account,
                            ),
                          );
                          if (_store.adminSessions.length > 50) {
                            _store.adminSessions.removeRange(50, _store.adminSessions.length);
                          }
                          _addSecurityEvent(
                            eventType: 'تسجيل دخول ناجح',
                            description:
                                'تسجيل دخول ${matchedAdmin == null ? 'المالك' : 'المسؤول ${matchedAdmin.name}'} ($account).',
                          );
                          await _saveStore(persistOnly: true);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (!mounted) return;
                          setState(() {
                            _session = SessionInfo(
                              role: UserRoleType.admin,
                              displayName: displayName,
                              username: account,
                              sessionId: newSessionId,
                              adminAccount: matchedAdmin,
                            );
                            _focusedMeter = null;
                            _lastBackPressAt = null;
                            _adminActiveModule = 'dashboard';
                            _navIndex = 0;
                          });
                          _showSnack('مرحبا $displayName ${utcGreeting()}');
                          await _enforcePasswordChange();
                          if (matchedAdmin == null && _store.backupOverdue) {
                            Future.delayed(const Duration(seconds: 3), () {
                              if (mounted) {
                                _showSnack(
                                    'تذكير: مر أسبوع أو أكثر بدون نسخة احتياطية. خذ نسخة من الإعدادات ← الخصوصية والأمان.');
                              }
                            });
                          }
                        } else {
                          _addSecurityEvent(
                            eventType: 'محاولة دخول فاشلة',
                            description:
                                'محاولة دخول فاشلة لحساب المسؤول باسم: "$u".',
                          );
                          await _recordFailedAttempt('مسؤول: $u', key: 'a:$u');
                          setLocal(() {
                            if (aLock.isLocked) {
                              errMsg = _lockedMsg(aLock);
                            } else if (usernameMatch &&
                                passwordMatch &&
                                !twoFactorMatch) {
                              errMsg = 'رمز التحقق بخطوتين (2FA) غير صحيح.';
                            } else {
                              errMsg =
                                  'اسم المستخدم أو كلمة المرور الخاصة بالمسؤول غير صحيحة.';
                            }
                          });
                        }
                      },
                child: const Text('دخول المسؤول'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openForgotPasswordEmailDialog() async {
    if (_serverMode) {
      await _openForgotPasswordServer();
      return;
    }
    if (_store.securityLock.isLocked) {
      _showSnack(
        'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final accountCtrl = TextEditingController(text: _meterNumCtrl.text.trim());
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل كلمة المرور عبر البريد الإلكتروني'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: accountCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم المستخدم أو رقم العداد',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني المسجل للعميل',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'رقم الجوال المسجل (للتحقق)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newPassCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور الجديدة',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final acc = accountCtrl.text.trim();
              final mail = emailCtrl.text.trim().toLowerCase();
              final np = newPassCtrl.text.trim();
              if (acc.isEmpty || mail.isEmpty || np.isEmpty) {
                _showSnack(
                  'أدخل اسم المستخدم/العداد، البريد الإلكتروني، وكلمة المرور الجديدة.',
                  isError: true,
                );
                return;
              }
              final fLock = _lockFor('f:$acc');
              if (fLock.isLocked) {
                _showSnack(_lockedMsg(fLock), isError: true);
                return;
              }
              final phone = phoneCtrl.text.trim();
              MeterRecord? target;
              for (final m in _store.meters) {
                final idMatch = m.meterUsername == acc || m.meterNumber == acc;
                final mailMatch = m.email.trim().isNotEmpty &&
                    m.email.trim().toLowerCase() == mail;
                // إذا كان للعميل رقم جوال مسجل فيجب أن يطابق (تحقق إضافي)
                final phoneMatch = m.phone.trim().isEmpty || m.phone.trim() == phone;
                if (idMatch && mailMatch && phoneMatch) {
                  target = m;
                  break;
                }
              }
              if (target == null) {
                await _recordFailedAttempt('استعادة كلمة مرور: $acc', key: 'f:$acc');
                _showSnack(
                  'البيانات غير مطابقة لحساب مسجل (رقم العداد، البريد، والجوال).',
                  isError: true,
                );
                return;
              }
              final rule = clientPasswordProblem(np,
                  meterNumber: target.meterNumber, phone: target.phone);
              if (rule != null) {
                _showSnack(rule, isError: true);
                return;
              }
              target.password = PasswordSecurityUtil.hashPassword(np);
              target.passwordChanged = true;
              _addLog(
                category: 'password',
                monthKey: _selectedMonthFilter,
                title: 'تعديل كلمة المرور عبر البريد الإلكتروني',
                details:
                    'تم تحديث كلمة مرور العميل (${target.clientName} - عداد ${target.meterNumber}) عبر البريد الإلكتروني (${target.email}).',
                actor: target.clientName,
              );
              await _saveStore();
              if (mounted) Navigator.pop(ctx);
              _showSnack(
                'تم تعديل كلمة المرور بنجاح عبر البريد الإلكتروني. يمكنك تسجيل الدخول الآن.',
              );
            },
            child: const Text('تحديث كلمة المرور'),
          ),
        ],
      ),
    );
  }

  Future<String?> _promptNewPassword(String userLabel) async {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('تغيير كلمة المرور — $userLabel'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'كلمة المرور الجديدة',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  void _openMeterMonthsHistoryDialog(MeterRecord meter,
      {bool allowInvoiceOpen = true}) {
    final sortedMonths = MeterRecord.sortMonthsChronologically(
      {
        ...meter.billedMonths,
        ...meter.customMonthAmounts.keys,
        ...meter.paidMonths
      }.toList(),
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.history_edu, color: DawadiyaColors.text),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'سجل الفواتير والأشهر — عداد ${meter.meterNumber}',
                style: const TextStyle(
                    fontSize: 15.5, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 650,
          child: sortedMonths.isEmpty
              ? const Text('لا توجد فواتير أو أشهر مسجلة لهذا العداد بعد.')
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: DawadiyaColors.tint(const Color(0xFFEAF2F8)),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'العميل: ${meter.clientName} | إجمالي الفواتير: ${meter.totalBilledAmount.toStringAsFixed(2)} ر.ي | المسدد: ${meter.totalPaidAmount.toStringAsFixed(2)} ر.ي | المتبقي: ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي',
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      ...sortedMonths.map((m) {
                        final entry = meter.historyEntryForMonth(
                            m, _store.defaultUnitPrice);
                        final bool paid = entry['isPaid'] as bool;
                        final double prevR = entry['previousReading'] as double;
                        final double currR = entry['currentReading'] as double;
                        final double consR = entry['consumption'] as double;
                        final double amtR = entry['amount'] as double;
                        final String noteR = entry['note'] as String;

                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          color: paid
                              ? DawadiyaColors.tint(const Color(0xFFF3FBF5))
                              : DawadiyaColors.tint(const Color(0xFFFFFBF4)),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'شهر الفاتورة: $m',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: DawadiyaColors.text,
                                      ),
                                    ),
                                    Chip(
                                      label: Text(paid ? 'مسدد' : 'غير مسدد'),
                                      backgroundColor: paid
                                          ? Colors.green.withOpacity(0.16)
                                          : Colors.orange.withOpacity(0.20),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'القراءة السابقة: ${prevR.toStringAsFixed(2)} | القراءة الحالية: ${currR.toStringAsFixed(2)} | الاستهلاك: ${consR.toStringAsFixed(2)} م³',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                Text(
                                  'قيمة الفاتورة: ${amtR.toStringAsFixed(2)} ر.ي | تاريخ التسجيل/الاعتماد: ${meter.createdAt}',
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600),
                                ),
                                if (noteR.isNotEmpty)
                                  Text(
                                    'ملاحظة الشهر: $noteR',
                                    style: TextStyle(
                                        fontSize: 12, color: DawadiyaColors.text),
                                  ),
                                if (allowInvoiceOpen) ...[
                                  const SizedBox(height: 6),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        _openOfficialInvoiceDialog(meter, m);
                                      },
                                      icon: const Icon(Icons.receipt_long,
                                          size: 16),
                                      label:
                                          const Text('عرض الفاتورة الرسمية'),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  final ImagePicker _imagePicker = ImagePicker();

  Future<String?> _pickImagePath({bool fromCamera = false}) async {
    try {
      final XFile? picked = await _imagePicker.pickImage(
        source: fromCamera ? ImageSource.camera : ImageSource.gallery,
        // ضغط الصورة: واضحة للقراءة وخفيفة للرفع للسيرفر
        imageQuality: 75,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (picked == null) return null;
      return picked.path;
    } catch (e) {
      _showSnack('تعذر الوصول إلى الصور أو الكاميرا: $e', isError: true);
      return null;
    }
  }

  void _openFullImagePreview(String title, String imagePath) {
    final file = File(imagePath);
    final exists = imagePath.trim().isNotEmpty && file.existsSync();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: 520,
          child: exists
              ? InteractiveViewer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      file,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('تعذر عرض الصورة المحددة.'),
                      ),
                    ),
                  ),
                )
              : const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'ملف الصورة غير متوفر على هذا الجهاز حالياً.',
                    textAlign: TextAlign.center,
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  Widget _buildImageStrip({
    required String label,
    required List<String> imagePaths,
    required void Function(int index) onRemove,
  }) {
    if (imagePaths.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(
          'لا توجد $label مرفقة بعد.',
          style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: List.generate(imagePaths.length, (idx) {
          final path = imagePaths[idx];
          final file = File(path);
          final exists = path.trim().isNotEmpty && file.existsSync();
          return Stack(
            children: [
              InkWell(
                onTap: () => _openFullImagePreview('$label (${idx + 1})', path),
                child: Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    color: DawadiyaColors.tint(const Color(0xFFF0F6FC)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF0E6BA8).withOpacity(0.4)),
                  ),
                  child: exists
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Image.file(
                            file,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.broken_image_outlined,
                              color: DawadiyaColors.muted,
                            ),
                          ),
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.image_not_supported_outlined,
                                size: 20, color: DawadiyaColors.muted),
                            const SizedBox(height: 2),
                            Text(
                              path.split('/').last.split('\\').last,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 9.5),
                            ),
                          ],
                        ),
                ),
              ),
              Positioned(
                top: 2,
                left: 2,
                child: InkWell(
                  onTap: () => onRemove(idx),
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Color(0xFFB3261E),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close,
                      size: 13,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor:
            isError ? const Color(0xFFB3261E) : const Color(0xFF0E6BA8),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// سجل يخص المالك (دخول، خروج، عمليات): ما يظهر للمسؤولين
  bool _isOwnerTrace(String actor, String text) {
    final a = actor.trim();
    if (a == 'المالك' || a.startsWith('المالك:') || a.startsWith('المالك ')) return true;
    return text.contains('المالك') &&
        (text.contains('دخول') || text.contains('خروج') || text.contains('جلسة'));
  }

  String _actorLabel(SessionInfo session) {
    if (session.role == UserRoleType.admin) {
      return session.isOwner ? 'المالك' : 'المسؤول: ${session.displayName}';
    }
    return 'موظف: ${session.displayName}';
  }

  AdminLoginSession? _currentAdminSessionRecord() {
    final s = _session;
    if (s == null || s.role != UserRoleType.admin) return null;
    for (final r in _store.adminSessions) {
      if (r.sessionId == s.sessionId) return r;
    }
    return null;
  }

  Future<void> _checkAdminSessionExpiry() async {
    final rec = _currentAdminSessionRecord();
    if (rec == null) return;
    final ends = DateTime.tryParse(rec.endsAt);
    final ended = !rec.isActive || (ends != null && DateTime.now().isAfter(ends));
    if (!ended) return;
    rec.isActive = false;
    _addSecurityEvent(
      eventType: 'انتهاء جلسة',
      description: 'انتهت جلسة (${rec.account}) لوجود جلسة أحدث منذ 24 ساعة أو إنهائها يدوياً.',
    );
    await _logout();
    _showSnack('انتهت جلستك على هذا الجهاز. سجّل الدخول من جديد.', isError: true);
  }

  Future<void> _logout() async {
    _clientTab = 0;
    _staffTab = 1;
    _invoiceFilter = 'all';
    final current = _session;
    if (current != null && current.role == UserRoleType.admin) {
      for (final s in _store.adminSessions) {
        if (s.sessionId == current.sessionId) {
          s.isActive = false;
          s.lastActivity = formatFullTimestamp(DateTime.now());
        }
      }
      // الدخول والخروج يُحفظان في السجل الأمني فقط (لا يظهران في الرقابة)
      _addSecurityEvent(
        eventType: 'تسجيل خروج',
        description: 'تم تسجيل خروج (${current.username}) من الجلسة.',
      );
      await _saveStore(persistOnly: true);
    } else if (current != null && current.role == UserRoleType.staff) {
      _addLog(
        category: 'staff_ops',
        monthKey: _selectedMonthFilter,
        title: 'تسجيل خروج موظف',
        details: 'قام الموظف (${current.displayName}) بتسجيل الخروج.',
        actor: 'موظف: ${current.displayName}',
      );
      await _saveStore(persistOnly: true);
    }
    await _sync?.logout();
    if (!mounted) return;
    setState(() {
      _session = null;
      _focusedMeter = null;
      _lastBackPressAt = null;
      _adminActiveModule = 'dashboard';
      _navIndex = 0;
      _passCtrl.clear();
    });
  }

  Future<void> _handleBackNavigation() async {
    if (_session == null) return;

    if (_focusedMeter != null) {
      setState(() {
        _focusedMeter = null;
        _lastBackPressAt = null;
      });
      return;
    }

    final now = DateTime.now();
    if (_lastBackPressAt != null &&
        now.difference(_lastBackPressAt!) <= const Duration(seconds: 2)) {
      _lastBackPressAt = null;
      await _logout();
    } else {
      _lastBackPressAt = now;
      _showSnack('اضغط مرة أخرى على زر الرجوع لتسجيل الخروج من الحساب.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: RoyalBackground(
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    return PopScope(
      canPop: _session == null,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _handleBackNavigation();
      },
      child: SafeArea(
        top: true,
        bottom: false,
        child: Column(
          children: [
            // الآية تظهر في صفحة تسجيل الدخول فقط
            if (_session == null)
              const QuranMarqueeBanner(
              text:
                  'تعالى: ﴿وَجَعَلْنَا مِنَ الْمَاءِ كُلَّ شَيْءٍ حَيٍّ أَفَلَا يُؤْمِنُونَ﴾',
            ),
            Expanded(
              child: _session == null
                  ? _buildLoginScaffold()
                  : _buildMainScaffold(),
            ),
          ],
        ),
      ),
    );
  }

  // "تذكرني": يحفظ اسم العميل ورقم العداد فقط (كلمة المرور لا تُحفظ أبداً)
  Future<void> _loadRememberedLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_kRememberName);
    final meter = prefs.getString(_kRememberMeter);
    if (!mounted) return;
    if (name != null && meter != null) {
      setState(() {
        _rememberMe = true;
        _clientNameCtrl.text = name;
        _meterNumCtrl.text = meter;
      });
    }
  }

  Future<void> _persistRememberedLogin(String name, String meter) async {
    final prefs = await SharedPreferences.getInstance();
    if (_rememberMe) {
      await prefs.setString(_kRememberName, name);
      await prefs.setString(_kRememberMeter, meter);
    } else {
      await prefs.remove(_kRememberName);
      await prefs.remove(_kRememberMeter);
    }
  }

  Widget _buildLoginScaffold() {
    final isLocked = _store.securityLock.isLocked;
    const fieldStyle = TextStyle(color: Colors.white, fontSize: 16);
    return Scaffold(
      backgroundColor: DawadiyaColors.navy,
      body: WaterBackground(
        child: SafeArea(
          child: Column(
            children: [
              // شريط ثابت للأزرار العلوية حتى لا يتداخل مع الشعار عند التمرير
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(
                  color: DawadiyaColors.navy,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.25),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    GlassChipButton(
                      label: 'دخول الموظف',
                      icon: Icons.person,
                      onPressed: isLocked ? null : _openEmployeeSwipeLogin,
                    ),
                    const Spacer(),
                    GlassChipButton(
                      label: 'دخول المسؤول',
                      icon: Icons.verified_user,
                      onPressed: isLocked ? null : _openAdminLoginSheet,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Center(child: DawadiyaLogo(size: 110)),
                          const SizedBox(height: 26),
                          if (isLocked)
                            Container(
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(bottom: 14),
                              decoration: BoxDecoration(
                                color: DawadiyaColors.dangerBg,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                'تم إيقاف محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
                                style: TextStyle(
                                  color: DawadiyaColors.dangerText,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          TextField(
                            controller: _clientNameCtrl,
                            enabled: !isLocked,
                            style: fieldStyle,
                            textInputAction: TextInputAction.next,
                            decoration: pillField('اسم العميل', Icons.person),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _meterNumCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            enabled: !isLocked,
                            style: fieldStyle,
                            textInputAction: TextInputAction.next,
                            decoration: pillField('رقم العداد', Icons.speed),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _passCtrl,
                            enabled: !isLocked,
                            obscureText: true,
                            style: fieldStyle,
                            onSubmitted: (_) =>
                                isLocked ? null : _handleCustomerLogin(),
                            decoration: pillField('كلمة المرور', Icons.lock),
                          ),
                          const SizedBox(height: 6),
                          Theme(
                            data: Theme.of(context).copyWith(
                              unselectedWidgetColor: Colors.white70,
                            ),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Checkbox(
                                      value: _rememberMe,
                                      side: const BorderSide(
                                          color: Colors.white70),
                                      onChanged: isLocked
                                          ? null
                                          : (v) => setState(
                                              () => _rememberMe = v ?? false),
                                    ),
                                    const Text('تذكرني',
                                        style: TextStyle(color: Colors.white)),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Checkbox(
                                      value: _changePassAfterAuth,
                                      side: const BorderSide(
                                          color: Colors.white70),
                                      onChanged: isLocked
                                          ? null
                                          : (v) => setState(() =>
                                              _changePassAfterAuth = v ?? false),
                                    ),
                                    const Text('تغيير كلمة المرور بعد الدخول',
                                        style: TextStyle(
                                            color: Colors.white, fontSize: 13)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          PrimaryPillButton(
                            label: 'تسجيل الدخول',
                            icon: Icons.login,
                            onPressed: isLocked ? null : _handleCustomerLogin,
                          ),
                          if (_bioAccounts.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white70),
                                shape: const StadiumBorder(),
                                minimumSize: const Size.fromHeight(46),
                              ),
                              onPressed: isLocked ? null : _loginWithBiometric,
                              icon: const Icon(Icons.fingerprint),
                              label: const Text('الدخول بالبصمة'),
                            ),
                          ],
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed:
                                isLocked ? null : _openForgotPasswordEmailDialog,
                            child: const Text(
                              'نسيت كلمة المرور؟',
                              style: TextStyle(
                                  color: Color(0xFFBBDEFB),
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Center(
                            child: GlassChipButton(
                              label: 'الدعم الفني وواتساب',
                              icon: Icons.support_agent,
                              onPressed: _openSupportDialog,
                            ),
                          ),
                          if (_serverMode) ...[
                            const SizedBox(height: 8),
                            const Center(
                              child: Text('مربوط بالسيرفر 🟢',
                                  style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                            ),
                          ],
                          const SizedBox(height: 22),
                          const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.verified_user_outlined,
                                  color: Colors.white70, size: 18),
                              SizedBox(width: 6),
                              Text('بياناتك آمنة معنا',
                                  style: TextStyle(color: Colors.white70)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSupportDialog() {
    final cfg = _store.supportConfig;
    MeterRecord? matchedByPhone;
    if (_session?.role == UserRoleType.client &&
        _session?.clientMeter != null &&
        _session!.clientMeter!.phone.trim().isNotEmpty) {
      matchedByPhone = _session!.clientMeter;
    } else if (_store.meters.isNotEmpty) {
      for (final m in _store.meters) {
        if (!m.isArchived && m.phone.trim().isNotEmpty) {
          matchedByPhone = m;
          break;
        }
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.support_agent, color: Color(0xFF0E6BA8)),
            SizedBox(width: 8),
            Text('الدعم الفني وواتساب الداودية'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              cfg.whatsappNumber.trim().isNotEmpty
                  ? 'رقم واتساب التطبيق: ${cfg.whatsappNumber}'
                  : (cfg.supportPhone.trim().isEmpty
                      ? 'رقم الدعم الفني / واتساب: لم يتم إرفاق رقم بعد.'
                      : 'رقم الدعم الفني: ${cfg.supportPhone}'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              matchedByPhone != null
                  ? 'التعرف التلقائي عبر رقم الجوال: تم التعرف على العميل (${matchedByPhone.clientName} — عداد ${matchedByPhone.meterNumber}) برقم الجوال (${matchedByPhone.phone}).'
                  : 'التعرف التلقائي عبر رقم الجوال: سيتعرف واتساب التطبيق على العميل تلقائياً بمجرد إرفاق رقم جواله في ملفه الشخصي.',
              style: TextStyle(fontSize: 12.5, color: DawadiyaColors.text),
            ),
            const SizedBox(height: 10),
            Text(
              'حالة الرد الذكي / الذكاء الاصطناعي للاستعلام عن الفواتير: ${cfg.aiEnabled ? 'مفعّل' : 'جاهز للربط لاحقاً'}',
              style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  Widget _buildMainScaffold() {
    final s = _session!;
    final isClient = s.role == UserRoleType.client;
    final isAdmin = s.role == UserRoleType.admin;
    if (isClient) return _buildClientShell(s);
    if (!isAdmin) return _buildStaffShell(s);
    return _buildAdminShell(s);

    if (!isAdmin && !isClient) {
      _navIndex = 0;
    }

    final navDestinations = isClient
        ? <NavigationDestination>[
            const NavigationDestination(
              icon: Icon(Icons.receipt_long),
              label: 'فواتيري والعداد',
            ),
            const NavigationDestination(
              icon: Icon(Icons.account_balance_wallet),
              label: 'الملف الشخصي والمحفظة',
            ),
          ]
        : isAdmin
            ? <NavigationDestination>[
                const NavigationDestination(
                  icon: Icon(Icons.speed),
                  label: 'العدادات والسداد',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.analytics),
                  label: 'الإيرادات والأرشيف',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.history),
                  label: 'سجل الرقابة',
                ),
              ]
            : const <NavigationDestination>[];

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: DawadiyaColors.text,
        foregroundColor: Colors.white,
        leading: _focusedMeter != null
            ? IconButton(
                tooltip: 'العودة إلى قائمة العدادات',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _focusedMeter = null),
              )
            : null,
        title: Text(
          'الداودية — ${isAdmin ? 'المسؤول' : (isClient ? s.displayName : 'موظف: ${s.displayName}')}',
          softWrap: true,
          overflow: TextOverflow.visible,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'الدعم الفني',
            icon: const Icon(Icons.support_agent),
            onPressed: _openSupportDialog,
          ),
        ],
      ),
      body: RoyalBackground(
        child: Column(
          children: [
            ..._topBanners(s),
            Expanded(
              child: isClient
                  ? _buildClientMainBody(s.clientMeter)
                  : _buildAdminStaffBody(s),
            ),
          ],
        ),
      ),
      bottomNavigationBar: navDestinations.length < 2
          ? null
          : NavigationBar(
              selectedIndex: _navIndex.clamp(0, navDestinations.length - 1),
              onDestinationSelected: (idx) => setState(() {
                _navIndex = idx;
                _focusedMeter = null;
              }),
              destinations: navDestinations,
            ),
    );
  }

  // ===================================================================
  // واجهة العميل والموظف بالهوية الجديدة (شريط سفلي)
  // ===================================================================
  Widget _shellScaffold({
    required Widget body,
    required List<DawadiyaNavItem> items,
    required int index,
    required ValueChanged<int> onTab,
  }) {
    return Scaffold(
      backgroundColor: DawadiyaColors.navy,
      extendBody: true,
      body: WaterBackground(child: SafeArea(bottom: false, child: body)),
      bottomNavigationBar: DawadiyaBottomNav(
        items: items,
        index: index,
        onChanged: onTab,
      ),
    );
  }

  Widget _buildClientShell(SessionInfo s) {
    final meter = s.clientMeter;
    if (meter == null) {
      return const Scaffold(
          body: Center(child: Text('لا توجد بيانات مرتبطة بهذا العداد.')));
    }
    const items = [
      DawadiyaNavItem(Icons.home_rounded, 'الرئيسية'),
      DawadiyaNavItem(Icons.receipt_long, 'فواتيري'),
      DawadiyaNavItem(Icons.headset_mic, 'الدعم الفني'),
      DawadiyaNavItem(Icons.settings, 'الإعدادات'),
    ];
    Widget body;
    switch (_clientTab) {
      case 1:
        body = _buildClientHomePage(meter);
        break;
      case 2:
        body = _buildSupportPage();
        break;
      case 3:
        body = _buildSettingsPage(s);
        break;
      default:
        body = _buildClientDashboard(meter);
    }
    return _shellScaffold(
      body: body,
      items: items,
      index: _clientTab,
      onTab: (i) => setState(() => _clientTab = i),
    );
  }

  // صورة/خلفية العميل الصغيرة (دائرة)
  Widget _clientAvatar(MeterRecord meter, {double radius = 28}) {
    final hasBg = meter.avatarImagePath.isNotEmpty || meter.avatarPreset.isNotEmpty;
    if (!hasBg) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: DawadiyaColors.deep,
        child: Icon(Icons.person, color: Colors.white, size: radius * 1.05),
      );
    }
    return SizedBox(
      width: radius * 2,
      height: radius * 2,
      child: ProfileBackground(
        imagePath: meter.avatarImagePath,
        presetId: meter.avatarPreset,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }

  // بطاقة العميل بخلفيته المختارة
  Widget _clientHeroCard(MeterRecord meter, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ProfileBackground(
        imagePath: meter.avatarImagePath,
        presetId: meter.avatarPreset,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                    color: Colors.white, shape: BoxShape.circle),
                child: const CircleAvatar(
                  radius: 26,
                  backgroundColor: DawadiyaColors.deep,
                  child: Icon(Icons.person, color: Colors.white, size: 28),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(meter.clientName,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            shadows: [Shadow(color: DawadiyaColors.muted, blurRadius: 6)])),
                    Text('رقم العداد: ${meter.meterNumber}',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            shadows: [Shadow(color: DawadiyaColors.muted, blurRadius: 6)])),
                  ],
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
        ),
      ),
    );
  }

  // ---------------- الرئيسية للعميل: ملخص ----------------
  Widget _buildClientDashboard(MeterRecord meter) {
    final months = MeterRecord.sortMonthsChronologically(meter.billedMonths);
    final lastMonth = months.isEmpty ? null : months.last;
    final due = meter.totalUnpaidAmount;
    final unread = meter.unreadNotifications;
    String? lastReadMonth;
    for (final m in months.reversed) {
      if (meter.monthCurrentReadings.containsKey(m)) {
        lastReadMonth = m;
        break;
      }
    }

    Widget stat(IconData icon, String label, String value, Color color,
            {VoidCallback? onTap}) =>
        Expanded(
          child: GlassCard(
            margin: const EdgeInsets.only(bottom: 10),
            onTap: onTap,
            child: Column(
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(height: 4),
                Text(label,
                    style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
                FittedBox(
                  child: Text(value,
                      style: TextStyle(
                          fontSize: 19, fontWeight: FontWeight.w900, color: color)),
                ),
              ],
            ),
          ),
        );

    return Column(
      children: [
        DawadiyaHeader(
          title: 'الرئيسية',
          subtitle: kProjectName,
          trailing: Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                tooltip: 'الإشعارات',
                onPressed: () => _openClientNotifications(meter),
                icon: const Icon(Icons.notifications, color: Colors.white, size: 28),
              ),
              if (unread > 0)
                Positioned(
                  right: 4,
                  top: 4,
                  child: CircleAvatar(
                    radius: 9,
                    backgroundColor: DawadiyaColors.danger,
                    child: Text('$unread',
                        style: const TextStyle(fontSize: 11, color: Colors.white)),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
            children: [
              _clientHeroCard(meter),
              Row(
                children: [
                  stat(
                    due > 0 ? Icons.error_outline : Icons.check_circle,
                    'المستحق عليك',
                    '${due.toStringAsFixed(2)} ر.ي',
                    due > 0 ? DawadiyaColors.danger : DawadiyaColors.success,
                    onTap: () => setState(() => _clientTab = 1),
                  ),
                  const SizedBox(width: 10),
                  stat(
                    Icons.account_balance_wallet,
                    'رصيد محفظتي',
                    '${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                    DawadiyaColors.blue,
                    onTap: () => _openWalletPage(meter),
                  ),
                ],
              ),
              if (lastMonth != null)
                GlassCard(
                  onTap: () => _openOfficialInvoiceDialog(meter, lastMonth),
                  child: Row(
                    children: [
                      const Icon(Icons.receipt_long,
                          color: DawadiyaColors.blue, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('آخر فاتورة: $lastMonth',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: DawadiyaColors.text)),
                            Text(
                              'المبلغ ${meter.amountForMonth(lastMonth).toStringAsFixed(2)} ر.ي • '
                              'المتبقي ${meter.remainingForMonth(lastMonth).toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_left, color: DawadiyaColors.blue),
                    ],
                  ),
                ),
              if (lastReadMonth != null)
                GlassCard(
                  child: Row(
                    children: [
                      const Icon(Icons.speed, color: DawadiyaColors.blue, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('آخر قراءة: $lastReadMonth',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: DawadiyaColors.text)),
                            Text(
                              'القراءة ${meter.monthCurrentReadings[lastReadMonth]!.toStringAsFixed(0)} • '
                              'الاستهلاك ${meter.consumptionForMonth(lastReadMonth, meter.monthCurrentReadings[lastReadMonth]!).toStringAsFixed(0)} م³',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (meter.notifications.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 6, 4, 8),
                  child: Text('آخر الإشعارات',
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16)),
                ),
                for (final n in meter.notifications.take(3)) _notificationCard(n),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _notificationCard(Map<String, dynamic> n) {
    final unread = n['read'] != true;
    return GlassCard(
      color: unread ? DawadiyaColors.tint(const Color(0xFFE3F2FD)) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(unread ? Icons.notifications_active : Icons.notifications_none,
              color: DawadiyaColors.blue),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${n['title'] ?? ''}',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                Text('${n['body'] ?? ''}', style: const TextStyle(fontSize: 13)),
                Text('${n['date'] ?? ''}',
                    style: TextStyle(fontSize: 11.5, color: DawadiyaColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openClientNotifications(MeterRecord meter) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(14),
          children: [
            const Center(
              child: Text('الإشعارات',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 10),
            if (meter.notifications.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: Text('لا توجد إشعارات')),
              ),
            for (final n in meter.notifications) _notificationCard(n),
          ],
        ),
      ),
    );
    if (meter.unreadNotifications > 0) {
      setState(meter.markNotificationsRead);
      await _saveStore(persistOnly: true);
    }
  }

  // صفحة داخلية بنفس الهوية (معلوماتي، محفظتي)
  Future<void> _pushThemedPage(String title, String subtitle,
      Widget Function(StateSetter setLocal) builder) {
    return Navigator.of(context).push(MaterialPageRoute(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Scaffold(
          backgroundColor: DawadiyaColors.navy,
          body: WaterBackground(
            child: SafeArea(
              child: Column(
                children: [
                  DawadiyaHeader(
                    title: title,
                    subtitle: subtitle,
                    onBack: () => Navigator.of(ctx).pop(),
                  ),
                  Expanded(child: builder(setLocal)),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
  }

  // ---------------- معلوماتي الخاصة ----------------
  Future<void> _openMyInfoPage(MeterRecord meter) {
    final phoneCtrl = TextEditingController(text: meter.phone);
    final emailCtrl = TextEditingController(text: meter.email);
    return _pushThemedPage('معلوماتي الخاصة', 'بياناتك وخلفية بطاقتك', (setLocal) {
      Future<void> setBg({String image = '', String preset = ''}) async {
        meter.avatarImagePath = image;
        meter.avatarPreset = preset;
        await _saveStore(persistOnly: true);
        setLocal(() {});
        if (mounted) setState(() {});
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          _clientHeroCard(meter),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('خلفية بطاقتي',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final path = await _pickImagePath(fromCamera: false);
                          if (path != null && path.isNotEmpty) await setBg(image: path);
                        },
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('من الألبوم'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final path = await _pickImagePath(fromCamera: true);
                          if (path != null && path.isNotEmpty) await setBg(image: path);
                        },
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('الكاميرا'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text('أو اختر خلفية صنعانية:',
                    style: TextStyle(fontSize: 13, color: DawadiyaColors.muted)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 86,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final p in kSanaaniPresets)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => setBg(preset: p.id),
                            child: Container(
                              width: 92,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: meter.avatarPreset == p.id
                                      ? DawadiyaColors.bright
                                      : Colors.transparent,
                                  width: 3,
                                ),
                              ),
                              child: ProfileBackground(
                                presetId: p.id,
                                borderRadius: BorderRadius.circular(11),
                                child: Center(
                                  child: Text('${p.emoji}\n${p.label}',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (meter.avatarImagePath.isNotEmpty || meter.avatarPreset.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => setBg(),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('إزالة الخلفية'),
                  ),
              ],
            ),
          ),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('بيانات التواصل',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم الجوال',
                    helperText: 'رقم جوالك سيظهر في فواتيرك',
                    prefixIcon: Icon(Icons.phone_android),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'البريد الإلكتروني',
                    helperText: 'يُستخدم لاستعادة كلمة المرور عند نسيانها',
                    prefixIcon: Icon(Icons.email_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final newPhone = phoneCtrl.text.trim();
                    final newEmail = emailCtrl.text.trim();
                    if (newEmail.isNotEmpty &&
                        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(newEmail)) {
                      _showSnack('البريد الإلكتروني غير صحيح.', isError: true);
                      return;
                    }
                    if (newPhone.isNotEmpty && newPhone != meter.phone) {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('تنبيه'),
                          content: Text(
                              'رقم جوالك ($newPhone) سيظهر في فواتيرك المطبوعة والمرسلة، '
                              'ويستخدمه المشروع للتواصل معك. هل تريد المتابعة؟'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('إلغاء')),
                            FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('موافق')),
                          ],
                        ),
                      );
                      if (ok != true) return;
                    }
                    meter.phone = newPhone;
                    meter.email = newEmail;
                    _addLog(
                      category: 'general',
                      monthKey: _selectedMonthFilter,
                      title: 'تحديث معلومات العميل — ${meter.clientName}',
                      details:
                          'العميل ${meter.clientName} (عداد ${meter.meterNumber}) حدّث بياناته | '
                          'الجوال: ${newPhone.isEmpty ? 'غير مرفق' : newPhone} | '
                          'البريد: ${newEmail.isEmpty ? 'غير مرفق' : newEmail}.',
                      actor: meter.clientName,
                    );
                    await _saveStore();
                    setLocal(() {});
                    _showSnack('تم حفظ معلوماتك.');
                  },
                  icon: const Icon(Icons.save),
                  label: const Text('حفظ'),
                ),
              ],
            ),
          ),
          SettingsTile(
            icon: Icons.lock,
            title: 'تغيير كلمة المرور',
            subtitle: 'يتطلب كلمة المرور الحالية',
            onTap: () => _openChangeOwnPasswordDialog(_session!),
          ),
        ],
      );
    });
  }

  // ---------------- محفظتي ----------------
  Future<void> _openWalletPage(MeterRecord meter) {
    return _pushThemedPage('محفظتي', 'الرصيد وشحن المحفظة', (setLocal) {
      final mine = _store.depositSubmissions
          .where((d) => d.clientId == meter.id || d.meterNumber == meter.meterNumber)
          .toList();
      Color stColor(String st) => st == 'مؤكد'
          ? DawadiyaColors.success
          : st == 'مرفوض'
              ? DawadiyaColors.danger
              : DawadiyaColors.warning;
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              children: [
                const Icon(Icons.account_balance_wallet,
                    color: DawadiyaColors.blue, size: 40),
                const SizedBox(height: 4),
                Text('رصيد محفظتي',
                    style: TextStyle(fontSize: 14, color: DawadiyaColors.muted)),
                Text('${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                    style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 12),
                PrimaryPillButton(
                  label: 'شحن محفظتي',
                  icon: Icons.add_card,
                  onPressed: () async {
                    await _startWalletTopUp(meter);
                    setLocal(() {});
                  },
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 50,
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: DawadiyaColors.deep,
                      side: const BorderSide(color: DawadiyaColors.blue, width: 1.4),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () async {
                      await _openPayBillsFromWallet(meter);
                      setLocal(() {});
                    },
                    icon: const Icon(Icons.receipt_long),
                    label: Text(
                        'تسديد الفواتير (${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي)',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
          if (mine.isNotEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 6, 4, 8),
              child: Text('طلبات الشحن',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            ),
          for (final r in mine)
            GlassCard(
              accent: stColor(r.status),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('${r.amount.toStringAsFixed(2)} ر.ي — ${r.channel}',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                      ),
                      Text(r.status,
                          style: TextStyle(
                              color: stColor(r.status), fontWeight: FontWeight.bold)),
                    ],
                  ),
                  Text('رقم العملية: ${r.receiptLabel}', style: const TextStyle(fontSize: 13)),
                  Text(r.timestamp,
                      style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
                  if (r.reviewNote.isNotEmpty)
                    Text('ملاحظة المسؤول: ${r.reviewNote}',
                        style: const TextStyle(fontSize: 12.5, color: DawadiyaColors.danger)),
                ],
              ),
            ),
        ],
      );
    });
  }

  /// تسديد الفواتير من رصيد المحفظة: يختار العميل آخر شهر أو أي شهر مستحق
  /// أو الرصيد السابق، أو "تسديد الكل".
  Future<void> _openPayBillsFromWallet(MeterRecord meter) async {
    final items = meter.dueItems();
    if (items.isEmpty) {
      _showSnack('لا توجد مستحقات عليك 🎉');
      return;
    }
    if (meter.walletBalance <= 0) {
      final topUp = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.account_balance_wallet_outlined,
              size: 40, color: DawadiyaColors.danger),
          title: const Text('لا يوجد لديك رصيد في محفظتك'),
          content: Text(
              'عليك ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي. اشحن محفظتك بتحويل '
              'المبلغ وإرسال صورة الإيصال، وبعد ما يعتمده المسؤول تقدر تسدد من هنا.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إغلاق')),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.add_card),
              label: const Text('شحن محفظتي'),
            ),
          ],
        ),
      );
      if (topUp == true && mounted) await _startWalletTopUp(meter);
      return;
    }
    final total = meter.totalUnpaidAmount;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            children: [
              const Text('تسديد الفواتير من محفظتي',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              Text('رصيد محفظتك: ${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              const SizedBox(height: 8),
              for (int i = 0; i < items.length; i++)
                ListTile(
                  dense: true,
                  leading: Icon(
                    i == 0 ? Icons.star_rounded : Icons.receipt_outlined,
                    size: 20,
                    color: i == 0 ? DawadiyaColors.warning : DawadiyaColors.blue,
                  ),
                  title: Text(
                    i == 0 && items[i]['key'] != MeterRecord.kOpeningKey
                        ? 'آخر شهر: ${items[i]['label']}'
                        : '${items[i]['label']}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  trailing: Text(
                    '${(items[i]['remaining'] as double).toStringAsFixed(2)} ر.ي',
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: DawadiyaColors.danger),
                  ),
                  onTap: () => Navigator.pop(ctx, items[i]['key'] as String),
                ),
              const Divider(),
              ListTile(
                dense: true,
                leading: const Icon(Icons.done_all,
                    size: 20, color: DawadiyaColors.success),
                title: const Text('تسديد كل المستحقات',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                trailing: Text('${total.toStringAsFixed(2)} ر.ي',
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.bold)),
                onTap: () => Navigator.pop(ctx, '__all__'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;

    final bool all = choice == '__all__';
    final double due = all ? total : meter.remainingFor(choice);
    final double pay = due < meter.walletBalance ? due : meter.walletBalance;
    final label = all
        ? 'كل المستحقات'
        : (choice == MeterRecord.kOpeningKey ? MeterRecord.kOpeningLabel : choice);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد التسديد'),
        content: Text(
          'سيتم خصم ${pay.toStringAsFixed(2)} ر.ي من محفظتك لتسديد $label.'
          '${pay < due ? '\nرصيدك لا يكفي للمبلغ كاملاً (${due.toStringAsFixed(2)})، وسيبقى ${(due - pay).toStringAsFixed(2)} ر.ي.' : ''}',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تسديد')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final preferKey = all ? (meter.dueItems().first['key'] as String) : choice;
      final parts = meter.applyPayment(
        pay,
        preferKey: preferKey,
        method: 'المحفظة',
        by: meter.clientName,
        fromWallet: true,
      );
      _sync?.send('pay', {
        'meterId': meter.id,
        'amount': pay,
        if (preferKey != MeterRecord.kOpeningKey) 'month': preferKey,
        'fromWallet': true,
      }, meterId: meter.id);
      final desc = parts
          .map((p) => '${p['label']}: ${(p['amt'] as double).toStringAsFixed(2)}')
          .join(' • ');
      meter.addNotification('تم التسديد من محفظتك ✅',
          'تم خصم ${pay.toStringAsFixed(2)} ر.ي ($desc). المتبقي عليك ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي.');
      _addLog(
        category: 'payment',
        monthKey: all ? _selectedMonthFilter : choice,
        title: 'تسديد من المحفظة — ${meter.clientName}',
        details:
            'العميل ${meter.clientName} (عداد ${meter.meterNumber}) سدّد من محفظته '
            '${pay.toStringAsFixed(2)} ر.ي | $desc.',
        actor: meter.clientName,
      );
      await _saveStore();
      if (mounted) setState(() {});
      _showSnack('تم التسديد. المتبقي عليك ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي');
    } on StateError catch (e) {
      _showSnack(e.message, isError: true);
    }
  }

  /// خطوات الشحن: الطريقة ← المبلغ ورقم العملية والإيصال ← إرسال للمسؤول
  Future<void> _startWalletTopUp(MeterRecord meter) async {
    final methods = <Map<String, String>>[
      {'name': 'جيب', 'account': _store.jaibWalletAccount, 'icon': 'wallet'},
      {'name': 'الكريمي', 'account': _store.kuraimiAccount, 'icon': 'bank'},
      {'name': 'تحويل بنكي', 'account': _store.customPaymentAccount, 'icon': 'transfer'},
    ];
    final method = await showModalBottomSheet<Map<String, String>>(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('اختر طريقة الشحن',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              for (final m in methods)
                ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: CircleAvatar(
                    radius: 17,
                    backgroundColor: DawadiyaColors.ice,
                    child: Icon(
                      m['icon'] == 'wallet'
                          ? Icons.account_balance_wallet_outlined
                          : m['icon'] == 'bank'
                              ? Icons.account_balance_outlined
                              : Icons.swap_horiz,
                      size: 18,
                      color: DawadiyaColors.blue,
                    ),
                  ),
                  title: Text(m['name']!,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      (m['account'] ?? '').isEmpty ? 'رقم الحساب غير مضاف بعد' : 'الحساب: ${m['account']}',
                      style: const TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left, size: 20),
                  onTap: () => Navigator.pop(ctx, m),
                ),
            ],
          ),
        ),
      ),
    );
    if (method == null || !mounted) return;

    final amountCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    String imagePath = '';
    String? error;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              16, 14, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('الشحن عبر ${method['name']}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                if ((method['account'] ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('حوّل المبلغ إلى: ${method['account']}',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 14),
                  decoration: const InputDecoration(
                    labelText: 'المبلغ (ر.ي)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  style: const TextStyle(fontSize: 14),
                  decoration: const InputDecoration(
                    labelText: 'رقم العملية (إجباري)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final p = await _pickImagePath(fromCamera: false);
                          if (p != null && p.isNotEmpty) setSheet(() => imagePath = p);
                        },
                        icon: const Icon(Icons.photo_library_outlined, size: 17),
                        label: const Text('صورة الإيصال', style: TextStyle(fontSize: 13)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final p = await _pickImagePath(fromCamera: true);
                        if (p != null && p.isNotEmpty) setSheet(() => imagePath = p);
                      },
                      icon: const Icon(Icons.photo_camera_outlined, size: 17),
                      label: const Text('تصوير', style: TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
                Text(
                  imagePath.isEmpty ? 'صورة الإيصال اختيارية' : '✓ تم إرفاق صورة الإيصال',
                  style: TextStyle(
                      fontSize: 12,
                      color: imagePath.isEmpty ? DawadiyaColors.muted : DawadiyaColors.success),
                ),
                if (error != null) ...[
                  const SizedBox(height: 6),
                  Text(error!,
                      style: const TextStyle(color: DawadiyaColors.danger, fontSize: 13)),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final amt = double.tryParse(
                        amountCtrl.text.trim().replaceAll(',', '.'));
                    final ref = refCtrl.text.trim();
                    if (amt == null || amt <= 0) {
                      setSheet(() => error = 'أدخل مبلغاً صحيحاً.');
                      return;
                    }
                    if (ref.length < 3) {
                      setSheet(() => error = 'رقم العملية إجباري.');
                      return;
                    }
                    final dup = _store.depositSubmissions.any((d) =>
                        d.status != 'مرفوض' &&
                        d.receiptLabel.trim().toLowerCase() == ref.toLowerCase());
                    if (dup) {
                      setSheet(() => error = 'رقم العملية هذا مُرسل مسبقاً.');
                      return;
                    }
                    final sub = DepositReceiptSubmission(
                      id: DateTime.now().microsecondsSinceEpoch.toString(),
                      clientId: meter.id,
                      clientName: meter.clientName,
                      meterNumber: meter.meterNumber,
                      phone: meter.phone,
                      channel: method['name']!,
                      amount: double.parse(amt.toStringAsFixed(2)),
                      receiptLabel: ref,
                      receiptImagePath: imagePath,
                      timestamp: formatFullTimestamp(DateTime.now()),
                    );
                    _store.depositSubmissions.insert(0, sub);
                    _sync?.submitDeposit(sub);
                    _addLog(
                      category: 'general',
                      monthKey: _selectedMonthFilter,
                      title: 'طلب شحن محفظة (${method['name']}) — ${meter.clientName}',
                      details:
                          'العميل ${meter.clientName} (عداد ${meter.meterNumber}) طلب شحن '
                          '${amt.toStringAsFixed(2)} ر.ي عبر ${method['name']} برقم العملية $ref'
                          '${imagePath.isEmpty ? '' : ' مع صورة الإيصال'} — بانتظار اعتماد المسؤول.',
                      actor: meter.clientName,
                    );
                    meter.addNotification('تم استلام طلب الشحن',
                        'طلبك بشحن ${amt.toStringAsFixed(2)} ر.ي قيد المراجعة، وسيصلك إشعار بعد تحقق المسؤول.');
                    await _saveStore();
                    if (ctx.mounted) Navigator.pop(ctx);
                    _showSnack('تم إرسال طلب الشحن للمسؤول.');
                    if (mounted) setState(() {});
                  },
                  icon: const Icon(Icons.send, size: 18),
                  label: const Text('إرسال للمسؤول'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------- واجهة المسؤول بنفس الهوية ----------------
  Widget _buildAdminShell(SessionInfo s) {
    const items = [
      DawadiyaNavItem(Icons.speed, 'العدادات'),
      DawadiyaNavItem(Icons.analytics, 'الإيرادات'),
      DawadiyaNavItem(Icons.history, 'الرقابة'),
      DawadiyaNavItem(Icons.settings, 'الإعدادات'),
    ];
    final idx = _navIndex.clamp(0, items.length - 1);
    final pending = _store.depositSubmissions
        .where((d) => d.status == 'قيد المراجعة')
        .length;
    const titles = ['العدادات والسداد', 'الإيرادات والأرشيف', 'سجل الرقابة', 'الإعدادات'];
    Widget content;
    switch (idx) {
      case 1:
        content = _buildRevenueArchiveTab(s);
        break;
      case 2:
        content = _buildAuditTab();
        break;
      case 3:
        content = _buildAdminSettingsPage(s, pending);
        break;
      default:
        content = _buildMetersAndPaymentsTab(s);
    }
    final Widget body = Column(
      children: [
        DawadiyaHeader(
          title: titles[idx],
          subtitle: _focusedMeter != null
              ? 'عداد ${_focusedMeter!.meterNumber} — ${_focusedMeter!.clientName}'
              : (s.isOwner
                  ? 'المالك'
                  : (s.adminAccount?.name ?? s.displayName)),
          onBack: _focusedMeter != null
              ? () => setState(() => _focusedMeter = null)
              : null,
          trailing: pending > 0 && idx != 3
              ? Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: ActionChip(
                    avatar: const Icon(Icons.account_balance_wallet,
                        size: 18, color: Colors.white),
                    backgroundColor: DawadiyaColors.danger,
                    label: Text('$pending طلب شحن',
                        style: const TextStyle(color: Colors.white)),
                    onPressed: _openAdminWalletRequestsModal,
                  ),
                )
              : null,
        ),
        Expanded(
          child: idx == 3
              ? content
              : Container(
                  margin: const EdgeInsets.fromLTRB(8, 0, 8, 92),
                  decoration: BoxDecoration(
                    color: DawadiyaColors.panel,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: content,
                ),
        ),
      ],
    );
    return _shellScaffold(
      body: body,
      items: items,
      index: idx,
      onTab: (i) => setState(() {
        _navIndex = i;
        _focusedMeter = null;
      }),
    );
  }

  Widget _backupReminderCard() {
    final last = _store.lastBackupAt;
    final days = last == null ? null : DateTime.now().difference(last).inDays;
    return GlassCard(
      color: DawadiyaColors.tint(const Color(0xFFFFF3E0)),
      child: Row(
        children: [
          const Icon(Icons.backup_outlined, color: DawadiyaColors.warning, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              days == null
                  ? 'لم تُؤخذ أي نسخة احتياطية بعد. خذ نسخة من: الخصوصية والأمان ← النسخ الاحتياطي.'
                  : 'آخر نسخة احتياطية قبل $days يوم. خذ نسخة جديدة من: الخصوصية والأمان ← النسخ الاحتياطي.',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: DawadiyaColors.text),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdminSettingsPage(SessionInfo s, int pending) {
    final hasAvatar = _store.adminAvatarPath.isNotEmpty &&
        File(_store.adminAvatarPath).existsSync();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
      children: [
        if (s.isOwner && _store.backupOverdue) _backupReminderCard(),
        GlassCard(
          onTap: s.isOwner
              ? () => _openAdminProfilePage()
              : (s.adminAccount != null
                  ? () => _openAdminSelfEdit(s, s.adminAccount!)
                  : null),
          child: Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: DawadiyaColors.deep,
                backgroundImage:
                    hasAvatar ? FileImage(File(_store.adminAvatarPath)) : null,
                child: hasAvatar
                    ? null
                    : const Icon(Icons.admin_panel_settings,
                        color: Colors.white, size: 32),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        s.isOwner
                            ? _store.adminDisplayName
                            : (s.adminAccount?.name ?? s.displayName),
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: DawadiyaColors.text)),
                    Text(
                        s.isOwner
                            ? '👑 المالك${_store.adminPhone.isEmpty ? '' : ' • ${_store.adminPhone}'}'
                            : 'مسؤول${(s.adminAccount?.phone ?? '').isEmpty ? '' : ' • ${s.adminAccount!.phone}'}',
                        style: TextStyle(color: DawadiyaColors.muted)),
                  ],
                ),
              ),
              const Icon(Icons.edit, color: DawadiyaColors.blue),
            ],
          ),
        ),
        if (s.isOwner) ...[
          SettingsTile(
            icon: Icons.admin_panel_settings,
            title: 'إدارة المسؤولين',
            subtitle: '${_store.adminAccounts.length} مسؤول — إضافة وتعديل وإيقاف وإقالة',
            onTap: _openAdminsManagementPage,
          ),
          SettingsTile(
            icon: Icons.approval,
            title: 'طلبات الموافقة',
            subtitle: 'عمليات حساسة طلبها المسؤولون',
            trailing: _pendingApprovals > 0
                ? CircleAvatar(
                    radius: 13,
                    backgroundColor: DawadiyaColors.danger,
                    child: Text('$_pendingApprovals',
                        style: const TextStyle(color: Colors.white, fontSize: 12)),
                  )
                : null,
            onTap: _openApprovalsPage,
          ),
        ],
        SettingsTile(
          icon: Icons.report_problem_outlined,
          title: 'البلاغات',
          subtitle: 'انقطاع، تسريب، أعطال، اعتراضات، ونسيت كلمة المرور',
          trailing: (_sync?.newReportsCount ?? 0) > 0
              ? CircleAvatar(
                  radius: 13,
                  backgroundColor: DawadiyaColors.danger,
                  child: Text('${_sync!.newReportsCount}',
                      style: const TextStyle(color: Colors.white, fontSize: 12)),
                )
              : null,
          onTap: _openReportsPage,
        ),
        SettingsTile(
          icon: Icons.table_view_outlined,
          title: 'تصدير Excel',
          subtitle: 'العملاء، الفواتير، الصيانة، الدخل الشهري',
          onTap: _exportExcel,
        ),
        if (_isOwnerSession)
          SettingsTile(
            icon: Icons.confirmation_number_outlined,
            title: 'ترقيم الفواتير',
            subtitle: 'رقم الفاتورة الجاية: ${_store.nextInvoiceNumber}',
            onTap: _editInvoiceStart,
          ),
        if (_isOwnerSession)
          SettingsTile(
            icon: Icons.key_outlined,
            title: 'رمز الاستعادة',
            subtitle: _store.ownerRecoveryCode.isNotEmpty
                ? 'مفعّل ✅ — تقدر تغيّره'
                : 'غير مفعّل — يحميك لو نسيت كلمة المرور',
            onTap: () => _promptRecoveryCode(),
          ),
        SettingsTile(
          icon: Icons.smart_toy_outlined,
          title: 'المساعد الذكي',
          subtitle: 'اسأل عن الدخل والمتأخرين والمناطق والصيانة',
          onTap: _openAssistant,
        ),
        SettingsTile(
          icon: Icons.campaign_outlined,
          title: 'تنبيه العملاء',
          subtitle: 'أعطال، صيانة، إعلانات — للكل أو منطقة أو مربع',
          onTap: _openAnnouncementsPage,
        ),
        if (_isOwnerSession)
          SettingsTile(
            icon: Icons.delete_sweep,
            title: 'مسح بيانات التجربة',
            subtitle: 'يحذف العدادات والمصروفات والتنبيهات، والحسابات تبقى',
            onTap: _wipeTestData,
          ),
        if (_isOwnerSession)
          SettingsTile(
            icon: Icons.system_update,
            title: 'تحديثات التطبيق',
            subtitle: 'نشر نسخة جديدة للعملاء والموظفين',
            onTap: _openReleasesPage,
          ),
        SettingsTile(
          icon: Icons.tune,
          title: 'إعدادات المشروع',
          subtitle: 'سعر الوحدة، حسابات الدفع والتحويل',
          onTap: _openProjectSettingsPage,
        ),
        SettingsTile(
          icon: Icons.groups,
          title: 'الموظفين',
          subtitle: '${_store.staffAccounts.length} موظف — إضافة وتعديل وإيقاف',
          onTap: _openStaffManagementPage,
        ),
        SettingsTile(
          icon: Icons.build_circle_outlined,
          title: 'الصيانة',
          subtitle: 'مصروفات الصيانة وصور القطع والفواتير',
          onTap: _openMaintenanceExpensesDialog,
        ),
        SettingsTile(
          icon: Icons.account_balance_wallet,
          title: 'طلبات شحن المحافظ',
          subtitle: 'مراجعة الإيصالات واعتمادها أو رفضها',
          trailing: pending > 0
              ? CircleAvatar(
                  radius: 13,
                  backgroundColor: DawadiyaColors.danger,
                  child: Text('$pending',
                      style: const TextStyle(color: Colors.white, fontSize: 12)),
                )
              : null,
          onTap: _openAdminWalletRequestsModal,
        ),
        SettingsTile(
          icon: Icons.shield,
          title: 'الخصوصية والأمان',
          subtitle: 'اسم المستخدم، كلمة المرور، الجلسات، النسخ الاحتياطي',
          onTap: _openPrivacySecurityPage,
        ),
        SettingsTile(
          icon: Icons.cloud_sync_outlined,
          title: 'السيرفر والمزامنة',
          subtitle: _serverMode
              ? 'مربوط • تنتظر الإرسال: ${_sync?.pending ?? 0}'
              : (_isOwnerSession ? 'غير مربوط — اضغط للإعداد' : 'غير مربوط — المالك يفعّله'),
          onTap: _isOwnerSession ? _openServerSettings : _openSyncStatus,
        ),
        _darkModeTile(),
        SettingsTile(
          icon: Icons.headset_mic,
          title: 'الدعم الفني',
          subtitle: 'أرقام الدعم وحسابات السداد',
          onTap: () => _pushThemedPage(
              'الدعم الفني', 'كما يراه العملاء', (_) => _buildSupportPage()),
        ),
        SettingsTile(
          icon: Icons.info,
          title: 'معلومات التطبيق',
          subtitle: '$kProjectName • الإصدار 1.0.0',
          trailing: const SizedBox.shrink(),
        ),
        SettingsTile(
          icon: Icons.logout,
          title: 'تسجيل الخروج',
          subtitle: 'إنهاء جلسة المسؤول',
          danger: true,
          onTap: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('تسجيل الخروج'),
                content: const Text('هل تريد تسجيل الخروج؟'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('خروج')),
                ],
              ),
            );
            if (ok == true) await _logout();
          },
        ),
      ],
    );
  }

  // ---------------- بطاقة المسؤول: صورة، اسم، جوال ----------------
  /// المسؤول يعدّل بياناته: الاسم والبريد ورقم الجوال
  /// (الرقم يُستخدم لاحقاً ليتعرّف عليه البوت الذكي عند الربط)
  Future<void> _openAdminSelfEdit(SessionInfo s, AdminAccount a) async {
    final nameCtrl = TextEditingController(text: a.name);
    final emailCtrl = TextEditingController(text: a.email);
    final phoneCtrl = TextEditingController(text: a.phone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('بياناتي'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                    labelText: 'الاسم',
                    prefixIcon: Icon(Icons.person),
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                    labelText: 'البريد الإلكتروني',
                    prefixIcon: Icon(Icons.email_outlined),
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                    labelText: 'رقم الجوال',
                    helperText: 'يُستخدم للتعرّف عليك عند ربط البوت الذكي',
                    prefixIcon: Icon(Icons.phone),
                    border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final name = nameCtrl.text.trim();
    final email = emailCtrl.text.trim();
    if (name.isEmpty) {
      _showSnack('الاسم مطلوب.', isError: true);
      return;
    }
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _showSnack('البريد الإلكتروني غير صحيح.', isError: true);
      return;
    }
    a.name = name;
    a.email = email;
    a.phone = phoneCtrl.text.trim();
    _addSecurityEvent(
      eventType: 'تعديل بيانات مسؤول',
      description: 'عدّل المسؤول (${a.username}) اسمه/بريده/جواله.',
    );
    await _saveStore();
    _showSnack('تم حفظ بياناتك.');
  }

  Future<void> _openAdminProfilePage() {
    final nameCtrl = TextEditingController(text: _store.adminDisplayName);
    final phoneCtrl = TextEditingController(text: _store.adminPhone);
    return _pushThemedPage('ملف المسؤول', 'الصورة والاسم ورقم الجوال', (setLocal) {
      final hasAvatar = _store.adminAvatarPath.isNotEmpty &&
          File(_store.adminAvatarPath).existsSync();
      Future<void> pick(bool camera) async {
        final path = await _pickImagePath(fromCamera: camera);
        if (path == null || path.isEmpty) return;
        _store.adminAvatarPath = path;
        await _saveStore(persistOnly: true);
        setLocal(() {});
        if (mounted) setState(() {});
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 48,
                  backgroundColor: DawadiyaColors.deep,
                  backgroundImage:
                      hasAvatar ? FileImage(File(_store.adminAvatarPath)) : null,
                  child: hasAvatar
                      ? null
                      : const Icon(Icons.person, color: Colors.white, size: 48),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => pick(false),
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('من الألبوم'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => pick(true),
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('الكاميرا'),
                      ),
                    ),
                  ],
                ),
                if (hasAvatar)
                  TextButton(
                    onPressed: () async {
                      _store.adminAvatarPath = '';
                      await _saveStore(persistOnly: true);
                      setLocal(() {});
                      if (mounted) setState(() {});
                    },
                    child: const Text('إزالة الصورة'),
                  ),
              ],
            ),
          ),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الاسم الظاهر',
                    prefixIcon: Icon(Icons.badge_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'رقم الجوال',
                    prefixIcon: Icon(Icons.phone_android),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final n = nameCtrl.text.trim();
                    if (n.isEmpty) {
                      _showSnack('الاسم مطلوب.', isError: true);
                      return;
                    }
                    _store.adminDisplayName = n;
                    _store.adminPhone = phoneCtrl.text.trim();
                    _addLog(
                      category: 'admin_ops',
                      monthKey: _selectedMonthFilter,
                      title: 'تحديث ملف المسؤول',
                      details: 'تم تحديث اسم المسؤول ورقم جواله.',
                      actor: 'المسؤول',
                    );
                    await _saveStore();
                    setLocal(() {});
                    if (mounted) setState(() {});
                    _showSnack('تم الحفظ.');
                  },
                  icon: const Icon(Icons.save),
                  label: const Text('حفظ'),
                ),
              ],
            ),
          ),
        ],
      );
    });
  }

  // ---------------- إعدادات المشروع ----------------
  Future<void> _openProjectSettingsPage() {
    return _pushThemedPage('إعدادات المشروع', 'السعر وحسابات الدفع', (setLocal) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          SettingsTile(
            icon: Icons.water_drop,
            title: 'سعر الوحدة',
            subtitle: 'الحالي: ${_store.defaultUnitPrice.toStringAsFixed(2)} ر.ي للمتر المكعب',
            onTap: () async {
              await _editUnitPrice();
              setLocal(() {});
            },
          ),
          SettingsTile(
            icon: Icons.phone_in_talk,
            title: 'الأرقام الظاهرة بالفاتورة',
            subtitle: _store.currentInvoicePhones.isEmpty
                ? 'لا توجد أرقام — اضغط للإضافة'
                : _store.currentInvoicePhones.join(' - '),
            onTap: () async {
              await _editInvoicePhones();
              setLocal(() {});
            },
          ),
          SettingsTile(
            icon: Icons.notification_important_outlined,
            title: 'تنبيه المديونية بالفاتورة',
            subtitle: _store.debtAlertEnabled
                ? 'مفعّل — يظهر عند ${_store.debtAlertThreshold.toStringAsFixed(0)} ر.ي فأكثر'
                : 'معطّل — اضغط للإعداد',
            onTap: () async {
              await _editDebtAlert();
              setLocal(() {});
            },
          ),
          SettingsTile(
            icon: Icons.upload_file,
            title: 'استيراد العدادات من Excel',
            subtitle: 'تنزيل النموذج، ثم استيراد كل العدادات دفعة واحدة',
            onTap: _openExcelImportPage,
          ),
          SettingsTile(
            icon: Icons.account_balance,
            title: 'حسابات الدفع والتحويل',
            subtitle: 'الكريمي، جيب، وحساب آخر — تظهر للعميل عند الشحن والسداد',
            onTap: () async {
              await _editPaymentAccounts();
              setLocal(() {});
            },
          ),
        ],
      );
    });
  }

  Future<void> _editUnitPrice() async {
    final ctrl = TextEditingController(
        text: _store.defaultUnitPrice.toStringAsFixed(2));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('سعر الوحدة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'السعر (ر.ي) لكل متر مكعب',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text('يُطبق على القراءات الجديدة فقط؛ الفواتير الصادرة لا تتغير.',
                style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final parsed = double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
    if (parsed == null || parsed <= 0) {
      _showSnack('أدخل سعراً صحيحاً أكبر من صفر.', isError: true);
      return;
    }
    // المسؤول يغيّر السعر مباشرة ويُسجَّل في الرقابة ليراه المالك
    await _applyUnitPrice(parsed);
  }

  Future<void> _applyUnitPrice(double parsed) async {
    final old = _store.defaultUnitPrice;
    _store.defaultUnitPrice = parsed;
    _sync?.send('set_unit_price', {'price': parsed});
    for (final m in _store.meters) {
      m.tariffPerUnit = parsed;
    }
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'تعديل سعر الوحدة',
      details: 'سعر الوحدة: ${old.toStringAsFixed(2)} ← ${parsed.toStringAsFixed(2)} ر.ي (يُطبق تلقائياً على القراءات الجديدة وإضافة العدادات).',
      actor: _session != null ? _actorLabel(_session!) : 'المسؤول',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم حفظ سعر الوحدة: ${parsed.toStringAsFixed(2)} ر.ي — يُطبق تلقائياً على القراءات الجديدة.');
  }

  /// الأرقام الظاهرة بالفاتورة: التغيير يسري من الشهر القادم، والفواتير
  /// السابقة تبقى بأرقامها. أول إضافة تسري على كل الفواتير.
  /// إعداد تنبيه المديونية: نص + مبلغ. يظهر بالفاتورة تلقائياً متى وصل
  /// المستحق على العميل للمبلغ، ويختفي تلقائياً إذا سدّد ونزل عنه.
  Future<void> _editDebtAlert() async {
    final textCtrl = TextEditingController(text: _store.debtAlertText);
    final amountCtrl = TextEditingController(
        text: _store.debtAlertThreshold.toStringAsFixed(0));
    bool enabled = _store.debtAlertEnabled;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('تنبيه المديونية بالفاتورة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: enabled,
                  onChanged: (v) => setD(() => enabled = v),
                  title: const Text('تفعيل التنبيه التلقائي'),
                ),
                TextField(
                  controller: textCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'نص التنبيه', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'يظهر عندما يصل المستحق إلى (ر.ي)',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                Text(
                    'يظهر في فاتورة العميل تلقائياً إذا وصل ما عليه لهذا المبلغ، ويختفي إذا سدّد ونزل عنه.',
                    style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final amount = double.tryParse(amountCtrl.text.trim()) ?? 0;
    if (enabled && (amount <= 0 || textCtrl.text.trim().isEmpty)) {
      _showSnack('اكتب نص التنبيه ومبلغاً أكبر من صفر.', isError: true);
      return;
    }
    _store.debtAlertEnabled = enabled;
    _store.debtAlertText = textCtrl.text.trim();
    if (amount > 0) _store.debtAlertThreshold = amount;
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'إعداد تنبيه المديونية',
      details: enabled
          ? 'مفعّل عند ${_store.debtAlertThreshold.toStringAsFixed(0)} ر.ي: ${_store.debtAlertText}'
          : 'تم تعطيل تنبيه المديونية التلقائي.',
      actor: _session != null ? _actorLabel(_session!) : 'المسؤول',
    );
    await _saveStore();
    _showSnack('تم حفظ تنبيه المديونية.');
  }

  Future<void> _editInvoicePhones() async {
    final current = _store.currentInvoicePhones;
    final ctrls = List.generate(
        3, (i) => TextEditingController(text: i < current.length ? current[i] : ''));
    final first = _store.invoicePhonesHistory.isEmpty;
    final now = DateTime.now();
    final nextRank = now.year * 12 + now.month; // الشهر القادم (0-based + 1)
    final nextLabel =
        '${kArabicMonthNames[nextRank % 12]} ${nextRank ~/ 12}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('الأرقام الظاهرة بالفاتورة'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < 3; i++) ...[
                TextField(
                  controller: ctrls[i],
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'رقم ${i + 1}${i == 0 ? '' : ' (اختياري)'}',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                first
                    ? 'ستظهر الأرقام في كل الفواتير.'
                    : 'الأرقام الجديدة تظهر في فواتير $nextLabel وما بعدها، والفواتير السابقة تبقى بأرقامها.',
                style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final phones =
        ctrls.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();
    if (phones.join(',') == current.join(',')) return;
    _store.invoicePhonesHistory.add({
      'phones': phones,
      'fromRank': first ? 0 : nextRank,
      'by': 'المسؤول',
      'date': formatFullTimestamp(DateTime.now()),
    });
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'تغيير أرقام الفاتورة — المسؤول',
      details: 'الأرقام: ${current.isEmpty ? '(لا شيء)' : current.join(' - ')} ← '
          '${phones.isEmpty ? '(لا شيء)' : phones.join(' - ')}'
          '${first ? ' (لكل الفواتير)' : ' — تسري من $nextLabel'}.',
      actor: 'المسؤول',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack(first
        ? 'تم حفظ الأرقام وتظهر في الفواتير.'
        : 'تم الحفظ. الأرقام الجديدة تظهر من فواتير $nextLabel.');
  }

  Future<void> _editPaymentAccounts() async {
    final kuraimi = TextEditingController(text: _store.kuraimiAccount);
    final jaib = TextEditingController(text: _store.jaibWalletAccount);
    final other = TextEditingController(text: _store.customPaymentAccount);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حسابات الدفع والتحويل'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: kuraimi,
                decoration: const InputDecoration(
                    labelText: 'حساب بنك الكريمي', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: jaib,
                decoration: const InputDecoration(
                    labelText: 'حساب محفظة جيب', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: other,
                decoration: const InputDecoration(
                    labelText: 'حساب آخر (تحويل بنكي)', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    _store.kuraimiAccount = kuraimi.text.trim();
    _store.jaibWalletAccount = jaib.text.trim();
    _store.customPaymentAccount = other.text.trim();
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'تحديث حسابات الدفع والتحويل — المسؤول',
      details: 'تم تحديث حسابات الدفع التي تظهر للعملاء.',
      actor: 'المسؤول',
    );
    await _saveStore();
    _showSnack('تم حفظ حسابات الدفع.');
  }

  // ---------------- الموظفين ----------------
  Future<void> _openStaffManagementPage() {
    final nameCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final empCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    return _pushThemedPage('الموظفين', 'إضافة موظف وتعديل البيانات', (setLocal) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('إضافة موظف',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'اسم الموظف', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                      labelText: 'اسم المستخدم', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'كلمة المرور',
                      helperText: '8 أحرف على الأقل مع حروف وأرقام',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: empCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رقم الموظف', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رقم الجوال (يظهر في الفواتير التي يقرأها)',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final err = _validateStaffInput(
                        name: nameCtrl.text,
                        username: userCtrl.text,
                        password: passCtrl.text,
                        empNo: empCtrl.text);
                    if (err != null) {
                      _showSnack(err, isError: true);
                      return;
                    }
                    final st = StaffAccount(
                      name: nameCtrl.text.trim(),
                      employeeNumber: empCtrl.text.trim(),
                      username: userCtrl.text.trim(),
                      password: PasswordSecurityUtil.hashPassword(passCtrl.text.trim()),
                      phone: phoneCtrl.text.trim(),
                    );
                    _store.staffAccounts.add(st);
                    _addLog(
                      category: 'admin_ops',
                      monthKey: _selectedMonthFilter,
                      title: 'إضافة موظف — ${st.name}',
                      details: 'تمت إضافة الموظف ${st.name} (اسم المستخدم: ${st.username}، رقم: ${st.employeeNumber}).',
                      actor: 'المسؤول',
                    );
                    await _saveStore();
                    for (final c in [nameCtrl, userCtrl, passCtrl, empCtrl, phoneCtrl]) {
                      c.clear();
                    }
                    setLocal(() {});
                    if (mounted) setState(() {});
                    _showSnack('تمت إضافة الموظف.');
                  },
                  icon: const Icon(Icons.person_add),
                  label: const Text('إضافة موظف'),
                ),
              ],
            ),
          ),
          SettingsTile(
            icon: Icons.manage_accounts,
            title: 'تعديل بيانات الموظفين',
            subtitle: '${_store.staffAccounts.where((x) => !x.isDismissed).length} موظف'
                '${_store.staffAccounts.any((x) => x.isDismissed) ? ' • المُقالون: ${_store.staffAccounts.where((x) => x.isDismissed).length}' : ''}',
            onTap: () async {
              await _openStaffEditList();
              setLocal(() {});
            },
          ),
        ],
      );
    });
  }

  String? _validateStaffInput({
    required String name,
    required String username,
    required String password,
    required String empNo,
    StaffAccount? editing,
    bool passwordOptional = false,
  }) {
    if (name.trim().isEmpty) return 'اسم الموظف مطلوب.';
    if (!isValidMultilingualUsername(username)) {
      return 'اسم المستخدم غير صالح (بدون مسافات، حتى 64 حرفاً).';
    }
    final u = username.trim().toLowerCase();
    final taken = _store.staffAccounts.any(
            (a) => a != editing && a.username.trim().toLowerCase() == u) ||
        _store.adminUsername.trim().toLowerCase() == u;
    if (taken) return 'اسم المستخدم مستخدم مسبقاً.';
    if (!(passwordOptional && password.trim().isEmpty) &&
        !isStrongPassword(password.trim())) {
      return 'كلمة المرور ضعيفة: 8 أحرف على الأقل مع حروف وأرقام.';
    }
    if (empNo.trim().isNotEmpty &&
        _store.staffAccounts.any(
            (a) => a != editing && a.employeeNumber.trim() == empNo.trim())) {
      return 'رقم الموظف مستخدم مسبقاً.';
    }
    return null;
  }

  Future<void> _openStaffEditList() {
    return _pushThemedPage('تعديل بيانات الموظفين', 'اضغط على الموظف للتعديل', (setLocal) {
      if (_store.staffAccounts.isEmpty) {
        return const Center(
            child: Text('لا يوجد موظفون بعد',
                style: TextStyle(color: Colors.white, fontSize: 15)));
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          for (final st in _store.staffAccounts.where((x) => !x.isDismissed))
            GlassCard(
              accent: st.isActive ? DawadiyaColors.success : DawadiyaColors.danger,
              onTap: () async {
                await _editStaffDialog(st);
                setLocal(() {});
              },
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: DawadiyaColors.ice,
                    child: Icon(st.isActive ? Icons.person : Icons.person_off,
                        color: DawadiyaColors.blue),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(st.name,
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: DawadiyaColors.text)),
                        Text('${st.username} • رقم ${st.employeeNumber.isEmpty ? '-' : st.employeeNumber}',
                            style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                  ),
                  Text(st.isActive ? 'نشط' : 'موقوف',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: st.isActive
                              ? DawadiyaColors.success
                              : DawadiyaColors.danger)),
                ],
              ),
            ),
          _dismissedSection(
            'الموظفون المُقالون',
            [
              for (final st in _store.staffAccounts.where((x) => x.isDismissed))
                (kind: 'staff', username: st.username, name: st.name,
                 at: st.dismissedAt, by: st.dismissedBy)
            ],
            canRestore: _session?.role == UserRoleType.admin,
            onChanged: () => setLocal(() {}),
          ),
        ],
      );
    });
  }

  Future<void> _editStaffDialog(StaffAccount st) async {
    final nameCtrl = TextEditingController(text: st.name);
    final userCtrl = TextEditingController(text: st.username);
    final passCtrl = TextEditingController();
    final empCtrl = TextEditingController(text: st.employeeNumber);
    final phoneCtrl = TextEditingController(text: st.phone);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تعديل بيانات ${st.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'اسم الموظف', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                      labelText: 'اسم المستخدم', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'كلمة مرور جديدة (اتركها فارغة لعدم التغيير)',
                      border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: empCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رقم الموظف', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رقم الجوال', border: OutlineInputBorder())),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(ctx, 'toggle'),
                      icon: Icon(st.isActive ? Icons.pause_circle : Icons.play_circle),
                      label: Text(st.isActive ? 'إيقاف الحساب' : 'تفعيل الحساب'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DawadiyaColors.danger,
                        side: const BorderSide(color: DawadiyaColors.danger),
                      ),
                      onPressed: () => Navigator.pop(ctx, 'delete'),
                      icon: const Icon(Icons.person_remove),
                      label: const Text('إقالة'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: const Text('حفظ التعديلات')),
        ],
      ),
    );
    if (action == null) return;
    if (action == 'toggle') {
      st.isActive = !st.isActive;
      _addLog(
        category: 'admin_ops',
        monthKey: _selectedMonthFilter,
        title: '${st.isActive ? 'تفعيل' : 'إيقاف'} حساب موظف — ${st.name}',
        details: 'تم ${st.isActive ? 'تفعيل' : 'إيقاف'} حساب الموظف ${st.name} (${st.username}).',
        actor: 'المسؤول',
      );
      await _saveStore();
      if (mounted) setState(() {});
      _showSnack(st.isActive ? 'تم تفعيل الحساب.' : 'تم إيقاف الحساب.');
      return;
    }
    if (action == 'delete') {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('إقالة الموظف'),
          content: Text('ينتقل ${st.name} لأرشيف «المُقالون» ويطلع من التطبيق فوراً. '
              'اسمه يبقى في فواتير الأشهر اللي قرأها وفي السجل، وتقدر ترجّعه.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إقالة')),
          ],
        ),
      );
      if (ok != true) return;
      if (await _setDismissed('staff', st.username, st.name, true)) {
        _showSnack('تمت إقالة ${st.name}.');
      }
      return;
    }
    // حفظ
    final err = _validateStaffInput(
      name: nameCtrl.text,
      username: userCtrl.text,
      password: passCtrl.text,
      empNo: empCtrl.text,
      editing: st,
      passwordOptional: true,
    );
    if (err != null) {
      _showSnack(err, isError: true);
      return;
    }
    final oldUser = st.username;
    st.name = nameCtrl.text.trim();
    st.username = userCtrl.text.trim();
    st.employeeNumber = empCtrl.text.trim();
    st.phone = phoneCtrl.text.trim();
    final passChanged = passCtrl.text.trim().isNotEmpty;
    if (passChanged) {
      st.password = PasswordSecurityUtil.hashPassword(passCtrl.text.trim());
    }
    _addLog(
      category: 'admin_ops',
      monthKey: _selectedMonthFilter,
      title: 'تعديل بيانات موظف — ${st.name}',
      details: 'تم تعديل بيانات الموظف ${st.name}'
          '${oldUser != st.username ? ' | اسم المستخدم: $oldUser ← ${st.username}' : ''}'
          '${passChanged ? ' | تم تغيير كلمة المرور' : ''}.',
      actor: 'المسؤول',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم حفظ بيانات الموظف.');
  }

  Widget _darkModeTile() {
    return SettingsTile(
      icon: Icons.dark_mode,
      title: 'الوضع الليلي',
      subtitle: 'ألوان داكنة مريحة للعين',
      trailing: Switch(
        value: DawadiyaTheme.isDark,
        onChanged: (v) async {
          DawadiyaTheme.dark.value = v;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool(kDarkModePrefKey, v);
          if (mounted) setState(() {});
        },
      ),
    );
  }

  String get _currentMonthLabel {
    final now = DateTime.now();
    return '${kArabicMonthNames[now.month - 1]} ${now.year}';
  }

  MeterRecord _newImportedMeter({
    required String name,
    required String meterNumber,
    String accountNumber = '',
    String zone = '',
    String square = '',
    String phone = '',
    double lastReading = 0,
    double openingBalance = 0,
    String password = '',
    required String defaultPasswordHash,
  }) {
    final custom = password.trim().length >= 4;
    return MeterRecord(
      id: '${DateTime.now().microsecondsSinceEpoch}$meterNumber',
      clientName: name,
      meterUsername: meterNumber,
      meterNumber: meterNumber,
      accountNumber: accountNumber,
      zoneName: zone,
      squareName: square,
      phone: phone,
      // الكلمة المؤقتة تُشفَّر مرة واحدة لكل عملية (أسرع مع آلاف العدادات)،
      // والعميل يغيّرها أول دخول
      password: custom
          ? PasswordSecurityUtil.hashPassword(password.trim())
          : defaultPasswordHash,
      previousReading: lastReading,
      currentReading: lastReading,
      tariffPerUnit: _store.defaultUnitPrice,
      billedMonths: [],
      createdMonth: _currentMonthLabel,
      openingBalance: openingBalance,
    );
  }

  // ---------------- استيراد Excel ----------------
  Future<void> _openExcelImportPage() {
    return _pushThemedPage('استيراد العدادات', 'من ملف Excel', (setLocal) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Text(
              '1) نزّل النموذج وعبّئه (سطر لكل عميل).\n'
              '2) اختر الملف، وسيُفحص قبل الإضافة.\n'
              'الأعمدة: ${kImportColumns.join('، ')}.',
              style: TextStyle(color: DawadiyaColors.text, height: 1.6),
            ),
          ),
          SettingsTile(
            icon: Icons.download,
            title: 'تنزيل نموذج Excel',
            subtitle: 'ملف جاهز بالأعمدة ومثال',
            onTap: () async {
              try {
                await InvoiceExporter.shareBytes(
                  Uint8List.fromList(buildImportTemplate()),
                  fileName: 'dawadiya_meters_template.xlsx',
                  mimeType:
                      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                );
              } catch (e) {
                _showSnack('تعذر إنشاء النموذج: $e', isError: true);
              }
            },
          ),
          SettingsTile(
            icon: Icons.upload_file,
            title: 'اختيار الملف واستيراده',
            subtitle: 'ملف .xlsx',
            onTap: () async {
              await _runExcelImport();
              setLocal(() {});
            },
          ),
        ],
      );
    });
  }

  Future<void> _runExcelImport() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    final bytes = picked?.files.single.bytes;
    if (bytes == null) return;
    final ImportResult result;
    try {
      result = parseMeterImport(
          bytes, _store.meters.map((m) => m.meterNumber.trim()).toSet());
    } catch (e) {
      _showSnack('تعذر قراءة الملف: $e', isError: true);
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('نتيجة فحص الملف'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('✅ ${result.ready.length} عداد جاهز للإضافة',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(
                    'الرصيد السابق الإجمالي: ${result.ready.fold<double>(0, (a, r) => a + r.openingBalance).toStringAsFixed(2)} ر.ي'),
                if (result.problems.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('⚠️ ${result.problems.length} سطر فيه مشكلة (لن يُضاف):',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: DawadiyaColors.danger)),
                  for (final p in result.problems.take(50))
                    Text('• $p', style: const TextStyle(fontSize: 12.5)),
                  if (result.problems.length > 50)
                    Text('… و${result.problems.length - 50} أخرى'),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: result.ready.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: Text('إضافة ${result.ready.length} عداد')),
        ],
      ),
    );
    if (ok != true) return;
    var defaultHash = '';
    if (result.ready.any((r) => r.password.trim().length < 4)) {
      final temp = await _askTempPassword(
          'بعض العملاء ما لهم كلمة مرور في الملف. اكتب كلمة مرور مؤقتة لهم، وكل عميل يغيّرها أول دخول.');
      if (temp == null) return;
      defaultHash = PasswordSecurityUtil.hashPassword(temp);
    }
    for (final r in result.ready) {
      final imported = _newImportedMeter(
        defaultPasswordHash: defaultHash,
        name: r.clientName,
        meterNumber: r.meterNumber,
        accountNumber: r.accountNumber,
        zone: r.zone,
        square: r.square,
        phone: r.phone,
        lastReading: r.lastReading,
        openingBalance: r.openingBalance,
        password: r.password,
      );
      _store.meters.add(imported);
      _sync?.sendNewMeter(imported);
    }
    _addLog(
      category: 'meter_add',
      monthKey: _currentMonthLabel,
      title: 'استيراد عدادات من Excel — ${_actorLabel(_session!)}',
      details: 'تم استيراد ${result.ready.length} عداد'
          '${result.problems.isEmpty ? '' : ' وتجاهل ${result.problems.length} سطر فيه مشكلة'}.',
      actor: _actorLabel(_session!),
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم استيراد ${result.ready.length} عداد.');
  }

  /// كلمة المرور المؤقتة: 4 أحرف على الأقل، وما تكون من الكلمات المعروفة
  String? _tempPasswordError(String p) {
    if (p.length < 4) return 'اكتب كلمة مرور مؤقتة للعميل (4 أحرف أو أرقام على الأقل).';
    if (DawadiyaStore.knownDefaultPasswords.contains(p)) {
      return 'كلمة المرور $p سهلة ومعروفة، اختر غيرها.';
    }
    return null;
  }

  Future<String?> _askTempPassword(String message) async {
    final ctrl = TextEditingController();
    String? err;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('كلمة مرور مؤقتة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, style: const TextStyle(fontSize: 13.5)),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: InputDecoration(
                    labelText: 'كلمة المرور المؤقتة',
                    errorText: err,
                    border: const OutlineInputBorder()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final e = _tempPasswordError(ctrl.text.trim());
                if (e != null) {
                  setLocal(() => err = e);
                  return;
                }
                Navigator.pop(ctx, ctrl.text.trim());
              },
              child: const Text('متابعة'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- الإضافة السريعة ----------------
  Future<void> _openQuickAddPage(SessionInfo session) {
    final zoneCtrl = TextEditingController();
    final squareCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final meterCtrl = TextEditingController();
    final readingCtrl = TextEditingController();
    final balanceCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final tempPassCtrl = TextEditingController();
    final nameFocus = FocusNode();
    int added = 0;
    String tempHash = '';
    String tempHashFor = '';
    return _pushThemedPage('إضافة سريعة', 'إدخال متتابع للعدادات', (setLocal) {
      Future<void> save() async {
        final name = nameCtrl.text.trim();
        final num = meterCtrl.text.trim();
        if (name.isEmpty || num.isEmpty) {
          _showSnack('الاسم ورقم العداد مطلوبان.', isError: true);
          return;
        }
        if (_store.meters.any((m) => m.meterNumber.trim() == num)) {
          _showSnack('رقم العداد $num موجود مسبقاً.', isError: true);
          return;
        }
        final reading = double.tryParse(readingCtrl.text.trim().isEmpty
            ? '0'
            : readingCtrl.text.trim());
        final balance = double.tryParse(balanceCtrl.text.trim().isEmpty
            ? '0'
            : balanceCtrl.text.trim());
        if (reading == null || reading < 0 || balance == null || balance < 0) {
          _showSnack('القراءة والرصيد يجب أن تكون أرقاماً صحيحة.', isError: true);
          return;
        }
        final temp = tempPassCtrl.text.trim();
        final tempErr = _tempPasswordError(temp);
        if (tempErr != null) {
          _showSnack(tempErr, isError: true);
          return;
        }
        if (tempHashFor != temp) {
          tempHash = PasswordSecurityUtil.hashPassword(temp);
          tempHashFor = temp;
        }
        final quick = _newImportedMeter(
          defaultPasswordHash: tempHash,
          name: name,
          meterNumber: num,
          accountNumber: num,
          zone: zoneCtrl.text.trim(),
          square: squareCtrl.text.trim(),
          phone: phoneCtrl.text.trim(),
          lastReading: reading,
          openingBalance: balance,
        );
        _store.meters.add(quick);
        _sync?.sendNewMeter(quick);
        _addLog(
          category: 'meter_add',
          monthKey: _currentMonthLabel,
          title: 'إضافة سريعة — ${_actorLabel(session)}',
          details:
              'العميل $name (عداد $num) | ${zoneCtrl.text.trim()} • ${squareCtrl.text.trim()} | '
              'آخر قراءة $reading | رصيد سابق ${balance.toStringAsFixed(2)}.',
          actor: _actorLabel(session),
        );
        await _saveStore(persistOnly: true);
        added++;
        for (final c in [nameCtrl, meterCtrl, readingCtrl, balanceCtrl, phoneCtrl]) {
          c.clear();
        }
        setLocal(() {});
        if (mounted) setState(() {});
        nameFocus.requestFocus();
        _showSnack('تمت إضافة $name ✓');
      }

      InputDecoration deco(String l) => InputDecoration(
          labelText: l, isDense: true, border: const OutlineInputBorder());
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('المكان (يبقى محفوظاً للعملاء التاليين)',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: zoneCtrl,
                        decoration: deco('المنطقة').copyWith(
                          suffixIcon: _suggestionsButton(
                              zoneCtrl, _knownZones(), () => setLocal(() {})),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: squareCtrl,
                        decoration: deco('المربع').copyWith(
                          suffixIcon: _suggestionsButton(squareCtrl,
                              _knownSquares(zoneCtrl.text), () => setLocal(() {})),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: tempPassCtrl,
                  decoration: deco('كلمة مرور مؤقتة للعملاء').copyWith(
                      helperText: 'كل عميل يغيّرها أول دخول'),
                ),
              ],
            ),
          ),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                    controller: nameCtrl,
                    focusNode: nameFocus,
                    autofocus: true,
                    textInputAction: TextInputAction.next,
                    decoration: deco('اسم العميل')),
                const SizedBox(height: 8),
                TextField(
                    controller: meterCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textInputAction: TextInputAction.next,
                    decoration: deco('رقم العداد')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                          controller: readingCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          textInputAction: TextInputAction.next,
                          decoration: deco('آخر قراءة')),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                          controller: balanceCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          textInputAction: TextInputAction.next,
                          decoration: deco('المتأخرات')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onSubmitted: (_) => save(),
                    decoration: deco('الجوال (اختياري)')),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: save,
                  icon: const Icon(Icons.save),
                  label: const Text('حفظ والتالي'),
                ),
                if (added > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('تمت إضافة $added عداد في هذه الجلسة',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: DawadiyaColors.muted)),
                  ),
              ],
            ),
          ),
        ],
      );
    });
  }

  Future<String?> _askBackupPassword(String title, String hint) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(hint, style: TextStyle(fontSize: 13, color: DawadiyaColors.muted)),
            const SizedBox(height: 8),
            TextField(
              controller: ctrl,
              obscureText: true,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('متابعة')),
        ],
      ),
    );
    if (ok != true) return null;
    if (ctrl.text.trim().length < 4) {
      _showSnack('كلمة الحماية 4 أحرف على الأقل.', isError: true);
      return null;
    }
    return ctrl.text.trim();
  }

  int get _pendingApprovals =>
      _store.approvalRequests.where((r) => r['status'] == 'pending').length;

  // ---------------- الجلسات ----------------
  Future<void> _openSessionsPage() {
    return _pushThemedPage('الجلسات', 'الأجهزة المسجّل دخولها الآن', (setLocal) {
      final s = _session!;
      final now = DateTime.now();
      final active = _store.adminSessions.where((r) {
        if (!r.isActive) return false;
        final ends = DateTime.tryParse(r.endsAt);
        if (ends != null && now.isAfter(ends)) return false;
        final acc = r.account.isEmpty ? _store.adminUsername : r.account;
        return s.isOwner || acc == s.username;
      }).toList();
      String who(AdminLoginSession r) {
        final acc = r.account.isEmpty ? _store.adminUsername : r.account;
        if (acc == _store.adminUsername) return 'المالك';
        for (final a in _store.adminAccounts) {
          if (a.username == acc) return 'المسؤول: ${a.name}';
        }
        return acc;
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          if (active.length > 1)
            GlassCard(
              color: DawadiyaColors.tint(const Color(0xFFFFF3E0)),
              child: const Text(
                '⚠️ يوجد أكثر من جلسة مفتوحة. الجلسة الأقدم تنتهي تلقائياً بعد 24 ساعة من دخول الأحدث، ويمكنك إنهاؤها الآن.',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          for (final r in active)
            GlassCard(
              accent: r.sessionId == s.sessionId
                  ? DawadiyaColors.success
                  : DawadiyaColors.warning,
              child: Row(
                children: [
                  const Icon(Icons.smartphone, color: DawadiyaColors.blue, size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            '${who(r)}${r.sessionId == s.sessionId ? ' — هذا الجهاز' : ''}',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: DawadiyaColors.text)),
                        Text('دخول: ${r.loginTime}',
                            style: const TextStyle(fontSize: 12.5)),
                        if (r.endsAt.isNotEmpty)
                          Text(
                              'تنتهي: ${formatFullTimestamp(DateTime.parse(r.endsAt))}',
                              style: const TextStyle(
                                  fontSize: 12.5, color: DawadiyaColors.warning)),
                      ],
                    ),
                  ),
                  if (r.sessionId != s.sessionId)
                    TextButton(
                      onPressed: () async {
                        r.isActive = false;
                        _addSecurityEvent(
                          eventType: 'إنهاء جلسة',
                          description: 'تم إنهاء جلسة ${who(r)} يدوياً.',
                        );
                        await _saveStore(persistOnly: true);
                        setLocal(() {});
                      },
                      style: TextButton.styleFrom(
                          foregroundColor: DawadiyaColors.danger),
                      child: const Text('إنهاء'),
                    ),
                ],
              ),
            ),
        ],
      );
    });
  }

  // ---------------- إدارة المسؤولين (للمالك) ----------------
  Future<void> _openAdminsManagementPage() {
    final nameCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    return _pushThemedPage('إدارة المسؤولين', 'المالك فقط', (setLocal) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('إضافة مسؤول',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 10),
                TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                        labelText: 'اسم المسؤول', border: OutlineInputBorder())),
                const SizedBox(height: 8),
                TextField(
                    controller: userCtrl,
                    decoration: const InputDecoration(
                        labelText: 'اسم المستخدم', border: OutlineInputBorder())),
                const SizedBox(height: 8),
                TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                        labelText: 'كلمة المرور',
                        helperText: '8 أحرف على الأقل مع حروف وأرقام',
                        border: OutlineInputBorder())),
                const SizedBox(height: 8),
                TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                        labelText: 'رقم الجوال', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final err = _validateAdminInput(
                        nameCtrl.text, userCtrl.text, passCtrl.text, null, false);
                    if (err != null) {
                      _showSnack(err, isError: true);
                      return;
                    }
                    final a = AdminAccount(
                      id: 'ADM${DateTime.now().microsecondsSinceEpoch}',
                      name: nameCtrl.text.trim(),
                      username: userCtrl.text.trim(),
                      password: PasswordSecurityUtil.hashPassword(passCtrl.text.trim()),
                      phone: phoneCtrl.text.trim(),
                    );
                    _store.adminAccounts.add(a);
                    _addLog(
                      category: 'admin_ops',
                      monthKey: _selectedMonthFilter,
                      title: 'إضافة مسؤول — ${a.name}',
                      details: 'أضاف المالك المسؤول ${a.name} (${a.username}).',
                      actor: 'المالك',
                    );
                    await _saveStore();
                    for (final c in [nameCtrl, userCtrl, passCtrl, phoneCtrl]) {
                      c.clear();
                    }
                    setLocal(() {});
                    _showSnack('تمت إضافة المسؤول.');
                  },
                  icon: const Icon(Icons.person_add),
                  label: const Text('إضافة مسؤول'),
                ),
              ],
            ),
          ),
          for (final a in _store.adminAccounts.where((x) => !x.isDismissed))
            GlassCard(
              accent: a.isActive ? DawadiyaColors.success : DawadiyaColors.danger,
              onTap: () async {
                await _editAdminDialog(a);
                setLocal(() {});
              },
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: DawadiyaColors.ice,
                    child: Icon(
                        a.isActive ? Icons.admin_panel_settings : Icons.block,
                        color: DawadiyaColors.blue),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(a.name,
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: DawadiyaColors.text)),
                        Text(a.username, style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                  ),
                  Text(a.isActive ? 'نشط' : 'موقوف',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: a.isActive
                              ? DawadiyaColors.success
                              : DawadiyaColors.danger)),
                ],
              ),
            ),
          _dismissedSection(
            'المسؤولون المُقالون',
            [
              for (final a in _store.adminAccounts.where((x) => x.isDismissed))
                (kind: 'admin', username: a.username, name: a.name,
                 at: a.dismissedAt, by: a.dismissedBy)
            ],
            canRestore: _session?.isOwner ?? false,
            onChanged: () => setLocal(() {}),
          ),
        ],
      );
    });
  }

  /// أرشيف «المُقالون»: مقفول، ينفتح بضغطة، وفيه زر إرجاع لمن له الصلاحية
  Widget _dismissedSection(
    String title,
    List<({String kind, String username, String name, String at, String by})> items, {
    required bool canRestore,
    required VoidCallback onChanged,
  }) {
    if (items.isEmpty) return const SizedBox.shrink();
    return GlassCard(
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.inventory_2_outlined),
          title: Text('$title (${items.length})',
              style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
          children: [
            for (final it in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(it.name, style: TextStyle(color: DawadiyaColors.text)),
                subtitle: Text('${it.username} • أُقيل ${it.at}${it.by.isEmpty ? '' : ' — ${it.by}'}',
                    style: const TextStyle(fontSize: 12)),
                trailing: canRestore
                    ? TextButton.icon(
                        onPressed: () async {
                          if (await _setDismissed(it.kind, it.username, it.name, false)) {
                            _showSnack('رجع ${it.name} للعمل.');
                            onChanged();
                          }
                        },
                        icon: const Icon(Icons.undo),
                        label: const Text('إرجاع'),
                      )
                    : null,
              ),
          ],
        ),
      ),
    );
  }

  /// إقالة أو إرجاع موظف/مسؤول (عبر السيرفر حتى ينطبق على كل الجوالات)
  Future<bool> _setDismissed(String kind, String username, String name, bool dismiss) async {
    final sync = _sync;
    if (sync != null && sync.loggedIn) {
      final err = await sync.sendNow(dismiss ? 'dismiss_account' : 'restore_account',
          {'kind': kind, 'username': username});
      if (err != null) {
        _showSnack(err, isError: true);
        return false;
      }
      await sync.pull(full: true);
    } else {
      final now = formatFullTimestamp(DateTime.now());
      final by = _session == null ? '' : _actorLabel(_session!);
      if (kind == 'admin') {
        for (final a in _store.adminAccounts) {
          if (a.username == username) {
            a.dismissedAt = dismiss ? now : '';
            a.dismissedBy = dismiss ? by : '';
            a.isActive = !dismiss;
          }
        }
      } else {
        for (final st in _store.staffAccounts) {
          if (st.username == username) {
            st.dismissedAt = dismiss ? now : '';
            st.dismissedBy = dismiss ? by : '';
            st.isActive = !dismiss;
          }
        }
      }
    }
    _addLog(
      category: 'admin_ops',
      monthKey: _selectedMonthFilter,
      title: '${dismiss ? 'إقالة' : 'إرجاع'} ${kind == 'admin' ? 'مسؤول' : 'موظف'} — $name',
      details: '${dismiss ? 'أُقيل' : 'رجع للعمل'}: $name ($username).',
      actor: _session == null ? '' : _actorLabel(_session!),
    );
    await _saveStore(persistOnly: true);
    if (mounted) setState(() {});
    return true;
  }

  String? _validateAdminInput(String name, String user, String pass,
      AdminAccount? editing, bool passOptional) {
    if (name.trim().isEmpty) return 'اسم المسؤول مطلوب.';
    if (!isValidAdminUsername(user)) return 'اسم المستخدم غير صالح.';
    final u = user.trim().toLowerCase();
    if (u == _store.adminUsername.trim().toLowerCase() ||
        _store.adminAccounts
            .any((a) => a != editing && a.username.trim().toLowerCase() == u) ||
        _store.staffAccounts.any((a) => a.username.trim().toLowerCase() == u)) {
      return 'اسم المستخدم مستخدم مسبقاً.';
    }
    if (!(passOptional && pass.trim().isEmpty) && !isStrongPassword(pass.trim())) {
      return 'كلمة المرور ضعيفة: 8 أحرف على الأقل مع حروف وأرقام.';
    }
    return null;
  }

  Future<void> _editAdminDialog(AdminAccount a) async {
    final nameCtrl = TextEditingController(text: a.name);
    final userCtrl = TextEditingController(text: a.username);
    final passCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: a.phone);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تعديل ${a.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'الاسم', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                      labelText: 'اسم المستخدم', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'كلمة مرور جديدة (اختياري)',
                      border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رقم الجوال', border: OutlineInputBorder())),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(ctx, 'toggle'),
                      icon: Icon(a.isActive ? Icons.pause_circle : Icons.play_circle),
                      label: Text(a.isActive ? 'إيقاف' : 'تفعيل'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DawadiyaColors.danger,
                        side: const BorderSide(color: DawadiyaColors.danger),
                      ),
                      onPressed: () => Navigator.pop(ctx, 'delete'),
                      icon: const Icon(Icons.person_remove),
                      label: const Text('إقالة'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (action == null) return;
    void endSessions() {
      for (final r in _store.adminSessions) {
        if (r.account == a.username) r.isActive = false;
      }
    }

    if (action == 'toggle') {
      a.isActive = !a.isActive;
      if (!a.isActive) endSessions();
      _addLog(
        category: 'admin_ops',
        monthKey: _selectedMonthFilter,
        title: '${a.isActive ? 'تفعيل' : 'إيقاف'} مسؤول — ${a.name}',
        details: 'المالك ${a.isActive ? 'فعّل' : 'أوقف'} حساب المسؤول ${a.name} (${a.username}).',
        actor: 'المالك',
      );
    } else if (action == 'delete') {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('إقالة المسؤول'),
          content: Text('ينتقل ${a.name} لأرشيف «المُقالون» ويطلع من التطبيق فوراً. '
              'عملياته تبقى في السجل، وتقدر ترجّعه.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إقالة')),
          ],
        ),
      );
      if (ok != true) return;
      endSessions();
      if (await _setDismissed('admin', a.username, a.name, true)) {
        _showSnack('تمت إقالة ${a.name}.');
      }
      return;
    } else {
      final err = _validateAdminInput(
          nameCtrl.text, userCtrl.text, passCtrl.text, a, true);
      if (err != null) {
        _showSnack(err, isError: true);
        return;
      }
      final oldUser = a.username;
      a.name = nameCtrl.text.trim();
      a.username = userCtrl.text.trim();
      a.phone = phoneCtrl.text.trim();
      final passChanged = passCtrl.text.trim().isNotEmpty;
      if (passChanged) {
        a.password = PasswordSecurityUtil.hashPassword(passCtrl.text.trim());
      }
      if (passChanged || oldUser != a.username) {
        for (final r in _store.adminSessions) {
          if (r.account == oldUser) r.isActive = false;
        }
      }
      _addLog(
        category: 'admin_ops',
        monthKey: _selectedMonthFilter,
        title: 'تعديل بيانات مسؤول — ${a.name}',
        details: 'عدّل المالك بيانات المسؤول ${a.name}'
            '${oldUser != a.username ? ' | اسم المستخدم: $oldUser ← ${a.username}' : ''}'
            '${passChanged ? ' | تم تغيير كلمة المرور' : ''}.',
        actor: 'المالك',
      );
    }
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم الحفظ.');
  }

  // ---------------- موافقة المالك على العمليات الحساسة ----------------
  bool _executingApproval = false;

  /// يرجع true إذا كان المنفّذ هو المالك (أو أثناء تنفيذ طلب موافَق عليه).
  /// إذا كان مسؤولاً، يُسجَّل طلب للمالك ويرجع false.
  Future<bool> _ownerGate(String type, String title, Map<String, dynamic> params) async {
    final s = _session;
    if (s == null || s.role != UserRoleType.admin) return false;
    if (s.isOwner || _executingApproval) return true;
    final dup = _store.approvalRequests.any((r) =>
        r['status'] == 'pending' &&
        r['type'] == type &&
        jsonEncode(r['params']) == jsonEncode(params));
    if (dup) {
      _showSnack('يوجد طلب مماثل بانتظار موافقة المالك.', isError: true);
      return false;
    }
    final reqId = 'REQ${DateTime.now().microsecondsSinceEpoch}';
    _store.approvalRequests.insert(0, {
      'id': reqId,
      'type': type,
      'title': title,
      'params': params,
      'requestedBy': _actorLabel(s),
      'date': formatFullTimestamp(DateTime.now()),
      'status': 'pending',
    });
    // مع السيرفر: الطلب يوصل جوال المالك فوراً، وهو يوافق من جواله
    _sync?.send('request_approval',
        {'id': reqId, 'type': type, 'title': title, 'params': params});
    _addLog(
      category: 'admin_ops',
      monthKey: _selectedMonthFilter,
      title: 'طلب موافقة المالك — $title',
      details: '${_actorLabel(s)} طلب: $title.',
      actor: _actorLabel(s),
    );
    await _saveStore();
    _showSnack('هذه العملية تحتاج موافقة المالك، وتم إرسال الطلب.');
    return false;
  }

  Future<void> _openApprovalsPage() {
    return _pushThemedPage('طلبات الموافقة', 'عمليات طلبها المسؤولون', (setLocal) {
      final reqs = _store.approvalRequests;
      if (reqs.isEmpty) {
        return const Center(
            child: Text('لا توجد طلبات',
                style: TextStyle(color: Colors.white, fontSize: 15)));
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          for (final r in reqs)
            GlassCard(
              accent: r['status'] == 'pending'
                  ? DawadiyaColors.warning
                  : r['status'] == 'approved'
                      ? DawadiyaColors.success
                      : DawadiyaColors.danger,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${r['title']}',
                      style: TextStyle(
                          fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                  Text('${r['requestedBy']} • ${r['date']}',
                      style: const TextStyle(fontSize: 12.5)),
                  if (r['status'] != 'pending')
                    Text(r['status'] == 'approved' ? 'تمت الموافقة ✅' : 'مرفوض ❌',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (r['status'] == 'pending')
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () async {
                              await _decideApproval(r, true);
                              setLocal(() {});
                            },
                            child: const Text('موافقة وتنفيذ'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: DawadiyaColors.danger,
                              side: const BorderSide(color: DawadiyaColors.danger),
                            ),
                            onPressed: () async {
                              await _decideApproval(r, false);
                              setLocal(() {});
                            },
                            child: const Text('رفض'),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      );
    });
  }

  Future<void> _decideApproval(Map<String, dynamic> r, bool approve) async {
    final s = _session;
    if (s == null || !s.isOwner) return;
    // مع السيرفر: السيرفر ينفذ العملية نفسها بعد الموافقة
    final sync = _sync;
    if (sync != null && sync.loggedIn) {
      final err = await sync.sendNow('decide_approval', {'id': r['id'], 'approve': approve});
      if (err != null) {
        _showSnack(err, isError: true);
        await sync.pull();
        return;
      }
      await sync.pull(full: true);
      _addLog(
        category: 'admin_ops',
        monthKey: _selectedMonthFilter,
        title: '${approve ? 'موافقة' : 'رفض'} المالك — ${r['title']}',
        details: 'طلب ${r['requestedBy']}.',
        actor: 'المالك',
      );
      await _saveStore(persistOnly: true);
      if (mounted) setState(() {});
      _showSnack(approve ? 'تمت الموافقة والتنفيذ ✅' : 'تم رفض الطلب.');
      return;
    }
    if (approve) {
      final p = Map<String, dynamic>.from(r['params'] as Map);
      MeterRecord? meterById(String? id) {
        for (final m in _store.meters) {
          if (m.id == id) return m;
        }
        return null;
      }

      _executingApproval = true;
      try {
        switch (r['type']) {
          case 'archive_meter':
            final m = meterById(p['meterId']?.toString());
            if (m != null) await _archiveMeter(s, m, '${p['month']}');
            break;
          case 'cancel_month_payments':
            final m = meterById(p['meterId']?.toString());
            if (m != null) await _cancelMonthPayments(s, m, '${p['month']}');
            break;
          case 'unit_price':
            await _applyUnitPrice((p['price'] as num).toDouble());
            break;
          case 'delete_staff':
            final st = _store.staffAccounts
                .where((a) => a.username == p['username'])
                .toList();
            if (st.isNotEmpty) {
              _store.staffAccounts.remove(st.first);
              _addLog(
                category: 'admin_ops',
                monthKey: _selectedMonthFilter,
                title: 'حذف موظف نهائياً — ${st.first.name}',
                details: 'بموافقة المالك على طلب ${r['requestedBy']}.',
                actor: 'المالك',
              );
            }
            break;
          case 'restore_backup':
            final parsed = jsonDecode('${p['json']}') as Map<String, dynamic>;
            _store = DawadiyaStore.fromJson(parsed);
            _addSecurityEvent(
              eventType: 'استعادة نسخة احتياطية',
              description: 'بموافقة المالك على طلب ${r['requestedBy']}.',
            );
            break;
        }
      } finally {
        _executingApproval = false;
      }
    }
    r['status'] = approve ? 'approved' : 'rejected';
    r['decidedAt'] = formatFullTimestamp(DateTime.now());
    _addLog(
      category: 'admin_ops',
      monthKey: _selectedMonthFilter,
      title: '${approve ? 'موافقة' : 'رفض'} المالك — ${r['title']}',
      details: 'طلب ${r['requestedBy']}.',
      actor: 'المالك',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack(approve ? 'تمت الموافقة والتنفيذ.' : 'تم رفض الطلب.');
  }

  // ---------------- الخصوصية والأمان ----------------
  Future<void> _openPrivacySecurityPage() {
    return _pushThemedPage('الخصوصية والأمان', 'حماية حساب المسؤول والبيانات', (setLocal) {
      final owner = _session?.isOwner ?? false;
      if (!owner) {
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
          children: [
            SettingsTile(
              icon: Icons.lock,
              title: 'كلمة المرور',
              subtitle: 'تتطلب كلمة المرور الحالية',
              onTap: () => _openChangeOwnPasswordDialog(_session!),
            ),
            SettingsTile(
              icon: Icons.devices,
              title: 'الجلسات',
              subtitle: 'الأجهزة المسجّل دخولها بحسابك الآن',
              onTap: _openSessionsPage,
            ),
          ],
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          SettingsTile(
            icon: Icons.devices,
            title: 'الجلسات',
            subtitle: 'الأجهزة المسجّل دخولها الآن',
            onTap: _openSessionsPage,
          ),
          SettingsTile(
            icon: Icons.person_pin,
            title: 'اسم المستخدم',
            subtitle: _store.adminUsername,
            onTap: () async {
              await _changeAdminUsername();
              setLocal(() {});
            },
          ),
          SettingsTile(
            icon: Icons.lock,
            title: 'كلمة المرور',
            subtitle: 'تتطلب كلمة المرور الحالية',
            onTap: () => _openChangeOwnPasswordDialog(_session!),
          ),
          SettingsTile(
            icon: Icons.email_outlined,
            title: 'البريد الإلكتروني',
            subtitle: _store.adminEmail.isEmpty ? 'غير مضاف' : _store.adminEmail,
            onTap: () async {
              await _changeAdminEmail();
              setLocal(() {});
            },
          ),
          SettingsTile(
            icon: Icons.verified_user,
            title: 'التحقق بخطوتين والسجل الأمني',
            subtitle: 'رمز PIN، فك الحظر، السجل الأمني',
            onTap: () => _openAdminControlCenterDialog(onlySection: 'security'),
          ),
          SettingsTile(
            icon: Icons.backup,
            title: 'النسخة الاحتياطية',
            subtitle: 'إنشاء نسخة أو استعادتها',
            onTap: () => _openAdminControlCenterDialog(onlySection: 'backup'),
          ),
        ],
      );
    });
  }

  Future<bool> _confirmAdminPassword(String title) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
              labelText: 'كلمة المرور الحالية', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('متابعة')),
        ],
      ),
    );
    if (ok != true) return false;
    if (!PasswordSecurityUtil.verifyPassword(ctrl.text, _store.adminPassword)) {
      _showSnack('كلمة المرور الحالية غير صحيحة.', isError: true);
      return false;
    }
    return true;
  }

  Future<void> _changeAdminUsername() async {
    if (!await _confirmAdminPassword('تغيير اسم المستخدم')) return;
    if (!mounted) return;
    final ctrl = TextEditingController(text: _store.adminUsername);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اسم المستخدم الجديد'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final u = ctrl.text.trim();
    if (!isValidAdminUsername(u)) {
      _showSnack('اسم المستخدم غير صالح.', isError: true);
      return;
    }
    if (_store.staffAccounts.any((a) => a.username.trim().toLowerCase() == u.toLowerCase())) {
      _showSnack('اسم المستخدم مستخدم لموظف.', isError: true);
      return;
    }
    final old = _store.adminUsername;
    _store.adminUsername = u;
    _addSecurityEvent(
      eventType: 'تغيير اسم المستخدم',
      description: 'تم تغيير اسم مستخدم المسؤول من $old إلى $u.',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم تغيير اسم المستخدم.');
  }

  Future<void> _changeAdminEmail() async {
    if (!await _confirmAdminPassword('تغيير البريد الإلكتروني')) return;
    if (!mounted) return;
    final ctrl = TextEditingController(text: _store.adminEmail);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('البريد الإلكتروني'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final e = ctrl.text.trim();
    if (e.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
      _showSnack('البريد الإلكتروني غير صحيح.', isError: true);
      return;
    }
    _store.adminEmail = e;
    _addSecurityEvent(
      eventType: 'تغيير البريد',
      description: 'تم تحديث البريد الإلكتروني للمسؤول.',
    );
    await _saveStore();
    _showSnack('تم حفظ البريد الإلكتروني.');
  }

  Widget _buildStaffShell(SessionInfo s) {
    const items = [
      DawadiyaNavItem(Icons.receipt_long, 'سجل العمليات'),
      DawadiyaNavItem(Icons.home_rounded, 'الرئيسية'),
      DawadiyaNavItem(Icons.headset_mic, 'الدعم الفني'),
      DawadiyaNavItem(Icons.settings, 'الإعدادات'),
    ];
    Widget body;
    switch (_staffTab) {
      case 0:
        body = _buildStaffOperationsPage(s);
        break;
      case 2:
        body = _buildSupportPage();
        break;
      case 3:
        body = _buildSettingsPage(s);
        break;
      default:
        body = Column(children: [
          DawadiyaHeader(
            title: 'القراءات',
            subtitle: 'الموظف: ${s.staffAccount?.name ?? s.displayName}',
          ),
          Expanded(child: _buildStaffWorkspace(s)),
        ]);
    }
    return _shellScaffold(
      body: body,
      items: items,
      index: _staffTab,
      onTab: (i) => setState(() => _staffTab = i),
    );
  }

  // ---------------- الرئيسية للعميل: سجل الفواتير ----------------
  Widget _buildClientHomePage(MeterRecord meter) {
    // كل الأشهر المفوترة تظهر للعميل، حتى لو كان مبلغها صفراً
    final months = MeterRecord.sortMonthsChronologically(meter.billedMonths)
        .reversed
        .toList();
    String stateOf(String m) {
      if (meter.amountForMonth(m) <= 0) return 'paid';
      if (meter.remainingForMonth(m) <= 0) return 'paid';
      if (meter.paidForMonth(m) > 0) return 'partial';
      return 'unpaid';
    }

    final visible = _invoiceFilter == 'all'
        ? months
        : months.where((m) => stateOf(m) == _invoiceFilter).toList();

    Widget filterChip(String key, String label, IconData icon, Color color) {
      final selected = _invoiceFilter == key;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
          selected: selected,
          showCheckmark: false,
          avatar: Icon(icon,
              size: 18, color: selected ? Colors.white : color),
          label: Text(label),
          labelStyle: TextStyle(
            fontWeight: FontWeight.bold,
            color: selected ? Colors.white : DawadiyaColors.text,
          ),
          selectedColor: DawadiyaColors.blue,
          backgroundColor: DawadiyaColors.tint(Colors.white),
          shape: const StadiumBorder(),
          onSelected: (_) => setState(() => _invoiceFilter = key),
        ),
      );
    }

    final due = meter.totalUnpaidAmount;
    return Column(
      children: [
        const DawadiyaHeader(
            title: 'فواتيري', subtitle: 'جميع فواتير المياه الخاصة بك'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
            children: [
              GlassCard(
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 28,
                      backgroundColor: DawadiyaColors.deep,
                      child: Icon(Icons.person, color: Colors.white, size: 30),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(meter.clientName,
                              style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                  color: DawadiyaColors.text)),
                          Text('رقم العداد: ${meter.meterNumber}',
                              style: const TextStyle(fontSize: 14.5)),
                        ],
                      ),
                    ),
                    Column(
                      children: [
                        Text('عدد الفواتير',
                            style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
                        Text('${months.length}',
                            style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                                color: DawadiyaColors.text)),
                      ],
                    ),
                  ],
                ),
              ),
              GlassCard(
                color: due > 0 ? DawadiyaColors.tint(const Color(0xFFFFF3E0)) : DawadiyaColors.tint(const Color(0xFFE8F5E9)),
                child: Row(
                  children: [
                    Icon(due > 0 ? Icons.error_outline : Icons.check_circle,
                        color: due > 0
                            ? DawadiyaColors.warning
                            : DawadiyaColors.success),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        due > 0
                            ? 'المبلغ المستحق عليك: ${due.toStringAsFixed(2)} ر.ي'
                            : 'لا توجد مستحقات عليك',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 15.5),
                      ),
                    ),
                    if (meter.walletBalance > 0)
                      Text('المحفظة: ${meter.walletBalance.toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 13)),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    filterChip('all', 'الكل', Icons.grid_view, DawadiyaColors.blue),
                    filterChip('paid', 'تم الدفع', Icons.check_circle,
                        DawadiyaColors.success),
                    filterChip('partial', 'مدفوع جزئياً', Icons.schedule,
                        DawadiyaColors.warning),
                    filterChip('unpaid', 'غير مدفوع', Icons.error,
                        DawadiyaColors.danger),
                  ],
                ),
              ),
              if (visible.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('لا توجد فواتير في هذا التصنيف',
                        style: TextStyle(color: Colors.white, fontSize: 15)),
                  ),
                ),
              for (final m in visible) _clientInvoiceCard(meter, m, stateOf(m)),
              if (meter.openingBalance > 0 &&
                  (_invoiceFilter == 'all' ||
                      _invoiceFilter ==
                          (meter.openingRemaining <= 0
                              ? 'paid'
                              : (meter.openingPaid > 0 ? 'partial' : 'unpaid'))))
                GlassCard(
                  accent: meter.openingRemaining <= 0
                      ? DawadiyaColors.success
                      : DawadiyaColors.danger,
                  child: Row(
                    children: [
                      const Icon(Icons.history_edu,
                          color: DawadiyaColors.deep, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('رصيد سابق (من قبل التطبيق)',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: DawadiyaColors.text)),
                            Text(
                              'المبلغ ${meter.openingBalance.toStringAsFixed(2)} • '
                              'المدفوع ${meter.openingPaid.toStringAsFixed(2)} • '
                              'المتبقي ${meter.openingRemaining.toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ..._clientPaymentEntries(meter, withTitle: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _clientInvoiceCard(MeterRecord meter, String month, String state) {
    final color = state == 'paid'
        ? DawadiyaColors.success
        : state == 'partial'
            ? DawadiyaColors.warning
            : DawadiyaColors.danger;
    final label = state == 'paid'
        ? 'تم الدفع'
        : state == 'partial'
            ? 'مدفوع جزئياً'
            : 'غير مدفوع';
    final icon = state == 'paid'
        ? Icons.check_circle
        : state == 'partial'
            ? Icons.schedule
            : Icons.error;
    final note = meter.replacementNotes[month];
    Widget col(String title, String value) => Expanded(
          child: Column(
            children: [
              Text(title,
                  style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
              const SizedBox(height: 2),
              FittedBox(
                child: Text(value,
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: DawadiyaColors.text)),
              ),
            ],
          ),
        );
    return GlassCard(
      accent: color,
      onTap: () => _openOfficialInvoiceDialog(meter, month),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text('فاتورة $month',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16.5,
                        color: DawadiyaColors.text)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16, color: color),
                    const SizedBox(width: 4),
                    Text(label,
                        style: TextStyle(
                            color: color, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 18),
          Row(
            children: [
              col('المبلغ', '${meter.amountForMonth(month).toStringAsFixed(2)} ر.ي'),
              col('المدفوع', meter.paidForMonth(month).toStringAsFixed(2)),
              col('المتبقي', meter.remainingForMonth(month).toStringAsFixed(2)),
            ],
          ),
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: DawadiyaColors.ice,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('تنبيه: $note',
                  style: const TextStyle(
                      fontSize: 12.5, color: DawadiyaColors.deep)),
            ),
          ],
          const SizedBox(height: 8),
          const Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text('عرض الفاتورة وحفظها',
                  style: TextStyle(
                      color: DawadiyaColors.blue, fontWeight: FontWeight.bold)),
              SizedBox(width: 4),
              Icon(Icons.chevron_left, color: DawadiyaColors.blue),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------- سجل الدفعات (داخل فواتيري) ----------------
  List<Widget> _clientPaymentEntries(MeterRecord meter, {bool withTitle = false}) {
    final months = MeterRecord.sortMonthsChronologically(
            meter.monthPayments.keys.toList())
        .reversed
        .toList();
    final entries = <Widget>[];
    for (final m in months) {
      for (final p in (meter.monthPayments[m] ?? const []).reversed) {
        final amt = (p['amt'] is num) ? (p['amt'] as num).toDouble() : 0.0;
        final wc = (p['wc'] is num) ? (p['wc'] as num).toDouble() : 0.0;
        final fromWallet = (p['wd'] is num) && (p['wd'] as num) > 0;
        entries.add(GlassCard(
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: DawadiyaColors.ice,
                child: Icon(
                    fromWallet ? Icons.account_balance_wallet : Icons.payments,
                    color: DawadiyaColors.blue),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('سداد فاتورة $m',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: DawadiyaColors.text)),
                    Text('${p['date'] ?? ''}',
                        style: TextStyle(
                            fontSize: 12.5, color: DawadiyaColors.muted)),
                    if (wc > 0)
                      Text('أُضيف للمحفظة: ${wc.toStringAsFixed(2)} ر.ي',
                          style: const TextStyle(
                              fontSize: 12.5, color: DawadiyaColors.success)),
                  ],
                ),
              ),
              Text('${(amt + wc).toStringAsFixed(2)} ر.ي',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15.5,
                      color: DawadiyaColors.success)),
            ],
          ),
        ));
      }
    }
    if (entries.isEmpty || !withTitle) return entries;
    return [
      const Padding(
        padding: EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Text('سجل الدفعات',
            style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
      ),
      ...entries,
    ];
  }

  // ---------------- سجل العمليات (الموظف) ----------------
  Widget _buildStaffOperationsPage(SessionInfo s) {
    final actor = _actorLabel(s);
    final mine = _store.logs.where((l) => l.actor == actor).take(200).toList();
    return Column(
      children: [
        const DawadiyaHeader(
            title: 'سجل العمليات', subtitle: 'القراءات التي أدخلتها'),
        Expanded(
          child: mine.isEmpty
              ? const Center(
                  child: Text('لا توجد عمليات بعد',
                      style: TextStyle(color: Colors.white, fontSize: 15)))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
                  itemCount: mine.length,
                  itemBuilder: (_, i) {
                    final l = mine[i];
                    return GlassCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.title,
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: DawadiyaColors.text)),
                          const SizedBox(height: 4),
                          Text(l.details, style: const TextStyle(fontSize: 13)),
                          const SizedBox(height: 4),
                          Text(l.timestamp,
                              style: TextStyle(
                                  fontSize: 12, color: DawadiyaColors.muted)),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ---------------- الدعم الفني ----------------
  Widget _buildSupportPage() {
    final cfg = _store.supportConfig;
    return Column(
      children: [
        const DawadiyaHeader(
            title: 'الدعم الفني', subtitle: 'نحن هنا لمساعدتك'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
            children: [
              SettingsTile(
                icon: Icons.chat,
                title: 'واتساب المشروع',
                subtitle: cfg.whatsappNumber.trim().isEmpty
                    ? 'لم يُضف رقم بعد'
                    : cfg.whatsappNumber,
                onTap: _openSupportDialog,
              ),
              SettingsTile(
                icon: Icons.phone,
                title: 'رقم الدعم الفني',
                subtitle: cfg.supportPhone.trim().isEmpty
                    ? 'لم يُضف رقم بعد'
                    : cfg.supportPhone,
                onTap: _openSupportDialog,
              ),
              if (_store.kuraimiAccount.isNotEmpty ||
                  _store.jaibWalletAccount.isNotEmpty ||
                  _store.customPaymentAccount.isNotEmpty)
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('حسابات السداد',
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                              color: DawadiyaColors.text)),
                      const SizedBox(height: 6),
                      if (_store.kuraimiAccount.isNotEmpty)
                        Text('• بنك الكريمي: ${_store.kuraimiAccount}'),
                      if (_store.jaibWalletAccount.isNotEmpty)
                        Text('• محفظة جيب: ${_store.jaibWalletAccount}'),
                      if (_store.customPaymentAccount.isNotEmpty)
                        Text('• حساب آخر: ${_store.customPaymentAccount}'),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------- الإعدادات ----------------
  Widget _buildSettingsPage(SessionInfo s) {
    final isClient = s.role == UserRoleType.client;
    final name = isClient
        ? (s.clientMeter?.clientName ?? s.displayName)
        : (s.staffAccount?.name ?? s.displayName);
    final sub = isClient
        ? 'رقم العداد: ${s.clientMeter?.meterNumber ?? ''}'
        : 'موظف قراءات';
    final soon = Text('قريباً',
        style: TextStyle(color: DawadiyaColors.muted, fontWeight: FontWeight.bold));
    return Column(
      children: [
        DawadiyaHeader(
            title: isClient ? 'الإعدادات' : 'إعدادات الموظف',
            subtitle: 'إدارة حسابك'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
            children: [
              GlassCard(
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 30,
                      backgroundColor: DawadiyaColors.deep,
                      child: Icon(Icons.person, color: Colors.white, size: 32),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name,
                              style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                  color: DawadiyaColors.text)),
                          Text(sub),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (isClient && s.clientMeter != null) ...[
                SettingsTile(
                  icon: Icons.badge,
                  title: 'معلوماتي الخاصة',
                  subtitle: 'الجوال، البريد، خلفية بطاقتي',
                  onTap: () => _openMyInfoPage(s.clientMeter!),
                ),
                SettingsTile(
                  icon: Icons.account_balance_wallet,
                  title: 'محفظتي',
                  subtitle: 'الرصيد وشحن المحفظة',
                  trailing: Text(
                      '${s.clientMeter!.walletBalance.toStringAsFixed(2)} ر.ي',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, color: DawadiyaColors.blue)),
                  onTap: () => _openWalletPage(s.clientMeter!),
                ),
              ],
              if (s.role == UserRoleType.staff && s.staffAccount != null)
                SettingsTile(
                  icon: Icons.phone_android,
                  title: 'رقم جوالي',
                  subtitle: s.staffAccount!.phone.isEmpty
                      ? 'لم يُضف — يظهر في الفواتير التي تقرأها'
                      : '${s.staffAccount!.phone} — يظهر في الفواتير التي تقرأها',
                  onTap: () => _editStaffPhone(s.staffAccount!),
                ),
              SettingsTile(
                icon: Icons.lock,
                title: 'تغيير كلمة المرور',
                subtitle: 'قم بتحديث كلمة المرور الخاصة بك',
                onTap: () => _openChangeOwnPasswordDialog(s),
              ),
              if (isClient && s.clientMeter != null)
                SettingsTile(
                  icon: Icons.notifications,
                  title: 'الإشعارات',
                  subtitle: 'إشعارات المحفظة والفواتير داخل التطبيق',
                  trailing: s.clientMeter!.unreadNotifications > 0
                      ? CircleAvatar(
                          radius: 12,
                          backgroundColor: DawadiyaColors.danger,
                          child: Text('${s.clientMeter!.unreadNotifications}',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12)),
                        )
                      : null,
                  onTap: () => _openClientNotifications(s.clientMeter!),
                )
              else
                SettingsTile(
                  icon: Icons.notifications,
                  title: 'الإشعارات',
                  subtitle: 'تنبيهات التطبيق',
                  trailing: soon,
                ),
              _darkModeTile(),
              SettingsTile(
                icon: Icons.info,
                title: 'معلومات التطبيق',
                subtitle: '$kProjectName • الإصدار 1.0.0',
                trailing: const SizedBox.shrink(),
              ),
              SettingsTile(
                icon: Icons.logout,
                title: 'تسجيل الخروج',
                subtitle: 'سيتم تسجيل خروجك من التطبيق',
                danger: true,
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('تسجيل الخروج'),
                      content: const Text('هل تريد تسجيل الخروج؟'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('إلغاء')),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('خروج')),
                      ],
                    ),
                  );
                  if (ok == true) await _logout();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editStaffPhone(StaffAccount st) async {
    final ctrl = TextEditingController(text: st.phone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('رقم جوالي'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                  labelText: 'رقم الجوال', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Text(
              'سيظهر رقمك واسمك في خانة "المحصل" بفواتير الأشهر التي تسجّل قراءتها.',
              style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    st.phone = ctrl.text.trim();
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'تحديث رقم جوال الموظف — ${st.name}',
      details: 'قام الموظف ${st.name} بتحديث رقم جواله إلى ${st.phone.isEmpty ? '(فارغ)' : st.phone}.',
      actor: 'موظف: ${st.name}',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم حفظ رقم جوالك.');
  }

  Future<bool> _openChangeOwnPasswordDialog(SessionInfo s,
      {bool forced = false}) async {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;
    var changed = false;
    await showDialog(
      context: context,
      barrierDismissible: !forced,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          icon: forced
              ? const Icon(Icons.lock_reset, size: 36, color: DawadiyaColors.blue)
              : null,
          title: Text(forced ? 'غيّر كلمة المرور المؤقتة' : 'تغيير كلمة المرور'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (forced) ...[
                  const Text(
                    'هذي أول مرة تدخل، أو أُعطيت كلمة مرور مؤقتة. لحماية حسابك لازم تختار كلمة مرور جديدة تعرفها انت بس قبل ما تكمل.',
                    style: TextStyle(fontSize: 13.5),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: oldCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                      labelText: forced ? 'كلمة المرور المؤقتة' : 'كلمة المرور الحالية',
                      border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                      labelText: 'كلمة المرور الجديدة',
                      helperText: s.role == UserRoleType.client
                          ? '6 أرقام أو أحرف على الأقل، وما تكون سهلة'
                          : '8 أحرف على الأقل وتحتوي حروفاً وأرقاماً',
                      border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'تأكيد كلمة المرور الجديدة',
                      border: OutlineInputBorder()),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!,
                      style: const TextStyle(color: DawadiyaColors.danger)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(forced ? 'خروج' : 'إلغاء')),
            FilledButton(
              onPressed: () async {
                final oldP = oldCtrl.text;
                final newP = newCtrl.text.trim();
                if (newP != confirmCtrl.text.trim()) {
                  setLocal(() => error = 'كلمتا المرور غير متطابقتين.');
                  return;
                }
                if (newP == oldP.trim()) {
                  setLocal(() => error = 'اختر كلمة مرور جديدة غير الحالية.');
                  return;
                }
                if (DawadiyaStore.knownDefaultPasswords.contains(newP)) {
                  setLocal(() => error = 'كلمة المرور هذي سهلة ومعروفة، اختر غيرها.');
                  return;
                }
                final rule = s.role == UserRoleType.client
                    ? clientPasswordProblem(newP,
                        meterNumber: s.clientMeter?.meterNumber ?? '',
                        phone: s.clientMeter?.phone ?? '')
                    : staffPasswordProblem(newP);
                if (rule != null) {
                  setLocal(() => error = rule);
                  return;
                }
                if (s.role == UserRoleType.admin && s.adminAccount != null) {
                  final acc = s.adminAccount!;
                  if (!PasswordSecurityUtil.verifyPassword(oldP, acc.password)) {
                    setLocal(() => error = 'كلمة المرور الحالية غير صحيحة.');
                    return;
                  }
                  acc.password = PasswordSecurityUtil.hashPassword(newP);
                  acc.passwordChanged = true;
                } else if (s.role == UserRoleType.admin) {
                  if (!PasswordSecurityUtil.verifyPassword(
                      oldP, _store.adminPassword)) {
                    setLocal(() => error = 'كلمة المرور الحالية غير صحيحة.');
                    return;
                  }
                  _store.adminPassword = PasswordSecurityUtil.hashPassword(newP);
                  _store.ownerPasswordChanged = true;
                } else if (s.role == UserRoleType.client) {
                  final m = s.clientMeter;
                  if (m == null ||
                      !PasswordSecurityUtil.verifyPassword(oldP, m.password)) {
                    setLocal(() => error = 'كلمة المرور الحالية غير صحيحة.');
                    return;
                  }
                  m.password = PasswordSecurityUtil.hashPassword(newP);
                  m.passwordChanged = true;
                } else {
                  StaffAccount? st;
                  for (final a in _store.staffAccounts) {
                    if (a.username == s.username) st = a;
                  }
                  if (st == null ||
                      !PasswordSecurityUtil.verifyPassword(oldP, st.password)) {
                    setLocal(() => error = 'كلمة المرور الحالية غير صحيحة.');
                    return;
                  }
                  st.password = PasswordSecurityUtil.hashPassword(newP);
                  st.passwordChanged = true;
                }
                _sync?.send('change_password',
                    {'oldPassword': oldP, 'newPassword': newP});
                // المسؤولون والمالك: تغيير كلمة مرورهم ما يظهر في سجل الرقابة
                if (s.role != UserRoleType.admin) _addLog(
                  category: 'password',
                  monthKey: _selectedMonthFilter,
                  title: 'تغيير كلمة المرور',
                  details: 'قام ${s.displayName} بتغيير كلمة المرور الخاصة به.',
                  actor: s.role == UserRoleType.client
                      ? s.displayName
                      : _actorLabel(s),
                );
                await _saveStore();
                changed = true;
                _lastLoginPassword = newP;
                await BiometricLogin.passwordUsed(_bioKey(s), newP);
                if (ctx.mounted) Navigator.pop(ctx);
                _showSnack('تم تغيير كلمة المرور بنجاح.');
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    return changed;
  }

  /// هل الحساب الحالي لسا على كلمة مؤقتة؟
  bool _mustChangePassword(SessionInfo s) {
    switch (s.role) {
      case UserRoleType.client:
        return !(s.clientMeter?.passwordChanged ?? true);
      case UserRoleType.staff:
        for (final st in _store.staffAccounts) {
          if (st.username.trim().toLowerCase() == s.username.trim().toLowerCase()) {
            return !st.passwordChanged;
          }
        }
        return false;
      case UserRoleType.none:
        return false;
      case UserRoleType.admin:
        final acc = s.adminAccount;
        if (acc != null) return !acc.passwordChanged;
        return !_store.ownerPasswordChanged;
    }
  }

  /// بعد الدخول: لو الكلمة مؤقتة لازم يغيّرها، ولو رفض يطلع
  Future<void> _enforcePasswordChange() async {
    await _enforcePasswordChangeOnly();
    // بعد الدخول: التنبيهات الشغّالة تطلع من جديد، والتحديث لو فيه
    if (_session != null) {
      await _afterLoginSecurity();
      _announcementsShown.clear();
      _maybeShowAnnouncements();
      _checkForUpdate();
    }
  }

  Future<void> _enforcePasswordChangeOnly() async {
    final s = _session;
    if (s == null || !_mustChangePassword(s)) return;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted || _session != s) return;
    final ok = await _openChangeOwnPasswordDialog(s, forced: true);
    if (!ok && mounted) {
      _showSnack('لازم تغيّر كلمة المرور المؤقتة قبل استخدام التطبيق.', isError: true);
      await _logout();
    }
  }

  Widget _buildClientMainBody(MeterRecord? meter) {
    if (meter == null) {
      return const Center(child: Text('لا توجد بيانات مرتبطة بهذا العداد.'));
    }
    if (_navIndex == 1) {
      return _buildClientProfileAndWalletTab(meter);
    }
    return _buildClientInvoicesTab(meter);
  }

  Widget _buildClientInvoicesTab(MeterRecord meter) {
    final hasKuraimi = _store.kuraimiAccount.trim().isNotEmpty;
    final hasJaib = _store.jaibWalletAccount.trim().isNotEmpty;
    final hasCustom = _store.customPaymentAccount.trim().isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'مرحبا ${meter.clientName} ${utcGreeting()}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: DawadiyaColors.text,
                  ),
                ),
                const Divider(height: 20),
                Text('اسم العميل: ${meter.clientName}'),
                Text('العداد (اسم المستخدم): ${meter.meterUsername}'),
                Text('رقم العداد: ${meter.meterNumber}'),
                Text(
                    'سعر الوحدة المعتمد: ${_store.defaultUnitPrice.toStringAsFixed(2)} ر.ي'),
                Text('القراءة السابقة: ${meter.previousReading}'),
                Text('القراءة الحالية: ${meter.currentReading}'),
                Text('الاستهلاك: ${meter.consumption} م³'),
                Text(
                  'إجمالي الفواتير: ${meter.totalBilledAmount.toStringAsFixed(2)} ر.ي',
                ),
                Text(
                  'المسدد: ${meter.totalPaidAmount.toStringAsFixed(2)} ر.ي',
                ),
                Text(
                  'المتبقي المستحق: ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: meter.totalUnpaidAmount < 0
                        ? const Color(0xFF0E6BA8)
                        : const Color(0xFFB3261E),
                  ),
                ),
                Text(
                  'رصيد المحفظة: ${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1B5E20),
                  ),
                ),
                if (meter.invoiceNote.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('ملاحظة الفاتورة: ${meter.invoiceNote}'),
                ],
                const SizedBox(height: 12),
                const Text(
                  'حسابات الدفع المعتمدة من المسؤول:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                if (!hasKuraimi && !hasJaib && !hasCustom)
                  Text(
                    'لم يقم المسؤول بإضافة حسابات الدفع بعد.',
                    style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
                  )
                else ...[
                  if (hasKuraimi)
                    Text('• حساب بنك الكريمي: ${_store.kuraimiAccount}'),
                  if (hasJaib)
                    Text('• حساب محفظة جيب: ${_store.jaibWalletAccount}'),
                  if (hasCustom)
                    Text('• حساب آخر للدفع: ${_store.customPaymentAccount}'),
                ],
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'سجل الفواتير والأشهر السابقة:',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _openMeterMonthsHistoryDialog(meter),
                      icon: const Icon(Icons.calendar_month, size: 18),
                      label: Text(
                        'مراجعة كل الشهور (${MeterRecord.sortMonthsChronologically(meter.billedMonths).length})',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: MeterRecord.sortMonthsChronologically(
                          meter.billedMonths)
                      .map((m) {
                    final paid = meter.isMonthPaid(m);
                    final partial = meter.isMonthPartial(m);
                    final replaceNote = meter.replacementNotes[m];
                    final note = [meter.monthNotes[m], replaceNote]
                        .where((e) => e != null && e.isNotEmpty)
                        .join(' • ');
                    return ActionChip(
                      label: Text(
                        '$m: ${paid ? 'مسدد' : (partial ? 'مسدد جزئياً — المتبقي ${meter.remainingForMonth(m).toStringAsFixed(2)}' : 'غير مسدد')} (${meter.amountForMonth(m).toStringAsFixed(2)} ر.ي)${note != null && note.isNotEmpty ? ' • $note' : ''}',
                      ),
                      backgroundColor: paid
                          ? Colors.green.withOpacity(0.15)
                          : Colors.orange.withOpacity(0.18),
                      onPressed: () => _openOfficialInvoiceDialog(meter, m),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => _openOfficialInvoiceDialog(
                      meter,
                      meter.billedMonths.isNotEmpty
                          ? meter.billedMonths.last
                          : 'ديسمبر 2026',
                    ),
                    icon: const Icon(Icons.receipt_long),
                    label: const Text(
                        'عرض الفاتورة الرسمية القابلة للتعديل والطباعة'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                    onPressed: _openAssistant,
                    icon: const Icon(Icons.smart_toy_outlined),
                    label: const Text('اسأل المساعد الذكي 🤖'),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                            foregroundColor: DawadiyaColors.danger,
                            shape: const StadiumBorder()),
                        onPressed: () => _newReportDialog(meter),
                        icon: const Icon(Icons.report_problem_outlined),
                        label: const Text('بلاغ عن مشكلة'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                        onPressed: _openMyReports,
                        icon: const Icon(Icons.list_alt),
                        label: const Text('بلاغاتي'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // زر التسديد ظاهر دايماً: لو ما فيه رصيد تطلع رسالة وخيار الشحن
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2E7D32),
                        shape: const StadiumBorder()),
                    onPressed: () async {
                      await _openPayBillsFromWallet(meter);
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.payments),
                    label: Text(
                      meter.totalUnpaidAmount > 0
                          ? 'تسديد الفاتورة (${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي)'
                          : 'تسديد الفاتورة',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildClientProfileAndWalletTab(MeterRecord meter) {
    final phoneCtrl = TextEditingController(text: meter.phone);
    final emailCtrl = TextEditingController(text: meter.email);
    final newPassCtrl = TextEditingController();
    final rechargeAmtCtrl = TextEditingController();
    final receiptLabelCtrl = TextEditingController();
    String rechargeChannel = 'جيب';
    String attachedDepositImagePath = '';

    final myReceipts = _store.depositSubmissions
        .where(
            (d) => d.clientId == meter.id || d.meterNumber == meter.meterNumber)
        .toList();

    return StatefulBuilder(
      builder: (ctx, setLocal) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'محفظة العميل الخاصة',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'الرصيد الحالي في المحفظة: ${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1B5E20),
                    ),
                  ),
                  Text(
                    'ملاحظة: إضافة/اعتماد الرصيد في المحفظة يتم فقط من قِبل المسؤول بعد التحقق.',
                    style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'إضافة مبلغ للمحفظة عبر:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment<String>(value: 'جيب', label: Text('جيب')),
                      ButtonSegment<String>(
                        value: 'الكريمي',
                        label: Text('الكريمي'),
                      ),
                      ButtonSegment<String>(
                        value: 'تحويل بنكي',
                        label: Text('تحويل بنكي'),
                      ),
                    ],
                    selected: {rechargeChannel},
                    onSelectionChanged: (sel) {
                      setLocal(() => rechargeChannel = sel.first);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: rechargeAmtCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'المبلغ المراد إضافته للمحفظة',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: receiptLabelCtrl,
                    decoration: InputDecoration(
                      labelText: rechargeChannel == 'تحويل بنكي'
                          ? 'إرفاق / وصف صورة الإيداع البنكي (مثال: إيصال_إيداع_01.jpg)'
                          : 'رقم العملية / مرجع الإيداع (اختياري)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final path = await _pickImagePath(fromCamera: false);
                            if (path != null && path.isNotEmpty) {
                              setLocal(() {
                                attachedDepositImagePath = path;
                                if (receiptLabelCtrl.text.trim().isEmpty) {
                                  receiptLabelCtrl.text =
                                      path.split('/').last.split('\\').last;
                                }
                              });
                            }
                          },
                          icon: const Icon(Icons.photo_library_outlined, size: 18),
                          label: const Text('اختيار صورة الإيداع'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final path = await _pickImagePath(fromCamera: true);
                          if (path != null && path.isNotEmpty) {
                            setLocal(() {
                              attachedDepositImagePath = path;
                              if (receiptLabelCtrl.text.trim().isEmpty) {
                                receiptLabelCtrl.text =
                                    path.split('/').last.split('\\').last;
                              }
                            });
                          }
                        },
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('تصوير'),
                      ),
                    ],
                  ),
                  _buildImageStrip(
                    label: 'صورة الإيداع',
                    imagePaths: attachedDepositImagePath.isEmpty
                        ? const []
                        : [attachedDepositImagePath],
                    onRemove: (_) =>
                        setLocal(() => attachedDepositImagePath = ''),
                  ),
                  const SizedBox(height: 6),
                  FilledButton.icon(
                    onPressed: () async {
                      final amt = double.tryParse(rechargeAmtCtrl.text.trim());
                      if (amt == null || amt <= 0) {
                        _showSnack('يرجى إدخال مبلغ صحيح أكبر من صفر.',
                            isError: true);
                        return;
                      }
                      final label = receiptLabelCtrl.text.trim().isEmpty
                          ? (attachedDepositImagePath.isNotEmpty
                              ? attachedDepositImagePath
                                  .split('/')
                                  .last
                                  .split('\\')
                                  .last
                              : (rechargeChannel == 'تحويل بنكي'
                                  ? 'صورة_إيداع_بنكي_${DateTime.now().millisecondsSinceEpoch}.jpg'
                                  : 'إشعار_$rechargeChannel'))
                          : receiptLabelCtrl.text.trim();

                      final sub = DepositReceiptSubmission(
                        id: DateTime.now().microsecondsSinceEpoch.toString(),
                        clientId: meter.id,
                        clientName: meter.clientName,
                        meterNumber: meter.meterNumber,
                        phone: meter.phone,
                        channel: rechargeChannel,
                        amount: double.parse(amt.toStringAsFixed(2)),
                        receiptLabel: label,
                        receiptImagePath: attachedDepositImagePath,
                        timestamp: formatFullTimestamp(DateTime.now()),
                        status: 'قيد المراجعة',
                      );
                      _store.depositSubmissions.insert(0, sub);
                    _sync?.submitDeposit(sub);
                      _addLog(
                        category: 'general',
                        monthKey: _selectedMonthFilter,
                        title:
                            'طلب شحن محفظة ($rechargeChannel) — ${meter.clientName}',
                        details:
                            'العميل ${meter.clientName} (عداد ${meter.meterNumber}) أرسل طلب إضافة ${amt.toStringAsFixed(2)} ر.ي عبر $rechargeChannel (المرفق: $label) بانتظار اعتماد المسؤول.',
                        actor: meter.clientName,
                      );
                      rechargeAmtCtrl.clear();
                      receiptLabelCtrl.clear();
                      attachedDepositImagePath = '';
                      await _saveStore();
                      setLocal(() {});
                      _showSnack(
                        'تم إرسال طلب الشحن وصورة/إشعار الإيداع إلى قائمة المسؤول للاعتماد.',
                      );
                    },
                    icon: const Icon(Icons.upload_file),
                    label: Text(
                      rechargeChannel == 'تحويل بنكي'
                          ? 'رفع صورة الإيداع وإرسال للمسؤول'
                          : 'إرسال طلب الشحن للمسؤول',
                    ),
                  ),
                  if (myReceipts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'طلبات الإيداع والشحن الخاصة بك:',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    ...myReceipts.map(
                      (r) => Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '• ${r.channel}: ${r.amount.toStringAsFixed(2)} ر.ي | المرفق: ${r.receiptLabel} | الحالة: ${r.status}',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            if (r.receiptImagePath.isNotEmpty)
                              TextButton(
                                onPressed: () => _openFullImagePreview(
                                    'صورة الإيداع — ${r.receiptLabel}',
                                    r.receiptImagePath),
                                child: const Text('عرض الصورة'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'الملف الشخصي للعميل',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText:
                          'رقم الجوال (للتعرف عليه عند التواصل مع واتساب التطبيق)',
                      prefixIcon: Icon(Icons.phone_android),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText:
                          'البريد الإلكتروني (لتعديل كلمة المرور عند نسيانها)',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newPassCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText:
                          'كلمة مرور جديدة (اختياري لتعديل كلمة المرور)',
                      prefixIcon: Icon(Icons.lock_reset),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      meter.phone = phoneCtrl.text.trim();
                      meter.email = emailCtrl.text.trim();
                      final np = newPassCtrl.text.trim();
                      if (np.isNotEmpty) {
                        meter.password = PasswordSecurityUtil.hashPassword(np);
                        meter.passwordChanged = true;
                        _sync?.send('change_password', {'newPassword': np},
                            meterId: meter.id);
                      }
                      newPassCtrl.clear();
                      _addLog(
                        category: 'general',
                        monthKey: _selectedMonthFilter,
                        title:
                            'تحديث الملف الشخصي للعميل — ${meter.clientName}',
                        details:
                            'تم تحديث بيانات العميل (${meter.clientName} — عداد ${meter.meterNumber}) | الجوال: ${meter.phone.isEmpty ? 'غير مرفق' : meter.phone} | البريد: ${meter.email.isEmpty ? 'غير مرفق' : meter.email}.',
                        actor: meter.clientName,
                      );
                      await _saveStore();
                      _showSnack('تم حفظ بيانات الملف الشخصي بنجاح.');
                    },
                    icon: const Icon(Icons.save),
                    label: const Text('حفظ بيانات الملف الشخصي'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdminStaffBody(SessionInfo session) {
    if (session.role != UserRoleType.admin) {
      return _buildStaffWorkspace(session);
    }
    if (_navIndex == 0) {
      return _buildMetersAndPaymentsTab(session);
    } else if (_navIndex == 1) {
      return _buildRevenueArchiveTab(session);
    } else {
      return _buildAuditTab();
    }
  }

  Widget _buildMetersAndPaymentsTab(SessionInfo session) {
    final bool isAdmin = session.role == UserRoleType.admin;
    final bool isStaff = session.role == UserRoleType.staff;
    final bool canAddMeter = isAdmin;

    final monthsList = _collectKnownMonths();
    if (_selectedMonthFilter != 'جميع الشهور' &&
        !monthsList.contains(_selectedMonthFilter)) {
      _selectedMonthFilter =
          monthsList.isNotEmpty ? monthsList.last : 'ديسمبر 2026';
    }

    final filteredMeters = _store.meters.where((m) {
      if (m.isArchived) return false;
      if (_focusedMeter != null && m.id != _focusedMeter!.id) return false;
      final matchesMonth = _selectedMonthFilter == 'جميع الشهور' ||
          m.billedMonths.contains(_selectedMonthFilter) ||
          m.createdMonth == _selectedMonthFilter;
      final q = _searchQuery.trim().toLowerCase();
      final matchesQuery = q.isEmpty ||
          m.clientName.toLowerCase().contains(q) ||
          m.meterNumber.toLowerCase().contains(q) ||
          m.meterUsername.toLowerCase().contains(q);
      if (_adminZone != null && m.zoneName.trim() != _adminZone) return false;
      if (_adminSquare != null && m.squareName.trim() != _adminSquare) {
        return false;
      }
      return matchesMonth && matchesQuery;
    }).toList()
      ..sort((a, b) {
        final na = int.tryParse(a.meterNumber);
        final nb = int.tryParse(b.meterNumber);
        if (na != null && nb != null) return na.compareTo(nb);
        return a.meterNumber.compareTo(b.meterNumber);
      });

    // قوائم المناطق والمربعات تُبنى تلقائياً من العدادات الموجودة
    final activeForFilters = _store.meters.where((m) => !m.isArchived);
    final adminZones = activeForFilters
        .map((m) => m.zoneName.trim())
        .where((z) => z.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (_adminZone != null && !adminZones.contains(_adminZone)) _adminZone = null;
    final adminSquares = activeForFilters
        .where((m) => _adminZone == null || m.zoneName.trim() == _adminZone)
        .map((m) => m.squareName.trim())
        .where((q) => q.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (_adminSquare != null && !adminSquares.contains(_adminSquare)) {
      _adminSquare = null;
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
          child: Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  if (isStaff && session.staffAccount != null) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            _focusedMeter != null
                                ? 'الموظف: ${session.displayName} • عداد محدد: ${_focusedMeter!.meterNumber} (اضغط رجوع للعودة للقائمة)'
                                : 'الموظف: ${session.displayName} • الوظيفة: محصّل (إضافة قراءة جديدة فقط)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: DawadiyaColors.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 14),
                  ],
                  // الترتيب: إضافة عداد ← الشهور ← المنطقة ← المربع (بنفس الشكل)
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 3.6,
                    children: [
                      if (canAddMeter)
                        _filterPill(
                          icon: Icons.add,
                          label: 'إضافة عداد',
                          onTap: () async {
                            final choice = await _pickAddMode();
                            if (choice == null) return;
                            if (choice.startsWith('إضافة سريعة')) {
                              await _openQuickAddPage(session);
                            } else {
                              await _openAddMeterDialog(
                                session,
                                defaultMonth: _selectedMonthFilter == 'جميع الشهور'
                                    ? 'ديسمبر 2026'
                                    : _selectedMonthFilter,
                              );
                            }
                          },
                        ),
                      _filterPill(
                        icon: Icons.calendar_month,
                        label: _selectedMonthFilter,
                        onTap: () async {
                          final v = await _pickFromList('فلترة الشهور والسنوات',
                              ['جميع الشهور', ...monthsList], _selectedMonthFilter);
                          if (v != null) setState(() => _selectedMonthFilter = v);
                        },
                      ),
                      if (isAdmin)
                        _filterPill(
                          icon: Icons.map_outlined,
                          label: _adminZone ?? 'كل المناطق',
                          onTap: () async {
                            final v = await _pickFromList('المنطقة',
                                ['كل المناطق', ...adminZones], _adminZone ?? 'كل المناطق');
                            if (v != null) {
                              setState(() {
                                _adminZone = v == 'كل المناطق' ? null : v;
                                _adminSquare = null;
                              });
                            }
                          },
                        ),
                      if (isAdmin)
                        _filterPill(
                          icon: Icons.grid_view,
                          label: _adminSquare ?? 'كل المربعات',
                          onTap: () async {
                            final v = await _pickFromList('المربع',
                                ['كل المربعات', ...adminSquares], _adminSquare ?? 'كل المربعات');
                            if (v != null) {
                              setState(() => _adminSquare = v == 'كل المربعات' ? null : v);
                            }
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    decoration: const InputDecoration(
                      labelText:
                          'بحث باسم العميل أو رقم العداد أو اسم المستخدم',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: filteredMeters.isEmpty
              ? const Center(
                  child:
                      Text('لا توجد عدادات نشطة مطابقة للفلترة أو البحث الحالي.'),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                  itemCount: filteredMeters.length,
                  itemBuilder: (ctx, i) {
                    final m = filteredMeters[i];
                    final sortedMonths =
                        MeterRecord.sortMonthsChronologically(m.billedMonths);
                    final activeMonth = _selectedMonthFilter == 'جميع الشهور'
                        ? (sortedMonths.isNotEmpty
                            ? sortedMonths.last
                            : 'ديسمبر 2026')
                        : _selectedMonthFilter;
                    // شكل مختصر: اسم العميل ورقم العداد فقط، والتفاصيل في الفاتورة
                    return Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      elevation: 0.6,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 2),
                        title: Text(
                          m.clientName,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: DawadiyaColors.text,
                          ),
                        ),
                        subtitle: Text(
                          m.meterNumber,
                          style: TextStyle(
                              fontSize: 14, color: DawadiyaColors.muted),
                        ),
                        trailing: const Icon(Icons.chevron_left,
                            color: DawadiyaColors.blue),
                        onTap: isStaff
                            ? () => setState(() => _focusedMeter = m)
                            : () => _openAdminMeterActions(session, m, activeMonth),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// زر فلترة بشكل كبسولة (نفس شكل زر إضافة عداد)
  Widget _filterPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: DawadiyaColors.blue,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: FittedBox(
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
    );
  }

  /// اختيار طريقة إضافة العداد بأزرار بنفس تنسيق أزرار الفلترة (واضحة في الوضعين)
  Future<String?> _pickAddMode() {
    Widget pill(BuildContext ctx, IconData icon, String label) => SizedBox(
          height: 52,
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: DawadiyaColors.blue,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
            onPressed: () => Navigator.pop(ctx, label),
            icon: Icon(icon, size: 20),
            label: Text(label,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          ),
        );
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('إضافة عداد',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text)),
              const SizedBox(height: 14),
              pill(ctx, Icons.add_circle_outline, 'إضافة عداد (كامل)'),
              const SizedBox(height: 10),
              pill(ctx, Icons.flash_on, 'إضافة سريعة (متتابعة)'),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _pickFromList(
      String title, List<String> options, String current) {
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            children: [
              Text(title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text)),
              const SizedBox(height: 6),
              for (final o in options)
                ListTile(
                  dense: true,
                  title: Text(o,
                      style: TextStyle(fontSize: 14.5, color: DawadiyaColors.text)),
                  trailing: o == current
                      ? const Icon(Icons.check, color: DawadiyaColors.blue)
                      : null,
                  onTap: () => Navigator.pop(ctx, o),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<String> _knownZones() => _store.meters
      .map((m) => m.zoneName.trim())
      .where((z) => z.isNotEmpty)
      .toSet()
      .toList()
    ..sort();

  List<String> _knownSquares(String zone) => _store.meters
      .where((m) => zone.trim().isEmpty || m.zoneName.trim() == zone.trim())
      .map((m) => m.squareName.trim())
      .where((q) => q.isNotEmpty)
      .toSet()
      .toList()
    ..sort();

  /// زر يعرض القيم الموجودة لاختيارها (يمنع كتابة نفس المربع بطريقتين)
  Widget? _suggestionsButton(
      TextEditingController ctrl, List<String> values, VoidCallback onPicked) {
    if (values.isEmpty) return null;
    return PopupMenuButton<String>(
      tooltip: 'اختر من الموجود',
      icon: const Icon(Icons.arrow_drop_down_circle_outlined),
      onSelected: (v) {
        ctrl.text = v;
        onPicked();
      },
      itemBuilder: (_) => [
        for (final v in values) PopupMenuItem(value: v, child: Text(v)),
      ],
    );
  }

  /// المالك فقط: تعيين كلمة مرور جديدة للعميل (تظهر له توصية التغيير بعدها)
  Future<void> _ownerResetCustomerPassword(MeterRecord m) async {
    if (!(_session?.isOwner ?? false)) return;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('كلمة مرور ${m.clientName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'كلمة المرور الجديدة (4 أرقام على الأقل)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text('أعطها للعميل، وسيُطلب منه تغييرها بعد الدخول.',
                style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final np = ctrl.text.trim();
    if (np.length < 4) {
      _showSnack('كلمة المرور 4 أرقام أو أحرف على الأقل.', isError: true);
      return;
    }
    m.password = PasswordSecurityUtil.hashPassword(np);
    m.passwordChanged = false;
    _sync?.send('patch_meter', {
      'meterId': m.id,
      'fields': {'password': m.password}
    }, meterId: m.id);
    _addLog(
      category: 'password',
      monthKey: _selectedMonthFilter,
      title: 'تعيين كلمة مرور عميل — المالك',
      details: 'عيّن المالك كلمة مرور جديدة للعميل ${m.clientName} (عداد ${m.meterNumber}).',
      actor: 'المالك',
    );
    await _saveStore();
    _showSnack('تم تعيين كلمة المرور الجديدة.');
  }

  /// صفحة العداد عند المسؤول: الاسم والرقم والمستحق + أزرار مربعة للإجراءات
  Future<void> _openAdminMeterActions(
      SessionInfo session, MeterRecord m, String activeMonth) async {
    final monthPaid = m.isMonthPaid(activeMonth);
    Widget tile(IconData icon, String label, Color color, VoidCallback onTap) {
      return Material(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(height: 6),
                Text(label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: color)),
              ],
            ),
          ),
        ),
      );
    }

    await showModalBottomSheet(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        void go(VoidCallback action) {
          Navigator.pop(ctx);
          action();
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(m.clientName,
                    style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: DawadiyaColors.text)),
                Text('رقم العداد: ${m.meterNumber}',
                    style: TextStyle(fontSize: 14, color: DawadiyaColors.muted)),
                const SizedBox(height: 6),
                Text(
                  'المستحق: ${m.totalUnpaidAmount.toStringAsFixed(2)} ر.ي • الشهر: $activeMonth',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: m.totalUnpaidAmount > 0
                        ? DawadiyaColors.danger
                        : DawadiyaColors.success,
                  ),
                ),
                const SizedBox(height: 14),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.15,
                  children: [
                    tile(Icons.add_chart, 'إضافة قراءة', DawadiyaColors.blue,
                        () => go(() => _openAddNewReadingDialog(session, m))),
                    tile(Icons.receipt_long, 'الفاتورة', DawadiyaColors.blue,
                        () => go(() => _openOfficialInvoiceDialog(m, activeMonth,
                            canEdit: true))),
                    tile(monthPaid ? Icons.undo : Icons.payments,
                        monthPaid ? 'إلغاء السداد' : 'تسديد',
                        DawadiyaColors.blue,
                        () => go(() => _handlePaymentAction(session, m, activeMonth))),
                    tile(Icons.calendar_month, 'مراجعة الشهور', DawadiyaColors.blue,
                        () => go(() => _openMeterMonthsHistoryDialog(m))),
                    tile(Icons.swap_horizontal_circle_outlined, 'استبدال العداد',
                        DawadiyaColors.blue,
                        () => go(() => _openMeterReplaceDialog(session, m))),
                    tile(Icons.archive_outlined, 'أرشفة', DawadiyaColors.danger,
                        () => go(() => _archiveMeter(session, m, activeMonth))),
                    if (session.isOwner)
                      tile(Icons.key, 'كلمة مرور العميل', DawadiyaColors.blue,
                          () => go(() => _ownerResetCustomerPassword(m))),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openOfficialInvoiceDialog(
    MeterRecord meter,
    String monthLabel, {
    bool canEdit = false,
  }) async {
    // الرقم التسلسلي يُشتق تلقائياً من الجهاز الفعلي المثبَّت، ولا يُكتب يدوياً هنا.
    final accCtrl = TextEditingController(text: meter.accountNumber);
    final zoneCtrl = TextEditingController(text: meter.zoneName);
    final squareCtrl = TextEditingController(text: meter.squareName);
    final collectorCtrl = TextEditingController(text: meter.collectorName);
    final collectorPhoneCtrl = TextEditingController(text: meter.collectorPhone);
    final subFeeCtrl = TextEditingController(
        text: meter.monthSubFee(monthLabel).toStringAsFixed(0));
    final otherFeeCtrl = TextEditingController(
        text: meter.monthOtherFee(monthLabel).toStringAsFixed(0));
    final arrearsCtrl =
        TextEditingController(text: meter.previousArrears.toStringAsFixed(0));
    final paidPeriodCtrl =
        TextEditingController(text: meter.paidInPeriod.toStringAsFixed(0));
    final noteCtrl = TextEditingController(text: meter.invoiceNote);
    bool warning = meter.disconnectionWarning;
    bool editMode = false;
    final invoiceKey = GlobalKey();
    bool exporting = false;
    // الموظف عمله إدخال القراءات فقط — التصدير للعميل والمسؤول
    final bool canExportInvoice = _session?.role == UserRoleType.client ||
        _session?.role == UserRoleType.admin;

    Future<void> runExport(
        StateSetter setLocal, Future<void> Function() action) async {
      if (exporting) return;
      setLocal(() => exporting = true);
      try {
        await action();
      } catch (e) {
        _showSnack('تعذر تصدير الفاتورة: $e', isError: true);
      } finally {
        if (mounted) setLocal(() => exporting = false);
      }
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'فاتورة المياه الرسمية — الداودية',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 720,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canEdit && editMode) ...[
                    Row(
                      children: [
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'الرقم التسلسلي للجهاز (تلقائي)',
                              border: OutlineInputBorder(),
                            ),
                            child: Text(meter.currentDeviceSerial),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: accCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: const InputDecoration(
                              labelText: 'رقم الحساب',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: zoneCtrl,
                            decoration: InputDecoration(
                              labelText: 'المنطقة',
                              border: const OutlineInputBorder(),
                              suffixIcon: _suggestionsButton(
                                  zoneCtrl, _knownZones(), () => setLocal(() {})),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: squareCtrl,
                            decoration: InputDecoration(
                              labelText: 'المربع',
                              border: const OutlineInputBorder(),
                              suffixIcon: _suggestionsButton(squareCtrl,
                                  _knownSquares(zoneCtrl.text), () => setLocal(() {})),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: collectorCtrl,
                            decoration: const InputDecoration(
                              labelText: 'اسم المحصل',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: collectorPhoneCtrl,
                            decoration: const InputDecoration(
                              labelText: 'رقم تلفون المحصل',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: subFeeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'رسوم الاشتراك',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: otherFeeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'رسوم أخرى',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'المتأخرات (تلقائي)',
                              border: OutlineInputBorder(),
                            ),
                            child: Text(meter
                                .arrearsBefore(monthLabel)
                                .toStringAsFixed(2)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'الملاحظات أسفل الفاتورة',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    SwitchListTile(
                      value: warning,
                      onChanged: (v) => setLocal(() => warning = v),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('إظهار عبارة: إنذار فصل الخدمة'),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        meter.accountNumber = accCtrl.text.trim();
                        meter.zoneName = zoneCtrl.text.trim();
                        meter.squareName = squareCtrl.text.trim();
                        meter.collectorName = collectorCtrl.text.trim();
                        meter.collectorPhone = collectorPhoneCtrl.text.trim();
                        final newSub =
                            double.tryParse(subFeeCtrl.text.trim()) ?? 0;
                        final newOther =
                            double.tryParse(otherFeeCtrl.text.trim()) ?? 0;
                        final oldTotal = meter.amountForMonth(monthLabel);
                        try {
                          // الرسوم تدخل في مبلغ فاتورة هذا الشهر
                          meter.setMonthFees(monthLabel,
                              sub: newSub, other: newOther);
                        } on StateError catch (e) {
                          _showSnack(e.message, isError: true);
                          return;
                        }
                        _sync?.send('set_month_fees', {
                          'meterId': meter.id,
                          'month': monthLabel,
                          'sub': newSub,
                          'other': newOther,
                        }, meterId: meter.id);
                        final newTotal = meter.amountForMonth(monthLabel);
                        if (newTotal != oldTotal) {
                          _addLog(
                            category: 'general',
                            monthKey: monthLabel,
                            title: 'تعديل رسوم فاتورة $monthLabel — المسؤول',
                            details:
                                'العميل ${meter.clientName} (عداد ${meter.meterNumber}) | '
                                'رسوم الاشتراك: ${newSub.toStringAsFixed(2)} | رسوم أخرى: ${newOther.toStringAsFixed(2)} | '
                                'مبلغ الفاتورة: ${oldTotal.toStringAsFixed(2)} ← ${newTotal.toStringAsFixed(2)} ر.ي.',
                            actor: 'المسؤول',
                          );
                        }
                        meter.invoiceNote = noteCtrl.text.trim();
                        meter.disconnectionWarning = warning;
                        await _saveStore();
                        setLocal(() => editMode = false);
                        _showSnack('تم حفظ وتحديث بيانات الفاتورة الرسمية.');
                      },
                      icon: const Icon(Icons.save),
                      label: const Text('حفظ التعديلات على الفاتورة'),
                    ),
                    const Divider(height: 20),
                  ],
                  if (canExportInvoice && !editMode)
                    Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Text(
                        'اضغط على الفاتورة لحفظها صورة أو PDF',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                      ),
                    ),
                  GestureDetector(
                    onTap: (!canExportInvoice || editMode || exporting)
                        ? null
                        : () => _showInvoiceExportOptions(
                              ctx,
                              onImage: () => runExport(
                                setLocal,
                                () => InvoiceExporter.exportImage(
                                  invoiceKey,
                                  meterNumber: meter.meterNumber,
                                  periodKey: monthLabel,
                                ),
                              ),
                              onPdf: () => runExport(
                                setLocal,
                                () => InvoiceExporter.exportPdf(
                                  invoiceKey,
                                  meterNumber: meter.meterNumber,
                                  periodKey: monthLabel,
                                ),
                              ),
                            ),
                    child: RepaintBoundary(
                    key: invoiceKey,
                    child: Container(
                      color: Colors.white,
                      child: OfficialWaterInvoiceSheet(
                        meter: meter,
                        monthLabel: monthLabel,
                        unitPrice: _store.defaultUnitPrice,
                        singlePageCompact: true,
                        phones: _store.invoicePhonesFor(monthLabel),
                        debtAlertText: _store.debtAlertText,
                        debtAlertThreshold:
                            _store.debtAlertEnabled ? _store.debtAlertThreshold : 0,
                      ),
                    ),
                  ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (_session != null &&
                _session!.role != UserRoleType.client &&
                !editMode)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: meter.hasAlert(monthLabel)
                      ? DawadiyaColors.muted
                      : const Color(0xFFC62828),
                ),
                onPressed: () async {
                  final on = !meter.hasAlert(monthLabel);
                  final actor = _actorLabel(_session!);
                  meter.setAlert(monthLabel, on, actor);
                  _addLog(
                    category: 'general',
                    monthKey: monthLabel,
                    title: on
                        ? 'إضافة تنبيه سداد — $actor'
                        : 'إزالة تنبيه سداد — $actor',
                    details:
                        '${on ? 'تمت إضافة' : 'تمت إزالة'} تنبيه السداد على فاتورة $monthLabel '
                        'للعميل ${meter.clientName} (عداد ${meter.meterNumber}).',
                    actor: actor,
                  );
                  await _saveStore();
                  setLocal(() {});
                  _showSnack(on
                      ? 'تمت إضافة التنبيه، وسيظهر في الفاتورة ويصل العميل إشعار.'
                      : 'تمت إزالة التنبيه من الفاتورة.');
                },
                icon: Icon(meter.hasAlert(monthLabel)
                    ? Icons.notifications_off_outlined
                    : Icons.notification_important_outlined),
                label: Text(meter.hasAlert(monthLabel)
                    ? 'إزالة التنبيه'
                    : 'إضافة تنبيه'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showInvoiceExportOptions(
    BuildContext ctx, {
    required VoidCallback onImage,
    required VoidCallback onPdf,
  }) async {
    final choice = await showModalBottomSheet<String>(
      context: ctx,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('حفظ الفاتورة',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('حفظ كصورة'),
              onTap: () => Navigator.pop(sheetCtx, 'image'),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('حفظ كملف PDF'),
              onTap: () => Navigator.pop(sheetCtx, 'pdf'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'image') onImage();
    if (choice == 'pdf') onPdf();
  }

  Future<void> _archiveMeter(
    SessionInfo session,
    MeterRecord meter,
    String activeMonth,
  ) async {
    // المسؤول والمالك يأرشفون مباشرة؛ الحذف النهائي للمالك بس
    if (session.role != UserRoleType.admin) {
      _showSnack('أرشفة العدادات متاحة للمسؤول فقط.', isError: true);
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد أرشفة العداد'),
        content: Text(
          'سيتم نقل العداد رقم ${meter.meterNumber} الخاص بالعميل (${meter.clientName}) إلى الأرشيف مع الحفاظ الكامل على فواتيره وحساباته وسجلاته دون حذف.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('أرشفة العداد'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final nowStamp = formatFullTimestamp(DateTime.now());
    meter.isArchived = true;
    meter.archivedAt = nowStamp;
    meter.archivedBy = _actorLabel(session);
    _sync?.send('archive_meter', {'meterId': meter.id}, meterId: meter.id);

    _addLog(
      category: 'meter_archive',
      monthKey: activeMonth,
      title: 'أرشفة عداد — ${_actorLabel(session)}',
      details:
          'تم أرشفة العداد رقم ${meter.meterNumber} للعميل: ${meter.clientName} (اسم المستخدم: ${meter.meterUsername}) بواسطة ${_actorLabel(session)} دون حذف حساباته أو فواتيره.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    _showSnack('تم نقل العداد إلى الأرشيف وتوثيق العملية في سجل الرقابة.');
  }

  Future<void> _restoreArchivedMeter(
    SessionInfo session,
    MeterRecord meter,
  ) async {
    if (session.role != UserRoleType.admin) return;
    meter.isArchived = false;
    meter.archivedAt = '';
    meter.archivedBy = '';
    _sync?.send('restore_meter', {'meterId': meter.id}, meterId: meter.id);
    final targetMonth = meter.billedMonths.isNotEmpty
        ? meter.billedMonths.last
        : 'ديسمبر 2026';

    _addLog(
      category: 'meter_archive',
      monthKey: targetMonth,
      title: 'استعادة عداد من الأرشيف — ${_actorLabel(session)}',
      details:
          'تمت استعادة العداد رقم ${meter.meterNumber} للعميل: ${meter.clientName} إلى العدادات النشطة بواسطة ${_actorLabel(session)}.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    _showSnack('تمت استعادة العداد من الأرشيف بنجاح.');
  }

  Future<void> _openAddMeterDialog(
    SessionInfo session, {
    required String defaultMonth,
  }) async {
    if (session.role != UserRoleType.admin) {
      _showSnack('إضافة العدادات متاحة للمسؤول/المالك فقط.', isError: true);
      return;
    }

    final clientNameCtrl = TextEditingController();
    final meterUserCtrl = TextEditingController();
    final meterNumCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController();

    final accountNumCtrl = TextEditingController();
    final zoneCtrl = TextEditingController();
    final squareCtrl = TextEditingController();
    final collectorCtrl = TextEditingController();
    final collectorPhoneCtrl = TextEditingController();
    final prevCtrl = TextEditingController(text: '0');
    final currCtrl = TextEditingController();
    final unitPriceCtrl =
        TextEditingController(text: _store.defaultUnitPrice.toString());
    final subFeeCtrl = TextEditingController();
    final otherFeeCtrl = TextEditingController();
    final arrearsCtrl = TextEditingController();
    final paidPeriodCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    String chosenMonth = defaultMonth;
    final selectedMonths = <String>{defaultMonth};
    bool disconnectionWarning = false;

    const fieldLabelStyle = TextStyle(fontSize: 10.5);
    const fieldTextStyle = TextStyle(fontSize: 11.5);
    const fieldPad = EdgeInsets.symmetric(horizontal: 8, vertical: 8);

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final prevVal = double.tryParse(prevCtrl.text.trim()) ?? 0.0;
          final currVal = double.tryParse(currCtrl.text.trim()) ?? 0.0;
          final priceVal = double.tryParse(unitPriceCtrl.text.trim()) ??
              _store.defaultUnitPrice;
          final subVal = double.tryParse(subFeeCtrl.text.trim()) ?? 0.0;
          final otherVal = double.tryParse(otherFeeCtrl.text.trim()) ?? 0.0;
          final arrearsVal = double.tryParse(arrearsCtrl.text.trim()) ?? 0.0;
          final paidVal = double.tryParse(paidPeriodCtrl.text.trim()) ?? 0.0;

          final selectableMonths = availableMonthsSequence(
            maxYear: 2026,
            extraMonths: [...selectedMonths, chosenMonth, ..._collectKnownMonths()],
            includeNextYearAfterDecember: chosenMonth.startsWith('ديسمبر'),
          );

          final sortedDraftMonths =
              MeterRecord.sortMonthsChronologically(selectedMonths.toList());

          final draftMeter = MeterRecord(
            id: 'draft',
            clientName: clientNameCtrl.text.trim(),
            meterUsername: meterUserCtrl.text.trim(),
            meterNumber: meterNumCtrl.text.trim(),
            phone: phoneCtrl.text.trim(),
            email: '',
            password: passCtrl.text.trim(),
            previousReading: prevVal,
            currentReading: currVal,
            tariffPerUnit: priceVal,
            billedMonths: sortedDraftMonths,
            createdMonth: chosenMonth,
            monthPreviousReadings: {chosenMonth: prevVal},
            monthCurrentReadings: {chosenMonth: currVal},
            accountNumber: accountNumCtrl.text.trim(),
            zoneName: zoneCtrl.text.trim(),
            squareName: squareCtrl.text.trim(),
            collectorName: collectorCtrl.text.trim(),
            collectorPhone: collectorPhoneCtrl.text.trim(),
            subscriptionFee: subVal,
            otherFees: otherVal,
            openingBalance: arrearsVal < 0 ? 0 : arrearsVal,
            invoiceNote: noteCtrl.text.trim(),
            disconnectionWarning: disconnectionWarning,
          );

          void refreshDraft() => setLocal(() {});

          return AlertDialog(
            title: const Text(
              'أضف عداد وحساب عميل + الفاتورة',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 780,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'بيانات العميل والعداد:',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: clientNameCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'اسم المشترك / العميل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: meterNumCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رقم العداد',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: meterUserCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'اسم المستخدم للعميل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: accountNumCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رقم الحساب',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            style: fieldTextStyle,
                            keyboardType: TextInputType.phone,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رقم التلفون / الجوال',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: passCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'كلمة مرور مؤقتة للعميل',
                              helperText: 'يغيّرها أول دخول',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 14),
                            decoration: BoxDecoration(
                              border:
                                  Border.all(color: const Color(0xFFBDBDBD)),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'الرقم التسلسلي للجهاز: يُؤخذ تلقائياً من رقم '
                              'العداد عند الإنشاء',
                              style: TextStyle(fontSize: 11.5, color: DawadiyaColors.muted),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: zoneCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: InputDecoration(
                              labelText: 'المنطقة',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: const OutlineInputBorder(),
                              suffixIcon: _suggestionsButton(
                                  zoneCtrl, _knownZones(), refreshDraft),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: squareCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: InputDecoration(
                              labelText: 'المربع',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: const OutlineInputBorder(),
                              suffixIcon: _suggestionsButton(squareCtrl,
                                  _knownSquares(zoneCtrl.text), refreshDraft),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: collectorCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'المحصل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: collectorPhoneCtrl,
                            style: fieldTextStyle,
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'تلفون المحصل',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: prevCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'القراءة السابقة (الافتتاحية)',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: currCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'القراءة الحالية',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: unitPriceCtrl,
                            style: fieldTextStyle,
                            // السعر يأتي تلقائياً من إعدادات المشروع (يغيّره المسؤول من هناك)
                            readOnly: true,
                            enabled: false,
                            decoration: const InputDecoration(
                              labelText: 'سعر الوحدة (من إعدادات المشروع)',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: subFeeCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رسوم الاشتراك',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: otherFeeCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText: 'رسوم أخرى',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: arrearsCtrl,
                            style: fieldTextStyle,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            onChanged: (_) => refreshDraft(),
                            decoration: const InputDecoration(
                              labelText:
                                  'المتأخرات',
                              labelStyle: fieldLabelStyle,
                              contentPadding: fieldPad,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: selectableMonths.contains(chosenMonth)
                          ? chosenMonth
                          : selectableMonths.last,
                      style: fieldTextStyle.copyWith(color: DawadiyaColors.text),
                      decoration: const InputDecoration(
                        labelText: 'تاريخ الإصدار / الشهر',
                        labelStyle: fieldLabelStyle,
                        contentPadding: fieldPad,
                        border: OutlineInputBorder(),
                      ),
                      items: selectableMonths
                          .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setLocal(() {
                            // استبدال شهر الإصدار السابق بدل إضافة شهر جديد فوقه
                            selectedMonths.remove(chosenMonth);
                            chosenMonth = v;
                            selectedMonths.add(v);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      style: fieldTextStyle,
                      onChanged: (_) => refreshDraft(),
                      decoration: const InputDecoration(
                        labelText: 'الملاحظات',
                        labelStyle: fieldLabelStyle,
                        contentPadding: fieldPad,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    SwitchListTile(
                      value: disconnectionWarning,
                      onChanged: (v) => setLocal(() => disconnectionWarning = v),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'إظهار إنذار فصل الخدمة على الفاتورة',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'الأشهر المرفقة للفاتورة (تُنسّق تلقائياً بالترتيب الزمني):',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      children: selectableMonths.map((m) {
                        final active = selectedMonths.contains(m);
                        return FilterChip(
                          label: Text(m, style: const TextStyle(fontSize: 10.5)),
                          selected: active,
                          onSelected: (sel) {
                            setLocal(() {
                              if (sel) {
                                selectedMonths.add(m);
                              } else if (selectedMonths.length > 1) {
                                selectedMonths.remove(m);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const Divider(height: 18),
                    const Text(
                      'معاينة الفاتورة الرسمية (صفحة واحدة A4 — حساب تلقائي):',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    OfficialWaterInvoiceSheet(
                      meter: draftMeter,
                      monthLabel: chosenMonth,
                      unitPrice: priceVal,
                      singlePageCompact: true,
                      phones: _store.invoicePhonesFor(chosenMonth),
                      debtAlertText: _store.debtAlertText,
                      debtAlertThreshold:
                          _store.debtAlertEnabled ? _store.debtAlertThreshold : 0,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.save),
                onPressed: () async {
                  final cName = clientNameCtrl.text.trim();
                  final mUser = meterUserCtrl.text.trim().isEmpty
                      ? meterNumCtrl.text.trim()
                      : meterUserCtrl.text.trim();
                  final mNum = meterNumCtrl.text.trim();
                  if (cName.isEmpty || mNum.isEmpty) {
                    _showSnack(
                      'يرجى إدخال اسم المشترك/العميل ورقم العداد.',
                      isError: true,
                    );
                    return;
                  }

                  final duplicateMeter = _store.meters.any(
                    (existing) =>
                        existing.meterNumber.trim().toLowerCase() ==
                        mNum.toLowerCase(),
                  );
                  if (duplicateMeter) {
                    _showSnack(
                      'هذا العداد موجود سابقاً',
                      isError: true,
                    );
                    return;
                  }

                  final duplicateClient = _store.meters.any(
                    (existing) =>
                        existing.clientName.trim().toLowerCase() ==
                        cName.toLowerCase(),
                  );
                  if (duplicateClient) {
                    _showSnack(
                      'اسم المشترك موجود سابقاً',
                      isError: true,
                    );
                    return;
                  }

                  final tempPass = passCtrl.text.trim();
                  final tempErr = _tempPasswordError(tempPass);
                  if (tempErr != null) {
                    _showSnack(tempErr, isError: true);
                    return;
                  }
                  final prev = double.tryParse(prevCtrl.text.trim()) ?? 0;
                  final curr = double.tryParse(currCtrl.text.trim()) ?? 0;
                  if (curr < prev) {
                    _showSnack(
                      'القراءة الحالية لا يمكن أن تكون أقل من القراءة السابقة.',
                      isError: true,
                    );
                    return;
                  }

                  final effectivePrice =
                      priceVal > 0 ? priceVal : _store.defaultUnitPrice;
                  final cons = (curr == 0)
                      ? 0.0
                      : ((curr - prev) > 0 ? (curr - prev) : 0.0);
                  final computedMonthCost = cons * effectivePrice;

                  final sortedMonths = MeterRecord.sortMonthsChronologically(
                      selectedMonths.toList());

                  final rec = MeterRecord(
                    id: DateTime.now().microsecondsSinceEpoch.toString(),
                    clientName: cName,
                    meterUsername: mUser,
                    meterNumber: mNum,
                    phone: phoneCtrl.text.trim(),
                    email: '',
                    password: PasswordSecurityUtil.hashPassword(tempPass),
                    previousReading: prev,
                    currentReading: curr,
                    tariffPerUnit: effectivePrice,
                    billedMonths: sortedMonths,
                    createdMonth: chosenMonth,
                    monthPreviousReadings: {chosenMonth: prev},
                    monthCurrentReadings: {chosenMonth: curr},
                    accountNumber: accountNumCtrl.text.trim(),
                    zoneName: zoneCtrl.text.trim(),
                    squareName: squareCtrl.text.trim(),
                    collectorName: collectorCtrl.text.trim(),
                    collectorPhone: collectorPhoneCtrl.text.trim(),
                    subscriptionFee: subVal,
                    otherFees: otherVal,
                    openingBalance: arrearsVal < 0 ? 0 : arrearsVal,
                    invoiceNote: noteCtrl.text.trim(),
                    disconnectionWarning: disconnectionWarning,
                  );

                  rec.applyMonthAmount(chosenMonth,
                      double.parse(computedMonthCost.toStringAsFixed(2)));
                  rec.monthUnitPrices[chosenMonth] = effectivePrice;

                  _store.meters.add(rec);
                  _sync?.sendNewMeter(rec, firstReadingMonth: chosenMonth);
                  _addLog(
                    category: 'meter_add',
                    monthKey: chosenMonth,
                    title: 'تسجيل عداد وفاتورة — ${_actorLabel(session)}',
                    details:
                        'تم تسجيل العداد رقم ${rec.meterNumber} للعميل: ${rec.clientName} (العداد: ${rec.meterUsername}) بقراءة سابقة $prev وحالية $curr وربط الفاتورة في شهر $chosenMonth بواسطة ${_actorLabel(session)} | المستحق: ${rec.totalUnpaidAmount.toStringAsFixed(2)} ر.ي',
                    actor: _actorLabel(session),
                  );
                  await _saveStore();
                  if (mounted) Navigator.pop(ctx);
                  _showSnack(
                      'تم حفظ الفاتورة وربطها بالعداد الجديد وبيانات المشترك بنجاح.');
                },
                label: const Text('حفظ الفاتورة'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openMeterReplaceDialog(
    SessionInfo session,
    MeterRecord meter,
  ) async {
    if (session.role != UserRoleType.admin) {
      _showSnack('استبدال العداد متاح للمسؤول/المالك فقط.', isError: true);
      return;
    }

    meter.normalizeMonthsSequence();
    final baseMonths = _collectKnownMonths(includeNextYearAfterDecember: true);
    String defaultNextMonth =
        baseMonths.contains('ديسمبر 2026') ? 'ديسمبر 2026' : baseMonths.last;
    final recordedRanks = meter.monthCurrentReadings.keys
        .map((m) => monthSortRank(m))
        .whereType<int>()
        .toList();
    final existingRanks = recordedRanks.isNotEmpty
        ? recordedRanks
        : meter.billedMonths
            .map((m) => monthSortRank(m))
            .whereType<int>()
            .toList();
    if (existingRanks.isNotEmpty) {
      existingRanks.sort();
      final nextRank = existingRanks.last + 1;
      final nextYear = nextRank ~/ 12;
      final nextMonthIdx = nextRank % 12;
      defaultNextMonth = '${kArabicMonthNames[nextMonthIdx]} $nextYear';
    }

    // الشهر يحدده النظام تلقائياً (أول شهر لم تصدر فاتورته) ولا يُختار يدوياً.
    final String chosenMonth =
        meter.replacementMonth(fallback: defaultNextMonth);
    final double lastIssuedReading =
        meter.previousReadingForMonth(chosenMonth);
    final oldDeviceSerial = meter.currentDeviceSerial;
    final confirmOldSerialCtrl = TextEditingController();
    final oldFinalReadingCtrl = TextEditingController();
    final replaceNoteCtrl = TextEditingController();
    bool oldUnreadable = false;
    final newNumberCtrl = TextEditingController();
    final startReadingCtrl = TextEditingController(text: '0');

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          return AlertDialog(
            title: Text(
              'استبدال العداد (تلف/تغيير) — ${meter.clientName}',
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: DawadiyaColors.tint(const Color(0xFFFFF3E0)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'رقم عداد العميل (${meter.meterNumber}) ثابت ولا يتغيّر أبداً، '
                      'فهو هوية العميل وموقعه. الجهاز الفيزيائي القديم رقمه '
                      '$oldDeviceSerial، وكل فواتير وديون هذا العميل السابقة تبقى '
                      'كما هي دون أي تغيير. هذا الإجراء يُسجَّل في سجل الرقابة ولا '
                      'يمكن التراجع عنه تلقائياً.',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: confirmOldSerialCtrl,
                    decoration: const InputDecoration(
                      labelText:
                          'للتأكيد: اكتب الرقم التسلسلي المكتوب على العداد الحالي',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'الاستبدال يُحتسب في فاتورة شهر (تلقائي)',
                      border: OutlineInputBorder(),
                    ),
                    child: Text(
                      '$chosenMonth — آخر قراءة صدرت بها فاتورة: '
                      '${lastIssuedReading.toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: oldUnreadable,
                    onChanged: (v) => setLocal(() => oldUnreadable = v ?? false),
                    title: const Text(
                        'شاشة العداد القديم تالفة ولا تُقرأ (يُقدّر الاستهلاك حسب الشهر السابق)'),
                  ),
                  if (!oldUnreadable)
                    TextField(
                      controller: oldFinalReadingCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText:
                            'القراءة الظاهرة على العداد القديم وقت التبديل (إلزامي)',
                        helperText:
                            'يجب ألا تقل عن ${lastIssuedReading.toStringAsFixed(2)}. '
                            'الفرق يُضاف لفاتورة $chosenMonth.',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: replaceNoteCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: oldUnreadable
                          ? 'ملاحظة للعميل (إلزامية) — تظهر في الفاتورة والتنبيهات'
                          : 'ملاحظة للعميل (اختيارية) — تظهر في الفاتورة والتنبيهات',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newNumberCtrl,
                    decoration: const InputDecoration(
                      labelText: 'الرقم التسلسلي للجهاز الجديد (مكتوب على العداد نفسه)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: startReadingCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText:
                          'القراءة الظاهرة في العداد الجديد قبل التشغيل',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  final confirmSerial = confirmOldSerialCtrl.text.trim();
                  final newSerial = newNumberCtrl.text.trim();
                  final startReading =
                      double.tryParse(startReadingCtrl.text.trim());
                  if (confirmSerial.isEmpty) {
                    _showSnack(
                        'اكتب الرقم التسلسلي المكتوب على العداد الحالي للتأكيد.',
                        isError: true);
                    return;
                  }
                  if (confirmSerial != oldDeviceSerial) {
                    _showSnack('هذا الرقم غير تابع لهذا العداد.',
                        isError: true);
                    return;
                  }
                  if (newSerial.isEmpty) {
                    _showSnack('أدخل الرقم التسلسلي للجهاز الجديد.',
                        isError: true);
                    return;
                  }
                  if (newSerial == oldDeviceSerial) {
                    _showSnack(
                        'الرقم الجديد مطابق للرقم القديم، أدخل رقماً مختلفاً.',
                        isError: true);
                    return;
                  }
                  if (startReading == null || startReading < 0) {
                    _showSnack('أدخل قراءة ابتدائية صحيحة.', isError: true);
                    return;
                  }
                  final oldFinalText =
                      oldUnreadable ? '' : oldFinalReadingCtrl.text.trim();
                  final double? oldFinal =
                      oldFinalText.isEmpty ? null : double.tryParse(oldFinalText);
                  if (oldFinalText.isNotEmpty && (oldFinal == null || oldFinal < 0)) {
                    _showSnack('القراءة الظاهرة على العداد القديم غير صحيحة.',
                        isError: true);
                    return;
                  }
                  final replaceNote = replaceNoteCtrl.text.trim();
                  final validation = meter.validateDeviceReplacement(
                    fromMonth: chosenMonth,
                    oldFinalReading: oldFinal,
                    oldMeterUnreadable: oldUnreadable,
                    note: replaceNote,
                  );
                  if (validation != null) {
                    _showSnack(validation, isError: true);
                    return;
                  }
                  Navigator.pop(ctx);
                  _confirmMeterReplace(
                    session,
                    meter,
                    newDeviceSerial: newSerial,
                    startReading: startReading,
                    fromMonth: chosenMonth,
                    oldFinalReading: oldFinal,
                    oldMeterUnreadable: oldUnreadable,
                    note: replaceNote,
                  );
                },
                child: const Text('استبدال'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmMeterReplace(
    SessionInfo session,
    MeterRecord meter, {
    required String newDeviceSerial,
    required double startReading,
    required String fromMonth,
    double? oldFinalReading,
    bool oldMeterUnreadable = false,
    String note = '',
  }) async {
    final oldDeviceSerial = meter.currentDeviceSerial;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد استبدال العداد'),
        content: Text(
          'رقم عداد العميل (${meter.meterNumber}) يبقى كما هو. سيتم تسجيل '
          'الجهاز الفيزيائي القديم (رقمه التسلسلي $oldDeviceSerial) كجهاز سابق '
          'للعميل ${meter.clientName}، واعتماد الجهاز الجديد (رقمه التسلسلي '
          '$newDeviceSerial) بقراءة ابتدائية ${startReading.toStringAsFixed(2)}، '
          'تبدأ منها قراءة شهر $fromMonth. فواتير ودفعات العميل السابقة لا تتأثر. '
          'هل تؤكد؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد الاستبدال'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      meter.replaceMeterDevice(
        newDeviceSerial: newDeviceSerial,
        startReading: startReading,
        fromMonth: fromMonth,
        by: _actorLabel(session),
        oldFinalReading: oldFinalReading,
        oldMeterUnreadable: oldMeterUnreadable,
        note: note,
      );
    } on StateError catch (e) {
      _showSnack(e.message, isError: true);
      return;
    }
    _sync?.send('replace_meter', {
      'meterId': meter.id,
      'fromMonth': fromMonth,
      'newDeviceSerial': newDeviceSerial,
      'startReading': startReading,
      if (oldFinalReading != null) 'oldFinalReading': oldFinalReading,
      'oldMeterUnreadable': oldMeterUnreadable,
      'note': note,
    }, meterId: meter.id);
    final carried = meter.meterCarryOverConsumption[fromMonth] ?? 0.0;
    _addLog(
      category: 'meter_replace',
      monthKey: fromMonth,
      title: 'استبدال عداد — ${_actorLabel(session)}',
      details:
          'للعميل ${meter.clientName} (رقم العداد ${meter.meterNumber}، ثابت): '
          'تم استبدال الجهاز الفيزيائي رقمه التسلسلي $oldDeviceSerial بجهاز جديد '
          'رقمه التسلسلي $newDeviceSerial، بقراءة ابتدائية '
          '${startReading.toStringAsFixed(2)} اعتباراً من شهر $fromMonth. '
          'آخر قراءة للعداد القديم: ${oldFinalReading?.toStringAsFixed(2) ?? 'غير مقروءة (تقدير حسب الشهر السابق)'}، '
          'والاستهلاك المرحَّل لفاتورة الشهر: ${carried.toStringAsFixed(2)} وحدة.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    _showSnack('تم استبدال العداد بنجاح.');
  }

  Future<void> _openAddNewReadingDialog(
    SessionInfo session,
    MeterRecord meter,
  ) async {
    final bool isAdmin = session.role == UserRoleType.admin;
    final bool isStaff = session.role == UserRoleType.staff;

    if (isStaff &&
        session.staffAccount != null &&
        !session.staffAccount!.canRecordPayments &&
        !session.staffAccount!.canManageMeters) {
      _showSnack('لا تملك صلاحية إضافة قراءة جديدة.', isError: true);
      return;
    }

    meter.normalizeMonthsSequence();

    final baseMonths = _collectKnownMonths(includeNextYearAfterDecember: true);
    String defaultNextMonth =
        baseMonths.contains('ديسمبر 2026') ? 'ديسمبر 2026' : baseMonths.last;

    final recordedRanks = meter.monthCurrentReadings.keys
        .map((m) => monthSortRank(m))
        .whereType<int>()
        .toList();
    final existingRanks = recordedRanks.isNotEmpty
        ? recordedRanks
        : meter.billedMonths
            .map((m) => monthSortRank(m))
            .whereType<int>()
            .toList();
    if (existingRanks.isNotEmpty) {
      existingRanks.sort();
      final nextRank = existingRanks.last + 1;
      final nextYear = nextRank ~/ 12;
      final nextMonthIdx = nextRank % 12;
      defaultNextMonth = '${kArabicMonthNames[nextMonthIdx]} $nextYear';
    }

    String chosenMonth = defaultNextMonth;
    final newReadingCtrl = TextEditingController();
    final noteCtrl =
        TextEditingController(text: meter.monthNotes[chosenMonth] ?? '');
    final manualAmountCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final selectableMonths = availableMonthsSequence(
            maxYear: 2026,
            extraMonths: [...baseMonths, chosenMonth],
            includeNextYearAfterDecember: true,
          );
          if (!selectableMonths.contains(chosenMonth)) {
            chosenMonth = selectableMonths.first;
          }

          final double autoPrevReading =
              meter.previousReadingForMonth(chosenMonth);
          final enteredNew = double.tryParse(newReadingCtrl.text.trim());
          final hasNewReading = enteredNew != null;
          final isValidReading =
              hasNewReading && (enteredNew == 0 || enteredNew >= autoPrevReading);
          final consumption = !isValidReading
              ? 0.0
              : meter.consumptionForMonth(chosenMonth, enteredNew);
          final tariff = _store.defaultUnitPrice;
          final computedAmount =
              double.parse((consumption * tariff).toStringAsFixed(2));

          return AlertDialog(
            title: Text(
              'إضافة قراءة / فاتورة جديدة — عداد ${meter.meterNumber}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: DawadiyaColors.tint(const Color(0xFFEAF2F8)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'العميل: ${meter.clientName} (${meter.meterUsername})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'الأشهر المنسّقة للعداد: ${meter.billedMonths.join(' ← ')}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: chosenMonth,
                    decoration: const InputDecoration(
                      labelText: 'شهر القراءة / الفاتورة الجديدة (2026 وما بعدها)',
                      border: OutlineInputBorder(),
                    ),
                    items: selectableMonths
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setLocal(() {
                          chosenMonth = v;
                          noteCtrl.text = meter.monthNotes[v] ?? '';
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () {
                        final curYear = parseYearFromMonthLabel(chosenMonth) ?? 2026;
                        final nextYearMonth = 'يناير ${curYear + 1}';
                        setLocal(() {
                          chosenMonth = nextYearMonth;
                          noteCtrl.text = meter.monthNotes[nextYearMonth] ?? '';
                        });
                      },
                      icon: const Icon(Icons.date_range, size: 18),
                      label: Text(
                        'الانتقال إلى سنة ${(parseYearFromMonthLabel(chosenMonth) ?? 2026) + 1}',
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextFormField(
                    key: ValueKey('prev_locked_$autoPrevReading'),
                    initialValue: autoPrevReading.toString(),
                    readOnly: true,
                    enabled: false,
                    decoration: const InputDecoration(
                      labelText:
                          'القراءة القديمة (تلقائية من الشهر السابق / تسجيل العداد)',
                      border: OutlineInputBorder(),
                      filled: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newReadingCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'أدخل القراءة الجديدة (الحالية)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (hasNewReading && !isValidReading)
                    const Text(
                      'القراءة الجديدة يجب أن تكون 0 أو أكبر من أو تساوي القراءة القديمة التلقائية.',
                      style: TextStyle(
                        color: Color(0xFFB3261E),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    )
                  else
                    Text(
                      'الاستهلاك المحسوب: ${consumption.toStringAsFixed(2)} م³ | قيمة الفاتورة التلقائية: ${computedAmount.toStringAsFixed(2)} ر.ي',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        color: DawadiyaColors.text,
                      ),
                    ),
                  if (isAdmin) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: manualAmountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText:
                            'تخصيص مبلغ يدوي للشهر (اختياري للمسؤول — الافتراضي: ${computedAmount.toStringAsFixed(2)})',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظة القراءة / الفاتورة (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.save),
                onPressed: () async {
                  if (newReadingCtrl.text.trim().isEmpty ||
                      enteredNew == null ||
                      (enteredNew != 0 && enteredNew < autoPrevReading)) {
                    _showSnack(
                      'يرجى إدخال قراءة جديدة صحيحة (0 أو أكبر من أو تساوي القراءة القديمة $autoPrevReading).',
                      isError: true,
                    );
                    return;
                  }

                  // شهر عليه دفعات: قراءته مقفلة نهائياً (حتى للمسؤول) حتى
                  // لا يتغير مبلغ فاتورة تم تحصيل شيء منها.
                  if (meter.isMonthReadingLocked(chosenMonth)) {
                    _showSnack(
                      'شهر $chosenMonth عليه دفعات مسجلة، وقراءته مقفلة ولا يمكن تعديلها.',
                      isError: true,
                    );
                    return;
                  }

                  final double prevLocked = autoPrevReading;
                  final double currNew = enteredNew;
                  final double cons =
                      meter.consumptionForMonth(chosenMonth, currNew);
                  final double tariffRate = _store.defaultUnitPrice;

                  double monthBillAmount =
                      double.parse((cons * tariffRate).toStringAsFixed(2));
                  if (isAdmin && manualAmountCtrl.text.trim().isNotEmpty) {
                    final parsedManual =
                        double.tryParse(manualAmountCtrl.text.trim());
                    if (parsedManual != null && parsedManual >= 0) {
                      monthBillAmount =
                          double.parse(parsedManual.toStringAsFixed(2));
                    }
                  }

                  meter.previousReading = prevLocked;
                  if (currNew > 0) {
                    meter.currentReading = currNew;
                  }
                  meter.tariffPerUnit = tariffRate;
                  meter.monthPreviousReadings[chosenMonth] = prevLocked;
                  meter.monthCurrentReadings[chosenMonth] = currNew;

                  if (!meter.billedMonths.contains(chosenMonth)) {
                    meter.billedMonths.add(chosenMonth);
                  }
                  meter.normalizeMonthsSequence();

                  meter.applyMonthAmount(chosenMonth, monthBillAmount);
                  meter.monthUnitPrices[chosenMonth] = tariffRate;
                  // السيرفر يحسب المبلغ بنفسه بنفس القاعدة (المبلغ اليدوي لا يُرسل)
                  _sync?.send('record_reading',
                      {'meterId': meter.id, 'month': chosenMonth, 'reading': currNew},
                      meterId: meter.id);
                  if (session.role == UserRoleType.admin) {
                    meter.setMonthCollector(chosenMonth, _store.adminDisplayName, '');
                  } else {
                    meter.setMonthCollector(
                      chosenMonth,
                      session.staffAccount?.name ?? session.displayName,
                      session.staffAccount?.phone ?? '',
                    );
                  }

                  final noteVal = noteCtrl.text.trim();
                  if (noteVal.isEmpty) {
                    meter.monthNotes.remove(chosenMonth);
                  } else {
                    meter.monthNotes[chosenMonth] = noteVal;
                  }

                  _addLog(
                    category: 'meter_edit',
                    monthKey: chosenMonth,
                    title:
                        'إضافة قراءة / فاتورة جديدة ($chosenMonth) — ${_actorLabel(session)}',
                    details:
                        'العميل: ${meter.clientName} (عداد ${meter.meterNumber}) | الشهر: $chosenMonth | القراءة القديمة التلقائية: $prevLocked | القراءة الجديدة: $currNew | الاستهلاك: ${cons.toStringAsFixed(2)} م³ | قيمة الفاتورة: ${monthBillAmount.toStringAsFixed(2)} ر.ي.',
                    actor: _actorLabel(session),
                  );

                  await _saveStore();
                  if (mounted) Navigator.pop(ctx);
                  _showSnack(
                      'تمت إضافة القراءة الجديدة وتنسيق الأشهر وحفظ الفاتورة.');
                },
                label: const Text('حفظ القراءة الجديدة'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _cancelMonthPayments(
    SessionInfo session,
    MeterRecord meter,
    String month,
  ) async {
    if (!await _ownerGate(
        'cancel_month_payments',
        'إلغاء دفعات $month — ${meter.clientName} (عداد ${meter.meterNumber})',
        {'meterId': meter.id, 'month': month})) {
      return;
    }
    // فحص مسبق بنسخة تجريبية (القاعدة نفسها في النواة والسيرفر)
    final probe = MeterRecord.fromJson(meter.toJson());
    final probeErr = probe.cancelMonthPayments(month);
    if (probeErr != null) {
      _showSnack(probeErr, isError: true);
      return;
    }
    final double cancelledAmt = meter.paidForMonth(month);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد إلغاء السداد'),
        content: Text(
          'سيتم إلغاء كل دفعات شهر $month للعميل ${meter.clientName} (المبلغ: ${cancelledAmt.toStringAsFixed(2)} ر.ي) وإرجاع أثرها على المحفظة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد الإلغاء'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    meter.cancelMonthPayments(month);
    _sync?.send('cancel_month_payments', {'meterId': meter.id, 'month': month},
        meterId: meter.id);
    _addLog(
      category: 'payment',
      monthKey: month,
      title: 'إلغاء سداد فاتورة — ${_actorLabel(session)}',
      details:
          'تم إلغاء دفعات شهر $month للعميل ${meter.clientName} (عداد رقم ${meter.meterNumber}) بمبلغ ${cancelledAmt.toStringAsFixed(2)} ر.ي.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    _showSnack('تم إلغاء سداد شهر $month.');
  }

  Future<void> _handlePaymentAction(
    SessionInfo session,
    MeterRecord meter,
    String month,
  ) async {
    if (meter.isMonthPaid(month)) {
      if (session.role != UserRoleType.admin) {
        _showSnack('إلغاء السداد متاح للمسؤول فقط وليس للموظف.',
            isError: true);
        return;
      }
      await _cancelMonthPayments(session, meter, month);
      return;
    }

    final double totalDue = meter.amountForMonth(month);
    final double partPaid = meter.paidForMonth(month);
    final dueAmount = meter.remainingForMonth(month);
    final hasWallet = meter.walletBalance > 0;
    String paymentMethod = 'كاش';
    final amountCtrl = TextEditingController(
      text: dueAmount > 0 ? dueAmount.toStringAsFixed(2) : '',
    );

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isWalletMode = paymentMethod == 'من رصيد المحفظة';
          final maxAllowed =
              isWalletMode ? meter.walletBalance : double.infinity;
          final entered = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
          final diff = entered - dueAmount;

          String statusPreview = isWalletMode
              ? 'رصيد المحفظة المتاح: ${meter.walletBalance.toStringAsFixed(2)} ر.ي — اكتب المبلغ المراد خصمه من المحفظة.'
              : 'أدخل المبلغ لتحديد حالة السداد.';
          Color statusColor = DawadiyaColors.text;

          if (amountCtrl.text.trim().isNotEmpty) {
            if (isWalletMode && entered > meter.walletBalance) {
              statusPreview =
                  'المبلغ أكبر من رصيد المحفظة المتاح (${meter.walletBalance.toStringAsFixed(2)} ر.ي).';
              statusColor = const Color(0xFFB3261E);
            } else if (diff.abs() < 0.009) {
              statusPreview =
                  'المبلغ كامل (${dueAmount.toStringAsFixed(2)} ر.ي) — سيتم تسديد الفاتورة بالكامل.';
              statusColor = const Color(0xFF1B5E20);
            } else if (diff > 0) {
              statusPreview = isWalletMode
                  ? 'سيتم خصم ${dueAmount.toStringAsFixed(2)} ر.ي فقط من المحفظة (قيمة المتبقي) وتسديد الفاتورة.'
                  : 'المبلغ زائد بمقدار +${diff.toStringAsFixed(2)} ر.ي — سيتم تسديد الفاتورة وإضافة الزائد إلى رصيد المحفظة.';
              statusColor = const Color(0xFF0E6BA8);
            } else {
              statusPreview =
                  'سداد جزئي — سيبقى ${(-diff).toStringAsFixed(2)} ر.ي متبقياً على هذا الشهر.';
              statusColor = const Color(0xFFB26A00);
            }
          }

          return AlertDialog(
            title: Text('تسديد فاتورة — $month'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'العميل: ${meter.clientName} | رقم العداد: ${meter.meterNumber}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(partPaid > 0
                      ? 'قيمة الفاتورة: ${totalDue.toStringAsFixed(2)} ر.ي | المسدد سابقاً: ${partPaid.toStringAsFixed(2)} ر.ي | المتبقي: ${dueAmount.toStringAsFixed(2)} ر.ي'
                      : 'قيمة الفاتورة المستحقة: ${dueAmount.toStringAsFixed(2)} ر.ي'),
                  Text(
                    'رصيد محفظة العميل: ${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1B5E20),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'اختر طريقة السداد:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('كاش'),
                        selected: paymentMethod == 'كاش',
                        onSelected: (_) {
                          setLocal(() {
                            paymentMethod = 'كاش';
                            if (dueAmount > 0) {
                              amountCtrl.text = dueAmount.toStringAsFixed(2);
                            }
                          });
                        },
                      ),
                      ChoiceChip(
                        label: const Text('حوالة بنكية'),
                        selected: paymentMethod == 'حوالة بنكية',
                        onSelected: (_) {
                          setLocal(() {
                            paymentMethod = 'حوالة بنكية';
                            if (dueAmount > 0) {
                              amountCtrl.text = dueAmount.toStringAsFixed(2);
                            }
                          });
                        },
                      ),
                      if (hasWallet)
                        ChoiceChip(
                          label: const Text('من رصيد المحفظة'),
                          selected: paymentMethod == 'من رصيد المحفظة',
                          onSelected: (_) {
                            setLocal(() {
                              paymentMethod = 'من رصيد المحفظة';
                              final suggested = dueAmount <= meter.walletBalance
                                  ? dueAmount
                                  : meter.walletBalance;
                              amountCtrl.text = suggested.toStringAsFixed(2);
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'اكتب المبلغ',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: statusColor.withOpacity(0.5)),
                    ),
                    child: Text(
                      statusPreview,
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              if (session.role == UserRoleType.admin &&
                  meter.paidForMonth(month) > 0)
                TextButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _cancelMonthPayments(session, meter, month);
                  },
                  child: const Text(
                    'إلغاء دفعات الشهر',
                    style: TextStyle(color: Color(0xFFB3261E)),
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () async {
                  if (amountCtrl.text.trim().isEmpty ||
                      double.tryParse(amountCtrl.text.trim()) == null) {
                    _showSnack('يرجى كتابة المبلغ أولاً.', isError: true);
                    return;
                  }
                  if (isWalletMode && entered > maxAllowed + 0.0001) {
                    _showSnack(
                      'المبلغ يتجاوز رصيد المحفظة المتاح (${meter.walletBalance.toStringAsFixed(2)} ر.ي).',
                      isError: true,
                    );
                    return;
                  }

                  final int paidHalalas = riyalsToHalalas(entered);
                  final int dueHalalas = riyalsToHalalas(dueAmount);
                  if (paidHalalas <= 0 && dueHalalas > 0) {
                    _showSnack('المبلغ يجب أن يكون أكبر من صفر.',
                        isError: true);
                    return;
                  }
                  // قاعدة المشروع: يُسدَّد هذا الشهر أولاً، والزائد يُنقص
                  // من باقي المديونية (الأحدث ثم الأقدم ثم الرصيد السابق)،
                  // وما يزيد بعد سداد كل شيء يذهب للمحفظة.
                  final List<Map<String, dynamic>> parts;
                  try {
                    parts = meter.applyPayment(
                      entered,
                      preferKey: month,
                      method: paymentMethod,
                      by: _actorLabel(session),
                      fromWallet: isWalletMode,
                    );
                  } on StateError catch (e) {
                    _showSnack(e.message, isError: true);
                    return;
                  }
                  _sync?.send('pay', {
                    'meterId': meter.id,
                    'amount': entered,
                    'month': month,
                    'method': paymentMethod,
                    'fromWallet': isWalletMode,
                  }, meterId: meter.id);
                  final outcomeDesc = parts
                      .map((p) =>
                          '${p['label']}: ${(p['amt'] as double).toStringAsFixed(2)}'
                          '${p['key'] == 'wallet' ? '' : ' (المتبقي ${(p['remaining'] as double).toStringAsFixed(2)})'}')
                      .join(' • ');

                  _addLog(
                    category: 'payment',
                    monthKey: month,
                    title:
                        'تسديد فاتورة ($paymentMethod) — ${_actorLabel(session)}',
                    details:
                        'العميل: ${meter.clientName} (عداد ${meter.meterNumber}) | الشهر: $month | الطريقة: $paymentMethod | $outcomeDesc',
                    actor: _actorLabel(session),
                  );

                  await _saveStore();
                  if (mounted) Navigator.pop(ctx);
                  _showSnack('تم تسجيل السداد ($paymentMethod) بنجاح.');
                },
                child: const Text('تأكيد التسديد'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildRevenueArchiveTab(SessionInfo session) {
    final isAdmin = session.role == UserRoleType.admin;
    final activeMeters = _store.meters.where((m) => !m.isArchived).toList();
    final archivedMeters = _store.meters.where((m) => m.isArchived).toList();
    final totalMetersCount = activeMeters.length;

    final monthsList = _collectKnownMonths();
    if (!monthsList.contains(_revenueSpecificMonth)) {
      _revenueSpecificMonth =
          monthsList.isNotEmpty ? monthsList.last : 'ديسمبر 2026';
    }

    final paidMetersForMonth = activeMeters
        .where((m) => m.isMonthPaid(_revenueSpecificMonth))
        .toList();
    final unpaidMetersForMonth = activeMeters
        .where(
          (m) =>
              m.billedMonths.contains(_revenueSpecificMonth) &&
              !m.isMonthPaid(_revenueSpecificMonth),
        )
        .toList();

    int monthIncomeHalalas = 0;
    int monthRemainingHalalas = 0;
    for (final m in activeMeters) {
      monthIncomeHalalas +=
          riyalsToHalalas(m.paidForMonth(_revenueSpecificMonth));
      if (!m.isMonthPaid(_revenueSpecificMonth) &&
          m.billedMonths.contains(_revenueSpecificMonth)) {
        monthRemainingHalalas +=
            riyalsToHalalas(m.remainingForMonth(_revenueSpecificMonth));
      }
    }
    final double monthIncome =
        double.parse(halalasToRiyalsText(monthIncomeHalalas));
    final double monthRemaining =
        double.parse(halalasToRiyalsText(monthRemainingHalalas));

    int monthExpensesHalalas = 0;
    int allExpensesHalalas = 0;
    for (final e in _store.maintenanceExpenses) {
      final int expHalalas = riyalsToHalalas(e.amount);
      allExpensesHalalas += expHalalas;
      if (e.monthKey == _revenueSpecificMonth) {
        monthExpensesHalalas += expHalalas;
      }
    }
    final double monthExpenses =
        double.parse(halalasToRiyalsText(monthExpensesHalalas));
    final double allExpenses =
        double.parse(halalasToRiyalsText(allExpensesHalalas));

    final int scopeExpensesHalalas =
        _revenueAllMonths ? allExpensesHalalas : monthExpensesHalalas;
    final int monthNetHalalas = monthIncomeHalalas - monthExpensesHalalas;
    final double scopeExpenses =
        double.parse(halalasToRiyalsText(scopeExpensesHalalas));
    final double monthNet = double.parse(halalasToRiyalsText(monthNetHalalas));

    int projectTotalBilledHalalas = 0;
    int projectTotalArrearsHalalas = 0;
    if (_revenueAllMonths) {
      for (final m in activeMeters) {
        projectTotalBilledHalalas += riyalsToHalalas(m.totalBilledAmount);
        projectTotalArrearsHalalas += riyalsToHalalas(m.totalUnpaidAmount);
      }
    } else {
      for (final m in activeMeters) {
        final int amtHalalas =
            riyalsToHalalas(m.amountForMonth(_revenueSpecificMonth));
        projectTotalBilledHalalas += amtHalalas;
        if (m.billedMonths.contains(_revenueSpecificMonth) &&
            !m.isMonthPaid(_revenueSpecificMonth)) {
          projectTotalArrearsHalalas +=
              riyalsToHalalas(m.remainingForMonth(_revenueSpecificMonth));
        }
      }
    }
    final double projectTotalBilled =
        double.parse(halalasToRiyalsText(projectTotalBilledHalalas));
    final double projectTotalArrears =
        double.parse(halalasToRiyalsText(projectTotalArrearsHalalas));

    const categories = [
      'جميع الأصناف',
      'مجموع عدد العدادات المسجلة',
      'الحسابات المسددة',
      'العدادات التي لم تدفع',
      'مجموع الدخل لهذا الشهر',
      'مجموع المتبقي لهذا الشهر',
      'مجموع المشروع بالكامل',
      'مجموع المتأخرات بالكامل',
      'مصروفات الصيانة',
      'صافي الدخل بعد المصروفات',
    ];

    bool show(String c) =>
        _revenueCategoryFilter == 'جميع الأصناف' || _revenueCategoryFilter == c;
    final scopeLabel = _revenueAllMonths ? 'جميع الشهور' : _revenueSpecificMonth;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Icon(Icons.filter_alt, color: DawadiyaColors.blue),
            SizedBox(width: 6),
            Text('أرشيف الحسابات والإيرادات',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: DawadiyaColors.text)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _filterPill(
                icon: Icons.calendar_month,
                label: _revenueSpecificMonth,
                onTap: () async {
                  final v = await _pickFromList(
                      'الشهر والسنوات', monthsList, _revenueSpecificMonth);
                  if (v != null) setState(() => _revenueSpecificMonth = v);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _filterPill(
                icon: Icons.sell_outlined,
                label: _revenueCategoryFilter,
                onTap: () async {
                  final v = await _pickFromList('الصنف / الفاتورة',
                      categories.toList(), _revenueCategoryFilter);
                  if (v != null) setState(() => _revenueCategoryFilter = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (show('مجموع عدد العدادات المسجلة'))
          _revStat(Icons.groups, 'عدد العدادات المشغّلة',
              '$totalMetersCount', DawadiyaColors.blue,
              sub: 'المؤرشفة: ${archivedMeters.length}'),
        if (show('الحسابات المسددة'))
          _revStat(Icons.event_available,
              'عدد الحسابات المسددة ($_revenueSpecificMonth)',
              '${paidMetersForMonth.length}', DawadiyaColors.blue),
        if (show('العدادات التي لم تدفع'))
          _revStat(Icons.error, 'عدد العدادات التي لم تدفع ($_revenueSpecificMonth)',
              '${unpaidMetersForMonth.length}', DawadiyaColors.danger,
              danger: true,
              onTap: unpaidMetersForMonth.isEmpty
                  ? null
                  : () => _pushThemedPage(
                        'لم تدفع — $_revenueSpecificMonth',
                        '${unpaidMetersForMonth.length} عداد',
                        (_) => ListView(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
                          children: [
                            for (final u in unpaidMetersForMonth)
                              GlassCard(
                                child: ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(u.clientName,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800)),
                                  subtitle: Text(u.meterNumber),
                                  trailing: Text(
                                      '${u.remainingForMonth(_revenueSpecificMonth).toStringAsFixed(2)} ر.ي',
                                      style: const TextStyle(
                                          color: DawadiyaColors.danger,
                                          fontWeight: FontWeight.bold)),
                                ),
                              ),
                          ],
                        ),
                      )),
        const Divider(height: 22),
        if (show('مجموع الدخل لهذا الشهر'))
          _revStat(Icons.check_circle, 'مجموع الدخل ($_revenueSpecificMonth)',
              '${monthIncome.toStringAsFixed(2)} ر.ي', DawadiyaColors.success),
        if (show('مجموع المتبقي لهذا الشهر'))
          _revStat(Icons.savings, 'مجموع المتبقي ($_revenueSpecificMonth)',
              '${monthRemaining.toStringAsFixed(2)} ر.ي', DawadiyaColors.blue),
        if (isAdmin && show('مصروفات الصيانة'))
          _revStat(Icons.build_circle, 'مصروفات الصيانة ($_revenueSpecificMonth)',
              '${monthExpenses.toStringAsFixed(2)} ر.ي', DawadiyaColors.deep),
        if (isAdmin && show('صافي الدخل بعد المصروفات'))
          _revStat(Icons.account_balance, 'صافي الدخل بعد المصروفات',
              '${monthNet.toStringAsFixed(2)} ر.ي',
              monthNet >= 0 ? DawadiyaColors.success : DawadiyaColors.danger),
        const SizedBox(height: 6),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment<bool>(value: false, label: Text('شهر منفصل')),
            ButtonSegment<bool>(value: true, label: Text('جميع الشهور')),
          ],
          selected: {_revenueAllMonths},
          onSelectionChanged: (sel) =>
              setState(() => _revenueAllMonths = sel.first),
        ),
        const SizedBox(height: 10),
        if (show('مجموع المشروع بالكامل'))
          _revStat(Icons.receipt_long, 'مجموع المشروع ($scopeLabel)',
              '${projectTotalBilled.toStringAsFixed(2)} ر.ي', DawadiyaColors.blue),
        if (show('مجموع المتأخرات بالكامل'))
          _revStat(Icons.warning_amber, 'مجموع المتأخرات ($scopeLabel)',
              '${projectTotalArrears.toStringAsFixed(2)} ر.ي', DawadiyaColors.danger),
        if (isAdmin && show('مصروفات الصيانة'))
          _revStat(Icons.handyman, 'إجمالي مصروفات الصيانة ($scopeLabel)',
              '${scopeExpenses.toStringAsFixed(2)} ر.ي', DawadiyaColors.deep),
        if (isAdmin &&
            (show('مصروفات الصيانة') || show('صافي الدخل بعد المصروفات'))) ...[
          const SizedBox(height: 10),
          _financeSummaryCard(_revenueAllMonths ? null : _revenueSpecificMonth),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: _openMaintenanceExpensesDialog,
            icon: const Icon(Icons.build_circle_outlined),
            label: const Text('قائمة مصروفات الصيانة'),
          ),
        ],
        // الأرشيف للمالك والمسؤول (الحذف النهائي للمالك بس)
        if (isAdmin && archivedMeters.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'أرشيف العدادات المحفوظة (${archivedMeters.length})',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...archivedMeters.map(
                    (am) => Card(
                      color: DawadiyaColors.tint(const Color(0xFFF7FAFD)),
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(
                          '${am.clientName} — عداد رقم ${am.meterNumber}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          'مؤرشف منذ: ${am.archivedAt.isEmpty ? '-' : am.archivedAt} | بواسطة: ${am.archivedBy.isEmpty ? 'المسؤول' : am.archivedBy} | المتبقي: ${am.totalUnpaidAmount.toStringAsFixed(2)} ر.ي',
                        ),
                        trailing: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _restoreArchivedMeter(session, am),
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  Icon(Icons.unarchive, size: 18),
                                  SizedBox(width: 4),
                                  Text('استعادة'),
                                ]),
                              ),
                            ),
                            if (session.isOwner) const SizedBox(height: 6),
                            if (session.isOwner)
                            InkWell(
                              onTap: () => _deleteMeterForever(am),
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  Icon(Icons.delete_forever,
                                      size: 18, color: DawadiyaColors.danger),
                                  SizedBox(width: 4),
                                  Text('حذف نهائي',
                                      style: TextStyle(color: DawadiyaColors.danger)),
                                ]),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _confirmDepositSubmission(DepositReceiptSubmission sub) async {
    if (sub.status != 'قيد المراجعة') {
      _showSnack('تمت معالجة هذا الطلب مسبقاً (${sub.status}).', isError: true);
      return;
    }
    MeterRecord? targetMeter;
    for (final m in _store.meters) {
      if (m.id == sub.clientId || m.meterNumber == sub.meterNumber) {
        targetMeter = m;
        break;
      }
    }
    if (targetMeter != null) {
      targetMeter.creditWallet(sub.amount,
          channel: sub.channel, receipt: sub.receiptLabel);
    }
    _sync?.send('confirm_deposit', {'depositId': sub.id},
        meterId: targetMeter?.id);
    sub.status = 'مؤكد';
    _addLog(
      category: 'wallet_recharge',
      monthKey: _revenueSpecificMonth,
      title: 'تأكيد طلب شحن محفظة — المسؤول',
      details:
          'أكد المسؤول طلب شحن محفظة العميل ${sub.clientName} (عداد ${sub.meterNumber}) بمبلغ ${sub.amount.toStringAsFixed(2)} ر.ي عبر ${sub.channel} (${sub.receiptLabel}).',
      actor: 'المسؤول',
    );
    await _saveStore();
    _showSnack('تم تأكيد الطلب وإضافة المبلغ إلى محفظة العميل.');
  }

  Future<void> _rejectDepositSubmission(DepositReceiptSubmission sub) async {
    if (sub.status != 'قيد المراجعة') {
      _showSnack('تمت معالجة هذا الطلب مسبقاً (${sub.status}).', isError: true);
      return;
    }
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('سبب رفض طلب الشحن'),
        content: TextField(
          controller: reasonCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            hintText: 'مثال: رقم العملية غير موجود في كشف الحساب',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              if (reasonCtrl.text.trim().length < 3) return;
              Navigator.pop(ctx, reasonCtrl.text.trim());
            },
            child: const Text('رفض الطلب'),
          ),
        ],
      ),
    );
    if (reason == null) return;
    sub.status = 'مرفوض';
    sub.reviewNote = reason;
    _sync?.send('reject_deposit', {'depositId': sub.id, 'note': reason});
    for (final m in _store.meters) {
      if (m.id == sub.clientId || m.meterNumber == sub.meterNumber) {
        m.addNotification(
          'تم رفض طلب الشحن ❌',
          'طلب شحن ${sub.amount.toStringAsFixed(2)} ر.ي عبر ${sub.channel} '
              '(رقم العملية: ${sub.receiptLabel}) لم يُقبل. السبب: $reason',
        );
        break;
      }
    }
    _addLog(
      category: 'wallet_recharge',
      monthKey: _revenueSpecificMonth,
      title: 'رفض طلب شحن محفظة — المسؤول',
      details:
          'رفض المسؤول طلب شحن محفظة العميل ${sub.clientName} (عداد ${sub.meterNumber}) بمبلغ ${sub.amount.toStringAsFixed(2)} ر.ي عبر ${sub.channel} (${sub.receiptLabel}).',
      actor: 'المسؤول',
    );
    await _saveStore();
    _showSnack('تم رفض طلب شحن المحفظة.');
  }

  void _openAdminWalletRequestsModal() {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.account_balance_wallet_outlined, color: DawadiyaColors.text),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'قائمة طلبات شحن المحافظ المستقلة (للمسؤول)',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 660,
            child: _store.depositSubmissions.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('لا توجد طلبات شحن محفظة واردة حالياً.'),
                  )
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: _store.depositSubmissions.map((sub) {
                        final isPending = sub.status == 'قيد المراجعة';
                        return Card(
                          color: DawadiyaColors.tint(const Color(0xFFF7FAFD)),
                          margin: const EdgeInsets.only(bottom: 8),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'العميل: ${sub.clientName} — عداد رقم ${sub.meterNumber}',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  'الوسيلة: ${sub.channel} | المبلغ: ${sub.amount.toStringAsFixed(2)} ر.ي | المرفق: ${sub.receiptLabel}',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                Text(
                                  'الحالة: ${sub.status} • ${sub.timestamp}',
                                  style: TextStyle(
                                      fontSize: 12, color: DawadiyaColors.muted),
                                ),
                                if (sub.receiptImagePath.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  TextButton.icon(
                                    onPressed: () => _openFullImagePreview(
                                        'صورة الإيداع — ${sub.receiptLabel}',
                                        sub.receiptImagePath),
                                    icon: const Icon(Icons.image_outlined, size: 17),
                                    label: const Text('معاينة صورة الإيداع'),
                                  ),
                                ],
                                if (isPending) ...[
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      FilledButton.icon(
                                        onPressed: () async {
                                          await _confirmDepositSubmission(sub);
                                          setLocal(() {});
                                        },
                                        icon: const Icon(Icons.check_circle_outline,
                                            size: 18),
                                        label: const Text('تأكيد'),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: const Color(0xFFB3261E),
                                          side: const BorderSide(
                                              color: Color(0xFFB3261E)),
                                        ),
                                        onPressed: () async {
                                          await _rejectDepositSubmission(sub);
                                          setLocal(() {});
                                        },
                                        icon: const Icon(Icons.cancel_outlined,
                                            size: 18),
                                        label: const Text('رفض'),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  /// بطاقة إحصائية بأيقونة دائرية (الإيرادات والرقابة)
  Widget _revStat(IconData icon, String label, String value, Color color,
      {String? sub, bool danger = false, VoidCallback? onTap}) {
    return GlassCard(
      onTap: onTap,
      color: danger ? DawadiyaColors.dangerBg : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: danger ? DawadiyaColors.dangerText : DawadiyaColors.text)),
                FittedBox(
                  alignment: AlignmentDirectional.centerStart,
                  fit: BoxFit.scaleDown,
                  child: Text(value,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: danger ? DawadiyaColors.dangerText : color)),
                ),
                if (sub != null)
                  Text(sub,
                      style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              ],
            ),
          ),
          if (onTap != null) Icon(Icons.chevron_left, color: color),
        ],
      ),
    );
  }

  Widget _buildAdminDepositApprovalsCard() {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'قائمة صور الإيداعات وشحن المحافظ (للمسؤول فقط)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _openAdminWalletRequestsModal,
                  icon: const Icon(Icons.open_in_new, size: 17),
                  label: const Text('نافذة مستقلة'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_store.depositSubmissions.isEmpty)
              Text(
                'لا توجد إيداعات أو طلبات شحن واردة حالياً.',
                style: TextStyle(fontSize: 13, color: DawadiyaColors.muted),
              )
            else
              ..._store.depositSubmissions.map((sub) {
                final isPending = sub.status == 'قيد المراجعة';
                return Card(
                  color: DawadiyaColors.tint(const Color(0xFFF7FAFD)),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'العميل: ${sub.clientName} — عداد رقم ${sub.meterNumber}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'الوسيلة: ${sub.channel} | المبلغ: ${sub.amount.toStringAsFixed(2)} ر.ي | المرفق: ${sub.receiptLabel}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        Text(
                          'الحالة: ${sub.status} • ${sub.timestamp}',
                          style: TextStyle(
                              fontSize: 12, color: DawadiyaColors.muted),
                        ),
                        if (sub.receiptImagePath.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          TextButton.icon(
                            onPressed: () => _openFullImagePreview(
                                'صورة الإيداع — ${sub.receiptLabel}',
                                sub.receiptImagePath),
                            icon: const Icon(Icons.image_outlined, size: 17),
                            label: const Text('معاينة صورة الإيداع'),
                          ),
                        ],
                        if (isPending) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              FilledButton.icon(
                                onPressed: () => _confirmDepositSubmission(sub),
                                icon: const Icon(Icons.check_circle_outline,
                                    size: 18),
                                label: const Text('تأكيد'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFB3261E),
                                  side: const BorderSide(
                                      color: Color(0xFFB3261E)),
                                ),
                                onPressed: () => _rejectDepositSubmission(sub),
                                icon: const Icon(Icons.cancel_outlined,
                                    size: 18),
                                label: const Text('رفض'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminManagementCard(SessionInfo session) {
    final unitPriceCtrl =
        TextEditingController(text: _store.defaultUnitPrice.toString());
    final kuraimiCtrl = TextEditingController(text: _store.kuraimiAccount);
    final jaibCtrl = TextEditingController(text: _store.jaibWalletAccount);
    final customPayCtrl =
        TextEditingController(text: _store.customPaymentAccount);

    final adminEmailCtrl = TextEditingController(text: _store.adminEmail);
    final adminPassCtrl = TextEditingController();

    final empNameCtrl = TextEditingController();
    final empNumCtrl = TextEditingController();
    final empUserCtrl = TextEditingController();
    final empPassCtrl = TextEditingController();

    final phoneCtrl =
        TextEditingController(text: _store.supportConfig.supportPhone);
    final waCtrl =
        TextEditingController(text: _store.supportConfig.whatsappNumber);
    final providerCtrl =
        TextEditingController(text: _store.supportConfig.aiProvider);
    bool aiEnabled = _store.supportConfig.aiEnabled;

    return StatefulBuilder(
      builder: (ctx, setLocal) => Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'قائمة المسؤول — الأسعار وحسابات الدفع للعميل',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: unitPriceCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'سعر الوحدة الواحدة (ر.ي) — يُطبق على العدادات',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: kuraimiCtrl,
                decoration: const InputDecoration(
                  labelText: 'حساب بنك الكريمي (يُعرض للعميل للدفع)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: jaibCtrl,
                decoration: const InputDecoration(
                  labelText: 'حساب محفظة جيب (يُعرض للعميل للدفع)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: customPayCtrl,
                decoration: const InputDecoration(
                  labelText: 'حساب آخر للدفع يوضحه المسؤول ويظهر للعميل',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () async {
                  final parsed = double.tryParse(unitPriceCtrl.text.trim());
                  if (parsed == null || parsed <= 0) {
                    _showSnack('أدخل سعر وحدات صحيحاً أكبر من صفر.',
                        isError: true);
                    return;
                  }
                  _store.defaultUnitPrice = parsed;
    _sync?.send('set_unit_price', {'price': parsed});
                  for (final m in _store.meters) {
                    m.tariffPerUnit = parsed;
                  }
                  _store.kuraimiAccount = kuraimiCtrl.text.trim();
                  _store.jaibWalletAccount = jaibCtrl.text.trim();
                  _store.customPaymentAccount = customPayCtrl.text.trim();
                  _addLog(
                    category: 'general',
                    monthKey: _revenueSpecificMonth,
                    title: 'تحديث سعر الوحدات وحسابات الدفع — المسؤول',
                    details:
                        'تم تعيين سعر الوحدة: ${parsed.toStringAsFixed(2)} ر.ي وتحديث حسابات الدفع للعملاء.',
                    actor: 'المسؤول',
                  );
                  await _saveStore();
                  _showSnack(
                      'تم حفظ سعر الوحدات وتطبيقه على العدادات وحفظ حسابات الدفع.');
                },
                child: const Text('حفظ وتطبيق السعر وحسابات الدفع'),
              ),
              const Divider(height: 28),
              const Text(
                'إعدادات حساب المسؤول (البريد الإلكتروني وكلمة المرور)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: adminEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني الخاص بالمسؤول',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: adminPassCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور الجديدة الخاصة بالمسؤول',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final newEmail = adminEmailCtrl.text.trim();
                  final newPass = adminPassCtrl.text.trim();
                  if (newEmail.isEmpty && newPass.isEmpty) {
                    _showSnack(
                        'أدخل بريداً إلكترونياً أو كلمة مرور جديدة للمسؤول.',
                        isError: true);
                    return;
                  }
                  if (newEmail.isNotEmpty) {
                    _store.adminEmail = newEmail;
                  }
                  if (newPass.isNotEmpty) {
                    _store.adminPassword =
                        PasswordSecurityUtil.hashPassword(newPass);
                  }
                  adminPassCtrl.clear();
                  _addLog(
                    category: 'password',
                    monthKey: _revenueSpecificMonth,
                    title: 'تحديث بيانات حساب المسؤول',
                    details:
                        'تم تحديث بيانات حساب المسؤول${newEmail.isNotEmpty ? ' (البريد: $newEmail)' : ''}${newPass.isNotEmpty ? ' وكلمة المرور' : ''}.',
                    actor: 'المسؤول',
                  );
                  await _saveStore();
                  _showSnack('تم تحديث بيانات حساب المسؤول وحفظها.');
                },
                icon: const Icon(Icons.admin_panel_settings_outlined),
                label: const Text('حفظ بيانات المسؤول'),
              ),
              const Divider(height: 28),
              Text(
                'إدارة الموظفين (العدد الحالي: ${_store.staffAccounts.length})',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: empNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم الموظف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: empNumCtrl,
                decoration: const InputDecoration(
                  labelText: 'رقم الموظف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: empUserCtrl,
                decoration: const InputDecoration(
                  labelText: 'الاسم المستخدم الخاص بالموظف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: empPassCtrl,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () async {
                  final name = empNameCtrl.text.trim();
                  final empNo = empNumCtrl.text.trim();
                  final u = empUserCtrl.text.trim();
                  final p = empPassCtrl.text.trim();

                  if (name.isEmpty ||
                      empNo.isEmpty ||
                      !isValidMultilingualUsername(u) ||
                      p.isEmpty) {
                    _showSnack(
                      'أدخل اسم الموظف، رقم الموظف، اسم مستخدم صالح (عربي/إنجليزي/أرقام)، وكلمة المرور.',
                      isError: true,
                    );
                    return;
                  }

                  _store.staffAccounts.add(
                    StaffAccount(
                      name: name,
                      employeeNumber: empNo,
                      username: u,
                      password: PasswordSecurityUtil.hashPassword(p),
                      canManageMeters: false,
                      canRecordPayments: true,
                      canViewArchive: true,
                    ),
                  );
                  _addLog(
                    category: 'general',
                    monthKey: _selectedMonthFilter,
                    title: 'إضافة موظف — ${_actorLabel(session)}',
                    details:
                        'تمت إضافة الموظف: $name (رقم الموظف: $empNo | اسم المستخدم: $u) بصلاحية إضافة قراءة جديدة وتسديد فقط.',
                    actor: _actorLabel(session),
                  );
                  empNameCtrl.clear();
                  empNumCtrl.clear();
                  empUserCtrl.clear();
                  empPassCtrl.clear();
                  await _saveStore();
                  setLocal(() {});
                  _showSnack(
                      'تمت إضافة الموظف وحفظ بياناته فوراً في المخزن المحلي.');
                },
                icon: const Icon(Icons.person_add),
                label: const Text('إضافة موظف'),
              ),
              const SizedBox(height: 12),
              if (_store.staffAccounts.isEmpty)
                Text(
                  'لا يوجد موظفون مضافون حالياً.',
                  style: TextStyle(fontSize: 13, color: DawadiyaColors.muted),
                )
              else
                ...List.generate(_store.staffAccounts.length, (idx) {
                  final st = _store.staffAccounts[idx];
                  return Card(
                    color: DawadiyaColors.tint(const Color(0xFFF7FAFD)),
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text('${st.name} (رقم: ${st.employeeNumber})'),
                      subtitle: Text('اسم المستخدم: ${st.username}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'تغيير كلمة مرور الموظف',
                            icon: const Icon(Icons.key),
                            onPressed: () async {
                              final newPass = await _promptNewPassword(
                                  '${st.name} (${st.username})');
                              if (newPass != null && newPass.isNotEmpty) {
                                st.password =
                                    PasswordSecurityUtil.hashPassword(newPass);
                                _addLog(
                                  category: 'password',
                                  monthKey: _selectedMonthFilter,
                                  title: 'تغيير كلمة مرور موظف — المسؤول',
                                  details:
                                      'تم تغيير كلمة مرور الموظف (${st.name} / ${st.username}) وتحديثها فوراً.',
                                  actor: 'المسؤول',
                                );
                                await _saveStore();
                                setLocal(() {});
                                _showSnack(
                                    'تم تحديث كلمة مرور الموظف وحفظها فوراً.');
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'حذف موظف',
                            icon: const Icon(Icons.delete_outline,
                                color: Color(0xFFB3261E)),
                            onPressed: () async {
                              final removed =
                                  _store.staffAccounts.removeAt(idx);
                              _addLog(
                                category: 'general',
                                monthKey: _selectedMonthFilter,
                                title: 'حذف موظف — المسؤول',
                                details:
                                    'تم حذف الموظف (${removed.name} / ${removed.username}) من المخزن المحلي.',
                                actor: 'المسؤول',
                              );
                              await _saveStore();
                              setLocal(() {});
                              _showSnack('تم حذف الموظف.');
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              const Divider(height: 28),
              const Text(
                'إعدادات الدعم الفني وواتساب التطبيق (خاص بالمسؤول)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(
                  labelText: 'رقم الدعم الفني',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: waCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'رقم واتساب الخاص بالتطبيق',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: providerCtrl,
                decoration: const InputDecoration(
                  labelText: 'معيار / مزوّد الرد الذكي (AI / Webhook)',
                  border: OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                value: aiEnabled,
                onChanged: (v) => setLocal(() => aiEnabled = v),
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'تفعيل معيار الرد الذكي للاستعلام عن الفواتير عبر الجوال'),
              ),
              OutlinedButton(
                onPressed: () async {
                  _store.supportConfig = SupportAndAiConfig(
                    supportPhone: phoneCtrl.text.trim(),
                    whatsappNumber: waCtrl.text.trim(),
                    aiEnabled: aiEnabled,
                    aiProvider: providerCtrl.text.trim().isEmpty
                        ? 'webhook_ai'
                        : providerCtrl.text.trim(),
                  );
                  await _saveStore();
                  _showSnack('تم حفظ إعدادات الدعم الفني والواتساب.');
                },
                child: const Text('حفظ إعدادات الدعم الفني'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // أقسام الرقابة: الاسم ← شرط التصنيف
  static final Map<String, bool Function(AuditLogEntry)> _auditSections = {
    'الكل': (_) => true,
    'تسجيل العدادات': (e) => e.category == 'meter_add',
    'أرشفة العدادات': (e) => e.category == 'meter_archive',
    'تعديلات كلمات المرور': (e) => e.category == 'password',
    'السداد': (e) => e.category == 'payment' || e.category == 'wallet_recharge',
    'القراءات': (e) => e.category == 'meter_edit' || e.category == 'meter_replace',
    'الصيانة': (e) => e.title.contains('صيانة'),
    'الموظفين': (e) => e.title.contains('موظف'),
    'المسؤولين': (e) => e.actor.startsWith('المسؤول:'),
  };

  IconData _auditIcon(AuditLogEntry e) {
    switch (e.category) {
      case 'meter_add':
        return Icons.add_circle_outline;
      case 'meter_archive':
        return Icons.archive_outlined;
      case 'password':
        return Icons.key;
      case 'payment':
        return Icons.payments_outlined;
      case 'wallet_recharge':
        return Icons.account_balance_wallet_outlined;
      case 'meter_edit':
        return Icons.speed;
      case 'meter_replace':
        return Icons.swap_horizontal_circle_outlined;
      case 'admin_ops':
        return Icons.admin_panel_settings_outlined;
      default:
        return Icons.history;
    }
  }

  Widget _buildAuditTab() {
    final monthsList = _collectKnownMonths();
    if (_auditMonthFilter != 'الكل' && !monthsList.contains(_auditMonthFilter)) {
      _auditMonthFilter = 'الكل';
    }
    if (!_auditSections.containsKey(_auditSectionFilter)) {
      _auditSectionFilter = 'الكل';
    }
    final monthScoped = _store.logs
        .where((e) => _auditMonthFilter == 'الكل' || e.monthKey == _auditMonthFilter)
        // دخول وخروج المسؤول لا يظهران في الرقابة (مكانهما الجلسات)
        .where((e) => !(e.title.startsWith('تسجيل دخول المسؤول') ||
            e.title.startsWith('تسجيل خروج المسؤول')))
        // تغيير المسؤول أو المالك لكلمة مروره ما يظهر هنا
        .where((e) => !_isAdminOwnPasswordLog(e))
        // تحركات المالك ما تظهر للمسؤولين
        .where((e) => (_session?.isOwner ?? false) || !_isOwnerTrace(e.actor, e.title))
        .toList();
    final displayed =
        monthScoped.where(_auditSections[_auditSectionFilter]!).toList();
    final added = monthScoped.where((e) => e.category == 'meter_add').length;
    final archived = monthScoped.where((e) => e.category == 'meter_archive').length;
    final passwords = monthScoped.where((e) => e.category == 'password').length;
    final monthLabel =
        _auditMonthFilter == 'الكل' ? 'جميع الشهور' : _auditMonthFilter;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Icon(Icons.policy, color: DawadiyaColors.blue),
            SizedBox(width: 6),
            Text('سجل الرقابة',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: DawadiyaColors.text)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _filterPill(
                icon: Icons.calendar_month,
                label: monthLabel,
                onTap: () async {
                  final v = await _pickFromList('الشهر والسنوات',
                      ['جميع الشهور', ...monthsList], monthLabel);
                  if (v != null) {
                    setState(() =>
                        _auditMonthFilter = v == 'جميع الشهور' ? 'الكل' : v);
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _filterPill(
                icon: Icons.sell_outlined,
                label: _auditSectionFilter,
                onTap: () async {
                  final v = await _pickFromList(
                      'القسم', _auditSections.keys.toList(), _auditSectionFilter);
                  if (v != null) setState(() => _auditSectionFilter = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _revStat(Icons.fact_check, 'عدد العمليات ($monthLabel)',
            '${monthScoped.length}', DawadiyaColors.blue),
        _revStat(Icons.add_circle, 'عدادات مسجّلة', '$added', DawadiyaColors.blue),
        _revStat(Icons.archive, 'عدادات مؤرشفة', '$archived', DawadiyaColors.danger,
            danger: archived > 0),
        _revStat(Icons.key, 'تعديلات كلمات المرور', '$passwords', DawadiyaColors.deep),
        const Divider(height: 22),
        if (displayed.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('لا توجد سجلات مطابقة.')),
          )
        else
          ...displayed.take(300).map(
                (item) => GlassCard(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: DawadiyaColors.ice,
                        child: Icon(_auditIcon(item),
                            color: DawadiyaColors.blue, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title,
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: DawadiyaColors.text)),
                            Text('${item.actor} • ${item.timestamp}',
                                style: TextStyle(
                                    fontSize: 12, color: DawadiyaColors.muted)),
                            const SizedBox(height: 4),
                            Text(item.details,
                                style: const TextStyle(fontSize: 13)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ],
    );
  }

  // ===================================================================
  // واجهة الموظف: عمله إدخال القراءات فقط
  // ===================================================================
  static const _kStaffZoneKey = 'staff_filter_zone';
  static const _kStaffSquareKey = 'staff_filter_square';
  static const _kStaffUnreadKey = 'staff_filter_unread';

  String get _currentReadingMonth {
    final now = DateTime.now();
    return '${kArabicMonthNames[now.month - 1]} ${now.year}';
  }

  Future<void> _loadStaffFilters() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _staffZone = prefs.getString(_kStaffZoneKey);
      _staffSquare = prefs.getString(_kStaffSquareKey);
      _staffOnlyUnread = prefs.getBool(_kStaffUnreadKey) ?? false;
      _staffFiltersLoaded = true;
    });
  }

  Future<void> _saveStaffFilters() async {
    final prefs = await SharedPreferences.getInstance();
    if (_staffZone == null) {
      await prefs.remove(_kStaffZoneKey);
    } else {
      await prefs.setString(_kStaffZoneKey, _staffZone!);
    }
    if (_staffSquare == null) {
      await prefs.remove(_kStaffSquareKey);
    } else {
      await prefs.setString(_kStaffSquareKey, _staffSquare!);
    }
    await prefs.setBool(_kStaffUnreadKey, _staffOnlyUnread);
  }

  /// يحفظ قراءة الموظف. يرجع رسالة خطأ أو null عند النجاح.
  Future<String?> _saveStaffReading(
    SessionInfo session,
    MeterRecord meter,
    String month,
    double value, {
    bool addAlert = false,
  }) async {
    // نفس قاعدة السيرفر بالضبط (من النواة المشتركة)
    final double prev = meter.previousReadingForMonth(month);
    final double tariff = _store.defaultUnitPrice;
    final double cons = meter.consumptionForMonth(month, value);
    final err = meter.recordReading(
      month,
      value,
      tariff: tariff,
      collectorName: session.staffAccount?.name.trim().isNotEmpty == true
          ? session.staffAccount!.name.trim()
          : session.displayName,
      collectorPhone: session.staffAccount?.phone ?? '',
    );
    if (err != null) return err;
    _sync?.send('record_reading', {'meterId': meter.id, 'month': month, 'reading': value},
        meterId: meter.id);
    final double amount = meter.monthConsumptionCost(month);
    setState(() {
      if (addAlert) meter.setAlert(month, true, _actorLabel(session));
    });
    _addLog(
      category: 'meter_edit',
      monthKey: month,
      title: 'إدخال قراءة ($month) — ${_actorLabel(session)}',
      details:
          'العميل: ${meter.clientName} (عداد ${meter.meterNumber}) | الشهر: $month | '
          'القراءة القديمة: $prev | القراءة الجديدة: $value | '
          'الاستهلاك: ${cons.toStringAsFixed(2)} م³ | قيمة الفاتورة: ${amount.toStringAsFixed(2)}'
          '${addAlert ? ' | مع تنبيه سداد للعميل' : ''}.',
      actor: _actorLabel(session),
    );
    await _saveStore();
    return null;
  }

  Future<void> _openStaffReadingScreen(
      SessionInfo session, MeterRecord meter, String month) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => StaffReadingScreen(
          clientName: meter.clientName,
          meterNumber: meter.meterNumber,
          zoneName: meter.zoneName,
          squareName: meter.squareName,
          readingMonth: month,
          previousReading: meter.previousReadingForMonth(month),
          previousReadingMonth: meter.previousReadingMonthLabel(month),
          existingReading: meter.monthCurrentReadings[month],
          carriedConsumption: meter.meterCarryOverConsumption[month] ?? 0,
          isLocked: meter.isMonthReadingLocked(month),
          alertAlreadyOn: meter.hasAlert(month),
          showAlertOption: false, // الموظف للقراءات فقط
          onSave: (v, alert) =>
              _saveStaffReading(session, meter, month, v, addAlert: alert),
        ),
      ),
    );
    if (saved == true && mounted) {
      _showSnack('تم حفظ قراءة ${meter.clientName} (عداد ${meter.meterNumber}).');
    }
  }

  Widget _buildStaffWorkspace(SessionInfo session) {
    if (!_staffFiltersLoaded) {
      _staffFiltersLoaded = true;
      Future.microtask(_loadStaffFilters);
    }
    final staffName = session.staffAccount?.name ?? session.displayName;
    final month = _currentReadingMonth;
    final active = _store.meters.where((m) => !m.isArchived).toList();

    String norm(String v) => v.trim();
    final zones = active
        .map((m) => norm(m.zoneName))
        .where((z) => z.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (_staffZone != null && !zones.contains(_staffZone)) _staffZone = null;
    final squares = active
        .where((m) => _staffZone == null || norm(m.zoneName) == _staffZone)
        .map((m) => norm(m.squareName))
        .where((q) => q.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (_staffSquare != null && !squares.contains(_staffSquare)) {
      _staffSquare = null;
    }

    final inArea = active.where((m) {
      if (_staffZone != null && norm(m.zoneName) != _staffZone) return false;
      if (_staffSquare != null && norm(m.squareName) != _staffSquare) {
        return false;
      }
      return true;
    }).toList();
    bool isRead(MeterRecord m) => m.monthCurrentReadings.containsKey(month);
    final readCount = inArea.where(isRead).length;

    final q = _staffSearch.trim().toLowerCase();
    final visible = inArea.where((m) {
      if (_staffOnlyUnread && isRead(m)) return false;
      if (q.isEmpty) return true;
      return m.clientName.toLowerCase().contains(q) ||
          m.meterNumber.toLowerCase().contains(q) ||
          m.accountNumber.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) {
        // غير المقروء أولاً، ثم حسب رقم العداد
        final ra = isRead(a) ? 1 : 0;
        final rb = isRead(b) ? 1 : 0;
        if (ra != rb) return ra - rb;
        final na = int.tryParse(a.meterNumber);
        final nb = int.tryParse(b.meterNumber);
        if (na != null && nb != null) return na.compareTo(nb);
        return a.meterNumber.compareTo(b.meterNumber);
      });

    final areaLabel = _staffSquare != null
        ? _staffSquare!
        : (_staffZone != null ? _staffZone! : 'كل المناطق');
    final progress = inArea.isEmpty ? 0.0 : readCount / inArea.length;

    InputDecoration dd(String label) => InputDecoration(
          labelText: label,
          isDense: true,
          filled: true,
          fillColor: DawadiyaColors.tint(Colors.white),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        );

    return Container(
      color: DawadiyaColors.panel,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [kDawadiyaNavy, kDawadiyaBlue],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('قراءات شهر $month — $staffName',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        value: _staffZone,
                        isExpanded: true,
                        decoration: dd('المنطقة'),
                        items: [
                          const DropdownMenuItem<String?>(
                              value: null, child: Text('كل المناطق')),
                          ...zones.map((z) => DropdownMenuItem<String?>(
                              value: z, child: Text(z))),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _staffZone = v;
                            _staffSquare = null;
                          });
                          _saveStaffFilters();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        value: _staffSquare,
                        isExpanded: true,
                        decoration: dd('المربع'),
                        items: [
                          const DropdownMenuItem<String?>(
                              value: null, child: Text('كل المربعات')),
                          ...squares.map((sq) => DropdownMenuItem<String?>(
                              value: sq, child: Text(sq))),
                        ],
                        onChanged: (v) {
                          setState(() => _staffSquare = v);
                          _saveStaffFilters();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  decoration: dd('بحث برقم العداد أو اسم العميل').copyWith(
                    prefixIcon: const Icon(Icons.search),
                  ),
                  keyboardType: TextInputType.text,
                  onChanged: (v) => setState(() => _staffSearch = v),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$areaLabel: قُرئ $readCount من ${inArea.length}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 8,
                              backgroundColor: Colors.white24,
                              color: const Color(0xFF66BB6A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilterChip(
                      selected: _staffOnlyUnread,
                      label: const Text('لم تُقرأ فقط'),
                      onSelected: (v) {
                        setState(() => _staffOnlyUnread = v);
                        _saveStaffFilters();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: visible.isEmpty
                ? Center(
                    child: Text(
                      _staffOnlyUnread && inArea.isNotEmpty
                          ? '✅ تمت قراءة كل عدادات $areaLabel لهذا الشهر'
                          : 'لا توجد عدادات مطابقة',
                      style: const TextStyle(fontSize: 15),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 110),
                    itemCount: visible.length,
                    itemBuilder: (ctx, i) {
                      final m = visible[i];
                      final read = isRead(m);
                      final place = [m.zoneName, m.squareName]
                          .where((e) => e.trim().isNotEmpty)
                          .join(' • ');
                      return Card(
                        elevation: 1.5,
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                        child: ListTile(
                          onTap: () => _openStaffReadingScreen(session, m, month),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                          leading: CircleAvatar(
                            backgroundColor: read
                                ? DawadiyaColors.tint(const Color(0xFFE8F5E9))
                                : DawadiyaColors.tint(const Color(0xFFE3F2FD)),
                            child: Icon(
                              read ? Icons.check : Icons.speed,
                              color: read
                                  ? const Color(0xFF2E7D32)
                                  : kDawadiyaBlue,
                            ),
                          ),
                          title: Text(m.clientName,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: kDawadiyaNavy)),
                          subtitle: Text(
                              'عداد ${m.meterNumber}${place.isEmpty ? '' : ' • $place'}'),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: read
                                  ? DawadiyaColors.tint(const Color(0xFFE8F5E9))
                                  : DawadiyaColors.tint(const Color(0xFFFFF3E0)),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              read
                                  ? 'قُرئ: ${m.monthCurrentReadings[month]!.toStringAsFixed(0)}'
                                  : 'لم يُقرأ',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: read
                                    ? const Color(0xFF2E7D32)
                                    : const Color(0xFFE65100),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  /// بطاقة: كم دخل المشروع، وكم كلفت الصيانة، وكم تبقى
  Widget _financeSummaryCard(String? month) {
    final f = ProjectFinance.compute(_store.meters, _store.maintenanceExpenses,
        month: month);
    String money(int h) => '${halalasToRiyalsText(h)} ر.ي';
    final remaining = f.remainingHalalas;
    final dark = DawadiyaTheme.isDark;
    final green = dark ? const Color(0xFF81C784) : const Color(0xFF2E7D32);
    final red = dark ? const Color(0xFFEF9A9A) : const Color(0xFFB3261E);
    final blue = dark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0);
    Widget row(String label, String value, {Color? color, bool bold = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
              ),
              Text(value,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: color)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DawadiyaColors.tint(const Color(0xFFE8F5E9)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: green.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            month == null ? 'حساب المشروع (كل الشهور)' : 'حساب المشروع ($month)',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const Divider(),
          row('دخل المشروع (المحصّل)', money(f.collectedHalalas),
              color: green),
          if (month == null && f.walletHalalas > 0)
            row('رصيد محافظ العملاء (مدفوع مقدماً)', money(f.walletHalalas),
                color: green),
          row('كلفة الصيانة (${f.expenseCount})', '− ${money(f.expensesHalalas)}',
              color: red),
          const Divider(),
          row(remaining >= 0 ? 'المتبقي من الفلوس' : 'العجز (الصيانة أكثر من الدخل)',
              money(remaining.abs()),
              bold: true,
              color: remaining >= 0 ? blue : red),
          if (f.arrearsHalalas > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'متأخرات لم تُحصّل بعد: ${money(f.arrearsHalalas)}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openMaintenanceExpensesDialog() async {
    if (_session?.role != UserRoleType.admin) return;

    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final performerCtrl = TextEditingController();
    final monthsList = _collectKnownMonths();
    final nowIdx = DateTime.now().month - 1;
    String formMonth = (DateTime.now().year == 2026 && nowIdx < kMonths2026.length)
        ? kMonths2026[nowIdx]
        : monthsList.last;
    String filterMonth = 'جميع الشهور';
    String? editingId;
    List<String> formReplacedPartsImages = [];
    List<String> formMaintenanceInvoiceImages = [];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final filtered = _store.maintenanceExpenses
              .where((e) =>
                  filterMonth == 'جميع الشهور' || e.monthKey == filterMonth)
              .toList();
          double filteredTotal = 0;
          for (final e in filtered) {
            filteredTotal += e.amount;
          }
          double allTotal = 0;
          for (final e in _store.maintenanceExpenses) {
            allTotal += e.amount;
          }

          void resetForm() {
            titleCtrl.clear();
            amountCtrl.clear();
            notesCtrl.clear();
            performerCtrl.clear();
            formReplacedPartsImages = [];
            formMaintenanceInvoiceImages = [];
            editingId = null;
          }

          Future<void> saveExpense() async {
            final title = titleCtrl.text.trim();
            final amount =
                double.tryParse(amountCtrl.text.trim().replaceAll(',', '.'));
            if (title.isEmpty) {
              _showSnack('اكتب ما الذي تمت صيانته.', isError: true);
              return;
            }
            if (amount == null || amount <= 0) {
              _showSnack('أدخل مبلغاً صحيحاً أكبر من صفر.', isError: true);
              return;
            }
            if (editingId == null) {
              final exp = MaintenanceExpense(
                id: 'EXP-${DateTime.now().microsecondsSinceEpoch}',
                itemName: title,
                notes: notesCtrl.text.trim(),
                performedBy: performerCtrl.text.trim(),
                amount: amount,
                monthKey: formMonth,
                createdAt: formatFullTimestamp(DateTime.now()),
                replacedPartsImages: List<String>.from(formReplacedPartsImages),
                maintenanceInvoiceImages:
                    List<String>.from(formMaintenanceInvoiceImages),
              );
              _store.maintenanceExpenses.insert(0, exp);
              _addLog(
                category: 'general',
                monthKey: formMonth,
                title: 'إضافة مصروف صيانة (${exp.id})',
                details:
                    'تمت إضافة صيانة "${exp.itemName}" بمبلغ ${exp.amount.toStringAsFixed(2)} ر.ي لشهر ${exp.monthKey}.',
                actor: 'المسؤول',
              );
              _showSnack('تمت إضافة مصروف الصيانة.');
            } else {
              final idx =
                  _store.maintenanceExpenses.indexWhere((e) => e.id == editingId);
              if (idx >= 0) {
                final e = _store.maintenanceExpenses[idx];
                e.itemName = title;
                e.notes = notesCtrl.text.trim();
                e.performedBy = performerCtrl.text.trim();
                e.amount = amount;
                e.monthKey = formMonth;
                e.replacedPartsImages =
                    List<String>.from(formReplacedPartsImages);
                e.maintenanceInvoiceImages =
                    List<String>.from(formMaintenanceInvoiceImages);
                _addLog(
                  category: 'general',
                  monthKey: formMonth,
                  title: 'تعديل مصروف صيانة (${e.id})',
                  details:
                      'تم تعديل صيانة "${e.itemName}" إلى مبلغ ${e.amount.toStringAsFixed(2)} ر.ي لشهر ${e.monthKey}.',
                  actor: 'المسؤول',
                );
                _showSnack('تم حفظ التعديل.');
              }
            }
            resetForm();
            await _saveStore();
            setLocal(() {});
          }

          Future<void> deleteExpense(MaintenanceExpense e) async {
            final ok = await showDialog<bool>(
              context: ctx,
              builder: (c2) => AlertDialog(
                title: const Text('حذف مصروف الصيانة'),
                content: Text(
                    'هل تريد حذف "${e.itemName}" بمبلغ ${e.amount.toStringAsFixed(2)} ر.ي؟'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c2, false),
                    child: const Text('إلغاء'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c2, true),
                    child: const Text('حذف'),
                  ),
                ],
              ),
            );
            if (ok != true) return;
            _store.maintenanceExpenses.removeWhere((x) => x.id == e.id);
            if (editingId == e.id) resetForm();
            _addLog(
              category: 'general',
              monthKey: e.monthKey,
              title: 'حذف مصروف صيانة (${e.id})',
              details:
                  'تم حذف صيانة "${e.itemName}" بمبلغ ${e.amount.toStringAsFixed(2)} ر.ي.',
              actor: 'المسؤول',
            );
            await _saveStore();
            setLocal(() {});
          }

          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.build_circle_outlined, color: DawadiyaColors.text),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'مصروفات الصيانة',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _financeSummaryCard(
                        filterMonth == 'جميع الشهور' ? null : filterMonth),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: DawadiyaColors.tint(const Color(0xFFEAF2F8)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'إجمالي المصروفات (${filterMonth == 'جميع الشهور' ? 'جميع الشهور' : filterMonth}): ${filteredTotal.toStringAsFixed(2)} ر.ي',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFB3261E),
                            ),
                          ),
                          if (filterMonth != 'جميع الشهور')
                            Text(
                              'إجمالي مصروفات المشروع بالكامل: ${allTotal.toStringAsFixed(2)} ر.ي',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      editingId == null
                          ? 'إضافة صيانة جديدة:'
                          : 'تعديل الصيانة:',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                        labelText:
                            'ما الذي تمت صيانته؟ (مثال: مضخة، عداد، خط مياه)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: amountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'المبلغ (ر.ي)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: formMonth,
                      decoration: const InputDecoration(
                        labelText: 'الشهر المحاسبي',
                        border: OutlineInputBorder(),
                      ),
                      items: monthsList
                          .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setLocal(() => formMonth = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: performerCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم من نفّذ الصيانة (اختياري)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات / تفاصيل (اختياري)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'صور القطع المستبدلة / الصيانة:',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final p = await _pickImagePath(fromCamera: false);
                              if (p != null && p.isNotEmpty) {
                                setLocal(() => formReplacedPartsImages.add(p));
                              }
                            },
                            icon: const Icon(Icons.hardware_outlined, size: 17),
                            label: const Text('إضافة صورة قطعة'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final p = await _pickImagePath(fromCamera: true);
                            if (p != null && p.isNotEmpty) {
                              setLocal(() => formReplacedPartsImages.add(p));
                            }
                          },
                          icon: const Icon(Icons.photo_camera_outlined, size: 17),
                          label: const Text('تصوير'),
                        ),
                      ],
                    ),
                    _buildImageStrip(
                      label: 'صور القطع المستبدلة',
                      imagePaths: formReplacedPartsImages,
                      onRemove: (idx) =>
                          setLocal(() => formReplacedPartsImages.removeAt(idx)),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'صور فواتير الصيانة:',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final p = await _pickImagePath(fromCamera: false);
                              if (p != null && p.isNotEmpty) {
                                setLocal(
                                    () => formMaintenanceInvoiceImages.add(p));
                              }
                            },
                            icon: const Icon(Icons.receipt_long_outlined, size: 17),
                            label: const Text('إضافة صورة فاتورة'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final p = await _pickImagePath(fromCamera: true);
                            if (p != null && p.isNotEmpty) {
                              setLocal(
                                  () => formMaintenanceInvoiceImages.add(p));
                            }
                          },
                          icon: const Icon(Icons.photo_camera_outlined, size: 17),
                          label: const Text('تصوير'),
                        ),
                      ],
                    ),
                    _buildImageStrip(
                      label: 'صور فواتير الصيانة',
                      imagePaths: formMaintenanceInvoiceImages,
                      onRemove: (idx) => setLocal(
                          () => formMaintenanceInvoiceImages.removeAt(idx)),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: saveExpense,
                            icon: Icon(
                                editingId == null ? Icons.add : Icons.save),
                            label: Text(editingId == null
                                ? 'إضافة المصروف'
                                : 'حفظ التعديل'),
                          ),
                        ),
                        if (editingId != null) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => setLocal(resetForm),
                            child: const Text('إلغاء'),
                          ),
                        ],
                      ],
                    ),
                    const Divider(height: 24),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: filterMonth,
                      decoration: const InputDecoration(
                        labelText: 'عرض مصروفات شهر',
                        border: OutlineInputBorder(),
                      ),
                      items: ['جميع الشهور', ...monthsList]
                          .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setLocal(() => filterMonth = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    if (filtered.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('لا توجد مصروفات صيانة مسجلة.'),
                      )
                    else
                      ...filtered.map(
                        (e) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        e.itemName,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    Text(
                                      '${e.amount.toStringAsFixed(2)} ر.ي',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFB3261E),
                                      ),
                                    ),
                                  ],
                                ),
                                Text('الشهر: ${e.monthKey}',
                                    style: const TextStyle(fontSize: 12.5)),
                                if (e.performedBy.isNotEmpty)
                                  Text('المنفّذ: ${e.performedBy}',
                                      style: const TextStyle(fontSize: 12.5)),
                                if (e.notes.isNotEmpty)
                                  Text(e.notes,
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          color: DawadiyaColors.text)),
                                if (e.replacedPartsImages.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  const Text(
                                    'صور القطع المستبدلة:',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: List.generate(
                                        e.replacedPartsImages.length, (pIdx) {
                                      final pPath = e.replacedPartsImages[pIdx];
                                      return ActionChip(
                                        avatar: const Icon(Icons.image, size: 15),
                                        label: Text('قطعة ${pIdx + 1}',
                                            style: const TextStyle(fontSize: 11.5)),
                                        onPressed: () => _openFullImagePreview(
                                            'صورة قطعة مستبدلة (${pIdx + 1}) — ${e.itemName}',
                                            pPath),
                                      );
                                    }),
                                  ),
                                ],
                                if (e.maintenanceInvoiceImages.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  const Text(
                                    'صور فواتير الصيانة:',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: List.generate(
                                        e.maintenanceInvoiceImages.length,
                                        (iIdx) {
                                      final iPath =
                                          e.maintenanceInvoiceImages[iIdx];
                                      return ActionChip(
                                        avatar: const Icon(Icons.receipt_long,
                                            size: 15),
                                        label: Text('فاتورة ${iIdx + 1}',
                                            style: const TextStyle(fontSize: 11.5)),
                                        onPressed: () => _openFullImagePreview(
                                            'صورة فاتورة صيانة (${iIdx + 1}) — ${e.itemName}',
                                            iPath),
                                      );
                                    }),
                                  ),
                                ],
                                const SizedBox(height: 4),
                                Text(e.createdAt,
                                    style: TextStyle(
                                        fontSize: 11.5, color: DawadiyaColors.muted)),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    IconButton(
                                      tooltip: 'تعديل',
                                      icon: const Icon(Icons.edit, size: 20),
                                      onPressed: () {
                                        setLocal(() {
                                          editingId = e.id;
                                          titleCtrl.text = e.itemName;
                                          amountCtrl.text = e.amount.toString();
                                          notesCtrl.text = e.notes;
                                          performerCtrl.text = e.performedBy;
                                          formReplacedPartsImages =
                                              List<String>.from(
                                                  e.replacedPartsImages);
                                          formMaintenanceInvoiceImages =
                                              List<String>.from(
                                                  e.maintenanceInvoiceImages);
                                          formMonth =
                                              monthsList.contains(e.monthKey)
                                                  ? e.monthKey
                                                  : formMonth;
                                        });
                                      },
                                    ),
                                    IconButton(
                                      tooltip: 'حذف',
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 20,
                                        color: Color(0xFFB3261E),
                                      ),
                                      onPressed: () => deleteExpense(e),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openAdminControlCenterDialog({String? onlySection}) async {
    if (_session?.role != UserRoleType.admin) return;
    final verified = await _verifyAdminIdentityDialog(
      reason: 'الدخول إلى الخصوصية والأمان',
    );
    if (!verified || !mounted) return;

    String activeSection = onlySection ?? _adminActiveModule;
    final dispNameCtrl = TextEditingController(text: _store.adminDisplayName);
    final adminUserCtrl = TextEditingController(text: _store.adminUsername);
    final adminEmailCtrl = TextEditingController(text: _store.adminEmail);
    final adminPassCtrl = TextEditingController();
    final pinCtrl = TextEditingController(); // الرمز مشفّر ولا يُعرض
    bool twoFaEnabled = _store.adminTwoFactorEnabled;

    final staffNameCtrl = TextEditingController();
    final staffEmpNoCtrl = TextEditingController();
    final staffUserCtrl = TextEditingController();
    final staffPassCtrl = TextEditingController();
    final staffPhoneCtrl = TextEditingController();
    bool canManageMeters = false;
    bool canRecordPayments = true;
    bool canViewArchive = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.shield, color: DawadiyaColors.text),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  onlySection == 'backup'
                      ? 'النسخة الاحتياطية'
                      : onlySection == 'security'
                          ? 'التحقق بخطوتين والجلسات والسجل الأمني'
                          : 'مركز تحكم المسؤول',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 780,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (onlySection == null)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('حساب المسؤول'),
                        selected: activeSection == 'profile',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'profile';
                          _adminActiveModule = 'profile';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('الأمان والجلسات (2FA)'),
                        selected: activeSection == 'security',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'security';
                          _adminActiveModule = 'security';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('الموظفون والصلاحيات'),
                        selected: activeSection == 'staff',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'staff';
                          _adminActiveModule = 'staff';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('النسخ الاحتياطي'),
                        selected: activeSection == 'backup',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'backup';
                          _adminActiveModule = 'backup';
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (activeSection == 'profile' ||
                      activeSection == 'dashboard') ...[
                    TextField(
                      controller: dispNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'الاسم الظاهر للمسؤول',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: adminUserCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم مستخدم المسؤول',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: adminEmailCtrl,
                      decoration: const InputDecoration(
                        labelText: 'البريد الإلكتروني للمسؤول',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: adminPassCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'كلمة مرور جديدة للمسؤول (اختياري)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () async {
                        final u = adminUserCtrl.text.trim();
                        if (!isValidAdminUsername(u)) {
                          _showSnack('اسم مستخدم المسؤول غير صالح.',
                              isError: true);
                          return;
                        }
                        _store.adminDisplayName =
                            dispNameCtrl.text.trim().isEmpty
                                ? 'المسؤول العام'
                                : dispNameCtrl.text.trim();
                        _store.adminUsername = u;
                        _store.adminEmail = adminEmailCtrl.text.trim();
                        final np = adminPassCtrl.text.trim();
                        if (np.isNotEmpty) {
                          if (!isStrongPassword(np)) {
                            _showSnack(
                              'كلمة المرور يجب أن تكون 8 أحرف على الأقل وتحتوي على حرف ورقم.',
                              isError: true,
                            );
                            return;
                          }
                          _store.adminPassword =
                              PasswordSecurityUtil.hashPassword(np);
                          adminPassCtrl.clear();
                        }
                        _addSecurityEvent(
                          eventType: 'تحديث بيانات المسؤول',
                          description:
                              'تم تحديث بيانات حساب المسؤول وحفظها.',
                        );
                        await _saveStore();
                        setLocal(() {});
                        _showSnack('تم حفظ بيانات حساب المسؤول بنجاح.');
                      },
                      icon: const Icon(Icons.save),
                      label: const Text('حفظ بيانات المسؤول'),
                    ),
                  ] else if (activeSection == 'security') ...[
                    SwitchListTile(
                      value: twoFaEnabled,
                      onChanged: (v) => setLocal(() => twoFaEnabled = v),
                      title: const Text(
                          'تفعيل التحقق بخطوتين (2FA) لحساب المسؤول'),
                    ),
                    TextField(
                      controller: pinCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'رمز التحقق بخطوتين (PIN)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () async {
                              final pin = pinCtrl.text.trim();
                              if (twoFaEnabled &&
                                  pin.isEmpty &&
                                  _store.adminTwoFactorPin.isEmpty) {
                                _showSnack('اكتب رمز التحقق (PIN) قبل التفعيل.',
                                    isError: true);
                                return;
                              }
                              if (pin.isNotEmpty && pin.length < 4) {
                                _showSnack('رمز التحقق 4 أرقام على الأقل.', isError: true);
                                return;
                              }
                              _store.adminTwoFactorEnabled = twoFaEnabled;
                              if (pinCtrl.text.trim().isNotEmpty) {
                                _store.adminTwoFactorPin =
                                    PasswordSecurityUtil.hashPassword(pinCtrl.text.trim());
                              }
                              _addSecurityEvent(
                                eventType: 'إعدادات التحقق بخطوتين',
                                description:
                                    'تم تحديث حالة 2FA إلى: ${twoFaEnabled ? 'مفعّل' : 'معطّل'}.',
                              );
                              await _saveStore();
                              _showSnack('تم حفظ إعدادات الأمان (2FA).');
                            },
                            child: const Text('حفظ إعدادات 2FA'),
                          ),
                        ),
                        if (_store.securityLock.isLocked ||
                            _store.accountLocks.values.any((l) => l.isLocked)) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () async {
                              _store.securityLock.failedAttempts = 0;
                              _store.securityLock.lockedUntil = null;
                              _store.accountLocks.clear();
                              _addSecurityEvent(
                                eventType: 'فك الحظر المؤقت',
                                description:
                                    'قام المسؤول بفك الحظر المؤقت عن تسجيل الدخول.',
                              );
                              await _saveStore();
                              setLocal(() {});
                              _showSnack('تم فك الحظر المؤقت بنجاح.');
                            },
                            child: const Text('فك الحظر الآن'),
                          ),
                        ],
                      ],
                    ),
                    const Divider(height: 18),
                    const Text('الجلسات المسجلة:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    ..._store.adminSessions
                        .where((r) =>
                            (_session?.isOwner ?? false) ||
                            (r.account.isNotEmpty && r.account != _store.adminUsername))
                        .take(8)
                        .map(
                          (s) => ListTile(
                            dense: true,
                            title: Text(
                                '${s.deviceLabel} (${s.isActive ? 'نشطة' : 'منتهية'})'),
                            subtitle: Text(
                                'دخول: ${s.loginTime} • آخر نشاط: ${s.lastActivity}'),
                            trailing: s.isActive
                                ? TextButton(
                                    onPressed: () async {
                                      s.isActive = false;
                                      await _saveStore();
                                      setLocal(() {});
                                    },
                                    child: const Text('إنهاء'),
                                  )
                                : null,
                          ),
                        ),
                    const Divider(height: 14),
                    const Text('سجل الأحداث الأمنية:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    ..._store.securityEvents
                        .where((ev) =>
                            (_session?.isOwner ?? false) ||
                            !_isOwnerTrace('', '${ev.eventType} ${ev.description}'))
                        .take(10)
                        .map(
                          (ev) => Text(
                            '• [${ev.eventType}] ${ev.description} (${ev.timestamp})',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                  ] else if (activeSection == 'staff') ...[
                    TextField(
                      controller: staffNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم الموظف',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: staffPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'رقم جوال الموظف (يظهر في الفواتير التي يقرأها)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: staffEmpNoCtrl,
                            decoration: const InputDecoration(
                              labelText: 'رقم الموظف',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: staffUserCtrl,
                            decoration: const InputDecoration(
                              labelText: 'اسم المستخدم',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: staffPassCtrl,
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    CheckboxListTile(
                      value: canRecordPayments,
                      onChanged: (v) =>
                          setLocal(() => canRecordPayments = v ?? true),
                      title: const Text('صلاحية تسجيل القراءات والسداد'),
                    ),
                    CheckboxListTile(
                      value: canManageMeters,
                      onChanged: (v) =>
                          setLocal(() => canManageMeters = v ?? false),
                      title: const Text('صلاحية إدارة العدادات'),
                    ),
                    CheckboxListTile(
                      value: canViewArchive,
                      onChanged: (v) =>
                          setLocal(() => canViewArchive = v ?? true),
                      title: const Text('صلاحية عرض الأرشيف'),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        final name = staffNameCtrl.text.trim();
                        final empNo = staffEmpNoCtrl.text.trim();
                        final u = staffUserCtrl.text.trim();
                        final p = staffPassCtrl.text.trim();
                        if (name.isEmpty ||
                            empNo.isEmpty ||
                            !isValidMultilingualUsername(u) ||
                            p.isEmpty) {
                          _showSnack(
                            'أدخل اسم الموظف، رقم الموظف، اسم مستخدم صالح، وكلمة المرور.',
                            isError: true,
                          );
                          return;
                        }
                        _store.staffAccounts.add(
                          StaffAccount(
                            name: name,
                            employeeNumber: empNo,
                            username: u,
                            password: PasswordSecurityUtil.hashPassword(p),
                            phone: staffPhoneCtrl.text.trim(),
                            canManageMeters: canManageMeters,
                            canRecordPayments: canRecordPayments,
                            canViewArchive: canViewArchive,
                          ),
                        );
                        staffNameCtrl.clear();
                        staffEmpNoCtrl.clear();
                        staffUserCtrl.clear();
                        staffPassCtrl.clear();
                        staffPhoneCtrl.clear();
                        _addSecurityEvent(
                          eventType: 'إضافة موظف',
                          description:
                              'تمت إضافة الموظف $name ($u) بواسطة المسؤول.',
                        );
                        await _saveStore();
                        setLocal(() {});
                        _showSnack('تمت إضافة الموظف وتعيين صلاحياته.');
                      },
                      icon: const Icon(Icons.person_add),
                      label: const Text('إضافة موظف'),
                    ),
                    const Divider(height: 16),
                    ..._store.staffAccounts.map(
                      (st) => Card(
                        child: ListTile(
                          title: Text(
                              '${st.name} (${st.username}) — ${st.isActive ? 'نشط' : 'موقوف'}'),
                          subtitle: Text(
                            'الرقم: ${st.employeeNumber} • قراءات/سداد: ${st.canRecordPayments ? 'نعم' : 'لا'} • عدادات: ${st.canManageMeters ? 'نعم' : 'لا'} • أرشيف: ${st.canViewArchive ? 'نعم' : 'لا'}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Switch(
                                value: st.isActive,
                                onChanged: (v) async {
                                  st.isActive = v;
                                  await _saveStore();
                                  setLocal(() {});
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.key),
                                onPressed: () async {
                                  final np = await _promptNewPassword(st.name);
                                  if (np != null && np.isNotEmpty) {
                                    st.password =
                                        PasswordSecurityUtil.hashPassword(np);
                                    await _saveStore();
                                    _showSnack('تم تحديث كلمة مرور الموظف.');
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ] else if (activeSection == 'backup') ...[
                    const Text(
                      'تصدير نسخة احتياطية مشفرة/منسّقة من بيانات النظام أو استعادتها:',
                      style: TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () async {
                        final protect = await _askBackupPassword(
                            'كلمة حماية النسخة',
                            'اختر كلمة تحمي النسخة من التعديل. ستُطلب عند الاستعادة.');
                        if (protect == null) return;
                        _store.lastBackupAt = DateTime.now();
                        await _saveStore(persistOnly: true);
                        final jsonStr = SignedBackup.create(
                            jsonEncode(_store.toJson()), protect);
                        final restoreCtrl = TextEditingController(text: jsonStr);
                        _addSecurityEvent(
                          eventType: 'تصدير نسخة احتياطية',
                          description:
                              'تم إنشاء نسخة احتياطية كاملة لبيانات النظام (${_store.meters.length} عداد).',
                        );
                        await _saveStore();
                        if (!ctx.mounted) return;
                        await showDialog(
                          context: ctx,
                          builder: (bCtx) => AlertDialog(
                            title: const Text('النسخة الاحتياطية (JSON)'),
                            content: SizedBox(
                              width: 650,
                              child: TextField(
                                controller: restoreCtrl,
                                maxLines: 14,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(bCtx),
                                child: const Text('إغلاق'),
                              ),
                              FilledButton(
                                onPressed: () async {
                                  try {
                                    final decoded = jsonDecode(restoreCtrl.text)
                                        as Map<String, dynamic>;
                                    Map<String, dynamic> parsed;
                                    if (SignedBackup.isSigned(decoded)) {
                                      final pw = await _askBackupPassword(
                                          'كلمة حماية النسخة',
                                          'أدخل الكلمة التي اخترتها عند إنشاء النسخة.');
                                      if (pw == null) return;
                                      final data = SignedBackup.open(decoded, pw);
                                      if (data == null) {
                                        _showSnack(
                                            'النسخة معدّلة أو كلمة الحماية خاطئة — رُفضت الاستعادة.',
                                            isError: true);
                                        return;
                                      }
                                      parsed = jsonDecode(data) as Map<String, dynamic>;
                                    } else {
                                      // نسخة قديمة بلا توقيع: لا يمكن التأكد من سلامتها
                                      if (!mounted) return;
                                      final ok = await showDialog<bool>(
                                        context: context,
                                        builder: (c) => AlertDialog(
                                          title: const Text('نسخة غير موقّعة'),
                                          content: const Text(
                                              'هذه نسخة قديمة بدون توقيع، ولا يمكن التأكد أنها لم تُعدَّل. هل تريد الاستعادة على مسؤوليتك؟'),
                                          actions: [
                                            TextButton(
                                                onPressed: () => Navigator.pop(c, false),
                                                child: const Text('إلغاء')),
                                            FilledButton(
                                                onPressed: () => Navigator.pop(c, true),
                                                child: const Text('استعادة')),
                                          ],
                                        ),
                                      );
                                      if (ok != true) return;
                                      parsed = decoded;
                                    }
                                    _store = DawadiyaStore.fromJson(parsed);
                                    _store.ensureOwnerAndDefaultAdmin();
                                    _addSecurityEvent(
                                      eventType: 'استعادة نسخة احتياطية',
                                      description:
                                          'تمت استعادة نسخة احتياطية لبيانات النظام.',
                                    );
                                    await _saveStore();
                                    if (bCtx.mounted) Navigator.pop(bCtx);
                                    setLocal(() {});
                                    _showSnack(
                                        'تمت استعادة النسخة الاحتياطية بنجاح.');
                                  } catch (_) {
                                    _showSnack(
                                        'صيغة JSON غير صحيحة للاستعادة.',
                                        isError: true);
                                  }
                                },
                                child: const Text('استعادة من النص'),
                              ),
                            ],
                          ),
                        );
                      },
                      icon: const Icon(Icons.backup),
                      label: const Text('إنشاء / استعادة نسخة احتياطية'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }
}
