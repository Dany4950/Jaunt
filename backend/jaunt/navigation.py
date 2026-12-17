"""Live-navigation progress. GPS cannot observe vertical movement, so level changes are only
auto-accepted when the user is later found on a subsequent segment; otherwise confirmation is requested."""
from .geo import haversine
from .router import level_label

OFF_ROUTE_M = 40.0
CONFIRM_RADIUS_M = 12.0


def progress(route, lat, lon, heading=None, confirmed=()):
    geom = route["geometry"]
    cum = [0.0]
    for a, b in zip(geom, geom[1:]):
        cum.append(cum[-1] + haversine(a[0], a[1], b[0], b[1]))
    dists = [haversine(lat, lon, p[0], p[1]) for p in geom]
    idx = min(range(len(geom)), key=dists.__getitem__)
    if dists[idx] > OFF_ROUTE_M:
        return dict(status="off_route", recalculate=True, distance_from_route_m=round(dists[idx], 1))
    segs = route["segments"]
    # map node index -> segment
    node_pos, k = [], 0
    for s in segs:
        node_pos.append((k, k + len(s["node_ids"]) - 1))
        k += len(s["node_ids"]) - 1
    # at a shared boundary node prefer the LATER segment (the one the user is about to traverse)
    cur = next(i for i in range(len(node_pos) - 1, -1, -1) if node_pos[i][0] <= idx <= node_pos[i][1])
    level, level_conf, need_confirm = segs[0]["start_level"], "route_start", None
    for i, s in enumerate(segs):
        if not s["transition"]:
            continue
        start_m, end_m = cum[node_pos[i][0]], cum[node_pos[i][1]]
        if i < cur:                                   # user is later on the route: accepted by proximity
            level, level_conf = s["end_level"], "gps_proximity"
        elif i in confirmed:
            level, level_conf = s["end_level"], "user_confirmed"
        elif cum[idx] >= start_m - CONFIRM_RADIUS_M:  # at/inside/just before the transition: GPS can't see vertical motion
            need_confirm = i
    nxt_t = next((s for s in segs[cur:] if s["transition"] and s["index"] >= cur), None)
    cands = [x for x in route["instructions"] if x["type"] != "arrive" and x["segment_index"] <= cur]
    instr = cands[-1] if cands else route["instructions"][-1]
    return dict(status="on_route", segment_index=cur, instruction=instr,
                distance_to_next_action_m=round(max(0.0, cum[node_pos[cur][1]] - cum[idx]), 1),
                remaining_m=round(cum[-1] - cum[idx], 1), progress=round(cum[idx] / cum[-1], 3) if cum[-1] else 1.0,
                current_level=level, current_level_label=level_label(level), level_confidence=level_conf,
                needs_confirmation=need_confirm, next_transition=nxt_t["transition"] if nxt_t else None,
                next_transition_segment_index=nxt_t["index"] if nxt_t else None,
                next_transition_distance_m=round(max(0.0, cum[node_pos[nxt_t["index"]][0]] - cum[idx]), 1) if nxt_t else None,
                recalculate=False)
