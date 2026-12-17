import 'package:flutter/material.dart';
import '../../../core/theme.dart';
import '../../routing/domain/levels.dart';
import '../../routing/domain/models.dart';
import '../../routing/domain/profile_layout.dart';

/// "Route Level Profile": a 2D schematic of the route's vertical TOPOLOGY.
/// Rows are ordered by relative level only. It is not a measurement: nothing here is metres, heights or exact elevation.
class RouteLevelProfile extends StatefulWidget {
  final JauntRoute route;
  final double? progressMeters; // "you are here" (live navigation or preview)
  final bool initiallyExpanded;
  const RouteLevelProfile({super.key, required this.route, this.progressMeters, this.initiallyExpanded = false});

  @override
  State<RouteLevelProfile> createState() => _RouteLevelProfileState();
}

class _RouteLevelProfileState extends State<RouteLevelProfile> {
  late bool expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final layout = ProfileLayout.build(widget.route);
    final tt = Theme.of(context).textTheme;
    return Semantics(
      label: 'Route level profile: ${_describe(widget.route)}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Route Level Profile', style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
          const Spacer(),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: expanded ? 'Collapse profile' : 'Expand profile',
            icon: Icon(expanded ? Icons.unfold_less : Icons.unfold_more),
            onPressed: () => setState(() => expanded = !expanded),
          ),
        ]),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: expanded ? 210 : 104,
            width: double.infinity,
            child: CustomPaint(
              painter: _ProfilePainter(layout, widget.route, widget.progressMeters, expanded, Theme.of(context).colorScheme.onSurface),
            ),
          ),
        ),
        Text('Relative levels from OSM tags, not measured height.${layout.hasUnknown ? ' Grey dashed = level not stated.' : ''}', style: tt.labelSmall),
      ]),
    );
  }

  String _describe(JauntRoute r) {
    final parts = <String>[];
    for (final s in r.segments) {
      final t = s.transition;
      parts.add(t != null ? '${t.kind} ${t.direction ?? 'direction unknown'}' : levelLabel(s.startLevel));
    }
    return parts.join(', then ');
  }
}

class _ProfilePainter extends CustomPainter {
  final ProfileLayout layout;
  final JauntRoute route;
  final double? progressM;
  final bool expanded;
  final Color fg;
  _ProfilePainter(this.layout, this.route, this.progressM, this.expanded, this.fg);

  static const double left = 52, right = 10, top = 16, bottom = 18;

  @override
  void paint(Canvas c, Size s) {
    final rows = layout.rowLevels.length + (layout.hasUnknown ? 1 : 0);
    if (rows == 0 || layout.spans.isEmpty) return;
    final h = s.height - top - bottom, w = s.width - left - right;
    double yFor(int? row) {
      final slot = row == null ? layout.rowLevels.length : layout.rowLevels.length - 1 - row; // highest level at the top, unknown last
      return top + (rows == 1 ? h / 2 : slot * h / (rows - 1));
    }

    double xFor(double f) => left + w * f;

    // guides + axis labels
    final guide = Paint()
      ..color = fg.withOpacity(.1)
      ..strokeWidth = 1;
    for (var i = 0; i < layout.rowLevels.length; i++) {
      final y = yFor(i);
      c.drawLine(Offset(left, y), Offset(s.width - right, y), guide);
      _text(c, levelChip(layout.rowLevels[i]), Offset(2, y - 7), 11, fg.withOpacity(.8), bold: true);
    }
    if (layout.hasUnknown) {
      final y = yFor(null);
      _dashed(c, Offset(left, y), Offset(s.width - right, y), guide);
      _text(c, 'unknown', Offset(2, y - 7), 10, JColors.unknown);
    }

    for (final sp in layout.spans) {
      if (!sp.isTransition) {
        final y = yFor(sp.row);
        final col = JColors.forLevelKind(sp.levelKind);
        final p = Paint()
          ..color = col
          ..strokeWidth = sp.levelKind == LevelKind.elevated ? 5 : 6
          ..strokeCap = StrokeCap.round;
        if (sp.levelKind == LevelKind.unknown || sp.row == null) {
          _dashed(c, Offset(xFor(sp.x0), y), Offset(xFor(sp.x1), y), p..color = JColors.unknown);
        } else {
          c.drawLine(Offset(xFor(sp.x0), y), Offset(xFor(sp.x1), y), p);
        }
        continue;
      }
      final t = sp.transition!;
      final verified = t.status == VerificationStatus.verified && sp.connectorLevelsStated;
      final col = verified ? JColors.forTransition(t.kind) : JColors.warn;
      final yA = yFor(sp.rowFrom), yB = yFor(sp.rowTo);
      final x0 = xFor(sp.x0), x1 = xFor(sp.x1), xm = (x0 + x1) / 2;
      final p = Paint()
        ..color = col
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      if (t.kind == 'elevator') {
        final line = Offset(xm, yA);
        if (verified) {
          c.drawLine(line, Offset(xm, yB), p);
        } else {
          _dashed(c, line, Offset(xm, yB), p);
        }
        _icon(c, Icons.elevator, Offset(xm, (yA + yB) / 2), 16, col);
      } else {
        final path = Path()..moveTo(x0, yA);
        const n = 4; // schematic steps (count is NOT the real step count)
        for (var i = 1; i <= n; i++) {
          final xi = x0 + (x1 - x0) * i / n;
          final yi = yA + (yB - yA) * i / n;
          path.lineTo(xi, yA + (yB - yA) * (i - 1) / n); // tread at the previous height
          path.lineTo(xi, yi); // riser
        }
        if (verified) {
          c.drawPath(path, p);
        } else {
          c.drawPath(path, p..strokeWidth = 4);
          _text(c, '?', Offset(xm - 3, (yA + yB) / 2 - 20), 14, JColors.warn, bold: true);
        }
      }
      // direction arrow only when the data states a direction
      if (t.direction == 'up' || t.direction == 'down') {
        _icon(c, t.direction == 'up' ? Icons.arrow_upward : Icons.arrow_downward, Offset(xm + (t.kind == 'elevator' ? 12 : 0), (yA + yB) / 2), 12, col);
      }
      if (expanded) {
        final label = t.kind == 'elevator' ? 'ELEVATOR' : (t.direction == 'up' ? 'STAIRS UP' : t.direction == 'down' ? 'STAIRS DOWN' : 'STAIRS ?');
        _text(c, label, Offset(xm - 24, (yA < yB ? yA : yB) - 14), 9, col, bold: true);
      }
    }

    // start / destination
    final first = layout.spans.first, last = layout.spans.last;
    double edgeY(ProfileSpan sp, bool start) => yFor(sp.isTransition ? (start ? sp.rowFrom : sp.rowTo) : sp.row);
    c.drawCircle(Offset(xFor(first.x0), edgeY(first, true)), 6, Paint()..color = fg);
    c.drawCircle(Offset(xFor(last.x1), edgeY(last, false)), 7, Paint()..color = JColors.mint);
    c.drawCircle(Offset(xFor(last.x1), edgeY(last, false)), 7, Paint()
      ..color = fg
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5);

    // current position
    final pm = progressM;
    if (pm != null) {
      final x = xFor(layout.xAt(pm));
      c.drawLine(Offset(x, top - 8), Offset(x, s.height - bottom + 4), Paint()
        ..color = JColors.mint
        ..strokeWidth = 2);
      final sp = layout.spans.firstWhere((q) => pm <= q.m1, orElse: () => last);
      final y = sp.isTransition ? (yFor(sp.rowFrom) + yFor(sp.rowTo)) / 2 : yFor(sp.row);
      c.drawCircle(Offset(x, y), 7, Paint()..color = Colors.white);
      c.drawCircle(Offset(x, y), 5, Paint()..color = JColors.mint);
      _text(c, 'You', Offset(x - 9, top - 16), 10, fg, bold: true);
    }
  }

  void _dashed(Canvas c, Offset a, Offset b, Paint p) {
    final len = (b - a).distance;
    if (len == 0) return;
    final d = (b - a) / len;
    for (var t = 0.0; t < len; t += 12) {
      c.drawLine(a + d * t, a + d * (t + 7 > len ? len : t + 7), p);
    }
  }

  void _text(Canvas c, String t, Offset o, double size, Color color, {bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(fontSize: size, color: color, fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, o);
  }

  void _icon(Canvas c, IconData icon, Offset center, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(text: String.fromCharCode(icon.codePoint), style: TextStyle(fontSize: size, fontFamily: icon.fontFamily, package: icon.fontPackage, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_ProfilePainter o) => o.route != route || o.progressM != progressM || o.expanded != expanded || o.fg != fg;
}
