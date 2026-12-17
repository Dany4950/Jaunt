// Maps backend instructions / transitions to a navigation action. Pure logic; icons+colours live in presentation.
import 'levels.dart';
import 'models.dart';

enum NavActionKind { walk, stairsUp, stairsDown, ramp, elevator, elevatedWalkway, underground, unknownTransition, levelReached, arrive }

class NavAction {
  final NavActionKind kind;
  final String title;
  final bool unverified; // true when the underlying transition is not fully verified (never hidden)
  const NavAction(this.kind, this.title, {this.unverified = false});
}

NavAction actionForTransition(Transition t) {
  final unverified = t.status != VerificationStatus.verified;
  switch (t.kind) {
    case 'steps':
      // Direction unknown => never show stairs-up / stairs-down.
      if (t.direction == 'up') return NavAction(NavActionKind.stairsUp, 'STAIRS AHEAD', unverified: unverified);
      if (t.direction == 'down') return NavAction(NavActionKind.stairsDown, 'GO DOWNSTAIRS', unverified: unverified);
      return const NavAction(NavActionKind.unknownTransition, 'LEVEL TRANSITION UNVERIFIED', unverified: true);
    case 'elevator':
      return NavAction(NavActionKind.elevator, 'ELEVATOR AHEAD', unverified: unverified);
    case 'ramp':
      if (t.direction == 'up' || t.direction == 'down') return NavAction(NavActionKind.ramp, 'RAMP AHEAD', unverified: unverified);
      return const NavAction(NavActionKind.unknownTransition, 'LEVEL TRANSITION UNVERIFIED', unverified: true);
    default:
      return const NavAction(NavActionKind.unknownTransition, 'LEVEL TRANSITION UNVERIFIED', unverified: true);
  }
}

String _walkTitle(String maneuver) => switch (maneuver) {
      'continue' => 'CONTINUE',
      'turn_left' => 'TURN LEFT',
      'turn_right' => 'TURN RIGHT',
      'bear_left' => 'BEAR LEFT',
      'bear_right' => 'BEAR RIGHT',
      'turn_around' => 'TURN AROUND',
      _ => 'WALK',
    };

/// [segment] is the route segment the instruction belongs to (used to recognise elevated / underground walking).
NavAction actionForInstruction(Instruction i, {Segment? segment}) {
  if (i.type == 'arrive') return const NavAction(NavActionKind.arrive, 'ARRIVING');
  final t = i.transition;
  if (t != null) return actionForTransition(t);
  if (segment != null) {
    final k = levelKindFor(level: segment.startLevel, type: segment.type, levelSource: segment.levelSource);
    if (k == LevelKind.elevated) return const NavAction(NavActionKind.elevatedWalkway, 'ELEVATED WALKWAY');
    if (k == LevelKind.underground) return const NavAction(NavActionKind.underground, 'UNDERGROUND PATH');
  }
  return NavAction(NavActionKind.walk, _walkTitle(i.maneuver));
}

/// Pure presentation-independent wording for the verification status.
String statusLabel(VerificationStatus s) => switch (s) {
      VerificationStatus.verified => 'Verified',
      VerificationStatus.incompleteMetadata => 'Incomplete metadata',
      VerificationStatus.conflictingMetadata => 'Conflicting metadata',
    };

String statusExplanation(VerificationStatus s) => switch (s) {
      VerificationStatus.verified => 'Both ends join other walkable ways in OSM, and the level and direction tags are consistent.',
      VerificationStatus.incompleteMetadata =>
        'The connection exists in OSM (both ends join other walkable ways) but level or direction tags are incomplete, so they are not fully verified.',
      VerificationStatus.conflictingMetadata =>
        'The connection exists in OSM, but tags disagree with each other. Levels or direction may be wrong; treat it as not fully verified.',
    };

String kindTitle(String kind) => switch (kind) { 'steps' => 'STAIRCASE', 'elevator' => 'ELEVATOR', 'ramp' => 'RAMP', _ => 'LEVEL TRANSITION' };

/// "Ground → Level 2" when direction and levels are known, "Connects Ground and Level 2" otherwise, or an honest unknown.
String levelsSummary(Transition t) {
  if (!t.levelsKnown) return 'Levels not stated in the OSM data';
  if (t.direction == 'up' || t.direction == 'down') return '${levelLabel(t.fromLevel)} → ${levelLabel(t.toLevel)}';
  return 'Connects ${levelLabel(t.fromLevel)} and ${levelLabel(t.toLevel)}';
}

String directionLabel(String? d) => switch (d) { 'up' => 'Up', 'down' => 'Down', _ => 'Unknown' };

/// Backend error code -> user-facing sentence. The backend message is kept separately for diagnostics.
String friendlyError(String code, [String? backendMessage]) => switch (code) {
      'disconnected' => 'There is no connected pedestrian route between these points.',
      'no_route' => 'This destination cannot be reached using the selected route profile.',
      'no_route_with_profile' => 'A step-free route is not available for this selection.',
      'invalid_coordinates' => 'Please select a valid location.',
      'snap_too_far' => "We couldn't find a nearby pedestrian path.",
      'outside_coverage' => backendMessage ?? 'These points are outside the loaded map area.',
      'no_data' => 'No map data is loaded on the routing server.',
      'network' => 'Cannot reach the routing service. Check that the backend is running.',
      _ => backendMessage ?? 'Something went wrong.',
    };
