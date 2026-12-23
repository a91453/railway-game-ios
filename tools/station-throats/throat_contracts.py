#!/usr/bin/env python3
"""Checks sites/*.json, data/*.json and approved.json against each other and
the game: offline, standard library only, no .osm.pbf.

    python3 -I tools/station-throats/throat_contracts.py              # the data
    python3 -I tools/station-throats/throat_contracts.py --whole-map  # and every end on sale has its throat
"""
import argparse
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import throat_sites  # noqa: E402
from extract_throats import off_envelope  # noqa: E402

REGIONS = tuple(throat_sites.FOLDERS)
ALLOWED_M = 15.0  # how far a track of the game may lie from a real one
QUIET = {"untagged_junction"}  # said, but nobody has to look
FLAGS = QUIET | {"no_track_at_station", "approach_count_varies", "gap_in_main_track", "double_approach_no_crossover", "crossover_cut_by_radius", "crossover_beyond_next_stop", "main_track_cut_at_junction",
                 "suspect_untagged_crossover", "no_passing_place", "passing_place_without_switch"}
SHAPED = (re.compile(r"approach_\d+_expected_\d+"), re.compile(r"station_\d+_m_off_track"))
ENTRY = re.compile(r'RealLineTerminalThroat\(\s*line:\s*"([^"]+)",\s*stop:\s*"([^"]+)"')


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def data_problems(region, sites, data, approved):
    """What is wrong with one region's extraction. `approved` maps a station's
    id to why its flags are accepted, and by whom."""
    out = []
    if data.get("schema") != 1 or data.get("region") != region:
        out.append(f"{region}: schema or region")
    source = data.get("source", {})
    if not re.fullmatch(r"[0-9a-f]{64}", source.get("sha256", "")) or not re.fullmatch(r"\d{4}-\d\d-\d\d", source.get("osm_date", "")) or os.sep in source.get("file", ""):
        out.append(f"{region}: the source is not a bare file name, a SHA-256 and a date")
    if "OpenStreetMap" not in data.get("attribution", "") or "ODbL" not in data.get("attribution", ""):
        out.append(f"{region}: no ODbL attribution")
    asked, given = [s["id"] for s in sites["sites"]], [r["id"] for r in data.get("stations", [])]
    if given != sorted(set(given)):
        out.append(f"{region}: stations not sorted, or twice")
    out += [f"{i}: asked for and not extracted" for i in sorted(set(asked) - set(given))]
    out += [f"{i}: extracted and not asked for" for i in sorted(set(given) - set(asked))]
    for r in data.get("stations", []):
        i, flags = r["id"], set(r.get("flags", []))
        unknown = sorted(f for f in flags if f not in FLAGS and not any(p.fullmatch(f) for p in SHAPED))
        if unknown:
            out.append(f"{i}: unknown flags {unknown}")
        if r["needs_manual_verify"] != bool(flags - QUIET):
            out.append(f"{i}: needs_manual_verify does not follow from its flags")
        reason = approved.get(i)
        if r["needs_manual_verify"] and not (reason and reason.get("flags") == sorted(flags - QUIET) and reason.get("why") and reason.get("source") and reason.get("by")):
            out.append(f"{i}: to be looked at ({', '.join(sorted(flags - QUIET))})")
        if reason and not r["needs_manual_verify"]:
            out.append(f"{i}: approved, with nothing left to approve")
        if r["status"] == "ok" and "main_runs" in r:
            for key in ("main_runs", "standing_runs"):
                cuts = r[key]
                if cuts[0]["from"] != -r["radius_used_m"] or cuts[-1]["to"] != r["radius_used_m"] or any(a["tracks"] == b["tracks"] or a["to"] >= b["from"] for a, b in zip(cuts, cuts[1:])):
                    out.append(f"{i}: {key} do not cover the radius in order")
            if not r["envelope"]:
                out.append(f"{i}: no envelope")
    return out


def off_real_tracks(result, points):
    """Whether tracks laid through `points` (lon, lat) leave the real ones."""
    far = off_envelope(points, result["envelope"])
    return far > ALLOWED_M, far


def declared(folder):
    out = set()
    for name in sorted(os.listdir(folder)):
        if name.startswith("RealLineTerminalThroats") and name.endswith(".swift"):
            with open(os.path.join(folder, name), encoding="utf-8") as f:
                out.update(ENTRY.findall(f.read()))
    return out


def whole_map_problems(ends, throats, exceptions):
    """Every end on sale is in the table or a named exception, never both."""
    out = [f"{line}@{stop}: neither a throat nor an exception" for line, stop in sorted(ends - throats - set(exceptions))]
    out += [f"{line}@{stop}: a throat and an exception" for line, stop in sorted(throats & set(exceptions))]
    out += [f"{line}@{stop}: an exception for an end not on sale" for line, stop in sorted(set(exceptions) - ends)]
    return out + [f"{line}@{stop}: a throat for an end not on sale" for line, stop in sorted(throats - ends)]


def main(argv=None):
    ask = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ask.add_argument("--repo", default=os.path.join(HERE, "..", ".."))
    ask.add_argument("--whole-map", action="store_true")
    given = ask.parse_args(argv)
    out, ends = [], set()
    approvals = load(os.path.join(HERE, "approved.json"))
    for region in REGIONS:
        made, path = throat_sites.sites(given.repo, region), os.path.join(HERE, "sites", region + ".json")
        if load(path) != made:
            out.append(f"{region}: sites are not what the game's data gives; run throat_sites.py")
        ends.update((s["line"], s["stop"]) for s in made["sites"] if "stop" in s)
        path = os.path.join(HERE, "data", region + ".json")
        if os.path.exists(path):
            out += data_problems(region, made, load(path), approvals["stations"])
        else:
            print(f"{region}: not extracted yet")
    if given.whole_map:
        ends.update(tuple(x) for x in approvals.get("ends_without_site", []))
        out += whole_map_problems(ends, declared(os.path.join(given.repo, "Sources", "GamePresentation")), {tuple(e["end"]): e["why"] for e in approvals["ends"]})
    print(*out, sep="\n")
    print(f"{len(out)} problems")
    return 1 if out else 0


if __name__ == "__main__":
    raise SystemExit(main())
