import json, os, pathlib
from .osm_graph import build_graph
from .model import Graph


def load_areas(osm_dir, processed_dir):
    """Load each data/osm/<area>.json (real extracts). Uses data/processed/<area>.graph.json when it is newer."""
    areas = {}
    osm_dir, processed_dir = pathlib.Path(osm_dir), pathlib.Path(processed_dir)
    for f in sorted(osm_dir.glob("*.json")):
        proc = processed_dir / f"{f.stem}.graph.json"
        if proc.exists() and proc.stat().st_mtime >= f.stat().st_mtime:
            g = Graph.from_dict(json.loads(proc.read_text()))
        else:
            g = build_graph(json.loads(f.read_text()), f.stem, f.stem.replace("_", " ").title())
            processed_dir.mkdir(parents=True, exist_ok=True)
            proc.write_text(json.dumps(g.to_dict()))
        areas[f.stem] = g
    return areas
