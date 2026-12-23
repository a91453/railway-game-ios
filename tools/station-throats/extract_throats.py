#!/usr/bin/env python3
"""How many tracks a terminal really has along its throat, and where its
switches, crossovers and tails are, from OpenStreetMap ways (decision 1860).

Pure geometry and graph work on a plain dict of ways and node tags, so it
runs (and is tested) with the standard library alone; read_pbf() is the only
part that needs pyosmium. Points in the input are (lon, lat); lengths are
metres. README.md has the fields of the output and what each flag asks for.

    python3 extract_throats.py --sites sites/taiwan.json --pbf taiwan.pbf --osm-date 2026-12-21 --out data/taiwan.json
    python3 -I extract_throats.py --sites sites/taiwan.json --ways ways.json --out data/taiwan.json
"""
import argparse
import hashlib
import json
import math
import os

RAIL = {"rail", "subway", "light_rail", "tram", "monorail", "narrow_gauge"}
K = math.radians(1) * 6371008.8  # metres a degree
ATTRIBUTION = "© OpenStreetMap contributors, ODbL 1.0"
HALF_WIDTH, MAX_ANGLE, MERGE = 60.0, 35.0, 1.5


def flat(o, p):
    return ((p[0] - o[0]) * K * math.cos(math.radians(o[1])), (p[1] - o[1]) * K)


class Axis:
    """The line's own way out of the station: s = 0 at the stopping point,
    positive toward the rest of the line, negative past the platforms."""

    def __init__(self, origin, out, tail=None):
        self.o = origin
        a = [flat(origin, p) for p in out]
        t = [flat(origin, p) for p in (tail or [])]
        if not t:
            d = self._unit(a[0], self._ahead(a, 60.0))
            t = [(-d[0] * 1500, -d[1] * 1500)]
        self.pts = list(reversed(t)) + a
        self.s = [0.0]
        for p, q in zip(self.pts, self.pts[1:]):
            self.s.append(self.s[-1] + math.dist(p, q))
        zero = self.s[len(t)]
        self.s = [x - zero for x in self.s]

    @staticmethod
    def _unit(a, b):
        d = math.dist(a, b) or 1.0
        return ((b[0] - a[0]) / d, (b[1] - a[1]) / d)

    @staticmethod
    def _ahead(a, far):
        run = 0.0
        for p, q in zip(a, a[1:]):
            run += math.dist(p, q)
            if run >= far:
                return q
        return a[-1]

    def at(self, s):
        for i in range(len(self.s) - 1):
            if s <= self.s[i + 1] or i == len(self.s) - 2:
                p, q = self.pts[i], self.pts[i + 1]
                t = (s - self.s[i]) / ((self.s[i + 1] - self.s[i]) or 1)
                return (p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1])), self._heading(s)
        raise ValueError(s)

    def lonlat(self, s):
        (x, y), _ = self.at(s)
        return self.unflat((x, y))

    def unflat(self, p):
        return [round(self.o[0] + p[0] / (K * math.cos(math.radians(self.o[1]))), 7), round(self.o[1] + p[1] / K, 7)]

    def _heading(self, s, chord=30.0):
        def place(x):
            x = max(self.s[0], min(self.s[-1], x))
            for i in range(len(self.s) - 1):
                if x <= self.s[i + 1]:
                    p, q = self.pts[i], self.pts[i + 1]
                    t = (x - self.s[i]) / ((self.s[i + 1] - self.s[i]) or 1)
                    return (p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1]))
            return self.pts[-1]
        return self._unit(place(s - chord / 2), place(s + chord / 2))

    def project(self, p):
        """(s, offset): offset positive on the right looking out along +s."""
        best = None
        for i, (a, b) in enumerate(zip(self.pts, self.pts[1:])):
            dx, dy = b[0] - a[0], b[1] - a[1]
            n = dx * dx + dy * dy
            t = 0 if n == 0 else max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / n))
            d = math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy)
            if best is None or d < best[0]:
                side = dx * (p[1] - a[1]) - dy * (p[0] - a[0])
                best = (d, self.s[i] + t * math.sqrt(n), -d if side > 0 else d)
        return best[1], best[2]


def trace(ways, axis, reach, seed):
    """The axis again, along the real track nearest the stopping point: the
    main ways followed from there both ways, straightest on at each node."""
    found = {}
    for w in ways:
        if role(w["tags"]) != "main":
            continue
        for i, (a, b) in enumerate(zip(w["pts"], w["pts"][1:])):
            dx, dy = b[0] - a[0], b[1] - a[1]
            n = dx * dx + dy * dy
            u = 0 if n == 0 else max(0, min(1, -(a[0] * dx + a[1] * dy) / n))
            foot = (a[0] + u * dx, a[1] + u * dy)
            key = (round(math.hypot(*foot), 2), w["id"], i)
            if w["id"] not in found or key < found[w["id"]][0]:
                found[w["id"]] = (key, w, i, foot)
    if not found or min(c[0][0] for c in found.values()) > seed:
        return None
    out = axis.at(0)[1]
    at = {}
    for w in ways:
        if role(w["tags"]) == "main":
            for j, n in enumerate(w["nodes"]):
                at.setdefault(n, []).append((w, j))

    def options(w, j, d, u):
        """Where the track goes on from node j of w, come to along d and
        heading u: straightest first. The way itself always goes on, however
        crooked it was drawn there; another only within 45 degrees."""
        out, p = [], w["pts"][j]
        for other, k in at[w["nodes"][j]]:
            for e in (1, -1):
                if 0 <= k + e < len(other["pts"]):
                    v = Axis._unit(p, other["pts"][k + e])
                    cos = u[0] * v[0] + u[1] * v[1]
                    if cos > 0.7 or (other is w and k == j and e == d):
                        out.append((-round(cos, 6), other["id"], k, e, other))
        return sorted(out, key=lambda o: o[:4])

    def strays(option, u, look=400.0):
        """How far the track taken lies from the line's own shape 400 m on:
        at a junction the line decides, not the straighter track."""
        _, _, k, d, w = option
        run, p = 0.0, w["pts"][k]
        while run < look:
            k += d
            q = w["pts"][k]
            run += math.dist(p, q)
            u, p = Axis._unit(p, q) if q != p else u, q
            onward = options(w, k, d, u)
            if not onward:
                break
            _, _, k, d, w = onward[0]
        return round(abs(axis.project(p)[1]) / 25)

    def follow(w, j, d):
        pts, run, last, u = [foot], 0.0, foot, Axis._unit(w["pts"][j - d], w["pts"][j])
        while run < reach:
            p = w["pts"][j]
            run += math.dist(last, p)
            if math.dist(last, p) > 1e-6:
                pts.append(p)
                u = Axis._unit(last, p)
            last = p
            onward = options(w, j, d, u)
            if not onward:
                break
            if len(onward) > 1:
                onward.sort(key=lambda o: (strays(o, u), o[:4]))
            _, _, k, d, w = onward[0]
            j = k + d
        return pts

    def start(c):
        """The way out of the station from c's foot."""
        _, w, i, foot = c
        p, q = w["pts"][i], w["pts"][i + 1]
        forward = (q[0] - p[0]) * out[0] + (q[1] - p[1]) * out[1] >= 0
        return w, i, forward, foot

    def line(c):
        w, i, forward, foot = start(c)
        k, d = (i, 1) if forward else (i + 1, -1)
        return strays((0, w["id"], k, d, w), Axis._unit(w["pts"][k], w["pts"][k + d]))

    nearest = min(c[0][0] for c in found.values())
    best = min((c for c in found.values() if c[0][0] <= min(seed, nearest + 15)), key=lambda c: (line(c), c[0]))
    way, i, forward, foot = start(best)
    ahead, back = follow(way, i + 1 if forward else i, 1 if forward else -1), follow(way, i if forward else i + 1, -1 if forward else 1)
    if len(back) > 1:
        u = Axis._unit(back[-2], back[-1])
        back.append((back[-1][0] + u[0] * reach, back[-1][1] + u[1] * reach))
    new = Axis.__new__(Axis)
    new.o, new.pts, new.s = axis.o, back[:0:-1] + ahead, [0.0]
    new.pts = [p for p, q in zip(new.pts, new.pts[1:] + [None]) if p != q]
    for p, q in zip(new.pts, new.pts[1:]):
        new.s.append(new.s[-1] + math.dist(p, q))
    zero = new.s[new.pts.index(foot)]
    new.s = [x - zero for x in new.s]
    return new, best[0][0]


def role(tags):
    return tags.get("service") or "main"


def near(data, centre, reach):
    """The ways of `data` with a point within `reach` metres of `centre`."""
    out = []
    for w in data["ways"]:
        if w["tags"].get("railway") in RAIL:
            pts = [flat(centre, p) for p in w["coordinates"]]
            if any(math.hypot(*p) <= reach for p in pts):
                out.append({"id": str(w["id"]), "tags": w["tags"], "nodes": [str(n) for n in w["nodes"]], "pts": pts, "lonlat": w["coordinates"]})
    return out


def connected(ways, seeds):
    at = {}
    for w in ways:
        for n in w["nodes"]:
            at.setdefault(n, []).append(w["id"])
    by = {w["id"]: w for w in ways}
    seen, todo = set(seeds), list(seeds)
    while todo:
        for n in by[todo.pop()]["nodes"]:
            for other in at[n]:
                if other not in seen:
                    seen.add(other)
                    todo.append(other)
    return [w for w in ways if w["id"] in seen]


def section(axis, ways, s):
    """Every track the cut at s crosses, left to right."""
    c, h = axis.at(s)
    normal = (h[1], -h[0])  # to the right
    hits = []
    for w in ways:
        for p, q in zip(w["pts"], w["pts"][1:]):
            sp = (p[0] - c[0]) * h[0] + (p[1] - c[1]) * h[1]
            sq = (q[0] - c[0]) * h[0] + (q[1] - c[1]) * h[1]
            if (sp <= 0) == (sq <= 0):
                continue
            t = sp / (sp - sq)
            x, y = p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1])
            off = (x - c[0]) * normal[0] + (y - c[1]) * normal[1]
            ang = math.degrees(math.acos(min(1, abs(sq - sp) / (math.dist(p, q) or 1))))
            if abs(off) <= HALF_WIDTH and ang <= MAX_ANGLE:
                hits.append({"offset": round(off, 1), "way": w["id"], "role": role(w["tags"])})
    hits.sort(key=lambda x: (x["offset"], x["way"]))
    out = []
    for hit in hits:
        if not out or hit["offset"] - out[-1]["offset"] > MERGE or hit["role"] != out[-1]["role"]:
            out.append(hit)
    return out


def switches(ways, node_tags, axis):
    at, place, ends = {}, {}, {}
    for w in ways:
        for i, n in enumerate(w["nodes"]):
            arms = (i > 0) + (i < len(w["nodes"]) - 1)
            at[n] = at.get(n, 0) + arms
            place[n] = w["pts"][i]
            ends.setdefault(n, []).append(w["id"])
    out = []
    for n, degree in at.items():
        tag = node_tags.get(n, {}).get("railway")
        kind = "diamond" if tag == "railway_crossing" or (degree == 4 and tag != "switch") else "switch" if tag == "switch" or degree == 3 else None
        if kind:
            s, off = axis.project(place[n])
            out.append({"node": n, "kind": kind, "s": round(s, 1), "offset": round(off, 1), "tagged": tag is not None, "ways": sorted(set(ends[n]))})
    return sorted(out, key=lambda x: (x["s"], x["offset"], x["node"])), at, place


def crossovers(ways, axis, spacing=2.5, on=None):
    """Chains of service=crossover ways, each with the stretch it takes and
    its hand; two of opposite hands over one stretch are a scissors."""
    parts = [w for w in ways if role(w["tags"]) == "crossover"]
    chains = []
    for w in sorted(parts, key=lambda w: w["id"]):
        chains.append({"ways": [w["id"]], "ends": [w["nodes"][0], w["nodes"][-1]], "pts": list(w["pts"])})
    joined = True
    while joined:
        joined = False
        for i in range(len(chains)):
            for j in range(i + 1, len(chains)):
                a, b = chains[i], chains[j]
                shared = set(a["ends"]) & set(b["ends"])
                if len(shared) == 1 and len({*a["ends"], *b["ends"]}) == 3:
                    n = shared.pop()
                    pa = a["pts"] if a["ends"][1] == n else a["pts"][::-1]
                    pb = b["pts"] if b["ends"][0] == n else b["pts"][::-1]
                    u, v = Axis._unit(pa[-2], pa[-1]), Axis._unit(pb[0], pb[1])
                    if u[0] * v[0] + u[1] * v[1] < 0.985:  # over 10 degrees: another diagonal
                        continue
                    ea = a["ends"][0] if a["ends"][1] == n else a["ends"][1]
                    eb = b["ends"][1] if b["ends"][0] == n else b["ends"][0]
                    chains[i] = {"ways": sorted(a["ways"] + b["ways"]), "ends": [ea, eb], "pts": pa + pb[1:]}
                    del chains[j]
                    joined = True
                    break
            if joined:
                break
    out = []
    for c in chains:
        (s0, o0), (s1, o1) = sorted((axis.project(c["pts"][0]), axis.project(c["pts"][-1])))
        if abs(o1 - o0) < spacing:
            continue
        out.append({"ways": c["ways"], "ends": c["ends"], "from": round(s0, 1), "to": round(s1, 1), "offsets": [round(o0, 1), round(o1, 1)], "hand": "right" if o1 > o0 else "left",
                    "between": "main-main" if on is None or all("main" in on[n] for n in c["ends"]) else "other"})
    out.sort(key=lambda x: (x["from"], x["to"], x["ways"]))
    groups, used = [], set()
    for i, a in enumerate(out):
        if i in used:
            continue
        for j in range(i + 1, len(out)):
            b = out[j]
            lap = min(a["to"], b["to"]) - max(a["from"], b["from"])
            same = max(min(a["offsets"]), min(b["offsets"])) < min(max(a["offsets"]), max(b["offsets"]))
            if j not in used and a["hand"] != b["hand"] and a["between"] == b["between"] and same and lap >= 0.5 * min(a["to"] - a["from"], b["to"] - b["from"]):
                used.update((i, j))
                groups.append({"form": "scissors", "between": a["between"], "from": min(a["from"], b["from"]), "to": max(a["to"], b["to"]), "ways": sorted(a["ways"] + b["ways"])})
                break
        else:
            groups.append({"form": "single", "between": a["between"], "from": a["from"], "to": a["to"], "hand": a["hand"], "ways": a["ways"]})
            used.add(i)
    return sorted(groups, key=lambda g: (g["from"], g["ways"]))


def tails(ways, node_tags, axis, platform_half, limit):
    """Where each track running out past the platforms (s < 0) stops."""
    degree, place, owner = {}, {}, {}
    for w in ways:
        for i, n in enumerate(w["nodes"]):
            degree[n] = degree.get(n, 0) + (i > 0) + (i < len(w["nodes"]) - 1)
            place[n], owner[n] = w["pts"][i], w["id"]
    out = []
    for n, d in degree.items():
        if d == 1:
            s, off = axis.project(place[n])
            if -limit <= s < -5 and abs(off) <= HALF_WIDTH:
                out.append({"node": n, "way": owner[n], "from_centre": round(-s, 1), "past_platform": round(max(0.0, -s - platform_half), 1), "offset": round(off, 1),
                            "buffer": node_tags.get(n, {}).get("railway") == "buffer_stop"})
    return sorted(out, key=lambda x: (x["offset"], x["node"]))


def stubs(ways, turn, axis, radius):
    """Nodes a main track comes to and only a crossover leaves: its straight
    leg is missing from the data, not from the ground."""
    at = {}
    for w in ways:
        for i, n in enumerate(w["nodes"]):
            at.setdefault(n, []).append((role(w["tags"]), (i > 0) + (i < len(w["nodes"]) - 1), w["pts"][i]))
    out = []
    for n, arms in at.items():
        main = sum(a for r, a, _ in arms if r == "main")
        cross = sum(a for r, a, _ in arms if r == "crossover")
        if main == 1 and cross >= 1 and sum(a for _, a, _ in arms) == main + cross:
            s, off = axis.project(arms[0][2])
            if abs(s) <= radius:
                out.append({"node": n, "s": round(s, 1), "offset": round(off, 1)})
    return sorted(out, key=lambda x: (x["s"], x["node"]))


def suspects(ways, axis, radius, longest=150.0, spacing=2.5):
    """Main ways that lie as a crossover does: short, a switch at each end,
    and one track over from the other. OSM leaves some without the tag."""
    at = {}
    for w in ways:
        for i, n in enumerate(w["nodes"]):
            at[n] = at.get(n, 0) + (i > 0) + (i < len(w["nodes"]) - 1)
    out = []
    for w in ways:
        if role(w["tags"]) != "main" or at[w["nodes"][0]] < 3 or at[w["nodes"][-1]] < 3:
            continue
        run = sum(math.dist(p, q) for p, q in zip(w["pts"], w["pts"][1:]))
        (s0, o0), (s1, o1) = axis.project(w["pts"][0]), axis.project(w["pts"][-1])
        if run <= longest and abs(o1 - o0) >= spacing and max(abs(s0), abs(s1)) <= radius:
            out.append({"way": w["id"], "from": round(min(s0, s1), 1), "to": round(max(s0, s1), 1)})
    return sorted(out, key=lambda x: (x["from"], x["way"]))


def envelope(ways, axis, radius):
    """The real tracks themselves within the radius, for the check that the
    game's tracks lie within 15 m of one of them."""
    out = []
    for w in ways:
        if role(w["tags"]) not in ("main", "siding", "crossover"):
            continue
        inside = [i for i, p in enumerate(w["pts"]) if abs(axis.project(p)[0]) <= radius and abs(axis.project(p)[1]) <= HALF_WIDTH]
        if inside:
            kept = w["pts"][max(0, inside[0] - 1):inside[-1] + 2]
            out.append({"way": w["id"], "role": role(w["tags"]), "points": min([axis.unflat(p) for p in kept], [axis.unflat(p) for p in reversed(kept)])})
    return sorted(out, key=lambda x: x["way"])


def off_envelope(points, tracks):
    """The farthest any of `points` lies from the nearest real track."""
    worst = 0.0
    for p in points:
        best = math.inf
        for t in tracks:
            line = [flat(p, q) for q in t["points"]]
            for a, b in zip(line, line[1:]):
                dx, dy = b[0] - a[0], b[1] - a[1]
                n = dx * dx + dy * dy
                u = 0 if n == 0 else max(0, min(1, -(a[0] * dx + a[1] * dy) / n))
                best = min(best, math.hypot(a[0] + u * dx, a[1] + u * dy))
        worst = max(worst, best)
    return worst


def runs(profile, key):
    out = []
    for cut in profile:
        value = key(cut)
        if out and out[-1]["tracks"] == value:
            out[-1]["to"] = cut["s"]
        else:
            out.append({"from": cut["s"], "to": cut["s"], "tracks": value})
    return out


def extract(site, data, used=None):
    """One look at a station, `radius_m` out. The ids of the ways it went by
    are added to `used`, for keep()."""
    centre = (site["lon"], site["lat"])
    radius, step = site.get("radius_m", 800), site.get("step_m", 25)
    axis = Axis(centre, site["axis"])
    ways = near(data, centre, radius + 200)
    if site.get("railway"):
        ways = [w for w in ways if w["tags"]["railway"] in site["railway"]]
    if site.get("gauge"):
        ways = [w for w in ways if site["gauge"] in w["tags"].get("gauge", site["gauge"]).split(";")]
    traced = trace(ways, axis, radius + 200, site.get("snap_m", 80))
    if traced is None:
        return {"id": site["id"], "status": "not_in_osm", "needs_manual_verify": True, "flags": ["no_track_at_station"]}
    axis, snap = traced
    seeds = [h["way"] for s in range(0, radius + 1, step) for h in section(axis, ways, s) if h["role"] == "main" and abs(h["offset"]) <= site.get("seed_m", 12)]
    flags = []
    if used is not None:  # with those near enough to have been the station's own
        used.update(w["id"] for w in near(data, centre, site.get("snap_m", 80) + 20))
    ways = connected(ways, seeds)
    if used is not None:
        used.update(w["id"] for w in ways)
    tags = data["nodeTags"]
    profile = [{"s": s, "cut": section(axis, ways, s)} for s in range(-radius, radius + 1, step)]
    main = runs(profile, lambda c: sum(1 for h in c["cut"] if h["role"] == "main"))
    standing = runs(profile, lambda c: sum(1 for h in c["cut"] if h["role"] in ("main", "siding")))
    turn, _, _ = switches(ways, tags, axis)
    turn = [t for t in turn if abs(t["s"]) <= radius and abs(t["offset"]) <= HALF_WIDTH]
    on = {}
    for w in ways:
        for n in w["nodes"]:
            on.setdefault(n, set()).add(role(w["tags"]))
    cross = [c for c in crossovers(ways, axis, on=on) if c["to"] >= -radius and c["from"] <= radius]
    end = tails(ways, tags, axis, site.get("platform_half_m", 0), radius)
    outer = [sum(1 for h in c["cut"] if h["role"] == "main") for c in profile if c["s"] >= radius - 200]
    approach = max(set(outer), key=outer.count) if outer else 0
    if len(set(outer)) > 1:
        flags.append("approach_count_varies")
    if site.get("expect_tracks") and approach != site["expect_tracks"]:
        flags.append("approach_%d_expected_%d" % (approach, site["expect_tracks"]))
    if any(sum(1 for h in c["cut"] if h["role"] == "main") == 0 for c in profile if 0 <= c["s"]):
        flags.append("gap_in_main_track")
    next_m = site.get("next_m")
    for c in cross:
        c["beyond_next_stop"] = bool(next_m) and c["from"] > next_m
    ahead = [c for c in cross if c["to"] > 0 and c["between"] == "main-main"]
    if ahead and all(c["beyond_next_stop"] for c in ahead):
        flags.append("crossover_beyond_next_stop")
    ahead = [c for c in ahead if not c["beyond_next_stop"]]
    if approach >= 2 and not ahead:
        flags.append("double_approach_no_crossover")
    if any(c["to"] > radius - step for c in cross):
        flags.append("crossover_cut_by_radius")
    if snap > 15:
        flags.append("station_%d_m_off_track" % round(snap))
    cut = stubs(ways, turn, axis, radius)
    if cut:
        flags.append("main_track_cut_at_junction")
    guess = suspects(ways, axis, radius)
    if guess:
        flags.append("suspect_untagged_crossover")
    if any(not t["tagged"] for t in turn):
        flags.append("untagged_junction")
    hands = {c.get("hand", "both") for c in ahead}
    back = "both_ways" if "both" in hands or {"left", "right"} <= hands else "one_way" if hands else "none"
    stop = next(c for c in profile if c["s"] == 0)["cut"]
    return {"id": site["id"], "status": "ok", "needs_manual_verify": bool(set(flags) - {"untagged_junction"}), "flags": sorted(flags), "radius_used_m": radius, "snap_m": snap, "bearing_deg": round(math.degrees(math.atan2(*axis.at(15)[1])) % 360, 1),
            "tracks_at_centre": sum(1 for h in stop if h["role"] in ("main", "siding")), "approach_tracks": approach, "next_stop_m": next_m, "turnback": back, "suspects": guess,
            "envelope": envelope(ways, axis, radius),
            "main_runs": main, "standing_runs": standing, "switches": turn, "crossovers": cross, "cut_mains": cut, "tails": end, "profile": profile}


RADII = (800, 1200, 1600)
RANK = {"none": 0, "one_way": 1, "both_ways": 2}


def measure(site, data, used=None):
    """extract(), looking further out while a double approach has no way to
    change track both ways, or a crossover runs over the edge. The nearest
    look that shows the most is kept, with how far was looked."""
    if "from" in site:
        return passing(site, data, used)
    first, best = site.get("radius_m", RADII[0]), None
    for radius in [first] + [r for r in RADII if r > first]:
        out = extract({**site, "radius_m": radius}, data, used)
        if out["status"] != "ok":
            return out
        cut = "crossover_cut_by_radius" in out["flags"]
        if best is None or RANK[out["turnback"]] > RANK[best["turnback"]] or ("crossover_cut_by_radius" in best["flags"] and not cut):
            best = out
        best["looked_m"] = radius
        if not cut and (out["approach_tracks"] < 2 or out["turnback"] == "both_ways"):
            break
    return best


def passing(site, data, used=None):
    """The passing places on a line of single track between two points: every
    stretch where a second track leaves the line and joins it again."""
    centre = site["axis"][0]
    axis = Axis(centre, site["axis"])
    span, step, half = axis.s[-1], site.get("step_m", 25), site.get("seed_m", 12)
    ways = near(data, axis.unflat(axis.at(span / 2)[0]), span / 2 + 2000)
    for w in ways:  # near() measured from the middle; measure from the start
        w["pts"] = [flat(centre, p) for p in w.pop("lonlat")]
    if site.get("railway"):
        ways = [w for w in ways if w["tags"]["railway"] in site["railway"]]
    cuts = [min(span, i * step) for i in range(int(span // step) + 1)]
    seeds = [h["way"] for s in cuts for h in section(axis, ways, s) if h["role"] == "main" and abs(h["offset"]) <= half]
    if not seeds:
        return {"id": site["id"], "status": "not_in_osm", "needs_manual_verify": True, "flags": ["no_track_at_station"]}
    ways = connected(ways, seeds)
    if used is not None:
        used.update(w["id"] for w in ways)
    profile = [{"s": round(s, 1), "cut": [h for h in section(axis, ways, s) if h["role"] in ("main", "siding")]} for s in cuts]
    counted = runs(profile, lambda c: len(c["cut"]))
    turn, _, _ = switches(ways, data["nodeTags"], axis)
    loops, i = [], 0
    while i < len(counted):
        if counted[i]["tracks"] < 2:
            i += 1
            continue
        j = i
        while j + 1 < len(counted) and counted[j + 1]["tracks"] >= 2:
            j += 1
        a, b = counted[i]["from"], counted[j]["to"]
        ends = []
        for near_s, first in ((a, True), (b, False)):
            close = [t for t in turn if t["kind"] == "switch" and abs(t["s"] - near_s) <= 3 * step and abs(t["offset"]) <= 20]
            ends.append((min if first else max)(close, key=lambda t: t["s"]) if close else None)
        s0, s1 = ends[0]["s"] if ends[0] else a, ends[1]["s"] if ends[1] else b
        loops.append({"from": s0, "to": s1, "length_m": round(s1 - s0, 1), "tracks": max(r["tracks"] for r in counted[i:j + 1]), "ends": [axis.lonlat(s0), axis.lonlat(s1)],
                      "open_end": i == 0 or j == len(counted) - 1, "switches": [e and e["node"] for e in ends]})
        i = j + 1
    flags = []
    if any(r["tracks"] == 0 for r in counted):
        flags.append("gap_in_main_track")
    if not loops:
        flags.append("no_passing_place")
    if any(None in x["switches"] and not x["open_end"] for x in loops):
        flags.append("passing_place_without_switch")
    return {"id": site["id"], "status": "ok", "needs_manual_verify": bool(flags), "flags": sorted(flags), "span_m": round(span, 1), "runs": counted, "passing_places": loops}


NO_OSMIUM = """reading an .osm.pbf needs pyosmium, which this Python does not have:

    python3 -m venv /tmp/st/venv && /tmp/st/venv/bin/pip install osmium
    /tmp/st/venv/bin/python tools/station-throats/extract_throats.py --pbf ...

or give ways already read (made elsewhere with --save-ways), which needs nothing: --ways ways.json"""


def read_pbf(path, sites):
    """The railway ways near `sites` and the tags of their nodes, in one pass
    each. Give the whole extract, not one cut with osmium's `smart`: tracks
    past its edge would be missing."""
    import osmium

    boxes = []
    for site in sites:
        reach = 0.0 if "from" in site else max(RADII) + 400
        lons, lats = zip(*(site["axis"] if "from" in site else [(site["lon"], site["lat"])]))
        dy = (reach + 500) / K
        dx = dy / math.cos(math.radians(max(map(abs, lats))))
        boxes.append((min(lons) - dx, min(lats) - dy, max(lons) + dx, max(lats) + dy))
    ways, wanted, tags = [], set(), {}

    class Ways(osmium.SimpleHandler):
        def way(self, way):
            if way.tags.get("railway") not in RAIL:
                return
            try:
                points = [(n.lon, n.lat) for n in way.nodes]
            except osmium.InvalidLocationError:
                return
            if any(w <= x <= e and s <= y <= n for x, y in points for w, s, e, n in boxes):
                nodes = [str(n.ref) for n in way.nodes]
                ways.append({"id": str(way.id), "tags": dict(way.tags), "nodes": nodes, "coordinates": points})
                wanted.update(nodes)

    class Nodes(osmium.SimpleHandler):
        def node(self, node):
            if str(node.id) in wanted and "railway" in node.tags:
                tags[str(node.id)] = {"railway": node.tags["railway"]}

    Ways().apply_file(path, locations=True)
    Nodes().apply_file(path)
    return {"ways": ways, "nodeTags": tags}


def keep(data, used):
    """`data` with only the ways of `used` and the tags the measuring reads."""
    ways = sorted((w for w in data["ways"] if str(w["id"]) in used), key=lambda w: int(w["id"]))
    nodes = {str(n) for w in ways for n in w["nodes"]}
    return [{"id": str(w["id"]), "tags": {k: w["tags"][k] for k in ("gauge", "railway", "service") if k in w["tags"]}, "nodes": [str(n) for n in w["nodes"]],
             "coordinates": [[round(x, 7), round(y, 7)] for x, y in w["coordinates"]]} for w in ways], {n: t for n, t in data["nodeTags"].items() if n in nodes}


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def write(path, head, name, rows):
    """`head` with `rows` under `name`, a row a line, so that a new
    extraction shows which stations changed."""
    short = {"ensure_ascii": False, "sort_keys": True, "separators": (",", ":")}
    with open(path, "w", encoding="utf-8") as f:
        f.write(json.dumps(head, **short)[:-1] + ',"%s":[\n' % name + ",\n".join(json.dumps(r, **short) for r in rows) + "\n]}\n")


def main(argv=None):
    ask = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ask.add_argument("--sites", required=True)
    source = ask.add_mutually_exclusive_group(required=True)
    source.add_argument("--pbf")
    source.add_argument("--ways", help="ways already read, as --save-ways writes them: {ways, nodeTags, source}")
    ask.add_argument("--osm-date", help="the date of the data itself, not of this run; --ways may carry its own")
    ask.add_argument("--save-ways", help="also write the ways that were measured, for --ways: the same answers without the .osm.pbf")
    ask.add_argument("--out", required=True)
    given = ask.parse_args(argv)
    with open(given.sites, encoding="utf-8") as f:
        wanted = json.load(f)
    path = given.pbf or given.ways
    if given.pbf:
        try:
            data = read_pbf(path, wanted["sites"])
        except ImportError:
            ask.exit(2, NO_OSMIUM + "\n")
    else:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    origin = data.get("source")  # the extract the ways came from, when they say so
    if not origin:
        if not given.osm_date:
            ask.error("--osm-date is needed: the source does not say its own")
        origin = {"file": os.path.basename(path), "bytes": os.path.getsize(path), "sha256": sha256(path), "osm_date": given.osm_date}
    used = set() if given.save_ways else None
    done = sorted((measure(site, data, used) for site in wanted["sites"]), key=lambda r: r["id"])
    head = {"schema": 1, "region": wanted["region"], "attribution": ATTRIBUTION, "source": origin}
    write(given.out, head, "stations", done)
    if given.save_ways:
        ways, tags = keep(data, used)
        write(given.save_ways, {"attribution": ATTRIBUTION, "source": origin, "nodeTags": tags}, "ways", ways)
    for r in done:
        print(("verify " if r["needs_manual_verify"] else "ok     ") + r["id"], " ".join(r["flags"]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
