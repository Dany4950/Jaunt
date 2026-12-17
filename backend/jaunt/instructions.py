"""Turn route segments into natural-language instructions. Nothing here knows about any location."""
from .geo import angle_diff, cardinal
from .osm_graph import fmt_level

KIND = {"steps": ("stairs", "Staircase"), "ramp": ("ramp", "Ramp"), "elevator": ("elevator", "Elevator")}


def describe(seg):
    if seg.get("name"):
        return seg["name"]
    return {"street": "the street", "sidewalk": "the sidewalk", "footway": "the pedestrian path", "elevated_path": "the elevated path",
            "bridge": "the bridge", "underpass": "the underpass", "pedestrian_area": "the pedestrian area"}.get(seg["type"], "the path")


def _target(seg, nxt):
    t = seg["transition"]
    to, fr = t["to_level"], t["from_level"]
    if not t["levels_known"]:
        return {"up": "the upper level", "down": "the lower level"}.get(t["direction"], "the other level")
    if to is not None and fr is not None and to > fr and nxt and nxt["type"] in ("elevated_path", "bridge"):
        return "the elevated walkway"
    if to is None:
        return {"up": "the upper level", "down": "the lower level"}.get(t["direction"], "the other level")
    return "ground level" if to == 0 else f"Level {fmt_level(to)}"


def turn_phrase(delta):
    a = abs(delta)
    side = "right" if delta > 0 else "left"
    if a < 25:
        return "Continue"
    if a < 60:
        return f"Bear {side}"
    if a < 135:
        return f"Turn {side}"
    return "Turn around"


def generate(segments, heading=None):
    out, prev_bearing = [], heading
    n = len(segments)
    for i, s in enumerate(segments):
        nxt = segments[i + 1] if i + 1 < n else None
        base = dict(segment_index=i, type=s["type"], distance_m=s["distance"], at=s["geometry"][0])
        t = s["transition"]
        if t:
            noun, cap = KIND[t["kind"]]
            tgt = _target(s, nxt)
            way = {"up": "up", "down": "down"}.get(t["direction"], "")
            verb = {"steps": "Take the stairs", "ramp": "Take the ramp", "elevator": "Take the elevator"}[t["kind"]]
            text = f"{cap} ahead. {verb}{' ' + way if way else ''} to reach {tgt}."
            if t["step_count"]:
                text += f" About {t['step_count']} steps."
            elif t.get("flights") and t["flights"] > 1:
                text += f" {t['flights']} flights."
            sub = None
            if t["direction_source"] == "conflict":
                sub = "OSM data is contradictory about which way this goes; confirm when you reach the other level."
            elif t["levels_known"]:
                sub = f"You are moving {t['direction'] or 'between levels'} to {'Ground Level' if t['to_level'] == 0 else 'Level ' + fmt_level(t['to_level'])}."
            else:
                sub = "Level data is incomplete here; confirm when you reach the other level."
            out.append(dict(base, maneuver=t["kind"], text=text, sub_text=sub, transition=t, requires_confirmation=True))
            prev_bearing = None      # orientation after climbing is unknown: next segment gets an absolute heading
            continue
        else:
            b = s["bearing_start"]
            if b is None:
                lead = "Continue"
            elif prev_bearing is None:
                lead = f"Head {cardinal(b)}"
            else:
                lead = turn_phrase(angle_diff(prev_bearing, b))
            if i > 0 and segments[i - 1]["transition"] and lead == "Continue":
                lead = "Continue"
            where = "along " + describe(s) if lead in ("Continue", "Head " + (cardinal(b) if b is not None else "")) else "onto " + describe(s)
            text = f"{lead} {where}."
            sub = None
            if nxt and nxt["transition"]:
                k = KIND[nxt["transition"]["kind"]][1].lower()
                text += f" {k.capitalize()} ahead in {round(s['distance'])} m."
            elif i > 0 and segments[i - 1]["transition"] and s["type"] in ("elevated_path", "bridge"):
                sub = "You are now on the elevated path."
            elif s["distance"] >= 1:
                sub = f"For {round(s['distance'])} m."
            last = out[-1] if out else None
            if (lead == "Continue" and last and last["maneuver"] == "continue" and last.get("_name") == describe(s) and not (nxt and nxt["transition"]) and not last["text"].count("ahead")):
                last["distance_m"] = round(last["distance_m"] + s["distance"], 1)       # same path, no maneuver: one instruction
                last["sub_text"] = f"For {round(last['distance_m'])} m."
                if s["bearing_end"] is not None:
                    prev_bearing = s["bearing_end"]
                continue
            out.append(dict(base, maneuver="continue" if lead == "Continue" else lead.lower().replace(" ", "_"), text=text, sub_text=sub,
                            transition=None, requires_confirmation=False, _name=describe(s)))
        if s["bearing_end"] is not None:
            prev_bearing = s["bearing_end"]
    for o in out:
        o.pop("_name", None)
    if segments:
        out.append(dict(segment_index=n - 1, type="arrive", maneuver="arrive", distance_m=0.0, at=segments[-1]["geometry"][-1],
                        text="The destination is ahead.", sub_text=None, transition=None, requires_confirmation=False))
    return out
