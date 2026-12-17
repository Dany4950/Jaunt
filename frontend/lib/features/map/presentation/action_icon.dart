import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme.dart';
import '../../routing/domain/nav_action.dart';

Color actionColor(NavActionKind k) => switch (k) {
      NavActionKind.walk => JColors.ground,
      NavActionKind.stairsUp || NavActionKind.stairsDown => JColors.stairs,
      NavActionKind.ramp => JColors.ramp,
      NavActionKind.elevator => JColors.elevator,
      NavActionKind.elevatedWalkway => JColors.elevated,
      NavActionKind.underground => JColors.underground,
      NavActionKind.unknownTransition => JColors.warn,
      NavActionKind.levelReached => JColors.elevated,
      NavActionKind.arrive => JColors.ground,
    };

/// The single icon vocabulary used by map markers, the instruction card, the level profile, comparison and transition cards.
/// Shape + badge carry the meaning (stairs + arrow up/down, elevator cab, deck, tunnel, warning); colour only reinforces it.
class ActionIcon extends StatelessWidget {
  final NavActionKind kind;
  final double size;
  final Color? color;
  final bool unverified;
  const ActionIcon(this.kind, {super.key, this.size = 28, this.color, this.unverified = false});

  @override
  Widget build(BuildContext context) {
    final c = color ?? actionColor(kind);
    final Widget icon = switch (kind) {
      NavActionKind.walk => Icon(Icons.directions_walk, size: size, color: c),
      NavActionKind.stairsUp => _badged(Icons.stairs, Icons.arrow_upward, c),
      NavActionKind.stairsDown => _badged(Icons.stairs, Icons.arrow_downward, c),
      NavActionKind.ramp => Icon(Icons.trending_up, size: size, color: c),
      NavActionKind.elevator => Icon(Icons.elevator, size: size, color: c),
      NavActionKind.elevatedWalkway => CustomPaint(size: Size.square(size), painter: _DeckPainter(c, false)),
      NavActionKind.underground => CustomPaint(size: Size.square(size), painter: _DeckPainter(c, true)),
      NavActionKind.unknownTransition => Icon(Icons.warning_amber_rounded, size: size, color: c),
      NavActionKind.levelReached => Icon(Icons.check_circle, size: size, color: c),
      NavActionKind.arrive => Icon(Icons.flag, size: size, color: c),
    };
    if (!unverified || kind == NavActionKind.unknownTransition) return SizedBox(width: size, height: size, child: icon);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(child: icon),
        Positioned(left: -size * .12, bottom: -size * .12, child: Icon(Icons.warning_amber_rounded, size: size * .42, color: JColors.warn)),
      ]),
    );
  }

  Widget _badged(IconData main, IconData badge, Color c) => SizedBox(
        width: size,
        height: size,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: Icon(main, size: size * .88, color: c)),
          Positioned(
            right: -size * .08,
            top: -size * .08,
            child: Container(
              decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: c, width: 1.2)),
              child: Icon(badge, size: size * .36, color: c),
            ),
          ),
        ]),
      );
}

/// Walker on a raised deck (elevated walkway) or inside an arch below a dashed ground line (underground path).
class _DeckPainter extends CustomPainter {
  final Color color;
  final bool underground;
  _DeckPainter(this.color, this.underground);

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * .09
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = color;
    if (!underground) {
      c.drawLine(Offset(w * .08, h * .5), Offset(w * .92, h * .5), p);
      final legs = Paint()
        ..color = color.withOpacity(.55)
        ..strokeWidth = w * .07
        ..strokeCap = StrokeCap.round;
      c.drawLine(Offset(w * .25, h * .5), Offset(w * .25, h * .9), legs);
      c.drawLine(Offset(w * .75, h * .5), Offset(w * .75, h * .9), legs);
      c.drawCircle(Offset(w * .5, h * .2), w * .09, fill);
      c.drawLine(Offset(w * .5, h * .31), Offset(w * .5, h * .46), p);
    } else {
      final dash = Paint()
        ..color = color.withOpacity(.5)
        ..strokeWidth = w * .06;
      for (var x = w * .08; x < w * .9; x += w * .2) {
        c.drawLine(Offset(x, h * .18), Offset(x + w * .11, h * .18), dash);
      }
      c.drawArc(Rect.fromLTWH(w * .12, h * .3, w * .76, h * .8), math.pi, math.pi, false, p);
      c.drawLine(Offset(w * .08, h * .9), Offset(w * .92, h * .9), p);
      c.drawCircle(Offset(w * .5, h * .56), w * .09, fill);
      c.drawLine(Offset(w * .5, h * .66), Offset(w * .5, h * .8), p);
    }
  }

  @override
  bool shouldRepaint(_DeckPainter o) => o.color != color || o.underground != underground;
}
