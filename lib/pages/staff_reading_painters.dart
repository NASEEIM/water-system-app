part of 'staff_reading_screen.dart';

// رسومات شاشة القراءة: الخلفية، الموجات، والعداد المتحرك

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
