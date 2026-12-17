"""Tests against the REAL High Line OSM extract (data/osm/high_line.json). No synthetic data here.
Scenarios are DISCOVERED from the graph (by level/type), never by hardcoded node ids."""
import json, pathlib, pytest
from collections import defaultdict
from jaunt.osm_graph import build_graph, foot_ok
from jaunt.router import find_route, snap, RoutingError, PRESETS, Profile
from jaunt.api import create_app
from jaunt.geo import haversine
from fastapi.testclient import TestClient

DATA = pathlib.Path(__file__).resolve().parents[1] / "data" / "osm" / "high_line.json"
pytestmark = pytest.mark.skipif(not DATA.exists(), reason="real High Line extract not present")


@pytest.fixture(scope="module")
def raw():
    return json.loads(DATA.read_text())


@pytest.fixture(scope="module")
def hl(raw):
    return build_graph(raw, "high_line", "High Line")


def types(g, n):
    return {e.type for e in g.adj[n.id]}


def classes(g):
    ns = sorted(g.nodes.values(), key=lambda n: n.osm_id)
    ground = [n for n in ns if n.level == 0 and types(g, n) <= {"sidewalk", "footway", "street"}]
    deck = [n for n in ns if n.level == 2 and "elevated_path" in types(g, n)]
    return ground, deck


def rt(g, a, b, **kw):
    return find_route(g, (a.lat, a.lon), (b.lat, b.lon), **kw)


@pytest.fixture(scope="module")
def scenarios(hl):
    ground, deck = classes(hl)
    best = {}
    for a in ground[::6]:
        for b in deck[::4]:
            r = rt(hl, a, b, origin_level=0, dest_level=2)
            kinds = [t["kind"] for t in r["transitions"]]
            if kinds == ["steps"] and r["transitions"][0]["levels_known"] and (not best.get("stairs") or r["distance_m"] < best["stairs"][2]["distance_m"]):
                best["stairs"] = (a, b, r)
    a, b, _ = best["stairs"]
    best["stairs_down"] = (b, a, rt(hl, b, a, origin_level=2, dest_level=0))
    best["step_free"] = (a, b, rt(hl, a, b, origin_level=0, dest_level=2, profile=PRESETS["step_free"]))
    return best


# ---- data & topology ------------------------------------------------------------------------------
def test_real_extract_statistics(hl, raw):
    ids = {e["id"] for e in raw["elements"] if e["type"] == "node"}
    ways = [e for e in raw["elements"] if e["type"] == "way"]
    r = hl.report
    assert r["total_osm_nodes"] == len(ids) and r["total_osm_ways"] == len(ways)
    assert r["steps_ways"] == sum(w["tags"].get("highway") == "steps" for w in ways) == 16
    foot = [w for w in ways if "highway" in w.get("tags", {}) and foot_ok(w["tags"])]
    assert r["walkable_ways"] == sum(w["tags"].get("area") != "yes" for w in foot)       # polygons are skipped, not routed
    assert r["missing_node_references"] == 0
    assert (r["verified_vertical_ways"], r["unverified_vertical_ways"]) == (15, 1)      # 16 staircases; one dead-end dropped
    assert r["elevator_nodes"] == 4 and r["elevator_ways"] == 1 and r["verified_elevator_connections"] == 1
    assert r["ramp_ways"] == 0

def test_every_graph_edge_is_a_real_osm_way_adjacency(hl, raw):
    adj = set()
    for w in raw["elements"]:
        if w["type"] == "way":
            for a, b in zip(w["nodes"], w["nodes"][1:]):
                adj.add((w["id"], a, b)); adj.add((w["id"], b, a))
    n = 0
    for es in hl.adj.values():
        for e in es:
            if e.type == "elevator":
                continue
            assert (e.way_id, hl.nodes[e.src].osm_id, hl.nodes[e.dst].osm_id) in adj, e.id
            n += 1
    assert n > 3000

def test_geographic_proximity_never_connects(hl):
    """Find node pairs <3 m apart with different OSM ids: none may be joined by an edge unless a real way joins them."""
    ns = list(hl.nodes.values())
    close = [(a, b) for i, a in enumerate(ns) for b in ns[i + 1:i + 400] if a.osm_id != b.osm_id and abs(a.lat - b.lat) < 3e-5 and abs(a.lon - b.lon) < 4e-5 and haversine(a.lat, a.lon, b.lat, b.lon) < 3]
    assert close, "expected overlapping-but-unshared nodes in dense real data"
    unconnected = [(a, b) for a, b in close if not any(e.dst == b.id for e in hl.adj[a.id])]
    assert unconnected     # overlapping-but-unshared nodes exist and are NOT joined (edges are proven real-way adjacencies by the test above)

def test_vertical_edges_only_from_verified_steps_ways(hl, raw):
    wmap = {w["id"]: w for w in raw["elements"] if w["type"] == "way"}
    for es in hl.adj.values():
        for e in es:
            if e.type == "steps":
                assert wmap[e.way_id]["tags"]["highway"] == "steps"
    assert not any(e.way_id == 277885763 for es in hl.adj.values() for e in es)    # dead-end steps are NOT routable
    assert any(w["code"] == "vertical_endpoint_unverified" and w["way_id"] == 277885763 for w in hl.warnings)

def test_elevator_connects_only_levels_supported_by_attached_ways(hl):
    el = [e for es in hl.adj.values() for e in es if e.type == "elevator"]
    assert len(el) == 2 and {(e.vertical["from_level"], e.vertical["to_level"]) for e in el} == {(-1.0, 2.0), (2.0, -1.0)}
    assert "2823300832@-1" in hl.nodes and "2823300832@2" in hl.nodes
    assert any(w["code"] == "elevator_level_tag_mismatch" for w in hl.warnings)   # tag says 1;3, ways say -1/2

def test_contradictory_incline_is_flagged_not_guessed(hl):
    e = next(e for es in hl.adj.values() for e in es if e.way_id == 261569309)
    assert e.vertical["direction"] is None and e.vertical["direction_source"] == "conflict"

def test_level_tags_are_not_altitude(hl):
    assert all(n.ele is None and n.ele_source == "unavailable" for n in hl.nodes.values())   # extract has no `ele` tags; none invented

def test_components_reported(hl):
    assert hl.report["disconnected_components"] == len(hl.component_sizes) >= 2


# ---- routing scenarios ----------------------------------------------------------------------------
def test_ground_to_high_line_via_discovered_staircase(hl, scenarios, raw):
    a, b, r = scenarios["stairs"]
    t = r["transitions"][0]
    assert (t["from_level"], t["to_level"], t["direction"]) == (0.0, 2.0, "up")
    wmap = {w["id"]: w for w in raw["elements"] if w["type"] == "way"}
    assert t["way_ids"] and all(wmap[w]["tags"]["highway"] == "steps" for w in t["way_ids"])
    assert r["segments"][-1]["type"] == "elevated_path"
    stair = next(i for i in r["instructions"] if i["maneuver"] == "steps")
    assert stair["text"].startswith("Staircase ahead. Take the stairs up to reach the elevated walkway")
    assert r["elevation"]["source"] == "unavailable" and r["elevation"]["ascent_m"] is None     # no invented metres

def test_route_is_topologically_continuous(hl, scenarios):
    for key in ("stairs", "stairs_down", "step_free"):
        r = scenarios[key][2]
        eids = {e.id: e for es in hl.adj.values() for e in es}
        for i, eid in enumerate(r["edge_ids"]):
            assert eids[eid].src == r["node_ids"][i] and eids[eid].dst == r["node_ids"][i + 1]

def test_high_line_to_ground_uses_stairs_down(scenarios):
    t = scenarios["stairs_down"][2]["transitions"]
    assert [x["kind"] for x in t] == ["steps"] and t[0]["direction"] == "down" and (t[0]["from_level"], t[0]["to_level"]) == (2.0, 0.0)
    txt = next(i for i in scenarios["stairs_down"][2]["instructions"] if i["maneuver"] == "steps")["text"]
    assert "down" in txt

def test_elevated_to_elevated_stays_on_deck(hl):
    _, deck = classes(hl)
    a, b = deck[0], max(deck, key=lambda n: haversine(n.lat, n.lon, deck[0].lat, deck[0].lon))
    r = rt(hl, a, b, origin_level=2, dest_level=2)
    assert r["distance_m"] > 100 and not any(t["kind"] in ("steps", "ramp") for t in r["transitions"])

def test_step_free_route_exists_and_has_no_stairs(hl, scenarios):
    a, b, r = scenarios["step_free"]
    assert [t["kind"] for t in r["transitions"]] == ["elevator"]
    assert all(s["type"] != "steps" for s in r["segments"])
    assert "2823300832@-1" in r["node_ids"] and "2823300832@2" in r["node_ids"]
    codes = {w["code"] for w in r["warnings"]}
    assert "elevator_level_tag_mismatch" in codes and "unverified_level_jump" in codes
    assert r["distance_m"] > scenarios["stairs"][2]["distance_m"]

def test_standard_2d_vs_elevation_aware_differ_under_step_free(hl, scenarios):
    a, b, _ = scenarios["stairs"]
    std = rt(hl, a, b, mode="standard_2d", origin_level=0, dest_level=2)
    aw = rt(hl, a, b, mode="elevation_aware", profile=PRESETS["step_free"], origin_level=0, dest_level=2)
    assert std["transitions"][0]["kind"] == "steps" and aw["transitions"][0]["kind"] == "elevator" and std["distance_m"] < aw["distance_m"]

def test_disconnected_destination_is_rejected_honestly(hl):
    _, deck = classes(hl)
    small = min(hl.component_sizes, key=hl.component_sizes.get)
    n = next(x for x in hl.nodes.values() if hl.component[x.id] == small)
    with pytest.raises(RoutingError) as ei:
        rt(hl, deck[0], n)
    assert ei.value.code == "disconnected" and ei.value.details["destination_component_size"] < 10

def test_no_stairs_only_connection_reported_when_profile_forbids(hl):
    """Avoiding BOTH stairs and elevators makes ground->deck impossible; engine must say so, not teleport."""
    ground, deck = classes(hl)
    p = Profile(name="no_vertical", avoid_stairs=True, avoid_elevators=True, avoid_ramps=True)
    with pytest.raises(RoutingError) as ei:
        rt(hl, ground[0], deck[0], origin_level=0, dest_level=2, profile=p)
    assert ei.value.code == "no_route_with_profile"

def test_snapping_limits_and_levels(hl):
    with pytest.raises(RoutingError) as ei:
        find_route(hl, (40.80, -73.90), (40.74, -74.00))
    assert ei.value.code == "snap_too_far"
    _, deck = classes(hl)
    g_node, d = snap(hl, deck[0].lat, deck[0].lon, 50, level=2)
    assert g_node.level == 2 and d < 1
    with pytest.raises(RoutingError):
        snap(hl, deck[0].lat, deck[0].lon, 50, level=7)        # no node on a level that does not exist


# ---- API on the real area -------------------------------------------------------------------------
@pytest.fixture(scope="module")
def client(hl):
    return TestClient(create_app({"high_line": hl}))

def test_api_real_area(client, scenarios):
    assert client.get("/health").json()["data_status"] == "ready"
    a = client.get("/areas").json()[0]
    assert a["id"] == "high_line" and set(a["levels"]) >= {-1.0, 0.0, 1.0, 2.0}
    q = client.get("/areas/high_line/quality").json()
    assert q["report"]["steps_ways"] == 16 and q["warnings"]
    gj = client.get("/areas/high_line/graph").json()
    assert len(gj["features"]) > 1000
    A, B, _ = scenarios["stairs"]
    body = dict(origin=dict(lat=A.lat, lon=A.lon), destination=dict(lat=B.lat, lon=B.lon), origin_level=0, destination_level=2)
    c = client.post("/route/compare", json=dict(body, profile={"name": "step_free"})).json()
    assert c["standard_2d"]["transitions"][0]["kind"] == "steps" and c["elevation_aware"]["transitions"][0]["kind"] == "elevator"
    assert any("staircase" in n for n in c["explanation"])
    assert client.post("/route", json=dict(body, origin=dict(lat=95, lon=0))).status_code == 400
    r = client.post("/route", json=dict(origin=dict(lat=10, lon=10), destination=dict(lat=10.1, lon=10.1)))
    assert r.status_code == 422 and r.json()["error"]["code"] == "outside_coverage" and "high_line" in r.json()["error"]["details"]["areas"]

def test_api_live_progress_on_real_route(client, scenarios):
    A, B, _ = scenarios["stairs"]
    rt_ = client.post("/route", json=dict(origin=dict(lat=A.lat, lon=A.lon), destination=dict(lat=B.lat, lon=B.lon), origin_level=0, destination_level=2)).json()
    # positions are taken from the computed route geometry purely to exercise the progress endpoint (test harness, not app behaviour)
    prog = lambda p, **kw: client.post("/navigate/progress", json=dict(route_id=rt_["route_id"], position=dict(lat=p[0], lon=p[1]), **kw)).json()
    stair = next(s for s in rt_["segments"] if s["transition"])
    start = prog(rt_["geometry"][0]); assert start["current_level"] == 0.0
    at = prog(stair["geometry"][0]); assert at["needs_confirmation"] == stair["index"] and at["current_level"] == 0.0
    assert prog(stair["geometry"][0], confirmed_transitions=[stair["index"]])["current_level"] == 2.0
    end = prog(rt_["geometry"][-1]); assert end["current_level"] == 2.0 and end["level_confidence"] == "gps_proximity"


def test_api_lists_verified_vertical_connections(client, hl):
    tr = client.get("/areas/high_line/transitions").json()
    steps = [x for x in tr if x["kind"] == "steps"]
    assert sorted(w for x in steps for w in x["way_ids"]) == sorted(set(w for x in steps for w in x["way_ids"]))   # each flight in exactly one complex
    assert len([w for x in steps for w in x["way_ids"]]) == 15 and sum(x["kind"] == "elevator" for x in tr) == 1
    assert len(steps) < 15                                            # flights of one staircase are grouped, not 15 overlapping markers
    assert 277885763 not in [w for x in tr for w in x["way_ids"]]     # unverified dead-end steps are not advertised
    south, west, north, east = hl.bbox
    assert all(south <= x["lat"] <= north and west <= x["lon"] <= east for x in tr)
    assert {x["status"] for x in tr} <= {"verified", "incomplete_metadata", "conflicting_metadata"}


def test_transition_status_is_honest(client):
    tr = {x["id"]: x for x in client.get("/areas/high_line/transitions").json()}
    el = next(x for x in tr.values() if x["kind"] == "elevator")
    assert el["status"] == "conflicting_metadata" and "elevator_level_tag_mismatch" in el["data_warnings"]
    bad = next(x for x in tr.values() if 261569309 in x["way_ids"])            # incline contradicts layers
    assert bad["status"] == "conflicting_metadata" and bad["direction"] is None
    unk = next(x for x in tr.values() if 1234764336 in x["way_ids"])           # flights lack incline AND layers
    assert unk["status"] == "incomplete_metadata"
    assert any(x["status"] == "verified" for x in tr.values() if x["kind"] == "steps")


def test_route_transitions_carry_status_notes_and_osm_node(client, scenarios):
    A, B, _ = scenarios["stairs"]
    body = dict(origin=dict(lat=A.lat, lon=A.lon), destination=dict(lat=B.lat, lon=B.lon), origin_level=0, destination_level=2)
    c = client.post("/route/compare", json=dict(body, profile={"name": "step_free"})).json()
    for key in ("standard_2d", "elevation_aware"):
        for t in c[key]["transitions"]:
            assert t["status"] in ("verified", "incomplete_metadata", "conflicting_metadata") and isinstance(t["notes"], list)
    el = c["elevation_aware"]["transitions"][0]
    assert el["kind"] == "elevator" and el["osm_node"] == 2823300832 and el["status"] == "conflicting_metadata"


def test_progress_reports_distance_to_upcoming_transition(client, scenarios):
    A, B, _ = scenarios["stairs"]
    r = client.post("/route", json=dict(origin=dict(lat=A.lat, lon=A.lon), destination=dict(lat=B.lat, lon=B.lon), origin_level=0, destination_level=2)).json()
    p = client.post("/navigate/progress", json=dict(route_id=r["route_id"], position=dict(lat=r["geometry"][0][0], lon=r["geometry"][0][1]))).json()
    stair = next(s for s in r["segments"] if s["transition"])
    assert p["next_transition_segment_index"] == stair["index"]
    assert abs(p["next_transition_distance_m"] - stair["start_m"]) < 1.5 and p["next_transition"]["kind"] == "steps"


def test_graph_overlay_has_level_and_vertical_flags(client):
    f = client.get("/areas/high_line/graph").json()["features"]
    assert any(x["properties"]["vertical"] and x["properties"]["type"] == "steps" for x in f)
    assert {x["properties"]["level"] for x in f if not x["properties"]["vertical"]} >= {0.0, 2.0}
