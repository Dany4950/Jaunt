"""!!! TEST-ONLY SYNTHETIC FIXTURE !!!
Tiny hand-written OSM-style data at lat~1.0, lon~1.0 (not any real place). It exists solely to unit-test the
graph builder and router. It is never loaded by the app and must never be presented as real navigation data.
IDs start at 9_000_000 so they cannot be mistaken for real OSM ids."""
B = 9_000_000
C = {1: (1.0000, 1.0000), 2: (1.0000, 1.0010), 3: (1.0000, 1.0020), 4: (1.0000, 1.0030), 12: (1.0000, 1.0040),
     5: (1.0003, 1.0010), 6: (1.0003, 1.0020), 7: (1.0003, 1.0030), 8: (1.0003, 1.0040),
     10: (0.9997, 1.0025), 11: (1.0006, 1.0025), 15: (0.9995, 1.0000), 16: (0.9990, 1.0050), 17: (0.9993, 1.0050),
     18: (1.0000, 0.9990), 20: (1.0003, 0.9990), 21: (1.0006, 0.9990)}
W = {  # way id -> (node list, tags)
    1: ([1, 2, 3, 4], {"highway": "footway", "footway": "sidewalk"}),                     # ground
    2: ([2, 5], {"highway": "steps", "incline": "up", "step_count": "24"}),                  # stairs ground->elevated
    3: ([5, 6, 7, 8], {"highway": "footway", "bridge": "yes", "layer": "1"}),               # elevated path
    5: ([4, 7], {"highway": "footway", "ramp": "yes", "incline": "6%"}),                    # ramp (longer detour)
    6: ([10, 11], {"highway": "footway", "bridge": "yes", "layer": "2"}),                   # overlaps 1 & 3, shares no node
    8: ([4, 12], {"highway": "footway"}),                                                    # ground to elevator
    10: ([12, 8], {"highway": "footway", "bridge": "yes", "layer": "1"}),                   # elevated from elevator
    11: ([1, 15], {"highway": "steps"}),                                                     # dead-end steps (unverified)
    12: ([16, 17], {"highway": "steps", "incline": "up"}),                                   # isolated steps
    13: ([1, 18], {"highway": "footway", "bridge": "yes"}),                                  # bridge, NO layer
    15: ([18, 20], {"highway": "steps"}),                                                    # steps, no incline, unknown start level
    16: ([20, 21], {"highway": "footway"}),
}


def osm():
    els = []
    for k, (lat, lon) in C.items():
        tags = {"highway": "elevator"} if k == 12 else {}
        els.append(dict(type="node", id=B + k, lat=lat, lon=lon, **({"tags": tags} if tags else {})))
    for k, (ns, tags) in W.items():
        els.append(dict(type="way", id=B + 1000 + k, nodes=[B + n for n in ns], tags=tags))
    return {"elements": els}


def way(k):
    return B + 1000 + k


def pt(k):
    return C[k]
