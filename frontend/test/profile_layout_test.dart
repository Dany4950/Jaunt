import 'package:flutter_test/flutter_test.dart';
import 'package:jaunt/features/routing/domain/levels.dart';
import 'package:jaunt/features/routing/domain/profile_layout.dart';
import 'package:jaunt/features/routing/domain/route_geometry.dart';
import 'helpers.dart';

void main() {
  final c = compareFixture('compare_step_free');

  group('Route Level Profile layout', () {
    test('one span per route segment; widths fill 0..1 exactly', () {
      final l = ProfileLayout.build(c.standard!);
      expect(l.spans.length, equals(c.standard!.segments.length));
      expect(l.spans.first.x0, closeTo(0, 1e-9));
      expect(l.spans.last.x1, closeTo(1, 1e-9));
      for (var i = 1; i < l.spans.length; i++) {
        expect(l.spans[i].x0, closeTo(l.spans[i - 1].x1, 1e-9));
      }
    });

    test('rows are the route\'s own levels in relative order (no metres, no assumed Ground/L1/L2)', () {
      final l = ProfileLayout.build(c.standard!);
      expect(l.rowLevels, equals([0.0, 2.0]));
      final stair = l.spans.firstWhere((s) => s.isTransition);
      expect(stair.rowFrom, equals(0));
      expect(stair.rowTo, equals(1)); // row index of Level 2 among the route's levels, not "2 metres"
      expect(stair.connectorLevelsStated, isTrue);
    });

    test('elevator route lays out its own level set (includes -1) with an elevator connector', () {
      final r = c.aware!;
      final l = ProfileLayout.build(r);
      expect(l.rowLevels.contains(-1.0), isTrue);
      final e = l.spans.firstWhere((s) => s.isTransition);
      expect(e.transition!.kind, equals('elevator'));
      expect(e.rowFrom != null && e.rowTo != null, isTrue);
      expect(e.rowTo! > e.rowFrom!, isTrue);
    });

    test('transitions are always visible (minimum width) even when metres are tiny', () {
      final l = ProfileLayout.build(c.aware!);
      for (final s in l.spans.where((s) => s.isTransition)) {
        expect(s.x1 - s.x0, greaterThan(0.05));
      }
    });

    test('"you are here" marker maps distance to x monotonically', () {
      final r = c.aware!;
      final l = ProfileLayout.build(r);
      expect(l.xAt(0), closeTo(0, 1e-9));
      expect(l.xAt(r.distance), closeTo(1, 1e-6));
      var prev = -1.0;
      for (var m = 0.0; m <= r.distance; m += r.distance / 25) {
        final x = l.xAt(m);
        expect(x >= prev, isTrue);
        prev = x;
      }
    });

    test('segments with carried/unknown level are placed in the unknown row, not guessed', () {
      final l = ProfileLayout.build(c.aware!);
      for (final s in l.spans.where((s) => !s.isTransition && s.row == null)) {
        expect(s.levelKind == LevelKind.ground || s.levelKind == LevelKind.elevated, isFalse, reason: 'unknown-level span styled as known');
      }
    });
  });

  group('comparison facts', () {
    test('difference is computed from API distances only', () {
      final cmp = RouteComparison.of(c.standard!, c.aware!);
      expect(cmp.distanceDifferenceM, closeTo(c.aware!.distance - c.standard!.distance, 1e-9));
      expect(cmp.standardTransitions['steps'], equals(1));
      expect(cmp.awareTransitions['elevator'], equals(1));
      expect(cmp.awareTransitions['steps'], isNull);
    });
  });

  group('level vocabulary', () {
    test('labels never assume names for unknown levels', () {
      expect(levelLabel(0), equals('Ground'));
      expect(levelLabel(2), equals('Level 2'));
      expect(levelLabel(-1), equals('Level -1'));
      expect(levelLabel(null), equals('Unknown level'));
      expect(levelChip(2), equals('L2'));
    });

    test('inferred levels are styled unknown', () {
      expect(levelKindFor(level: 2, levelSource: 'carried_from_previous') == LevelKind.unknown, isTrue);
      expect(levelKindFor(level: 2, levelSource: 'osm_tags') == LevelKind.elevated, isTrue);
      expect(levelKindFor(level: 0, levelSource: 'osm_tags') == LevelKind.ground, isTrue);
      expect(levelKindFor(level: -1, levelSource: 'osm_tags') == LevelKind.underground, isTrue);
      expect(levelKindFor(level: null) == LevelKind.unknown, isTrue);
    });
  });

  group('route preview geometry helper', () {
    test('endpoints and midpoint lie on the backend geometry', () {
      final g = c.standard!.geometry;
      expect(pointAtFraction(g, 0) == g.first, isTrue);
      expect(pointAtFraction(g, 1) == g.last, isTrue);
      final mid = pointAtFraction(g, 0.5);
      final d1 = haversineM(g.first, mid), d2 = haversineM(mid, g.last);
      expect(d1 > 0 && d2 > 0, isTrue);
    });
  });
}
