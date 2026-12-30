#!/usr/bin/env python3
"""Checks real_platforms.json against the track each station's trains run on
(decision 2409).

An entry of `real_platforms.json` is the two ends of a station's real
platforms. The report that wrote them (`StationAlignmentReportTests`) takes
every platform within 30 m of the nearest one, so at a station two lines
share it can take the other line's. This measures how far each entry's
middle lies from its own line's track:

- in Taiwan, the nearest running track of its system (`rail_tracks.json`)
  or its line as drawn (`track_lines.geojson`), whichever is nearer;
- elsewhere, its line as drawn.

An entry more than 15 m off (`RealPlatformEnds.acrossTrusted`) has to be in
`reviewed_platforms.json`, with what was found.

    python3 -I tools/station-alignment/audit_platforms.py           # the table
    python3 -I tools/station-alignment/audit_platforms.py --check   # exit 1 on a difference
    python3 -I tools/station-alignment/audit_platforms.py --apply   # write the reviewed corrections

Only the standard library. It reads the track files and never writes them;
`--apply` changes only `real_platforms.json`.
"""
import argparse
import json
import math
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
HERE = pathlib.Path(__file__).resolve().parent
RESOURCES = ROOT / "RailwayGameApp" / "Resources"
PLATFORMS = RESOURCES / "RealRailways" / "real_platforms.json"
LIMIT = 15.0
METRES_PER_DEGREE = 6_378_137.0 * math.pi / 180
MAPS = {
    "taiwan": RESOURCES / "RealRailways",
    **{name: RESOURCES / "MapPacks" / name for name in ("hongkong", "kansai", "fukuoka", "rovaniemi")},
}
# How the line ids of `real_platforms.json` name a system of the track files.
SYSTEMS = {"tra": "tra_sched", "trtc": "mrt"}
OSM = {"hkmtr": "hong_kong", "vr": "lapland", "fksubway": "kyushu", "kyushushinkansen": "kyushu"}


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def plan(origin, point):
    """`point` (latitude, longitude) in metres east and north of `origin`."""
    return (
        (point[1] - origin[1]) * METRES_PER_DEGREE * math.cos(math.radians(origin[0])),
        (point[0] - origin[0]) * METRES_PER_DEGREE,
    )


def project(line, point, past_ends=False):
    """How far `point` lies from `line`, and along and across it; with
    `past_ends`, its first and last pieces run on straight."""
    best, before = (math.inf, 0.0, 0.0), 0.0
    for index, (a, b) in enumerate(zip(line, line[1:])):
        dx, dy = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dy)
        if length == 0:
            continue
        t = ((point[0] - a[0]) * dx + (point[1] - a[1]) * dy) / length
        if index > 0 or not past_ends:
            t = max(t, 0)
        if index < len(line) - 2 or not past_ends:
            t = min(t, length)
        away = math.hypot(point[0] - a[0] - dx / length * t, point[1] - a[1] - dy / length * t)
        if away < best[0]:
            best = (away, before + t, ((point[0] - a[0]) * dy - (point[1] - a[1]) * dx) / length)
        before += length
    return best


class Tracks:
    def __init__(self):
        self.lines, self.stops = {}, {}
        for name, folder in MAPS.items():
            for feature in read(folder / "track_lines.geojson")["features"]:
                shape = feature["geometry"]
                parts = [shape["coordinates"]] if shape["type"] == "LineString" else shape["coordinates"]
                self.lines.setdefault(feature["properties"]["lineKey"], []).extend(
                    [(p[1], p[0]) for p in part] for part in parts if len(part) > 1
                )
            for feature in read(folder / "track_stations.geojson")["features"]:
                properties = feature["properties"]
                longitude, latitude = feature["geometry"]["coordinates"][:2]
                self.stops[properties["lineKey"], properties["name"]] = (latitude, longitude)
        self.running = {}
        file = read(MAPS["taiwan"] / "rail_tracks.json")
        for way in file["ways"]:
            points, longitude, latitude = [], 0, 0
            for index in range(0, len(way["points"]), 3):
                longitude += way["points"][index]
                latitude += way["points"][index + 1]
                points.append((latitude / 1e6, longitude / 1e6))
            self.running.setdefault(file["systems"][way["system"]], []).append(points)

    def keys(self, key):
        """The drawn lines (their `lineKey`) an entry's trains run on."""
        owner, station = key.split("|")
        system, _, line = owner.partition(":")
        system = SYSTEMS.get(system, system)
        own = f"{system}|{line}"
        if line and own in self.lines:
            return [own]
        return sorted(k for k, name in self.stops if name == station and k.split("|")[0] == system)

    def system(self, key):
        system = key.split("|")[0].partition(":")[0]
        return SYSTEMS.get(system, system)

    def drawn(self, key, middle):
        """The entry's own line as drawn, in metres round `middle`: the
        piece nearest it."""
        pieces = [
            [plan(middle, p) for p in part] for k in self.keys(key) for part in self.lines[k]
        ]
        return min(pieces, key=lambda piece: project(piece, (0, 0))[0])

    def measure(self, key, ends):
        """(from its nearest track, across its line run on past its ends)."""
        middle = ((ends[0] + ends[2]) / 2, (ends[1] + ends[3]) / 2)
        line = self.drawn(key, middle)
        away = project(line, (0, 0))[0]
        for part in self.running.get(self.system(key), []):
            if abs(part[0][0] - middle[0]) < 0.1 and abs(part[0][1] - middle[1]) < 0.1:
                away = min(away, project([plan(middle, p) for p in part], (0, 0))[0])
        return away, abs(project(line, (0, 0), past_ends=True)[2])


def outline_ends(tracks, key, ids, outlines, was):
    """The first and last vertex of the platforms `ids` along the entry's
    line, listed the way `was` is. Where corners lie level (within 2 m),
    the pair whose middle is nearest the middle of the platforms across."""
    points = [p for i in ids for shape in outlines[i] for p in shape]
    origin = (sum(p[0] for p in points) / len(points), sum(p[1] for p in points) / len(points))
    line = tracks.drawn(key, origin)
    at = [(project(line, plan(origin, p), past_ends=True)[1:], tuple(p)) for p in points]
    low, high = min(a[0][0] for a in at), max(a[0][0] for a in at)
    centre = (min(a[0][1] for a in at) + max(a[0][1] for a in at)) / 2
    first, last = min(
        ((a, b) for a in at if a[0][0] - low < 2 for b in at if high - b[0][0] < 2),
        key=lambda pair: (round(abs((pair[0][0][1] + pair[1][0][1]) / 2 - centre), 3), pair[0][1], pair[1][1]),
    )
    pair = [*first[1], *last[1]]
    if was:
        way = plan(was[:2], was[2:])
        now = plan(pair[:2], pair[2:])
        if way[0] * now[0] + way[1] * now[1] < 0:
            pair = pair[2:] + pair[:2]
    return [round(v, 6) for v in pair]


def osm_outlines(key, cache={}):
    region = OSM.get(key.split("|")[0].partition(":")[0], "taiwan")
    if region not in cache:
        cache[region] = {
            item["id"]: item.get("rings") or [item["line"]] for item in read(HERE / "data" / f"{region}.json")["platforms"]
        }
    return cache[region]


def corrected(tracks, platforms, reviewed):
    wanted = dict(platforms)
    for key, entry in reviewed["corrected"].items():
        wanted[key] = outline_ends(tracks, key, entry["platforms"], osm_outlines(key), platforms.get(key))
    for key in reviewed["removed"]:
        wanted.pop(key, None)
    return wanted


def write(platforms):
    """Rewrites the entries, one a line as they are kept; the head stays."""
    text = PLATFORMS.read_text(encoding="utf-8")
    body = ",\n".join(
        f'    "{key}": [{",".join(f"{v:.6f}" for v in platforms[key])}]' for key in sorted(platforms)
    )
    new, count = re.subn(r'("platforms": \{\n).*?(\n  \}\n)', lambda m: m[1] + body + m[2], text, flags=re.S)
    assert count == 1
    PLATFORMS.write_text(new, encoding="utf-8")


def problems(tracks, platforms, reviewed):
    found = []
    wanted = corrected(tracks, platforms, reviewed)
    for key in sorted(set(platforms) | set(wanted)):
        if platforms.get(key) != wanted.get(key):
            found.append(f"{key}: {platforms.get(key)}, its own platforms give {wanted.get(key)}")
    for key, ends in platforms.items():
        away, across = tracks.measure(key, ends)
        if key in reviewed["corrected"] and across > LIMIT:
            found.append(f"{key}: corrected, yet {across:.1f} m beside its line")
        if away > LIMIT and key not in reviewed["corrected"] and key not in reviewed["kept"]:
            found.append(f"{key}: {away:.1f} m from its track and not in reviewed_platforms.json")
        if away <= LIMIT and key in reviewed["kept"]:
            found.append(f"{key}: {away:.1f} m from its track, no longer needs keeping")
    found += [f"{key}: reviewed, not in real_platforms.json" for key in reviewed["kept"] if key not in platforms]
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--apply", action="store_true")
    options = parser.parse_args()
    tracks, reviewed = Tracks(), read(HERE / "reviewed_platforms.json")
    platforms = read(PLATFORMS)["platforms"]
    if options.apply:
        write(corrected(tracks, platforms, reviewed))
        platforms = read(PLATFORMS)["platforms"]
    if options.check or options.apply:
        found = problems(tracks, platforms, reviewed)
        print("\n".join(found) if found else f"{len(platforms)} stations, 0 differences")
        return 1 if found else 0
    print("key\tfrom_track_m\tacross_line_m\treview")
    rows = sorted(((tracks.measure(key, ends), key) for key, ends in platforms.items()), reverse=True)
    for (away, across), key in rows:
        review = next((kind for kind in ("corrected", "kept") if key in reviewed[kind]), "" if away <= LIMIT else "?")
        print(f"{key}\t{away:.1f}\t{across:.1f}\t{review}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
