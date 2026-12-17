// API models. Pure Dart (no Flutter imports) so they can be unit-tested against real backend JSON.
// Rule: anything the backend did not state stays null/unknown; nothing here invents levels, directions or verification.
import 'package:latlong2/latlong.dart';

LatLng _ll(List p) => LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble());
double? _d(Object? v) => (v as num?)?.toDouble();

enum VerificationStatus { verified, incompleteMetadata, conflictingMetadata }

/// Missing or unrecognised status is NEVER treated as verified.
VerificationStatus parseStatus(String? s) => switch (s) {
      'verified' => VerificationStatus.verified,
      'conflicting_metadata' => VerificationStatus.conflictingMetadata,
      _ => VerificationStatus.incompleteMetadata,
    };

class DataNote {
  final String code, message, severity;
  DataNote(Map j)
      : code = j['code'] as String,
        message = (j['message'] ?? j['code']) as String,
        severity = (j['severity'] ?? 'warning') as String;
}

/// A vertical connection (stairs / ramp / elevator). Used for route transitions AND for the area marker list.
class Transition {
  final String? id;
  final String kind; // steps | ramp | elevator
  final String? direction; // up | down | null (unknown)
  final double? fromLevel, toLevel;
  final bool levelsKnown;
  final int? stepCount, flights, osmNode, segmentIndex;
  final List<int> wayIds;
  final VerificationStatus status;
  final List<DataNote> notes;
  final LatLng? at;
  final String? directionSource;

  Transition._({
    this.id, required this.kind, this.direction, this.fromLevel, this.toLevel, required this.levelsKnown, this.stepCount, this.flights,
    this.osmNode, this.segmentIndex, required this.wayIds, required this.status, required this.notes, this.at, this.directionSource,
  });

  /// From a route: `transitions[]`, `segments[].transition` or `instructions[].transition`.
  factory Transition.fromRoute(Map j, {int? segmentIndex, LatLng? at}) => Transition._(
        kind: j['kind'] as String,
        direction: j['direction'] as String?,
        fromLevel: _d(j['from_level']),
        toLevel: _d(j['to_level']),
        levelsKnown: j['levels_known'] == true,
        stepCount: j['step_count'] as int?,
        flights: j['flights'] as int?,
        osmNode: j['osm_node'] as int?,
        segmentIndex: (j['segment_index'] as int?) ?? segmentIndex,
        wayIds: [for (final w in (j['way_ids'] ?? const [])) w as int],
        status: parseStatus(j['status'] as String?),
        notes: [for (final n in (j['notes'] ?? const [])) DataNote(n)],
        at: j['at'] != null ? _ll(j['at']) : at,
        directionSource: j['direction_source'] as String?,
      );

  /// From GET /areas/{id}/transitions.
  factory Transition.fromArea(Map j) => Transition._(
        id: j['id'] as String?,
        kind: j['kind'] as String,
        direction: j['direction'] as String?,
        fromLevel: _d(j['from_level']),
        toLevel: _d(j['to_level']),
        levelsKnown: j['levels_known'] == true,
        stepCount: j['step_count'] as int?,
        flights: j['flights'] as int?,
        osmNode: j['osm_node'] as int?,
        wayIds: [for (final w in (j['way_ids'] ?? const [])) w as int],
        status: parseStatus(j['status'] as String?),
        notes: [for (final n in (j['notes'] ?? const [])) DataNote(n)],
        at: LatLng(_d(j['lat'])!, _d(j['lon'])!),
      );

  bool touchesLevel(double level) => levelsKnown && (fromLevel == level || toLevel == level);
}

class Segment {
  final int index;
  final String type;
  final String? name, levelSource;
  final double distance, startM, endM;
  final List<LatLng> geometry;
  final List<int> wayIds;
  final double? startLevel, endLevel;
  final Transition? transition;

  Segment(Map j)
      : index = j['index'] as int,
        type = j['type'] as String,
        name = j['name'] as String?,
        levelSource = j['level_source'] as String?,
        distance = _d(j['distance'])!,
        startM = _d(j['start_m'])!,
        endM = _d(j['end_m'])!,
        geometry = [for (final p in j['geometry']) _ll(p)],
        wayIds = [for (final w in (j['way_ids'] ?? const [])) w as int],
        startLevel = _d(j['start_level']),
        endLevel = _d(j['end_level']),
        transition = j['transition'] == null
            ? null
            : Transition.fromRoute(j['transition'], segmentIndex: j['index'] as int, at: _ll((j['geometry'] as List).first));
}

class Instruction {
  final String text, maneuver, type;
  final String? subText;
  final int segmentIndex;
  final double distance;
  final bool requiresConfirmation;
  final Transition? transition;

  Instruction(Map j)
      : text = j['text'] as String,
        subText = j['sub_text'] as String?,
        maneuver = j['maneuver'] as String,
        type = j['type'] as String,
        segmentIndex = j['segment_index'] as int,
        distance = _d(j['distance_m']) ?? 0,
        requiresConfirmation = j['requires_confirmation'] == true,
        transition = j['transition'] == null ? null : Transition.fromRoute(j['transition'], segmentIndex: j['segment_index'] as int);
}

class RouteWarning {
  final String code, message;
  RouteWarning(Map j)
      : code = j['code'] as String,
        message = (j['message'] ?? j['code']) as String;
}

class JauntRoute {
  final String id, mode, profile;
  final double distance;
  final int durationS;
  final List<LatLng> geometry;
  final List<Segment> segments;
  final List<Transition> transitions;
  final List<Instruction> instructions;
  final List<RouteWarning> warnings;
  final String elevationSource;
  final double? ascent, descent;
  final double? originLevel, destinationLevel;

  JauntRoute(Map j)
      : id = j['route_id'] as String,
        mode = j['mode'] as String,
        profile = (j['profile'] ?? 'default') as String,
        distance = _d(j['distance_m'])!,
        durationS = (j['duration_s'] as num).toInt(),
        geometry = [for (final p in j['geometry']) _ll(p)],
        segments = [for (final s in j['segments']) Segment(s)],
        transitions = [for (final t in j['transitions']) Transition.fromRoute(t)],
        instructions = [for (final i in j['instructions']) Instruction(i)],
        warnings = [for (final w in j['warnings']) RouteWarning(w)],
        elevationSource = (j['elevation']?['source'] ?? 'unavailable') as String,
        ascent = _d(j['elevation']?['ascent_m']),
        descent = _d(j['elevation']?['descent_m']),
        originLevel = _d(j['origin']?['level']),
        destinationLevel = _d(j['destination']?['level']);

  /// Distinct levels this route actually touches (from backend segment/transition metadata), ascending.
  List<double> get levels {
    final s = <double>{};
    for (final g in segments) {
      if (g.transition == null && g.levelSource != null && g.levelSource != 'carried_from_previous') {
        if (g.startLevel != null) s.add(g.startLevel!);
        if (g.endLevel != null) s.add(g.endLevel!);
      }
      final t = g.transition;
      if (t != null && t.levelsKnown) {
        s.add(t.fromLevel!);
        s.add(t.toLevel!);
      }
    }
    return s.toList()..sort();
  }

  Segment? segmentAt(int i) => (i >= 0 && i < segments.length) ? segments[i] : null;
}

class AreaInfo {
  final String id, name;
  final double south, west, north, east;
  final List<double> levels;

  AreaInfo(Map j)
      : id = j['id'] as String,
        name = j['name'] as String,
        south = _d(j['bbox'][0])!,
        west = _d(j['bbox'][1])!,
        north = _d(j['bbox'][2])!,
        east = _d(j['bbox'][3])!,
        levels = [for (final l in (j['levels'] ?? const [])) (l as num).toDouble()];

  LatLng get center => LatLng((south + north) / 2, (west + east) / 2);
  List<LatLng> get outline => [LatLng(south, west), LatLng(south, east), LatLng(north, east), LatLng(north, west)];
}

/// One OSM pedestrian edge for the network overlay.
class GraphEdge {
  final String type;
  final double? level, fromLevel, toLevel;
  final bool vertical;
  final List<LatLng> points;

  GraphEdge(Map f)
      : type = f['properties']['type'] as String,
        level = _d(f['properties']['level']),
        vertical = f['properties']['vertical'] == true,
        fromLevel = _d(f['properties']['from_level']),
        toLevel = _d(f['properties']['to_level']),
        points = [for (final c in f['geometry']['coordinates']) LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble())];
}

class NavProgress {
  final String status;
  final bool recalculate;
  final Instruction? instruction;
  final double remaining, toNextAction, progress;
  final double? level, nextTransitionDistance;
  final String levelLabel, levelConfidence;
  final int? needsConfirmation, segmentIndex, nextTransitionSegment;
  final Transition? nextTransition;
  final double? distanceFromRoute;

  NavProgress(Map j)
      : status = j['status'] as String,
        recalculate = j['recalculate'] == true,
        instruction = j['instruction'] == null ? null : Instruction(j['instruction']),
        remaining = _d(j['remaining_m']) ?? 0,
        toNextAction = _d(j['distance_to_next_action_m']) ?? 0,
        progress = _d(j['progress']) ?? 0,
        level = _d(j['current_level']),
        levelLabel = (j['current_level_label'] ?? '') as String,
        levelConfidence = (j['level_confidence'] ?? '') as String,
        needsConfirmation = j['needs_confirmation'] as int?,
        segmentIndex = j['segment_index'] as int?,
        nextTransitionSegment = j['next_transition_segment_index'] as int?,
        nextTransitionDistance = _d(j['next_transition_distance_m']),
        distanceFromRoute = _d(j['distance_from_route_m']),
        nextTransition = j['next_transition'] == null
            ? null
            : Transition.fromRoute(j['next_transition'], segmentIndex: j['next_transition_segment_index'] as int?);
}

class ApiError implements Exception {
  final String code, message;
  final Map details;
  ApiError(this.code, this.message, [this.details = const {}]);
  @override
  String toString() => message;
}

class CompareResult {
  final JauntRoute? standard, aware;
  final ApiError? standardError, awareError;
  final List<String> explanation;
  CompareResult(this.standard, this.aware, this.standardError, this.awareError, this.explanation);

  factory CompareResult.fromJson(Map j) {
    ApiError? err(Map m) => m['error'] == null ? null : ApiError(m['error']['code'], m['error']['message'], m['error']['details'] ?? const {});
    return CompareResult(
      j['standard_2d']['error'] == null ? JauntRoute(j['standard_2d']) : null,
      j['elevation_aware']['error'] == null ? JauntRoute(j['elevation_aware']) : null,
      err(j['standard_2d']),
      err(j['elevation_aware']),
      List<String>.from(j['explanation'] ?? const []),
    );
  }
}
