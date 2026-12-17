import os, uuid
from collections import OrderedDict
from typing import Literal, Optional
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from .router import find_route, RoutingError, Profile, PRESETS
from .navigation import progress
from .registry import load_areas
from .verification import vertical_complexes

STATUS = {"invalid_coordinates": 400, "invalid_mode": 400, "snap_too_far": 422, "outside_coverage": 422, "no_data": 503, "disconnected": 404, "no_route": 404,
          "no_route_with_profile": 404, "empty_graph": 503}


class LatLon(BaseModel):
    lat: float
    lon: float


class ProfileIn(BaseModel):
    name: Literal["default", "step_free"] = "default"
    avoid_stairs: Optional[bool] = None
    avoid_ramps: bool = False
    avoid_elevators: bool = False
    max_snap_m: float = Field(75.0, gt=0, le=500)


class RouteRequest(BaseModel):
    origin: LatLon
    destination: LatLon
    mode: Literal["standard_2d", "elevation_aware"] = "elevation_aware"
    profile: ProfileIn = ProfileIn()
    area_id: Optional[str] = None
    origin_level: Optional[float] = None
    destination_level: Optional[float] = None
    heading: Optional[float] = None


class ProgressRequest(BaseModel):
    route_id: str
    position: LatLon
    heading: Optional[float] = None
    confirmed_transitions: list[int] = []


def _profile(pi: ProfileIn):
    base = PRESETS[pi.name]
    return Profile(**{**base.__dict__, "avoid_ramps": pi.avoid_ramps, "avoid_elevators": pi.avoid_elevators, "max_snap_m": pi.max_snap_m,
                      **({"avoid_stairs": pi.avoid_stairs} if pi.avoid_stairs is not None else {})})


def validate_coords(*pts):
    for p in pts:
        if not (-90 <= p.lat <= 90 and -180 <= p.lon <= 180):
            raise RoutingError("invalid_coordinates", "Latitude must be in [-90,90] and longitude in [-180,180].", {"lat": p.lat, "lon": p.lon})


def create_app(areas=None):
    app = FastAPI(title="Jaunt Routing API", version="0.1.0",
                  description="Elevation-aware pedestrian routing computed from real OSM way/node topology.")
    app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])
    if areas is None:
        areas = load_areas(os.environ.get("JAUNT_OSM_DIR", "data/osm"), os.environ.get("JAUNT_PROCESSED_DIR", "data/processed"))
    cache = OrderedDict()

    @app.exception_handler(RoutingError)
    async def _h(_, e: RoutingError):
        return JSONResponse(status_code=STATUS.get(e.code, 422), content={"error": dict(code=e.code, message=e.message, details=e.details)})

    def pick(req):
        validate_coords(req.origin, req.destination)
        if req.area_id:
            if req.area_id not in areas:
                raise HTTPException(404, f"Unknown area {req.area_id}")
            return areas[req.area_id]
        for g in areas.values():
            s, w, n, e = g.bbox
            m = 0.002
            if all(s - m <= p.lat <= n + m and w - m <= p.lon <= e + m for p in (req.origin, req.destination)):
                return g
        if not areas:
            raise RoutingError("no_data", "No OSM extracts loaded. Add real extracts to data/osm/.", {})
        raise RoutingError("outside_coverage",
                           "Origin and destination must BOTH be inside a loaded area. Move the map to an area (e.g. High Line) and tap inside its outline.",
                           {"areas": {a.area_id: dict(name=a.name, south=a.bbox[0], west=a.bbox[1], north=a.bbox[2], east=a.bbox[3]) for a in areas.values()}})

    def run(req, mode):
        g = pick(req)
        r = find_route(g, (req.origin.lat, req.origin.lon), (req.destination.lat, req.destination.lon), mode, _profile(req.profile),
                       req.origin_level, req.destination_level, req.heading)
        r["area_id"] = g.area_id
        r["route_id"] = uuid.uuid4().hex
        cache[r["route_id"]] = r
        while len(cache) > 200:
            cache.popitem(last=False)
        return r

    @app.get("/health")
    def health():
        return {"status": "ok", "areas_loaded": len(areas), "data_status": "ready" if areas else "awaiting_osm_extracts"}

    @app.get("/areas")
    def list_areas():
        return [dict(id=a.area_id, name=a.name, bbox=a.bbox, stats=a.stats, warning_count=len(a.warnings),
                     levels=sorted({n.level for n in a.nodes.values() if n.level is not None})) for a in areas.values()]

    @app.get("/areas/{area_id}/graph")
    def graph_geojson(area_id: str):
        """Pedestrian network as GeoJSON (for drawing real OSM paths on the map)."""
        g = areas.get(area_id)
        if not g:
            raise HTTPException(404, "Unknown area")
        feats, seen = [], set()
        for es in g.adj.values():
            for e in es:
                k = (e.way_id, e.id[:-1]) if e.way_id else e.id
                if k in seen:
                    continue
                seen.add(k)
                a, b = g.nodes[e.src], g.nodes[e.dst]
                lvl = None if e.vertical else (a.level if a.level is not None else b.level)
                feats.append(dict(type="Feature", properties=dict(way_id=e.way_id, type=e.type, name=e.name, level=lvl, vertical=bool(e.vertical),
                                                                  from_level=e.vertical["from_level"] if e.vertical else None, to_level=e.vertical["to_level"] if e.vertical else None),
                                  geometry=dict(type="LineString", coordinates=[[a.lon, a.lat], [b.lon, b.lat]])))
        return dict(type="FeatureCollection", features=feats)

    @app.get("/areas/{area_id}/transitions")
    def transitions(area_id: str):
        """Verified vertical connections (stair complexes / ramps / elevators) with metadata status, straight from the graph."""
        g = areas.get(area_id)
        if not g:
            raise HTTPException(404, "Unknown area")
        return vertical_complexes(g)

    @app.get("/areas/{area_id}/quality")
    def quality(area_id: str):
        g = areas.get(area_id)
        if not g:
            raise HTTPException(404, "Unknown area")
        return dict(report=g.report, stats=g.stats, warnings=g.warnings)

    @app.post("/route")
    def route(req: RouteRequest):
        return run(req, req.mode)

    @app.post("/route/compare")
    def compare(req: RouteRequest):
        out = {}
        for key, mode in (("standard_2d", "standard_2d"), ("elevation_aware", "elevation_aware")):
            try:
                out[key] = run(req, mode)
            except RoutingError as e:
                if e.code in ("invalid_coordinates", "snap_too_far", "outside_coverage", "no_data"):
                    raise
                out[key] = dict(error=dict(code=e.code, message=e.message, details=e.details))
        out["explanation"] = explain(out)
        return out

    @app.post("/navigate/progress")
    def nav(req: ProgressRequest):
        r = cache.get(req.route_id)
        if not r:
            raise HTTPException(404, "Unknown or expired route_id; request the route again.")
        return progress(r, req.position.lat, req.position.lon, req.heading, set(req.confirmed_transitions))

    return app


def explain(out):
    a, b = out["standard_2d"], out["elevation_aware"]
    if "error" in a or "error" in b:
        return ["One or both modes found no valid route; see the error for each."]
    def tr(r):
        kinds = [t["kind"] for t in r["transitions"]]
        return {k: kinds.count(k) for k in set(kinds)}
    ta, tb = tr(a), tr(b)
    notes = []
    if a["edge_ids"] == b["edge_ids"]:
        notes.append("Both modes chose the same path: no cheaper or more accessible alternative exists in the OSM graph.")
    else:
        notes.append(f"Standard 2D minimises distance only ({a['distance_m']} m); elevation-aware also weighs stairs, ramps, elevators and the selected profile ({b['distance_m']} m).")
        if ta.get("steps", 0) > tb.get("steps", 0):
            notes.append(f"The 2D route uses {ta['steps']} staircase(s); the elevation-aware route avoids {ta['steps'] - tb.get('steps', 0)} of them.")
        for k in ("ramp", "elevator"):
            if tb.get(k, 0) > ta.get(k, 0):
                notes.append(f"The elevation-aware route uses a verified {k} connection found in the OSM data.")
    if any(w["code"] == "elevator_level_tag_mismatch" for w in b["warnings"]):
        notes.append("Caution: the elevator used is a real shared OSM node, but its own level tag disagrees with the layers of the ways it joins; levels shown come from those ways.")
    if b["transitions"]:
        notes.append("Level transitions are only taken where OSM ways actually join at both ends; overlapping paths are never connected.")
    return notes


app = None
def get_app():
    global app
    if app is None:
        app = create_app()
    return app
