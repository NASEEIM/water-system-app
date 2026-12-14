part of '../main.dart';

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
    // الأرقام تتصغّر لو ضاقت الخانة؛ النصوص (الاسم، المربع...) تنزل سطر
    // بنفس حجمها بدل ما تتصغّر وتصير ما تنقرأ.
    bool wrap = false,
  }) {
    final style = TextStyle(
      fontSize: fontSize,
      height: 1.15,
      fontWeight: weight ?? (isHeader ? FontWeight.bold : FontWeight.w700),
      color: textColor ?? (isHeader ? const Color(0xFF0F2D52) : Colors.black),
    );
    return Container(
      alignment: align,
      padding: padding,
      color: bgColor ?? (isHeader ? const Color(0xFFDCE8F5) : Colors.white),
      child: LayoutBuilder(builder: (context, c) {
        // الكلمة ما تنقسم أبداً: النص ينزل سطر بين الكلمات (سطرين بالكثير)،
        // ولو ما وسع يتصغّر كله شوي بدل ما تتقطع الكلمة.
        double w(String t) {
          final tp = TextPainter(
            text: TextSpan(text: t, style: style),
            textDirection: TextDirection.rtl,
            maxLines: 1,
          )..layout();
          return tp.width + 1;
        }
        final words = text.split(RegExp(r'\s+')).where((e) => e.isNotEmpty);
        var longest = 0.0;
        for (final x in words) {
          final ww = w(x);
          if (ww > longest) longest = ww;
        }
        final full = w(text);
        final avail = c.maxWidth.isFinite && c.maxWidth > 0 ? c.maxWidth : full;
        var box = avail;
        if (longest > box) box = longest;
        if (full / 2 > box) box = full / 2 + longest / 2;
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: box,
            child: Text(text, textAlign: TextAlign.center, softWrap: true, style: style),
          ),
        );
      }),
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
    // كشف حساب متراكم مثل الفاتورة الورقية: الأرقام كما صدرت الفاتورة
    // المتأخرات = ما عليه قبل هذا الشهر، المدفوعات السابقة = ما دفعه من
    // الفاتورة اللي قبلها، المدفوعات + = ما دفعه بعد صدور هذه الفاتورة.
    final fig = meter.invoiceFigures(monthLabel);
    final int arrearsHalalas = riyalsToHalalas(fig['arrears']!);
    final int grandTotalHalalas = riyalsToHalalas(fig['total']!);
    final int balanceDueHalalas = riyalsToHalalas(fig['due']!);
    final int paidValHalalas = riyalsToHalalas(fig['paidAfter']!);
    final double paidSince = fig['paidSince']!;
    final bool settled = balanceDueHalalas <= 0;
    final bool partly = !settled && paidValHalalas > 0;
    final bool warn = meter.invoiceWarning(monthLabel) && !settled;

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

    // حد أدنى واضح للقراءة على الجوال
    final fHeader = singlePageCompact ? 8.2 : 9.2;
    final fBody = singlePageCompact ? 9.0 : 10.5;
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
              if (warn)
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
                      fontSize: fBody + 0.5,
                      weight: FontWeight.w800,
                      wrap: true,
                      padding: cellPad),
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
                      fontSize: fBody, wrap: true, padding: cellPad),
                  _cell('المربع',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(
                    meter.squareName.trim().isNotEmpty
                        ? meter.squareName
                        : (meter.zoneName.isEmpty ? '-' : meter.zoneName),
                    fontSize: fBody,
                    wrap: true,
                    padding: cellPad,
                  ),
                  _cell('رقم التلفون',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.phone.isEmpty ? '0' : meter.phone,
                      fontSize: fBody, padding: cellPad),
                  _cell('الحالة',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(
                    settled ? 'مسدد' : (partly ? 'مسدد جزئياً' : 'غير مسدد'),
                    fontSize: fBody,
                    padding: cellPad,
                    textColor: settled
                        ? const Color(0xFF1B5E20)
                        : (partly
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
                  _cell('المدفوعات السابقة',
                      isHeader: true, fontSize: fHeader, wrap: true, padding: cellPad),
                  _cell(paidSince.toStringAsFixed(2),
                      fontSize: fBody, padding: cellPad),
                  _cell('المحصل',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(meter.collectorNameFor(monthLabel).isEmpty ? '-' : meter.collectorNameFor(monthLabel),
                      fontSize: fBody,
                      wrap: true,
                      padding: cellPad),
                  _cell('رقم التلفون',
                      isHeader: true, fontSize: fHeader, padding: cellPad),
                  _cell(
                      meter.collectorPhoneFor(monthLabel).isEmpty ? '-' : meter.collectorPhoneFor(monthLabel),
                      fontSize: fBody,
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
                if (meter.hasAlert(monthLabel) || warn)
                Text(
                  'ملاحظات: ${meter.hasAlert(monthLabel) && meter.invoiceNote.trim().isNotEmpty ? meter.invoiceNote.trim() : (debtAlertText.trim().isNotEmpty ? debtAlertText.trim() : 'نرجوا منكم التكرم بسداد ما عليكم من مديونية مالم سيتم الفصل من قبل ادارة المشروع')}',
                  style: TextStyle(
                    fontSize: singlePageCompact ? 7.4 : 8.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFC62828),
                  ),
                ),
                // عميل ما دخل التطبيق للحين: نعلمه كيف يدخل
                if (!meter.passwordChanged)
                  Text(
                    'تطبيق المشروع: ادخل برقم العداد واسمك وكلمة المرور المؤقتة '
                    '(${kDefaultClientTempPassword} إذا ما أعطتك الإدارة غيرها)، وغيّرها أول دخول.',
                    style: TextStyle(
                      fontSize: singlePageCompact ? 7.2 : 8.2,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1565C0),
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
