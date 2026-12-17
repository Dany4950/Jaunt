"""Download real OSM pedestrian data from Overpass into data/osm/<area>.json.
Usage: python scripts/fetch_osm.py [high_line|brooklyn_bridge|all]   (needs network access to overpass-api.de)
Bounding boxes are (south, west, north, east); extend if you want more coverage."""
import json, sys, urllib.parse, urllib.request, pathlib

AREAS = {"high_line": (40.7385, -74.0095, 40.7510, -73.9990),
         "brooklyn_bridge": (40.6990, -74.0080, 40.7150, -73.9870)}
Q = """[out:json][timeout:120];
(way["highway"]({s},{w},{n},{e});
 node["highway"="elevator"]({s},{w},{n},{e}););
(._;>;); out body qt;"""


def fetch(name):
    s, w, n, e = AREAS[name]
    data = urllib.parse.urlencode({"data": Q.format(s=s, w=w, n=n, e=e)}).encode()
    with urllib.request.urlopen("https://overpass-api.de/api/interpreter", data, timeout=180) as r:
        out = pathlib.Path(__file__).resolve().parents[1] / "data" / "osm" / f"{name}.json"
        out.write_bytes(r.read())
        print("wrote", out, out.stat().st_size, "bytes")


if __name__ == "__main__":
    for a in (AREAS if len(sys.argv) < 2 or sys.argv[1] == "all" else [sys.argv[1]]):
        fetch(a)
