"""Verification status of vertical transitions, and stair-complex grouping. Backend-only knowledge, exposed to clients.

status:
  verified              levels known and different, direction known, no conflicting tags
  incomplete_metadata   connection is real (shared OSM nodes) but levels and/or direction are not fully stated
  conflicting_metadata  OSM tags contradict each other (e.g. incline vs layers, elevator level tag vs joined ways)
"""
import heapq
from .osm_graph import fmt_level

INCOMPLETE = {"transition_levels_unknown", "transition_direction_unknown"}
CONFLICT = {"incline_contradicts_levels", "elevator_level_tag_mismatch"}
INFO_ONLY = {"vertical_same_level", "area_polygon_skipped"}
MAX_LANDING_M = 15.0


def assess(g, levels_known, direction, direction_source, way_ids=(), osm_node=None):
    notes, seen = [], set()
    for w in g.warnings:
        wid, on = w.get("way_id"), w.get("osm_node")
        if (wid is not None and wid in way_ids) or (osm_node is not None and on == osm_node):
            k = (w["code"], wid, on)
            if k not in seen:
                seen.add(k)
                notes.append(dict(code=w["code"], message=w["message"], severity=w["severity"]))
    codes = {n["code"] for n in notes}
    if direction_source == "conflict" or codes & CONFLICT:
        status = "conflicting_metadata"
    elif not levels_known or direction is None or codes & INCOMPLETE:
        status = "incomplete_metadata"
    else:
        status = "verified"
    return status, notes


def _vertical_ways(g):
    ways = {}
    for es in g.adj.values():
        for e in es:
            if e.vertical and e.way_id is not None and e.id.endswith("f"):
                ways.setdefault(e.way_id, []).append(e)
    out = {}
    for wid, es in ways.items():
        es.sort(key=lambda e: int(e.id.split("/")[1][:-1]))
        out[wid] = dict(kind=es[0].type, first=es[0].src, last=es[-1].dst, edges=es, v=es[0].vertical)
    return out


def _near(g, start, limit):
    """Nodes reachable from `start` within `limit` metres over NON-vertical edges (real graph edges only)."""
    best, heap = {start: 0.0}, [(0.0, start)]
    while heap:
        d, u = heapq.heappop(heap)
        if d > best.get(u, 1e18):
            continue
        for e in g.adj[u]:
            if e.vertical:
                continue
            nd = d + e.distance
            if nd <= limit and nd < best.get(e.dst, 1e18):
                best[e.dst] = nd
                heapq.heappush(heap, (nd, e.dst))
    return best


def vertical_complexes(g):
    """Group staircase flights joined by shared nodes or short walkable landings into one entry (same rule as route merging)."""
    vw = _vertical_ways(g)
    parent = {w: w for w in vw}

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    ends = {}
    for w, d in vw.items():
        for n in (d["first"], d["last"]):
            ends.setdefault(n, []).append(w)
    for w, d in vw.items():
        if d["kind"] != "steps":
            continue
        for n in (d["first"], d["last"]):
            for m in _near(g, n, MAX_LANDING_M):
                for w2 in ends.get(m, []):
                    if w2 != w and vw[w2]["kind"] == "steps":
                        parent[find(w2)] = find(w)
    groups = {}
    for w in vw:
        groups.setdefault(find(w), []).append(w)
    out = []
    for ws in groups.values():
        ws.sort()
        kind = vw[ws[0]]["kind"]
        nodes = [g.nodes[n] for w in ws for n in (vw[w]["first"], vw[w]["last"])]
        lv = {n.level for n in nodes if n.level is not None}
        known = sorted(lv)
        levels_known = len(known) >= 2
        low, high = (known[0], known[-1]) if levels_known else (None, None)
        dsrc = [vw[w]["v"]["direction_source"] for w in ws]
        conflict = "conflict" in dsrc
        direction = "up" if levels_known and not conflict else None     # from_level -> to_level is the upward way
        counts = [vw[w]["v"]["step_count"] for w in ws if kind == "steps"]
        status, notes = assess(g, levels_known, direction, "conflict" if conflict else "levels", ws)
        pts = [(n.lat, n.lon) for n in nodes]
        out.append(dict(id=f"{kind}:{ws[0]}", kind=kind, way_id=ws[0], way_ids=ws, flights=len(ws) if kind == "steps" else None,
                        lat=sum(p[0] for p in pts) / len(pts), lon=sum(p[1] for p in pts) / len(pts),
                        from_level=low, to_level=high, levels_known=levels_known, direction=direction,
                        step_count=sum(counts) if counts and all(counts) else None, status=status, notes=notes,
                        data_warnings=sorted({n["code"] for n in notes})))
    seen = set()
    for es in g.adj.values():
        for e in es:
            if e.type == "elevator" and e.vertical["osm_node"] not in seen:
                seen.add(e.vertical["osm_node"])
                on = e.vertical["osm_node"]
                lv = sorted({x.vertical["from_level"] for xs in g.adj.values() for x in xs if x.type == "elevator" and x.vertical["osm_node"] == on})
                n = g.nodes[e.src]
                status, notes = assess(g, len(lv) >= 2, "up", "levels_of_attached_ways", (), on)
                out.append(dict(id=f"elevator:{on}", kind="elevator", way_id=None, way_ids=[], osm_node=on, flights=None, lat=n.lat, lon=n.lon,
                                from_level=lv[0], to_level=lv[-1], levels_known=len(lv) >= 2, direction="up", step_count=None,
                                status=status, notes=notes, data_warnings=sorted({x["code"] for x in notes})))
    return sorted(out, key=lambda x: (-x["lat"], x["id"]))
