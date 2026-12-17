from __future__ import annotations
from dataclasses import dataclass, field, asdict
from typing import Optional


@dataclass
class Node:
    id: str                      # graph node id: "<osm_id>" or "<osm_id>@<level>" for level-split elevator nodes
    osm_id: int
    lat: float
    lon: float
    level: Optional[float] = None     # relative level from OSM level/layer tags. NOT an altitude.
    level_source: str = "unknown"     # level | layer | layer_default | unknown
    ele: Optional[float] = None       # metres, only if OSM `ele` tag present
    ele_source: str = "unavailable"


@dataclass
class Edge:
    id: str
    src: str
    dst: str
    way_id: Optional[int]
    type: str          # street|sidewalk|footway|steps|ramp|elevator|elevated_path|bridge|underpass|pedestrian_area
    distance: float    # metres (haversine)
    name: Optional[str] = None
    surface: Optional[str] = None
    # Present only on verified vertical connections (steps/ramp/elevator), oriented for THIS directed edge:
    # {kind, from_level, to_level, direction(up|down|None), step_count, n_edges, direction_source}
    vertical: Optional[dict] = None


@dataclass
class Graph:
    area_id: str
    name: str
    nodes: dict = field(default_factory=dict)       # id -> Node
    adj: dict = field(default_factory=dict)         # id -> [Edge]
    warnings: list = field(default_factory=list)    # data-quality findings
    way_warnings: dict = field(default_factory=dict)  # way_id -> [codes]
    stats: dict = field(default_factory=dict)
    bbox: Optional[tuple] = None                    # (south, west, north, east)
    component: dict = field(default_factory=dict)   # node id -> component id
    component_sizes: dict = field(default_factory=dict)
    report: dict = field(default_factory=dict)
    _grid: Optional[dict] = None

    def warn(self, code, message, severity="warning", **details):
        w = {"code": code, "severity": severity, "message": message, **details}
        self.warnings.append(w)
        if details.get("way_id") is not None:
            self.way_warnings.setdefault(details["way_id"], []).append(code)

    def to_dict(self):
        return {
            "area_id": self.area_id, "name": self.name, "bbox": self.bbox,
            "nodes": [asdict(n) for n in self.nodes.values()],
            "edges": [asdict(e) for es in self.adj.values() for e in es],
            "warnings": self.warnings, "way_warnings": {str(k): v for k, v in self.way_warnings.items()},
            "stats": self.stats,
        }

    @classmethod
    def from_dict(cls, d):
        g = cls(d["area_id"], d["name"], bbox=tuple(d["bbox"]) if d.get("bbox") else None)
        for n in d["nodes"]:
            g.nodes[n["id"]] = Node(**n)
            g.adj[n["id"]] = []
        for e in d["edges"]:
            g.adj[e["src"]].append(Edge(**e))
        g.warnings = d["warnings"]
        g.way_warnings = {int(k): v for k, v in d["way_warnings"].items()}
        g.stats = d["stats"]
        g.report = g.stats.get("report", {})
        compute_components(g)
        return g


def compute_components(g: Graph):
    parent = {n: n for n in g.nodes}

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for es in g.adj.values():
        for e in es:
            parent[find(e.src)] = find(e.dst)
    g.component, g.component_sizes = {}, {}
    for n in g.nodes:
        r = find(n)
        g.component[n] = r
        g.component_sizes[r] = g.component_sizes.get(r, 0) + 1
