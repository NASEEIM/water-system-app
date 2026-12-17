part of 'assistant_screen.dart';

// رسومات المساعد: الروبوت، نقاط الكتابة، الخلفية

/// روبوت أزرق مرسوم بالكود (بدون صور)
class _RobotAvatar extends StatelessWidget {
  const _RobotAvatar({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            colors: [Color(0xFFE3F2FD), Color(0xFF90CAF9)],
            radius: 0.9,
          ),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(color: const Color(0xFF0A2A66).withOpacity(0.25), blurRadius: 8)
          ],
        ),
        child: CustomPaint(painter: _RobotPainter()),
      );
}

class _RobotPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final white = Paint()..color = Colors.white;
    final blue = Paint()..color = const Color(0xFF1E88E5);
    final navy = Paint()..color = const Color(0xFF0A2A66);
    final glow = Paint()..color = const Color(0xFF4FC3F7);

    // الجسم
    final body = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(w * .5, h * .86), width: w * .52, height: h * .3),
        Radius.circular(w * .14));
    canvas.drawRRect(body, white);
    canvas.drawCircle(Offset(w * .5, h * .82), w * .045, blue);

    // الأذنين
    for (final x in [w * .2, w * .8]) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(x, h * .46), width: w * .1, height: h * .18),
              Radius.circular(w * .05)),
          blue);
    }
    // الهوائي
    canvas.drawRect(
        Rect.fromCenter(center: Offset(w * .5, h * .17), width: w * .035, height: h * .1), blue);
    canvas.drawCircle(Offset(w * .5, h * .11), w * .05, blue);

    // الرأس
    final head = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(w * .5, h * .46), width: w * .58, height: h * .42),
        Radius.circular(w * .17));
    canvas.drawRRect(head, white);
    canvas.drawRRect(
        head,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .02
          ..color = const Color(0xFFBBDEFB));
    // الشاشة
    final visor = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(w * .5, h * .47), width: w * .44, height: h * .25),
        Radius.circular(w * .1));
    canvas.drawRRect(visor, navy);
    // العيون
    canvas.drawCircle(Offset(w * .4, h * .46), w * .055, glow);
    canvas.drawCircle(Offset(w * .6, h * .46), w * .055, glow);
    // الابتسامة
    canvas.drawArc(
        Rect.fromCenter(center: Offset(w * .5, h * .5), width: w * .14, height: h * .08),
        0.3,
        2.5,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .018
          ..strokeCap = StrokeCap.round
          ..color = glow.color);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// ثلاث نقاط تتحرك وهو يكتب
class _TypingDots extends StatefulWidget {
  const _TypingDots();
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Builder(builder: (_) {
                final t = (_c.value - i * 0.18) % 1.0;
                final up = math.sin(t * math.pi).clamp(0.0, 1.0);
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  width: 7,
                  height: 7,
                  transform: Matrix4.translationValues(0, -4 * up, 0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color.lerp(const Color(0xFF90CAF9), const Color(0xFF1565C0), up),
                  ),
                );
              }),
          ],
        ),
      );
}

/// الرأس ينتهي بموجة
class _WaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final p = Path()..lineTo(0, size.height - 26);
    p.quadraticBezierTo(size.width * .25, size.height, size.width * .5, size.height - 16);
    p.quadraticBezierTo(size.width * .75, size.height - 34, size.width, size.height - 12);
    p.lineTo(size.width, 0);
    p.close();
    return p;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// خلفية فاتحة بموج وفقاعات خفيفة
class _SoftBackground extends StatelessWidget {
  const _SoftBackground();
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _SoftBgPainter());
}

class _SoftBgPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF4F9FF), Color(0xFFE3EFFC), Color(0xFFD6E8FA)],
          ).createShader(rect));
    final wave = Paint()..color = const Color(0xFFBBDAF7).withOpacity(0.45);
    final p = Path()..moveTo(0, size.height * .9);
    p.quadraticBezierTo(size.width * .3, size.height * .84, size.width * .55, size.height * .9);
    p.quadraticBezierTo(size.width * .8, size.height * .96, size.width, size.height * .88);
    p
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(p, wave);
    final bubble = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xFF90CAF9).withOpacity(0.35);
    const spots = [
      [0.08, 0.30, 7.0], [0.92, 0.42, 5.0], [0.15, 0.62, 4.0],
      [0.85, 0.70, 8.0], [0.5, 0.55, 3.0], [0.7, 0.25, 4.0],
    ];
    for (final s in spots) {
      canvas.drawCircle(Offset(size.width * s[0], size.height * s[1]), s[2], bubble);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
