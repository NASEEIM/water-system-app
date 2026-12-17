// هوية مشروع مياه الداودية: ألوان، خلفية الأمواج، الشعار، والعناصر المشتركة
// المستخدمة في كل الشاشات (الدخول، العميل، الموظف).

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// الوضع الليلي: زر 🌙/☀️ في الشريط العلوي بكل الشاشات، ويُحفظ
class DawadiyaTheme {
  static final ValueNotifier<bool> dark = ValueNotifier<bool>(false);
  static bool get isDark => dark.value;

  static Future<void> toggle() async {
    dark.value = !dark.value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('dark_mode', dark.value);
    } catch (_) {}
  }
}

class DawadiyaColors {
  static const navy = Color(0xFF061A3A);
  static const deep = Color(0xFF0A2A66);
  static const blue = Color(0xFF1565C0);
  static const bright = Color(0xFF1E88E5);
  static const sky = Color(0xFF64B5F6);
  // ألوان تتبدّل مع الوضع الليلي
  static Color get ice =>
      DawadiyaTheme.isDark ? const Color(0xFF1E3358) : const Color(0xFFE3F2FD);
  static Color get glass =>
      DawadiyaTheme.isDark ? const Color(0xF0162238) : const Color(0xE6F4F9FF);
  static Color get text =>
      DawadiyaTheme.isDark ? const Color(0xFFE3ECF7) : const Color(0xFF0A2540);
  static Color get muted =>
      DawadiyaTheme.isDark ? const Color(0xFFA9B8CC) : Colors.black54;
  static Color get panel =>
      DawadiyaTheme.isDark ? const Color(0xFF0F1B2E) : const Color(0xFFEFF6FF);
  static const success = Color(0xFF2E7D32);
  static const warning = Color(0xFFEF6C00);
  static const danger = Color(0xFFC62828);
  /// يحوّل لون خلفية فاتح إلى نسخة داكنة بنفس الدرجة في الوضع الليلي
  static Color tint(Color light) {
    if (!DawadiyaTheme.isDark) return light;
    final h = HSLColor.fromColor(light);
    return h
        .withLightness(0.17)
        .withSaturation(h.saturation > 0.45 ? 0.45 : h.saturation)
        .withAlpha(1.0)
        .toColor();
  }

  // خلفية ونص التنبيهات الحمراء: فاتحة نهاراً، وداكنة هادئة في الوضع الليلي
  static Color get dangerBg =>
      DawadiyaTheme.isDark ? const Color(0xFF3A1D24) : const Color(0xFFFFEBEE);
  static Color get dangerText =>
      DawadiyaTheme.isDark ? const Color(0xFFFF8A80) : const Color(0xFFC62828);
}

const String kProjectName = 'مشروع مياه الداودية';
const String kProjectSlogan = 'إدارة أسهل .. لحياة أفضل';

/// خلفية متدرجة بأمواج وفقاعات
class WaterBackground extends StatelessWidget {
  final Widget child;
  final bool dark;
  const WaterBackground({super.key, required this.child, this.dark = true});

  @override
  Widget build(BuildContext context) {
    final colors = dark
        ? const [DawadiyaColors.navy, DawadiyaColors.deep, DawadiyaColors.blue]
        : const [Color(0xFF1565C0), Color(0xFF64B5F6), Color(0xFFE3F2FD)];
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _WavesPainter(dark: dark)),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _WavesPainter extends CustomPainter {
  final bool dark;
  _WavesPainter({required this.dark});

  @override
  void paint(Canvas canvas, Size size) {
    void wave(double baseY, double amp, double phase, Color color) {
      final path = Path()..moveTo(0, baseY);
      for (double x = 0; x <= size.width; x += 4) {
        final y = baseY +
            math.sin((x / size.width) * 2 * math.pi * 1.3 + phase) * amp;
        path.lineTo(x, y);
      }
      path
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    final h = size.height;
    wave(h * 0.86, 14, 0.4, Colors.white.withOpacity(dark ? 0.06 : 0.18));
    wave(h * 0.90, 12, 2.1, DawadiyaColors.bright.withOpacity(0.35));
    wave(h * 0.94, 10, 4.0, DawadiyaColors.blue.withOpacity(0.55));

    // فقاعات
    final rnd = math.Random(7);
    final bubble = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white.withOpacity(0.28);
    for (int i = 0; i < 18; i++) {
      final dx = rnd.nextDouble() * size.width;
      final dy = rnd.nextDouble() * h * 0.55;
      canvas.drawCircle(Offset(dx, dy), 2 + rnd.nextDouble() * 6, bubble);
    }
  }

  @override
  bool shouldRepaint(covariant _WavesPainter oldDelegate) =>
      oldDelegate.dark != dark;
}

/// شعار: قطرة ماء بداخلها بيت
class DawadiyaLogo extends StatelessWidget {
  final double size;
  final bool showTitle;
  final Color titleColor;
  const DawadiyaLogo({
    super.key,
    this.size = 96,
    this.showTitle = true,
    this.titleColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: size * 0.9,
                height: size * 0.9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: DawadiyaColors.sky.withOpacity(0.55),
                      blurRadius: size * 0.35,
                    ),
                  ],
                ),
              ),
              ShaderMask(
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF90CAF9), Color(0xFF1565C0)],
                ).createShader(r),
                child: Icon(Icons.water_drop, size: size, color: Colors.white),
              ),
              Padding(
                padding: EdgeInsets.only(top: size * 0.22),
                child: Icon(Icons.home_rounded,
                    size: size * 0.38, color: Colors.white),
              ),
            ],
          ),
        ),
        if (showTitle) ...[
          const SizedBox(height: 6),
          Text(
            kProjectName,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: titleColor,
              fontSize: size * 0.27,
              fontWeight: FontWeight.w900,
              shadows: const [Shadow(color: Colors.black38, blurRadius: 8)],
            ),
          ),
          Text(
            kProjectSlogan,
            style: TextStyle(
              color: titleColor.withOpacity(0.85),
              fontSize: size * 0.15,
            ),
          ),
        ],
      ],
    );
  }
}

/// رأس الشاشات الداخلية: عنوان + وصف + شعار صغير + زر رجوع اختياري
class DawadiyaHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? trailing;
  const DawadiyaHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onBack,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Row(
        children: [
          // الشعار فوق رذاذ ماء خفيف
          Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    const Color(0xFF64B5F6).withOpacity(0.35),
                    const Color(0xFF64B5F6).withOpacity(0.0),
                  ]),
                ),
              ),
              const DawadiyaLogo(size: 46, showTitle: false),
            ],
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w900)),
                if (subtitle != null)
                  Text(subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Color(0xFFBBDEFB), fontSize: 13)),
              ],
            ),
          ),
          if (trailing != null) trailing!,
          // الوضع الليلي: ضغطة وحدة من أي شاشة
          IconButton(
            tooltip: DawadiyaTheme.isDark ? 'الوضع النهاري' : 'الوضع الليلي',
            onPressed: DawadiyaTheme.toggle,
            icon: Icon(
              DawadiyaTheme.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              color: DawadiyaTheme.isDark ? const Color(0xFFFFD54F) : Colors.white,
              size: 24,
            ),
          ),
          if (onBack != null)
            IconButton.filled(
              style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withOpacity(0.18)),
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_ios_new,
                  color: Colors.white, size: 18),
            ),
        ],
      ),
    );
  }
}

/// بطاقة زجاجية
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? color;
  final VoidCallback? onTap;
  final Color? accent; // شريط لون جانبي (حالة الفاتورة مثلاً)
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin = const EdgeInsets.only(bottom: 10),
    this.color,
    this.onTap,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final card = Container(
      margin: margin,
      decoration: BoxDecoration(
        color: color ?? DawadiyaColors.glass,
        borderRadius: BorderRadius.circular(22),
        border: accent == null
            ? Border.all(color: Colors.white.withOpacity(0.7))
            : BorderDirectional(
                start: BorderSide(color: accent!, width: 5),
              ),
        boxShadow: [
          BoxShadow(
            color: DawadiyaColors.navy.withOpacity(0.18),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
    return card;
  }
}

/// حقل إدخال بشكل كبسولة
InputDecoration pillField(String label, IconData icon, {bool dark = true}) {
  final fg = dark ? Colors.white : DawadiyaColors.text;
  return InputDecoration(
    hintText: label,
    hintStyle: TextStyle(color: fg.withOpacity(0.75), fontSize: 15.5),
    prefixIcon: Icon(icon, color: dark ? Colors.white : DawadiyaColors.blue),
    filled: true,
    fillColor: dark
        ? Colors.white.withOpacity(0.10)
        : Colors.white.withOpacity(0.9),
    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(30),
      borderSide: BorderSide(color: Colors.white.withOpacity(dark ? 0.35 : 0.8)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(30),
      borderSide: const BorderSide(color: DawadiyaColors.sky, width: 1.6),
    ),
    disabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(30),
      borderSide: BorderSide(color: Colors.white.withOpacity(0.15)),
    ),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)),
  );
}

/// زر رئيسي متدرج
class PrimaryPillButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool busy;
  const PrimaryPillButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: const LinearGradient(
            colors: [Color(0xFF42A5F5), Color(0xFF1565C0)],
          ),
          boxShadow: [
            BoxShadow(
              color: DawadiyaColors.bright.withOpacity(0.5),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(30),
            onTap: enabled ? onPressed : null,
            child: Center(
              child: busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.4, color: Colors.white),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(label,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w800)),
                        const SizedBox(width: 10),
                        Icon(icon, color: Colors.white),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// زر صغير شفاف بشكل كبسولة (دخول الموظف / المسؤول)
class GlassChipButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  const GlassChipButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withOpacity(0.12),
      shape: StadiumBorder(
          side: BorderSide(color: Colors.white.withOpacity(0.35))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 18),
              const SizedBox(width: 6),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}

/// عنصر إعدادات (أيقونة + عنوان + وصف + عنصر جانبي)
class SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = danger ? DawadiyaColors.danger : DawadiyaColors.blue;
    return GlassCard(
      onTap: onTap,
      color: danger
          ? (DawadiyaTheme.isDark ? const Color(0xFF3A1D22) : const Color(0xFFFFEBEE))
          : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: danger ? DawadiyaColors.danger : DawadiyaColors.text)),
                if (subtitle != null)
                  Text(subtitle!,
                      style: TextStyle(
                          fontSize: 13,
                          color: danger
                              ? DawadiyaColors.danger.withOpacity(0.8)
                              : DawadiyaColors.muted)),
              ],
            ),
          ),
          trailing ??
              Icon(Icons.chevron_left,
                  color: danger ? DawadiyaColors.danger : DawadiyaColors.blue),
        ],
      ),
    );
  }
}

/// شريط التنقل السفلي بشكل زجاجي
class DawadiyaNavItem {
  final IconData icon;
  final String label;
  const DawadiyaNavItem(this.icon, this.label);
}

class DawadiyaBottomNav extends StatelessWidget {
  final List<DawadiyaNavItem> items;
  final int index;
  final ValueChanged<int> onChanged;
  const DawadiyaBottomNav({
    super.key,
    required this.items,
    required this.index,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: DawadiyaTheme.isDark
              ? const Color(0xF0162238)
              : Colors.white.withOpacity(0.95),
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(
              color: DawadiyaColors.navy.withOpacity(0.25),
              blurRadius: 18,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // موجة خفيفة تحت الشريط
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: SoftWavePainter(
                    color: (DawadiyaTheme.isDark ? DawadiyaColors.sky : const Color(0xFF1E88E5))
                        .withOpacity(0.08),
                  ),
                ),
              ),
            ),
            Row(
          children: [
            for (int i = 0; i < items.length; i++) ...[
              if (i > 0)
                Container(
                  width: 1,
                  height: 30,
                  color: (i == index || i - 1 == index)
                      ? Colors.transparent
                      : (DawadiyaTheme.isDark ? Colors.white24 : const Color(0xFFD3E3F5)),
                ),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => onChanged(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      gradient: i == index
                          ? const LinearGradient(
                              colors: [Color(0xFF1E88E5), Color(0xFF0D47A1)])
                          : null,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(items[i].icon,
                            color: i == index
                                ? Colors.white
                                : (DawadiyaTheme.isDark
                                    ? DawadiyaColors.sky
                                    : DawadiyaColors.deep)),
                        const SizedBox(height: 2),
                        FittedBox(
                          child: Text(
                            items[i].label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: i == index
                                  ? Colors.white
                                  : (DawadiyaTheme.isDark
                                      ? DawadiyaColors.sky
                                      : DawadiyaColors.deep),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
          ],
        ),
      ),
    );
  }
}

/// موجة ناعمة في أسفل المساحة (زينة)
class SoftWavePainter extends CustomPainter {
  final Color color;
  const SoftWavePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final w = size.width;
    final p = Path()
      ..moveTo(0, h * 0.72)
      ..quadraticBezierTo(w * 0.25, h * 0.52, w * 0.5, h * 0.70)
      ..quadraticBezierTo(w * 0.75, h * 0.88, w, h * 0.66)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant SoftWavePainter old) => old.color != color;
}
