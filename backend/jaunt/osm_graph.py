"""Build a directed pedestrian graph from an Overpass-style OSM JSON extract.

Rules enforced here (see docs/ARCHITECTURE.md):
 * Edges come ONLY from consecutive node refs inside one OSM way. Geometry proximity never connects anything.
 * Nodes are keyed by OSM node id, so overlapping-but-unshared paths remain separate components.
 * Level tags (`level`, `layer`) are relative topology clues, never altitudes.
 * Steps/ramps become routable only if BOTH end nodes are shared with another walkable way.
 * Elevators: a node tagged highway=elevator shared by ways on >=2 distinct known levels is split into
   one graph node per level, joined by elevator edges. Nothing is invented where this evidence is missing.
"""
from __future__ import annotations
from collections import defaultdict
from .geo import haversine
from .model import Node, Edge, Graph, compute_components

WALKABLE = {"footway", "path", "steps", "pedestrian", "cycleway", "bridleway", "track", "living_street",
            "residential", "service", "unclassified", "tertiary", "secondary", "primary", "corridor",
            "elevator", "road"}
YES = {"yes", "designated", "permit"}


def _num(s):
    try:
        return float(str(s).strip())
    except (TypeError, ValueError):
        return None


def fmt_level(x):
    return str(int(x)) if x is not None and float(x) == int(x) else str(x)


def foot_ok(t):
    hw = t.get("highway")
    if hw not in WALKABLE:
        return False
    foot = t.get("foot")
    if foot in ("no", "private"):
        return False
    if t.get("access") in ("no", "private") and foot not in YES:
        return False
    if hw in ("cycleway", "bridleway") and foot not in YES:
        return False
    return True


def parse_level(t):
    """-> (value|None, source). Missing layer on a plain way = OSM default 0; on bridge/tunnel = unknown."""
    lv = t.get("level")
    if lv is not None:
        if ";" in lv:
            return None, "ambiguous"
        v = _num(lv)
        if v is not None:
            return v, "level"
    ly = t.get("layer")
    if ly is not None and _num(ly) is not None:
        return _num(ly), "layer"
    if t.get("bridge") not in (None, "no") or t.get("tunnel") not in (None, "no"):
        return None, "missing"
    return 0.0, "layer_default"


def classify(t, lv):
    hw = t.get("highway")
    if hw == "steps":
        return "steps"
    if hw == "elevator":
        return "elevator"
    if t.get("ramp") == "yes":
        return "ramp"
    if t.get("tunnel") not in (None, "no") or (lv is not None and lv < 0 and hw in ("footway", "path", "pedestrian")):
        return "underpass"
    if t.get("bridge") not in (None, "no"):
        return "bridge"
    if hw == "pedestrian":
        return "pedestrian_area"
    if hw == "footway" and t.get("footway") in ("sidewalk", "crossing"):
        return "sidewalk"
    if hw in ("footway", "path", "cycleway", "track", "corridor", "bridleway"):
        return "footway"
    return "street"


def parse_incline(t):
    v = t.get("incline")
    if v is None:
        return None
    v = v.strip().lower()
    if v == "up":
        return "up"
    if v == "down":
        return "down"
    n = _num(v.rstrip("%°"))
    if n is None or n == 0:
        return None
    return "up" if n > 0 else "down"


def build_graph(osm, area_id, name=None):
    g = Graph(area_id, name or area_id)
    elements = osm["elements"] if isinstance(osm, dict) else osm
    raw, ways = {}, []
    for el in elements:
        if el.get("type") == "node":
            raw[el["id"]] = (el["lat"], el["lon"], el.get("tags", {}))
        elif el.get("type") == "way":
            ways.append(el)
    for w in ways:  # support `out geom`
        geom = w.get("geometry")
        if geom and w.get("nodes") and len(geom) == len(w["nodes"]):
            for nid, p in zip(w["nodes"], geom):
                if p and nid not in raw:
                    raw[nid] = (p["lat"], p["lon"], {})

    info, skipped = {}, 0
    for w in ways:
        t = w.get("tags", {})
        if "highway" not in t:
            continue
        if not foot_ok(t):
            skipped += 1
            continue
        if t.get("area") == "yes":
            g.warn("area_polygon_skipped", "Pedestrian area polygon not routed (no inferred internal connections).", "info", way_id=w["id"])
            continue
        lv, src = parse_level(t)
        typ = classify(t, lv)
        refs = w.get("nodes", [])
        if typ in ("steps", "ramp") or t.get("highway") == "elevator":
            runs = [(0, refs)] if all(n in raw for n in refs) and len(refs) >= 2 else []
            if not runs:
                g.warn("vertical_way_incomplete", "Vertical way has nodes missing from extract; dropped.", way_id=w["id"])
        else:
            runs, cur, start = [], [], 0
            for i, n in enumerate(refs):
                if n in raw:
                    if not cur:
                        start = i
                    cur.append(n)
                else:
                    if len(cur) >= 2:
                        runs.append((start, cur))
                    cur = []
            if len(cur) >= 2:
                runs.append((start, cur))
            if any(n not in raw for n in refs):
                g.warn("way_incomplete_extract", "Way references nodes outside the extract; split at the gap (no edge across it).", way_id=w["id"])
        if not runs:
            continue
        if src == "missing":
            g.warn("missing_level_metadata", "Bridge/tunnel way has no layer or level tag; level unknown.", way_id=w["id"])
        elif src == "ambiguous":
            g.warn("multi_level_way_ambiguous", "Way has a multi-valued level tag; level treated as unknown.", way_id=w["id"])
        info[w["id"]] = dict(tags=t, level=lv, lsrc=src, type=typ, runs=runs, vertical=typ in ("steps", "ramp"))

    touch = defaultdict(set)      # osm node -> way ids (walkable, any kind)
    levels = defaultdict(dict)    # osm node -> {level: (source, way_id)} from NON-vertical ways
    for wid, i in info.items():
        for _, run in i["runs"]:
            for n in run:
                touch[n].add(wid)
                if not i["vertical"] and i["type"] != "elevator" and i["level"] is not None:
                    levels[n].setdefault(i["level"], (i["lsrc"], wid))

    # elevator splitting
    split = {}
    for n, lv in levels.items():
        if raw[n][2].get("highway") == "elevator" and len(lv) >= 2:
            split[n] = sorted(lv)
    for n, lvls in split.items():
        tag = raw[n][2].get("level")
        if tag is not None:
            try:
                tagged = sorted(float(x) for x in tag.split(";"))
            except ValueError:
                tagged = None
            if tagged != lvls:
                g.warn("elevator_level_tag_mismatch", "Elevator node's own level tag does not match the layers of the ways it joins; connection is real (shared node) but the stated levels are unreliable.",
                       osm_node=n, elevator_level_tag=tag, joined_way_levels=lvls)
    for n, lv in levels.items():
        if n not in split and len(lv) >= 2:
            g.warn("level_conflict_at_shared_node", "Ways on different levels share a node (not an elevator); node level unknown.",
                   osm_node=n, levels=sorted(lv), way_ids=sorted(touch[n]))

    def node_level(n):
        if n in split:
            return None
        lv = levels.get(n, {})
        if len(lv) == 1:
            lvv = next(iter(lv))
            return lvv, lv[lvv][0]
        return None

    # validate vertical ways
    ok_vertical = {}
    for wid, i in info.items():
        if not i["vertical"]:
            continue
        refs = i["runs"][0][1]
        a, b = refs[0], refs[-1]
        if any(len(touch[n] - {wid}) == 0 for n in (a, b)):
            g.warn("vertical_endpoint_unverified", f"{i['type']} way has an end node not shared with any other walkable way; not routable.",
                   way_id=wid, kind=i["type"])
            continue
        if a in split or b in split:
            g.warn("vertical_at_elevator_ambiguous", "Vertical way attached to a level-split elevator node; dropped.", way_id=wid)
            continue
        la, lb = node_level(a), node_level(b)
        la_v, lb_v = (la[0] if la else None), (lb[0] if lb else None)
        inc = parse_incline(i["tags"])
        by_levels = None
        if la_v is not None and lb_v is not None and la_v != lb_v:
            by_levels = "up" if lb_v > la_v else "down"
        if inc and by_levels and inc != by_levels:
            g.warn("incline_contradicts_levels", "Incline tag disagrees with end-node levels; direction left unknown rather than guessed.", way_id=wid)
            direction, dsrc = None, "conflict"
        else:
            direction, dsrc = (inc, "incline_tag") if inc else ((by_levels, "inferred_from_levels") if by_levels else (None, None))
        if la_v is None or lb_v is None:
            g.warn("transition_levels_unknown", "Vertical way end level(s) unknown; transition direction/levels not asserted.", way_id=wid, kind=i["type"])
        elif la_v == lb_v:
            g.warn("vertical_same_level", f"{i['type']} connects endpoints with the same level value.", "info", way_id=wid)
        if direction is None and dsrc != "conflict":
            g.warn("transition_direction_unknown", "No incline tag and levels unknown; ascent/descent cannot be stated.", way_id=wid)
        ok_vertical[wid] = dict(a=la_v, b=lb_v, dir=direction, dsrc=dsrc)

    vertical_nodes = {n for wid in ok_vertical for n in (info[wid]["runs"][0][1][0], info[wid]["runs"][0][1][-1])} | set(split)
    for wid, i in info.items():  # elevated path heuristic
        lvl = i["level"]
        if i["type"] == "bridge" and ((i["tags"].get("bridge") == "viaduct") or
                                      (lvl is not None and lvl >= 1 and any(n in vertical_nodes for _, r in i["runs"] for n in r))):
            i["type"] = "elevated_path"

    changed = True
    while changed:   # propagate along shared OSM nodes only (never geometry): bridge ways at level>=1 joined to a verified elevated path
        changed = False
        elev_nodes = defaultdict(set)
        for wid, i in info.items():
            if i["type"] == "elevated_path":
                for _, r in i["runs"]:
                    for n in r:
                        elev_nodes[n].add(i["level"])
        for wid, i in info.items():
            if i["type"] == "bridge" and i["level"] is not None and i["level"] >= 1 and any(i["level"] in elev_nodes[n] for _, r in i["runs"] for n in r):
                i["type"], changed = "elevated_path", True

    def gid(n, lv):
        if n in split:
            return f"{n}@{fmt_level(lv)}" if lv in split[n] else None
        return str(n)

    def ensure(gnode, n, lv):
        if gnode in g.nodes:
            return
        lat, lon, tags = raw[n]
        nl = node_level(n)
        if n in split:
            nl = (lv, levels[n][lv][0])
        ele = _num(tags.get("ele"))
        g.nodes[gnode] = Node(gnode, n, lat, lon, nl[0] if nl else None, nl[1] if nl else "unknown",
                              ele, "osm_ele_tag" if ele is not None else "unavailable")
        g.adj[gnode] = []

    def add(e):
        g.adj[e.src].append(e)

    for wid, i in info.items():
        t, typ = i["tags"], i["type"]
        if i["vertical"] and wid not in ok_vertical:
            continue
        if typ == "elevator":
            continue
        oneway = t.get("oneway:foot")
        for start, run in i["runs"]:
            for k in range(len(run) - 1):
                n1, n2 = run[k], run[k + 1]
                lv = i["level"]
                if i["vertical"]:
                    refs = i["runs"][0][1]
                    g1, g2 = str(n1), str(n2)
                else:
                    g1, g2 = gid(n1, lv), gid(n2, lv)
                    if g1 is None or g2 is None:
                        g.warn("ambiguous_attachment_at_elevator", "Way level unknown at a level-split node; edge skipped.", way_id=wid)
                        continue
                ensure(g1, n1, lv)
                ensure(g2, n2, lv)
                d = haversine(raw[n1][0], raw[n1][1], raw[n2][0], raw[n2][1])
                eid = f"{wid}/{start + k}"
                mk = lambda s, dd, suffix, vert: Edge(eid + suffix, s[0], s[1], wid, typ, d, t.get("name"), t.get("surface"), vert)
                fv = rv = None
                if i["vertical"]:
                    ov = ok_vertical[wid]
                    n_edges = len(i["runs"][0][1]) - 1
                    sc = _num(t.get("step_count"))
                    flip = {"up": "down", "down": "up", None: None}
                    fv = dict(kind=typ, from_level=ov["a"], to_level=ov["b"], direction=ov["dir"], step_count=int(sc) if sc else None,
                              n_edges=n_edges, direction_source=ov["dsrc"], way_id=wid)
                    rv = dict(fv, from_level=ov["b"], to_level=ov["a"], direction=flip[ov["dir"]])
                if oneway != "-1":
                    add(mk((g1, g2), d, "f", fv))
                if oneway not in ("yes", "true", "1"):
                    add(mk((g2, g1), d, "r", rv))

    for n, lvls in split.items():
        for la in lvls:
            for lb in lvls:
                if la == lb:
                    continue
                a, b = gid(n, la), gid(n, lb)
                ensure(a, n, la)
                ensure(b, n, lb)
                add(Edge(f"elev/{n}:{fmt_level(la)}>{fmt_level(lb)}", a, b, None, "elevator", 0.0, raw[n][2].get("name"), None,
                         dict(kind="elevator", from_level=la, to_level=lb, direction="up" if lb > la else "down",
                              step_count=None, n_edges=1, direction_source="levels_of_attached_ways", way_id=None, osm_node=n)))
    for n, tags in raw.items():
        if tags[2].get("highway") == "elevator" and n in touch and n not in split:
            g.warn("elevator_unverified", "Elevator node does not join ways on two distinct known levels; not used.", osm_node=n)
    for n, tags in raw.items():
        if tags[2].get("highway") == "elevator" and n not in touch:
            g.warn("elevator_not_connected", "Elevator node is on no walkable way in this extract (no verified connection); not used.", "info", osm_node=n)
    for wid_, i_ in info.items():
        if i_["type"] == "elevator":
            g.warn("elevator_way_not_routable", "highway=elevator way (cab outline) carries no verified level connection; not used.", "info", way_id=wid_)

    compute_components(g)
    lats = [n.lat for n in g.nodes.values()]
    lons = [n.lon for n in g.nodes.values()]
    if lats:
        g.bbox = (min(lats), min(lons), max(lats), max(lons))
    by_type = defaultdict(int)
    for es in g.adj.values():
        for e in es:
            by_type[e.type] += 1
    ways_all = [w for w in ways if "highway" in w.get("tags", {})]
    g.report = dict(
        total_osm_nodes=len(raw), total_osm_ways=len(ways), highway_ways=len(ways_all), walkable_ways=len(info),
        steps_ways=sum(1 for w in ways if w.get("tags", {}).get("highway") == "steps"),
        ramp_ways=sum(1 for i in info.values() if i["type"] == "ramp"),
        elevator_nodes=sum(1 for t in raw.values() if t[2].get("highway") == "elevator"), elevator_ways=sum(1 for w in ways if w.get("tags", {}).get("highway") == "elevator"),
        elevated_or_bridge_ways=sum(1 for i in info.values() if i["type"] in ("elevated_path", "bridge")),
        elevated_path_ways=sum(1 for i in info.values() if i["type"] == "elevated_path"),
        underpass_ways=sum(1 for i in info.values() if i["type"] == "underpass"),
        missing_node_references=sum(1 for w in ways for n in w.get("nodes", []) if n not in raw),
        ambiguous_or_unknown_transitions=sum(1 for w in g.warnings if w["code"] in ("transition_levels_unknown", "transition_direction_unknown", "incline_contradicts_levels", "vertical_same_level")),
        level_conflict_shared_nodes=sum(1 for w in g.warnings if w["code"] == "level_conflict_at_shared_node"),
        verified_vertical_ways=len(ok_vertical), unverified_vertical_ways=sum(1 for w in g.warnings if w["code"] == "vertical_endpoint_unverified"),
        verified_elevator_connections=len(split), disconnected_components=len(g.component_sizes),
        component_sizes=sorted(g.component_sizes.values(), reverse=True))
    g.stats = dict(nodes=len(g.nodes), directed_edges=sum(by_type.values()), edges_by_type=dict(by_type),
                   components=len(g.component_sizes), largest_component=max(g.component_sizes.values(), default=0),
                   verified_vertical_ways=len(ok_vertical), elevator_nodes_split=len(split), report=g.report,
                   skipped_non_pedestrian_ways=skipped, warning_count=len(g.warnings))
    return g
