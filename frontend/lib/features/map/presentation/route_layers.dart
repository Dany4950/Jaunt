import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import '../../../core/theme.dart';
import '../../routing/domain/levels.dart';
import '../../routing/domain/models.dart';
import '../../routing/domain/nav_action.dart';

/// Map layers built ONLY from backend segment/level metadata. A segment whose level is not stated by the data is drawn grey + dashed ("unknown").
/// Ground sits under elevated: ground is wider, elevated is narrower with a white casing so overlapping paths stay readable.
List<Polyline> routePolylines(JauntRoute r, {required bool selected, double? viewLevel}) {
  final out = <Polyline>[];
  int order(Segment s) {
    if (s.transition != null) return 3;
    final k = levelKindFor(level: s.startLevel, type: s.type, levelSource: s.levelSource);
    return switch (k) { LevelKind.underground => 0, LevelKind.ground => 1, LevelKind.unknown => 1, LevelKind.elevated => 2 };
  }

  final segs = [...r.segments]..sort((a, b) => order(a).compareTo(order(b)));
  for (final s in segs) {
    final t = s.transition;
    var op = selected ? 1.0 : .35;
    final scale = selected ? 1.0 : .6;
    if (t != null) {
      if (t.kind == 'elevator' || s.geometry.length < 2) continue; // elevator is a marker, not a line
      final verified = t.status == VerificationStatus.verified;
      final color = (verified ? JColors.forTransition(t.kind) : JColors.warn).withOpacity(op);
      out.add(verified
          ? Polyline(points: s.geometry, strokeWidth: 9 * scale, color: color, borderStrokeWidth: selected ? 2 : 0, borderColor: Colors.white)
          : Polyline(
              points: s.geometry,
              strokeWidth: 9 * scale,
              color: color,
              borderStrokeWidth: selected ? 2 : 0,
              borderColor: Colors.white,
              pattern: StrokePattern.dashed(segments: const [10, 7])));
      continue;
    }
    final k = levelKindFor(level: s.startLevel, type: s.type, levelSource: s.levelSource);
    if (viewLevel != null && !(k != LevelKind.unknown && s.startLevel == viewLevel)) op *= .22;
    final color = JColors.forLevelKind(k).withOpacity(op);
    final width = (k == LevelKind.elevated ? 5.0 : 7.0) * scale;
    final casing = k == LevelKind.elevated && selected ? 1.5 : 0.0;
    out.add(k == LevelKind.unknown
        ? Polyline(points: s.geometry, strokeWidth: width, color: color, pattern: StrokePattern.dashed(segments: const [8, 8]))
        : Polyline(points: s.geometry, strokeWidth: width, color: color, borderStrokeWidth: casing, borderColor: Colors.white));
  }
  return out;
}

/// Faint overlay of the real OSM network, coloured by level kind and faded when another level is selected.
List<Polyline> networkPolylines(List<GraphEdge> edges, {double? viewLevel}) {
  int order(GraphEdge e) => e.vertical ? 3 : (e.level != null && e.level! > 0 ? 2 : (e.level != null && e.level! < 0 ? 0 : 1));
  final sorted = [...edges]..sort((a, b) => order(a).compareTo(order(b)));
  return [
    for (final e in sorted)
      if (e.vertical)
        Polyline(points: e.points, strokeWidth: 3, color: JColors.stairs.withOpacity(viewLevel == null || e.fromLevel == viewLevel || e.toLevel == viewLevel ? .8 : .2))
      else
        Polyline(
          points: e.points,
          strokeWidth: 2.2,
          color: JColors.forLevelKind(levelKindFor(level: e.level, levelSource: e.level == null ? null : 'osm_tags'))
              .withOpacity(viewLevel == null ? .5 : (e.level == viewLevel ? .75 : .1)),
        ),
  ];
}

/// Marker for a stair complex / elevator. Orange ring + "!" means the connection is real but its metadata is not fully verified.
class TransitionMarker extends StatelessWidget {
  final Transition t;
  final bool faded;
  const TransitionMarker(this.t, {super.key, this.faded = false});

  @override
  Widget build(BuildContext context) {
    final verified = t.status == VerificationStatus.verified;
    final c = JColors.forTransition(t.kind);
    final icon = switch (t.kind) { 'elevator' => Icons.elevator, 'ramp' => Icons.trending_up, _ => Icons.stairs };
    return Semantics(
      button: true,
      label: '${kindTitle(t.kind).toLowerCase()}, ${statusLabel(t.status).toLowerCase()}. Double tap for details',
      child: Opacity(
        opacity: faded ? .3 : 1,
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: verified ? Colors.white : JColors.warn, width: 3), boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)]),
            child: Icon(icon, size: 18, color: Colors.white),
          ),
          if (!verified)
            Positioned(
              right: -4,
              top: -4,
              child: Container(
                width: 15,
                height: 15,
                decoration: const BoxDecoration(color: JColors.warn, shape: BoxShape.circle),
                child: const Center(child: Text('!', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900, height: 1))),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Tappable markers (48 px touch targets). Markers not touching the selected level are faded but stay tappable.
List<Marker> transitionMarkers(List<Transition> ts, {double? viewLevel, bool dim = false, required void Function(Transition) onTap}) => [
      for (final t in ts)
        if (t.at != null)
          Marker(
            point: t.at!,
            width: 48,
            height: 48,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(t),
              child: Center(child: TransitionMarker(t, faded: dim || (viewLevel != null && !t.touchesLevel(viewLevel)))),
            ),
          ),
    ];
