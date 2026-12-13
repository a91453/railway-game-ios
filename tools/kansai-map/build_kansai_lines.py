#!/usr/bin/env python3
"""Stage the Kansai railway systems from kansai_lines.json (decision 1257).
    python3 -I tools/kansai-map/build_kansai_lines.py \\
        N02-25_Station.geojson kansai.pbf chubu.pbf

To rebuild only non-portal systems while keeping the other staged files
and their original input hashes, give the systems after the extracts:
    python3 -I tools/kansai-map/build_kansai_lines.py N02-25_Station.geojson kansai.pbf --only hanshin kintetsu

Where each part comes from:

- **Stations and their Japanese names**: N02 (2025 edition, CC BY 4.0),
  each the middle of its platform line, as `tools/fukuoka-map`'s lines'
  are; a station with several platform lines (Osaka, Shin-Osaka) is put
  where the line's own track passes them.
- **Track, tunnels and viaducts**: OpenStreetMap (osmtoday.com's Kansai
  extract, and Chubu's for the tunnel on the border with Gifu, each read
  whole): the ways of the line's route relation, joined and walked as
  `build_fukuoka_rail.line_of` walks a line's (the shortest way through
  the stations, on one track). A line read from a train's own route
  relation (one way of the JR lines, the inner track of the Loop Line)
  follows the track that train runs on; the Shinkansen's are read from
  the line's own relation, its main tracks.
- **The portals**: decision 1245's (`BorderPortalCatalog`, read from
  GameCore's source). The Shinkansen's track is walked from one portal to
  the other, and what lies beyond the line's last station each way (the
  Kobe Tunnel west of Shin-Kobe, the line east of Maibara) is written
  apart, `staged/portal_approaches.json`: the line's own files run from
  station to station, as every line's the game reads do.
- **Which stations each kind of train calls at**: OpenStreetMap's route
  relation of that train where it has one (the stops in it that are the
  line's stations), `kansai_lines.json`'s list where it gives one; both
  must agree where both are given. `staged/service_patterns.json`.
- **Chinese and English names, codes, colours, headways**:
  `kansai_lines.json`'s, each with its source and grade there. The codes
  are the operators' station numbers; the Shinkansen has none, so its
  are this project's, counted along the whole line (the Sanyo's from
  Hakata, as Kyushu's map's are: Shin-Kobe 18, Shin-Osaka 19; the
  Tokaido's from Tokyo: Maibara 15, Kyoto 16, Shin-Osaka 17).
- **Times**: none yet. The seconds between stations are an estimate from
  the distance and the line's speed (`kansai_contracts.run_seconds`); the
  day's trips are laid out when the map's pack is made.

The staged files of a system are those `tools/fukuoka-map`'s staged lines
have (`<system>.json`, `track_lines.geojson`, `track_stations.geojson`,
`station_names.json`, `rail_structures.json`), so
`build_kyushu_shinkansen.py merge` and `tools/jp-gsi`'s snapping read
them as they are. `kansai_sources.json` records the inputs' hashes and
what was measured.
"""
import argparse
import collections
import json
import os
import sys

import osmium

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "fukuoka-map"))
import build_fukuoka_rail as fk  # noqa: E402
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402

STAGED = kc.STAGED
# As `build_fukuoka_rail`'s, widened slightly to 250 m so Haruka at Kyoto Track 30
# (211 m west of N02's Tokaido centroid) snaps cleanly, and `CHOICE` stays 25 m.
SNAP, CHOICE = 250.0, fk.CHOICE
# How far OpenStreetMap's track may pass from a portal, in metres:
# decision 1245 measured each on a track's own way.
PORTAL_REACH = 30.0
# How near a train's stop must lie to a station to be a call there.
STOP_REACH = 400.0
NOT_TRACK = {"platform", "platform_entry_only", "platform_exit_only", "stop", "stop_entry_only", "stop_exit_only", "station"}
MLIT = fk.MLIT_CREDIT
NOTE = ("Stations and their Japanese names: " + MLIT + ". Tracks, tunnels and viaducts: © OpenStreetMap contributors, "
        "ODbL 1.0. Chinese and English names, codes where the operator gives none, colours and headways: this "
        "project's, from the sources tools/kansai-map/kansai_lines.json lists; the operators publish no open "
        "timetable, so the seconds between stations are worked out from the distance, not their timetables.")


class Wanted(osmium.SimpleHandler):
    """The relations the lines name, with their members."""

    def __init__(self, ids):
        super().__init__()
        self.ids, self.relations = set(ids), {}

    def relation(self, r):
        if r.id in self.ids:
            self.relations[r.id] = {"tags": dict(r.tags), "members": [(m.type, m.ref, m.role) for m in r.members]}


class Parts(osmium.SimpleHandler):
    """The ways and the stops of the relations, and every named station
    (for the English names)."""

    def __init__(self, ways, nodes):
        super().__init__()
        self.wanted_ways, self.wanted_nodes = ways, nodes
        self.ways, self.nodes, self.named = {}, {}, []
        self.newest = ""

    def way(self, w):
        if w.id not in self.wanted_ways or w.id in self.ways:
            return
        tags = dict(w.tags)
        if tags.get("railway") not in ("rail", "subway"):
            return
        self.ways[w.id] = {"tags": tags, "nodes": [(n.ref, n.lon, n.lat) for n in w.nodes]}
        self.newest = max(self.newest, w.timestamp.strftime("%Y-%m-%dT%H:%M:%SZ"))

    def node(self, n):
        tags = dict(n.tags)
        if n.id in self.wanted_nodes:
            self.nodes[n.id] = (n.location.lon, n.location.lat)
        if "name" in tags and (tags.get("railway") in ("station", "stop", "halt") or tags.get("public_transport") in ("station", "stop_position")):
            self.named.append({"name": tags["name"], "en": tags.get("name:en"), "at": (n.location.lon, n.location.lat)})


def read(extracts, lines):
    ids = set()
    for line in lines["lines"]:
        for section in line["sections"]:
            ids |= set(section["osm"]["relations"])
        for tier in line["service"]["tiers"]:
            ids |= set(tier.get("osmRelations", []))
    wanted = Wanted(ids)
    for one in extracts:
        wanted.apply_file(one, filters=[osmium.filter.EntityFilter(osmium.osm.RELATION)])
    missing = sorted(ids - set(wanted.relations))
    if missing:
        sys.exit(f"OpenStreetMap's extract has no relation {missing}")
    ways = {ref for r in wanted.relations.values() for kind, ref, _ in r["members"] if kind == "w"}
    nodes = {ref for r in wanted.relations.values() for kind, ref, _ in r["members"] if kind == "n"}
    parts = Parts(ways, nodes)
    for one in extracts:
        parts.apply_file(one, locations=True, filters=[osmium.filter.KeyFilter("railway", "public_transport")])
    parts.relations = wanted.relations
    return parts


def n02_middles(path):
    """N02's stations: {(operator, line): {name: [the middle of each of
    its platform lines]}}."""
    with open(path, encoding="utf-8") as f:
        features = json.load(f)["features"]
    found = collections.defaultdict(lambda: collections.defaultdict(list))
    for feature in features:
        p = feature["properties"]
        coords = [tuple(c) for c in feature["geometry"]["coordinates"]]
        reach = kg.along(coords)
        found[(p["N02_004"], p["N02_003"])][p["N02_005"]].append(kg.point_at(coords, reach[-1] / 2, reach))
    return found


def section_ways(section, parts):
    """The ways a section's line is walked on."""
    chosen = {}
    for relation in section["osm"]["relations"]:
        for kind, ref, role in parts.relations[relation]["members"]:
            if kind != "w" or role in NOT_TRACK or ref not in parts.ways:
                continue
            way = parts.ways[ref]
            # The line's own relation holds its yards and sidings too; a
            # train's relation holds only the track that train runs on.
            service = way["tags"].get("service")
            if section["osm"]["kind"] == "infrastructure" and service in fk.SKIPPED_SERVICE:
                # On four-track sections a specific crossover can be
                # necessary to reach the continuing pair of main tracks.
                if service != "crossover" or ref not in section["osm"].get("crossovers", []):
                    continue
            chosen[ref] = way
    return chosen


class Graph:
    """A section's track, as `build_fukuoka_rail.track` joins it."""

    def __init__(self, ways):
        self.ways = ways
        holder = type("Ways", (), {"ways": ways})
        self.graph, self.at, self.way_of = fk.track(holder)
        self.extra = 0

    def add_point(self, point, reach):
        """A node at the place on the track nearest `point`, within
        `reach` metres: the node's name, how far it is from `point`, and
        the way it is on."""
        best = None
        for ref, way in self.ways.items():
            coords = [(n[1], n[2]) for n in way["nodes"]]
            found = kg.project(coords, point)
            if best is None or found["offset"] < best[0]["offset"]:
                best = (found, ref, way)
        if best is None or best[0]["offset"] > reach:
            return None
        found, ref, way = best
        a, b = way["nodes"][found["segment"]][0], way["nodes"][found["segment"] + 1][0]
        self.extra += 1
        name = -self.extra
        self.at[name] = found["at"]
        for other in (a, b):
            d = fk.metres(self.at[other], found["at"])
            self.graph[name].append((other, d))
            self.graph[other].append((name, d))
            self.way_of[(name, other)] = self.way_of[(other, name)] = ref
        return name, found["offset"], ref

    def near(self, points):
        """The nodes a station at one of `points` may be put on."""
        scored = sorted((min(fk.metres(self.at[n], p) for p in points), n) for n in self.at)
        if not scored or scored[0][0] > SNAP:
            return scored[0][0] if scored else None, []
        return scored[0][0], [n for d, n in scored if d <= min(SNAP, scored[0][0] + CHOICE)]


def walk(graph, choices, closed):
    """The nodes, one of each stop's choices, that make the whole line
    shortest (`build_fukuoka_rail.line_of`'s rule): for a ring, back to
    the node it began at."""
    def from_first(first):
        best = {n: (0.0, [n]) for n in first}
        for options in choices[1:] + ([first] if closed else []):
            reached = {}
            for n, (length, path) in best.items():
                for m, d in fk.distances(graph.graph, n, set(options)).items():
                    if m == n and d == 0 and len(options) > 1:
                        continue
                    if m not in reached or length + d < reached[m][0]:
                        reached[m] = (length + d, path + [m])
            if not reached:
                return None
            best = reached
        return min(best.values())

    if not closed:
        return from_first(choices[0])
    rounds = [r for r in (from_first([n]) for n in choices[0]) if r is not None]
    return min(rounds) if rounds else None


def trace(graph, stops):
    """The line through `stops`: its points, the index of each stop's
    point, and the ways it runs on, each with the points on it."""
    shape, vertices, runs = [graph.at[stops[0]]], [0], []
    for a, b in zip(stops, stops[1:]):
        path = fk.cheapest(graph.graph, a, b)
        if a == b or path is None:
            sys.exit("no track between two stops")
        shape += fk.simplified([graph.at[n] for n in path])[1:]
        vertices.append(len(shape) - 1)
        for p, q in zip(path, path[1:]):
            way = graph.way_of[(p, q)]
            if runs and runs[-1][0] == way and runs[-1][2] == len(vertices) - 1:
                runs[-1][1].append(graph.at[q])
            else:
                runs.append([way, [graph.at[p], graph.at[q]], len(vertices) - 1])
    return shape, vertices, runs


def kind_of(tags):
    if tags.get("tunnel") not in (None, "no", "building_passage"):
        return "tunnel"
    if tags.get("bridge") not in (None, "no"):
        return "bridge"
    return None


def structures_of(runs, graph, system, line_id, stretches):
    """The tunnels and bridges among `runs` that lie in one of
    `stretches` (the stops' stretches by their number)."""
    kept = []
    for way, points, stretch in runs:
        kind = kind_of(graph.ways[way]["tags"])
        if kind and stretch in stretches:
            kept.append({"way": way, "system": system, "kind": kind,
                         "points": [[round(x, 6), round(y, 6)] for x, y in fk.simplified(points)], "line": line_id})
    return kept


def rounded(points):
    return [[round(x, 6), round(y, 6)] for x, y in points]


def build_section(line, section, parts, n02, catalog, region, notes):
    key = f"{section['system']} {section['lineID']}"
    graph = Graph(section_ways(section, parts))
    if not graph.at:
        sys.exit(f"{key}: OpenStreetMap's extract has none of its track")
    listed = section["stations"]
    choices = []
    for code, name, ja, chinese, english in listed:
        points = next((n02[(section["operator"], n)][name] for n in section["n02Lines"]
                       if name in n02.get((section["operator"], n), {})), None)
        if not points:
            sys.exit(f"{key} {name}: N02 has no such station of {section['operator']}'s {section['n02Lines']}")
        nearest, nodes = graph.near(points)
        if not nodes:
            sys.exit(f"{key} {name}: the track passes {nearest:.0f} m from N02's station")
        # A named stop position can join two operators at the same
        # platform even where the N02 midpoint lies beyond the boundary.
        stop = section["osm"].get("stopNodes", {}).get(name)
        if stop is not None:
            if stop not in graph.at or min(fk.metres(graph.at[stop], p) for p in points) > SNAP:
                sys.exit(f"{key} {name}: stop node {stop} is not on the track near N02's station")
            nodes = [stop]
        choices.append(nodes)
        near = [p for p in parts.named if p["name"] in (name, ja) and p["en"] and min(fk.metres(p["at"], q) for q in points) <= fk.NAME_REACH]
        osm = collections.Counter(p["en"] for p in near).most_common(1)
        if osm and fk.ascii_fold(osm[0][0]) != fk.ascii_fold(english):
            notes.append(f"{key} {name}: OpenStreetMap says {osm[0][0]!r}, kept {english!r}")
    by_id = {p["id"]: p for p in catalog}
    ends = {}
    for end in ("start", "end"):
        portal = (section.get(end) or {}).get("portal")
        if not portal:
            continue
        added = graph.add_point(kc.portal_point(by_id[portal]), PORTAL_REACH)
        if added is None:
            sys.exit(f"{key}: OpenStreetMap's track does not pass within {PORTAL_REACH:.0f} m of {portal}")
        ends[end] = {"portal": by_id[portal], "node": added[0], "offset": added[1], "way": added[2]}
    waypoints = ([[ends["start"]["node"]]] if "start" in ends else []) + choices + ([[ends["end"]["node"]]] if "end" in ends else [])
    closed = bool(section.get("closed"))
    found = walk(graph, waypoints, closed)
    if found is None:
        sys.exit(f"{key}: no track through its stations in order")
    shape, vertices, runs = trace(graph, found[1])
    first = 1 if "start" in ends else 0
    last = first + len(listed) - 1 + (1 if closed else 0)
    cut = shape[vertices[first]:vertices[last] + 1]
    reach = kg.along(cut)
    offset = vertices[first]
    stations = []
    for n, (code, name, ja, chinese, english) in enumerate(listed):
        v = vertices[first + n] - offset
        stations.append({"code": code, "n02": name, "ja": ja, "name": chinese, "english": english,
                         "lon": round(cut[v][0], 6), "lat": round(cut[v][1], 6), "d": round(reach[v] / 1000, 4)})
    for station in stations:
        if not kg.inside(region["extent"], (station["lon"], station["lat"])):
            sys.exit(f"{key} {station['n02']} is off the map")
    built = {
        "section": section, "line": line, "stations": stations, "shape": rounded(cut), "km": round(reach[-1] / 1000, 4),
        "structures": structures_of(runs, graph, section["system"], section["lineID"], set(range(first + 1, last + 1))),
        "approaches": [],
    }
    for end, stretch in (("start", 1), ("end", len(vertices) - 1)):
        if end not in ends:
            continue
        portal = ends[end]["portal"]
        points = shape[:vertices[1] + 1] if end == "start" else shape[vertices[-2]:]
        total = kg.length(points)
        way = graph.ways[ends[end]["way"]]
        tunnels = structures_of(runs, graph, section["system"], section["lineID"], {stretch})
        at_portal = kind_of(way["tags"]) == "tunnel"
        tunnel = None
        if at_portal:
            # The tunnel may be several ways end to end: every tunnel way
            # of the line joined to the portal's.
            tunnel = {"way": ends[end]["way"], "name": way["tags"].get("tunnel:name"),
                      "km": round(tunnel_length(graph, ends[end]["way"]) / 1000, 3)}
        limit = way["tags"].get("maxspeed")
        station = stations[0 if end == "start" else -1]
        built["approaches"].append({
            "portal": portal["id"], "system": section["system"], "line": section["lineID"], "end": end,
            "station": station["name"], "stationCode": station["code"],
            "km": round(total / 1000, 4),
            "headingAtPortal": round(kg.heading_at(points, 0.0 if end == "start" else total), 1),
            "portalHeading": portal["headingDegrees"],
            "offsetM": round(ends[end]["offset"], 2),
            "maxSpeedKmh": int(limit) if limit and limit.isdigit() else None,
            "tunnelAtPortal": tunnel,
            "points": rounded(points),
            "structures": [{k: v for k, v in s.items()} for s in tunnels],
        })
    return built


def tunnel_length(graph, way):
    """The length of the tunnel `way` is part of: the tunnel ways of the
    section joined end to end with it."""
    ends = collections.defaultdict(list)
    for ref, other in graph.ways.items():
        if kind_of(other["tags"]) == "tunnel":
            ends[other["nodes"][0][0]].append(ref)
            ends[other["nodes"][-1][0]].append(ref)
    seen, queue = {way}, [way]
    while queue:
        nodes = graph.ways[queue.pop()]["nodes"]
        for node in (nodes[0][0], nodes[-1][0]):
            for ref in ends[node]:
                if ref not in seen:
                    seen.add(ref)
                    queue.append(ref)
    return sum(kg.length([(n[1], n[2]) for n in graph.ways[ref]["nodes"]]) for ref in seen)


def calls_of(line, built, parts):
    """Each kind of train's calls, as the codes of the line's stations in
    the line's order."""
    # A station two sections share (Shin-Osaka) is one call, under the
    # first's code.
    stations = []
    for one in built:
        for station in one["stations"]:
            if station["n02"] not in [s["n02"] for s in stations]:
                stations.append(station)
    code_of = {s["n02"]: s["code"] for s in stations}
    order = {s["code"]: n for n, s in enumerate(stations)}
    tiers = []
    for tier in line["service"]["tiers"]:
        listed = tier.get("stops")
        source = "tools/kansai-map/kansai_lines.json"
        if listed == "all":
            between = tier.get("between")
            a, b = (order[code_of[between[0]]], order[code_of[between[1]]]) if between else (0, len(stations) - 1)
            calls = [s["code"] for s in stations[min(a, b):max(a, b) + 1]]
        elif isinstance(listed, list):
            calls = sorted((code_of[name] for name in listed), key=order.get)
        else:
            calls = None
        relations = tier.get("osmRelations")
        if relations:
            seen = set()
            for relation in relations:
                for kind, ref, role in parts.relations[relation]["members"]:
                    if kind != "n" or ref not in parts.nodes:
                        continue
                    at = parts.nodes[ref]
                    d, station = min(((kg.metres(at, (s["lon"], s["lat"])), s) for s in stations), key=lambda found: found[0])
                    if d <= STOP_REACH:
                        seen.add(station["code"])
            read = sorted(seen, key=order.get)
            if calls is not None and read != calls:
                sys.exit(f"{line['key']} {tier['ja']}: OpenStreetMap's relation calls at {read}, the specification at {calls}")
            calls = read
            source = "OpenStreetMap, relation " + ", ".join(str(r) for r in relations)
        if calls is None:
            passed = {code_of[name] for name in tier.get("passes", [])}
            calls = [s["code"] for s in stations if s["code"] not in passed]
        tiers.append({"ja": tier["ja"], "en": tier["en"], "calls": calls, "source": source})
    return tiers


def write_system(system, built, osm, *, staged=STAGED, note=NOTE):
    out = os.path.join(staged, system)
    os.makedirs(out, exist_ok=True)
    lines = []
    for one in built:
        section, stations = one["section"], one["stations"]
        headway = one["line"]["service"]["headwaySec"][section["lineID"]]
        ds = [s["d"] for s in stations] + ([one["km"]] if section.get("closed") else [])
        stored = {
            "id": section["lineID"], "name": section["zh"], "color": section["colour"],
            "peakHeadwaySec": headway["peak"], "offpeakHeadwaySec": headway["offpeak"],
            "headway_estimated": headway["grade"] != "official",
            **section["track"],
        }
        if section.get("closed"):
            # As Kaohsiung's Circular Light Rail (decision 535): the
            # stations once each, the shape closed, the way round's length.
            stored.update({"loop": True, "loopLen": one["km"]})
        stored.update({
            "stations": [{"name": s["name"], "lat": s["lat"], "lon": s["lon"], "d": s["d"]} for s in stations],
            "shape": [[y, x] for x, y in one["shape"]],
            "segs": [{"run": kc.run_seconds(b - a, section["run"])} for a, b in zip(ds, ds[1:])],
            "dwellSec": [section["run"]["dwellSec"]] * len(stations),
        })
        lines.append(stored)
    fk.write(out, f"{system}.json", {"system": system.upper(), "source_notes": note, "lines": lines})
    fk.write(out, "track_lines.geojson", {
        "type": "FeatureCollection", "source": note, "osm": osm,
        "features": [{"type": "Feature",
                      "properties": {"sys": system, "id": one["section"]["lineID"], "lineKey": f"{system}|{one['section']['lineID']}",
                                     "name": one["section"]["zh"], "color": one["section"]["colour"], "sortKey": n, "kind": "track"},
                      "geometry": {"type": "LineString", "coordinates": one["shape"]}} for n, one in enumerate(built)],
    })
    fk.write(out, "track_stations.geojson", {
        "type": "FeatureCollection", "source": note, "osm": osm,
        "features": [{"type": "Feature",
                      "properties": {"sys": system, "lineId": one["section"]["lineID"], "lineKey": f"{system}|{one['section']['lineID']}",
                                     "name": s["name"], "code": s["code"], "color": one["section"]["colour"]},
                      "geometry": {"type": "Point", "coordinates": [s["lon"], s["lat"]]}}
                     for one in built for s in one["stations"]],
    })
    every = {s["name"]: {"en": s["english"], "ja": s["ja"]} for one in built for s in one["stations"]}
    fk.write(out, "station_names.json", {
        "source": note,
        "systems": {system: {name: every[name] for name in sorted(every)}},
        "routes": {system: {one["section"]["zh"]: {"en": one["section"]["en"], "ja": one["section"]["ja"]} for one in built}},
    })
    fk.write(out, "rail_structures.json", {
        "_readme": "Where the lines of track_lines.geojson are on viaducts and bridges (bridge) or in tunnels (tunnel), "
                   "one OpenStreetMap way each; the rest is on the ground (embankments and cuttings). Made by "
                   "tools/kansai-map/build_kansai_lines.py.",
        "source": {"openStreetMap": osm},
        "structures": [s for one in built for s in one["structures"]],
    })
    return out


def main(n02_path, *extracts, only=None):
    lines, region = kc.load("kansai_lines.json"), kc.load("kansai_region.json")
    catalog = kc.portal_catalog()
    problems = kc.check_lines(lines, catalog) + kc.check_region(region, catalog, kc.region_ids(), lines)
    if problems:
        sys.exit("\n".join(problems))
    selected = lines["lines"]
    if only:
        unknown = set(only) - set(kc.staged_systems(lines))
        if unknown:
            sys.exit(f"Unknown systems: {sorted(unknown)}")
        selected = [line for line in selected if any(s["system"] in only for s in line["sections"])]
        if any(s["system"] not in only or s.get("start") or s.get("end")
               for line in selected for s in line["sections"]):
            sys.exit("Rebuild all systems together for portal or split lines")
    parts = read(extracts, {"lines": selected})
    n02 = n02_middles(n02_path)
    notes, built = [], collections.OrderedDict()
    for line in selected:
        for section in line["sections"]:
            built.setdefault(section["system"], []).append(build_section(line, section, parts, n02, catalog, region, notes))
    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0",
           "extract": ", ".join(os.path.basename(one) for one in extracts),
           "newestTrackEdit": parts.newest, "method": "tools/kansai-map/build_kansai_lines.py"}
    by_key = kc.load("service_patterns.json", STAGED)["lines"] if only else {}
    for line in selected:
        mine = [one for sections in built.values() for one in sections if one["line"] is line]
        by_key[line["key"]] = {"tiers": calls_of(line, mine, parts)}
    by_key = {line["key"]: by_key[line["key"]] for line in lines["lines"]}
    os.makedirs(STAGED, exist_ok=True)
    for system, sections in built.items():
        write_system(system, sections, osm)
    approaches = [a for sections in built.values() for one in sections for a in one["approaches"]]
    if not only:
        kc.write_header()
        fk.write(STAGED, "portal_approaches.json", {
            "_readme": "The Shinkansen's track between each portal of the Kansai map's first wave and the line's last station "
                       "that way, in the line's own direction (west to east): its points, its tunnels and bridges, which way "
                       "it runs at the portal and how far OpenStreetMap's track passes from decision 1245's place. Made by "
                       "tools/kansai-map/build_kansai_lines.py.",
            "source": {"openStreetMap": osm}, "approaches": approaches,
        })
    fk.write(STAGED, "service_patterns.json", {
        "_readme": "Which stations each kind of train calls at, as the stations' codes in the "
                   "line's order. Made by tools/kansai-map/build_kansai_lines.py from kansai_lines.json and "
                   "OpenStreetMap's route relations (© OpenStreetMap contributors, ODbL 1.0).",
        "lines": by_key,
    })
    measured = kc.measured(lines)
    for m in measured:
        for real in m["againstReal"]:
            if abs(real["measuredKm"] - real["realKm"]) > real["realKm"] * kc.KM_TOLERANCE:
                sys.exit(f"{m['system']} {m['id']}: {real['from']} to {real['to']} measures {real['measuredKm']:.2f} km, "
                         f"the line's own is {real['realKm']} km")
    batch = {
        "inputs": {
            os.path.basename(n02_path): {
                "sha256": fk.sha256(n02_path), "from": "https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip "
                "(UTF-8/N02-25_Station.geojson)", "licence": "CC BY 4.0, " + MLIT},
            **{os.path.basename(one): {
                "sha256": fk.sha256(one), "from": f"https://osmtoday.com/asia/japan/{os.path.basename(one)} (whole, not cut)",
                "licence": "ODbL 1.0, © OpenStreetMap contributors"} for one in extracts},
        },
        "newestTrackEdit": parts.newest,
    }
    if only:
        sources = kc.load("kansai_sources.json")
        # A newer extract may have the same filename as the original.
        # Override the input record only for the systems rebuilt here.
        for system in built:
            sources.setdefault("systemInputs", {})[system] = batch
        sources["notes"] = [n for n in sources["notes"] if n.split()[0] not in built] + notes
        if "gsi" in sources:
            sources["gsi"]["lines"] = [e for e in sources["gsi"]["lines"] if e["lineKey"].split("|")[0] not in built]
    else:
        sources = {
            "task": "KANSAI-DAY2-PACK-AND-CORE-LINES-PIPELINE", "decision": 1257, "staged": "tools/kansai-map/staged",
            **batch,
            "approaches": [{k: v for k, v in a.items() if k not in ("points", "structures")} for a in approaches],
            "notes": notes,
        }
    sources.update(lines=measured, files=kc.staged_files())
    fk.write(HERE, "kansai_sources.json", sources)
    for m in measured:
        print(f"{m['system']} {m['id']}: {m['stations']} stations {m['km']:.2f} km {m['points']} points; tunnels {m['tunnelKm']} km, "
              f"viaducts {m['viaductKm']} km; {m['endToEndSec'] // 60} min end to end")
    for a in approaches:
        tunnel = a["tunnelAtPortal"]
        print(f"{a['portal']}: {a['km']:.2f} km {'to' if a['end'] == 'end' else 'from'} {a['station']}, {a['offsetM']} m off, "
              f"runs {a['headingAtPortal']}° (the portal {a['portalHeading']}°), "
              f"{'in a tunnel ' + str(tunnel['km']) + ' km long' + (' (' + tunnel['name'] + ')' if tunnel['name'] else '') if tunnel else 'in the open'}, "
              f"{a['maxSpeedKmh']} km/h")
    for note in notes:
        print("note:", note)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Build Kansai railway data from N02 and whole OSM extracts.")
    parser.add_argument("n02")
    parser.add_argument("extracts", nargs="+")
    parser.add_argument("--only", nargs="+", help="Rebuild just these non-portal systems in an existing stage")
    args = parser.parse_args()
    main(args.n02, *args.extracts, only=args.only)
