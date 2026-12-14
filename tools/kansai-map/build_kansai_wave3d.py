#!/usr/bin/env python3
"""Stage Kyoto Municipal Subway only (decision 1438). Rebuild with pyosmium:

    python3 -I tools/kansai-map/build_kansai_wave3d.py N02-25_Station.geojson kansai.pbf --cache optbv-cache

The cache is read offline. Coordinates in the survey are WGS84 [lon, lat].
"""
import argparse
from dataclasses import replace
import json
import math
from pathlib import Path
import shutil
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import kansai_contracts as kc
import kansai_geometry as kg
import snap_kansai_to_gsi as gsi

SYSTEM = "kyotosubway"
STAGED = HERE / "staged" / "wave3d"
SPEC = "kansai_wave3d_lines.json"
SOURCES = "kansai_wave3d_sources.json"
GUIDE = "https://www2.city.kyoto.lg.jp/kotsu/webguide/{}/tika/travel_time.html"


def specification():
    """Adapt the named Wave 3 fields to the five columns read by build_section."""
    spec = kc.load(SPEC)
    for _, section in kc.sections(spec):
        rows = section["stations"]
        section["kana"] = {r["code"]: r["kana"] for r in rows}
        section["stations"] = [[r["code"], r["ja"], r["ja"], r["stationKey"], r["en"]] for r in rows]
    return spec


def station_nodes(section, parts, n02):
    """Use the actual stopping track, including the municipal platform at Takeda."""
    relation, = section["osm"]["relations"]
    route = parts.relations[relation]
    stops = [ref for kind, ref, role in route["members"] if kind == "n" and role == "stop"]
    rows = section["stations"]
    if (len(stops) != len(rows) or route["tags"]["ref"] != section["lineID"]
            or route["tags"]["route"] != "subway"):
        raise ValueError(f"Unexpected route or stop count in {relation}")
    names = {(p["at"], p["name"]) for p in parts.named}
    offsets = {}
    for (code, name, *_), node in zip(rows, stops):
        at = parts.nodes[node]
        middle, = n02[section["operator"], section["ja"]][name]
        offset = kg.metres(at, middle)
        if (at, name) not in names or offset > 100:
            raise ValueError(f"{code} {name}: check OSM stop {node} against N02")
        offsets[code] = {"node": node, "at": at, "n02Middle": middle, "n02OffsetM": round(offset, 2)}
    section["osm"]["stopNodes"] = {row[1]: node for row, node in zip(rows, stops)}
    return offsets


def polygon(ring):
    """Shoelace moments about a local origin. WGS84 radii of curvature at mid-latitude."""
    if len(ring) < 4 or ring[0] != ring[-1]:
        raise ValueError("Expected a closed OSM ring")
    lon, lat = ring[0]
    xy = [(x - lon, y - lat) for x, y in ring]
    twice = xsum = ysum = 0.0
    for (x, y), (u, v) in zip(xy, xy[1:]):
        cross = x * v - u * y
        twice += cross
        xsum += (x + u) * cross
        ysum += (y + v) * cross
    centre = [lon + xsum / (3 * twice), lat + ysum / (3 * twice)]
    phi = math.radians(centre[1])
    f = 1 / 298.257223563
    e2 = f * (2 - f)
    area_scale = math.radians(6378137)**2 * math.cos(phi) * (1 - e2) / (1 - e2 * math.sin(phi)**2)**2
    return {"centroid": [round(v, 8) for v in centre], "areaM2": round(abs(twice) * area_scale / 2, 2),
            "ring": ring}


def depot_survey(extract, stations):
    """OSM railway parcel and depot tracks, independently of passenger relations."""
    import osmium

    buildings = {868354340: "パセオ・ダイゴロー西館", 234280027: "京都市交通局醍醐保守事務所"}
    boundary = (445216262, 949626236)  # Western Kintetsu track beside the yard.
    ways, yards, main_nodes, entrances, parcels = {}, {"K": [], "T": []}, {}, [], []
    data = osmium.FileProcessor(extract).with_locations().with_filter(
        osmium.filter.TagFilter(("railway", "subway"), ("railway", "subway_entrance"),
                                ("railway", "rail"), ("landuse", "railway"),
                                *(("name", name) for name in buildings.values())))
    for obj in data:
        if obj.is_node():
            if obj.tags.get("railway") == "subway_entrance":
                at = [obj.location.lon, obj.location.lat]
                if min(kg.metres(at, stations[c]) for c in ("T03", "T04")) < 200:
                    entrances.append({"node": obj.id, "at": at})
            continue
        if not obj.is_way():
            continue
        if obj.id in buildings:
            if not obj.tags.get("building") or obj.tags.get("name") != buildings[obj.id]:
                raise ValueError(f"Check building {obj.id}")
        elif obj.id not in boundary and obj.tags.get("landuse") != "railway" and obj.tags.get("railway") != "subway":
            continue
        nodes = [(n.ref, [n.lon, n.lat]) for n in obj.nodes]
        if obj.id in buildings or obj.id in boundary or obj.id == 196489055:
            if obj.id == 196489055 and obj.tags.get("landuse") != "railway":
                raise ValueError("Check the Takeda railway parcel")
            ways[obj.id] = nodes
            continue
        # Both stations and the entire mapped approach lie inside this window.
        daigo = any(135.805 < x < 135.818 and 34.948 < y < 34.965 for _, (x, y) in nodes)
        if obj.tags.get("landuse") == "railway":
            if daigo:
                parcels.append(obj.id)
            continue
        if obj.tags.get("operator") != "京都市":
            continue
        if not daigo and not any(135.753 < x < 135.757 and 34.957 < y < 34.962 for _, (x, y) in nodes):
            continue
        if not obj.tags.get("service"):
            main_nodes.update(nodes)
        elif obj.tags.get("service") == "yard":
            yards["T" if daigo else "K"].append((obj.id, obj.tags.get("layer"), obj.tags.get("tunnel"), nodes))

    def tracks(lid):
        station = stations["K15" if lid == "K" else "T04"]
        result = []
        for way, layer, tunnel, nodes in yards[lid]:
            points = [p for _, p in nodes]
            result.append({"way": way, "layer": layer, "tunnel": tunnel,
                           "mainJunctions": [{"node": n, "at": p, "fromStationM": round(kg.metres(station, p), 2)}
                                             for n, p in nodes if n in main_nodes],
                           "lengthM": round(kg.length(points), 2), "points": points})
        return result

    # Retain the literal parcel as well as a separate estimate without the
    # station, southern turnback and running tracks. Join the west outline
    # to the adjacent Kintetsu rail at its two ends.
    parcel = ways[196489055]
    ids = [n for n, _ in parcel]
    edge = parcel[ids.index(4426715991):ids.index(2068163057) + 1]
    rail = ways[boundary[0]] + ways[boundary[1]][1:]
    core = polygon([p for _, p in edge + rail + edge[:1]])
    full = polygon([p for _, p in parcel])
    previous = [135.755081, 34.959003]
    official = 67670.88
    for footprint in (full, core):
        footprint.update(fromBlockM=round(kg.metres(previous, footprint["centroid"]), 2),
                         fromK15M=round(kg.metres(stations["K15"], footprint["centroid"]), 2),
                         areaErrorPct=round((footprint["areaM2"] / official - 1) * 100, 3))
    return {
        "coordinates": "WGS84 [longitude, latitude], local planar areas in square metres",
        "takeda": {"station": "K15", "blockPoint": previous, "officialAreaM2": official, "landuseWay": 196489055,
                   "landuse": full, "coreEstimate": core, "railBoundaryWays": boundary,
                   "yardTracks": tracks("K")},
        "daigo": {"station": "T04", "underground": True, "depotPolygon": None, "railwayLanduseWays": parcels,
                  "surfaceBuildings": [{"way": w, "name": name, **polygon([p for _, p in ways[w]])}
                                       for w, name in buildings.items()],
                  "stationEntrances": entrances, "surveyBounds": [135.805, 34.948, 135.818, 34.965],
                  "note": "No underground depot outline identified. Surface buildings and passenger entrances "
                          "are landmarks only. Yard ways are individual segments, including alternative leads.",
                  "yardTracks": tracks("T")},
    }


def cached_offsets(snap, shape, tiles, rails, lat0, lon0):
    """As in evaluate_line_against_railcl, but skip samples in unavailable tiles."""
    samples = snap.oq._sample_polyline_latlon([[x, y] for y, x in shape], 5.0)
    offsets = []
    for lat, lon in samples:
        if snap.oq.latlon_to_tile(lat, lon, 16) in tiles:
            xy = snap.oq.latlon_to_local(lat, lon, lat0, lon0)
            offsets.append(min(snap.project_point_to_polyline(xy, rail)[0] for rail in rails))
    offsets.sort()
    return {"samples": len(offsets), "totalSamples": len(samples),
            "p95_m": round(snap._percentile(offsets, 0.95), 3) if offsets else None,
            "max_m": round(offsets[-1], 3) if offsets else None}


def calibrate(snap, profile, reader, line, section):
    """Try one line in isolation. A partial cache never replaces the OSM line."""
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
        return cached_offsets(snap, points, available, rails, lat0, lon0)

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

    profile = replace(gsi.profiles(snap)["osakametro"], name="kansai-" + SYSTEM, system_id=SYSTEM,
                      staged_subdir=SYSTEM, extra_rtcode_zones=())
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
            "method": "Individual z16 trials. cachedBefore and cachedAfter sample every 5 m in tiles with subway "
                      "RailCL only. after is the trial including gaps. Retain OSM on missing tiles or failed gates."}


def main(n02_file, extract, cache):
    import build_kansai_lines as build

    spec = specification()
    parts = build.read([extract], spec)
    n02 = build.n02_middles(n02_file)
    region = kc.load("kansai_region.json")
    built, notes, stops = [], [], {}
    for line, section in kc.sections(spec):
        stops.update(station_nodes(section, parts, n02))
        built.append(build.build_section(line, section, parts, n02, [], region, notes))
    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0", "extract": "kansai.pbf",
           "newestTrackEdit": parts.newest, "method": "tools/kansai-map/build_kansai_wave3d.py"}
    note = (build.MLIT + ". Tracks and structures © OpenStreetMap contributors, ODbL 1.0. "
            "Names and codes from Kyoto City Transportation Bureau. Headways and running times estimated.")
    out = build.write_system(SYSTEM, built, osm, staged=STAGED, note=note)
    gsi_report = align(spec, cache)
    structures = kc.load("rail_structures.json", out)["structures"]
    features = kc.load("track_stations.geojson", out)
    kana = {code: reading for _, section in kc.sections(spec) for code, reading in section["kana"].items()}
    stations = {}
    for feature in features["features"]:
        props = feature["properties"]
        code = props["code"]
        stations[code] = feature["geometry"]["coordinates"]
        kinds = {s["kind"] for s in structures if s["line"] == props["lineId"]
                 and kg.project(s["points"], stations[code])["offset"] < 1}
        if kinds != (set() if code == "K15" else {"tunnel"}):
            raise ValueError(f"Check structure at {code}")
        props.update(stationKey=props["name"], canonicalKey=SYSTEM + "|" + props["name"],
                     kana=kana[code], structure="tunnel" if kinds else "ground")
    gsi.write(out, "track_stations.geojson", features)
    problems = kc.check_staged(spec, region, STAGED)
    if problems:
        raise ValueError("\n".join(problems))
    measured = kc.measured(spec, STAGED)
    for m, original in zip(measured, built):
        km = m["againstReal"][0]["realKm"]
        if not m["groundKm"]:
            m["groundKm"] = 0.0
        m.update(osmKm=original["km"], errorPct=round((m["km"] / km - 1) * 100, 4))
        print(m["id"], m["stations"], m["km"], m["errorPct"])
    sources = {
        "task": "KANSAI-WAVE3D-KYOTO-SUBWAY-PIPELINE", "decision": 1438,
        "inputs": {
            "N02-25_Station.geojson": {"sha256": build.fk.sha256(n02_file), "licence": build.MLIT,
                "from": "https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip"},
            "kansai.pbf": {"sha256": build.fk.sha256(extract), "licence": "© OpenStreetMap contributors, ODbL 1.0",
                           "from": "https://osmtoday.com/asia/japan/kansai.pbf"}},
        "official": {
            "guide": {lang: GUIDE.format(lang) for lang in ("ja", "tc", "en")},
            "lengthAndSpeed": "https://www.city.kyoto.lg.jp/kotsu/page/0000094752.html",
            "takedaArea": "https://www.city.kyoto.lg.jp/kotsu/cmsfiles/contents/0000250/250961/shisetsubetsuchart_subway230331.pdf#page=8",
            "depots": "https://www.city.kyoto.lg.jp/kotsu/cmsfiles/contents/0000330/330095/R06_aramasi2.pdf#page=10"},
        "newestTrackEdit": parts.newest, "notes": notes, "stops": stops,
        "lines": measured, "gsi": gsi_report, "depots": depot_survey(extract, stations),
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
