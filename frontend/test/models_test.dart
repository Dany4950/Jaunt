import 'package:flutter_test/flutter_test.dart';
import 'package:jaunt/features/routing/domain/models.dart';
import 'helpers.dart';

void main() {
  group('route parsing (real High Line response)', () {
    final c = compareFixture('compare_step_free');

    test('standard route has one staircase transition, ground -> Level 2, up, 3 flights', () {
      final t = c.standard!.transitions.single;
      expect(t.kind, equals('steps'));
      expect(t.direction, equals('up'));
      expect(t.fromLevel, equals(0.0));
      expect(t.toLevel, equals(2.0));
      expect(t.flights, equals(3));
      expect(t.levelsKnown, isTrue);
      expect(t.wayIds.length, equals(5));
    });

    test('step-free route uses the elevator and is NOT reported as fully verified', () {
      final t = c.aware!.transitions.single;
      expect(t.kind, equals('elevator'));
      expect(t.fromLevel, equals(-1.0));
      expect(t.toLevel, equals(2.0));
      expect(t.osmNode, equals(2823300832));
      expect(t.status == VerificationStatus.verified, isFalse);
      expect(t.status == VerificationStatus.conflictingMetadata, isTrue);
      expect(t.notes.length, greaterThan(0));
    });

    test('distances/durations come from the API (not hardcoded)', () {
      expect(c.standard!.distance, closeTo(59.9, 0.5));
      expect(c.aware!.distance, closeTo(738.3, 0.5));
      expect(c.aware!.distance > c.standard!.distance, isTrue);
    });

    test('segments carry level metadata and transition link', () {
      final s = c.standard!;
      expect(s.segments.length, greaterThan(2));
      final stairSeg = s.segments.firstWhere((g) => g.transition != null);
      expect(stairSeg.transition!.status == VerificationStatus.verified, isTrue);
      expect(s.segments.last.type, equals('elevated_path'));
      expect(s.segments.last.startLevel, equals(2.0));
    });

    test('route levels are generated from the route data, not assumed', () {
      expect(c.standard!.levels, equals([0.0, 2.0]));
      expect(c.aware!.levels.contains(-1.0), isTrue);
      expect(c.aware!.levels.contains(2.0), isTrue);
    });

    test('no invented elevation: metres are null', () {
      expect(c.standard!.ascent, isNull);
      expect(c.standard!.elevationSource, equals('unavailable'));
    });

    test('backend explanation is passed through', () {
      expect(c.explanation.length, greaterThan(0));
    });
  });

  group('default profile compare', () {
    test('both modes may legitimately choose the same stairs route', () {
      final c = compareFixture('compare_default');
      expect(c.standard != null && c.aware != null, isTrue);
      expect(c.standardError, isNull);
    });
  });

  group('area data', () {
    test('areas expose dynamic levels', () {
      final a = (fixture2List('areas')).map((j) => AreaInfo(j)).single;
      expect(a.id, equals('high_line'));
      expect(a.levels.contains(0.0), isTrue);
      expect(a.levels.contains(2.0), isTrue);
      expect(a.levels.contains(-1.0), isTrue);
    });

    test('transitions: stair complexes + elevator with honest statuses', () {
      final ts = fixture2List('transitions').map((j) => Transition.fromArea(j)).toList();
      expect(ts.where((t) => t.kind == 'elevator').length, equals(1));
      expect(ts.where((t) => t.kind == 'steps').length, greaterThan(3));
      expect(ts.every((t) => t.at != null), isTrue);
      final el = ts.firstWhere((t) => t.kind == 'elevator');
      expect(el.status == VerificationStatus.conflictingMetadata, isTrue);
      final conflicting = ts.firstWhere((t) => t.kind == 'steps' && t.status == VerificationStatus.conflictingMetadata);
      expect(conflicting.direction, isNull); // contradictory incline: direction NOT invented
      expect(ts.any((t) => t.kind == 'steps' && t.status == VerificationStatus.incompleteMetadata), isTrue);
      expect(ts.any((t) => t.kind == 'steps' && t.status == VerificationStatus.verified), isTrue);
    });

    test('graph overlay edges parse with level + vertical flags', () {
      final g = (fixture('graph_sample')['features'] as List).map((f) => GraphEdge(f)).toList();
      expect(g.any((e) => e.vertical && e.type == 'steps'), isTrue);
      expect(g.any((e) => !e.vertical && e.level != null), isTrue);
    });

    test('missing or unknown status is never treated as verified', () {
      expect(parseStatus(null) == VerificationStatus.verified, isFalse);
      expect(parseStatus('something_new') == VerificationStatus.verified, isFalse);
    });
  });

  group('navigation progress (real endpoint output)', () {
    test('start: ground level assumed from route start; stairs upcoming', () {
      final p = NavProgress(fixture('progress_start'));
      expect(p.status, equals('on_route'));
      expect(p.level, equals(0.0));
      expect(p.levelConfidence, equals('route_start'));
      expect(p.nextTransition, isNotNull);
      expect(p.nextTransition!.kind, equals('steps'));
      expect(p.nextTransitionDistance, isNotNull);
    });

    test('at the stairs: confirmation requested, level NOT yet changed', () {
      final p = NavProgress(fixture('progress_at_stairs'));
      expect(p.needsConfirmation, isNotNull);
      expect(p.level, equals(0.0));
    });

    test('after user confirmation: level changes and says so', () {
      final p = NavProgress(fixture('progress_confirmed'));
      expect(p.level, equals(2.0));
      expect(p.levelConfidence, equals('user_confirmed'));
    });

    test('end of route: level inferred from position, flagged as such', () {
      final p = NavProgress(fixture('progress_end'));
      expect(p.level, equals(2.0));
      expect(p.levelConfidence, equals('gps_proximity'));
    });
  });
}

List<Map> fixture2List(String name) => (fixtureList(name)).cast<Map>();
List fixtureList(String name) {
  // areas/transitions fixtures are JSON arrays
  return jsonDecodeFile(name);
}
