// شاشة تسجيل القراءة للموظف — مشروع مياه الداودية
// تُفتح عند الضغط على العداد أو اسم العميل من قائمة الموظف.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const Color kDawadiyaNavy = Color(0xFF0A2540);
const Color kDawadiyaBlue = Color(0xFF1565C0);
const Color kDawadiyaSky = Color(0xFF42A5F5);

class StaffReadingScreen extends StatefulWidget {
  final String clientName;
  final String meterNumber;
  final String zoneName;
  final String squareName;
  final String readingMonth;
  final double previousReading;
  final String? previousReadingMonth;
  final double? existingReading; // قراءة مسجلة مسبقاً لهذا الشهر (إن وجدت)
  final double carriedConsumption; // استهلاك عداد قديم مرحّل (استبدال)
  final bool isLocked; // شهر عليه دفعات — لا يمكن تعديل قراءته
  final String unitLabel;
  final bool alertAlreadyOn; // تنبيه السداد مفعّل مسبقاً لهذا الشهر
  final bool showAlertOption; // إظهار خيار التنبيه (مخفي للموظف)

  /// يحفظ القراءة (ومع تنبيه السداد إن اختير) ويرجع رسالة خطأ أو null.
  final Future<String?> Function(double newReading, bool addAlert) onSave;

  const StaffReadingScreen({
    super.key,
    required this.clientName,
    required this.meterNumber,
    required this.zoneName,
    required this.squareName,
    required this.readingMonth,
    required this.previousReading,
    required this.onSave,
    this.previousReadingMonth,
    this.existingReading,
    this.carriedConsumption = 0,
    this.isLocked = false,
    this.unitLabel = 'متر مكعب',
    this.alertAlreadyOn = false,
    this.showAlertOption = true,
  });

  @override
  State<StaffReadingScreen> createState() => _StaffReadingScreenState();
}

class _StaffReadingScreenState extends State<StaffReadingScreen> {
  late final TextEditingController _ctrl;
  bool _saving = false;
  bool _addAlert = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.existingReading == null ? '' : _fmt(widget.existingReading!),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  double? get _entered =>
      double.tryParse(_ctrl.text.trim().replaceAll(',', '.'));

  String? get _validation {
    final v = _entered;
    if (_ctrl.text.trim().isEmpty) return null;
    if (v == null || v < 0) return 'أدخل رقماً صحيحاً';
    if (v != 0 && v < widget.previousReading) {
      return 'القراءة الجديدة أقل من القديمة (${_fmt(widget.previousReading)})';
    }
    return null;
  }

  double get _consumption {
    final v = _entered;
    if (v == null || _validation != null) return 0;
    final diff = v == 0 ? 0.0 : v - widget.previousReading;
    return (diff > 0 ? diff : 0) + widget.carriedConsumption;
  }

  Future<void> _save() async {
    final v = _entered;
    if (v == null || _validation != null) {
      setState(() => _error = _validation ?? 'أدخل القراءة الجديدة');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final err = await widget.onSave(v, _addAlert);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _saving = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final valid = _entered != null && _validation == null;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFEFF6FF),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [kDawadiyaNavy, kDawadiyaBlue, Color(0xFFDCEBFB)],
              stops: [0.0, 0.28, 0.55],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                _header(context),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      _customerCard(),
                      const SizedBox(height: 14),
                      if (widget.isLocked) _lockedBanner(),
                      _readingsRow(),
                      if (widget.carriedConsumption > 0) ...[
                        const SizedBox(height: 10),
                        _infoBanner(
                          Icons.swap_horiz,
                          'تم استبدال العداد: يُضاف ${_fmt(widget.carriedConsumption)} '
                          '${widget.unitLabel} من العداد القديم لهذا الشهر.',
                        ),
                      ],
                      const SizedBox(height: 14),
                      _consumptionCard(),
                      const SizedBox(height: 10),
                      if (widget.showAlertOption)
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.92),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: widget.alertAlreadyOn
                            ? const ListTile(
                                leading: Icon(Icons.notification_important,
                                    color: Color(0xFFC62828)),
                                title: Text('تنبيه السداد مفعّل لهذا الشهر'),
                              )
                            : CheckboxListTile(
                                value: _addAlert,
                                onChanged: (widget.isLocked || _saving)
                                    ? null
                                    : (v) =>
                                        setState(() => _addAlert = v ?? false),
                                secondary: const Icon(
                                    Icons.notification_important_outlined,
                                    color: Color(0xFFC62828)),
                                title: const Text('إضافة تنبيه سداد للعميل',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: kDawadiyaNavy)),
                                subtitle: const Text(
                                    'تظهر عبارة المطالبة في فاتورة هذا الشهر ويصل العميل إشعار'),
                              ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        _infoBanner(Icons.error_outline, _error!, error: true),
                      ],
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 56,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: kDawadiyaBlue,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(28)),
                          ),
                          onPressed:
                              (widget.isLocked || _saving || !valid) ? null : _save,
                          icon: _saving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.save_outlined),
                          label: const Text('حفظ القراءة',
                              style: TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kDawadiyaNavy,
                            side: const BorderSide(color: kDawadiyaBlue),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24)),
                          ),
                          onPressed: (widget.isLocked || _saving)
                              ? null
                              : () => setState(() {
                                    _ctrl.clear();
                                    _error = null;
                                  }),
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة تعبئة الحقل'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 16, 14),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_forward_ios, color: Colors.white),
            tooltip: 'رجوع',
          ),
          const SizedBox(width: 4),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('تسجيل قراءة العداد',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold)),
                SizedBox(height: 2),
                Text('مشروع مياه الداودية',
                    style: TextStyle(color: Color(0xFFBBDEFB), fontSize: 13.5)),
              ],
            ),
          ),
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white54),
            ),
            child: const Icon(Icons.water_drop, color: Colors.white, size: 28),
          ),
        ],
      ),
    );
  }

  BoxDecoration _glass({Color? color}) => BoxDecoration(
        color: color ?? Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: kDawadiyaNavy.withOpacity(0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      );

  Widget _customerCard() {
    final place = [widget.zoneName, widget.squareName]
        .where((e) => e.trim().isNotEmpty)
        .join(' • ');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _glass(),
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: const Color(0xFFE3F2FD),
            child: Text(
              widget.clientName.trim().isEmpty
                  ? '؟'
                  : widget.clientName.trim().characters.first,
              style: const TextStyle(
                  fontSize: 26,
                  color: kDawadiyaNavy,
                  fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.clientName,
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: kDawadiyaNavy)),
                const SizedBox(height: 4),
                Text('رقم العداد: ${widget.meterNumber}',
                    style: const TextStyle(fontSize: 16, color: Colors.black87)),
                if (place.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(place,
                      style:
                          const TextStyle(fontSize: 13.5, color: Colors.black54)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _readingsRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _newReadingCard()),
        const SizedBox(width: 10),
        Expanded(child: _oldReadingCard()),
      ],
    );
  }

  Widget _cardTitle(IconData icon, String title) => Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(
                color: Color(0xFFE3F2FD), shape: BoxShape.circle),
            child: Icon(icon, size: 18, color: kDawadiyaBlue),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(title,
                style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15.5,
                    color: kDawadiyaNavy)),
          ),
        ],
      );

  Widget _monthChip(String label, String value) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F7FE),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(label,
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 2),
            Text(value,
                style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: kDawadiyaNavy)),
          ],
        ),
      );

  Widget _oldReadingCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _glass(),
      child: Column(
        children: [
          _cardTitle(Icons.lock_outline, 'القراءة القديمة'),
          const SizedBox(height: 14),
          FittedBox(
            child: Text(_fmt(widget.previousReading),
                style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                    color: kDawadiyaNavy)),
          ),
          Text(widget.unitLabel,
              style: const TextStyle(fontSize: 13, color: Colors.black54)),
          const SizedBox(height: 6),
          _monthChip('شهر القراءة السابقة',
              widget.previousReadingMonth ?? 'بداية التشغيل'),
        ],
      ),
    );
  }

  Widget _newReadingCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _glass(),
      child: Column(
        children: [
          _cardTitle(Icons.edit_outlined, 'القراءة الجديدة'),
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl,
            enabled: !widget.isLocked && !_saving,
            autofocus: !widget.isLocked,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            style: const TextStyle(
                fontSize: 26, fontWeight: FontWeight.bold, color: kDawadiyaNavy),
            decoration: InputDecoration(
              hintText: 'أدخل القراءة',
              hintStyle: const TextStyle(fontSize: 15),
              errorText: _validation,
              errorMaxLines: 2,
              filled: true,
              fillColor: const Color(0xFFF7FBFF),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 4),
          Text(widget.unitLabel,
              style: const TextStyle(fontSize: 13, color: Colors.black54)),
          const SizedBox(height: 6),
          _monthChip('شهر القراءة الحالية', widget.readingMonth),
        ],
      ),
    );
  }

  Widget _consumptionCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: _glass(),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [kDawadiyaSky, kDawadiyaBlue]),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.water_drop, color: Colors.white, size: 30),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  const Text('الاستهلاك  ',
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: kDawadiyaNavy)),
                  Text(_fmt(_consumption),
                      style: const TextStyle(
                          fontSize: 36,
                          fontWeight: FontWeight.w900,
                          color: kDawadiyaNavy)),
                  const SizedBox(width: 6),
                  Text(widget.unitLabel,
                      style:
                          const TextStyle(fontSize: 13, color: Colors.black54)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lockedBanner() => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _infoBanner(
          Icons.lock,
          'قراءة شهر ${widget.readingMonth} مقفلة لأن عليه دفعات مسجلة.',
          error: true,
        ),
      );

  Widget _infoBanner(IconData icon, String text, {bool error = false}) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: error ? const Color(0xFFFFEBEE) : const Color(0xFFE3F2FD),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: error ? const Color(0xFFC62828) : kDawadiyaBlue),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    color: error ? const Color(0xFFC62828) : kDawadiyaNavy,
                    fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
