#!/usr/bin/env python3
"""Build the independent Wave 3A stage (decision 1431).

python3 -I tools/kansai-map/build_kansai_wave3a.py N02-25_Station.geojson kansai.pbf --cache optbv-cache

Only the builder needs pyosmium. GSI reads are offline. Build and validate in
a temporary directory before publishing any of the fifteen staged files.
"""
import argparse
from contextlib import closing
from dataclasses import replace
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
import snap_kansai_to_gsi as gsi  # noqa: E402
import optbv_query as oq  # noqa: E402
import snap_fukuoka_to_gsi as snap  # noqa: E402

METHOD = "tools/kansai-map/build_kansai_wave3a.py"
NOTE = (build.MLIT + ". Tracks and structures: © OpenStreetMap contributors, ODbL 1.0. "
        "Station keys and names: kansai_wave3_spec.json. Estimated service. "
        "Partial RailCL coverage: retain OSM in gaps. See kansai_wave3a_sources.json.")
# Maximum missing tiles, fallback probes and turn angle for this snapshot.
LIMITS = {
    "NB": (22, 366, 15),
    "HKKB": (60, 691, 17),
    "HKTB": (66, 768, 15),
    "T": (51, 803, 30),
}
NOTES = {
    "HKKB": "16.0° on the OSM curve approaching Rokko from Mikage, also 16.0° after matching.",
    "T": ("Hirano curve: 29.1° on OSM, 29.3° after matching. East of Higashi-Umeda, "
          "tile 57435/26025 shows a continuing JR line but no continuing subway RailCL. "
          "Keep the subway on OSM there, never snap to JR."),
}


def extract(lines, n02_path, pbf, stage):
    spec = {l["id"]: l for l in kc.load("kansai_wave3_spec.json")["lines"] if l["wave"] == "3A"}
    if [l["key"] for l in lines["lines"]] != list(spec):
        raise ValueError("Wave 3A line list differs from the contract")
    n02 = build.n02_middles(n02_path)
    parts = build.read([pbf], lines)
    notes, systems = [], {}
    region = kc.load("kansai_region.json")
    for line, section in kc.sections(lines):
        key = line["key"]
        ref = spec[key]
        rows = section["stations"]
        if (key != f"{section['system']}:{section['lineID']}" or section["zh"] != ref["zh"]
                or [[code, zh, ja, en] for code, _, ja, zh, en in rows] !=
                [[s["code"], s["stationKey"], s["ja"], s["en"]] for s in ref["stations"]]):
            raise ValueError(f"{key}: station list differs from the contract")
        # A relation's stop member can be at the opposite platform. Lock
        # the contract's exact node on these ways, then have build_section
        # check each one against its N02 platform and walk the connected track.
        nodes = {(x, y): node for way in build.section_ways(section, parts).values()
                 for node, x, y in way["nodes"]}
        section["osm"]["stopNodes"] = {
            row[1]: nodes[s["lon"], s["lat"]] for row, s in zip(rows, ref["stations"])
        }
        one = build.build_section(line, section, parts, n02, [], region, notes)
        systems.setdefault(section["system"], []).append(one)
    osm = {"credit": "© OpenStreetMap contributors", "license": "ODbL-1.0", "extract": "kansai.pbf",
           "newestTrackEdit": parts.newest, "method": METHOD}
    for system, sections in systems.items():
        build.write_system(system, sections, osm, staged=stage, note=NOTE)
    return {
        "newestTrackEdit": parts.newest, "notes": notes,
        "inputs": {
            "N02-25_Station.geojson": {
                "sha256": build.fk.sha256(n02_path), "licence": build.MLIT,
                "from": "https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip"},
            "kansai.pbf": {
                "sha256": build.fk.sha256(pbf), "licence": "ODbL 1.0, © OpenStreetMap contributors",
                "from": "https://osmtoday.com/asia/japan/kansai.pbf"},
        },
    }


def cached_offsets(shape, tiles, reader, profile, lid):
    """Measure at 5 m intervals only inside cached z16 tiles. The full
    matcher report also measures to distant rails across uncached tiles."""
    lat0, lon0 = shape[0]
    rails = snap.load_clipped_railcl_polylines(sorted(tiles), reader, profile, lat0, lon0)
    offsets, over_limit = [], 0
    for lat, lon in oq._sample_polyline_latlon([[x, y] for y, x in shape], 5):
        tile = oq.latlon_to_tile(lat, lon, 16)
        if tile not in tiles:
            continue
        xy = oq.latlon_to_local(lat, lon, lat0, lon0)
        distance = min(snap.project_point_to_polyline(xy, rail)[0] for rail in rails)
        if distance >= gsi.CLEAN_MAX_M:
            if not (lid == "T" and tile == (57435, 26025) and 34.6979 < lat < 34.6983
                    and lon > 135.501 and distance < 392):
                raise ValueError(f"{lid}: {distance:.2f} m from cached RailCL at {lat}, {lon}")
            over_limit += 1
        offsets.append(distance)
    if not offsets or over_limit > 79:
        raise ValueError(f"{lid}: check RailCL coverage")
    offsets.sort()
    return {"samples": len(offsets), "overLimit": over_limit, "median_m": round(statistics.median(offsets), 3),
            "p95_m": round(snap._percentile(offsets, 0.95), 3), "max_m": round(offsets[-1], 3)}


def calibrate(lines, stage, reader):
    profiles = gsi.profiles(snap)
    profiles["kitaosaka"] = replace(profiles["osakametro"], name="kansai-kitaosaka",
                                    staged_subdir="kitaosaka", system_id="kitaosaka",
                                    rtcodes=("JR以外", "地下鉄"))
    results = []
    for system, sections in kc.staged_systems(lines).items():
        path = stage / system
        profile = profiles[system]
        name = f"{system}.json"
        original = kc.load(name, path)["lines"]
        report = snap.calibrate_system(profile, staged_root=stage, mappack_dir=path, reader=reader)
        doc = kc.load(name, path)
        for section, old, line, item in zip(sections, original, doc["lines"], gsi.summary(report)):
            lid = line["id"]
            requested = snap.collect_tiles_for_lines([old["shape"]], profile.tile_buffer_m, 16)
            cached = {tile for tile in requested if reader.get_tile(16, *tile)}
            missing = len(requested) - len(cached)
            max_missing, max_fallback, turn = LIMITS[lid]
            match = item["match"]
            if missing > max_missing or not match["matched_probes"]:
                raise ValueError(f"{lid}: check tile coverage and geometry: {missing} missing, {item}")
            item["offlineTiles"] = {"requested": len(requested), "missing": missing}
            item["cachedAfter"] = cached_offsets(line["shape"], cached, reader, profile, lid)
            # Keep the existing no-jump gate. A distance across missing
            # tiles is not a residual on the track we actually matched.
            gate = dict(item, id=lid, after={**item["after"], **item["cachedAfter"]})
            limits = {"maxFallback": max_fallback, "maxTurnDeg": turn,
                      "maxM": 392 if lid == "T" else gsi.CLEAN_MAX_M}
            reasons = gsi.line_refusals(gate, set(), {item["lineKey"]: limits})
            if reasons:
                raise ValueError("\n".join(reasons))
            item["applied"] = True
            item["limits"] = dict(limits, maxMissingTiles=max_missing)
            item["allowance"] = (f"{missing} uncached tiles. Retain OSM at {match['fallback_probes']} "
                                 f"fallback probes. " + NOTES.get(lid, "")).strip()
            results.append(item)
            ds = [s["d"] for s in line["stations"]]
            line["segs"] = [{"run": kc.run_seconds(b - a, section["run"])} for a, b in zip(ds, ds[1:])]
        gsi.write(path, name, doc)
    return {"credit": snap.GSI_CREDIT, "source": oq.GSI_OPTBV_URL, "method": METHOD,
            "measurement": "before/after include uncached areas. cachedAfter samples cached tiles every 5 m. "
                           "overLimit counts distances >= 2 m, including the T subway gap.",
            "lines": results}


def main(n02, pbf, cache):
    lines = kc.load("kansai_wave3a_lines.json")
    with tempfile.TemporaryDirectory() as folder:
        stage = Path(folder)
        sources = {"decision": 1431, "task": "KANSAI-WAVE3A-DATA-PIPELINE",
                   "staged": "tools/kansai-map/staged/wave3a", **extract(lines, n02, pbf, stage)}
        with closing(snap.OfflineTileCacheReader(cache)) as reader:
            sources["gsi"] = calibrate(lines, stage, reader)
        problems = kc.check_staged(lines, kc.load("kansai_region.json"), stage)
        if problems:
            raise ValueError("\n".join(problems))
        sources.update(lines=kc.measured(lines, stage), files=kc.staged_files(stage))
        destination = HERE / "staged" / "wave3a"
        for relative in sources["files"]:
            out = destination / relative
            out.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(stage / relative, out)
        (HERE / "kansai_wave3a_sources.json").write_text(
            json.dumps(sources, ensure_ascii=False, allow_nan=False, indent=2) + "\n", encoding="utf-8")
        for m in sources["lines"]:
            print(m["system"], m["id"], m["stations"], m["againstReal"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("n02")
    parser.add_argument("pbf")
    parser.add_argument("--cache", type=Path, required=True)
    args = parser.parse_args()
    main(args.n02, args.pbf, args.cache)
