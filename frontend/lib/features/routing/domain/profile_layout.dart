// Layout of the "Route Level Profile": a schematic of the route's vertical topology.
// Rows are ordered by relative level only. Heights are NOT metres and are never derived from layer/level values.
import 'levels.dart';
import 'models.dart';

class ProfileSpan {
  final int segmentIndex;
  final double x0, x1, m0, m1; // x in 0..1 (visual width), m = metres along route
  final bool isTransition;
  final Transition? transition;
  final int? row; // walking spans: row index (0 = lowest known level) or null = unknown level
  final int? rowFrom, rowTo; // transitions: connected rows (may be derived from neighbours when levels are unstated)
  final bool connectorLevelsStated; // transition rows came from stated levels (false => drawn as unverified)
  final LevelKind levelKind;
  final String type;
  ProfileSpan({
    required this.segmentIndex, required this.x0, required this.x1, required this.m0, required this.m1, required this.isTransition,
    this.transition, this.row, this.rowFrom, this.rowTo, this.connectorLevelsStated = true, required this.levelKind, required this.type,
  });
}

class ProfileLayout {
  final List<ProfileSpan> spans;
  final List<double> rowLevels; // ascending
  final bool hasUnknown;
  ProfileLayout(this.spans, this.rowLevels, this.hasUnknown);

  static const double minWalk = 0.06, minTransition = 0.11;

  factory ProfileLayout.build(JauntRoute r) {
    final total = r.distance <= 0 ? 1.0 : r.distance;
    final levels = r.levels;
    int? rowOf(double? l) => (l == null || !levels.contains(l)) ? null : levels.indexOf(l);

    final w = [for (final s in r.segments) s.transition != null ? (s.distance < total * minTransition ? total * minTransition : s.distance) : (s.distance < total * minWalk ? total * minWalk : s.distance)];
    final sum = w.fold<double>(0, (a, b) => a + b);
    var x = 0.0;
    final spans = <ProfileSpan>[];
    var unknown = false;
    for (var i = 0; i < r.segments.length; i++) {
      final s = r.segments[i];
      final x0 = x, x1 = x + w[i] / sum;
      x = x1;
      final t = s.transition;
      if (t != null) {
        final stated = t.levelsKnown;
        spans.add(ProfileSpan(
            segmentIndex: i, x0: x0, x1: x1, m0: s.startM, m1: s.endM, isTransition: true, transition: t,
            rowFrom: stated ? rowOf(t.fromLevel) : null, rowTo: stated ? rowOf(t.toLevel) : null, connectorLevelsStated: stated,
            levelKind: LevelKind.unknown, type: s.type));
      } else {
        final k = levelKindFor(level: s.startLevel, type: s.type, levelSource: s.levelSource);
        final known = s.levelSource == 'osm_tags' && s.startLevel != null;
        final row = known ? rowOf(s.startLevel) : null;
        if (row == null) unknown = true;
        spans.add(ProfileSpan(segmentIndex: i, x0: x0, x1: x1, m0: s.startM, m1: s.endM, isTransition: false, row: row, levelKind: k, type: s.type));
      }
    }
    // Transitions whose levels are not stated take their connector rows from the neighbouring walking spans.
    final out = <ProfileSpan>[];
    for (var i = 0; i < spans.length; i++) {
      final p = spans[i];
      if (!p.isTransition || (p.rowFrom != null && p.rowTo != null)) {
        out.add(p);
        continue;
      }
      int? prev, next;
      for (var a = i - 1; a >= 0; a--) {
        if (!spans[a].isTransition) { prev = spans[a].row; break; }
      }
      for (var b = i + 1; b < spans.length; b++) {
        if (!spans[b].isTransition) { next = spans[b].row; break; }
      }
      out.add(ProfileSpan(
          segmentIndex: p.segmentIndex, x0: p.x0, x1: p.x1, m0: p.m0, m1: p.m1, isTransition: true, transition: p.transition,
          rowFrom: p.rowFrom ?? prev, rowTo: p.rowTo ?? next, connectorLevelsStated: false, levelKind: LevelKind.unknown, type: p.type));
    }
    return ProfileLayout(out, levels, unknown);
  }

  /// Horizontal position (0..1) for a distance along the route (for the "you are here" marker).
  double xAt(double meters) {
    if (spans.isEmpty) return 0;
    for (final s in spans) {
      if (meters <= s.m1 || identical(s, spans.last)) {
        final len = s.m1 - s.m0;
        final t = len <= 0 ? 0.0 : ((meters - s.m0) / len).clamp(0.0, 1.0);
        return s.x0 + (s.x1 - s.x0) * t;
      }
    }
    return spans.last.x1;
  }
}

/// Derived comparison facts between two routes (all from API values).
class RouteComparison {
  final double distanceDifferenceM; // aware - standard
  final int durationDifferenceS;
  final Map<String, int> standardTransitions, awareTransitions;
  RouteComparison(this.distanceDifferenceM, this.durationDifferenceS, this.standardTransitions, this.awareTransitions);

  static Map<String, int> _count(JauntRoute r) {
    final m = <String, int>{};
    for (final t in r.transitions) {
      m[t.kind] = (m[t.kind] ?? 0) + 1;
    }
    return m;
  }

  factory RouteComparison.of(JauntRoute standard, JauntRoute aware) =>
      RouteComparison(aware.distance - standard.distance, aware.durationS - standard.durationS, _count(standard), _count(aware));
}
