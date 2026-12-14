#!/usr/bin/env python3
"""Stage the Osaka Metro Yotsubashi Line only (decision 1460). Rebuild with pyosmium:

    python3 -I tools/kansai-map/build_kansai_wave3c.py N02-25_Station.geojson kansai.pbf --cache optbv-cache

The cache is read offline. Coordinates in the survey are WGS84 [lon, lat].
"""
import argparse
import copy
from dataclasses import replace
import json
from pathlib import Path
import shutil
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import build_kansai_wave3d as w3d  # noqa: E402
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402
import snap_kansai_to_gsi as gsi  # noqa: E402

SYSTEM = "osakametro"
STAGED = HERE / "staged" / "wave3c"
SPEC = "kansai_wave3c_lines.json"
SOURCES = "kansai_wave3c_sources.json"
OPERATOR = "大阪市高速電気軌道"
DEPOT_WAY = 247150064  # 緑木検車場, wikidata Q85883200
# The same station in the base stage and in Wave 3B, measured platform to platform.
INTERCHANGES = (("Y11", "osakametro", "M16"), ("Y11", "wave3a/osakametro", "T20"),
                ("Y13", "osakametro", "M18"), ("Y13", "wave3b/osakametro", "C16"),
                ("Y14", "osakametro", "M19"), ("Y15", "osakametro", "M20"),
                ("Y16", "osakametro", "M21"))
polygon = w3d.polygon


def specification():
    """Adapt the named Wave 3 fields to the five columns read by build_section.
    Column 1 is N02's name, which differs only at Namba."""
    spec = kc.load(SPEC)
    for _, section in kc.sections(spec):
        rows = section["stations"]
        section["kana"] = {r["code"]: r["kana"] for r in rows}
        section["stations"] = [[r["code"], r.get("n02", r["ja"]), r["ja"], r["stationKey"], r["en"]]
                               for r in rows]
    return spec


def check_contract(spec):
    """The Wave 3 contract's rows, in order, with the same keys and names."""
    contract, = [l for l in kc.load("kansai_wave3_spec.json")["lines"] if l["wave"] == "3C"]
    rows = [r for _, section in kc.sections(kc.load(SPEC)) for r in section["stations"]]
    keys = ("code", "stationKey", "ja", "kana", "en")
    if (contract["id"] != spec["lines"][0]["key"]
            or [[r[k] for k in keys] for r in rows] != [[s[k] for k in keys] for s in contract["stations"]]):
        raise ValueError("The Yotsubashi Line differs from kansai_wave3_spec.json")
    return {s["code"]: s["canonicalKey"] for s in contract["stations"]}


def station_nodes(section, parts, n02):
    """The southbound train's stops, checked against N02 and the northbound train's."""
    relation, = section["osm"]["relations"]
    route, back = parts.relations[relation], parts.relations[section["osm"]["reverse"]]

    def stops(r):
        return [ref for kind, ref, role in r["members"] if kind == "n" and role == "stop"]

    rows = section["stations"]
    there, again = stops(route), stops(back)[::-1]
    if (len(there) != len(rows) or len(again) != len(rows) or route["tags"]["ref"] != section["lineID"]
            or back["tags"]["ref"] != section["lineID"] or route["tags"]["route"] != "subway"):
        raise ValueError(f"Unexpected route or stop count in {relation}")
    names = {(p["at"], p["name"]) for p in parts.named}
    offsets = {}
    for (code, name, ja, *_), node, other in zip(rows, there, again):
        at, opposite = parts.nodes[node], parts.nodes[other]
        middle, = n02[section["operator"], section["n02Lines"][0]][name]
        offset = kg.metres(at, middle)
        if not {(at, name), (at, ja)} & names or offset > 100 or kg.metres(at, opposite) > 30:
            raise ValueError(f"{code} {name}: check OSM stops {node}, {other} against N02")
        offsets[code] = {"node": node, "at": at, "n02Middle": middle, "n02OffsetM": round(offset, 2),
                         "northboundNode": other, "northboundAt": opposite,
                         "betweenTracksM": round(kg.metres(at, opposite), 2)}
    section["osm"]["stopNodes"] = {row[1]: node for row, node in zip(rows, there)}
    return offsets


def inside(ring, point):
    """Even-odd rule on a closed [lon, lat] ring."""
    x, y = point
    hit = False
    for (ax, ay), (bx, by) in zip(ring, ring[1:]):
        if (ay > y) != (by > y) and x < ax + (y - ay) * (bx - ax) / (by - ay):
            hit = not hit
    return hit


def depot_survey(extract, parts, section, stations, shape):
    """The Midorigi parcel, its lead from the main line near Kitakagaya and
    the yard behind it, independently of the passenger relations."""
    import osmium

    main = {}  # node: (way, [lon, lat]) of either direction's main track
    for relation in (*section["osm"]["relations"], section["osm"]["reverse"]):
        for kind, ref, _ in parts.relations[relation]["members"]:
            if kind == "w":
                main.update((n, (ref, [x, y])) for n, x, y in parts.ways[ref]["nodes"])
    ways, parcel, tags = {}, None, {}
    data = osmium.FileProcessor(extract).with_locations().with_filter(
        osmium.filter.TagFilter(("railway", "subway"), ("landuse", "railway")))
    for obj in data:
        if not obj.is_way():
            continue
        nodes = [(n.ref, [n.lon, n.lat]) for n in obj.nodes]
        if obj.id == DEPOT_WAY:
            parcel, tags = nodes, dict(obj.tags)
        elif (obj.tags.get("railway") == "subway"
              and any(135.465 < x < 135.49 and 34.600 < y < 34.63 for _, (x, y) in nodes)):
            ways[obj.id] = {"tags": dict(obj.tags), "nodes": nodes}
    if not parcel or tags.get("landuse") != "railway" or tags.get("wikidata") != "Q85883200":
        raise ValueError(f"Check the Midorigi parcel {DEPOT_WAY}")
    ring = [p for _, p in parcel]
    footprint = polygon(ring)

    # Every subway way joined to the main track that is not itself main track.
    relation_ways = {w for w, _ in main.values()}
    branches = [w for w, way in ways.items() if w not in relation_ways
                and any(n in main for n, _ in way["nodes"])]
    by_node = {}
    for w, way in ways.items():
        for n, _ in way["nodes"]:
            by_node.setdefault(n, set()).add(w)

    def joined(start):
        seen, queue = {start}, [start]
        while queue:
            for n, _ in ways[queue.pop()]["nodes"]:
                for other in by_node[n] - seen - relation_ways:
                    seen.add(other)
                    queue.append(other)
        return sorted(seen)

    def row(w):
        way = ways[w]
        points = [p for _, p in way["nodes"]]
        return {"way": w, "service": way["tags"].get("service"), "layer": way["tags"].get("layer"),
                "tunnel": way["tags"].get("tunnel"), "lengthM": round(kg.length(points), 2),
                "insideParcel": sum(inside(ring, p) for p in points), "points": points}

    y20, y21 = stations["Y20"], stations["Y21"]
    yard_lead = tails = None
    for w in branches:
        way = ways[w]
        junction, = [(n, p) for n, p in way["nodes"] if n in main]
        record = {**row(w), "junctionNode": junction[0], "junctionAt": junction[1],
                  "mainWay": main[junction[0]][0],
                  "fromY20M": round(kg.metres(junction[1], y20), 2),
                  "fromY21M": round(kg.metres(junction[1], y21), 2),
                  "alongLineM": round(kg.project(shape, junction[1])["along"], 2)}
        if len(joined(w)) > 2:
            if yard_lead:
                raise ValueError("More than one lead into Midorigi")
            yard_lead = record
        else:
            tails = (tails or []) + [record]
    lead_way = yard_lead["way"]
    yard = [row(w) for w in joined(lead_way) if w != lead_way]
    portal = ways[lead_way]["nodes"][-1 if ways[lead_way]["nodes"][0][0] in main else 0]
    y20_d = kg.project(shape, y20)["along"]
    yard_lead.update(beyondY20M=round(yard_lead["alongLineM"] - y20_d, 2),
                     portalNode=portal[0], portalAt=portal[1], portalInsideParcel=inside(ring, portal[1]))
    sidings = [t for t in yard if t["service"] == "yard"]
    return {
        "coordinates": "WGS84 [longitude, latitude], local planar areas in square metres",
        "midorigi": {
            "landuseWay": DEPOT_WAY, "name": tags.get("name"), "wikidata": tags["wikidata"],
            "station": "Y20", "landuse": {**footprint, "fromY20M": round(kg.metres(footprint["centroid"], y20), 2),
                                          "fromY21M": round(kg.metres(footprint["centroid"], y21), 2)},
            "lead": yard_lead,
            "yardTracks": yard,
            "yardSummary": {"ways": len(yard), "sidingWays": len(sidings),
                            "lengthM": round(sum(t["lengthM"] for t in yard), 2),
                            "sidingLengthM": round(sum(t["lengthM"] for t in sidings), 2),
                            "waysInsideParcel": sum(t["insideParcel"] == len(t["points"]) for t in yard)},
            "note": "OSM joins the lead to the northbound main track only. The middle track 2 at "
                    "Kitakagaya and the yard's internal crossovers are not mapped as separate ways.",
        },
        "suminoekoenTails": sorted(tails or [], key=lambda t: t["way"]),
    }


# N02's line and station name of each staged station measured against.
OTHER_N02 = {"M16": ("1号線(御堂筋線)", "梅田"), "M18": ("1号線(御堂筋線)", "本町"),
             "M19": ("1号線(御堂筋線)", "心斎橋"), "M20": ("1号線(御堂筋線)", "難波"),
             "M21": ("1号線(御堂筋線)", "大国町"), "C16": ("4号線(中央線)", "本町"),
             "T20": ("2号線(谷町線)", "東梅田")}


def interchanges(stations, n02, section):
    """Stop-to-stop distances to the other lines' staged stations, and
    between N02's platform midpoints of the same pairs."""
    own = {code: name for code, name, *_ in section["stations"]}
    out = []
    for code, folder, other in INTERCHANGES:
        doc = kc.load("track_stations.geojson", Path(kc.STAGED) / folder)
        feature, = [f for f in doc["features"] if f["properties"]["code"] == other]
        line, name = OTHER_N02[other]
        theirs, = n02[OPERATOR, line][name]
        mine, = n02[OPERATOR, section["n02Lines"][0]][own[code]]
        at = feature["geometry"]["coordinates"]
        out.append({"code": code, "other": other, "staged": "staged/" + folder,
                    "name": feature["properties"]["name"], "otherAt": at,
                    "stagedM": round(kg.metres(stations[code], at), 2), "n02M": round(kg.metres(mine, theirs), 2)})
    return out


def calibrate(snap, profile, reader, line, section):
    """As build_kansai_wave3d.calibrate, for this stage's folder."""
    lid, shape = line["id"], line["shape"]
    tiles = snap.collect_tiles_for_lines([shape], buffer_m=profile.tile_buffer_m, z=16)
    cached = [tile for tile in tiles if reader.get_tile(16, *tile)]
    lat0, lon0 = (sum(axis) / len(shape) for axis in zip(*shape))
    available, rails = set(), []
    for tile in cached:
        features = snap.load_clipped_railcl_features([tile], reader, profile, lat0, lon0)
        if features:
            available.add(tile)
            rails.extend(f.xy for f in features)
    entry = {"lineKey": f"{SYSTEM}|{lid}", "applied": False,
             "offlineTiles": {"requested": len(tiles), "cached": len(cached),
                              "missing": len(tiles) - len(cached), "withSubway": len(available)},
             "cachedTiles": cached}
    if not rails:
        entry.update(left=["No cached subway RailCL"], cachedAfter=None)
        return entry

    def offsets(points):
        return w3d.cached_offsets(snap, points, available, rails, lat0, lon0)

    entry["cachedBefore"] = offsets(shape)
    with tempfile.TemporaryDirectory() as folder:
        candidate = Path(folder) / SYSTEM
        shutil.copytree(STAGED / SYSTEM, candidate)
        report = snap.calibrate_system(profile, staged_root=Path(folder), mappack_dir=candidate,
                                       reader=reader, line_ids={lid})
        entry.update(gsi.summary(report)[0])
        reasons = gsi.refusals(report, [section])
        if len(cached) != len(tiles):
            reasons.append("Incomplete offline tile coverage")
        entry["left"] = reasons
        doc = kc.load(f"{SYSTEM}.json", candidate)
        moved = next(l for l in doc["lines"] if l["id"] == lid)
        entry["cachedAfter"] = offsets(moved["shape"])
        if not reasons:
            ds = [s["d"] for s in moved["stations"]]
            moved["segs"] = [{"run": kc.run_seconds(b - a, section["run"])} for a, b in zip(ds, ds[1:])]
            gsi.write(candidate, f"{SYSTEM}.json", doc)
            shutil.copytree(candidate, STAGED / SYSTEM, dirs_exist_ok=True)
            entry["applied"] = True
    return entry


def align(spec, cache):
    import snap_fukuoka_to_gsi as snap

    # The Midosuji Line's JR以外 zone lies 6 km north of this line; leave it out.
    profile = replace(gsi.profiles(snap)[SYSTEM], name="kansai-wave3c-" + SYSTEM, extra_rtcode_zones=())
    reader = snap.OfflineTileCacheReader(cache)
    doc = kc.load(f"{SYSTEM}.json", STAGED / SYSTEM)
    try:
        reports = [calibrate(snap, profile, reader, line, section)
                   for line, (_, section) in zip(doc["lines"], kc.sections(spec))]
    finally:
        reader.close()
    return {"credit": snap.GSI_CREDIT, "source": snap.oq.GSI_OPTBV_URL, "rtcode": "地下鉄",
            "maxOffsetM": profile.max_offset_m, "maxM": gsi.CLEAN_MAX_M, "maxTurnDeg": gsi.CLEAN_TURN_DEG,
            "allowances": {}, "lines": reports,
            "method": "Individual z16 trial. cachedBefore and cachedAfter sample every 5 m in tiles with subway "
                      "RailCL only. after is the trial including gaps. Retain OSM on missing tiles or failed gates."}


def main(n02_file, extract, cache):
    import build_kansai_lines as build

    spec = specification()
    canonical = check_contract(spec)
    reading = copy.deepcopy(spec)
    for _, section in kc.sections(reading):
        section["osm"]["relations"] = [*section["osm"]["relations"], section["osm"]["reverse"]]
    parts = build.read([extract], reading)
    n02 = build.n02_middles(n02_file)
    region = kc.load("kansai_region.json")
    (line, section), = kc.sections(spec)
    notes = []
    stops = station_nodes(section, parts, n02)
    built = [build.build_section(line, section, parts, n02, [], region, notes)]
    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0", "extract": "kansai.pbf",
           "newestTrackEdit": parts.newest, "method": "tools/kansai-map/build_kansai_wave3c.py"}
    note = (build.MLIT + ". Tracks and structures © OpenStreetMap contributors, ODbL 1.0. "
            "Names and codes: kansai_wave3_spec.json. Headways and running times estimated.")
    out = build.write_system(SYSTEM, built, osm, staged=STAGED, note=note)
    gsi_report = align(spec, cache)
    structures = kc.load("rail_structures.json", out)["structures"]
    features = kc.load("track_stations.geojson", out)
    levels = kc.load("kansai_wave3_spec.json")["trackLevels"]
    stations = {}
    for feature in features["features"]:
        props = feature["properties"]
        code = props["code"]
        stations[code] = feature["geometry"]["coordinates"]
        kinds = {s["kind"] for s in structures if s["line"] == props["lineId"]
                 and kg.project(s["points"], stations[code])["offset"] < 1}
        if kinds != {"tunnel"}:
            raise ValueError(f"Check structure at {code}")
        props.update(stationKey=props["name"], canonicalKey=canonical[code], kana=section["kana"][code],
                     structure="tunnel")
        level = levels.get(f"{SYSTEM}:{props['lineId']}|{props['name']}")
        if level:
            props["trackLevel"] = level
    gsi.write(out, "track_stations.geojson", features)
    problems = kc.check_staged(spec, region, STAGED)
    if problems:
        raise ValueError("\n".join(problems))
    measured = kc.measured(spec, STAGED)
    for m, original in zip(measured, built):
        km = m["againstReal"][0]["realKm"]
        m.update(osmKm=original["km"], errorPct=round((m["km"] / km - 1) * 100, 4))
        print(m["id"], m["stations"], m["km"], m["errorPct"])
    shape = [[x, y] for y, x in kc.load(f"{SYSTEM}.json", out)["lines"][0]["shape"]]
    sources = {
        "task": "KANSAI-WAVE3C-YOTSUBASHI-PIPELINE", "decision": 1460,
        "inputs": {
            "N02-25_Station.geojson": {"sha256": build.fk.sha256(n02_file), "licence": build.MLIT,
                "from": "https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip"},
            "kansai.pbf": {"sha256": build.fk.sha256(extract), "licence": "© OpenStreetMap contributors, ODbL 1.0",
                           "from": "https://osmtoday.com/asia/japan/kansai.pbf"}},
        "official": {
            "lengthKm": "https://www.city.osaka.lg.jp/fukushutosuishin/cmsfiles/contents/0000165/165915/"
                        "10shiryou1_shiryouhen.pdf"},
        "newestTrackEdit": parts.newest, "notes": notes, "stops": stops,
        "lines": measured, "interchanges": interchanges(stations, n02, section), "gsi": gsi_report,
        "depots": depot_survey(extract, parts, section, stations, shape),
        "files": kc.staged_files(STAGED),
        "sha256": {p.name: build.fk.sha256(p) for p in sorted(Path(out).iterdir()) if p.is_file()},
    }
    (HERE / SOURCES).write_text(json.dumps(sources, ensure_ascii=False, allow_nan=False, indent=2) + "\n",
                                encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("n02")
    parser.add_argument("extract")
    parser.add_argument("--cache", type=Path, required=True)
    args = parser.parse_args()
    main(args.n02, args.extract, args.cache)
