// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// زر الدعم العائم 🤖: يظهر في كل الشاشات بعد الدخول، المستخدم يسحبه لأي مكان
/// ويلصق بطرف الشاشة لحاله ويتذكر مكانه. يفتح: المساعد الذكي + الدعم الفني.
class _BubbleState {
  static final pos = ValueNotifier<Offset?>(null); // نسبة من الشاشة (0..1)
  static bool loaded = false;
  static bool dragging = false;
  static Offset px = Offset.zero; // مكان الإصبع بالبكسل أثناء السحب
  static const key = 'support_bubble_pos';
}

extension _FloatingSupportPart on _DawadiyaControllerScreenState {
  Future<void> _loadBubblePos() async {
    if (_BubbleState.loaded) return;
    _BubbleState.loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(_BubbleState.key);
      if (v == null) return;
      final parts = v.split(',');
      final x = double.tryParse(parts[0]), y = double.tryParse(parts.length > 1 ? parts[1] : '');
      if (x != null && y != null) _BubbleState.pos.value = Offset(x.clamp(0, 1), y.clamp(0, 1));
    } catch (_) {}
  }

  Future<void> _saveBubblePos(Offset f) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_BubbleState.key, '${f.dx.toStringAsFixed(3)},${f.dy.toStringAsFixed(3)}');
    } catch (_) {}
  }

  /// يلف محتوى الشاشة ويضيف الزر فوقه
  Widget _withSupportBubble(Widget child) {
    _loadBubblePos();
    return LayoutBuilder(builder: (ctx, box) {
      const size = 54.0;
      final w = box.maxWidth, h = box.maxHeight;
      // الكتابة مفتوحة: نخفيه عشان ما يغطي الحقول
      if (MediaQuery.of(ctx).viewInsets.bottom > 0 || w < 200 || h < 200) return child;
      return Stack(children: [
        child,
        ValueListenableBuilder<Offset?>(
          valueListenable: _BubbleState.pos,
          builder: (_, f, __) {
            final frac = f ?? const Offset(0.0, 0.5); // الافتراضي: يسار في النص (ما يغطي آخر بطاقة ولا شريط التنقل)
            final left = (frac.dx * (w - size)).clamp(4.0, w - size - 4);
            final top = (frac.dy * (h - size)).clamp(8.0, h - size - 90);
            // أثناء السحب يتبع الإصبع فوراً، ولما يترك ينزلق للطرف بنعومة
            return AnimatedPositioned(
              duration: _BubbleState.dragging ? Duration.zero : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              left: left,
              top: top,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) {
                  _BubbleState.dragging = true;
                  _BubbleState.px = Offset(left, top);
                },
                onPanUpdate: (d) {
                  // نجمع الحركة بالبكسل (قبل كان ياخذ المكان القديم فيضيع جزء من الحركة ويبطّئ)
                  _BubbleState.px += d.delta;
                  final nx = (_BubbleState.px.dx / (w - size)).clamp(0.0, 1.0);
                  final ny = (_BubbleState.px.dy / (h - size)).clamp(0.0, 1.0);
                  _BubbleState.pos.value = Offset(nx, ny);
                },
                onPanCancel: () => _BubbleState.dragging = false,
                onPanEnd: (_) {
                  _BubbleState.dragging = false;
                  // يلصق بأقرب طرف
                  final cur = _BubbleState.pos.value ?? frac;
                  final snapped = Offset(cur.dx < 0.5 ? 0.0 : 1.0, cur.dy);
                  _BubbleState.pos.value = snapped;
                  _saveBubblePos(snapped);
                },
                onTap: _openSupportBubbleSheet,
                child: Opacity(
                  opacity: 0.9,
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF42A5F5), Color(0xFF1565C0)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 10, offset: const Offset(0, 4)),
                      ],
                    ),
                    child: const Icon(Icons.smart_toy_rounded, color: Colors.white, size: 30),
                  ),
                ),
              ),
            );
          },
        ),
      ]);
    });
  }

  void _openSupportBubbleSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SettingsTile(
              icon: Icons.smart_toy_outlined,
              title: 'المساعد الذكي 🤖',
              subtitle: switch (_session?.role) {
                UserRoleType.client => 'اسأل عن فواتيرك ومتأخراتك، أو بلّغ عن مشكلة',
                UserRoleType.staff => 'كم باقي في مربعك، وين عداد، كم قريت اليوم',
                _ => 'اسأل عن الدخل والمتأخرين والمناطق والصيانة',
              },
              onTap: () {
                Navigator.pop(ctx);
                _openAssistant();
              },
            ),
            SettingsTile(
              icon: Icons.headset_mic,
              title: 'الدعم الفني',
              subtitle: 'أرقام الدعم وواتساب وحسابات السداد',
              onTap: () {
                Navigator.pop(ctx);
                _pushThemedPage('الدعم الفني', 'نحن هنا لمساعدتك', (_) => _buildSupportPage());
              },
            ),
          ]),
        ),
      ),
    );
  }
}
