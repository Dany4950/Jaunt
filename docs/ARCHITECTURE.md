# Jaunt — technical write-up

## Architecture
`data/osm/*.json` → `osm_graph.build_graph` → directed `Graph` (nodes, edges, warnings) → `router.find_route` (A*) → FastAPI → Flutter.
GPS/navigation progress (`navigation.py`) is separate from routing. Flutter only renders API output.

## Topology rules (the point of the project)
* Edges exist only between consecutive node refs of one OSM way. Graph nodes are OSM node ids, so two ways that cross or overlap
  on the map without sharing a node are different components (`test_overlapping_paths_not_connected`).
* `level`/`layer` are relative tags. Missing layer = OSM default 0 for plain ways; bridge/tunnel without layer = **unknown** (flagged).
* `highway=steps` and `ramp=yes` become routable only if **both** end nodes are shared with another walkable way. Otherwise dropped with
  `vertical_endpoint_unverified`. Transition direction comes from `incline`, else from end-node levels, else stays unknown.
* Elevators: a `highway=elevator` node shared by ways on ≥2 distinct known levels is split into one graph node per level, joined by
  elevator edges. Anything weaker is reported `elevator_unverified`, not used.
* Ways referencing nodes missing from the extract are split at the gap; no edge crosses it.
* `elevated_path` is a heuristic: a bridge way at level ≥1 touching a verified vertical connection (or `bridge=viaduct`).

## Routing
Cost (metre-equivalents): distance × type multiplier (+ stairs/ramp/elevator penalties). **standard_2d** = distance only, no elevators.
**elevation_aware** = penalties + profile (`step_free` forbids stairs; ramps/elevators can be disabled). A* uses haversine, admissible since
every cost ≥ distance. Snapping: nearest node within `max_snap_m` (default 75), optionally restricted to a level so overlapping ground/elevated
points are disambiguated. Failures are typed: `disconnected`, `no_route_with_profile`, `snap_too_far`, `invalid_coordinates`.

## Elevation data
Only OSM `ele` node tags are consumed (`ele_source=osm_ele_tag`); otherwise ascent/descent = `null`, source `unavailable`, and the UI draws a
labelled *relative level* strip. Candidate sources for metres (not integrated): USGS 3DEP (1/3 arc-sec, NYC lidar-derived, best for US),
NYC OpenData lidar DEM, SRTM 30 m (too coarse for stairs/viaducts; also measures bridge-deck vs ground poorly). DEM samples must be stored
separately from OSM topology and never used to create connections.

## Real High Line findings (see HIGH_LINE_DATA_REPORT.md for every finding)
* 678 ways, 1,820 nodes; 626 walkable ways; 16 staircase ways (15 verified, 1 dead-end dropped: way 277885763); 0 ramps; 4 elevator nodes + 1 elevator
  way, of which exactly **one** elevator node (2823300832) joins two walkable ways; 2 components (1,445 and 2 nodes); 0 missing node refs.
* The deck is `layer=2`; stair complexes pass landings at `layer=1` or untagged (default 0). Flights separated by <=15 m landings are merged into one transition.
* **Elevator caveat**: node 2823300832 joins a `layer=-1` path and the `layer=2` High Line, but its own tag says `level=1;3`. The connection is real (shared node);
  the levels disagree. Routes using it carry `elevator_level_tag_mismatch`. The `layer=-1` path itself meets a `layer=0` way at a shared node (`unverified_level_jump`).
* 6 shared nodes join ways on different layers with no vertical element (mostly the "covered" High Line sections at layer 1 vs deck at 2). Kept connected (OSM says so)
  but every route through one reports `unverified_level_jump`.
* Way 261569309: `incline=up` contradicts its end-node layers (2 -> 1). Direction left unknown, not guessed.
* Four steps ways lack both incline and layers at an end; transitions are reported with unknown levels.

## Validation
42 tests (23 synthetic unit tests, test-only; 19 on the real extract). Real-data tests prove every graph edge is an actual OSM way adjacency, dead-end steps are not
routable, the elevator joins only levels its ways support, scenarios (ground->deck stairs, deck->ground stairs down, deck->deck, step-free via elevator,
disconnected, profile-blocked, snap limits) are discovered from the graph, and the API/progress endpoints work on real routes.
### Failures found and fixed
1. Invalid coordinates were masked by area lookup (422 instead of 400).
2. Navigation boundary bug: stair-confirmation prompt never fired at the foot of stairs.
3. Real data: multi-flight staircases produced 3 separate "Staircase ahead" instructions -> merged into one transition.
4. Real data: "Turn around" computed after an elevator/stairs from a meaningless bearing -> absolute heading after any vertical transition.
5. Real data: contradictory incline silently trusted one tag -> now unknown + flagged.
6. Own test review: three tautological assertions (`or True`, `x - r + r`) removed and replaced with exact checks.
### Not validated
Flutter compile/analyze/run, Docker, Brooklyn Bridge (no extract), metres of elevation (no DEM integrated; candidates: USGS 3DEP).

## Limitations
Node snapping only (not edge interiors). Area polygons (15 in this extract) not routed. Elevator wait times not modelled. The `elevated_path` label is propagated along
shared nodes from verified elevated ways (not geometry). Re-request routes when `off_route` is returned.
