import 'package:flutter/material.dart';
import 'theme.dart';

/// Route that steps up one level, ending at a destination dot. Same geometry as assets/jaunt_logo.svg.
class JauntLogo extends StatelessWidget {
  final double size;
  final bool onDark;   // false: ink tile on light bg, true: mint tile outline on dark bg
  const JauntLogo({super.key, this.size = 40, this.onDark = false});
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _P(onDark));
}

class _P extends CustomPainter {
  final bool onDark;
  _P(this.onDark);
  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 96;
    c.drawRRect(RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(22 * k)),
        Paint()..color = onDark ? const Color(0xFF1B2B45) : JColors.ink);
    final p = Path()..moveTo(16 * k, 66 * k)..lineTo(38 * k, 66 * k)..lineTo(38 * k, 46 * k)..lineTo(58 * k, 46 * k)..lineTo(58 * k, 30 * k)..lineTo(80 * k, 30 * k);
    c.drawPath(p, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 9 * k..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
    c.drawCircle(Offset(80 * k, 30 * k), 7 * k, Paint()..color = JColors.mint);
  }
  @override
  bool shouldRepaint(_P o) => o.onDark != onDark;
}
