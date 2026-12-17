import 'package:flutter_test/flutter_test.dart';
import 'package:jaunt/features/routing/domain/models.dart';
import 'package:jaunt/features/routing/domain/nav_action.dart';
import 'helpers.dart';

Transition t(Map extra) => Transition.fromRoute({
      'kind': 'steps', 'direction': 'up', 'from_level': 0.0, 'to_level': 2.0, 'levels_known': true, 'status': 'verified',
      'way_ids': <int>[], 'notes': <Map>[], ...extra,
    });

void main() {
  group('contextual action selection', () {
    test('stairs up vs stairs down are distinguished', () {
      expect(actionForTransition(t({'direction': 'up'})).kind, equals(NavActionKind.stairsUp));
      expect(actionForTransition(t({'direction': 'down'})).kind, equals(NavActionKind.stairsDown));
      expect(actionForTransition(t({'direction': 'up'})).title, equals('STAIRS AHEAD'));
      expect(actionForTransition(t({'direction': 'down'})).title, equals('GO DOWNSTAIRS'));
    });

    test('unknown direction never shows stairs up/down', () {
      final a = actionForTransition(t({'direction': null}));
      expect(a.kind, equals(NavActionKind.unknownTransition));
      expect(a.unverified, isTrue);
      expect(a.title, equals('LEVEL TRANSITION UNVERIFIED'));
    });

    test('elevator action; conflicting elevator keeps an unverified flag', () {
      final a = actionForTransition(t({'kind': 'elevator', 'status': 'conflicting_metadata'}));
      expect(a.kind, equals(NavActionKind.elevator));
      expect(a.unverified, isTrue);
      expect(actionForTransition(t({'kind': 'elevator'})).unverified, isFalse);
    });

    test('incomplete stairs with known direction keep stairs icon but are flagged', () {
      final a = actionForTransition(t({'status': 'incomplete_metadata'}));
      expect(a.kind, equals(NavActionKind.stairsUp));
      expect(a.unverified, isTrue);
    });

    test('real route: instructions map to stairs-up, elevated walkway, arrival', () {
      final r = compareFixture('compare_step_free').standard!;
      final kinds = [for (final i in r.instructions) actionForInstruction(i, segment: r.segmentAt(i.segmentIndex)).kind];
      expect(kinds.contains(NavActionKind.stairsUp), isTrue);
      expect(kinds.contains(NavActionKind.elevatedWalkway), isTrue);
      expect(kinds.last, equals(NavActionKind.arrive));
      expect(kinds.contains(NavActionKind.stairsDown), isFalse); // no stairs down on this route
    });

    test('real route: elevator instruction maps to elevator', () {
      final r = compareFixture('compare_step_free').aware!;
      final kinds = [for (final i in r.instructions) actionForInstruction(i, segment: r.segmentAt(i.segmentIndex)).kind];
      expect(kinds.contains(NavActionKind.elevator), isTrue);
      expect(kinds.contains(NavActionKind.stairsUp), isFalse);
    });

    test('route with no vertical transition shows normal walking', () {
      final r = compareFixture('compare_step_free').standard!;
      final first = r.instructions.first;
      expect(first.transition, isNull);
      expect(actionForInstruction(first, segment: r.segmentAt(first.segmentIndex)).kind, equals(NavActionKind.walk));
    });
  });

  group('transition text comes from data', () {
    test('levels summary', () {
      expect(levelsSummary(t({})), equals('Ground → Level 2'));
      expect(levelsSummary(t({'direction': null})), equals('Connects Ground and Level 2'));
      expect(levelsSummary(t({'levels_known': false})), equals('Levels not stated in the OSM data'));
      expect(directionLabel(null), equals('Unknown'));
    });

    test('verified wording is only for verified', () {
      expect(statusLabel(VerificationStatus.verified), equals('Verified'));
      expect(statusLabel(VerificationStatus.conflictingMetadata) == 'Verified', isFalse);
    });
  });

  group('friendly errors', () {
    test('every real backend error code maps to the specified wording', () {
      String code(String f) => (fixture(f)['error'] as Map)['code'] as String;
      expect(friendlyError(code('error_disconnected')), equals('There is no connected pedestrian route between these points.'));
      expect(friendlyError(code('error_profile_blocked')), equals('A step-free route is not available for this selection.'));
      expect(friendlyError(code('error_invalid')), equals('Please select a valid location.'));
      expect(friendlyError('snap_too_far'), equals("We couldn't find a nearby pedestrian path."));
      expect(friendlyError('no_route'), equals('This destination cannot be reached using the selected route profile.'));
      expect(friendlyError(code('error_outside'), 'custom backend text'), equals('custom backend text'));
    });
  });
}
