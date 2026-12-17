import pytest, synthetic as S
from jaunt.router import find_route, RoutingError, Profile, PRESETS
from jaunt.instructions import generate, turn_phrase
from jaunt.geo import angle_diff
from jaunt.api import create_app
from fastapi.testclient import TestClient


def R(g, a, b, **kw):
    return find_route(g, S.pt(a), S.pt(b), **kw)


# ---- graph generation -------------------------------------------------------------------------
def test_edges_come_only_from_way_node_refs(g):
    for es in g.adj.values():
        for e in es:
            if e.type != "elevator":
                assert e.way_id is not None

def test_overlapping_paths_not_connected(g):
    assert g.component[str(S.B + 10)] != g.component[str(S.B + 1)]
    assert g.component[str(S.B + 10)] != g.component[str(S.B + 6)]

def test_unverified_steps_dropped_with_warning(g):
    codes = {(w["code"], w.get("way_id")) for w in g.warnings}
    assert ("vertical_endpoint_unverified", S.way(11)) in codes
    assert ("vertical_endpoint_unverified", S.way(12)) in codes
    assert str(S.B + 15) not in g.nodes

def test_elevator_node_split_per_level(g):
    assert f"{S.B + 12}@0" in g.nodes and f"{S.B + 12}@1" in g.nodes
    assert any(e.type == "elevator" for e in g.adj[f"{S.B + 12}@0"])

def test_missing_level_flagged_not_invented(g):
    assert any(w["code"] == "missing_level_metadata" and w["way_id"] == S.way(13) for w in g.warnings)
    assert g.nodes[str(S.B + 18)].level is None

def test_levels_are_relative_tags_not_altitude(g):
    assert g.nodes[str(S.B + 6)].level == 1.0 and g.nodes[str(S.B + 6)].ele is None

def test_incomplete_extract_splits_instead_of_bridging_gap():
    from jaunt.osm_graph import build_graph
    d = S.osm()
    d["elements"] = [e for e in d["elements"] if e.get("id") != S.B + 3]   # remove node 3 from the extract
    g2 = build_graph(d, "t")
    assert any(w["code"] == "way_incomplete_extract" for w in g2.warnings)
    assert not any(e.dst == str(S.B + 4) and e.src == str(S.B + 2) for e in g2.adj[str(S.B + 2)])


# ---- routing ----------------------------------------------------------------------------------
def test_finds_valid_staircase_route_and_detects_transition(g):
    r = R(g, 1, 6, dest_level=1.0)
    assert S.way(2) in r["way_ids"]
    t = r["transitions"]
    assert len(t) == 1 and t[0]["kind"] == "steps" and t[0]["direction"] == "up"
    assert (t[0]["from_level"], t[0]["to_level"]) == (0.0, 1.0) and t[0]["step_count"] == 24
    assert r["segments"][-1]["type"] == "elevated_path"           # navigation continues on the elevated path
    assert r["elevation"]["ascent_m"] is None and r["elevation"]["source"] == "unavailable"   # no invented metres

def test_stairs_chosen_by_search_not_forced(g):
    r = R(g, 1, 3)    # ground to ground: must not climb anything
    assert r["transitions"] == [] and set(s["type"] for s in r["segments"]) == {"sidewalk"}

def test_rejects_disconnected_overlapping_paths(g):
    with pytest.raises(RoutingError) as ei:
        R(g, 10, 1)
    assert ei.value.code == "disconnected"
    with pytest.raises(RoutingError) as ei:
        R(g, 10, 6)       # decoy bridge crosses the High-Line-like path geometrically but shares no node
    assert ei.value.code == "disconnected"

def test_step_free_profile_avoids_stairs(g):
    std = R(g, 1, 6, mode="standard_2d")
    sf = R(g, 1, 6, profile=PRESETS["step_free"])
    assert any(t["kind"] == "steps" for t in std["transitions"])
    assert not any(t["kind"] == "steps" for t in sf["transitions"])
    assert [t["kind"] for t in sf["transitions"]] == ["ramp"] and sf["distance_m"] > std["distance_m"]

def test_step_free_uses_elevator_when_ramps_avoided(g):
    p = Profile(name="step_free", avoid_stairs=True, avoid_ramps=True)
    r = R(g, 1, 8, profile=p)
    assert [t["kind"] for t in r["transitions"]] == ["elevator"]
    assert f"{S.B + 12}@0" in r["node_ids"] and f"{S.B + 12}@1" in r["node_ids"]

def test_step_free_with_only_stairs_reports_no_accessible_route(g):
    with pytest.raises(RoutingError) as ei:
        R(g, 18, 21, profile=PRESETS["step_free"])
    assert ei.value.code == "no_route_with_profile"

def test_unknown_levels_reported_not_guessed(g):
    r = R(g, 18, 21)
    t = r["transitions"][0]
    assert t["levels_known"] is False and t["direction"] is None
    codes = {w["code"] for w in r["warnings"]}
    assert "transition_levels_unknown" in codes

def test_invalid_coordinates_and_snap_limit(g):
    with pytest.raises(RoutingError) as ei:
        find_route(g, (91, 0), S.pt(1)); assert ei.value.code == "invalid_coordinates"
    with pytest.raises(RoutingError) as ei:
        find_route(g, (5.0, 5.0), S.pt(1))
    assert ei.value.code == "snap_too_far"

def test_result_contract(g):
    r = R(g, 1, 6)
    assert len(r["node_ids"]) == len(r["edge_ids"]) + 1 == len(r["way_ids"]) + 1
    assert abs(sum(s["distance"] for s in r["segments"]) - r["distance_m"]) < 1
    assert r["duration_s"] > 0 and r["instructions"][-1]["text"] == "The destination is ahead."

def test_2d_can_route_through_elevator_at_fixed_cost(g):
    r = R(g, 1, 8, mode="standard_2d")
    assert r["distance_m"] > 0


# ---- instructions -----------------------------------------------------------------------------
def test_staircase_instruction_text(g):
    r = R(g, 1, 6, dest_level=1.0)
    stair = next(i for i in r["instructions"] if i["maneuver"] == "steps")
    assert stair["text"].startswith("Staircase ahead. Take the stairs up to reach the elevated walkway")
    assert "moving up to Level 1" in stair["sub_text"] and stair["requires_confirmation"]
    assert any("Staircase ahead in" in i["text"] for i in r["instructions"])

def test_turns_computed_from_bearings_not_hardcoded():
    assert turn_phrase(angle_diff(90, 0)) == "Turn left"      # facing east, route goes north
    assert turn_phrase(angle_diff(0, 90)) == "Turn right"
    assert turn_phrase(angle_diff(10, 15)) == "Continue"
    assert turn_phrase(angle_diff(0, 180)) == "Turn around"

def test_heading_changes_first_instruction(g):
    a = R(g, 1, 3, heading=0)["instructions"][0]["text"]
    b = R(g, 1, 3, heading=180)["instructions"][0]["text"]
    assert a != b


# ---- API --------------------------------------------------------------------------------------
@pytest.fixture
def client(g):
    return TestClient(create_app({"synthetic_test_only": g}))

def body(a, b, **kw):
    return dict(origin=dict(lat=S.pt(a)[0], lon=S.pt(a)[1]), destination=dict(lat=S.pt(b)[0], lon=S.pt(b)[1]), **kw)

def test_api_health_areas_route_compare(client):
    assert client.get("/health").json()["status"] == "ok"
    assert client.get("/areas").json()[0]["id"] == "synthetic_test_only"
    r = client.post("/route", json=body(1, 6, destination_level=1.0)); assert r.status_code == 200
    c = client.post("/route/compare", json=body(1, 6, profile={"name": "step_free"}, destination_level=1.0)).json()
    assert c["standard_2d"]["transitions"][0]["kind"] == "steps" and c["elevation_aware"]["transitions"][0]["kind"] == "ramp"
    assert any("staircase" in n for n in c["explanation"])

def test_api_errors_are_meaningful(client):
    r = client.post("/route", json=body(10, 1)); assert r.status_code == 404 and r.json()["error"]["code"] == "disconnected"
    r = client.post("/route", json=dict(origin=dict(lat=95, lon=0), destination=dict(lat=1, lon=1))); assert r.status_code == 400

def test_api_navigation_progress_and_confirmation(client):
    rt = client.post("/route", json=body(1, 6, destination_level=1.0)).json()
    p = lambda lat, lon, **kw: client.post("/navigate/progress", json=dict(route_id=rt["route_id"], position=dict(lat=lat, lon=lon), **kw)).json()
    a = p(*S.pt(1)); assert a["current_level"] == 0.0 and a["status"] == "on_route"
    b = p(*S.pt(2)); assert b["needs_confirmation"] is not None            # at the stairs: ask, don't assume
    assert p(*S.pt(2), confirmed_transitions=[b["needs_confirmation"]])["current_level"] == 1.0
    c = p(*S.pt(6)); assert c["current_level"] == 1.0 and c["level_confidence"] == "gps_proximity"
    assert p(2.0, 2.0)["status"] == "off_route"
