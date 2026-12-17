"""Capture REAL backend responses (High Line) as Flutter test fixtures. Re-run after backend contract changes."""
import json, pathlib, sys
root = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "backend"))
from fastapi.testclient import TestClient
from jaunt.api import create_app
from jaunt.registry import load_areas

c = TestClient(create_app(load_areas(root / "data" / "osm", root / "data" / "processed")))
out = root / "frontend" / "test" / "fixtures"
out.mkdir(parents=True, exist_ok=True)
body = dict(origin=dict(lat=40.7447331, lon=-74.0067739), destination=dict(lat=40.744484, lon=-74.0070064), origin_level=0, destination_level=2)
cmp_ = c.post("/route/compare", json=dict(body, profile={"name": "step_free"})).json()
same = c.post("/route/compare", json=dict(body)).json()
w = lambda n, o: (out / n).write_text(json.dumps(o))
w("compare_step_free.json", cmp_)
w("compare_default.json", same)
w("areas.json", c.get("/areas").json())
w("transitions.json", c.get("/areas/high_line/transitions").json())
g = c.get("/areas/high_line/graph").json()
w("graph_sample.json", dict(type="FeatureCollection", features=[f for f in g["features"] if f["properties"]["vertical"]][:6] + g["features"][:40]))
# progress: at start, at the stairs, after the stairs (positions come from the computed route geometry; test harness only)
r = cmp_["standard_2d"]
st = next(s for s in r["segments"] if s["transition"])
P = lambda pt, **k: c.post("/navigate/progress", json=dict(route_id=r["route_id"], position=dict(lat=pt[0], lon=pt[1]), **k)).json()
w("progress_start.json", P(r["geometry"][0]))
w("progress_at_stairs.json", P(st["geometry"][0]))
w("progress_confirmed.json", P(st["geometry"][0], confirmed_transitions=[st["index"]]))
w("progress_end.json", P(r["geometry"][-1]))
areas = load_areas(root / "data" / "osm", root / "data" / "processed")
g = areas["high_line"]
small = min(g.component_sizes, key=g.component_sizes.get)
n = next(x for x in g.nodes.values() if g.component[x.id] == small)         # a node on a physically disconnected component
w("error_disconnected.json", c.post("/route", json=dict(origin=body["origin"], destination=dict(lat=n.lat, lon=n.lon))).json())
st_free = c.post("/route", json=dict(origin=dict(lat=g.nodes["11461297084"].lat, lon=g.nodes["11461297084"].lon), destination=body["destination"], destination_level=2, profile={"name": "step_free", "avoid_elevators": True})).json()
w("error_profile_blocked.json", st_free)
w("error_outside.json", c.post("/route", json=dict(origin=dict(lat=10, lon=10), destination=dict(lat=10.1, lon=10.1))).json())
w("error_invalid.json", c.post("/route", json=dict(body, origin=dict(lat=95, lon=0))).json())
print("fixtures:", sorted(p.name for p in out.iterdir()))
