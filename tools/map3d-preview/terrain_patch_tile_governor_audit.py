#!/usr/bin/env python3
"""Decision 1507 (MAP3D-TERRAIN-PATCH-AND-TILE-GOVERNOR-SPEC): offline audit.

Standard library only. Reads, never writes:

- Sources/GamePresentation/Map3DTerrainPatchTileGovernorSpec.swift: the
  constants (static lets and their provenance rows), the 14 terrain tile
  scenarios, the 6 track profile probes, the 8 tile load lifecycles and
  the 16 standard cases;
- Sources/GamePresentation/Map3DTerrainPatchTileGovernorEngine.swift: the
  summary keys and the issue names the engine prints;
- docs/decisions/1507.md: its heading, the constants table, the pending
  count and the 16 standard cases' expected lines;
- Tests/GamePresentationTests/Map3DTerrainPatchTileGovernorTests.swift:
  that it runs the registry's standard cases.

It recomputes every exactMath constant and all 16 standard cases with the
same whole-number rules as the Swift engine (heights in mm, bytes in B,
times in ms, integer division truncating toward zero as Swift's does), and
compares the result character by character with the Swift registry and the
decision's table.

Usage:
  python3 -I tools/map3d-preview/terrain_patch_tile_governor_audit.py --check
  python3 -I tools/map3d-preview/terrain_patch_tile_governor_audit.py --selftest
  python3 -I tools/map3d-preview/terrain_patch_tile_governor_audit.py --pending
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SPEC = "Sources/GamePresentation/Map3DTerrainPatchTileGovernorSpec.swift"
ENGINE = "Sources/GamePresentation/Map3DTerrainPatchTileGovernorEngine.swift"
DOC = "docs/decisions/1507.md"
TESTS = "Tests/GamePresentationTests/Map3DTerrainPatchTileGovernorTests.swift"
TOOL = "tools/map3d-preview/terrain_patch_tile_governor_audit.py"
FILES = [SPEC, ENGINE, DOC, TESTS, TOOL]

HEADING = (
    "### 1507. Map3D 地形 65×65 粗網格與局部修正塊壓縮、軌道縱斷面精度隔離及"
    "圖磚載入併發回收治理契約（MAP3D-TERRAIN-PATCH-AND-TILE-GOVERNOR-SPEC）"
)

# Words no file of this decision may carry. Built from pieces so this file
# does not carry them either.
FORBIDDEN = [
    "@" + "claude",
    "/" + "Users/",
    "chien" + "linyeh",
    "railway-assets" + "-private",
    "railway-reference" + "-private",
    "duet" + "-ultra",
    "Swift" + "RailMac",
    "up" + "date/",
    "reference" + "_snapshot",
    "rail" + "-reference",
    "site_archive" + "_clean",
]

# The definitional exactMath values (format and grid definitions).
BASE = {
    "fullGridSide": 513,
    "coarseStep": 8,
    "patchesPerSide": 16,
    "sampleBytes": 2,
    "authoritativeSampleBytes": 4,
    "patchHeaderBytes": 16,
    "tileHeaderBytes": 16,
    "residualMaxQuanta": 32_767,
    "boundaryTearToleranceMm": 0,
}

# The gameDefault values, each waiting for a measurement on a device.
GAME_DEFAULTS = {
    "heightQuantumMm": 100,
    "compressionRatioThresholdPermille": 900,
    "coastToleranceMm": 300,
    "steepSlopeToleranceMm": 1_500,
    "plainToleranceMm": 500,
    "tileBoundaryEdgeToleranceMm": 500,
    "atGradeToleranceMm": 300,
    "platformToleranceMm": 150,
    "embankmentToleranceMm": 3_000,
    "bridgeDeckClearanceMm": 1_500,
    "tunnelCoverMm": 7_000,
    "startupFarViewMaxConcurrentLoads": 8,
    "gb4MaxConcurrentLoads": 4,
    "gb6MaxConcurrentLoads": 6,
    "gb8MaxConcurrentLoads": 8,
    "gb12PlusMaxConcurrentLoads": 8,
    "workerReclaimGraceMs": 2_000,
}


def derived(c):
    """Every derived exactMath constant, from the base and gameDefault ones."""
    d = {}
    d["fullGridSamples"] = c["fullGridSide"] * c["fullGridSide"]
    d["coarseSide"] = (c["fullGridSide"] - 1) // c["coarseStep"] + 1
    d["coarseSamples"] = d["coarseSide"] * d["coarseSide"]
    d["patchCount"] = c["patchesPerSide"] * c["patchesPerSide"]
    d["patchSide"] = (c["fullGridSide"] - 1) // c["patchesPerSide"]
    d["patchResidualSamples"] = d["patchSide"] * d["patchSide"]
    d["fullGridBytes"] = d["fullGridSamples"] * c["sampleBytes"]
    d["authoritativeGridBytes"] = d["fullGridSamples"] * c["authoritativeSampleBytes"]
    d["coarseBytes"] = d["coarseSamples"] * c["sampleBytes"]
    d["patchResidualBytes"] = d["patchResidualSamples"] * c["sampleBytes"]
    d["patchBytes"] = d["patchResidualBytes"] + c["patchHeaderBytes"]
    d["halfQuantumMm"] = c["heightQuantumMm"] // 2
    full, coarse, patch = d["fullGridBytes"], d["coarseBytes"], d["patchBytes"]
    ratio = c["compressionRatioThresholdPermille"]
    n = 0
    while n <= d["patchCount"] and (coarse + (n + 1) * patch) * 1000 < full * ratio:
        n += 1
    d["maxPatchesBeforeFallback"] = n
    m = 0
    while (coarse + m * patch) < full:
        m += 1
    d["breakEvenPatches"] = m
    d["decodeScratchBytesPerWorker"] = d["fullGridBytes"]
    return d


def tdiv(a, b):
    """Swift's Int division: truncates toward zero."""
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b > 0) else -q


def no_underscores(text):
    return int(text.replace("_", ""))


# ---------------------------------------------------------------- parsing


def parse_spec(text, errors):
    spec = {"statics": {}, "constants": [], "terrain": [], "track": [], "lifecycle": [], "cases": []}
    for name, value in re.findall(r"^\s*static let (\w+) = (-?[\d_]+)\s*$", text, re.M):
        if name in spec["statics"]:
            errors.append(f"spec: static let {name} twice")
        spec["statics"][name] = no_underscores(value)
    for name, value, unit, label, note in re.findall(
        r'Map3DTerrainGovernorConstant\(name: "(\w+)", value: ([\d_]+), unit: "([^"]*)", label: \.(\w+), note: "([^"]*)"\)',
        text,
    ):
        spec["constants"].append({"name": name, "value": no_underscores(value), "unit": unit, "label": label, "note": note})

    head = re.compile(
        r'Map3DTerrainTileScenario\(id: "(\w+)", region: \.(\w+), label: "([^"]+)", '
        r"edgeCoarseErrorMm: ([\d_]+), edgeTearMm: ([\d_]+), buckets: \["
    )
    bucket = re.compile(r"Map3DTerrainPatchBucket\(terrain: \.(\w+), patches: ([\d_]+), coarseErrorMm: ([\d_]+)\)")
    current = None
    for line in text.splitlines():
        m = head.search(line)
        if m:
            current = {
                "id": m.group(1), "region": m.group(2), "label": m.group(3),
                "edgeCoarseErrorMm": no_underscores(m.group(4)), "edgeTearMm": no_underscores(m.group(5)),
                "buckets": [],
            }
            spec["terrain"].append(current)
            continue
        if current is not None:
            b = bucket.search(line)
            if b:
                current["buckets"].append({"terrain": b.group(1), "patches": no_underscores(b.group(2)), "err": no_underscores(b.group(3))})
            elif line.strip().startswith("])"):
                current = None

    probe = re.compile(
        r'Map3DTrackProfileProbe\(id: "(\w+)", label: "([^"]+)", structure: \.(\w+), '
        r"trackReadsVisualTerrain: (true|false), authoritativeStartMm: (-?[\d_]+), authoritativeEndMm: (-?[\d_]+), "
        r"visualStartMm: (-?[\d_]+), visualEndMm: (-?[\d_]+), runMm: ([\d_]+)\)"
    )
    for m in probe.finditer(text):
        spec["track"].append({
            "id": m.group(1), "label": m.group(2), "structure": m.group(3), "readsVisual": m.group(4) == "true",
            "authStart": no_underscores(m.group(5)), "authEnd": no_underscores(m.group(6)),
            "visStart": no_underscores(m.group(7)), "visEnd": no_underscores(m.group(8)), "run": no_underscores(m.group(9)),
        })

    life = re.compile(r'Map3DTileLifecycleScenario\(id: "(\w+)", label: "([^"]+)", tier: \.(\w+), policy: \.(\w+), events: \[')
    event = re.compile(r"Map3DTileLoadEvent\(atMs: ([\d_]+), kind: \.(\w+), count: ([\d_]+)\)")
    current = None
    for line in text.splitlines():
        m = life.search(line)
        if m:
            current = {"id": m.group(1), "label": m.group(2), "tier": m.group(3), "policy": m.group(4), "events": []}
            spec["lifecycle"].append(current)
            continue
        if current is not None:
            e = event.search(line)
            if e:
                current["events"].append({"at": no_underscores(e.group(1)), "kind": e.group(2), "count": no_underscores(e.group(3))})
            elif line.strip().startswith("])"):
                current = None

    for m in re.finditer(r'Map3DTerrainGovernorStandardCase\(id: "(\w+)", title: "([^"]+)", subject: "(\w+)", expected: "([^"]+)"\)', text):
        spec["cases"].append({"id": m.group(1), "title": m.group(2), "subject": m.group(3), "expected": m.group(4)})
    return spec


def parse_enum_cases(text, name):
    m = re.search(r"enum " + re.escape(name) + r"\b[^{]*\{\s*case ([\w, ]+)\n", text)
    return [part.strip() for part in m.group(1).split(",")] if m else None


def parse_key_list(text, name):
    m = re.search(r"static let " + re.escape(name) + r" = \[([^\]]*)\]", text)
    return re.findall(r'"(\w+)"', m.group(1)) if m else None


# ---------------------------------------------------------------- engine

TERRAIN_KEYS = ["mode", "reason", "active", "payload", "saved", "permille", "coast", "steep", "plain", "edge", "tear", "issues"]
TRACK_KEYS = ["structure", "gradient", "visualGradient", "delta", "issues", "hard"]
LIFECYCLE_KEYS = [
    "tier", "cap", "peakActive", "peakWorkers", "peakBuffer", "throttled", "installed", "discarded", "failed",
    "cancelled", "rejected", "drainMs", "residualWorkers", "residualBuffer", "issues",
]
TERRAIN_ISSUES = ["patchCountMismatch", "tileBoundaryTear", "tileBoundaryError", "coastToleranceExceeded", "steepSlopeToleranceExceeded", "plainToleranceExceeded"]
TRACK_ISSUES = ["trackReadsVisualTerrain", "formationGapNeedsRetainingWall", "platformGapNeedsEdgeTrim", "bridgeDeckIntrusion", "tunnelCoverExposed"]
LIFECYCLE_ISSUES = ["eventsOutOfOrder", "concurrencyExceeded", "workersRetainedAfterDrain", "buffersRetainedAfterDrain", "notDrained"]
TERRAINS = ["coast", "steepSlope", "plain"]
REGIONS = ["taiwan", "japan", "hongKong"]
STRUCTURES = ["atGrade", "embankment", "bridge", "tunnel", "platform"]
TIERS = ["gb4", "gb6", "gb8", "gb12Plus"]
POLICIES = ["governed", "legacyRetainPool"]
EVENT_KINDS = ["enqueue", "complete", "decodeFailure", "cancel", "switchToNearView", "fastCitySwitch", "exit3D", "enter3D", "tick"]


def line(subject, keys, values):
    return subject + " " + " ".join(f"{k}={values[k]}" for k in keys)


def terrain_summary(s, c):
    tol = {"coast": c["coastToleranceMm"], "steepSlope": c["steepSlopeToleranceMm"], "plain": c["plainToleranceMm"]}
    half, quantum = c["halfQuantumMm"], c["heightQuantumMm"]
    active, overflow, total = 0, False, 0
    for b in s["buckets"]:
        total += b["patches"]
        if b["err"] > tol[b["terrain"]]:
            active += b["patches"]
            if (b["err"] + half) // quantum > c["residualMaxQuanta"]:
                overflow = True
    compressed = c["coarseBytes"] + active * c["patchBytes"]
    full = c["fullGridBytes"]
    if overflow:
        mode, reason = "fullGrid", "residualOverflow"
    elif compressed * 1000 >= full * c["compressionRatioThresholdPermille"]:
        mode, reason = "fullGrid", "ratioGuard"
    else:
        mode, reason = "coarsePlusPatches", "none"
    payload = full if mode == "fullGrid" else compressed
    saved = full - payload
    worst = {}
    for b in s["buckets"]:
        if b["patches"] == 0:
            continue
        refined = mode == "fullGrid" or b["err"] > tol[b["terrain"]]
        bound = min(b["err"], half) if refined else b["err"]
        worst[b["terrain"]] = max(worst.get(b["terrain"], 0), bound)
    issues = []
    if total != c["patchCount"]:
        issues.append("patchCountMismatch")
    if s["edgeTearMm"] > c["boundaryTearToleranceMm"]:
        issues.append("tileBoundaryTear")
    if s["edgeCoarseErrorMm"] > c["tileBoundaryEdgeToleranceMm"]:
        issues.append("tileBoundaryError")
    for terrain, name in (("coast", "coastToleranceExceeded"), ("steepSlope", "steepSlopeToleranceExceeded"), ("plain", "plainToleranceExceeded")):
        if worst.get(terrain, 0) > tol[terrain]:
            issues.append(name)
    values = {
        "mode": mode, "reason": reason, "active": active, "payload": payload, "saved": saved,
        "permille": saved * 1000 // full,
        "coast": worst.get("coast", "-"), "steep": worst.get("steepSlope", "-"), "plain": worst.get("plain", "-"),
        "edge": s["edgeCoarseErrorMm"], "tear": s["edgeTearMm"], "issues": ",".join(issues) or "none",
    }
    return line(s["id"], TERRAIN_KEYS, values)


def track_summary(p, c):
    gradient = tdiv((p["authEnd"] - p["authStart"]) * 1000, p["run"])
    visual = tdiv((p["visEnd"] - p["visStart"]) * 1000, p["run"])
    delta = max(abs(p["visStart"] - p["authStart"]), abs(p["visEnd"] - p["authEnd"]))
    issues = []
    if p["readsVisual"]:
        issues.append("trackReadsVisualTerrain")
    st = p["structure"]
    if st == "atGrade" and delta > c["atGradeToleranceMm"]:
        issues.append("formationGapNeedsRetainingWall")
    if st == "embankment" and delta > c["embankmentToleranceMm"]:
        issues.append("formationGapNeedsRetainingWall")
    if st == "platform" and delta > c["platformToleranceMm"]:
        issues.append("platformGapNeedsEdgeTrim")
    if st == "bridge" and (
        p["visStart"] > p["authStart"] - c["bridgeDeckClearanceMm"] or p["visEnd"] > p["authEnd"] - c["bridgeDeckClearanceMm"]
    ):
        issues.append("bridgeDeckIntrusion")
    if st == "tunnel" and (p["visStart"] < p["authStart"] + c["tunnelCoverMm"] or p["visEnd"] < p["authEnd"] + c["tunnelCoverMm"]):
        issues.append("tunnelCoverExposed")
    values = {
        "structure": st, "gradient": gradient, "visualGradient": visual, "delta": delta,
        "issues": ",".join(issues) or "none", "hard": "yes" if p["readsVisual"] else "no",
    }
    return line(p["id"], TRACK_KEYS, values)


def lifecycle_summary(s, c):
    cap = c[s["tier"] + "MaxConcurrentLoads"]
    governed = s["policy"] == "governed"
    grace, scratch = c["workerReclaimGraceMs"], c["decodeScratchBytesPerWorker"]
    in_scene, generation = True, 0
    pending, active, idle = [], [], []
    n = {"installed": 0, "discarded": 0, "failed": 0, "cancelled": 0, "rejected": 0}
    peak_active = peak_workers = 0
    throttled, out_of_order = False, False
    drained, drain_ms = False, None
    last = 0
    for e in s["events"]:
        t, kind, count = e["at"], e["kind"], e["count"]
        if t < last:
            out_of_order = True
        last = max(last, t)
        if governed:
            idle = [since for since in idle if since + grace > t]
        if kind == "enqueue":
            if in_scene:
                pending += [generation] * count
            else:
                n["rejected"] += count
        elif kind in ("complete", "decodeFailure"):
            k = min(count, len(active))
            for gen in active[:k]:
                if kind == "decodeFailure":
                    n["failed"] += 1
                elif gen == generation and in_scene:
                    n["installed"] += 1
                else:
                    n["discarded"] += 1
                idle.append(t)
            active = active[k:]
        elif kind == "cancel":
            k = min(count, len(pending))
            n["cancelled"] += k
            pending = pending[: len(pending) - k]
        elif kind == "switchToNearView":
            n["cancelled"] += len(pending)
            pending = []
            if in_scene:
                pending += [generation] * count
            else:
                n["rejected"] += count
        elif kind == "fastCitySwitch":
            n["cancelled"] += len(pending)
            pending = []
            generation += 1
            in_scene = True
            pending += [generation] * count
        elif kind == "exit3D":
            n["cancelled"] += len(pending)
            pending = []
            generation += 1
            in_scene = False
        elif kind == "enter3D":
            in_scene = True
        while pending and (not governed or len(active) < cap):
            active.append(pending.pop(0))
            if idle:
                idle.pop()
        if pending:
            throttled = True
        peak_active = max(peak_active, len(active))
        peak_workers = max(peak_workers, len(active) + len(idle))
        if not pending and not active:
            if not drained:
                drained, drain_ms = True, t
        else:
            drained = False
    residual = len(active) + len(idle)
    issues = []
    if out_of_order:
        issues.append("eventsOutOfOrder")
    if peak_active > cap:
        issues.append("concurrencyExceeded")
    if drained and last >= drain_ms + grace:
        if residual > 0:
            issues.append("workersRetainedAfterDrain")
        if residual * scratch > 0:
            issues.append("buffersRetainedAfterDrain")
    if not drained:
        issues.append("notDrained")
    values = {
        "tier": s["tier"], "cap": cap, "peakActive": peak_active, "peakWorkers": peak_workers,
        "peakBuffer": peak_workers * scratch, "throttled": "yes" if throttled else "no", **n,
        "drainMs": "-" if drain_ms is None else drain_ms,
        "residualWorkers": residual, "residualBuffer": residual * scratch, "issues": ",".join(issues) or "none",
    }
    return line(s["id"], LIFECYCLE_KEYS, values)


def subject_summary(spec, c, subject):
    for s in spec["terrain"]:
        if s["id"] == subject:
            return terrain_summary(s, c)
    for p in spec["track"]:
        if p["id"] == subject:
            return track_summary(p, c)
    for s in spec["lifecycle"]:
        if s["id"] == subject:
            return lifecycle_summary(s, c)
    return None


# ---------------------------------------------------------------- checks


def read_files(root):
    texts = {}
    for name in FILES:
        path = root / name
        texts[name] = path.read_text(encoding="utf-8") if path.exists() else None
    return texts


def check(texts):
    errors = []
    for name in FILES:
        if texts.get(name) is None:
            errors.append(f"{name}: missing")
    if errors:
        return errors, None, None
    for name in FILES:
        for word in FORBIDDEN:
            if word in texts[name]:
                errors.append(f"{name}: carries a forbidden word ({len(word)} characters)")

    spec = parse_spec(texts[SPEC], errors)
    statics = spec["statics"]

    # Constants: base, gameDefault, derived; statics against provenance rows.
    expected = dict(BASE)
    expected.update(GAME_DEFAULTS)
    expected.update(derived(expected))
    for name, value in expected.items():
        if name not in statics:
            errors.append(f"spec: static let {name} missing")
        elif statics[name] != value:
            errors.append(f"spec: {name} = {statics[name]}, expected {value}")
    for name in statics:
        if name not in expected:
            errors.append(f"spec: static let {name} is not a known constant")
    rows = {row["name"]: row for row in spec["constants"]}
    if len(rows) != len(spec["constants"]):
        errors.append("spec: a provenance row is listed twice")
    for name, value in expected.items():
        row = rows.get(name)
        if row is None:
            errors.append(f"spec: provenance row {name} missing")
            continue
        if row["value"] != statics.get(name):
            errors.append(f"spec: provenance {name} = {row['value']}, static let says {statics.get(name)}")
        want = "gameDefault" if name in GAME_DEFAULTS else "exactMath"
        if row["label"] != want:
            errors.append(f"spec: {name} is labelled {row['label']}, expected {want}")
    for name in rows:
        if name not in expected:
            errors.append(f"spec: provenance row {name} is not a known constant")
    # The cases are recomputed with this tool's own values, never the spec's.
    c = expected
    if c["halfQuantumMm"] > min(c["coastToleranceMm"], c["plainToleranceMm"], c["steepSlopeToleranceMm"]):
        errors.append("spec: half a height quantum exceeds a class tolerance")
    if c["compressionRatioThresholdPermille"] > 1000:
        errors.append("spec: the compression threshold allows a compressed tile larger than the full grid")

    # Registry shape.
    def unique(items, what, count, prefix):
        ids = [item["id"] for item in items]
        if len(ids) != count:
            errors.append(f"spec: {len(ids)} {what}, expected {count}")
        if len(set(ids)) != len(ids):
            errors.append(f"spec: {what} ids repeat")
        for index, ident in enumerate(ids):
            if ident != f"{prefix}{index + 1:02d}":
                errors.append(f"spec: {what} #{index + 1} is {ident}, expected {prefix}{index + 1:02d}")

    unique(spec["terrain"], "terrain scenarios", 14, "T")
    unique(spec["track"], "track probes", 6, "P")
    unique(spec["lifecycle"], "lifecycle scenarios", 8, "L")
    unique(spec["cases"], "standard cases", 16, "C")
    for s in spec["terrain"]:
        if s["region"] not in REGIONS:
            errors.append(f"spec: {s['id']} region {s['region']}")
        if not s["buckets"]:
            errors.append(f"spec: {s['id']} has no buckets")
        if sum(b["patches"] for b in s["buckets"]) != c["patchCount"]:
            errors.append(f"spec: {s['id']} buckets hold {sum(b['patches'] for b in s['buckets'])} patches, not {c['patchCount']}")
        for b in s["buckets"]:
            if b["terrain"] not in TERRAINS:
                errors.append(f"spec: {s['id']} bucket terrain {b['terrain']}")
    for region in REGIONS:
        if not any(s["region"] == region for s in spec["terrain"]):
            errors.append(f"spec: no terrain scenario in {region}")
    for p in spec["track"]:
        if p["structure"] not in STRUCTURES:
            errors.append(f"spec: {p['id']} structure {p['structure']}")
        if p["run"] <= 0:
            errors.append(f"spec: {p['id']} run must be positive")
    if not any(p["readsVisual"] for p in spec["track"]):
        errors.append("spec: no track probe shows the visual-terrain read being caught")
    for s in spec["lifecycle"]:
        if s["tier"] not in TIERS or s["policy"] not in POLICIES:
            errors.append(f"spec: {s['id']} tier {s['tier']} policy {s['policy']}")
        times = [e["at"] for e in s["events"]]
        if times != sorted(times):
            errors.append(f"spec: {s['id']} events are not in time order")
        for e in s["events"]:
            if e["kind"] not in EVENT_KINDS:
                errors.append(f"spec: {s['id']} event kind {e['kind']}")
    kinds_used = {e["kind"] for s in spec["lifecycle"] for e in s["events"]}
    for kind in EVENT_KINDS:
        if kind not in kinds_used:
            errors.append(f"spec: no lifecycle uses the event {kind}")
    if [t for t in TIERS if not any(s["tier"] == t for s in spec["lifecycle"])]:
        errors.append("spec: a device tier has no lifecycle")

    # Engine vocabulary.
    engine = texts[ENGINE]
    for name, want in (("terrainSummaryKeys", TERRAIN_KEYS), ("trackSummaryKeys", TRACK_KEYS), ("lifecycleSummaryKeys", LIFECYCLE_KEYS)):
        got = parse_key_list(engine, name)
        if got != want:
            errors.append(f"engine: {name} is {got}, expected {want}")
    for name, want in (
        ("Map3DTerrainTileIssue", TERRAIN_ISSUES),
        ("Map3DTrackIsolationIssue", TRACK_ISSUES),
        ("Map3DTileLifecycleIssue", LIFECYCLE_ISSUES),
        ("Map3DTerrainCompressionMode", ["coarsePlusPatches", "fullGrid"]),
        ("Map3DTerrainFallbackReason", ["none", "ratioGuard", "residualOverflow"]),
    ):
        got = parse_enum_cases(engine, name)
        if got != want:
            errors.append(f"engine: {name} cases are {got}, expected {want}")
    for function in ("func compress(", "func verifyTrackProfileIsolation(", "func simulate(", "func evaluateStandardCases("):
        if function not in engine:
            errors.append(f"engine: {function.strip('(')} missing")
    for name, want in (
        ("Map3DTerrainRegion", REGIONS), ("Map3DTerrainPatchTerrain", TERRAINS), ("Map3DTrackStructure", STRUCTURES),
        ("Map3DTileLoadDeviceTier", TIERS), ("Map3DTileLoadPolicy", POLICIES), ("Map3DTileLoadEventKind", EVENT_KINDS),
        ("Map3DTerrainGovernorLabel", ["exactMath", "gameDefault"]),
    ):
        got = parse_enum_cases(texts[SPEC], name)
        if got != want:
            errors.append(f"spec: {name} cases are {got}, expected {want}")

    # Standard cases, recomputed.
    computed = {}
    for case in spec["cases"]:
        actual = subject_summary(spec, c, case["subject"])
        computed[case["id"]] = actual
        if actual is None:
            errors.append(f"spec: {case['id']} names an unknown subject {case['subject']}")
        elif actual != case["expected"]:
            errors.append(f"spec: {case['id']} expected\n  {case['expected']}\nrecomputed\n  {actual}")
    # Every scenario's invariants, standard case or not.
    for s in spec["lifecycle"]:
        result = lifecycle_summary(s, c)
        if s["policy"] == "governed" and not result.endswith("residualWorkers=0 residualBuffer=0 issues=none"):
            errors.append(f"spec: governed lifecycle {s['id']} does not end clean: {result}")
        if s["policy"] == "legacyRetainPool" and "workersRetainedAfterDrain" not in result:
            errors.append(f"spec: legacy lifecycle {s['id']} is not caught: {result}")
    if sum(1 for s in spec["lifecycle"] if s["policy"] == "legacyRetainPool") != 1:
        errors.append("spec: exactly one lifecycle must keep the legacy pool to prove the checks")
    for s in spec["terrain"]:
        result = terrain_summary(s, c)
        if (s["edgeTearMm"] > 0) != ("tileBoundaryTear" in result):
            errors.append(f"spec: {s['id']} seam verdict is wrong: {result}")
    modes = {terrain_summary(s, c).split()[1] for s in spec["terrain"]}
    if modes != {"mode=coarsePlusPatches", "mode=fullGrid"}:
        errors.append(f"spec: the terrain scenarios show only {sorted(modes)}")
    kinds = {case["subject"][0] for case in spec["cases"]}
    if kinds != {"T", "P", "L"}:
        errors.append(f"spec: the standard cases cover {sorted(kinds)}, not terrain, track and lifecycle")

    # The decision.
    doc = texts[DOC]
    if doc.splitlines()[0] != HEADING:
        errors.append("doc: the first line is not the decision's heading")
    doc_constants = {}
    for name, value, label in re.findall(r"^\| `(\w+)` \| ([\d_,]+) \| [^|]* \| `(exactMath|gameDefault)` \|", doc, re.M):
        doc_constants[name] = (int(value.replace(",", "").replace("_", "")), label)
    for name, value in expected.items():
        if name not in doc_constants:
            errors.append(f"doc: constants table has no row {name}")
            continue
        want_label = "gameDefault" if name in GAME_DEFAULTS else "exactMath"
        if doc_constants[name] != (c[name], want_label):
            errors.append(f"doc: {name} row says {doc_constants[name]}, spec says {(c[name], want_label)}")
    for name in doc_constants:
        if name not in expected:
            errors.append(f"doc: constants table row {name} is not a known constant")
    stated = re.search(r"gameDefault 共 (\d+) 項", doc)
    if not stated or int(stated.group(1)) != len(GAME_DEFAULTS):
        errors.append(f"doc: does not state gameDefault 共 {len(GAME_DEFAULTS)} 項")
    stated = re.search(r"# (\d+) 種竄改", doc)
    if not stated or int(stated.group(1)) != len(tampers()):
        errors.append(f"doc: does not state the selftest's {len(tampers())} tamperings")
    stated = re.search(r"重算 (\d+) 個常數與 16 個標準個案", doc)
    if not stated or int(stated.group(1)) != len(expected):
        errors.append(f"doc: does not state the {len(expected)} constants")
    doc_cases = dict(re.findall(r"^\| (C\d\d) \| [^|]+ \| `([^`]+)` \|", doc, re.M))
    for case in spec["cases"]:
        if doc_cases.get(case["id"]) != computed.get(case["id"]):
            errors.append(f"doc: {case['id']} line differs from the recomputed one")
    if len(doc_cases) != 16:
        errors.append(f"doc: {len(doc_cases)} standard case rows, expected 16")

    # The tests run the registry.
    tests = texts[TESTS]
    for needle in ("Map3DTerrainGovernorRegistry.standardCases", "evaluateStandardCases", "verifyTrackProfileIsolation", "docs/decisions/1507.md"):
        if needle not in tests:
            errors.append(f"tests: {needle} not used")
    return errors, spec, computed


def pending(texts):
    errors = []
    spec = parse_spec(texts[SPEC], errors)
    return [row for row in spec["constants"] if row["label"] == "gameDefault"]


# ---------------------------------------------------------------- selftest


def replace_once(name, old, new):
    def tamper(texts):
        if old not in texts[name]:
            raise AssertionError(f"selftest: {old!r} not in {name}")
        changed = dict(texts)
        changed[name] = texts[name].replace(old, new, 1)
        return changed
    return tamper


def regex_once(name, pattern, new):
    def tamper(texts):
        changed = dict(texts)
        result, count = re.subn(pattern, new, texts[name], count=1, flags=re.M)
        if count != 1:
            raise AssertionError(f"selftest: {pattern!r} not in {name}")
        changed[name] = result
        return changed
    return tamper


def replace_all(name, old, new):
    def tamper(texts):
        if old not in texts[name]:
            raise AssertionError(f"selftest: {old!r} not in {name}")
        changed = dict(texts)
        changed[name] = texts[name].replace(old, new)
        return changed
    return tamper


def append(name, extra):
    def tamper(texts):
        changed = dict(texts)
        changed[name] = texts[name] + extra
        return changed
    return tamper


def tampers():
    S, E, D, T = SPEC, ENGINE, DOC, TESTS
    return [
        ("full grid side 513 → 512", replace_once(S, "static let fullGridSide = 513", "static let fullGridSide = 512")),
        ("coarse step 8 → 7", replace_once(S, "static let coarseStep = 8", "static let coarseStep = 7")),
        ("patch header 16 → 12 B", replace_once(S, "static let patchHeaderBytes = 16", "static let patchHeaderBytes = 12")),
        ("patch bytes 2_064 → 2_048", replace_once(S, "static let patchBytes = 2_064", "static let patchBytes = 2_048")),
        ("full grid bytes off by two", replace_once(S, "static let fullGridBytes = 526_338", "static let fullGridBytes = 526_336")),
        ("authoritative bytes halved", replace_once(S, "static let authoritativeGridBytes = 1_052_676", "static let authoritativeGridBytes = 526_338")),
        ("fallback edge 225 → 226", replace_once(S, "static let maxPatchesBeforeFallback = 225", "static let maxPatchesBeforeFallback = 226")),
        ("break-even 251 → 250", replace_once(S, "static let breakEvenPatches = 251", "static let breakEvenPatches = 250")),
        ("ratio guard 900 → 950 ‰", replace_once(S, "static let compressionRatioThresholdPermille = 900", "static let compressionRatioThresholdPermille = 950")),
        ("coast tolerance 300 → 350", replace_once(S, "static let coastToleranceMm = 300", "static let coastToleranceMm = 350")),
        ("steep tolerance 1_500 → 1_000", replace_once(S, "static let steepSlopeToleranceMm = 1_500", "static let steepSlopeToleranceMm = 1_000")),
        ("plain tolerance 500 → 700", replace_once(S, "static let plainToleranceMm = 500", "static let plainToleranceMm = 700")),
        ("8 GB cap 8 → 10", replace_once(S, "static let gb8MaxConcurrentLoads = 8", "static let gb8MaxConcurrentLoads = 10")),
        ("reclaim grace 2 s → 5 s", replace_once(S, "static let workerReclaimGraceMs = 2_000", "static let workerReclaimGraceMs = 5_000")),
        ("quantum relabelled exactMath", regex_once(S, r'(name: "heightQuantumMm", value: 100, unit: "mm", label: \.)gameDefault', r"\1exactMath")),
        ("provenance value differs from static", regex_once(S, r'(name: "coarseBytes", value: )8_450', r"\g<1>8_452")),
        ("T01 bucket count changed (sum ≠ 256)", regex_once(S, r"(terrain: \.plain, patches: )248(, coarseErrorMm: 220)", r"\g<1>247\2")),
        ("T04 steep error lowered under tolerance", regex_once(S, r"(terrain: \.steepSlope, patches: 231, coarseErrorMm: )4_800", r"\g<1>1_200")),
        ("T10 seam tear removed", regex_once(S, r'(id: "T10".*edgeTearMm: )200', r"\g<1>0")),
        ("P02 visual read flag cleared", regex_once(S, r'(id: "P02".*trackReadsVisualTerrain: )true', r"\1false")),
        ("P02 authoritative end height moved", regex_once(S, r'(id: "P02".*authoritativeEndMm: )2_162_500', r"\g<1>2_164_500")),
        ("L01 first enqueue 24 → 25", regex_once(S, r"(id: \"L01\".*\n\s*Map3DTileLoadEvent\(atMs: 0, kind: \.enqueue, count: )24", r"\g<1>25")),
        ("L07 fast city switch dropped", regex_once(S, r"^\s*Map3DTileLoadEvent\(atMs: 350, kind: \.fastCitySwitch, count: 20\),\n", "")),
        ("L08 legacy pool relabelled governed", regex_once(S, r'(id: "L08".*policy: \.)legacyRetainPool', r"\1governed")),
        ("C05 expected line edited", regex_once(S, r'(id: "C05".*expected: "T05 mode=coarsePlusPatches reason=none active=)(\d+)', r"\g<1>99")),
        ("C16 subject swapped", regex_once(S, r'(id: "C16".*subject: ")L07', r"\1L06")),
        ("C08 deleted", regex_once(S, r"^\s*Map3DTerrainGovernorStandardCase\(id: \"C08\".*\n", "")),
        ("C02 id repeated", regex_once(S, r'id: "C03"', 'id: "C02"')),
        ("T14 deleted", regex_once(S, r'^\s*Map3DTerrainTileScenario\(id: "T14"[^\n]*\n(?:[^\n]*\n)*?\s*\]\),\n', "")),
        ("L03 events out of order", regex_once(S, r"(id: \"L03\".*\n(?:.*\n)*?\s*Map3DTileLoadEvent\(atMs: )300", r"\g<1>9_300")),
        ("engine summary key renamed", replace_once(E, '"permille"', '"perMille"')),
        ("engine issue renamed", replace_once(E, "case patchCountMismatch, tileBoundaryTear,", "case patchCountMismatch, tileBoundaryTearing,")),
        ("engine verify function renamed", replace_once(E, "func verifyTrackProfileIsolation(", "func verifyTrackProfile(")),
        ("doc heading edited", regex_once(D, r"\A### 1507\. Map3D 地形", "### 1507. Map3D 地表")),
        ("doc constant value edited", regex_once(D, r"^(\| `patchBytes` \| )2,064", r"\g<1>2,065")),
        ("doc constant label edited", regex_once(D, r"^(\| `workerReclaimGraceMs` \| [^|]+\| [^|]+\| )`gameDefault`", r"\1`exactMath`")),
        ("doc case line edited", regex_once(D, r"^(\| C09 \| [^|]+ \| `T09 mode=)coarsePlusPatches", r"\1fullGrid")),
        ("doc case row removed", regex_once(D, r"^\| C12 \|.*\n", "")),
        ("doc pending count edited", regex_once(D, r"gameDefault 共 \d+ 項", "gameDefault 共 16 項")),
        ("forbidden word in doc", append(D, "\n" + FORBIDDEN[9] + "\n")),
        ("forbidden word in tests", append(T, "\n// " + FORBIDDEN[1] + "x\n")),
        ("tests stop reading the decision", replace_once(T, "docs/decisions/1507.md", "docs/decisions/1506.md")),
        ("tests stop running the cases", replace_all(T, "Map3DTerrainGovernorRegistry.standardCases", "Map3DTerrainGovernorRegistry.terrainScenarios")),
        ("4 GB cap 4 → 5", replace_once(S, "static let gb4MaxConcurrentLoads = 4", "static let gb4MaxConcurrentLoads = 5")),
    ]


def selftest(root):
    texts = read_files(root)
    errors, _, _ = check(texts)
    if errors:
        print("selftest: the untouched files do not pass --check:")
        for error in errors:
            print("  " + error)
        return 1
    failures = 0
    cases = tampers()
    for label, tamper in cases:
        try:
            tampered = tamper(texts)
        except AssertionError as error:
            print(f"FAIL {label}: {error}")
            failures += 1
            continue
        found, _, _ = check(tampered)
        if found:
            print(f"caught  {label}: {found[0].splitlines()[0]}")
        else:
            print(f"MISSED  {label}")
            failures += 1
    print(f"selftest: {len(cases) - failures}/{len(cases)} tamperings caught")
    if len(cases) < 32:
        print("selftest: fewer than 32 tamperings")
        return 1
    return 1 if failures else 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="recompute and compare everything")
    parser.add_argument("--selftest", action="store_true", help="tamper with copies and expect every change caught")
    parser.add_argument("--pending", action="store_true", help="list the gameDefault values awaiting device measurement")
    parser.add_argument("--print", action="store_true", help="print the recomputed summary of every scenario")
    parser.add_argument("--root", default=str(ROOT))
    args = parser.parse_args(argv)
    root = Path(args.root)
    if args.selftest:
        return selftest(root)
    texts = read_files(root)
    if args.pending:
        rows = pending(texts)
        for row in rows:
            print(f"- {row['name']} = {row['value']} {row['unit']}: {row['note']}")
        print(f"pending: {len(rows)} gameDefault values")
        return 0
    if args.print:
        spec = parse_spec(texts[SPEC], [])
        c = dict(BASE)
        c.update(GAME_DEFAULTS)
        c.update(derived(c))
        for group in ("terrain", "track", "lifecycle"):
            for item in spec[group]:
                print(subject_summary(spec, c, item["id"]))
        for name, value in sorted(derived(c).items()):
            print(f"{name} = {value}")
        return 0
    errors, spec, computed = check(texts)
    if errors:
        for error in errors:
            print(error)
        print(f"check: {len(errors)} problems")
        return 1
    for case in spec["cases"]:
        print(f"{case['id']} ok  {computed[case['id']]}")
    print("check: 0 problems (16 standard cases, 14 terrain tiles, 6 track probes, 8 lifecycles)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
