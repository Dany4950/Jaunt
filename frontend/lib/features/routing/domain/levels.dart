// Level vocabulary. OSM level/layer values are RELATIVE topology tags, never metres.
enum LevelKind { ground, elevated, underground, unknown }

String _fmt(double l) => l == l.truncateToDouble() ? l.toInt().toString() : l.toString();

/// "Ground", "Level 2", "Level -1", or "Unknown level". (No "B1"/"L1" names are assumed: negative layers are not necessarily basements.)
String levelLabel(double? l) => l == null ? 'Unknown level' : (l == 0 ? 'Ground' : 'Level ${_fmt(l)}');

/// Compact chip text: "Ground", "L2", "L-1".
String levelChip(double? l) => l == null ? '?' : (l == 0 ? 'Ground' : 'L${_fmt(l)}');

/// Classify from backend metadata only. Levels whose source is an inference (carried/unknown) stay `unknown`.
LevelKind levelKindFor({double? level, String? type, String? levelSource}) {
  if (type == 'underpass') return LevelKind.underground;
  final l = level;
  final known = l != null && (levelSource == null || levelSource == 'osm_tags' || levelSource == 'transition_tags');
  if (known) return l < 0 ? LevelKind.underground : (l == 0 ? LevelKind.ground : LevelKind.elevated);
  if (type == 'elevated_path') return LevelKind.elevated;
  return LevelKind.unknown;
}
