# Level-aware UX and API contract additions

## Visual language (all from backend metadata)
ground = blue, elevated = green, underground = purple, stairs = amber connector, elevator = purple marker, unknown/unverified = grey/orange dashed + "!" badge.
A segment is "known" only if `level_source` is `osm_tags`/`transition_tags`; carried/unknown levels render grey dashed. Colour is never the only cue (icons, dashes, text).
Level selector levels come from the route (or area) data; nothing assumes Ground/L1/L2. Points carry `origin_level`/`destination_level`.

## Backward-compatible backend additions
| Endpoint | Added | Why |
|---|---|---|
| route `transitions[]`, `segments[].transition`, `instructions[].transition` | `status` (verified / incomplete_metadata / conflicting_metadata), `notes[]`, `osm_node` | markers, cards, icons need verification state |
| `GET /areas/{id}/transitions` | stair flights grouped into complexes (`way_ids`, `flights`), `status`, `notes`, levels | no overlapping markers; honest status |
| `GET /areas/{id}/graph` | `level`, `vertical`, `from_level`, `to_level` per edge | level-faded network overlay |
| `POST /navigate/progress` | `next_transition_segment_index`, `next_transition_distance_m` | "stairs in 40 m" before reaching them |
| errors | `outside_coverage`, `no_data` codes | previously mislabelled `snap_too_far` |
Status rule: `verified` needs known differing levels, known direction, no conflicting tags and no incomplete-metadata notes on any constituent flight.

## Flutter structure
`domain/` pure Dart (models, levels, nav_action, profile_layout, route_geometry): analysed and unit-tested against real backend JSON.
`data/` HTTP client (typed `ApiError`, no silent fallback). `presentation/` widgets.
Navigation reuses `/navigate/progress`; there is no second state engine. "Route preview" is a labelled scrubber, never shown as GPS.
