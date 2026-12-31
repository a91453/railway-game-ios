#!/usr/bin/env python3
"""Hong Kong MTR 122-stop platform layout & variant-character audit tool (decision 2486, PR-0).

Read-only deterministic audit of the Hong Kong MTR map pack and Swift/Kotlin
real-line laying rules:

1. Extracts all 12 lines and 122 station-stops (97 unique station names) from
   `RailwayGameApp/Resources/MapPacks/hongkong/hkmtr.json`, preserving exact
   Unicode codepoints and guarding variant characters (`茘` U+8318 vs `荔`
   U+8354; `炮台山` U+70AE vs `砲台山` U+7832).
2. Parses `islandStations(system: "hkmtr", ...)` from both
   `Sources/GamePresentation/RealLineAcquisition.swift` and
   `Android/app/src/main/kotlin/io/github/a91453/railwaygame/RealLineAcquisitionEngine.kt`,
   enforcing 1:1 verbatim parity and verifying every listed station exists in
   `hkmtr.json`. Also checks Swift/Kotlin parity on `overseasLanes` (`sharesIslands`).
3. Aligns `RailwayGameApp/Resources/RealRailways/real_platforms.json` Hong Kong
   entries and computes geometric side relative to each line's track polyline,
   plus current game layout (`island`, `shared_island_lane`, `side`) and on-sale
   status from `metro_runs.json`.
4. Matches the offline OpenStreetMap whole extract
   `tools/station-alignment/data/hong_kong.json` (2026-11-27, ODbL 1.0) within
   250 m of each stop, and supports an optional `--fetch-osm` Overpass API mode
   for manual inspection (never called during `--check` or unit tests).
5. Writes and drift-checks `tools/station-alignment/hk_mtr_platform_audit_report.json`.

Usage:
    python3 -I tools/station-alignment/hk_mtr_platform_audit.py --check
    python3 -I tools/station-alignment/hk_mtr_platform_audit.py --write
    python3 -I tools/station-alignment/hk_mtr_platform_audit.py --fetch-osm --scope on-sale --write

Standard library only. Never modifies game runtime sources or fixtures.
"""

from __future__ import annotations

import argparse
import datetime
import json
import math
import pathlib
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

ROOT = pathlib.Path(__file__).resolve().parents[2]
HERE = pathlib.Path(__file__).resolve().parent

HKMTR_REL = pathlib.Path("RailwayGameApp/Resources/MapPacks/hongkong/hkmtr.json")
METRO_RUNS_REL = pathlib.Path("RailwayGameApp/Resources/MapPacks/hongkong/metro_runs.json")
STATION_NAMES_REL = pathlib.Path("RailwayGameApp/Resources/MapPacks/hongkong/station_names.json")
TRACK_LINES_REL = pathlib.Path("RailwayGameApp/Resources/MapPacks/hongkong/track_lines.geojson")
REAL_PLATFORMS_REL = pathlib.Path("RailwayGameApp/Resources/RealRailways/real_platforms.json")
REVIEWED_PLATFORMS_REL = pathlib.Path("tools/station-alignment/reviewed_platforms.json")
OSM_EXTRACT_REL = pathlib.Path("tools/station-alignment/data/hong_kong.json")
REPORT_REL = pathlib.Path("tools/station-alignment/hk_mtr_platform_audit_report.json")
SWIFT_ACQUISITION_REL = pathlib.Path("Sources/GamePresentation/RealLineAcquisition.swift")
SWIFT_OVERSEAS_MAPS_REL = pathlib.Path("Sources/GamePresentation/OverseasMaps.swift")
SWIFT_SCREEN_DOORS_REL = pathlib.Path("Sources/GamePresentation/Map3DScreenDoors.swift")
KOTLIN_ACQUISITION_REL = pathlib.Path(
    "Android/app/src/main/kotlin/io/github/a91453/railwaygame/RealLineAcquisitionEngine.kt"
)
KOTLIN_OVERSEAS_MAPS_REL = pathlib.Path(
    "Android/app/src/main/kotlin/io/github/a91453/railwaygame/OverseasMapsEngine.kt"
)

REPORT_SCHEMA_VERSION = 1
DECISION_NUMBER = 2486
EXPECTED_LINE_COUNT = 12
EXPECTED_STOP_COUNT = 122
EXPECTED_UNIQUE_STATION_COUNT = 97

METRES_PER_DEGREE = 6_378_137.0 * math.pi / 180.0
DEFAULT_OSM_RADIUS_M = 250.0
DEFAULT_CENTER_TOLERANCE_M = 1.5
DEFAULT_OVERPASS_URL = "https://overpass-api.de/api/interpreter"
OSM_EXTRACT_DATE = "2026-11-27"

EVIDENCE_GAME_PACK = "VERIFIED_GAME_PACK"
EVIDENCE_OSM = "VERIFIED_OSM"
EVIDENCE_NEEDS_MTR_MAP = "UNVERIFIED_NEEDS_MTR_MAP"
EVIDENCE_OSM_TIMEOUT = "UNVERIFIED_OSM_TIMEOUT"

VALID_OSM_STATUSES = frozenset({
    EVIDENCE_OSM,
    EVIDENCE_NEEDS_MTR_MAP,
    EVIDENCE_OSM_TIMEOUT,
})

# Forbidden variant -> canonical character used in `hkmtr.json`.
# `hkmtr.json` preserves MTR's `茘` (U+8318) for 茘景 / 茘枝角 and `炮` (U+70AE)
# for 炮台山. Any station table keyed by `荔` (U+8354) or `砲` (U+7832) would
# silently fail to match.
FORBIDDEN_VARIANT_TO_CANONICAL: dict[str, str] = {
    "\u8354": "\u8318",  # 荔 -> 茘
    "\u7832": "\u70ae",  # 砲 -> 炮
}
WATCH_CANONICAL_CHARS: dict[str, str] = {
    "\u8318": "U+8318 茘 (distinct from U+8354 荔)",
    "\u70ae": "U+70AE 炮 (distinct from U+7832 砲)",
}
EXPECTED_VARIANT_STOPS: dict[tuple[str, str], str] = {
    ("TCL", "\u8318\u666f"): "U+8318",
    ("TWL", "\u8318\u679d\u89d2"): "U+8318",
    ("TWL", "\u8318\u666f"): "U+8318",
    ("ISL", "\u70ae\u53f0\u5c71"): "U+70AE",
}


def read_json(path: pathlib.Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def format_codepoints(text: str) -> list[str]:
    """Returns Unicode codepoints of `text`, e.g. ['U+8318', 'U+666F']."""
    return [f"U+{ord(ch):04X}" for ch in text]


def codepoints_str(text: str) -> str:
    return " ".join(format_codepoints(text))


def _extract_balanced_block(text: str, open_index: int, open_ch: str = "{", close_ch: str = "}") -> str:
    """Returns the substring from `open_index` through its matching `close_ch`,
    skipping quoted string literals and `//` or `/* ... */` comments."""
    if open_index < 0 or open_index >= len(text) or text[open_index] != open_ch:
        raise ValueError(f"Expected {open_ch!r} at index {open_index}")
    depth = 0
    i = open_index
    n = len(text)
    in_string = False
    while i < n:
        ch = text[i]
        if in_string:
            if ch == "\\":
                i += 2
                continue
            if ch == '"':
                in_string = False
            i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            nl = text.find("\n", i + 2)
            i = n if nl < 0 else nl + 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            end = text.find("*/", i + 2)
            i = n if end < 0 else end + 2
            continue
        if ch == '"':
            in_string = True
            i += 1
            continue
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return text[open_index : i + 1]
        i += 1
    raise ValueError(f"Unbalanced {open_ch!r}...{close_ch!r} starting at {open_index}")


def _strip_line_comments(text: str) -> str:
    """Removes `//` comments outside string literals."""
    out: list[str] = []
    i = 0
    n = len(text)
    in_string = False
    while i < n:
        ch = text[i]
        if in_string:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == '"':
                in_string = False
            i += 1
            continue
        if ch == '"':
            in_string = True
            out.append(ch)
            i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            nl = text.find("\n", i + 2)
            if nl < 0:
                break
            out.append("\n")
            i = nl + 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _extract_string_literals(text: str) -> list[str]:
    return [m.group(1) for m in re.finditer(r'"((?:[^"\\]|\\.)*)"', text)]


def parse_swift_hkmtr_island_stations(source_text: str) -> dict[str, list[str]]:
    """Parses `static func islandStations(system: String, network: String) -> [String]`
    in `RealLineAcquisition.swift` and returns `{network: [station, ...]}` for `hkmtr`."""
    sig = re.search(
        r"static\s+func\s+islandStations\s*\(\s*system\s*:\s*String\s*,\s*network\s*:\s*String\s*\)\s*->\s*\[String\]\s*\{",
        source_text,
    )
    if not sig:
        raise ValueError("Could not find Swift static func islandStations(system:network:)")
    body = _strip_line_comments(_extract_balanced_block(source_text, sig.end() - 1))
    if not re.search(r'guard\s+system\s*==\s*"hkmtr"', body):
        raise ValueError("Swift islandStations(system:network:) does not guard system == \"hkmtr\"")
    sw = re.search(r"\bswitch\s+network\s*\{", body)
    if not sw:
        raise ValueError("Swift islandStations(system:network:) missing switch network block")
    sw_body = _extract_balanced_block(body, sw.end() - 1)
    result: dict[str, list[str]] = {}
    for match in re.finditer(r'case\s+"([^"]+)"\s*:\s*\[([^\]]*)\]', sw_body):
        network = match.group(1)
        stations = _extract_string_literals(match.group(2))
        if network in result:
            raise ValueError(f"Duplicate Swift islandStations case for network {network!r}")
        result[network] = stations
    if not result:
        raise ValueError("Swift islandStations(system:network:) parsed 0 hkmtr network cases")
    return result


def parse_kotlin_hkmtr_island_stations(source_text: str) -> dict[str, list[str]]:
    """Parses `fun islandStations(islands: Set<String>) = when { ... }` in
    `RealLineAcquisitionEngine.kt` and returns `{network: [station, ...]}` for `hkmtr`."""
    sig = re.search(r"fun\s+islandStations\s*\([^)]*\)\s*=\s*when\s*\{", source_text)
    if not sig:
        raise ValueError("Could not find Kotlin fun islandStations(...) = when { ... }")
    body = _strip_line_comments(_extract_balanced_block(source_text, sig.end() - 1))
    if not re.search(r'system\s*!=\s*"hkmtr"', body):
        raise ValueError("Kotlin islandStations does not guard system != \"hkmtr\"")
    result: dict[str, list[str]] = {}
    for match in re.finditer(r'network\s*==\s*"([^"]+)"\s*->\s*listOf\s*\(([^)]*)\)', body):
        network = match.group(1)
        stations = _extract_string_literals(match.group(2))
        if network in result:
            raise ValueError(f"Duplicate Kotlin islandStations branch for network {network!r}")
        result[network] = stations
    if not result:
        raise ValueError("Kotlin islandStations parsed 0 hkmtr network branches")
    return result


def parse_swift_hkmtr_overseas_lanes(source_text: str) -> dict[str, dict[str, Any]]:
    """Parses `hkmtr:*` entries in `OverseasMaps.swift`'s `overseasLanes`."""
    sig = re.search(r"static\s+let\s+overseasLanes\s*:\s*\[String\s*:\s*RealLineLane\]\s*=\s*\[", source_text)
    if not sig:
        raise ValueError("Could not find Swift overseasLanes dictionary")
    body = _strip_line_comments(_extract_balanced_block(source_text, sig.end() - 1, "[", "]"))
    result: dict[str, dict[str, Any]] = {}
    pattern = re.compile(
        r'"(hkmtr:[^"]+)"\s*:\s*RealLineLane\(\s*beside\s*:\s*"([^"]+)"\s*,\s*offset\s*:\s*(-?\d+(?:\.\d+)?)\s*,\s*sharesIslands\s*:\s*(true|false)\s*\)'
    )
    for m in pattern.finditer(body):
        result[m.group(1)] = {
            "beside": m.group(2),
            "offsetM": float(m.group(3)),
            "sharesIslands": m.group(4) == "true",
        }
    return result


def parse_kotlin_hkmtr_overseas_lanes(source_text: str) -> dict[str, dict[str, Any]]:
    """Parses `hkmtr:*` entries in `OverseasMapsEngine.kt`'s `overseasLanes`."""
    sig = re.search(r"val\s+overseasLanes\s*=\s*mapOf\s*\(", source_text)
    if not sig:
        raise ValueError("Could not find Kotlin overseasLanes mapOf(...)")
    body = _strip_line_comments(_extract_balanced_block(source_text, sig.end() - 1, "(", ")"))
    result: dict[str, dict[str, Any]] = {}
    pattern = re.compile(
        r'"(hkmtr:[^"]+)"\s+to\s+RealLineLane\(\s*beside\s*=\s*"([^"]+)"\s*,\s*offset\s*=\s*(-?\d+(?:\.\d+)?)\s*,\s*sharesIslands\s*=\s*(true|false)\s*\)'
    )
    for m in pattern.finditer(body):
        result[m.group(1)] = {
            "beside": m.group(2),
            "offsetM": float(m.group(3)),
            "sharesIslands": m.group(4) == "true",
        }
    return result


def parse_swift_hkmtr_screen_door_west_rail(source_text: str) -> set[str]:
    """Parses `Map3DScreenDoors.westRail` station set for informational reporting."""
    m = re.search(r"static\s+let\s+westRail\s*:\s*Set<String>\s*=\s*\[([^\]]+)\]", source_text)
    if not m:
        return set()
    return set(_extract_string_literals(m.group(1)))


def screen_door_rule_summary(line_id: str, station_name: str, west_rail: set[str]) -> str:
    """Factual summary of `Map3DScreenDoors.doors(realLine:station:underground:)` for hkmtr."""
    if line_id in ("AEL", "TCL"):
        if station_name == "欣澳":
            return "underground: full (2.5m); surface/elevated: gate (1.55m) [欣澳 exception]"
        return "full (2.5m)"
    if line_id in ("TKL", "TKL_LHP"):
        return "full (2.5m)"
    if line_id == "DRL":
        return "underground: full (2.5m); surface/elevated: gate (1.2m)"
    if line_id == "SIL":
        return "underground: full (2.5m); surface/elevated: gate (1.7m)"
    if line_id == "TML":
        if station_name in west_rail:
            return "full (2.5m) [westRail]"
        return "underground: full (2.5m); surface/elevated: gate (1.7m)"
    if line_id in ("EAL", "EAL_LMC"):
        if station_name == "紅磡":
            return "full (2.5m) [紅磡 exception]"
        return "underground: full (2.5m); surface/elevated: gate (1.8m)"
    return "underground: full (2.5m); surface/elevated: gate (1.55m)"


def compare_swift_kotlin_island_stations(
    swift_map: dict[str, list[str]], kotlin_map: dict[str, list[str]]
) -> list[str]:
    """Hard parity check: Swift and Kotlin `islandStations` for `hkmtr` must match 1:1 verbatim."""
    errors: list[str] = []
    swift_keys = set(swift_map)
    kotlin_keys = set(kotlin_map)
    for missing in sorted(swift_keys - kotlin_keys):
        errors.append(f"islandStations drift: network '{missing}' present in Swift ({swift_map[missing]}) but missing in Kotlin")
    for missing in sorted(kotlin_keys - swift_keys):
        errors.append(f"islandStations drift: network '{missing}' present in Kotlin ({kotlin_map[missing]}) but missing in Swift")
    for net in sorted(swift_keys & kotlin_keys):
        sw_list = swift_map[net]
        kt_list = kotlin_map[net]
        if sw_list != kt_list:
            errors.append(
                f"islandStations drift on '{net}': Swift={sw_list} vs Kotlin={kt_list}"
            )
    return errors


def compare_swift_kotlin_overseas_lanes(
    swift_lanes: dict[str, dict[str, Any]], kotlin_lanes: dict[str, dict[str, Any]]
) -> list[str]:
    """Hard parity check: Swift and Kotlin `overseasLanes` for `hkmtr:*` must match 1:1."""
    errors: list[str] = []
    for key in sorted(set(swift_lanes) | set(kotlin_lanes)):
        if swift_lanes.get(key) != kotlin_lanes.get(key):
            errors.append(
                f"overseasLanes drift on '{key}': Swift={swift_lanes.get(key)} vs Kotlin={kotlin_lanes.get(key)}"
            )
    return errors


def validate_station_names_against_pack(
    station_map: dict[str, list[str]],
    pack_stops_by_line: dict[str, list[str]],
    source_label: str,
) -> list[str]:
    """Validates every `(line_id, station_name)` in `station_map` exists verbatim
    in `pack_stops_by_line` (no silent variant-character normalization)."""
    errors: list[str] = []
    for line_id, names in sorted(station_map.items()):
        if line_id not in pack_stops_by_line:
            errors.append(f"{source_label}: unknown hkmtr line '{line_id}' (not in hkmtr.json)")
            continue
        pack_stops = pack_stops_by_line[line_id]
        pack_set = set(pack_stops)
        seen: set[str] = set()
        for name in names:
            if name in seen:
                errors.append(f"{source_label}: duplicate station '{name}' in line '{line_id}'")
            seen.add(name)
            if name in pack_set:
                continue
            normalized = name
            for bad_ch, canon_ch in FORBIDDEN_VARIANT_TO_CANONICAL.items():
                normalized = normalized.replace(bad_ch, canon_ch)
            if normalized != name and normalized in pack_set:
                errors.append(
                    f"{source_label}: variant character mismatch on {line_id}: "
                    f"'{name}' ({codepoints_str(name)}) != hkmtr.json '{normalized}' ({codepoints_str(normalized)})"
                )
            else:
                errors.append(
                    f"{source_label}: station '{name}' ({codepoints_str(name)}) not found in hkmtr.json line '{line_id}'"
                )
    return errors


def validate_pack_variant_chars(hkmtr_lines: list[dict[str, Any]]) -> list[str]:
    """Guards canonical variant-character preservation in `hkmtr.json`."""
    errors: list[str] = []
    stops_by_line = {line["id"]: [s["name"] for s in line["stations"]] for line in hkmtr_lines}
    for line in hkmtr_lines:
        lid = line["id"]
        for st in line["stations"]:
            name = st["name"]
            for bad_ch, canon_ch in FORBIDDEN_VARIANT_TO_CANONICAL.items():
                if bad_ch in name:
                    errors.append(
                        f"hkmtr.json variant violation on {lid}|{name}: contains forbidden "
                        f"U+{ord(bad_ch):04X} (expected U+{ord(canon_ch):04X})"
                    )
    for (lid, expected_name), expected_cp in sorted(EXPECTED_VARIANT_STOPS.items()):
        stops = stops_by_line.get(lid, [])
        if expected_name not in stops:
            errors.append(
                f"hkmtr.json missing canonical variant stop {lid}|{expected_name} ({expected_cp})"
            )
    return errors


# ---------------------------------------------------------------------------
# Pure-function geometry side classification
# ---------------------------------------------------------------------------

def latlon_to_local_xy(origin_lat: float, origin_lon: float, lat: float, lon: float) -> tuple[float, float]:
    """Projects `(lat, lon)` to local planar metres `(east_m, north_m)` around `origin`."""
    return (
        (lon - origin_lon) * METRES_PER_DEGREE * math.cos(math.radians(origin_lat)),
        (lat - origin_lat) * METRES_PER_DEGREE,
    )


def distance_metres(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    dx, dy = latlon_to_local_xy(lat1, lon1, lat2, lon2)
    return math.hypot(dx, dy)


def project_point_to_polyline(
    polyline_xy: list[tuple[float, float]],
    point_xy: tuple[float, float],
    *,
    past_ends: bool = True,
) -> dict[str, Any]:
    """Projects `point_xy` onto `polyline_xy` (local east/north metres).

    Sign convention (right-handed 2D):
    - Forward unit tangent `F = (dx, dy) / |d|` along the polyline.
    - Left unit normal `L = (-dy, dx) / |d|` (90 deg CCW from `F`).
    - `signedOffsetM = (point - seg_start) · L`:
        positive -> LEFT of forward track
        negative -> RIGHT of forward track

    Zero-length segments are skipped safely. If no non-degenerate segment
    exists, returns `{"degenerate": True, ...}` without raising.
    """
    if len(polyline_xy) < 2:
        return {"degenerate": True, "awayClampedM": None, "awayExtendedM": None, "signedOffsetM": None, "alongM": None}

    non_zero_segments: list[tuple[int, tuple[float, float], tuple[float, float], float, float, float]] = []
    for idx, (a, b) in enumerate(zip(polyline_xy, polyline_xy[1:])):
        dx, dy = b[0] - a[0], b[1] - a[1]
        seg_len = math.hypot(dx, dy)
        if seg_len > 1e-9:
            non_zero_segments.append((idx, a, b, dx, dy, seg_len))

    if not non_zero_segments:
        return {"degenerate": True, "awayClampedM": None, "awayExtendedM": None, "signedOffsetM": None, "alongM": None}

    best_clamped_dist = math.inf
    best_extended_dist = math.inf
    best_signed = 0.0
    best_along = 0.0
    before = 0.0
    last_seg_pos = len(non_zero_segments) - 1

    for seg_pos, (_, a, _, dx, dy, seg_len) in enumerate(non_zero_segments):
        px, py = point_xy[0] - a[0], point_xy[1] - a[1]
        t_raw = (px * dx + py * dy) / seg_len
        t_clamped = max(0.0, min(seg_len, t_raw))
        away_clamped = math.hypot(px - dx / seg_len * t_clamped, py - dy / seg_len * t_clamped)

        t_ext = t_raw
        if seg_pos > 0 or not past_ends:
            t_ext = max(0.0, t_ext)
        if seg_pos < last_seg_pos or not past_ends:
            t_ext = min(seg_len, t_ext)
        away_ext = math.hypot(px - dx / seg_len * t_ext, py - dy / seg_len * t_ext)

        # Left normal = (-dy / seg_len, dx / seg_len)
        signed = (px * (-dy) + py * dx) / seg_len

        if away_clamped < best_clamped_dist:
            best_clamped_dist = away_clamped
        if away_ext < best_extended_dist:
            best_extended_dist = away_ext
            best_signed = signed
            best_along = before + t_ext
        before += seg_len

    return {
        "degenerate": False,
        "awayClampedM": best_clamped_dist,
        "awayExtendedM": best_extended_dist,
        "signedOffsetM": best_signed,
        "alongM": best_along,
    }


def classify_points_side(
    polyline_xy: list[tuple[float, float]],
    points_xy: list[tuple[float, float]],
    *,
    center_tolerance_m: float = DEFAULT_CENTER_TOLERANCE_M,
    past_ends: bool = True,
) -> dict[str, Any]:
    """Classifies a set of 2D platform points relative to a track polyline.

    Returns one of: `"left"`, `"right"`, `"both"`, `"center"`, `"degenerate"`.
    """
    if not points_xy:
        return {
            "side": "degenerate",
            "offsetsM": [],
            "minSignedOffsetM": None,
            "maxSignedOffsetM": None,
            "midpointSignedOffsetM": None,
            "awayFromTrackM": None,
        }

    projections = [project_point_to_polyline(polyline_xy, pt, past_ends=past_ends) for pt in points_xy]
    if any(p["degenerate"] for p in projections):
        return {
            "side": "degenerate",
            "offsetsM": [],
            "minSignedOffsetM": None,
            "maxSignedOffsetM": None,
            "midpointSignedOffsetM": None,
            "awayFromTrackM": None,
        }

    offsets = [float(p["signedOffsetM"]) for p in projections]
    has_left = any(s > center_tolerance_m for s in offsets)
    has_right = any(s < -center_tolerance_m for s in offsets)
    if has_left and has_right:
        side = "both"
    elif has_left:
        side = "left"
    elif has_right:
        side = "right"
    else:
        side = "center"

    mx = sum(pt[0] for pt in points_xy) / len(points_xy)
    my = sum(pt[1] for pt in points_xy) / len(points_xy)
    mid_proj = project_point_to_polyline(polyline_xy, (mx, my), past_ends=past_ends)

    return {
        "side": side,
        "offsetsM": [round(s, 2) for s in offsets],
        "minSignedOffsetM": round(min(offsets), 2),
        "maxSignedOffsetM": round(max(offsets), 2),
        "midpointSignedOffsetM": round(float(mid_proj["signedOffsetM"]), 2),
        "awayFromTrackM": round(float(mid_proj["awayClampedM"]), 2),
    }


def classify_segment_endpoints_side(
    polyline_xy: list[tuple[float, float]],
    end1_xy: tuple[float, float],
    end2_xy: tuple[float, float],
    *,
    center_tolerance_m: float = DEFAULT_CENTER_TOLERANCE_M,
    past_ends: bool = True,
) -> dict[str, Any]:
    """Pure-function classifier for a 2-endpoint platform segment `(end1_xy, end2_xy)`
    relative to `polyline_xy`.

    Defends against both degenerate (zero-length) track vectors and degenerate
    (zero-length) platform vectors (`end1_xy == end2_xy`).
    """
    plat_dx = end2_xy[0] - end1_xy[0]
    plat_dy = end2_xy[1] - end1_xy[1]
    platform_length = math.hypot(plat_dx, plat_dy)
    if platform_length <= 1e-9:
        return {
            "side": "degenerate",
            "reason": "zero_length_platform",
            "lengthM": 0.0,
            "end1OffsetM": None,
            "end2OffsetM": None,
            "midpointOffsetM": None,
            "awayFromTrackM": None,
        }

    cls = classify_points_side(
        polyline_xy,
        [end1_xy, end2_xy],
        center_tolerance_m=center_tolerance_m,
        past_ends=past_ends,
    )
    if cls["side"] == "degenerate":
        return {
            "side": "degenerate",
            "reason": "zero_length_track",
            "lengthM": round(platform_length, 2),
            "end1OffsetM": None,
            "end2OffsetM": None,
            "midpointOffsetM": None,
            "awayFromTrackM": None,
        }

    return {
        "side": cls["side"],
        "reason": None,
        "lengthM": round(platform_length, 2),
        "end1OffsetM": cls["offsetsM"][0],
        "end2OffsetM": cls["offsetsM"][1],
        "midpointOffsetM": cls["midpointSignedOffsetM"],
        "awayFromTrackM": cls["awayFromTrackM"],
    }


def analyze_real_platform_ends(
    track_latlon: list[tuple[float, float]],
    ends: list[float],
    *,
    center_tolerance_m: float = DEFAULT_CENTER_TOLERANCE_M,
) -> dict[str, Any]:
    """Analyzes a `real_platforms.json` `[lat1, lon1, lat2, lon2]` entry against
    the line's track polyline `(lat, lon)`."""
    if len(ends) != 4:
        return {
            "sideRelativeToTrack": "degenerate",
            "degenerateReason": "invalid_ends_length",
            "lengthM": None,
            "end1OffsetM": None,
            "end2OffsetM": None,
            "midpointOffsetM": None,
            "awayFromTrackM": None,
        }
    lat1, lon1, lat2, lon2 = ends
    origin_lat = (lat1 + lat2) / 2.0
    origin_lon = (lon1 + lon2) / 2.0
    poly_xy = [latlon_to_local_xy(origin_lat, origin_lon, p[0], p[1]) for p in track_latlon]
    e1_xy = latlon_to_local_xy(origin_lat, origin_lon, lat1, lon1)
    e2_xy = latlon_to_local_xy(origin_lat, origin_lon, lat2, lon2)
    res = classify_segment_endpoints_side(poly_xy, e1_xy, e2_xy, center_tolerance_m=center_tolerance_m)
    out = {
        "ends": [round(v, 6) for v in ends],
        "lengthM": res["lengthM"],
        "sideRelativeToTrack": res["side"],
        "end1OffsetM": res["end1OffsetM"],
        "end2OffsetM": res["end2OffsetM"],
        "midpointOffsetM": res["midpointOffsetM"],
        "awayFromTrackM": res["awayFromTrackM"],
    }
    if res["reason"] is not None:
        out["degenerateReason"] = res["reason"]
    return out


# ---------------------------------------------------------------------------
# OpenStreetMap platform filtering & matching (offline extract + optional Overpass)
# ---------------------------------------------------------------------------

def is_heavy_rail_osm_platform(tags: dict[str, Any]) -> bool:
    """True when OSM tags represent a heavy-rail/subway platform (not a bus/minibus
    stop, Hong Kong Tramways stop, or MTR Light Rail stop).

    Matches `extract_osm_platforms.py`: a bare `public_transport=platform` without
    `railway=platform` must explicitly carry `subway=yes` or `train=yes`, otherwise
    Hong Kong bus/minibus terminus bays tagged only `public_transport=platform`
    would be falsely matched.
    """
    if tags.get("public_transport") == "no":
        return False
    heavy_mode = tags.get("subway") == "yes" or tags.get("train") == "yes"
    if tags.get("highway") == "bus_stop" or (tags.get("bus") == "yes" and not heavy_mode):
        return False
    if (tags.get("tram") == "yes" or tags.get("light_rail") == "yes") and not heavy_mode:
        return False
    if tags.get("railway") == "platform":
        return True
    if tags.get("public_transport") == "platform":
        return heavy_mode
    return False


def _extract_platform_points(platform: dict[str, Any]) -> list[tuple[float, float]]:
    pts: list[tuple[float, float]] = []
    for ring in platform.get("rings", []):
        for pt in ring:
            pts.append((float(pt[0]), float(pt[1])))
    for pt in platform.get("line", []):
        pts.append((float(pt[0]), float(pt[1])))
    if not pts and "lat" in platform and "lon" in platform:
        pts.append((float(platform["lat"]), float(platform["lon"])))
    return pts


def match_osm_platforms_for_stop(
    station_lat: float,
    station_lon: float,
    track_latlon: list[tuple[float, float]],
    osm_platforms: list[dict[str, Any]],
    *,
    radius_m: float = DEFAULT_OSM_RADIUS_M,
) -> dict[str, Any]:
    """Finds all heavy-rail OSM platforms within `radius_m` of `(station_lat, station_lon)`
    and computes side/level/layer summary deterministically."""
    poly_xy = [latlon_to_local_xy(station_lat, station_lon, p[0], p[1]) for p in track_latlon]
    matched: list[dict[str, Any]] = []
    for plat in osm_platforms:
        tags = plat.get("tags", {})
        if not is_heavy_rail_osm_platform(tags):
            continue
        pts = _extract_platform_points(plat)
        if not pts:
            continue
        min_dist = min(distance_metres(station_lat, station_lon, pt[0], pt[1]) for pt in pts)
        if min_dist > radius_m:
            continue
        pts_xy = [latlon_to_local_xy(station_lat, station_lon, pt[0], pt[1]) for pt in pts]
        side_info = classify_points_side(poly_xy, pts_xy)
        matched.append({
            "id": str(plat["id"]),
            "distanceM": round(min_dist, 1),
            "ref": tags.get("ref"),
            "name": tags.get("name"),
            "layer": tags.get("layer"),
            "level": tags.get("level"),
            "location": tags.get("location"),
            "covered": tags.get("covered"),
            "sideRelativeToTrack": side_info["side"],
            "midpointSignedOffsetM": side_info["midpointSignedOffsetM"],
        })

    matched.sort(key=lambda item: (item["distanceM"], item["id"]))
    layers = sorted({str(m["layer"]) for m in matched if m["layer"] is not None})
    levels = sorted({str(m["level"]) for m in matched if m["level"] is not None})
    refs = sorted({str(m["ref"]) for m in matched if m["ref"] is not None})
    sides = sorted({str(m["sideRelativeToTrack"]) for m in matched if m["sideRelativeToTrack"] is not None})

    return {
        "radiusM": radius_m,
        "platformCount": len(matched),
        "elementIds": [m["id"] for m in matched],
        "refs": refs,
        "layers": layers,
        "levels": levels,
        "sidesObserved": sides,
        "multiLevelDetected": len(layers) > 1 or len(levels) > 1,
        "elements": matched,
    }


def build_overpass_query(
    coordinates: list[tuple[float, float]],
    *,
    radius_m: float = DEFAULT_OSM_RADIUS_M,
    timeout_sec: int = 20,
) -> str:
    """Builds a compact Overpass QL query for heavy-rail/subway platforms covering
    `coordinates` within `radius_m`.

    Uses `around:<radius>` for a single coordinate, and a tight padded bounding
    box for multiple coordinates so Overpass executes 3 spatial scans instead of
    3*N separate `around` scans (exact `<= radius_m` filtering still runs locally).
    """
    unique_coords = sorted({(round(lat, 6), round(lon, 6)) for lat, lon in coordinates})
    if not unique_coords:
        raise ValueError("build_overpass_query requires at least one coordinate")
    r = int(round(radius_m))
    if len(unique_coords) == 1:
        lat, lon = unique_coords[0]
        spatial = f"(around:{r},{lat:.6f},{lon:.6f})"
    else:
        lat_pad = (radius_m + 50.0) / METRES_PER_DEGREE
        mid_lat = sum(lat for lat, _ in unique_coords) / len(unique_coords)
        lon_pad = (radius_m + 50.0) / (METRES_PER_DEGREE * max(0.1, math.cos(math.radians(mid_lat))))
        south = min(lat for lat, _ in unique_coords) - lat_pad
        north = max(lat for lat, _ in unique_coords) + lat_pad
        west = min(lon for _, lon in unique_coords) - lon_pad
        east = max(lon for _, lon in unique_coords) + lon_pad
        spatial = f"({south:.5f},{west:.5f},{north:.5f},{east:.5f})"
    lines = [
        f"[out:json][timeout:{int(timeout_sec)}];",
        "(",
        f'  nwr["railway"="platform"]{spatial};',
        f'  nwr["public_transport"="platform"]["subway"="yes"]{spatial};',
        f'  nwr["public_transport"="platform"]["train"="yes"]{spatial};',
        ");",
        "out tags center;",
    ]
    return "\n".join(lines) + "\n"


def parse_overpass_elements(payload: dict[str, Any]) -> list[dict[str, Any]]:
    """Normalizes Overpass API JSON `elements` into platform records with `n`/`w`/`r` IDs."""
    prefix_map = {"node": "n", "way": "w", "relation": "r"}
    out: list[dict[str, Any]] = []
    seen_ids: set[str] = set()
    for elem in payload.get("elements", []):
        etype = elem.get("type")
        if etype not in prefix_map or "id" not in elem:
            continue
        tags = elem.get("tags") or {}
        if not is_heavy_rail_osm_platform(tags):
            continue
        if "lat" in elem and "lon" in elem:
            lat, lon = float(elem["lat"]), float(elem["lon"])
        elif isinstance(elem.get("center"), dict) and "lat" in elem["center"] and "lon" in elem["center"]:
            lat, lon = float(elem["center"]["lat"]), float(elem["center"]["lon"])
        else:
            continue
        eid = f"{prefix_map[etype]}{elem['id']}"
        if eid in seen_ids:
            continue
        seen_ids.add(eid)
        out.append({"id": eid, "lat": lat, "lon": lon, "tags": tags})
    out.sort(key=lambda item: item["id"])
    return out


def fetch_overpass_snapshot(
    stops_to_query: list[dict[str, Any]],
    track_shapes: dict[str, list[tuple[float, float]]],
    *,
    radius_m: float = DEFAULT_OSM_RADIUS_M,
    timeout_sec: int = 20,
    overpass_url: str = DEFAULT_OVERPASS_URL,
    query_date: str | None = None,
) -> tuple[dict[str, Any], dict[tuple[str, str], dict[str, Any]]]:
    """Optional live Overpass API query (manual `--fetch-osm` only).

    Never hangs or raises on timeout/rate-limit: returns honest
    `UNVERIFIED_OSM_TIMEOUT` metadata and per-stop results when unreachable.
    """
    date_str = query_date or datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")
    coords = [(s["coordinates"]["lat"], s["coordinates"]["lon"]) for s in stops_to_query]
    query = build_overpass_query(coords, radius_m=radius_m, timeout_sec=timeout_sec)

    try:
        data = urllib.parse.urlencode({"data": query}).encode("utf-8")
        req = urllib.request.Request(
            overpass_url,
            data=data,
            headers={
                "User-Agent": "AlongTheLine-HK-MTR-Platform-Audit/1.0 (read-only audit)",
                "Content-Type": "application/x-www-form-urlencoded; charset=utf-8",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=timeout_sec) as resp:
            raw = resp.read().decode("utf-8")
        payload = json.loads(raw)
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
        meta = {
            "performed": True,
            "queryDate": date_str,
            "radiusM": radius_m,
            "queriedStopCount": len(stops_to_query),
            "status": EVIDENCE_OSM_TIMEOUT,
            "overpassUrl": overpass_url,
            "error": str(exc),
        }
        per_stop: dict[tuple[str, str], dict[str, Any]] = {}
        for stop in stops_to_query:
            per_stop[(stop["lineId"], stop["stationName"])] = {
                "status": EVIDENCE_OSM_TIMEOUT,
                "queryDate": date_str,
                "radiusM": radius_m,
                "error": str(exc),
            }
        return meta, per_stop

    elements = parse_overpass_elements(payload)
    per_stop = {}
    matched_stops = 0
    for stop in stops_to_query:
        lid = stop["lineId"]
        name = stop["stationName"]
        lat = stop["coordinates"]["lat"]
        lon = stop["coordinates"]["lon"]
        summary = match_osm_platforms_for_stop(lat, lon, track_shapes[lid], elements, radius_m=radius_m)
        status = EVIDENCE_OSM if summary["platformCount"] > 0 else EVIDENCE_NEEDS_MTR_MAP
        if summary["platformCount"] > 0:
            matched_stops += 1
        per_stop[(lid, name)] = {
            "status": status,
            "queryDate": date_str,
            **summary,
        }

    meta = {
        "performed": True,
        "queryDate": date_str,
        "radiusM": radius_m,
        "queriedStopCount": len(stops_to_query),
        "matchedStopCount": matched_stops,
        "uniqueElementsFetched": len(elements),
        "status": EVIDENCE_OSM,
        "overpassUrl": overpass_url,
    }
    return meta, per_stop


# ---------------------------------------------------------------------------
# End-to-end offline audit & report builder
# ---------------------------------------------------------------------------

def derive_osm_evidence_status(
    osm_extract: dict[str, Any],
    osm_overpass: dict[str, Any] | None,
) -> str:
    """Deterministically derives `osmEvidenceStatus` from offline extract and optional Overpass snapshot."""
    if osm_extract.get("platformCount", 0) > 0:
        return EVIDENCE_OSM
    if osm_overpass is not None:
        ov_status = osm_overpass.get("status")
        if ov_status == EVIDENCE_OSM and osm_overpass.get("platformCount", 0) > 0:
            return EVIDENCE_OSM
        if ov_status == EVIDENCE_OSM_TIMEOUT:
            return EVIDENCE_OSM_TIMEOUT
    return EVIDENCE_NEEDS_MTR_MAP


def build_audit_report(
    root: pathlib.Path = ROOT,
    *,
    radius_m: float = DEFAULT_OSM_RADIUS_M,
    overpass_meta: dict[str, Any] | None = None,
    overpass_by_stop: dict[tuple[str, str], dict[str, Any]] | None = None,
) -> tuple[dict[str, Any], list[str]]:
    """Runs the complete offline deterministic audit against `root`.

    Returns `(report_dict, errors)`. Never accesses the network.
    """
    errors: list[str] = []

    hkmtr = read_json(root / HKMTR_REL)
    metro_runs = read_json(root / METRO_RUNS_REL)
    station_names_data = read_json(root / STATION_NAMES_REL)
    real_platforms_data = read_json(root / REAL_PLATFORMS_REL)
    reviewed_platforms = read_json(root / REVIEWED_PLATFORMS_REL)
    osm_extract_data = read_json(root / OSM_EXTRACT_REL)

    swift_acq_text = (root / SWIFT_ACQUISITION_REL).read_text(encoding="utf-8")
    swift_overseas_text = (root / SWIFT_OVERSEAS_MAPS_REL).read_text(encoding="utf-8")
    swift_doors_text = (root / SWIFT_SCREEN_DOORS_REL).read_text(encoding="utf-8")
    kotlin_acq_text = (root / KOTLIN_ACQUISITION_REL).read_text(encoding="utf-8")
    kotlin_overseas_text = (root / KOTLIN_OVERSEAS_MAPS_REL).read_text(encoding="utf-8")

    lines = hkmtr["lines"]
    pack_stops_by_line = {line["id"]: [s["name"] for s in line["stations"]] for line in lines}
    track_shapes = {
        line["id"]: [(float(pt[0]), float(pt[1])) for pt in line["shape"]]
        for line in lines
    }

    total_stops = sum(len(line["stations"]) for line in lines)
    unique_stations = sorted({s["name"] for line in lines for s in line["stations"]})

    if len(lines) != EXPECTED_LINE_COUNT:
        errors.append(f"hkmtr.json line count is {len(lines)}, expected {EXPECTED_LINE_COUNT}")
    if total_stops != EXPECTED_STOP_COUNT:
        errors.append(f"hkmtr.json station-stop count is {total_stops}, expected {EXPECTED_STOP_COUNT}")
    if len(unique_stations) != EXPECTED_UNIQUE_STATION_COUNT:
        errors.append(
            f"hkmtr.json unique station count is {len(unique_stations)}, expected {EXPECTED_UNIQUE_STATION_COUNT}"
        )

    errors.extend(validate_pack_variant_chars(lines))

    # Parse Swift & Kotlin islandStations and assert 1:1 parity + pack membership.
    swift_islands = parse_swift_hkmtr_island_stations(swift_acq_text)
    kotlin_islands = parse_kotlin_hkmtr_island_stations(kotlin_acq_text)
    island_parity_errors = compare_swift_kotlin_island_stations(swift_islands, kotlin_islands)
    errors.extend(island_parity_errors)
    errors.extend(validate_station_names_against_pack(swift_islands, pack_stops_by_line, "Swift islandStations"))
    errors.extend(validate_station_names_against_pack(kotlin_islands, pack_stops_by_line, "Kotlin islandStations"))

    # Parse Swift & Kotlin overseasLanes (`sharesIslands`) and assert 1:1 parity.
    swift_lanes = parse_swift_hkmtr_overseas_lanes(swift_overseas_text)
    kotlin_lanes = parse_kotlin_hkmtr_overseas_lanes(kotlin_overseas_text)
    lanes_parity_errors = compare_swift_kotlin_overseas_lanes(swift_lanes, kotlin_lanes)
    errors.extend(lanes_parity_errors)

    west_rail = parse_swift_hkmtr_screen_door_west_rail(swift_doors_text)

    # On-sale lines from `metro_runs.json` (verified by HongKongMapTests.testEveryLineWithRunsIsOnSale).
    on_sale_ids: list[str] = []
    for entry in metro_runs.get("lines", []):
        raw_id = entry.get("id", "")
        if raw_id.startswith("hkmtr:"):
            lid = raw_id.split(":", 1)[1]
            if lid not in pack_stops_by_line:
                errors.append(f"metro_runs.json references unknown hkmtr line '{lid}'")
            else:
                on_sale_ids.append(lid)
    on_sale_set = set(on_sale_ids)
    not_on_sale_ids = [line["id"] for line in lines if line["id"] not in on_sale_set]

    # Validate all `hkmtr:*` entries in `real_platforms.json` against `hkmtr.json`.
    real_platforms = real_platforms_data["platforms"]
    hk_real_platforms = {k: v for k, v in real_platforms.items() if k.startswith("hkmtr:")}
    rp_by_line: dict[str, list[str]] = {}
    for key in sorted(hk_real_platforms):
        prefix, _, station = key.partition("|")
        lid = prefix.split(":", 1)[1]
        rp_by_line.setdefault(lid, []).append(station)
    errors.extend(validate_station_names_against_pack(rp_by_line, pack_stops_by_line, "real_platforms.json"))

    en_names = station_names_data.get("systems", {}).get("hkmtr", {})
    osm_platforms = osm_extract_data["platforms"]

    # Build reviewed_platforms lookup for hkmtr keys.
    reviewed_notes: dict[str, dict[str, Any]] = {}
    for kind in ("corrected", "removed", "kept"):
        for k, v in reviewed_platforms.get(kind, {}).items():
            if k.startswith("hkmtr:"):
                reviewed_notes[k] = {"category": kind, **v}

    overpass_lookup = overpass_by_stop or {}

    stops_rows: list[dict[str, Any]] = []
    variant_char_stations: list[dict[str, Any]] = []
    osm_counts_all = {EVIDENCE_OSM: 0, EVIDENCE_NEEDS_MTR_MAP: 0, EVIDENCE_OSM_TIMEOUT: 0}
    osm_counts_on_sale = {EVIDENCE_OSM: 0, EVIDENCE_NEEDS_MTR_MAP: 0, EVIDENCE_OSM_TIMEOUT: 0}

    for line in lines:
        lid = line["id"]
        lname = line["name"]
        on_sale = lid in on_sale_set
        line_key = f"hkmtr:{lid}"
        swift_lane = swift_lanes.get(line_key)
        kotlin_lane = kotlin_lanes.get(line_key)

        host_stops_swift: set[str] = set()
        if swift_lane and swift_lane.get("sharesIslands"):
            beside_id = swift_lane["beside"].split(":", 1)[1]
            host_stops_swift = set(pack_stops_by_line.get(beside_id, []))

        host_stops_kotlin: set[str] = set()
        if kotlin_lane and kotlin_lane.get("sharesIslands"):
            beside_id = kotlin_lane["beside"].split(":", 1)[1]
            host_stops_kotlin = set(pack_stops_by_line.get(beside_id, []))

        # Track which other lines declare `beside: hkmtr:<lid>` with `sharesIslands: true` at this stop.
        guest_lane_lines = [
            other_key
            for other_key, lane in sorted(swift_lanes.items())
            if lane.get("beside") == line_key and lane.get("sharesIslands")
        ]

        for stop_idx, st in enumerate(line["stations"]):
            sname = st["name"]
            lat = float(st["lat"])
            lon = float(st["lon"])
            codepoints = format_codepoints(sname)
            watch_hits = [desc for ch, desc in WATCH_CANONICAL_CHARS.items() if ch in sname]
            if watch_hits:
                variant_char_stations.append({
                    "lineId": lid,
                    "stationName": sname,
                    "codepoints": codepoints,
                    "notes": watch_hits,
                })

            rp_key = f"hkmtr:{lid}|{sname}"
            in_rp = rp_key in hk_real_platforms
            rp_geom: dict[str, Any] | None = None
            if in_rp:
                rp_geom = analyze_real_platform_ends(track_shapes[lid], hk_real_platforms[rp_key])
                if rp_key in reviewed_notes:
                    rp_geom["reviewedDecision2409"] = reviewed_notes[rp_key]

            in_swift_island = sname in swift_islands.get(lid, [])
            in_kotlin_island = sname in kotlin_islands.get(lid, [])
            shares_swift = sname in host_stops_swift
            shares_kotlin = sname in host_stops_kotlin

            shared_guests_here = [
                g for g in guest_lane_lines if sname in pack_stops_by_line.get(g.split(":", 1)[1], [])
            ]

            if in_swift_island:
                game_layout = "island"
                layout_note = "islandStations (11 m track spacing -> 3D island platform)"
            elif shares_swift and swift_lane is not None:
                game_layout = "shared_island_lane"
                layout_note = (
                    f"overseasLanes beside {swift_lane['beside']} "
                    f"(offset {swift_lane['offsetM']:+.0f} m, sharesIslands=true)"
                )
            else:
                game_layout = "side"
                layout_note = "default double-track (5 m spacing -> 3D side platforms)"
            if shared_guests_here:
                layout_note += f"; host for {', '.join(shared_guests_here)} sharesIslands"

            osm_extract = match_osm_platforms_for_stop(
                lat, lon, track_shapes[lid], osm_platforms, radius_m=radius_m
            )
            osm_overpass = overpass_lookup.get((lid, sname))
            osm_status = derive_osm_evidence_status(osm_extract, osm_overpass)
            osm_counts_all[osm_status] += 1
            if on_sale:
                osm_counts_on_sale[osm_status] += 1

            row: dict[str, Any] = {
                "lineId": lid,
                "lineName": lname,
                "stopIndex": stop_idx,
                "stationName": sname,
                "stationNameEn": en_names.get(sname, {}).get("en"),
                "codepoints": codepoints,
                "hasVariantWatchChar": bool(watch_hits),
                "variantWatchNotes": watch_hits,
                "coordinates": {"lat": lat, "lon": lon},
                "onSale": on_sale,
                "inRealPlatforms": in_rp,
                "realPlatformsKey": rp_key if in_rp else None,
                "realPlatformsGeometry": rp_geom,
                "gameIslandInSwift": in_swift_island,
                "gameIslandInKotlin": in_kotlin_island,
                "gameSharesIslandsInSwift": shares_swift,
                "gameSharesIslandsInKotlin": shares_kotlin,
                "gameLayoutCurrent": game_layout,
                "gameLayoutNotes": layout_note,
                "gameScreenDoorRule": screen_door_rule_summary(lid, sname, west_rail),
                "gameEvidenceGrade": EVIDENCE_GAME_PACK,
                "osmExtract": osm_extract,
                "osmOverpass": osm_overpass,
                "osmEvidenceStatus": osm_status,
                "mtrOfficialPlanStatus": EVIDENCE_NEEDS_MTR_MAP,
            }
            stops_rows.append(row)

    report = {
        "schemaVersion": REPORT_SCHEMA_VERSION,
        "decision": DECISION_NUMBER,
        "sources": {
            "hkmtr": str(HKMTR_REL),
            "metroRuns": str(METRO_RUNS_REL),
            "stationNames": str(STATION_NAMES_REL),
            "realPlatforms": str(REAL_PLATFORMS_REL),
            "reviewedPlatforms": str(REVIEWED_PLATFORMS_REL),
            "swiftAcquisition": str(SWIFT_ACQUISITION_REL),
            "swiftOverseasMaps": str(SWIFT_OVERSEAS_MAPS_REL),
            "swiftScreenDoors": str(SWIFT_SCREEN_DOORS_REL),
            "kotlinAcquisition": str(KOTLIN_ACQUISITION_REL),
            "kotlinOverseasMaps": str(KOTLIN_OVERSEAS_MAPS_REL),
            "osmExtract": str(OSM_EXTRACT_REL),
            "osmExtractSource": osm_extract_data.get("source"),
            "osmExtractLicense": osm_extract_data.get("license"),
            "osmExtractDate": OSM_EXTRACT_DATE,
        },
        "evidenceLegend": {
            EVIDENCE_GAME_PACK: "Extracted deterministically from game pack JSON and Swift/Kotlin sources.",
            EVIDENCE_OSM: (
                "Observed heavy-rail/subway platform element(s) in OpenStreetMap (offline whole extract "
                "and/or live Overpass query) with explicit OSM element IDs; interchange/multi-level "
                "per-line platform ownership still requires MTR official layout map confirmation."
            ),
            EVIDENCE_NEEDS_MTR_MAP: (
                "No heavy-rail/subway OSM platform geometry found within radius, or official MTR "
                "station layout map verification is still required before PR-1."
            ),
            EVIDENCE_OSM_TIMEOUT: (
                "Optional live Overpass API query timed out or was rate-limited and no offline OSM "
                "extract geometry covers this station."
            ),
        },
        "summary": {
            "lineCount": len(lines),
            "stationStopCount": total_stops,
            "uniqueStationCount": len(unique_stations),
            "onSaleLineIds": sorted(on_sale_ids),
            "notOnSaleLineIds": sorted(not_on_sale_ids),
            "onSaleStopCount": sum(1 for r in stops_rows if r["onSale"]),
            "realPlatformsHkEntryCount": len(hk_real_platforms),
            "swiftKotlinIslandStationsParity": not island_parity_errors,
            "swiftIslandStations": {k: swift_islands[k] for k in sorted(swift_islands)},
            "kotlinIslandStations": {k: kotlin_islands[k] for k in sorted(kotlin_islands)},
            "swiftKotlinOverseasLanesParity": not lanes_parity_errors,
            "overseasLanes": {k: swift_lanes[k] for k in sorted(swift_lanes)},
            "variantCharStations": variant_char_stations,
            "osmRadiusM": radius_m,
            "osmEvidenceCountsAll": osm_counts_all,
            "osmEvidenceCountsOnSale": osm_counts_on_sale,
            "overpassFetch": overpass_meta or {
                "performed": False,
                "note": "Offline deterministic mode; run with --fetch-osm to query Overpass API.",
            },
        },
        "stops": stops_rows,
    }
    return report, errors


def extract_overpass_from_existing(report: dict[str, Any]) -> tuple[dict[str, Any] | None, dict[tuple[str, str], dict[str, Any]]]:
    """Extracts any previously recorded `overpassFetch` and per-stop `osmOverpass`
    entries from an existing report so offline `--check` can verify zero drift
    without making network calls."""
    meta = report.get("summary", {}).get("overpassFetch")
    if not isinstance(meta, dict) or not meta.get("performed"):
        return None, {}
    by_stop: dict[tuple[str, str], dict[str, Any]] = {}
    for row in report.get("stops", []):
        ov = row.get("osmOverpass")
        if ov is not None:
            by_stop[(row["lineId"], row["stationName"])] = ov
    return meta, by_stop


def validate_overpass_snapshot(
    overpass_meta: dict[str, Any] | None,
    overpass_by_stop: dict[tuple[str, str], dict[str, Any]],
) -> list[str]:
    """Validates integrity of any recorded live Overpass snapshot in the report."""
    errors: list[str] = []
    if overpass_meta is None:
        return errors
    if not isinstance(overpass_meta.get("queryDate"), str) or not re.fullmatch(
        r"\d{4}-\d{2}-\d{2}", overpass_meta["queryDate"]
    ):
        errors.append("overpassFetch.queryDate must be YYYY-MM-DD")
    if overpass_meta.get("status") not in VALID_OSM_STATUSES:
        errors.append(f"overpassFetch.status invalid: {overpass_meta.get('status')!r}")
    for (lid, name), entry in sorted(overpass_by_stop.items()):
        st = entry.get("status")
        if st not in VALID_OSM_STATUSES:
            errors.append(f"osmOverpass {lid}|{name}: invalid status {st!r}")
        if st == EVIDENCE_OSM and not entry.get("elementIds"):
            errors.append(f"osmOverpass {lid}|{name}: marked VERIFIED_OSM without elementIds")
    return errors


def check_report_drift(root: pathlib.Path = ROOT, report_path: pathlib.Path | None = None) -> list[str]:
    """Checks all invariants and verifies committed report has zero drift."""
    target = report_path or (root / REPORT_REL)
    if not target.is_file():
        return [f"Missing audit report: {target} (run with --write to generate)"]
    existing = read_json(target)
    ov_meta, ov_by_stop = extract_overpass_from_existing(existing)
    errors = validate_overpass_snapshot(ov_meta, ov_by_stop)
    expected, audit_errors = build_audit_report(
        root,
        radius_m=float(existing.get("summary", {}).get("osmRadiusM", DEFAULT_OSM_RADIUS_M)),
        overpass_meta=ov_meta,
        overpass_by_stop=ov_by_stop,
    )
    errors.extend(audit_errors)
    if existing != expected:
        # Provide concise diagnostic of first differing section.
        for key in sorted(set(existing) | set(expected)):
            if existing.get(key) != expected.get(key):
                if key == "stops":
                    ex_stops = existing.get("stops", [])
                    exp_stops = expected.get("stops", [])
                    if len(ex_stops) != len(exp_stops):
                        errors.append(f"Report drift: stops count {len(ex_stops)} != {len(exp_stops)}")
                    else:
                        diffs = [
                            f"{a.get('lineId')}|{a.get('stationName')}"
                            for a, b in zip(ex_stops, exp_stops)
                            if a != b
                        ]
                        sample = ", ".join(diffs[:8])
                        more = f" (+{len(diffs) - 8} more)" if len(diffs) > 8 else ""
                        errors.append(f"Report drift in {len(diffs)} stop(s): {sample}{more}")
                else:
                    errors.append(f"Report drift in top-level field '{key}'")
    return errors


def write_report(report: dict[str, Any], path: pathlib.Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def print_summary(report: dict[str, Any]) -> None:
    s = report["summary"]
    print(
        f"HK MTR Audit (decision {report['decision']}): "
        f"{s['lineCount']} lines, {s['stationStopCount']} station-stops, "
        f"{s['uniqueStationCount']} unique stations"
    )
    print(f"On-sale lines ({len(s['onSaleLineIds'])}, {s['onSaleStopCount']} stops): {', '.join(s['onSaleLineIds'])}")
    print(f"Not on-sale ({len(s['notOnSaleLineIds'])}): {', '.join(s['notOnSaleLineIds'])}")
    print(
        f"Swift<->Kotlin parity: islandStations={s['swiftKotlinIslandStationsParity']}, "
        f"overseasLanes={s['swiftKotlinOverseasLanesParity']}"
    )
    print(f"real_platforms.json HK entries: {s['realPlatformsHkEntryCount']}")
    print(f"OSM evidence (all 122): {s['osmEvidenceCountsAll']}")
    print(f"OSM evidence (on-sale 24): {s['osmEvidenceCountsOnSale']}")
    ov = s["overpassFetch"]
    print(f"Overpass fetch: performed={ov.get('performed')} status={ov.get('status', 'N/A')}")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Hong Kong MTR 122-stop platform & variant-char audit (decision 2486).")
    parser.add_argument("--check", action="store_true", help="Offline deterministic gate check (exit 1 on any error or drift).")
    parser.add_argument("--write", action="store_true", help="Write/update hk_mtr_platform_audit_report.json.")
    parser.add_argument("--fetch-osm", action="store_true", help="Optionally query Overpass API (manual only; never used by --check).")
    parser.add_argument(
        "--scope",
        choices=("on-sale", "all"),
        default="on-sale",
        help="Which stops to query with --fetch-osm (default: on-sale 6 lines / 24 stops).",
    )
    parser.add_argument("--radius", type=float, default=DEFAULT_OSM_RADIUS_M, help="OSM platform search radius in metres (default: 250).")
    parser.add_argument("--timeout", type=int, default=20, help="Overpass HTTP timeout in seconds (default: 20).")
    parser.add_argument("--overpass-url", default=DEFAULT_OVERPASS_URL, help="Overpass API endpoint URL.")
    parser.add_argument("--clear-overpass", action="store_true", help="Drop any saved Overpass snapshot when writing.")
    parser.add_argument("--output", type=pathlib.Path, default=None, help="Report output/check path (default: tools/station-alignment/hk_mtr_platform_audit_report.json).")
    parser.add_argument("--root", type=pathlib.Path, default=ROOT, help="Repository root path.")
    args = parser.parse_args(argv)

    root = args.root.resolve()
    report_path = args.output.resolve() if args.output else (root / REPORT_REL)

    if args.check:
        if args.fetch_osm:
            print("ERROR: --check is strictly offline and cannot be combined with --fetch-osm", file=sys.stderr)
            return 2
        errors = check_report_drift(root, report_path)
        if errors:
            for err in errors:
                print(f"FAIL: {err}", file=sys.stderr)
            return 1
        existing = read_json(report_path)
        s = existing["summary"]
        print(
            f"OK: {s['lineCount']} lines, {s['stationStopCount']} stops, "
            f"Swift<->Kotlin 1:1 parity verified, 0 report drift "
            f"(OSM all={s['osmEvidenceCountsAll']}, on-sale={s['osmEvidenceCountsOnSale']})"
        )
        return 0

    # Preserve existing Overpass snapshot unless cleared or freshly fetched.
    ov_meta: dict[str, Any] | None = None
    ov_by_stop: dict[tuple[str, str], dict[str, Any]] = {}
    if not args.clear_overpass and not args.fetch_osm and report_path.is_file():
        ov_meta, ov_by_stop = extract_overpass_from_existing(read_json(report_path))

    report, errors = build_audit_report(root, radius_m=args.radius, overpass_meta=ov_meta, overpass_by_stop=ov_by_stop)
    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    if args.fetch_osm:
        hkmtr = read_json(root / HKMTR_REL)
        track_shapes = {
            line["id"]: [(float(pt[0]), float(pt[1])) for pt in line["shape"]]
            for line in hkmtr["lines"]
        }
        stops_to_query = [
            s for s in report["stops"] if args.scope == "all" or s["onSale"]
        ]
        ov_meta, ov_by_stop = fetch_overpass_snapshot(
            stops_to_query,
            track_shapes,
            radius_m=args.radius,
            timeout_sec=args.timeout,
            overpass_url=args.overpass_url,
        )
        report, errors = build_audit_report(
            root, radius_m=args.radius, overpass_meta=ov_meta, overpass_by_stop=ov_by_stop
        )
        if errors:
            for err in errors:
                print(f"FAIL: {err}", file=sys.stderr)
            return 1

    if args.write or args.output is not None:
        write_report(report, report_path)
        print(f"Wrote {report_path}")
    print_summary(report)
    return 0


if __name__ == "__main__":
    sys.exit(main())
