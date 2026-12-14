// شاشة تسجيل القراءة للموظف — مشروع مياه الداودية
// تُفتح عند الضغط على العداد أو اسم العميل من قائمة الموظف.

import 'dart:math' as math;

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

// ================================================================ الرسومات

/// الرأس ينتهي بموجة
class _HeaderWave extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final p = Path()..lineTo(0, size.height - 22);
    p.quadraticBezierTo(size.width * .22, size.height, size.width * .48, size.height - 18);
    p.quadraticBezierTo(size.width * .78, size.height - 40, size.width, size.height - 14);
    p
      ..lineTo(size.width, 0)
      ..close();
    return p;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// خلفية فاتحة مع موج وفقاعات ومباني باهتة تحت
class _ReadingBgPainter extends CustomPainter {
  const _ReadingBgPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF2F8FF), Color(0xFFE1EEFB), Color(0xFFCFE3F8)],
          ).createShader(rect));
    // مباني باهتة
    final city = Paint()..color = const Color(0xFF90B8E4).withOpacity(0.18);
    final base = size.height * .9;
    final widths = [0.06, 0.05, 0.08, 0.04, 0.07, 0.05, 0.06, 0.09, 0.05, 0.06];
    final heights = [0.07, 0.11, 0.06, 0.14, 0.09, 0.05, 0.12, 0.07, 0.1, 0.06];
    var x = 0.0;
    for (var i = 0; i < widths.length; i++) {
      final w = size.width * widths[i] * 1.1;
      final h = size.height * heights[i];
      canvas.drawRect(Rect.fromLTWH(x, base - h, w - 3, h), city);
      x += w;
      if (x > size.width) break;
    }
    // موجتين تحت
    void wave(double y, double amp, Color c) {
      final p = Path()..moveTo(0, y);
      for (var i = 0; i <= 4; i++) {
        final x1 = size.width * (i + 0.5) / 4;
        final x2 = size.width * (i + 1) / 4;
        p.quadraticBezierTo(x1, y + (i.isEven ? amp : -amp), x2, y);
      }
      p
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(p, Paint()..color = c);
    }

    wave(size.height * .9, 12, const Color(0xFF6FA8E6).withOpacity(0.35));
    wave(size.height * .94, 10, const Color(0xFF1E5FB8).withOpacity(0.55));
    // فقاعات
    final bubble = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = const Color(0xFF64B5F6).withOpacity(0.45);
    const spots = [
      [0.06, 0.88, 5.0], [0.12, 0.84, 3.0], [0.9, 0.86, 6.0], [0.82, 0.83, 3.5],
      [0.5, 0.87, 2.5], [0.95, 0.5, 4.0], [0.04, 0.45, 3.0],
    ];
    for (final s in spots) {
      canvas.drawCircle(Offset(size.width * s[0], size.height * s[1]), s[2], bubble);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// قطرة ماء لامعة في الرأس
class _DropPainter extends CustomPainter {
  const _DropPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final p = Path()
      ..moveTo(w * .5, h * .04)
      ..cubicTo(w * .78, h * .38, w * .95, h * .56, w * .95, h * .7)
      ..arcToPoint(Offset(w * .05, h * .7), radius: Radius.circular(w * .45), clockwise: true)
      ..cubicTo(w * .05, h * .56, w * .22, h * .38, w * .5, h * .04)
      ..close();
    canvas.drawPath(
        p,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFB3E5FC), Color(0xFF42A5F5), Color(0xFF1565C0)],
          ).createShader(Offset.zero & size));
    canvas.drawOval(
        Rect.fromLTWH(w * .26, h * .5, w * .16, h * .22),
        Paint()..color = Colors.white.withOpacity(0.7));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// موجة ماء خفيفة داخل البطاقات الكبيرة
class _HeroWavePainter extends CustomPainter {
  const _HeroWavePainter({this.light = false});
  final bool light;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()..moveTo(0, size.height * .72);
    p.quadraticBezierTo(size.width * .25, size.height * .58, size.width * .5, size.height * .74);
    p.quadraticBezierTo(size.width * .75, size.height * .9, size.width, size.height * .7);
    p
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
        p, Paint()..color = const Color(0xFF90CAF9).withOpacity(light ? 0.18 : 0.28));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// موجة أسفل مربعات القراءة
class _CardWavePainter extends CustomPainter {
  const _CardWavePainter();
  @override
  void paint(Canvas canvas, Size size) {
    void layer(double top, Color c) {
      final p = Path()..moveTo(0, size.height * top);
      p.quadraticBezierTo(size.width * .3, size.height * (top - .35), size.width * .55, size.height * top);
      p.quadraticBezierTo(size.width * .8, size.height * (top + .3), size.width, size.height * (top - .1));
      p
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(p, Paint()..color = c);
    }

    layer(.45, const Color(0xFF90CAF9).withOpacity(0.35));
    layer(.7, const Color(0xFF42A5F5).withOpacity(0.35));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// أيقونة الأعمدة في بطاقة الاستهلاك
class _BarsIcon extends StatelessWidget {
  const _BarsIcon();
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 44,
        height: 40,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final h in const [16.0, 26.0, 38.0])
              Container(
                width: 10,
                height: h,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [kDawadiyaSky, kDawadiyaBlue],
                  ),
                ),
              ),
          ],
        ),
      );
}

/// قطرة ماء ترشّ مع دوائر الماء
class _SplashPainter extends CustomPainter {
  const _SplashPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (var i = 0; i < 3; i++) {
      ring.color = const Color(0xFF42A5F5).withOpacity(0.5 - i * 0.13);
      canvas.drawOval(
          Rect.fromCenter(center: Offset(w * .5, h * .8), width: w * (.45 + i * .22), height: h * (.1 + i * .06)),
          ring);
    }
    final drop = Path()
      ..moveTo(w * .5, h * .12)
      ..cubicTo(w * .66, h * .34, w * .72, h * .48, w * .72, h * .56)
      ..arcToPoint(Offset(w * .28, h * .56), radius: Radius.circular(w * .22), clockwise: true)
      ..cubicTo(w * .28, h * .48, w * .34, h * .34, w * .5, h * .12)
      ..close();
    canvas.drawPath(
        drop,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFB3E5FC), Color(0xFF42A5F5), Color(0xFF1565C0)],
          ).createShader(Offset.zero & size));
    canvas.drawOval(Rect.fromLTWH(w * .38, h * .42, w * .07, h * .1),
        Paint()..color = Colors.white.withOpacity(0.75));
    final dot = Paint()..color = const Color(0xFF64B5F6);
    for (final d in const [
      [0.2, 0.55, 3.2], [0.82, 0.5, 2.6], [0.15, 0.36, 2.0], [0.86, 0.3, 2.2], [0.7, 0.2, 1.6]
    ]) {
      canvas.drawCircle(Offset(w * d[0], h * d[1]), d[2], dot);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// رسمة العداد الأزرق بالأنابيب الذهبية (بالكود، بدون صور)
class _MeterPainter extends CustomPainter {
  const _MeterPainter({
    required this.digits,
    this.prevDigits = '',
    this.roll = 1,
    this.warn = false,
    this.done = false,
  });
  final String digits; // القراءة زي ما هي (161 = 3 خانات)
  final String prevDigits; // اللي كان قبل (للدوران)
  final double roll; // 0..1 حركة الدوران
  final bool warn; // أقل من القديمة: أحمر
  final bool done; // انحفظت: ✓
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final c = Offset(w * .5, h * .5);
    final r = math.min(w, h) * .36;

    // ظل خفيف
    canvas.drawOval(
        Rect.fromCenter(center: Offset(c.dx, c.dy + r * 1.05), width: r * 2.2, height: r * .35),
        Paint()..color = const Color(0xFF0A2540).withOpacity(0.12));

    // الأنابيب الذهبية
    final brass = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFF8E08E), Color(0xFFC9A13B), Color(0xFF8A6A1E)],
      ).createShader(Rect.fromLTWH(0, c.dy - r * .35, w, r * .7));
    for (final dir in [-1.0, 1.0]) {
      final x0 = c.dx + dir * r * .8;
      final x1 = c.dx + dir * r * 1.38;
      final rect = Rect.fromLTRB(math.min(x0, x1), c.dy - r * .28, math.max(x0, x1), c.dy + r * .28);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(r * .08)), brass);
      // حلقات الصامولة
      final ringPaint = Paint()
        ..color = const Color(0xFF8A6A1E).withOpacity(0.6)
        ..strokeWidth = 1.2;
      for (var k = 1; k <= 3; k++) {
        final xx = rect.left + rect.width * k / 4;
        canvas.drawLine(Offset(xx, rect.top + 2), Offset(xx, rect.bottom - 2), ringPaint);
      }
      // فتحة الأنبوب
      canvas.drawOval(
          Rect.fromCenter(center: Offset(x1, c.dy), width: r * .16, height: r * .5),
          Paint()..color = const Color(0xFF6B5216));
    }

    // جسم العداد الأزرق
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.3, -0.4),
            colors: [Color(0xFF4F8DFF), Color(0xFF1E4FC2), Color(0xFF0D2A7A)],
          ).createShader(Rect.fromCircle(center: c, radius: r)));
    // الإطار
    canvas.drawCircle(
        c,
        r * .8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .08
          ..color = const Color(0xFF9EC5FF).withOpacity(0.7));
    // الوجه الأبيض
    canvas.drawCircle(
        c,
        r * .72,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.2, -0.3),
            colors: [Colors.white, Color(0xFFDDE8F5)],
          ).createShader(Rect.fromCircle(center: c, radius: r * .72)));

    // عدّاد الأرقام: عدد الخانات حسب الرقم، والمتغيّر منها يدور
    final n = math.max(1, digits.length);
    var cellW = r * .224;
    if (n * cellW > r * 1.3) cellW = r * 1.3 / n;
    final box = Rect.fromCenter(
        center: Offset(c.dx, c.dy - r * .25), width: cellW * n + 3, height: r * .3);
    canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(r * .05)),
        Paint()..color = warn ? const Color(0xFFB71C1C) : const Color(0xFF1B2433));
    final ink = warn ? const Color(0xFFC62828) : const Color(0xFF1B2433);
    void drawChar(String ch, Rect cell, double dy) {
      final tp = TextPainter(
        text: TextSpan(
          text: ch,
          style: TextStyle(fontSize: box.height * .72, fontWeight: FontWeight.w900, color: ink),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cell.center.dx - tp.width / 2, cell.center.dy - tp.height / 2 + dy));
    }
    final shift = n - prevDigits.length;
    for (var i = 0; i < n; i++) {
      final cell = Rect.fromLTWH(box.left + 1.5 + i * cellW + 1.2, box.top + 1.5, cellW - 2.4, box.height - 3);
      canvas.drawRect(cell, Paint()..color = Colors.white);
      final now = digits[i];
      final j = i - shift;
      final before = (j >= 0 && j < prevDigits.length) ? prevDigits[j] : '';
      if (before == now || roll >= 1) {
        drawChar(now, cell, 0);
        continue;
      }
      canvas.save();
      canvas.clipRect(cell);
      if (before.isNotEmpty) drawChar(before, cell, -roll * cell.height);
      drawChar(now, cell, (1 - roll) * cell.height);
      canvas.restore();
    }
    if (done) {
      final cc = Offset(c.dx + r * .62, c.dy - r * .62);
      canvas.drawCircle(cc, r * .22 * (0.6 + 0.4 * roll), Paint()..color = const Color(0xFF2E7D32));
      final chk = Path()
        ..moveTo(cc.dx - r * .1, cc.dy)
        ..lineTo(cc.dx - r * .02, cc.dy + r * .08)
        ..lineTo(cc.dx + r * .11, cc.dy - r * .08);
      canvas.drawPath(
          chk,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * .05
            ..strokeCap = StrokeCap.round
            ..color = Colors.white);
    }

    // قطرة الماء على الوجه
    final d = Path()
      ..moveTo(c.dx, c.dy + r * .02)
      ..cubicTo(c.dx + r * .14, c.dy + r * .18, c.dx + r * .17, c.dy + r * .28, c.dx + r * .17, c.dy + r * .33)
      ..arcToPoint(Offset(c.dx - r * .17, c.dy + r * .33), radius: Radius.circular(r * .17), clockwise: true)
      ..cubicTo(c.dx - r * .17, c.dy + r * .28, c.dx - r * .14, c.dy + r * .18, c.dx, c.dy + r * .02)
      ..close();
    canvas.drawPath(d, Paint()..color = const Color(0xFF1E88E5));
    // m³
    final m3 = TextPainter(
      text: TextSpan(
        text: 'm³',
        style: TextStyle(fontSize: r * .2, fontWeight: FontWeight.w900, color: const Color(0xFF0D2A7A)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    m3.paint(canvas, Offset(c.dx + r * .3, c.dy + r * .1));

    // لمعة
    canvas.drawArc(
        Rect.fromCircle(center: c, radius: r * .92),
        math.pi * 1.1,
        math.pi * .35,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .05
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withOpacity(0.45));
  }

  @override
  bool shouldRepaint(covariant _MeterPainter o) =>
      o.digits != digits || o.prevDigits != prevDigits || o.roll != roll || o.warn != warn || o.done != done;
}
