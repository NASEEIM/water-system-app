// شاشة تسجيل القراءة للموظف — مشروع مياه الداودية
// تُفتح عند الضغط على العداد أو اسم العميل من قائمة الموظف.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

part 'staff_reading_painters.dart';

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

  /// استلام مبلغ من العميل (نقداً): يرجع رسالة خطأ أو null. null = الخانة مخفية.
  final Future<String?> Function(double amount)? onCollect;

  /// كم استلم المحصّل من هذا العميل اليوم (null = ما نعرف، بدون نت)
  final Future<double?> Function()? loadCollectedToday;

  /// متوسط استهلاك العميل في الشهور اللي قبل (للتنبيه لو القراءة غير طبيعية)
  final double? typicalConsumption;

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
    this.onCollect,
    this.loadCollectedToday,
    this.typicalConsumption,
  });

  @override
  State<StaffReadingScreen> createState() => _StaffReadingScreenState();
}

class _StaffReadingScreenState extends State<StaffReadingScreen> {
  late final TextEditingController _ctrl;
  final TextEditingController _cashCtrl = TextEditingController();
  double? _collectedToday;
  bool _saving = false;
  bool _addAlert = false;
  String? _error;
  // رسمة العداد: تعرض القراءة زي ما هي وتدور مع الكتابة
  String _meterShown = '';
  String _meterPrev = '';
  bool _savedOk = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.existingReading == null ? '' : _fmt(widget.existingReading!),
    );
    _refreshCollected();
  }

  Future<void> _refreshCollected() async {
    final f = widget.loadCollectedToday;
    if (f == null) return;
    final v = await f();
    if (mounted) setState(() => _collectedToday = v);
  }

  /// المبلغ المكتوب في خانة الاستلام (فاضي = 0). null = مكتوب غلط
  double? get _cash {
    const ar = '٠١٢٣٤٥٦٧٨٩';
    final b = StringBuffer();
    for (final ch in _cashCtrl.text.trim().split('')) {
      final i = ar.indexOf(ch);
      b.write(i >= 0 ? '$i' : ch);
    }
    final t = b.toString().replaceAll('٫', '.').replaceAll(',', '').replaceAll(' ', '');
    if (t.isEmpty) return 0;
    final v = double.tryParse(t);
    if (v == null || v < 0 || v > 2000000) return null;
    return v;
  }

  Future<bool> _confirmCash(double amount, {double? reading}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.payments_outlined, size: 36, color: Color(0xFF2E7D32)),
          title: const Text('تأكيد'),
          content: Text(
            '${reading == null ? '' : 'قراءة ${_fmt(reading)} ${widget.unitLabel}\n'}'
            'استلام ${amount.toStringAsFixed(2)} ر.ي نقداً من ${widget.clientName}\n\n'
            'المبلغ ينقص من دين العميل فوراً، ويبقى عندك لين تسلّمه للإدارة. '
            'بعد الحفظ ما يتعدل إلا من الإدارة.',
            style: const TextStyle(height: 1.5),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E7D32)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تأكيد'),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  /// القراءة مقفلة: يحفظ المبلغ بس ويبقى في الشاشة
  Future<void> _saveCashOnly() async {
    final amount = _cash;
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب المبلغ اللي استلمته صح.');
      return;
    }
    if (!await _confirmCash(amount)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final err = await widget.onCollect!(amount);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = err;
      if (err == null) {
        _cashCtrl.clear();
        _collectedToday = (_collectedToday ?? 0) + amount;
      }
    });
    if (err == null) _refreshCollected();
  }

  @override
  void dispose() {
    _cashCtrl.dispose();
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
    // استهلاك أكبر بكثير من المعتاد: غالباً رقم زايد بالغلط، والقراءة ما تتعدل بعد الحفظ
    final typical = widget.typicalConsumption;
    final cons = _consumption;
    if (cons > 5000) {
      setState(() => _error = 'الاستهلاك أكبر من 5000 ${widget.unitLabel}. تأكد من القراءة.');
      return;
    }
    if (typical != null && typical > 0 && cons > math.max(typical * 3, typical + 30)) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            icon: const Icon(Icons.warning_amber_rounded, size: 38, color: Color(0xFFEF6C00)),
            title: const Text('استهلاك غير طبيعي'),
            content: Text(
              'الاستهلاك ${_fmt(cons)} ${widget.unitLabel}، والمعتاد لهذا العميل حوالي '
              '${_fmt(double.parse(typical.toStringAsFixed(0)))}.\n\n'
              'تأكد إن الرقم صح، لأن القراءة بعد الحفظ ما تتعدل.',
              style: const TextStyle(height: 1.5),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('أراجع الرقم')),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('الرقم صحيح'),
              ),
            ],
          ),
        ),
      );
      if (sure != true) return;
    }
    final amount = widget.onCollect == null ? 0.0 : _cash;
    if (amount == null) {
      setState(() => _error = 'المبلغ المستلم مكتوب غلط.');
      return;
    }
    if (amount > 0 && !await _confirmCash(amount, reading: v)) return;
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
    if (amount > 0) {
      final cashErr = await widget.onCollect!(amount);
      if (!mounted) return;
      if (cashErr != null) {
        // القراءة انحفظت، والمبلغ لا: نبقى في الشاشة عشان يعيد المبلغ بس
        setState(() {
          _saving = false;
          _error = 'القراءة انحفظت ✅ بس المبلغ ما انحفظ: $cashErr';
        });
        return;
      }
    }
    // العداد يثبت على القراءة الجديدة مع ✓ لحظة، وبعدها نرجع
    setState(() => _savedOk = true);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  /// النص اللي تعرضه رسمة العداد: المكتوب الحين، وإلا آخر قراءة (بدون أصفار قبلها)
  String get _meterText {
    final t = _ctrl.text.trim();
    final v = _entered;
    if (t.isNotEmpty && v != null && v >= 0) return _fmt(v);
    return _fmt(widget.existingReading ?? widget.previousReading);
  }

  Widget _meterDial() {
    final text = _meterText;
    if (text != _meterShown) {
      _meterPrev = _meterShown.isEmpty ? text : _meterShown;
      _meterShown = text;
    }
    final warn = _validation != null;
    final prev = _meterPrev;
    return TweenAnimationBuilder<double>(
      key: ValueKey('$text|$warn|$_savedOk'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (_, t, __) => CustomPaint(
        painter: _MeterPainter(digits: text, prevDigits: prev, roll: t, warn: warn, done: _savedOk),
      ),
    );
  }

  // ---------------------------------------------------------- خانة المبلغ

  Widget _cashCard(bool locked) {
    const green = Color(0xFF2E7D32);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: _glass(radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(children: [
            Icon(Icons.payments_outlined, color: green),
            SizedBox(width: 8),
            Text('استلمت مبلغ من العميل؟',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5, color: kDawadiyaNavy)),
            SizedBox(width: 6),
            Text('(اختياري)', style: TextStyle(fontSize: 12.5, color: Colors.black54)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _cashCtrl,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() => _error = null),
                decoration: InputDecoration(
                  hintText: 'المبلغ',
                  suffixText: 'ر.ي',
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            if (locked) ...[
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: green,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
                onPressed: _saving ? null : _saveCashOnly,
                icon: _saving
                    ? const SizedBox(
                        width: 16, height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.save_rounded, size: 18),
                label: const Text('حفظ المبلغ'),
              ),
            ],
          ]),
          if (!locked)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('ينحفظ مع القراءة. لو ما استلمت شي خلّها فاضية.',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
            ),
          if ((_collectedToday ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'استلمت من هذا العميل اليوم: ${_collectedToday!.toStringAsFixed(2)} ر.ي',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: green),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final valid = _entered != null && _validation == null;
    final locked = widget.isLocked;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFE6F1FC),
        body: Stack(
          children: [
            const Positioned.fill(child: CustomPaint(painter: _ReadingBgPainter())),
            Column(
              children: [
                _header(context),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 28),
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _heroCard(),
                      const SizedBox(height: 14),
                      if (locked) _lockedBanner(),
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
                      // خانة المبلغ ثابتة: مع القراءة، أو بعدها لو القراءة مقفلة
                      if (widget.onCollect != null) ...[
                        _cashCard(locked),
                        const SizedBox(height: 10),
                      ],
                      if (widget.showAlertOption && !locked)
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.94),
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
                                  onChanged: _saving
                                      ? null
                                      : (v) => setState(() => _addAlert = v ?? false),
                                  secondary: const Icon(Icons.notification_important_outlined,
                                      color: Color(0xFFC62828)),
                                  title: const Text('إضافة تنبيه سداد للعميل',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold, color: kDawadiyaNavy)),
                                  subtitle: const Text(
                                      'تظهر عبارة المطالبة في فاتورة هذا الشهر ويصل العميل إشعار'),
                                ),
                        ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        _infoBanner(Icons.error_outline, _error!, error: true),
                      ],
                      if (!locked) ...[
                        const SizedBox(height: 18),
                        _saveButton(valid),
                        const SizedBox(height: 10),
                        Center(
                          child: TextButton.icon(
                            style: TextButton.styleFrom(foregroundColor: kDawadiyaNavy),
                            onPressed: _saving
                                ? null
                                : () => setState(() {
                                      _ctrl.clear();
                                      _error = null;
                                    }),
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('إعادة تعبئة الحقل'),
                          ),
                        ),
                      ],
                    ],
                  ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- الرأس

  Widget _header(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return ClipPath(
      clipper: _HeaderWave(),
      child: Container(
        padding: EdgeInsets.fromLTRB(8, top + 6, 14, 40),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xFF061A3A), kDawadiyaNavy, kDawadiyaBlue],
          ),
        ),
        child: Row(
          children: [
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_forward_ios, color: Colors.white),
              tooltip: 'رجوع',
            ),
            const Expanded(
              child: Column(
                children: [
                  Text('تسجيل قراءة العداد',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                  SizedBox(height: 4),
                  Text('مشروع مياه الداودية',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFFBBDEFB), fontSize: 13.5)),
                ],
              ),
            ),
            const SizedBox(width: 48, height: 52, child: CustomPaint(painter: _DropPainter())),
          ],
        ),
      ),
    );
  }

  BoxDecoration _glass({Color? color, double radius = 22}) => BoxDecoration(
        color: color ?? Colors.white.withOpacity(0.94),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Colors.white.withOpacity(0.8)),
        boxShadow: [
          BoxShadow(
            color: kDawadiyaNavy.withOpacity(0.13),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      );

  // ---------------------------------------------------- رسمة العداد + العميل

  Widget _heroCard() {
    final place = [widget.zoneName, widget.squareName]
        .where((e) => e.trim().isNotEmpty)
        .join(' • ');
    Widget line(IconData icon, String text, {bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFFE3F0FD),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFC9DDF4)),
              ),
              child: Icon(icon, size: 17, color: kDawadiyaBlue),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: big ? 17 : 14.5,
                      fontWeight: big ? FontWeight.w900 : FontWeight.w600,
                      color: kDawadiyaNavy)),
            ),
          ]),
        );
    return Container(
      decoration: _glass(radius: 26),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          const Positioned.fill(child: CustomPaint(painter: _HeroWavePainter())),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            child: Row(
              children: [
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      line(Icons.person_rounded, widget.clientName, big: true),
                      line(Icons.view_week_rounded, 'رقم العداد: ${widget.meterNumber}'),
                      if (place.isNotEmpty) line(Icons.location_on_rounded, place),
                    ],
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: AspectRatio(
                    aspectRatio: 1.05,
                    child: _meterDial(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ القراءات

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

  Widget _cardShell({
    required List<Color> headColors,
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      decoration: _glass(radius: 24),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 34,
            child: CustomPaint(painter: _CardWavePainter()),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(gradient: LinearGradient(colors: headColors)),
                child: Row(children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.18),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 17, color: Colors.white),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 12, 10, 34),
                child: Column(children: children),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _monthChip(String label, String value) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFEAF3FD),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            const Icon(Icons.calendar_month_rounded, color: kDawadiyaBlue, size: 22),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                children: [
                  Text(label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(value,
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w900, color: kDawadiyaNavy)),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _oldReadingCard() {
    return _cardShell(
      headColors: const [Color(0xFF1C2E4F), Color(0xFF0A2540)],
      icon: Icons.history_rounded,
      title: 'القراءة القديمة',
      children: [
        const SizedBox(height: 6),
        FittedBox(
          child: Text(_fmt(widget.previousReading),
              style: const TextStyle(
                  fontSize: 38, fontWeight: FontWeight.w900, color: kDawadiyaNavy)),
        ),
        Text(widget.unitLabel,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: kDawadiyaNavy)),
        _monthChip('شهر القراءة السابقة', widget.previousReadingMonth ?? 'بداية التشغيل'),
      ],
    );
  }

  Widget _newReadingCard() {
    final locked = widget.isLocked;
    return _cardShell(
      headColors: const [kDawadiyaSky, kDawadiyaBlue],
      icon: locked ? Icons.lock_rounded : Icons.edit_rounded,
      title: 'القراءة الجديدة',
      children: [
        if (locked) ...[
          const SizedBox(height: 6),
          FittedBox(
            child: Text(
                widget.existingReading == null ? '-' : _fmt(widget.existingReading!),
                style: const TextStyle(
                    fontSize: 38, fontWeight: FontWeight.w900, color: kDawadiyaNavy)),
          ),
        ] else
          TextField(
            controller: _ctrl,
            enabled: !_saving,
            autofocus: true,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            style: const TextStyle(
                fontSize: 28, fontWeight: FontWeight.w900, color: kDawadiyaNavy),
            decoration: InputDecoration(
              hintText: 'أدخل القراءة',
              hintStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
              errorText: _validation,
              errorMaxLines: 3,
              filled: true,
              fillColor: const Color(0xFFF5FAFF),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFFB7D3F2), width: 1.4),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: kDawadiyaBlue, width: 2),
              ),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            ),
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _save(),
          ),
        const SizedBox(height: 4),
        Text(widget.unitLabel,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: kDawadiyaNavy)),
        _monthChip('شهر القراءة الحالية', widget.readingMonth),
      ],
    );
  }

  // ------------------------------------------------------------ الاستهلاك

  Widget _consumptionCard() {
    final locked = widget.isLocked;
    final cons = locked && widget.existingReading != null
        ? (() {
            final v = widget.existingReading!;
            final diff = v == 0 ? 0.0 : v - widget.previousReading;
            return (diff > 0 ? diff : 0.0) + widget.carriedConsumption;
          })()
        : _consumption;
    return Container(
      height: 104,
      decoration: _glass(radius: 26),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          const Positioned.fill(child: CustomPaint(painter: _HeroWavePainter(light: true))),
          Row(
            children: [
              const SizedBox(width: 14),
              const _BarsIcon(),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('الاستهلاك',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w900, color: kDawadiyaNavy)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(_fmt(cons),
                              style: const TextStyle(
                                  fontSize: 38, fontWeight: FontWeight.w900, color: kDawadiyaNavy)),
                          const SizedBox(width: 6),
                          Text(widget.unitLabel,
                              style: const TextStyle(fontSize: 13, color: Colors.black54)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 56, color: const Color(0xFFC9DDF4)),
              const SizedBox(
                width: 92,
                height: 92,
                child: CustomPaint(painter: _SplashPainter()),
              ),
              const SizedBox(width: 6),
            ],
          ),
        ],
      ),
    );
  }

  Widget _saveButton(bool valid) {
    final enabled = !_saving && valid;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Container(
        height: 60,
        margin: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(32),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2B7DE0), kDawadiyaBlue, Color(0xFF0A3A8C)],
          ),
          border: Border.all(color: Colors.white.withOpacity(0.6), width: 1.5),
          boxShadow: [
            BoxShadow(color: kDawadiyaBlue.withOpacity(0.45), blurRadius: 18, offset: const Offset(0, 7)),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(32),
            onTap: enabled ? _save : null,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_saving)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                  )
                else
                  const Icon(Icons.save_rounded, color: Colors.white, size: 26),
                const SizedBox(width: 10),
                Container(width: 1.4, height: 26, color: Colors.white54),
                const SizedBox(width: 12),
                const Text('حفظ القراءة',
                    style: TextStyle(
                        color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _lockedBanner() => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _infoBanner(
          Icons.lock_rounded,
          'قراءة ${widget.readingMonth} محفوظة وفاتورتها طلعت للعميل، وما تتعدل.',
          error: true,
        ),
      );

  Widget _infoBanner(IconData icon, String text, {bool error = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: error ? const Color(0xFFFFEBEE) : const Color(0xFFE3F2FD),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: error ? const Color(0xFFFFCDD2) : const Color(0xFFC9DDF4)),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: error ? const Color(0xFFC62828) : kDawadiyaBlue,
            ),
            child: Icon(icon, color: Colors.white, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    color: error ? const Color(0xFFC62828) : kDawadiyaNavy,
                    fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}
