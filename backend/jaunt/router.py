"""A* routing over the pedestrian graph. Two modes: standard_2d and elevation_aware."""
from __future__ import annotations
import heapq, math
from dataclasses import dataclass
from .geo import haversine, bearing
from .osm_graph import fmt_level
from .verification import assess


class RoutingError(Exception):
    def __init__(self, code, message, details=None):
        super().__init__(message)
        self.code, self.message, self.details = code, message, details or {}


@dataclass
class Profile:
    name: str = "default"
    avoid_stairs: bool = False
    avoid_ramps: bool = False
    avoid_elevators: bool = False
    stairs_multiplier: float = 1.6
    stairs_penalty_m: float = 25.0
    ramp_multiplier: float = 1.15
    ramp_penalty_m: float = 5.0
    elevator_penalty_m: float = 40.0
    street_multiplier: float = 1.15
    max_snap_m: float = 75.0


PRESETS = {"default": Profile(), "step_free": Profile(name="step_free", avoid_stairs=True)}
SPEED = {"walk": 1.34, "steps_up": 0.6, "steps_down": 0.8, "ramp": 1.0}
ELEVATOR_SECONDS = 45
MAX_LANDING_M = 15.0   # max walking distance between two flights still treated as one staircase


def edge_cost(e, mode, p):
    """Return cost in metre-equivalents, or None if the edge is not allowed. Always >= distance (keeps A* admissible)."""
    d = e.distance
    if mode == "standard_2d":
        return 15.0 if e.type == "elevator" else d      # 2D: distance; stairs/ramps are plain walkable links; elevator a small fixed cost
    n = (e.vertical or {}).get("n_edges", 1)
    if e.type == "steps":
        return None if p.avoid_stairs else d * p.stairs_multiplier + p.stairs_penalty_m / n
    if e.type == "ramp":
        return None if p.avoid_ramps else d * p.ramp_multiplier + p.ramp_penalty_m / n
    if e.type == "elevator":
        return None if p.avoid_elevators else p.elevator_penalty_m
    return d * (p.street_multiplier if e.type == "street" else 1.0)


def _grid(g):
    if g._grid is None:
        grid = {}
        for n in g.nodes.values():
            grid.setdefault((int(n.lat / 0.0005), int(n.lon / 0.0005)), []).append(n)
        g._grid = grid
    return g._grid


def snap(g, lat, lon, max_m, level=None):
    grid = _grid(g)
    dl = max_m / 111000.0
    dn = dl / max(0.1, math.cos(math.radians(lat)))
    best = None
    for i in range(int((lat - dl) / 0.0005) - 1, int((lat + dl) / 0.0005) + 2):
        for j in range(int((lon - dn) / 0.0005) - 1, int((lon + dn) / 0.0005) + 2):
            for n in grid.get((i, j), ()):
                if level is not None and n.level != level:
                    continue
                d = haversine(lat, lon, n.lat, n.lon)
                if best is None or d < best[0]:
                    best = (d, n)
    if best is None or best[0] > max_m:
        raise RoutingError("snap_too_far", f"No pedestrian graph node within {max_m:.0f} m" + (f" on level {fmt_level(level)}" if level is not None else "") + ".",
                           {"nearest_m": round(best[0], 1) if best else None, "lat": lat, "lon": lon})
    return best[1], best[0]


def astar(g, start, goal, mode, p):
    goal_n = g.nodes[goal]
    gc, prev, closed = {start: 0.0}, {}, set()
    h = lambda nid: haversine(g.nodes[nid].lat, g.nodes[nid].lon, goal_n.lat, goal_n.lon)
    heap = [(h(start), 0.0, start)]
    while heap:
        _, c, u = heapq.heappop(heap)
        if u in closed:
            continue
        if u == goal:
            path = []
            while u in prev:
                e = prev[u]
                path.append(e)
                u = e.src
            return path[::-1]
        closed.add(u)
        for e in g.adj[u]:
            w = edge_cost(e, mode, p)
            if w is None or e.dst in closed:
                continue
            nc = c + w
            if nc < gc.get(e.dst, float("inf")):
                gc[e.dst], prev[e.dst] = nc, e
                heapq.heappush(heap, (nc + h(e.dst), nc, e.dst))
    return None


def _duration(e):
    if e.type == "elevator":
        return ELEVATOR_SECONDS
    if e.type == "steps":
        return e.distance / (SPEED["steps_up"] if (e.vertical or {}).get("direction") == "up" else SPEED["steps_down"])
    return e.distance / (SPEED["ramp"] if e.type == "ramp" else SPEED["walk"])


def level_label(lv):
    if lv is None:
        return "unknown level"
    return "Ground Level" if lv == 0 else f"Level {fmt_level(lv)}"


def _span_bearing(geom, first=True):
    pts = geom if first else geom[::-1]
    for q in pts[1:]:
        if haversine(pts[0][0], pts[0][1], q[0], q[1]) >= 4:
            b = bearing(pts[0][0], pts[0][1], q[0], q[1])
            return b if first else (b + 180) % 360
    return None


def build_segments(g, edges, node_ids):
    segs, cur, cum = [], None, 0.0
    for e in edges:
        v = e.vertical
        key = (e.type, e.id if e.type == "elevator" else (e.way_id if v else None), None if v else e.name)
        if cur is None or cur["_k"] != key:
            cur = dict(_k=key, type=e.type, name=e.name, surface=e.surface, distance=0.0, duration=0.0,
                       way_ids=[], edge_ids=[], node_ids=[e.src], start_m=cum, transition=None, _vs=[v] if v else [])
            segs.append(cur)
        cur["distance"] += e.distance
        cur["duration"] += _duration(e)
        cur["edge_ids"].append(e.id)
        cur["node_ids"].append(e.dst)
        if e.way_id is not None and e.way_id not in cur["way_ids"]:
            cur["way_ids"].append(e.way_id)
        cum += e.distance
        cur["end_m"] = cum
    merged = []   # flights of one staircase complex (flight, short landing, flight...) are ONE transition for the user
    def absorb(m, s_):
        m["distance"] += s_["distance"]; m["duration"] += s_["duration"]; m["end_m"] = s_["end_m"]
        m["edge_ids"] += s_["edge_ids"]; m["node_ids"] += s_["node_ids"][1:]
        m["way_ids"] += [w for w in s_["way_ids"] if w not in m["way_ids"] or s_["_vs"]]; m["_vs"] += s_["_vs"]
    for s_ in segs:
        m = merged[-1] if merged else None
        mm = merged[-2] if len(merged) > 1 else None
        if (m and not m["_vs"] and mm and mm["_vs"] and s_["_vs"] and mm["type"] == s_["type"] == "steps"
                and m["distance"] <= MAX_LANDING_M):       # landing between two flights of the same staircase
            absorb(mm, m); merged.pop(); absorb(mm, s_)
            continue
        if m and s_["_vs"] and m["_vs"] and s_["type"] == m["type"] != "elevator":
            absorb(m, s_)
        else:
            merged.append(s_)
    segs = merged
    carry = None
    for i, s in enumerate(segs):
        s["index"] = i
        pts = [g.nodes[n] for n in s["node_ids"]]
        s["geometry"] = [[p.lat, p.lon] for p in pts]
        s["bearing_start"], s["bearing_end"] = _span_bearing(s["geometry"], True), _span_bearing(s["geometry"], False)
        vs = s.pop("_vs")
        s.pop("_k")
        known = [p.level for p in pts if p.level is not None]
        if vs:
            fl = pts[0].level if pts[0].level is not None else vs[0]["from_level"]
            tl = pts[-1].level if pts[-1].level is not None else vs[-1]["to_level"]
            conflict = any(v["direction_source"] == "conflict" for v in vs)
            dirs = {v["direction"] for v in vs}
            if conflict:
                direction, dsrc = None, "conflict"
            elif len(dirs) == 1 and None not in dirs:
                direction, dsrc = dirs.pop(), vs[0]["direction_source"]
            elif fl is not None and tl is not None and fl != tl:
                direction, dsrc = ("up" if tl > fl else "down"), "inferred_from_end_levels"
            else:
                direction, dsrc = None, None
            counts = [v["step_count"] for v in vs if v["kind"] == "steps"]
            s["start_level"], s["end_level"], s["level_source"] = fl, tl, "transition_tags"
            s["transition"] = dict(kind=vs[0]["kind"], direction=direction, from_level=fl, to_level=tl,
                                   step_count=sum(counts) if counts and all(counts) else None, way_id=vs[0]["way_id"], way_ids=list(s["way_ids"]), osm_node=vs[0].get("osm_node"),
                                   flights=len(vs) if vs[0]["kind"] == "steps" else None, direction_source=dsrc,
                                   levels_known=fl is not None and tl is not None and fl != tl and not conflict)
        elif known:
            s["start_level"], s["end_level"], s["level_source"] = known[0], known[-1], "osm_tags"
        else:
            s["start_level"] = s["end_level"] = carry
            s["level_source"] = "carried_from_previous" if carry is not None else "unknown"
        if s["end_level"] is not None:
            carry = s["end_level"]
        s["start_level_label"], s["end_level_label"] = level_label(s["start_level"]), level_label(s["end_level"])
        s["distance"], s["duration"], s["start_m"], s["end_m"] = (round(s[k], 1) for k in ("distance", "duration", "start_m", "end_m"))
    return segs


def _elevation(g, node_ids, transitions):
    pts = [g.nodes[n] for n in node_ids]
    if not transitions:
        return dict(source="not_applicable", ascent_m=0.0, descent_m=0.0, note="No vertical transitions on this route.")
    asc = desc = 0.0
    for t in transitions:
        a, b = g.nodes[t["_a"]], g.nodes[t["_b"]]
        if a.ele is None or b.ele is None:
            return dict(source="unavailable", ascent_m=None, descent_m=None,
                        note="No measured elevation (OSM `ele` tags or DEM) for transition endpoints; showing relative levels only.")
        dz = b.ele - a.ele
        asc += max(dz, 0)
        desc += max(-dz, 0)
    return dict(source="osm_ele_tag", ascent_m=round(asc, 1), descent_m=round(desc, 1), note="From OSM ele tags at transition endpoints.")


def find_route(g, o, d, mode="elevation_aware", profile=None, origin_level=None, dest_level=None, heading=None):
    from .instructions import generate
    p = profile or Profile()
    if mode not in ("standard_2d", "elevation_aware"):
        raise RoutingError("invalid_mode", "mode must be standard_2d or elevation_aware")
    for lat, lon in (o, d):
        if not (isinstance(lat, (int, float)) and isinstance(lon, (int, float)) and -90 <= lat <= 90 and -180 <= lon <= 180) or math.isnan(lat + lon):
            raise RoutingError("invalid_coordinates", "Latitude must be in [-90,90] and longitude in [-180,180].", {"lat": lat, "lon": lon})
    if not g.nodes:
        raise RoutingError("empty_graph", "The pedestrian graph for this area is empty.")
    s, sd = snap(g, o[0], o[1], p.max_snap_m, origin_level)
    t, td = snap(g, d[0], d[1], p.max_snap_m, dest_level)
    if g.component[s.id] != g.component[t.id]:
        raise RoutingError("disconnected", "Origin and destination are on physically disconnected pedestrian networks (no shared OSM nodes or verified vertical connection).",
                           dict(origin_node=s.id, destination_node=t.id, origin_component_size=g.component_sizes[g.component[s.id]],
                                destination_component_size=g.component_sizes[g.component[t.id]]))
    path = [] if s.id == t.id else astar(g, s.id, t.id, mode, p)
    if path is None:
        hint = None
        if mode == "elevation_aware" and (p.avoid_stairs or p.avoid_ramps or p.avoid_elevators):
            relaxed = Profile(**{**p.__dict__, "avoid_stairs": False, "avoid_ramps": False, "avoid_elevators": False})
            if astar(g, s.id, t.id, mode, relaxed):
                raise RoutingError("no_route_with_profile", "A route exists only through connections this profile avoids (e.g. stairs). No accessible alternative exists in the OSM data.",
                                   dict(profile=p.name, origin_node=s.id, destination_node=t.id))
        raise RoutingError("no_route", "No valid pedestrian route between the snapped nodes.", dict(origin_node=s.id, destination_node=t.id))
    node_ids = [s.id] + [e.dst for e in path]
    segs = build_segments(g, path, node_ids)
    trans = []
    for sg in segs:
        if sg["transition"]:
            tt = sg["transition"]
            tt["status"], tt["notes"] = assess(g, tt["levels_known"], tt["direction"], tt["direction_source"], tuple(tt["way_ids"]), tt.get("osm_node"))
            trans.append(dict(sg["transition"], segment_index=sg["index"], at=sg["geometry"][0], _a=sg["node_ids"][0], _b=sg["node_ids"][-1]))
    dist = sum(e.distance for e in path)
    warns, seen = [], set()
    for e in path:
        for c in g.way_warnings.get(e.way_id, []):
            if (e.way_id, c) not in seen:
                seen.add((e.way_id, c))
                warns.append(dict(code=c, way_id=e.way_id, message=next((w["message"] for w in g.warnings if w["code"] == c and w.get("way_id") == e.way_id), c)))
    if sd > 15 or td > 15:
        warns.append(dict(code="snapped_far", message=f"Endpoints snapped {sd:.0f} m / {td:.0f} m to the nearest pedestrian node."))
    for sg in segs:
        if sg["level_source"] == "carried_from_previous":
            warns.append(dict(code="level_carried", message="Level for a segment is carried from the previous segment (no level tags).", segment_index=sg["index"]))
    for a_, b_ in zip(segs, segs[1:]):
        if not a_["transition"] and not b_["transition"] and a_["end_level"] is not None and b_["start_level"] is not None and a_["end_level"] != b_["start_level"]:
            warns.append(dict(code="unverified_level_jump", node_id=b_["node_ids"][0], segment_index=b_["index"],
                              message=f"Route passes a shared OSM node where ways are tagged on different layers ({level_label(a_['end_level'])} -> {level_label(b_['start_level'])}) with no stairs, ramp or elevator. Connected in OSM, but the level change is unverified."))
    have = {(x["code"], x.get("node_id")) for x in warns}
    for sg in segs:
        for n_ in sg["node_ids"]:
            for w_ in g.warnings:
                if w_["code"] in ("level_conflict_at_shared_node", "elevator_level_tag_mismatch") and str(w_.get("osm_node")) == n_.split("@")[0]:
                    if w_["code"] == "level_conflict_at_shared_node" and ("unverified_level_jump", n_) in have:
                        continue
                    if (w_["code"], w_.get("osm_node")) not in have:
                        have.add((w_["code"], w_.get("osm_node")))
                        warns.append(dict(code=w_["code"], node_id=n_, message=w_["message"]))
    elev = _elevation(g, node_ids, trans)
    if elev["source"] == "unavailable":
        warns.append(dict(code="elevation_unavailable", message=elev["note"]))
    profile_pts, cum = [], 0.0
    lvl = None
    for i, nid in enumerate(node_ids):
        n = g.nodes[nid]
        lvl = n.level if n.level is not None else lvl
        profile_pts.append(dict(d=round(cum, 1), level=lvl, level_known=n.level is not None, ele=n.ele, ele_source=n.ele_source))
        if i < len(path):
            cum += path[i].distance
    for t_ in trans:
        t_.pop("_a")
        t_.pop("_b")
    res = dict(mode=mode, profile=p.name,
               origin=dict(requested=list(o), snapped=[s.lat, s.lon], snap_m=round(sd, 1), node=s.id, level=s.level),
               destination=dict(requested=list(d), snapped=[t.lat, t.lon], snap_m=round(td, 1), node=t.id, level=t.level),
               distance_m=round(dist, 1), duration_s=round(sum(_duration(e) for e in path)),
               geometry=[[g.nodes[n].lat, g.nodes[n].lon] for n in node_ids], node_ids=node_ids,
               edge_ids=[e.id for e in path], way_ids=[e.way_id for e in path],
               segments=segs, transitions=trans, elevation=elev, elevation_profile=profile_pts, warnings=warns)
    res["instructions"] = generate(segs, heading)
    return res
