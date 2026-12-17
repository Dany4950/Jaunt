"""Preprocess data/osm/*.json -> data/processed/<area>.graph.json plus a data-quality report."""
import json, pathlib, sys
root = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "backend"))
from jaunt.osm_graph import build_graph

files = sorted((root / "data" / "osm").glob("*.json"))
if not files:
    sys.exit("No extracts in data/osm/. Run scripts/fetch_osm.py or add real OSM JSON files.")
(root / "data" / "processed").mkdir(exist_ok=True)
for f in files:
    g = build_graph(json.loads(f.read_text()), f.stem, f.stem.replace("_", " ").title())
    (root / "data" / "processed" / f"{f.stem}.graph.json").write_text(json.dumps(g.to_dict()))
    (root / "data" / "processed" / f"{f.stem}.quality.json").write_text(json.dumps(dict(stats=g.stats, warnings=g.warnings), indent=1))
    print(f.stem, json.dumps(g.stats))
