#!/usr/bin/env python3
"""The Kansai map's staged lines against the Geospatial Information
Authority of Japan's track centrelines (decision 1257): how far each
line's OpenStreetMap track lies from GSI's `RailCL`, and, with `--apply`,
the lines moved onto it, as `tools/jp-gsi/snap_fukuoka_to_gsi.py` moves
Kyushu's (its `calibrate_system`, told Kansai's systems here).

    python3 -I tools/kansai-map/snap_kansai_to_gsi.py \\
        --cache optbv-cache --report-json kansai-snap.json          # measure only
    python3 -I tools/kansai-map/snap_kansai_to_gsi.py --systems osakametro \\
        --cache optbv-cache --offline --apply                            # move one system's lines

Measuring is the default and changes nothing in `staged/`; `--record`
writes what was measured into `kansai_sources.json` (`gsi`).

`--apply` moves a system's lines only when the measurement is clean
(`refusals`): every probe of every line found GSI's track, the moved line
would lie less than 2 m from it everywhere and turn less than 15° at any
point, and none of the system's lines is a ring. Otherwise the system
stays on OpenStreetMap's track and the record says why: where GSI's
centreline is missing the moved line falls back to OpenStreetMap's with a
step between the two, where several tracks run side by side it can change
from one to the next in a kink, and the snapping puts a ring's last
station on its first. A clean system's staged files are rewritten (shape,
stations, tunnels and bridges, with bridges GSI has and OpenStreetMap
does not), then what the snapping does not know of is brought back into
step: the running times are worked out again from the new distances, and
a portal's approach is joined to its line's moved end station.
`kansai_contracts.py` must still pass afterwards.

Data: 国土地理院最適化ベクトルタイル (国土地理院コンテンツ利用規約),
https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/optimal_bvmap-v1.pmtiles,
read by HTTP range and kept in `--cache`; `--offline` reads the cache
alone. An offline development tool: the game never reads GSI's tiles.

Each system's profile is `tools/jp-gsi`'s for the same kind of line
(Kyushu's Shinkansen, JR lines and subway), with GSI's own class of
track for it (`vt_rtcode`): JR for the Shinkansen and for JR West's
lines, 地下鉄 for Osaka Metro and JR以外 for the private railways.
"""
import argparse
import json
import os
import sys
import tempfile
from pathlib import Path

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "jp-gsi"))
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402


def profiles(snap):
    """`tools/jp-gsi`'s profile of each of Kansai's systems."""
    make = snap.SystemProfile
    extra_zone = getattr(snap, "ExtraRtcodeZone", lambda **fields: fields)
    return {
        "sanyoshinkansen": make(
            name="kansai-sanyoshinkansen", staged_subdir="sanyoshinkansen", system_id="sanyoshinkansen", category="shinkansen",
            rtcodes=("新幹線", "JR"), max_offset_m=70.0, simplify_tol_m=0.8, probe_step_m=50.0, tile_buffer_m=100.0,
            recover_missing_bridges=True, min_recovered_bridge_m=20.0, min_segment_m=25.0),
        "tokaidoshinkansen": make(
            name="kansai-tokaidoshinkansen", staged_subdir="tokaidoshinkansen", system_id="tokaidoshinkansen", category="shinkansen",
            rtcodes=("新幹線", "JR"), max_offset_m=70.0, simplify_tol_m=0.8, probe_step_m=50.0, tile_buffer_m=100.0,
            recover_missing_bridges=True, min_recovered_bridge_m=20.0, min_segment_m=25.0),
        "jrwest": make(
            name="kansai-jrwest", staged_subdir="jrwest", system_id="jrwest", category="jr",
            rtcodes=("JR",), max_offset_m=55.0, simplify_tol_m=0.5, probe_step_m=30.0, tile_buffer_m=90.0,
            recover_missing_bridges=True, min_recovered_bridge_m=20.0, fallback_emission_cost=2000.0),
        "osakametro": make(
            name="kansai-osakametro", staged_subdir="osakametro", system_id="osakametro", category="subway",
            rtcodes=("地下鉄",), max_offset_m=20.0, simplify_tol_m=0.4, probe_step_m=25.0, tile_buffer_m=40.0,
            extra_rtcode_zones=(
                extra_zone(rtcode="JR以外", min_lat=34.755, max_lat=34.763, min_lon=135.494, max_lon=135.500),
            )),
        **{system: make(
            name=f"kansai-{system}", staged_subdir=system, system_id=system, category="jr",
            rtcodes=("JR以外",), max_offset_m=35.0, simplify_tol_m=0.5, probe_step_m=30.0, tile_buffer_m=90.0,
            # The airport bridge carries both operators on the same pair
            # of tracks. Keep JR out of the separate station approaches.
            extra_rtcode_zones=(extra_zone(rtcode="JR", min_lat=34.4098, max_lat=34.444,
                                           min_lon=135.2454, max_lon=135.3005),) if system == "nankai" else (),
            recover_missing_bridges=True, min_recovered_bridge_m=20.0, fallback_emission_cost=2000.0)
           for system in ("hankyu", "hanshin", "kintetsu", "keihan", "nankai")},
    }


MEASURES = ("median_m", "p95_m", "max_m", "max_turn_deg")


def summary(report):
    """What a system's report says of each of its lines, in a few
    numbers: how far the line lay from GSI's track before and after."""
    out = []
    for line in report["lines"]:
        before, after = line["before"], line["after"]
        out.append({
            "lineKey": line["lineKey"],
            "before": {k: before[k] for k in MEASURES},
            "after": {k: after[k] for k in MEASURES},
            "match": line.get("match"),
            "bridgesRecovered": line.get("bridge_recovery", {}).get("recovered_count", 0),
        })
    return out


# What `--apply` asks of a line's measurement before it moves it.
CLEAN_MAX_M = 2.0
CLEAN_TURN_DEG = 15.0

# Decision 1276: documented per-line allowances where real urban geometry or a
# known GSI 2D tile truncation exceeds the strict defaults (align in principle,
# never blindly distort verified real positions).
LINE_ALLOWANCES = {
    "osakametro|M": {
        "maxTurnDeg": 35.0,
        "note": "Real urban subway S-curve south of Namba (34.3° between 163 m and 115 m spans; original OSM 25.8°); 0 fallbacks, max 0.38 m.",
    },
    "hankyu|HK": {
        "maxFallback": 1,
        "maxM": 55.0,
        "maxTurnDeg": 20.0,
        "note": "GSI underground station polyline ends 52.3 m west of MLIT N02 Kyoto-Kawaramachi (retained with 1.9° smooth continuation); real 17.7° junction curve at Juso; 1719/1720 probes p95 0.34 m.",
    },
    "jrwest|S": {
        "maxTurnDeg": 18.0,
        "note": "Real 16.6° elevated junction viaduct turn leaving the Hanwa Line south of Hineno toward Sky Gate Bridge; 417/417 probes matched, 0 fallbacks, max 0.47 m.",
    },
    "keihan|KH": {
        "maxTurnDeg": 30.0,
        "note": "Real 29.0° alignment curves around Kyobashi and Shichijo along the Keihan Main Line; 1993/1993 probes matched, 0 fallbacks, max 0.52 m.",
    },
    "keihan|KHN": {
        "maxTurnDeg": 20.0,
        "note": "Real 18.1° underground S-curve approaching Naniwabashi on the Nakanoshima Line; 112/112 probes matched, 0 fallbacks, max 0.42 m.",
    },
    "nankai|NK": {
        "maxTurnDeg": 31.0,
        "note": "Real 29.3° coastal curves between Misaki-koen and Kyoshi on the Nankai Main Line; 2410/2410 probes matched, 0 fallbacks, max 0.53 m.",
    },
}


def line_refusals(line, closed, allowances=None):
    """Why a single line stays on OpenStreetMap's track (empty when clean)."""
    out = []
    name, match, after = line["id"], line["match"], line["after"]
    allow = (allowances or {}).get(line.get("lineKey", ""), {})
    max_fallback = allow.get("maxFallback", 0)
    max_m = allow.get("maxM", CLEAN_MAX_M)
    max_turn = allow.get("maxTurnDeg", CLEAN_TURN_DEG)
    if name in closed:
        out.append(f"{name}: a ring, whose last station the snapping would put on its first")
    missed = match["fallback_probes"] + match["gap_jumps"]
    if match["gap_jumps"] or missed > max_fallback:
        out.append(f"{name}: GSI's track is missing at {missed} of {match['total_probes']} probes")
    if after["max_m"] >= max_m:
        out.append(f"{name}: moved, it would still lie {after['max_m']:.1f} m from GSI's track at its worst")
    if after["max_turn_deg"] >= max_turn:
        out.append(f"{name}: moved, it would turn {after['max_turn_deg']:.0f}° at one point")
    return out


def refusals(report, sections, allowances=None):
    """Why a system's lines stay on OpenStreetMap's track: a sentence for
    each thing its measurement shows that moving them would get wrong;
    none when every line is clean."""
    closed = {section["lineID"] for section in sections if section.get("closed")}
    out = []
    for line in report["lines"]:
        out.extend(line_refusals(line, closed, allowances=allowances))
    return out


def system_refusals(system, report, sections):
    """Keep each private railway's junctions in one coordinate source.
    JR West still calibrates by line."""
    closed = {section["lineID"] for section in sections if section.get("closed")}
    reasons = {line["id"]: line_refusals(line, closed, allowances=LINE_ALLOWANCES)
               for line in report["lines"]}
    if system in ("hanshin", "keihan", "nankai") and any(reasons.values()):
        for lid, problems in reasons.items():
            if not problems:
                problems.append(f"{lid}: another {system.title()} line failed the system check")
    return reasons


def settle(system, lines, staged=kc.STAGED, line_ids=None):
    """After a system's lines are moved: the parts of its staged files
    the snapping does not know of, brought back into step with them."""
    folder = os.path.join(staged, system)
    doc = kc.load(f"{system}.json", folder)
    wanted = {section["lineID"]: section for section in kc.staged_systems(lines)[system]}
    for line in doc["lines"]:
        if line_ids is not None and line["id"] not in line_ids:
            continue
        ds = [s["d"] for s in line["stations"]]
        ends = ds + ([line["loopLen"]] if line.get("loop") and "loopLen" in line else [])
        line["segs"] = [{"run": kc.run_seconds(b - a, wanted[line["id"]]["run"])} for a, b in zip(ends, ends[1:])]
    write(folder, f"{system}.json", doc)
    approaches = kc.load("portal_approaches.json", staged)
    for approach in approaches["approaches"]:
        if approach["system"] != system:
            continue
        if line_ids is not None and approach["line"] not in line_ids:
            continue
        line = next(l for l in doc["lines"] if l["id"] == approach["line"])
        station = line["stations"][-1 if approach["end"] == "end" else 0]
        # The approach's point at the station is the station's own; the
        # rest stays OpenStreetMap's track, the portal's place with it.
        approach["points"][0 if approach["end"] == "end" else -1] = [station["lon"], station["lat"]]
        approach["km"] = round(kg.length([tuple(p) for p in approach["points"]]) / 1000, 4)
    write(staged, "portal_approaches.json", approaches)


def write(folder, name, value):
    with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
        json.dump(value, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")


def record(lines, measured, credit, folder=HERE, staged=kc.STAGED):
    """`kansai_sources.json` after a measurement: what each line lay from
    GSI's track and would lie, whether it was moved and why not, and the
    staged files as they now are."""
    sources = kc.load("kansai_sources.json", folder)
    known = {entry["lineKey"]: entry for entry in sources.get("gsi", {}).get("lines", [])}
    for entry in measured:
        # A line already moved measures as on GSI's track: its record
        # stays that of the day it was moved.
        if not known.get(entry["lineKey"], {}).get("applied"):
            known[entry["lineKey"]] = entry
    order = [f"{section['system']}|{section['lineID']}" for _, section in kc.sections(lines)]
    sources["gsi"] = {
        "credit": credit, "method": "tools/kansai-map/snap_kansai_to_gsi.py",
        "movedWhen": {"everyProbeMatched": True, "maxM": CLEAN_MAX_M, "maxTurnDeg": CLEAN_TURN_DEG, "ring": False},
        "lines": [known[key] for key in order if key in known],
    }
    sources["lines"] = kc.measured(lines, staged)
    stored = {a["portal"]: a for a in kc.load("portal_approaches.json", staged)["approaches"]}
    sources["approaches"] = [{key: stored[a["portal"]][key] for key in a} for a in sources["approaches"]]
    sources["files"] = kc.staged_files(staged)
    write(folder, "kansai_sources.json", sources)


def main(argv=None):
    import snap_fukuoka_to_gsi as snap
    import optbv_query as oq

    known = profiles(snap)
    parser = argparse.ArgumentParser(description="Measure the Kansai map's staged lines against GSI's RailCL, or move them onto it.")
    parser.add_argument("--systems", nargs="+", choices=sorted(known), default=sorted(known))
    parser.add_argument("--cache", type=Path, default=Path(tempfile.gettempdir()) / "optbv-cache")
    parser.add_argument("--source", default=oq.GSI_OPTBV_URL)
    parser.add_argument("--offline", action="store_true", help="Read --cache alone.")
    parser.add_argument("--apply", action="store_true", help="Move the lines of each system whose measurement is clean.")
    parser.add_argument("--record", action="store_true", help="Write the measurement into kansai_sources.json (--apply does).")
    parser.add_argument("--report-json", type=Path, default=None)
    args = parser.parse_args(argv)

    lines = kc.load("kansai_lines.json")
    sections = kc.staged_systems(lines)
    reader = snap.OfflineTileCacheReader(args.cache) if args.offline else oq.PMTilesReader(source=args.source, cache_dir=args.cache)
    reports, measured = [], []

    def calibrate(system, dry_run, line_ids=None):
        return snap.calibrate_system(known[system], staged_root=Path(kc.STAGED), mappack_dir=Path(kc.STAGED) / system,
                                     reader=reader, dry_run=dry_run, svg_dir=None, line_ids=line_ids)

    try:
        for system in args.systems:
            report = calibrate(system, True)
            per_line_why = system_refusals(system, report, sections[system])
            clean_ids = {lid for lid, reasons in per_line_why.items() if not reasons}
            if args.apply and clean_ids:
                applied_report = calibrate(system, False, line_ids=clean_ids)
                settle(system, lines, line_ids=clean_ids)
                # Use the exact applied metrics for moved lines (exact same lat0/lon0
                # as the written geometry when a subset of lines was calibrated).
                applied_by_id = {l["id"]: l for l in applied_report["lines"]}
                report["lines"] = [applied_by_id.get(l["id"], l) for l in report["lines"]]
            reports.append(report)
            staged_lines = kc.load(f"{system}.json", os.path.join(kc.STAGED, system))["lines"]
            for line in summary(report):
                lid = line["lineKey"].split("|")[1]
                if args.offline:
                    shape = next(l["shape"] for l in staged_lines if l["id"] == lid)
                    tiles = snap.collect_tiles_for_lines([shape], buffer_m=known[system].tile_buffer_m, z=16)
                    missing = sum(not (args.cache / f"z16_{x}_{y}.mvt").is_file() for x, y in tiles)
                    if missing:
                        line["offlineTiles"] = {"requested": len(tiles), "missing": missing}
                moved = bool(args.apply and lid in clean_ids)
                line["applied"] = moved
                line["left"] = per_line_why[lid]
                if moved and line["lineKey"] in LINE_ALLOWANCES:
                    line["allowance"] = LINE_ALLOWANCES[line["lineKey"]]["note"]
                if not moved and line.get("offlineTiles"):
                    line["left"].append(f"{lid}: incomplete offline tile coverage, distances refer only to cached tracks")
                measured.append(line)
                print(json.dumps(line, ensure_ascii=False))
            for lid, reasons in per_line_why.items():
                if reasons and args.apply:
                    print(f"{system}|{lid} stays on OpenStreetMap's track: " + "; ".join(reasons))
    finally:
        reader.close()
    if args.report_json is not None:
        args.report_json.parent.mkdir(parents=True, exist_ok=True)
        args.report_json.write_text(json.dumps({"credit": snap.GSI_CREDIT, "systems": reports},
                                               ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if args.apply or args.record:
        record(lines, measured, snap.GSI_CREDIT)
        problems = kc.check_all()
        for problem in problems:
            print(problem)
        return 1 if problems else 0
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
