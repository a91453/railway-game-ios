#!/usr/bin/env python3
"""The Kansai map's staged lines against the Geospatial Information
Authority of Japan's track centrelines (decision 1257): how far each
line's OpenStreetMap track lies from GSI's `RailCL`, and, with `--apply`,
the lines moved onto it, as `tools/jp-gsi/snap_fukuoka_to_gsi.py` moves
Kyushu's (its `calibrate_system`, told Kansai's systems here).

    python3 -I tools/kansai-map/snap_kansai_to_gsi.py \\
        --cache /tmp/optbv-cache --report-json /tmp/kansai-snap.json          # measure only
    python3 -I tools/kansai-map/snap_kansai_to_gsi.py --systems osakametro \\
        --cache /tmp/optbv-cache --offline --apply                            # move one system's lines

Measuring is the default and changes nothing in `staged/`; `--record`
writes what was measured into `kansai_sources.json` (`gsi`).

`--apply` moves a system's lines only when the measurement is clean
(`refusals`): every probe of every line found GSI's track, the moved line
would lie within 2 m of it everywhere and turn no more than 15° at any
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
lines, 地下鉄 for Osaka Metro and JR以外 for Hankyu.
"""
import argparse
import json
import os
import sys
from pathlib import Path

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "jp-gsi"))
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402


def profiles(snap):
    """`tools/jp-gsi`'s profile of each of Kansai's systems."""
    make = snap.SystemProfile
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
            rtcodes=("JR",), max_offset_m=35.0, simplify_tol_m=0.5, probe_step_m=30.0, tile_buffer_m=90.0,
            recover_missing_bridges=True, min_recovered_bridge_m=20.0),
        "osakametro": make(
            name="kansai-osakametro", staged_subdir="osakametro", system_id="osakametro", category="subway",
            rtcodes=("地下鉄",), max_offset_m=20.0, simplify_tol_m=0.4, probe_step_m=25.0, tile_buffer_m=40.0),
        "hankyu": make(
            name="kansai-hankyu", staged_subdir="hankyu", system_id="hankyu", category="jr",
            rtcodes=("JR以外",), max_offset_m=35.0, simplify_tol_m=0.5, probe_step_m=30.0, tile_buffer_m=90.0,
            recover_missing_bridges=True, min_recovered_bridge_m=20.0),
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


# What `--apply` asks of a system's measurement before it moves its lines.
CLEAN_MAX_M = 2.0
CLEAN_TURN_DEG = 15.0


def refusals(report, sections):
    """Why a system's lines stay on OpenStreetMap's track: a sentence for
    each thing its measurement shows that moving them would get wrong;
    none when it is clean."""
    out = []
    closed = {section["lineID"] for section in sections if section.get("closed")}
    for line in report["lines"]:
        name, match, after = line["id"], line["match"], line["after"]
        if name in closed:
            out.append(f"{name}: a ring, whose last station the snapping would put on its first")
        missed = match["fallback_probes"] + match["gap_jumps"]
        if missed:
            out.append(f"{name}: GSI's track is missing at {missed} of {match['total_probes']} probes")
        if after["max_m"] > CLEAN_MAX_M:
            out.append(f"{name}: moved, it would still lie {after['max_m']:.1f} m from GSI's track at its worst")
        if after["max_turn_deg"] > CLEAN_TURN_DEG:
            out.append(f"{name}: moved, it would turn {after['max_turn_deg']:.0f}° at one point")
    return out


def settle(system, lines, staged=kc.STAGED):
    """After a system's lines are moved: the parts of its staged files
    the snapping does not know of, brought back into step with them."""
    folder = os.path.join(staged, system)
    doc = kc.load(f"{system}.json", folder)
    wanted = {section["lineID"]: section for section in kc.staged_systems(lines)[system]}
    for line in doc["lines"]:
        ds = [s["d"] for s in line["stations"]]
        line["segs"] = [{"run": kc.run_seconds(b - a, wanted[line["id"]]["run"])} for a, b in zip(ds, ds[1:])]
    write(folder, f"{system}.json", doc)
    approaches = kc.load("portal_approaches.json", staged)
    for approach in approaches["approaches"]:
        if approach["system"] != system:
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
    parser.add_argument("--cache", type=Path, default=Path("/tmp/optbv-cache"))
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

    def calibrate(system, dry_run):
        return snap.calibrate_system(known[system], staged_root=Path(kc.STAGED), mappack_dir=Path(kc.STAGED) / system,
                                     reader=reader, dry_run=dry_run, svg_dir=None)

    try:
        for system in args.systems:
            report = calibrate(system, True)
            why = refusals(report, sections[system])
            moved = args.apply and not why
            if moved:
                calibrate(system, False)
                settle(system, lines)
            reports.append(report)
            for line in summary(report):
                line["applied"] = moved
                own = [reason for reason in why if reason.startswith(line["lineKey"].split("|")[1] + ":")]
                line["left"] = own or why
                measured.append(line)
                print(json.dumps(line, ensure_ascii=False))
            if why and args.apply:
                print(f"{system} stays on OpenStreetMap's track: " + "; ".join(why))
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
