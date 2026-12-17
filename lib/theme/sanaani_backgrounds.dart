// خلفيات صنعانية جاهزة لبطاقة العميل (مرسومة بالكود — لا تحتاج صوراً)
// + عنصر يعرض خلفية العميل: صورة من الجوال أو خلفية جاهزة.

import '../platform/platform_utils.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

class SanaaniPreset {
  final String id;
  final String label;
  final String emoji;
  const SanaaniPreset(this.id, this.label, this.emoji);
}

const List<SanaaniPreset> kSanaaniPresets = [
  SanaaniPreset('old_city', 'صنعاء القديمة', '🏘️'),
  SanaaniPreset('qamariya', 'القمرية', '🌈'),
  SanaaniPreset('coffee', 'البن اليمني', '☕'),
  SanaaniPreset('terraces', 'المدرجات', '⛰️'),
  SanaaniPreset('water', 'قطرة الماء', '💧'),
];

/// يرسم خلفية العميل: صورة من الجوال، أو خلفية صنعانية، أو التدرج الافتراضي.
class ProfileBackground extends StatelessWidget {
  final String imagePath;
  final String presetId;
  final Widget? child;
  final BorderRadius borderRadius;
  const ProfileBackground({
    super.key,
    this.imagePath = '',
    this.presetId = '',
    this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(22)),
  });

  @override
  Widget build(BuildContext context) {
    Widget bg;
    if (fileExists(imagePath)) {
      bg = Image.file(File(imagePath), fit: BoxFit.cover);
    } else if (presetId.isNotEmpty) {
      bg = CustomPaint(painter: SanaaniPainter(presetId));
    } else {
      bg = const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0A2A66), Color(0xFF1E88E5)],
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: borderRadius,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(child: bg),
          // تظليل خفيف ليبقى الاسم واضحاً فوق أي خلفية
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.05),
                    Colors.black.withOpacity(0.45),
                  ],
                ),
              ),
            ),
          ),
          if (child != null) child!,
        ],
      ),
    );
  }
}

class SanaaniPainter extends CustomPainter {
  final String presetId;
  SanaaniPainter(this.presetId);

  @override
  void paint(Canvas canvas, Size size) {
    switch (presetId) {
      case 'old_city':
        _oldCity(canvas, size);
        break;
      case 'qamariya':
        _qamariya(canvas, size);
        break;
      case 'coffee':
        _coffee(canvas, size);
        break;
      case 'terraces':
        _terraces(canvas, size);
        break;
      default:
        _water(canvas, size);
    }
  }

  void _sky(Canvas c, Size s, List<Color> colors) {
    c.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ).createShader(Offset.zero & s),
    );
  }

  // بيوت صنعاء القديمة: أبراج طينية بزخارف بيضاء ونوافذ قمرية
  void _oldCity(Canvas c, Size s) {
    _sky(c, s, const [Color(0xFFFFB74D), Color(0xFFFF8A65), Color(0xFF6D4C41)]);
    final rnd = math.Random(3);
    final brown = [const Color(0xFF8D6E63), const Color(0xFF795548), const Color(0xFFA1887F)];
    double x = -10;
    while (x < s.width) {
      final w = s.width * (0.12 + rnd.nextDouble() * 0.08);
      final h = s.height * (0.45 + rnd.nextDouble() * 0.45);
      final r = Rect.fromLTWH(x, s.height - h, w, h);
      c.drawRect(r, Paint()..color = brown[rnd.nextInt(brown.length)]);
      final white = Paint()..color = Colors.white.withOpacity(0.9);
      // أشرطة الزخرفة البيضاء
      for (double y = r.top + 10; y < r.bottom - 6; y += 22) {
        c.drawRect(Rect.fromLTWH(r.left, y, w, 2.2), white);
        // نوافذ
        final ww = w * 0.22;
        for (double wx = r.left + w * 0.14; wx < r.right - ww; wx += w * 0.36) {
          final win = Rect.fromLTWH(wx, y + 5, ww, 11);
          c.drawRect(win, Paint()..color = const Color(0xFF3E2723));
          c.drawArc(Rect.fromLTWH(wx, y - 1, ww, ww), math.pi, math.pi, true,
              Paint()..color = Colors.primaries[rnd.nextInt(Colors.primaries.length)].withOpacity(0.9));
          c.drawRect(win.inflate(1.2), white..style = PaintingStyle.stroke..strokeWidth = 1.2);
          white.style = PaintingStyle.fill;
        }
      }
      x += w - 2;
    }
  }

  // القمرية: نصف دائرة زجاج ملون
  void _qamariya(Canvas c, Size s) {
    _sky(c, s, const [Color(0xFF1A237E), Color(0xFF283593)]);
    final center = Offset(s.width / 2, s.height * 0.95);
    final radius = math.min(s.width * 0.48, s.height * 0.9);
    final colors = [
      const Color(0xFFE53935), const Color(0xFFFDD835), const Color(0xFF43A047),
      const Color(0xFF1E88E5), const Color(0xFF8E24AA), const Color(0xFFFB8C00),
    ];
    const segments = 12;
    for (int ring = 3; ring >= 1; ring--) {
      final r = radius * ring / 3;
      for (int i = 0; i < segments; i++) {
        final start = math.pi + i * math.pi / segments;
        c.drawArc(Rect.fromCircle(center: center, radius: r), start,
            math.pi / segments, true,
            Paint()..color = colors[(i + ring) % colors.length].withOpacity(0.85));
        c.drawArc(Rect.fromCircle(center: center, radius: r), start,
            math.pi / segments, true,
            Paint()
              ..color = Colors.white
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.4);
      }
    }
  }

  // فنجان البن اليمني مع البخار والحبوب
  void _coffee(Canvas c, Size s) {
    _sky(c, s, const [Color(0xFF4E342E), Color(0xFF3E2723)]);
    final bean = Paint()..color = const Color(0xFF795548);
    final rnd = math.Random(5);
    for (int i = 0; i < 26; i++) {
      final o = Offset(rnd.nextDouble() * s.width, rnd.nextDouble() * s.height);
      c.save();
      c.translate(o.dx, o.dy);
      c.rotate(rnd.nextDouble() * math.pi);
      c.drawOval(const Rect.fromLTWH(-7, -4.5, 14, 9), bean);
      c.drawLine(const Offset(-5, 0), const Offset(5, 0),
          Paint()..color = const Color(0xFF3E2723)..strokeWidth = 1.2);
      c.restore();
    }
    final cupW = s.width * 0.22;
    final cupRect = Rect.fromCenter(
        center: Offset(s.width * 0.78, s.height * 0.62), width: cupW, height: cupW * 0.7);
    c.drawRRect(
        RRect.fromRectAndCorners(cupRect,
            bottomLeft: const Radius.circular(30), bottomRight: const Radius.circular(30)),
        Paint()..color = const Color(0xFFFFF8E1));
    c.drawRect(Rect.fromLTWH(cupRect.left, cupRect.top, cupRect.width, 6),
        Paint()..color = const Color(0xFF6D4C41));
    final steam = Paint()
      ..color = Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 3; i++) {
      final x = cupRect.left + cupRect.width * (0.25 + i * 0.25);
      final p = Path()..moveTo(x, cupRect.top - 6);
      p.cubicTo(x - 10, cupRect.top - 22, x + 10, cupRect.top - 34, x, cupRect.top - 50);
      c.drawPath(p, steam);
    }
  }

  // المدرجات الزراعية في الجبال
  void _terraces(Canvas c, Size s) {
    _sky(c, s, const [Color(0xFF81D4FA), Color(0xFFE1F5FE)]);
    final greens = [
      const Color(0xFF2E7D32), const Color(0xFF388E3C), const Color(0xFF43A047),
      const Color(0xFF66BB6A), const Color(0xFF81C784),
    ];
    for (int i = 0; i < greens.length; i++) {
      final baseY = s.height * (0.35 + i * 0.14);
      final p = Path()..moveTo(0, baseY);
      for (double x = 0; x <= s.width; x += s.width / 8) {
        p.lineTo(x, baseY + math.sin(x / s.width * math.pi * 2 + i) * 8);
      }
      p
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close();
      c.drawPath(p, Paint()..color = greens[i]);
      c.drawPath(
          p,
          Paint()
            ..color = const Color(0xFFD7CCC8)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }
  }

  // قطرة ماء وأمواج
  void _water(Canvas c, Size s) {
    _sky(c, s, const [Color(0xFF0D47A1), Color(0xFF42A5F5)]);
    for (int i = 0; i < 3; i++) {
      final y = s.height * (0.6 + i * 0.13);
      final p = Path()..moveTo(0, y);
      for (double x = 0; x <= s.width; x += 6) {
        p.lineTo(x, y + math.sin(x / s.width * math.pi * 3 + i) * 7);
      }
      p
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close();
      c.drawPath(p, Paint()..color = Colors.white.withOpacity(0.12 + i * 0.08));
    }
  }

  @override
  bool shouldRepaint(covariant SanaaniPainter old) => old.presetId != presetId;
}
