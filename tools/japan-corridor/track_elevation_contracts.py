#!/usr/bin/env python3
"""Track level, long tunnel and grade-separation clearance contract of
Japan's three expansion regions (decision 1491,
JAPAN-EXPANSION-TRACK-LEVEL-SPEC): Nagoya Wave 1, Tokyo Wave 1+2 and
Sanyo Phase 4.

    python3 -I tools/japan-corridor/track_elevation_contracts.py --check    # problems, exit 1 when any
    python3 -I tools/japan-corridor/track_elevation_contracts.py --summary  # counts and every crossing's clearances
    python3 -I tools/japan-corridor/track_elevation_contracts.py --pending  # what is still a template (JSON)

Standard library only, offline. Reads track_elevation_spec.json and four
Swift files of the game, read only: the Nagoya and Tokyo wiring specs
(decisions 1476 and 1478) for every line ID, station code and traction,
MultiRegionContracts.swift for the region IDs and BorderPortalCatalog,
and JapanExpansionTrackLevelSpec.swift, which must say what the JSON
says. Every height is a whole number of centimetres; a float anywhere in
the JSON is a problem.
"""
import argparse
import json
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SPEC = HERE / "track_elevation_spec.json"
NAGOYA_SWIFT = ROOT / "Sources/GamePresentation/NagoyaWave1WiringSpec.swift"
TOKYO_SWIFT = ROOT / "Sources/GamePresentation/TokyoWave12WiringSpec.swift"
PORTAL_SWIFT = ROOT / "Sources/GameCore/World/MultiRegionContracts.swift"
LEVEL_SWIFT = ROOT / "Sources/GamePresentation/JapanExpansionTrackLevelSpec.swift"

SCHEMA = "JAPAN-EXPANSION-TRACK-LEVEL-SPEC"
DECISION = 1491
# Kept here as well as in the JSON and the Swift so that an edit to one alone is caught.
TIERS = {
    "deepUnderground": -2200,
    "shallowUnderground": -1100,
    "mountainTunnel": 0,
    "streetTram": 0,
    "atGrade": 0,
    "lowViaduct": 650,
    "standardViaduct": 950,
    "upperViaduct": 1600,
    "seaBridge": 1300,
}
ENCLOSED = {"deepUnderground", "shallowUnderground", "mountainTunnel"}
CLEARANCE = {"overhead": 600, "thirdRail": 500, "streetTram": 550}
STATUSES = {"tierConfirmed", "templateBaseline"}
SCOPES = {"segment", "crossing", "portal", "general"}
TRACKS = {"both", "up", "down"}
REQUIRED_PORTALS = ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"]
MINIMUM_CROSSINGS = 12
REGIONS = {"jp-nagoya", "jp-tokyo", "jp-sanyo", "jp-kansai", "fukuoka"}

SEGMENT_KEYS = ["id", "region", "lineID", "from", "to", "branch", "tier", "deckTiers", "surveyStatus", "note"]
CROSSING_KEYS = ["id", "region", "nameJa", "surveyStatus", "note", "levels"]
REF_KEYS = ["lineID", "station", "track", "traction"]
PORTAL_KEYS = ["portalID", "fromRegion", "toRegion", "systemID", "lineID", "tunnelSectionID",
               "fromSideTier", "toSideTier", "surveyStatus", "note"]
EXTERNAL_KEYS = ["lineID", "traction", "provisional", "nameJa", "reason"]
PENDING_KEYS = ["id", "scope", "what", "resolveWhen"]


# MARK: - Reading the Swift files

def _blocks(text, constructor):
    """The `static let x = <constructor>(` blocks of a wiring spec."""
    parts = re.split(r"\n    static let ", text)
    return [p for p in parts if re.match(r"\w+ = " + re.escape(constructor) + r"\(", p)]


def _codes(text):
    return re.findall(r'\.init\("([A-Za-z]{1,2}\d{2})",', text)


def parse_nagoya(text):
    """line id -> region, main codes, branch codes, extra codes, clearance class."""
    lines = {}
    for block in _blocks(text, "NagoyaWave1Line"):
        line_id = re.search(r'id: "([^"]+)"', block).group(1)
        traction = re.search(r"traction: \.(\w+)", block).group(1)
        lines[line_id] = {
            "region": "jp-nagoya",
            "main": _codes(block[block.index("stations: ["):]),
            "branch": [],
            "extra": [],
            "traction": "thirdRail" if traction.endswith("ThirdRail") else "overhead",
        }
    return lines


def parse_tokyo(text):
    table = re.search(r"static let lines: \[String: TokyoWave12TractionClass\] = \[(.*?)\n    \]", text, re.S).group(1)
    classes = dict(re.findall(r'"([^"]+)": \.(\w+)', table))
    lines = {}
    for block in _blocks(text, "TokyoWave12Line"):
        line_id = re.search(r'id: "([^"]+)"', block).group(1)
        stations = block[block.index("stations: ["):]
        cut = stations.find("branch: [")
        main = _codes(stations if cut < 0 else stations[:cut])
        branch = [] if cut < 0 else _codes(stations[cut:])
        extra = re.findall(r'(?:joins|branchJoins): "([^"]+)"', block)
        kind = classes.get(line_id)
        lines[line_id] = {
            "region": "jp-tokyo",
            "main": main,
            "branch": branch,
            "extra": extra,
            "traction": None if kind is None else ("thirdRail" if kind.startswith("standardThirdRail") else "overhead"),
        }
    return lines


def parse_regions(text):
    body = re.search(r"public enum RegionID: String[^{]*\{(.*?)\n\}", text, re.S).group(1)
    regions = {}
    for case, raw in re.findall(r"^\s*case (\w+)(?: = \"([^\"]+)\")?\s*$", body, re.M):
        regions[case] = raw or case
    return regions


def parse_portals(text, regions):
    body = text[text.index("public enum BorderPortalCatalog"):]
    portals = {}
    pattern = (r'portal\("([^"]+)", \.(\w+), \.(\w+), [\d_]+, [\d_]+, heading: \d+,\s*'
               r'\[([^\]]*)\], tunnel: (nil|"[^"]+"), kmh: \d+\)')
    for pid, frm, to, systems, tunnel in re.findall(pattern, body):
        portals[pid] = {
            "fromRegion": regions.get(frm, frm),
            "toRegion": regions.get(to, to),
            "systemIDs": re.findall(r'"([^"]+)"', systems),
            "tunnelSectionID": None if tunnel == "nil" else tunnel.strip('"'),
        }
    return portals


def parse_level_swift(text, regions):
    """The tables of JapanExpansionTrackLevelSpec.swift, in the JSON's shape."""
    region = lambda case: regions.get(case, case)  # noqa: E731
    tiers = dict((name, int(value.replace("_", ""))) for name, value in re.findall(
        r"case \.(\w+): (-?[\d_]+)$", re.search(r"var elevationCm: Int \{(.*?)\n    \}", text, re.S).group(1), re.M))
    clearance = dict((name, int(value.replace("_", ""))) for name, value in re.findall(
        r"case \.(\w+): (-?[\d_]+)$", re.search(r"var minimumClearanceCm: Int \{(.*?)\n    \}", text, re.S).group(1), re.M))
    external = [
        {"lineID": l, "traction": t, "provisional": p == "true"}
        for l, t, p in re.findall(r'external\("([^"]+)", \.(\w+), provisional: (true|false)\),', text)
    ]
    segments = []
    for m in re.finditer(r'seg\("([^"]+)", \.(\w+), "([^"]+)", "([^"]+)", "([^"]+)", \.(\w+), \.(\w+)'
                         r'(?:, branch: (true|false))?(?:, decks: \[([^\]]*)\])?\),', text):
        sid, reg, line, frm, to, tier, status, branch, decks = m.groups()
        segments.append({
            "id": sid, "region": region(reg), "lineID": line, "from": frm, "to": to,
            "branch": branch == "true", "tier": tier,
            "deckTiers": re.findall(r"\.(\w+)", decks or ""), "surveyStatus": status,
        })
    crossings = []
    for m in re.finditer(r'crossing\("([^"]+)", \.(\w+), \.(\w+), \[\n(.*?)\n        \]\),', text, re.S):
        cid, reg, status, body = m.groups()
        levels = []
        for tier, refs in re.findall(r"level\(\.(\w+), \[(.*?)\]\),", body):
            levels.append({"tier": tier, "lines": [
                {"lineID": l, "station": s, "track": tr or "both", "traction": t}
                for l, s, t, tr in re.findall(r'ref\("([^"]+)", "([^"]+)", \.(\w+)(?:, track: "(\w+)")?\)', refs)
            ]})
        crossings.append({"id": cid, "region": region(reg), "surveyStatus": status, "levels": levels})
    portals = []
    for m in re.finditer(r'anchor\("([^"]+)", \.(\w+), \.(\w+), "([^"]+)", "([^"]+)", tunnel: (nil|"[^"]+"), '
                         r'\.(\w+), \.(\w+), \.(\w+)\),', text):
        pid, frm, to, system, line, tunnel, side_a, side_b, status = m.groups()
        portals.append({
            "portalID": pid, "fromRegion": region(frm), "toRegion": region(to), "systemID": system, "lineID": line,
            "tunnelSectionID": None if tunnel == "nil" else tunnel.strip('"'),
            "fromSideTier": side_a, "toSideTier": side_b, "surveyStatus": status,
        })
    pending = [{"id": i, "scope": s} for i, s in re.findall(r'pending\("([^"]+)", \.(\w+)\),', text)]
    minimum = re.search(r"static let minimumCrossings = (\d+)", text)
    required = re.search(r"static let requiredPortals = \[([^\]]*)\]", text)
    return {
        "tiers": tiers, "clearance": clearance, "externalLines": external, "segments": segments,
        "crossings": crossings, "portals": portals, "pendingItems": pending,
        "minimumCrossings": int(minimum.group(1)) if minimum else None,
        "requiredPortals": re.findall(r'"([^"]+)"', required.group(1)) if required else None,
    }


def load_context(root=ROOT):
    root = Path(root)
    read = lambda rel: (root / rel).read_text(encoding="utf-8")  # noqa: E731
    regions = parse_regions(read(PORTAL_SWIFT.relative_to(ROOT)))
    lines = parse_nagoya(read(NAGOYA_SWIFT.relative_to(ROOT)))
    lines.update(parse_tokyo(read(TOKYO_SWIFT.relative_to(ROOT))))
    return {
        "regions": regions,
        "lines": lines,
        "portals": parse_portals(read(PORTAL_SWIFT.relative_to(ROOT)), regions),
        "swift": parse_level_swift(read(LEVEL_SWIFT.relative_to(ROOT)), regions),
    }


def load_spec(path=SPEC):
    return json.loads(Path(path).read_text(encoding="utf-8"))


# MARK: - Checks

def floats(value, path="$"):
    """Every float in the JSON, by path: heights are whole centimetres."""
    if isinstance(value, float):
        return [path]
    if isinstance(value, dict):
        return [p for k, v in value.items() for p in floats(v, f"{path}.{k}")]
    if isinstance(value, list):
        return [p for i, v in enumerate(value) for p in floats(v, f"{path}[{i}]")]
    return []


def _is_int(value):
    return type(value) is int


def _keys(errors, where, row, keys):
    if not isinstance(row, dict) or list(row) != keys:
        errors.append(f"{where}: keys must be {keys}, got {list(row) if isinstance(row, dict) else type(row).__name__}")
        return False
    return True


def clearance_problems(crossing):
    """A crossing's levels alone: fewer than two, empty, two at one height,
    out of order, or too close over the lower one's clearance class."""
    cid = crossing.get("id")
    levels = crossing.get("levels", [])
    errors = []
    if len(levels) < 2:
        errors.append(f"crossing {cid}: fewer than two levels")
    heights = set()
    for level in levels:
        if not level.get("lines"):
            errors.append(f"crossing {cid}: level {level.get('tier')} has no line")
        height = TIERS.get(level.get("tier"))
        if height is None:
            errors.append(f"crossing {cid}: unknown tier {level.get('tier')}")
            continue
        if height in heights:
            errors.append(f"crossing {cid}: collision, two levels at {height} cm ({level['tier']})")
        heights.add(height)
    for upper, lower in zip(levels, levels[1:]):
        if upper.get("tier") not in TIERS or lower.get("tier") not in TIERS:
            continue
        gap = TIERS[upper["tier"]] - TIERS[lower["tier"]]
        if gap == 0:
            continue
        if gap < 0:
            errors.append(f"crossing {cid}: levels out of order, {upper['tier']} over {lower['tier']}")
            continue
        needs = [CLEARANCE.get(ref.get("traction"), 0) for ref in lower.get("lines", [])]
        required = max(needs) if needs else 0
        if gap < required:
            errors.append(f"crossing {cid}: clearance {gap} cm < {required} cm, {upper['tier']} over {lower['tier']}")
    return errors


def check(spec, ctx):
    errors = []
    for path in floats(spec):
        errors.append(f"{path}: a float; heights are whole centimetres")
    if spec.get("schema") != SCHEMA:
        errors.append(f"schema must be {SCHEMA}")
    if spec.get("decision") != DECISION:
        errors.append(f"decision must be {DECISION}")
    if spec.get("unit") != "cm":
        errors.append("unit must be cm")

    # Tiers and clearance classes: the same table here, in the JSON and in the Swift.
    tiers = {t.get("id"): t.get("elevationCm") for t in spec.get("tiers", [])}
    if list(tiers) != list(TIERS):
        errors.append(f"tiers must be {list(TIERS)} in that order")
    for name, height in tiers.items():
        if not _is_int(height):
            errors.append(f"tier {name}: elevationCm must be an integer")
        elif TIERS.get(name) != height:
            errors.append(f"tier {name}: elevationCm {height} != {TIERS.get(name)}")
    classes = {c.get("id"): c.get("minimumCm") for c in spec.get("clearanceClasses", [])}
    if classes != CLEARANCE or any(not _is_int(v) for v in classes.values()):
        errors.append(f"clearanceClasses must be {CLEARANCE} (integers)")

    lines = ctx["lines"]
    external = {}
    for i, row in enumerate(spec.get("externalLines", [])):
        if not _keys(errors, f"externalLines[{i}]", row, EXTERNAL_KEYS):
            continue
        if row["lineID"] in lines:
            errors.append(f"external line {row['lineID']} is a wiring spec line")
        if row["lineID"] in external:
            errors.append(f"external line {row['lineID']} twice")
        if row["traction"] not in CLEARANCE:
            errors.append(f"external line {row['lineID']}: unknown traction {row['traction']}")
        systems = {s for p in ctx["portals"].values() for s in p["systemIDs"]}
        if row["provisional"] is False and row["lineID"].split(":")[0] not in systems:
            errors.append(f"external line {row['lineID']}: not provisional but no portal names its system")
        external[row["lineID"]] = row

    # Segments.
    seen = set()
    covered = {}
    tier_at = {}
    for i, seg in enumerate(spec.get("segments", [])):
        if not _keys(errors, f"segments[{i}]", seg, SEGMENT_KEYS):
            continue
        sid = seg["id"]
        if sid in seen:
            errors.append(f"segment {sid} twice")
        seen.add(sid)
        if seg["region"] not in REGIONS:
            errors.append(f"segment {sid}: unknown region {seg['region']}")
        if seg["tier"] not in TIERS or any(d not in TIERS for d in seg["deckTiers"]):
            errors.append(f"segment {sid}: unknown tier")
        if seg["surveyStatus"] not in STATUSES:
            errors.append(f"segment {sid}: unknown surveyStatus {seg['surveyStatus']}")
        here = [seg["tier"]] + seg["deckTiers"]
        line = lines.get(seg["lineID"])
        if line is not None:
            if seg["region"] != line["region"]:
                errors.append(f"segment {sid}: region {seg['region']} != {line['region']}")
            codes = line["branch"] if seg["branch"] else line["main"]
            if seg["from"] not in codes or seg["to"] not in codes or codes.index(seg["from"]) > codes.index(seg["to"]):
                errors.append(f"segment {sid}: {seg['from']}..{seg['to']} is not a run of {seg['lineID']}"
                              f"{' branch' if seg['branch'] else ''} (unknown station or backwards)")
                continue
            run = codes[codes.index(seg["from"]):codes.index(seg["to"]) + 1]
            covered.setdefault(seg["lineID"], {"main": [], "branch": []})["branch" if seg["branch"] else "main"] += run
            for code in run:
                tier_at.setdefault((seg["lineID"], code), []).extend(here)
        elif seg["lineID"] in external:
            if not seg["from"] or not seg["to"] or seg["branch"]:
                errors.append(f"segment {sid}: an external line's segment names its two ends and has no branch")
            if seg["from"] == seg["to"]:
                tier_at.setdefault((seg["lineID"], seg["from"]), []).extend(here)
        else:
            errors.append(f"segment {sid}: unknown line {seg['lineID']} (not in a wiring spec or externalLines)")
    for line_id, line in sorted(lines.items()):
        have = covered.get(line_id, {"main": [], "branch": []})
        if have["main"] != line["main"]:
            missing = [c for c in line["main"] if c not in have["main"]]
            errors.append(f"coverage {line_id}: segments do not cover its stations once each in order (missing {missing})")
        if have["branch"] != line["branch"]:
            errors.append(f"coverage {line_id} branch: segments do not cover its branch once each in order")

    # Crossings.
    crossings = spec.get("crossings", [])
    if len(crossings) < MINIMUM_CROSSINGS:
        errors.append(f"crossings: {len(crossings)} < {MINIMUM_CROSSINGS}")
    seen = set()
    for i, crossing in enumerate(crossings):
        if not _keys(errors, f"crossings[{i}]", crossing, CROSSING_KEYS):
            continue
        cid = crossing["id"]
        if cid in seen:
            errors.append(f"crossing {cid} twice")
        seen.add(cid)
        if crossing["surveyStatus"] not in STATUSES:
            errors.append(f"crossing {cid}: unknown surveyStatus")
        for level in crossing["levels"]:
            if not isinstance(level, dict) or list(level) != ["tier", "lines"]:
                errors.append(f"crossing {cid}: a level's keys must be ['tier', 'lines']")
                continue
            for ref in level["lines"]:
                if not _keys(errors, f"crossing {cid} ref", ref, REF_KEYS):
                    continue
                if ref["track"] not in TRACKS:
                    errors.append(f"crossing {cid}: unknown track {ref['track']}")
                line = lines.get(ref["lineID"])
                if line is not None:
                    if ref["station"] not in line["main"] + line["branch"] + line["extra"]:
                        errors.append(f"crossing {cid}: {ref['lineID']} has no station {ref['station']}")
                    if crossing["region"] != line["region"]:
                        errors.append(f"crossing {cid}: region {crossing['region']} != {line['region']} of {ref['lineID']}")
                    expected = line["traction"]
                elif ref["lineID"] in external:
                    expected = external[ref["lineID"]]["traction"]
                else:
                    errors.append(f"crossing {cid}: unknown line {ref['lineID']}")
                    continue
                if expected is not None and ref["traction"] != expected:
                    errors.append(f"crossing {cid}: {ref['lineID']} traction {ref['traction']} != {expected}")
                if level["tier"] not in tier_at.get((ref["lineID"], ref["station"]), []):
                    errors.append(f"crossing {cid}: {ref['lineID']}|{ref['station']} is not on {level['tier']} in the segments")
        errors += clearance_problems(crossing)

    # Portals: the catalog's, the same level on both sides.
    anchors = {}
    for i, anchor in enumerate(spec.get("portals", [])):
        if not _keys(errors, f"portals[{i}]", anchor, PORTAL_KEYS):
            continue
        pid = anchor["portalID"]
        if pid in anchors:
            errors.append(f"portal {pid} twice")
        anchors[pid] = anchor
        portal = ctx["portals"].get(pid)
        if portal is None:
            errors.append(f"portal {pid}: not in BorderPortalCatalog")
            continue
        for key in ("fromRegion", "toRegion", "tunnelSectionID"):
            if anchor[key] != portal[key]:
                errors.append(f"portal {pid}: {key} {anchor[key]} != catalog's {portal[key]}")
        if anchor["systemID"] not in portal["systemIDs"]:
            errors.append(f"portal {pid}: system {anchor['systemID']} not in catalog's {portal['systemIDs']}")
        if anchor["lineID"].split(":")[0] != anchor["systemID"] or external.get(anchor["lineID"], {}).get("provisional") is not False:
            errors.append(f"portal {pid}: line {anchor['lineID']} must be a settled external line of {anchor['systemID']}")
        if anchor["fromSideTier"] != anchor["toSideTier"]:
            errors.append(f"portal {pid}: step, {anchor['fromSideTier']} on one side and {anchor['toSideTier']} on the other")
        if anchor["tunnelSectionID"] is not None:
            inside = any(s.get("id") == anchor["tunnelSectionID"] and s.get("lineID") == anchor["lineID"]
                         and s.get("tier") == "mountainTunnel" for s in spec.get("segments", []))
            if not inside or {anchor["fromSideTier"], anchor["toSideTier"]} != {"mountainTunnel"}:
                errors.append(f"portal {pid}: must be inside segment {anchor['tunnelSectionID']} on mountainTunnel")
        elif anchor["fromSideTier"] in ENCLOSED or anchor["toSideTier"] in ENCLOSED:
            errors.append(f"portal {pid}: crossed in the open but on an enclosed tier")
    for pid in REQUIRED_PORTALS:
        if pid not in anchors:
            errors.append(f"portal {pid}: no anchor")

    # Pending: one item for every template row, none for a settled one.
    templates = {}
    for seg in spec.get("segments", []):
        if isinstance(seg, dict) and seg.get("surveyStatus") == "templateBaseline":
            templates[seg["id"]] = "segment"
    for crossing in crossings:
        if isinstance(crossing, dict) and crossing.get("surveyStatus") == "templateBaseline":
            templates[crossing["id"]] = "crossing"
    for anchor in spec.get("portals", []):
        if isinstance(anchor, dict) and anchor.get("surveyStatus") == "templateBaseline":
            templates[anchor["portalID"]] = "portal"
    pending = {}
    for i, item in enumerate(spec.get("pendingItems", [])):
        if not _keys(errors, f"pendingItems[{i}]", item, PENDING_KEYS):
            continue
        if item["id"] in pending:
            errors.append(f"pending {item['id']} twice")
        pending[item["id"]] = item["scope"]
        if item["scope"] not in SCOPES:
            errors.append(f"pending {item['id']}: unknown scope {item['scope']}")
        elif item["scope"] != "general" and templates.get(item["id"]) != item["scope"]:
            errors.append(f"pending {item['id']}: no templateBaseline {item['scope']} has this id")
    for tid, scope in sorted(templates.items()):
        if pending.get(tid) != scope:
            errors.append(f"templateBaseline {scope} {tid} has no pending item")

    errors += check_swift(spec, ctx["swift"])
    return errors


def check_swift(spec, swift):
    """JapanExpansionTrackLevelSpec.swift says what the JSON says."""
    errors = []
    if swift["tiers"] != TIERS:
        errors.append(f"swift: elevationCm table {swift['tiers']} != {TIERS}")
    if swift["clearance"] != CLEARANCE:
        errors.append(f"swift: minimumClearanceCm table {swift['clearance']} != {CLEARANCE}")
    if swift["minimumCrossings"] != MINIMUM_CROSSINGS:
        errors.append("swift: minimumCrossings differs")
    if swift["requiredPortals"] != REQUIRED_PORTALS:
        errors.append("swift: requiredPortals differs")
    strip = lambda rows, keys: [{k: r.get(k) for k in keys} for r in rows if isinstance(r, dict)]  # noqa: E731
    tables = [
        ("externalLines", ["lineID", "traction", "provisional"]),
        ("segments", [k for k in SEGMENT_KEYS if k != "note"]),
        ("portals", [k for k in PORTAL_KEYS if k != "note"]),
        ("pendingItems", ["id", "scope"]),
    ]
    for name, keys in tables:
        want = strip(spec.get(name, []), keys)
        have = swift[name]
        if want != have:
            first = next((i for i, (a, b) in enumerate(zip(want, have)) if a != b), min(len(want), len(have)))
            errors.append(f"swift: {name} differ from the JSON at row {first} ({len(have)} in Swift, {len(want)} in JSON)")
    want = [{"id": c.get("id"), "region": c.get("region"), "surveyStatus": c.get("surveyStatus"), "levels": c.get("levels")}
            for c in spec.get("crossings", []) if isinstance(c, dict)]
    if want != swift["crossings"]:
        first = next((i for i, (a, b) in enumerate(zip(want, swift["crossings"])) if a != b), min(len(want), len(swift["crossings"])))
        errors.append(f"swift: crossings differ from the JSON at row {first}")
    return errors


# MARK: - Reports

def summary(spec):
    out = []
    segments = spec["segments"]
    template = sum(1 for s in segments if s["surveyStatus"] == "templateBaseline")
    out.append(f"{SCHEMA} (decision {DECISION}): {len(spec['tiers'])} tiers, {len(spec['clearanceClasses'])} clearance classes")
    out.append(f"segments {len(segments)} ({template} templateBaseline), crossings {len(spec['crossings'])}, "
               f"portals {len(spec['portals'])}, external lines {len(spec['externalLines'])}, pending {len(spec['pendingItems'])}")
    for region in sorted({s["region"] for s in segments}):
        rows = [s for s in segments if s["region"] == region]
        out.append(f"  {region}: {len(rows)} segments on {len({s['lineID'] for s in rows})} lines")
    for crossing in spec["crossings"]:
        levels = crossing["levels"]
        parts = [levels[0]["tier"]]
        for upper, lower in zip(levels, levels[1:]):
            gap = TIERS[upper["tier"]] - TIERS[lower["tier"]]
            need = max(CLEARANCE[r["traction"]] for r in lower["lines"])
            parts.append(f"-{gap}/{need}cm- {lower['tier']}")
        out.append(f"  {crossing['id']} [{crossing['surveyStatus']}]: " + " ".join(parts))
    for anchor in spec["portals"]:
        out.append(f"  {anchor['portalID']}: {anchor['fromRegion']} {anchor['fromSideTier']} | "
                   f"{anchor['toSideTier']} {anchor['toRegion']} ({anchor['tunnelSectionID'] or 'open'})")
    return "\n".join(out)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="print the problems; exit 1 when any (default)")
    group.add_argument("--summary", action="store_true", help="counts and every crossing's clearances")
    group.add_argument("--pending", action="store_true", help="the pending items as JSON")
    args = parser.parse_args(argv)
    spec = load_spec()
    errors = check(spec, load_context())
    if args.pending:
        print(json.dumps(spec["pendingItems"], ensure_ascii=False, indent=2))
    elif args.summary:
        print(summary(spec))
    for error in errors:
        print(f"ERROR {error}", file=sys.stderr)
    if not args.pending and not args.summary:
        print(f"{SCHEMA}: {'OK' if not errors else f'{len(errors)} problem(s)'}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
