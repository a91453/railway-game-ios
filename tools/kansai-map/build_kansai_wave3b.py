#!/usr/bin/env python3
"""Stage Wave 3B from local extracts and cached GSI tiles (decision 1435).

python3 -I tools/kansai-map/build_kansai_wave3b.py N02-25_Station.geojson kansai.pbf --cache optbv-cache
"""
import argparse
from contextlib import closing
from dataclasses import replace
import hashlib
import json
from pathlib import Path
import shutil
import statistics
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import build_kansai_lines as build  # noqa: E402
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402
import snap_kansai_to_gsi as gsi  # noqa: E402
import optbv_query as oq  # noqa: E402
import snap_fukuoka_to_gsi as snap  # noqa: E402

METHOD = "tools/kansai-map/build_kansai_wave3b.py"
NOTE = (build.MLIT + ". Track, stops and structures: © OpenStreetMap contributors, ODbL 1.0. "
        "Names and station keys: kansai_wave3_spec.json. Estimated service only. "
        "Partial RailCL coverage, OSM in gaps. See kansai_wave3b_sources.json.")
# Maximum missing tiles and unmatched probes on the reviewed offline snapshot.
LIMITS = {"C": (55, 816), "H": (150, 1687), "HZ": (17, 127), "G": (184, 2129)}


def route_stops(section, parts):
    """Use train stops in travel order. The first G train starts beyond Osaka,
    the second skips Tsukamoto. Join only at their common platform node."""
    def stops(relation):
        return [ref for kind, ref, role in parts.relations[relation]["members"]
                if kind == "n" and role == "stop"]

    osm = section["osm"]
    first, *rest = osm["relations"]
    nodes = stops(first)
    if rest:
        second, = rest
        tail = stops(second)
        joint = kc.station_names(section).index(osm["join"])
        # The second train omits just Tsukamoto before the join.
        start = nodes.index(tail[joint - 1]) - joint
        if start < 0:
            raise ValueError("No complete Osaka approach")
        nodes = nodes[start:start + joint] + tail[joint - 1:]
    if len(nodes) != len(section["stations"]):
        raise ValueError(f"{section['lineID']}: wrong number of stop nodes")
    return dict(zip(kc.station_names(section), nodes))


def raw_track(section, parts):
    """Audit the unsimplified path, including each side of the G splice."""
    graph = build.Graph(build.section_ways(section, parts))
    osm = section["osm"]
    stops = list(osm["stopNodes"].values())
    relations = osm["relations"]
    joint = kc.station_names(section).index(osm["join"]) if "join" in osm else len(stops)
    members = [{ref for kind, ref, role in parts.relations[r]["members"] if kind == "w"}
               for r in relations]
    path = [stops[0]]
    for i, (a, b) in enumerate(zip(stops, stops[1:])):
        leg = build.fk.cheapest(graph.graph, a, b)
        allowed = members[0 if i < joint else 1]
        if not leg or any(graph.way_of[x, y] not in allowed for x, y in zip(leg, leg[1:])):
            raise ValueError(f"{section['lineID']}: wrong track between {a} and {b}")
        path.extend(leg[1:])
    if len(set(path)) != len(path):
        raise ValueError(f"{section['lineID']}: track doubles back")
    return [graph.at[node] for node in path]


def extension(section, raw, n02, parts):
    """Compare the train's stops with N02 midpoints projected on the same track."""
    platforms = n02[section["operator"], section["n02Lines"][0]]
    nodes = section["osm"]["stopNodes"]
    points, projected = [], []
    for name in kc.station_names(section)[:2]:
        midpoint, = platforms[name]
        stop = parts.nodes[nodes[name]]
        projection = kg.project(raw, midpoint)
        projected.append(projection["along"])
        points.append({"name": name, "node": nodes[name], "n02ToStopM": round(kg.metres(midpoint, stop), 2),
                       "n02ToTrackM": round(projection["offset"], 2), "projectedM": round(projection["along"], 2)})
    end = raw.index(parts.nodes[points[1]["node"]])
    return {"platforms": points, "n02ProjectedKm": round((projected[1] - projected[0]) / 1000, 6),
            "osmStopKm": round(kg.length(raw[:end + 1]) / 1000, 6), "officialKm": 3.2}


def extract(lines, n02_path, pbf, stage):
    spec = kc.load("kansai_wave3_spec.json")
    contract = {l["id"]: l for l in spec["lines"] if l["wave"] == "3B"}
    if [l["key"] for l in lines["lines"]] != list(contract):
        raise ValueError("Unexpected Wave 3B lines")
    n02 = build.n02_middles(n02_path)
    parts = build.read([pbf], lines)
    region = kc.load("kansai_region.json")
    systems, notes, stops, raw_km = {}, [], {}, {}
    for line, section in kc.sections(lines):
        key = line["key"]
        expected = contract[key]
        if (key != f"{section['system']}:{section['lineID']}" or section["zh"] != expected["zh"]
                or [[code, zh, ja, en] for code, _, ja, zh, en in section["stations"]] !=
                [[s["code"], s["stationKey"], s["ja"], s["en"]] for s in expected["stations"]]):
            raise ValueError(f"{key}: station list differs from the contract")
        nodes = route_stops(section, parts)
        section["osm"]["stopNodes"] = nodes
        stops[key] = dict(zip((row[0] for row in section["stations"]), nodes.values()))
        one = build.build_section(line, section, parts, n02, [], region, notes)
        raw = raw_track(section, parts)
        raw_km[key] = round(kg.length(raw) / 1000, 6)
        if key == "osakametro:C":
            yumeshima = extension(section, raw, n02, parts)
        systems.setdefault(section["system"], []).append(one)
    for a, b in [(("jrwest:H", "JR-H41"), ("jrwest:HZ", "JR-H41Z")),
                 (("jrwest:HZ", "JR-H49"), ("jrwest:G", "JR-G49"))]:
        if stops[a[0]][a[1]] != stops[b[0]][b[1]]:
            raise ValueError(f"Disconnected through platforms: {a}, {b}")
    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0", "extract": "kansai.pbf",
           "newestTrackEdit": parts.newest, "method": METHOD}
    rows = {(l["id"], s["code"]): s for l in contract.values() for s in l["stations"]}
    for system, built in systems.items():
        path = build.write_system(system, built, osm, staged=stage, note=NOTE)
        points = kc.load("track_stations.geojson", path)
        for feature in points["features"]:
            props = feature["properties"]
            key = f"{system}:{props['lineId']}"
            station = rows[key, props["code"]]
            props.update(stationKey=station["stationKey"], canonicalKey=station["canonicalKey"])
            level = spec["trackLevels"].get(f"{key}|{station['stationKey']}")
            if level:
                props["trackLevel"] = level
        gsi.write(path, "track_stations.geojson", points)
    return {
        "newestTrackEdit": parts.newest, "notes": notes, "stopNodes": stops,
        "rawOsmKm": raw_km, "yumeshima": yumeshima,
        "inputs": {
            "N02-25_Station.geojson": {"sha256": build.fk.sha256(n02_path), "licence": build.MLIT,
                                       "from": "https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip"},
            "kansai.pbf": {"sha256": build.fk.sha256(pbf), "licence": "ODbL 1.0, © OpenStreetMap contributors",
                           "from": "https://osmtoday.com/asia/japan/kansai.pbf"},
        },
    }


def cached_offsets(shape, tiles, reader, profile):
    """Include every 5 m sample inside a cached tile, even at a tile edge."""
    lat0, lon0 = shape[0]
    rails = snap.load_clipped_railcl_polylines(sorted(tiles), reader, profile, lat0, lon0)
    offsets = []
    samples = oq._sample_polyline_latlon([[lon, lat] for lat, lon in shape], 5)
    for lat, lon in samples:
        if oq.latlon_to_tile(lat, lon, 16) in tiles:
            xy = oq.latlon_to_local(lat, lon, lat0, lon0)
            offsets.append(min(snap.project_point_to_polyline(xy, rail)[0] for rail in rails))
    if not offsets:
        raise ValueError(f"{profile.name}: no cached samples")
    offsets.sort()
    return {"samples": len(offsets), "uncachedSamples": len(samples) - len(offsets),
            "overLimit": sum(d >= gsi.CLEAN_MAX_M for d in offsets),
            "median_m": round(statistics.median(offsets), 3),
            "p95_m": round(snap._percentile(offsets, 0.95), 3), "max_m": round(offsets[-1], 3)}


def calibrate(lines, stage, reader):
    profiles = gsi.profiles(snap)
    results = []
    for system, sections in kc.staged_systems(lines).items():
        path = stage / system
        name = f"{system}.json"
        for i, section in enumerate(sections):
            lid = section["lineID"]
            # Restrict each graph to this line's tiles and operator class.
            # Keep the G approach on the A corridor, clear of the Osaka Loop.
            base = profiles[system]
            profile = replace(base, max_offset_m={"C": 20, "H": 18, "HZ": 25, "G": 40}[lid],
                              probe_step_m=45 if lid == "HZ" else base.probe_step_m,
                              max_angle_deg=25, max_node_turn_deg=35, extra_rtcode_zones=(),
                              recover_missing_bridges=False)
            old = kc.load(name, path)["lines"][i]
            tiles = snap.collect_tiles_for_lines([old["shape"]], profile.tile_buffer_m, 16)
            cached = {}
            for tile in tiles:
                data = reader.get_tile(16, *tile)
                if data:
                    cached[tile] = hashlib.sha256(data).hexdigest()
            missing = len(tiles) - len(cached)
            max_missing, max_fallback = LIMITS[lid]
            if missing > max_missing:
                raise ValueError(f"{lid}: missing {missing} of {len(tiles)} tiles")
            report = snap.calibrate_system(profile, staged_root=stage, mappack_dir=path, reader=reader,
                                           line_ids={lid})
            item, = gsi.summary(report)
            doc = kc.load(name, path)
            line = doc["lines"][i]
            item["offlineTiles"] = {"requested": len(tiles), "cached": len(cached), "missing": missing,
                                    "sha256": {f"16/{x}/{y}": digest for (x, y), digest in cached.items()}}
            item["cachedAfter"] = cached_offsets(line["shape"], cached, reader, profile)
            limits = {"maxFallback": max_fallback, "maxTurnDeg": 18 if lid == "H" else gsi.CLEAN_TURN_DEG,
                      "maxMissingTiles": max_missing, "maxM": gsi.CLEAN_MAX_M}
            gate = dict(item, id=lid, after={**item["after"], **item["cachedAfter"]})
            reasons = gsi.line_refusals(gate, set(), {item["lineKey"]: limits})
            if reasons or not item["match"]["matched_probes"]:
                raise ValueError(f"{lid}: {reasons}, {item['match']}")
            item.update(applied=True, limits=limits, maxOffsetM=profile.max_offset_m, probeStepM=profile.probe_step_m)
            item["allowance"] = (f"{missing} missing z16 tiles. Keep OSM at {item['match']['fallback_probes']} "
                                 "fallback probes. Apply the 2 m gate only inside cached tiles.")
            if lid == "H":
                # Only this seam, not a blanket relaxation along the 45 km line.
                shape = [p[::-1] for p in line["shape"]]
                for a, b, c in zip(shape, shape[1:], shape[2:]):
                    turn = kg.turn(kg.bearing(a, b), kg.bearing(b, c))
                    if turn >= gsi.CLEAN_TURN_DEG and kg.metres(b, (135.542665, 34.696693)) > 5:
                        raise ValueError(f"H: unexpected turn at {b}")
                item["allowance"] += (" Allow 18 degrees within 5 m of 34.696693, 135.542665 "
                                      "at the OSM to RailCL transition east of Kyobashi.")
            if lid == "HZ":
                item["allowance"] += " Use 45 m spacing to ease the transition at the underground tile edge."
            results.append(item)
            ds = [s["d"] for s in line["stations"]]
            line["segs"] = [{"run": kc.run_seconds(b - a, section["run"])} for a, b in zip(ds, ds[1:])]
            gsi.write(path, name, doc)
    return {"credit": snap.GSI_CREDIT, "source": oq.GSI_OPTBV_URL, "method": METHOD,
            "measurement": "before/after include distances across missing tiles. cachedAfter uses 5 m samples "
                           "in cached tiles. JR and subway only in their own graphs, 25 degree heading and "
                           "35 degree junction limits. No gap jumps or inferred bridges.",
            "lines": results}


def main(n02, pbf, cache):
    lines = kc.load("kansai_wave3b_lines.json")
    with tempfile.TemporaryDirectory() as folder:
        stage = Path(folder)
        sources = {"decision": 1435, "task": "KANSAI-WAVE3B-DATA-PIPELINE", "staged": "tools/kansai-map/staged/wave3b",
                   **extract(lines, n02, pbf, stage)}
        with closing(snap.OfflineTileCacheReader(cache)) as reader:
            sources["gsi"] = calibrate(lines, stage, reader)
        problems = kc.check_staged(lines, kc.load("kansai_region.json"), stage)
        if problems:
            raise ValueError("\n".join(problems))
        sources.update(lines=kc.measured(lines, stage), files=kc.staged_files(stage))
        for relative in sources["files"]:
            out = HERE / "staged" / "wave3b" / relative
            out.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(stage / relative, out)
        (HERE / "kansai_wave3b_sources.json").write_text(
            json.dumps(sources, ensure_ascii=False, allow_nan=False, indent=2) + "\n", encoding="utf-8")
        for line in sources["lines"]:
            print(line["system"], line["id"], line["stations"], line["againstReal"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("n02")
    parser.add_argument("pbf")
    parser.add_argument("--cache", type=Path, required=True)
    args = parser.parse_args()
    main(args.n02, args.pbf, args.cache)
