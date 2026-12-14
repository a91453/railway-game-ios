#!/usr/bin/env python3
"""Decision 1525: audit of the offline map cache and device storage budget.

Reads, as text and without building anything,

- `Sources/GamePresentation/OfflineMapCacheBudgetSpec.swift` (regions,
  layers, constants, tier quotas and the eight-pack catalogue),
- `Sources/GamePresentation/OfflineMapCacheBudgetEngine.swift` (whole
  numbers only, no Foundation, the five rules present),
- `Tests/GamePresentationTests/OfflineMapCacheBudgetTests.swift` (at least
  22 tests),
- `docs/decisions/1525.md` (the heading, the region, constant, tier and
  catalogue tables, and the 11 reference lines),
- read only: GameCore's `MultiRegionContracts.swift`, whose `RegionID` raw
  values each pack's `gameRegionKey` must name,

and recomputes every catalogue invariant and the 11 reference lines with the
same integer formulas, including each placeholder checksum (SHA-256 of
`offline-map-pack:<raw value>:<schema>`).

Python 3 standard library only:
    python3 -I tools/map-packs/offline_map_cache_budget_audit.py --check
    python3 -I tools/map-packs/offline_map_cache_budget_audit.py --selftest
"""

from __future__ import annotations

import argparse
import hashlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SPEC = "Sources/GamePresentation/OfflineMapCacheBudgetSpec.swift"
ENGINE = "Sources/GamePresentation/OfflineMapCacheBudgetEngine.swift"
TESTS = "Tests/GamePresentationTests/OfflineMapCacheBudgetTests.swift"
DOC = "docs/decisions/1525.md"
AUDIT = "tools/map-packs/offline_map_cache_budget_audit.py"
OWN_FILES = (SPEC, ENGINE, TESTS, DOC, AUDIT)
REGIONS_FILE = "Sources/GameCore/World/MultiRegionContracts.swift"

HEADING = (
    "### 1525. 實景地圖離線快取、圖磚壓縮預算與行動裝置儲存空間配額回收契約"
    "（OFFLINE-MAP-CACHE-STORAGE-BUDGET-SPEC）"
)

# Words that never appear in these files. Written in pieces so this file
# does not contain them either.
FORBIDDEN = (
    "@" + "claude",
    "/Us" + "ers/",
    "chien" + "linyeh",
    "railway-assets-" + "private",
    "railway-reference-" + "private",
    "duet-" + "ultra",
    "SwiftRail" + "Mac",
    "upd" + "ate/",
    "reference_" + "snapshot",
    "rail-" + "reference",
    "site_archive_" + "clean",
)

# The decision's pinned values: a change here is a change of the decision.
PINNED = {
    "mebibyte": 1_048_576,
    "gibibyte": 1_073_741_824,
    "currentPackSchemaVersion": 3,
    "checksumPrefixLength": 16,
    "maxCompressedPackBytes": 268_435_456,
    "maxUncompressedPackBytes": 1_073_741_824,
    "maxExpansionRatioPermille": 6_000,
    "bundledBinaryBudgetBytes": 209_715_200,
    "osReserveFloorBytes": 1_073_741_824,
    "constrainedTierUpperBoundBytes": 2_147_483_648,
    "generousTierLowerBoundBytes": 8_589_934_592,
    "cellularWarningThresholdBytes": 20_971_520,
    "lowPowerDeferThresholdBytes": 104_857_600,
    "constrainedPackBudgetBytes": 1_073_741_824,
    "constrainedMaxResidentRegions": 2,
    "constrainedRuntimeCacheBudgetBytes": 134_217_728,
    "constrainedHighWaterPermille": 900,
    "constrainedLowWaterPermille": 700,
    "standardPackBudgetBytes": 3_221_225_472,
    "standardMaxResidentRegions": 4,
    "standardRuntimeCacheBudgetBytes": 402_653_184,
    "standardHighWaterPermille": 900,
    "standardLowWaterPermille": 750,
    "generousPackBudgetBytes": 6_442_450_944,
    "generousMaxResidentRegions": 8,
    "generousRuntimeCacheBudgetBytes": 1_073_741_824,
    "generousHighWaterPermille": 950,
    "generousLowWaterPermille": 800,
}

REGIONS = ("taiwan", "fukuoka", "jpKansai", "jpSanyo", "jpNagoya", "jpTokyo", "hongKong", "finland")
TIERS = ("constrained", "standard", "generous")
NAMESPACES = ("OfflineMapCacheBudgetSpec", "OfflineMapCacheBudgetEngine")
ENGINE_RULES = (
    "classifyStorageTier",
    "validateManifestIntegrity",
    "evaluateDownloadAdmission",
    "planEviction",
    "computeStorageAuditSummary",
)
ENGINE_BANNED = ("import Foundation", "Double", "Float", "random", "Date(")
MIN_TESTS = 22
INT64_MAX = 2**63 - 1
EVICTION_RANK = {"corrupted": 0, "partialDownload": 1, "staleSchema": 2, "leastRecentlyUsed": 3}


# MARK: - Parsing


def number(text: str) -> int:
    return int(text.replace("_", "").replace(",", ""))


def block(text: str, start: str, end: str) -> str:
    begin = text.find(start)
    if begin < 0:
        return ""
    stop = text.find(end, begin + len(start))
    return text[begin:] if stop < 0 else text[begin:stop]


def bool_switch(text: str) -> dict:
    """`case .a, .b: true` lines of a switch, by case name."""
    result = {}
    for names, value in re.findall(r"case ([.\w, ]+): (true|false)", text):
        for name in names.split(","):
            key = name.strip().lstrip(".")
            # A case listed twice has no single answer.
            result[key] = None if key in result else value == "true"
    return result


def parse_spec(text: str) -> dict:
    regions = block(text, "public enum MapPackRegion", "public var gameRegionKey")
    raw = {}
    for name, value in re.findall(r"^\s*case (\w+)(?: = \"([^\"]+)\")?\s*$", regions, re.M):
        raw[name] = value or name
    keys = dict(re.findall(r"case \.(\w+): \"([^\"]+)\"", block(text, "public var gameRegionKey", "public var isBundledAtLaunch")))
    bundled = bool_switch(block(text, "public var isBundledAtLaunch", "// MARK: - Layers"))
    layers_text = block(text, "public enum MapPackAssetLayer", "public var isRuntimeOnly")
    layers = re.findall(r"^\s*case (\w+)\s*$", layers_text, re.M)
    runtime = re.findall(r"isRuntimeOnly: Bool \{ self == \.(\w+) \}", text)
    required = {k for k, v in bool_switch(block(text, "public var isRequiredInPack", "/// The size of one layer")).items() if v}
    constants = {name: number(value) for name, value in re.findall(r"public static let (\w+): (?:Int64|Int) = ([\d_]+)\s*$", text, re.M)}
    packs = []
    pattern = (
        r"pack\(\.(\w+), sha: \"([^\"]*)\", compressed: ([\d_]+), uncompressed: ([\d_]+), "
        r"ratio: (\d+), layers: \[(.*?)\]\),"
    )
    for region, sha, compressed, uncompressed, ratio, body in re.findall(pattern, text, re.S):
        packs.append({
            "region": region,
            "sha": sha,
            "compressed": number(compressed),
            "uncompressed": number(uncompressed),
            "ratio": number(ratio),
            "layers": [(name, number(c), number(u)) for name, c, u in re.findall(r"\(\.(\w+), ([\d_-]+), ([\d_-]+)\)", body)],
        })
    return {
        "raw": raw,
        "keys": keys,
        "bundled": bundled,
        "layers": layers,
        "runtime": runtime,
        "required": required,
        "constants": constants,
        "packs": packs,
        "pack_calls": len(re.findall(r"^\s*pack\(\.", text, re.M)),
    }


def parse_region_ids(text: str) -> set:
    body = block(text, "public enum RegionID", "public var isJapanRegion")
    return {value or name for name, value in re.findall(r"^\s*case (\w+)(?: = \"([^\"]+)\")?\s*$", body, re.M)}


# MARK: - The model (mirrors OfflineMapCacheBudgetEngine)


def permille(numerator: int, denominator: int) -> int:
    if denominator <= 0:
        return INT64_MAX
    scaled = numerator * 1000
    return INT64_MAX if scaled > INT64_MAX or scaled < -INT64_MAX - 1 else scaled // denominator if scaled >= 0 else -((-scaled) // denominator)


def saturating_sum(values) -> int:
    total = 0
    for value in values:
        total += value
        if total > INT64_MAX:
            return INT64_MAX
    return total


class Model:
    def __init__(self, constants: dict):
        self.c = constants

    def quota(self, tier: str) -> dict:
        return {
            "packBudget": self.c[f"{tier}PackBudgetBytes"],
            "maxRegions": self.c[f"{tier}MaxResidentRegions"],
            "runtimeCache": self.c[f"{tier}RuntimeCacheBudgetBytes"],
            "highWater": self.c[f"{tier}HighWaterPermille"],
            "lowWater": self.c[f"{tier}LowWaterPermille"],
        }

    def classify(self, free: int) -> str:
        if free < self.c["constrainedTierUpperBoundBytes"]:
            return "constrained"
        if free > self.c["generousTierLowerBoundBytes"]:
            return "generous"
        return "standard"

    def required_free(self, pack: dict) -> int:
        return saturating_sum([pack["compressed"], pack["uncompressed"], self.c["osReserveFloorBytes"]])

    def size_issues(self, compressed: int, uncompressed: int, layer, issues: list) -> bool:
        if compressed <= 0 or uncompressed <= 0:
            issues.append(("nonPositiveSize", layer))
            return False
        if compressed > uncompressed:
            issues.append(("compressedLargerThanUncompressed", layer))
        expansion = permille(uncompressed, compressed)
        if expansion > self.c["maxExpansionRatioPermille"]:
            issues.append(("expansionRatioExceeded", layer, expansion))
        return True

    def validate(self, pack: dict, required: set, runtime: list, schema=None, version="1.0.0") -> list:
        issues = []
        if schema is not None and schema != self.c["currentPackSchemaVersion"]:
            issues.append(("unsupportedSchemaVersion", schema))
        sha = pack["sha"]
        if not (len(sha) == self.c["checksumPrefixLength"] and re.fullmatch(r"[0-9a-f]+", sha) and set(sha) != {"0"}):
            issues.append(("invalidChecksumPrefix",))
        if not re.fullmatch(r"\d{1,4}\.\d{1,4}\.\d{1,4}", version):
            issues.append(("invalidMinAppVersion",))
        if self.size_issues(pack["compressed"], pack["uncompressed"], None, issues):
            computed = permille(pack["compressed"], pack["uncompressed"])
            if computed != pack["ratio"]:
                issues.append(("compressionRatioMismatch", pack["ratio"], computed))
        if pack["compressed"] > self.c["maxCompressedPackBytes"]:
            issues.append(("compressedPackTooLarge", pack["compressed"]))
        if pack["uncompressed"] > self.c["maxUncompressedPackBytes"]:
            issues.append(("uncompressedPackTooLarge", pack["uncompressed"]))
        seen, duplicates, runtime_reported = set(), set(), False
        for name, compressed, uncompressed in pack["layers"]:
            if name in runtime and not runtime_reported:
                issues.append(("runtimeLayerInManifest",))
                runtime_reported = True
            if name in seen and name not in duplicates:
                duplicates.add(name)
                issues.append(("duplicateLayer", name))
            seen.add(name)
            self.size_issues(compressed, uncompressed, name, issues)
        compressed_sum = saturating_sum(c for _, c, _ in pack["layers"])
        if compressed_sum != pack["compressed"]:
            issues.append(("compressedSumMismatch", pack["compressed"], compressed_sum))
        uncompressed_sum = saturating_sum(u for _, _, u in pack["layers"])
        if uncompressed_sum != pack["uncompressed"]:
            issues.append(("uncompressedSumMismatch", pack["uncompressed"], uncompressed_sum))
        for layer in sorted(required - seen):
            issues.append(("missingRequiredLayer", layer))
        return issues

    @staticmethod
    def is_bomb(issue: tuple) -> bool:
        return issue[0] in ("expansionRatioExceeded", "uncompressedPackTooLarge")

    @staticmethod
    def protected(record: dict, active, bundled: set) -> bool:
        return record["region"] == active or record["save"] or record["region"] in bundled

    def reason(self, record: dict, active, bundled: set):
        if self.protected(record, active, bundled):
            return None
        state = record["state"]
        if state in ("corrupted", "partialDownload"):
            return state
        if state == "staleSchema":
            return None if record["pin"] else "staleSchema"
        return None if record["pin"] else "leastRecentlyUsed"

    def plan(self, needed: int, installed: list, active, bundled: set, raw: dict, minimum: int = 0) -> dict:
        target, count = max(0, needed), max(0, minimum)
        ordered = []
        for record in installed:
            why = self.reason(record, active, bundled)
            if why is not None:
                ordered.append((EVICTION_RANK[why], record["access"], raw[record["region"]], record, why))
        ordered.sort(key=lambda item: item[:3])
        candidates, freed = [], 0
        for _, _, _, record, why in ordered:
            if freed >= target and len(candidates) >= count:
                break
            candidates.append((record["region"], max(0, record["bytes"]), why))
            freed = saturating_sum([freed, max(0, record["bytes"])])
        protected = sorted({r["region"] for r in installed if self.protected(r, active, bundled)}, key=lambda name: raw[name])
        return {
            "candidates": candidates,
            "freed": freed,
            "satisfied": freed >= target and len(candidates) >= count,
            "shortfall": max(0, target - freed),
            "protected": protected,
        }

    def admit(self, pack: dict, installed: list, device: dict, spec: dict, active=None) -> tuple:
        issues = self.validate(pack, spec["required"], spec["runtime"])
        if any(self.is_bomb(i) for i in issues):
            return ("rejectExpansionBomb",)
        if issues:
            return ("rejectCorruptedIntegrity",)
        bundled = {name for name, flag in spec["bundled"].items() if flag}
        same = [r for r in installed if r["region"] == pack["region"]]
        if any(r["state"] == "verified" for r in same):
            return ("alreadyInstalled",)
        if device["network"] == "offline":
            return ("blockOffline",)
        replaced = saturating_sum(max(0, r["bytes"]) for r in same if r["state"] in ("corrupted", "partialDownload"))
        available = saturating_sum([max(0, device["free"]), replaced])
        space = max(0, self.required_free(pack) - available)
        others = [r for r in installed if r["region"] != pack["region"]]
        quota = self.quota(self.classify(device["free"]))
        budget = max(0, saturating_sum([saturating_sum(max(0, r["bytes"]) for r in others), pack["uncompressed"]]) - quota["packBudget"])
        count = max(0, len(others) + 1 - quota["maxRegions"])
        needed = max(space, budget)
        if needed > 0 or count > 0:
            plan = self.plan(needed, others, active, bundled, spec["raw"], count)
            if plan["satisfied"]:
                return ("requireEvictionFirst", tuple(c[0] for c in plan["candidates"]))
            if plan["shortfall"] > 0:
                return ("blockInsufficientFreeSpace", plan["shortfall"])
            return ("blockRegionLimitReached", quota["maxRegions"])
        if device.get("lowPower") and pack["compressed"] > self.c["lowPowerDeferThresholdBytes"]:
            return ("deferUntilCharging",)
        if device["network"] == "cellular" and pack["compressed"] > self.c["cellularWarningThresholdBytes"]:
            return ("warnCellularData", pack["compressed"])
        return ("allowDownload",)

    def reference_lines(self, spec: dict) -> list:
        lines = []
        for tier in TIERS:
            q = self.quota(tier)
            lines.append(
                f"tier {tier} packBudget={q['packBudget']} maxRegions={q['maxRegions']} "
                f"runtimeCache={q['runtimeCache']} highWater={q['highWater']} lowWater={q['lowWater']}"
            )
        for pack in spec["packs"]:
            raw = spec["raw"].get(pack["region"], pack["region"])
            bundled = "true" if spec["bundled"].get(pack["region"]) else "false"
            lines.append(
                f"pack {raw} bundled={bundled} compressed={pack['compressed']} uncompressed={pack['uncompressed']} "
                f"ratio={pack['ratio']} expansion={permille(pack['uncompressed'], pack['compressed'])} "
                f"required={self.required_free(pack)} sha={pack['sha']}"
            )
        return lines


def placeholder_sha(raw: str, schema: int) -> str:
    return hashlib.sha256(f"offline-map-pack:{raw}:{schema}".encode()).hexdigest()[:16]


# MARK: - The check


def read_texts(root: Path) -> dict:
    texts = {}
    for name in OWN_FILES + (REGIONS_FILE,):
        path = root / name
        texts[name] = path.read_text(encoding="utf-8") if path.is_file() else None
    return texts


def check(texts: dict) -> list:
    problems = []
    for name in OWN_FILES:
        if texts.get(name) is None:
            problems.append(f"{name}: missing")
    if problems:
        return problems
    for name in OWN_FILES:
        for word in FORBIDDEN:
            if word in texts[name]:
                problems.append(f"{name}: contains a forbidden word ({len(word)} characters, starts {word[:2]!r})")

    spec = parse_spec(texts[SPEC])
    problems += check_constants(spec)
    if problems and any("missing constant" in p for p in problems):
        return problems
    model = Model(spec["constants"])
    problems += check_regions(spec, texts.get(REGIONS_FILE))
    problems += check_catalog(spec, model)
    problems += check_swift_types(texts[SPEC], SPEC)
    problems += check_swift_types(texts[ENGINE], ENGINE)
    problems += check_engine(texts[ENGINE])
    tests = check_tests(texts[TESTS])
    problems += tests[0]
    problems += check_doc(texts[DOC], spec, model, tests[1])
    return problems


def check_constants(spec: dict) -> list:
    problems = []
    constants = spec["constants"]
    for name, value in PINNED.items():
        if name not in constants:
            problems.append(f"{SPEC}: missing constant {name}")
        elif constants[name] != value:
            problems.append(f"{SPEC}: {name} is {constants[name]}, the decision pins {value}")
    if problems:
        return problems
    c = constants
    if not c["constrainedTierUpperBoundBytes"] < c["generousTierLowerBoundBytes"]:
        problems.append("tier bounds: constrained bound must be below generous bound")
    if c["osReserveFloorBytes"] <= 0:
        problems.append("osReserveFloorBytes must be positive")
    if c["maxExpansionRatioPermille"] < 1000:
        problems.append("maxExpansionRatioPermille below 1000 forbids any compression")
    if c["maxCompressedPackBytes"] > c["maxUncompressedPackBytes"]:
        problems.append("maxCompressedPackBytes above maxUncompressedPackBytes")
    for tier in TIERS:
        if not 0 < c[f"{tier}LowWaterPermille"] < c[f"{tier}HighWaterPermille"] <= 1000:
            problems.append(f"tier {tier}: need 0 < lowWater < highWater <= 1000")
    for lower, upper in zip(TIERS, TIERS[1:]):
        for field in ("PackBudgetBytes", "MaxResidentRegions", "RuntimeCacheBudgetBytes"):
            if not c[lower + field] < c[upper + field]:
                problems.append(f"tiers: {lower}{field} must be below {upper}{field}")
    if c["generousMaxResidentRegions"] != len(REGIONS):
        problems.append("tier generous: maxResidentRegions must hold every region")
    return problems


def check_regions(spec: dict, contracts) -> list:
    problems = []
    if tuple(spec["raw"]) != REGIONS:
        problems.append(f"{SPEC}: MapPackRegion cases are {tuple(spec['raw'])}, expected {REGIONS}")
    if len(set(spec["raw"].values())) != len(spec["raw"]):
        problems.append(f"{SPEC}: MapPackRegion raw values are not unique")
    if set(spec["keys"]) != set(spec["raw"]):
        problems.append(f"{SPEC}: gameRegionKey does not name every region")
    if set(spec["bundled"]) != set(spec["raw"]):
        problems.append(f"{SPEC}: isBundledAtLaunch does not name every region")
    if any(flag is None for flag in spec["bundled"].values()):
        problems.append(f"{SPEC}: isBundledAtLaunch names a region twice")
    if contracts is not None:
        region_ids = parse_region_ids(contracts)
        for region, key in sorted(spec["keys"].items()):
            if key not in region_ids:
                problems.append(f"{SPEC}: gameRegionKey of {region} is {key!r}, not a RegionID raw value")
    expected_layers = ["elevationDEM", "coastlineWater", "landcoverGrid", "buildingFootprints",
                       "railCorridorGeometry", "timetableMetadata", "map3DTileCache"]
    if spec["layers"] != expected_layers:
        problems.append(f"{SPEC}: MapPackAssetLayer cases are {spec['layers']}")
    if spec["runtime"] != ["map3DTileCache"]:
        problems.append(f"{SPEC}: the runtime-only layer must be map3DTileCache alone")
    if spec["required"] != {"elevationDEM", "coastlineWater", "railCorridorGeometry", "timetableMetadata"}:
        problems.append(f"{SPEC}: required layers are {sorted(spec['required'])}")
    return problems


def check_catalog(spec: dict, model: Model) -> list:
    problems = []
    c = spec["constants"]
    packs = spec["packs"]
    if spec["pack_calls"] != len(packs):
        problems.append(f"{SPEC}: {spec['pack_calls']} pack entries, {len(packs)} readable")
    names = [p["region"] for p in packs]
    if len(set(names)) != len(names):
        problems.append(f"{SPEC}: a region appears twice in the catalogue")
    if tuple(names) != REGIONS:
        problems.append(f"{SPEC}: catalogue order is {tuple(names)}, expected {REGIONS}")
    bundled = {name for name, flag in spec["bundled"].items() if flag}
    bundled_bytes = saturating_sum(p["compressed"] for p in packs if p["region"] in bundled)
    if bundled_bytes > c["bundledBinaryBudgetBytes"]:
        problems.append(f"catalogue: bundled packs take {bundled_bytes} B, over {c['bundledBinaryBudgetBytes']}")
    if not bundled:
        problems.append("catalogue: no pack ships with the app")
    total = saturating_sum(p["uncompressed"] for p in packs)
    if total > c["generousPackBudgetBytes"]:
        problems.append(f"catalogue: {total} B unpacked, over the generous budget")
    for pack in packs:
        region = pack["region"]
        if pack["uncompressed"] > c["constrainedPackBudgetBytes"]:
            problems.append(f"pack {region}: over the constrained budget")
        for issue in model.validate(pack, spec["required"], spec["runtime"]):
            problems.append(f"pack {region}: {issue}")
        raw = spec["raw"].get(region)
        if raw is None:
            problems.append(f"pack {region}: not a MapPackRegion case")
        elif pack["sha"] != placeholder_sha(raw, c["currentPackSchemaVersion"]):
            problems.append(f"pack {region}: sha256Prefix is not the placeholder of {raw}")
    return problems


def check_swift_types(text: str, name: str) -> list:
    problems = []
    for kind, type_name, conformances in re.findall(r"^public (struct|enum) (\w+)(?:: ([^{]+))? \{", text, re.M):
        if not conformances:
            if type_name not in NAMESPACES:
                problems.append(f"{name}: public {kind} {type_name} has no conformances")
            continue
        listed = {part.strip() for part in conformances.split(",")}
        for required in ("Sendable", "Equatable"):
            if required not in listed:
                problems.append(f"{name}: public {kind} {type_name} is not {required}")
    code = "\n".join(line.split("//")[0] for line in text.splitlines())
    if re.search(r"^(struct|enum|class|final class) ", code, re.M):
        problems.append(f"{name}: a top-level type is not public")
    if re.search(r"\bclass\b", code):
        problems.append(f"{name}: declares a class")
    return problems


def check_engine(text: str) -> list:
    problems = []
    code = "\n".join(line.split("//")[0] for line in text.splitlines())
    for word in ENGINE_BANNED:
        if word in code:
            problems.append(f"{ENGINE}: uses {word}")
    for rule in ENGINE_RULES:
        if not re.search(rf"public static func {rule}\(", text):
            problems.append(f"{ENGINE}: missing public static func {rule}")
    return problems


def check_tests(text: str) -> tuple:
    problems = []
    count = len(re.findall(r"^\s*func test\w+\(", text, re.M))
    if count < MIN_TESTS:
        problems.append(f"{TESTS}: {count} tests, at least {MIN_TESTS} required")
    if "@testable import GamePresentation" not in text:
        problems.append(f"{TESTS}: does not import GamePresentation for testing")
    if "final class OfflineMapCacheBudgetTests: XCTestCase" not in text:
        problems.append(f"{TESTS}: test class missing")
    return problems, count


def bytes_of(text: str) -> int:
    match = re.fullmatch(r"\s*(\d+) (MiB|GiB)\s*", text)
    if not match:
        return -1
    return int(match.group(1)) * (1_048_576 if match.group(2) == "MiB" else 1_073_741_824)


def check_doc(doc: str, spec: dict, model: Model, test_count: int) -> list:
    problems = []
    c = spec["constants"]
    if doc.splitlines()[0:1] != [HEADING]:
        problems.append(f"{DOC}: first line is not the decision's heading")
    if len(re.findall(r"^### \d+\.(?:\s|$)", doc, re.M)) != 1:
        problems.append(f"{DOC}: needs exactly one ### N. heading")

    match = re.search(r"## 11\..*?```text\n(.*?)\n```", doc, re.S)
    lines = match.group(1).splitlines() if match else []
    expected = model.reference_lines(spec)
    if lines != expected:
        for index, line in enumerate(expected):
            if index >= len(lines) or lines[index] != line:
                problems.append(f"{DOC}: reference line {index + 1} should be {line!r}")
                break
        if len(lines) != len(expected):
            problems.append(f"{DOC}: {len(lines)} reference lines, expected {len(expected)}")

    for name, value in re.findall(r"^\| `(\w+)` \| ([\d,]+)", doc, re.M):
        if name in c and number(value) != c[name]:
            problems.append(f"{DOC}: constants table gives {name} = {value}, the spec {c[name]}")
    for name in ("osReserveFloorBytes", "maxExpansionRatioPermille", "maxCompressedPackBytes", "bundledBinaryBudgetBytes"):
        if not re.search(rf"^\| `{name}` \|", doc, re.M):
            problems.append(f"{DOC}: constants table lacks {name}")

    tier_rows = re.findall(r"^\| `(constrained|standard|generous)` \| [^|]+ \| ([^|]+) \| (\d+) \| ([^|]+) \| (\d+)‰ \| (\d+)‰ \|$", doc, re.M)
    if [row[0] for row in tier_rows] != list(TIERS):
        problems.append(f"{DOC}: tier table rows are {[row[0] for row in tier_rows]}")
    for tier, budget, regions, cache, high, low in tier_rows:
        q = model.quota(tier)
        if (bytes_of(budget), int(regions), bytes_of(cache), int(high), int(low)) != (
            q["packBudget"], q["maxRegions"], q["runtimeCache"], q["highWater"], q["lowWater"]
        ):
            problems.append(f"{DOC}: tier table row {tier} does not match the spec")

    region_rows = re.findall(r"^\| `(\w+)` \| `([\w-]+)` \| `([\w-]+)` \| (是|否)", doc, re.M)
    if [row[0] for row in region_rows] != list(REGIONS):
        problems.append(f"{DOC}: region table rows are {[row[0] for row in region_rows]}")
    for region, raw, key, bundled in region_rows:
        if spec["raw"].get(region) != raw or spec["keys"].get(region) != key or spec["bundled"].get(region) != (bundled == "是"):
            problems.append(f"{DOC}: region table row {region} does not match the spec")

    by_raw = {spec["raw"].get(p["region"]): p for p in spec["packs"]}
    catalog_rows = re.findall(r"^\| `([\w-]+)` \| (\d+) MiB \| (\d+) MiB \| (\d+)‰ \| (\d+)\.(\d{3})× \| ([\d,]+) B \|$", doc, re.M)
    if len(catalog_rows) != len(REGIONS):
        problems.append(f"{DOC}: catalogue table has {len(catalog_rows)} rows, expected {len(REGIONS)}")
    for raw, compressed, uncompressed, ratio, whole, part, required in catalog_rows:
        pack = by_raw.get(raw)
        if pack is None:
            problems.append(f"{DOC}: catalogue table names unknown pack {raw}")
            continue
        expansion = permille(pack["uncompressed"], pack["compressed"])
        if (
            int(compressed) * 1_048_576 != pack["compressed"]
            or int(uncompressed) * 1_048_576 != pack["uncompressed"]
            or int(ratio) != pack["ratio"]
            or int(whole) * 1000 + int(part) != expansion
            or number(required) != model.required_free(pack)
        ):
            problems.append(f"{DOC}: catalogue table row {raw} does not match the spec")

    stated = re.search(r"`OfflineMapCacheBudgetTests` (\d+) 個測試", doc)
    if not stated or int(stated.group(1)) != test_count:
        problems.append(f"{DOC}: the stated test count does not match the {test_count} tests")
    return problems


# MARK: - Self-test


def selftest(root: Path) -> int:
    texts = read_texts(root)
    baseline = check(texts)
    results = []

    def record(name: str, ok: bool, detail: str = "") -> None:
        results.append((name, ok, detail))

    record("baseline repository is clean", baseline == [], "; ".join(baseline[:3]))

    def tamper(name: str, file: str, old: str, new: str, count: int = 1) -> None:
        source = texts.get(file) or ""
        if old not in source:
            record(name, False, f"fixture text not found in {file}: {old[:40]!r}")
            return
        changed = dict(texts)
        changed[file] = source.replace(old, new, count)
        problems = check(changed)
        record(name, bool(problems), "tamper not caught")

    sp, en, ts, dc = SPEC, ENGINE, TESTS, DOC
    tamper("osReserveFloorBytes changed", sp, "osReserveFloorBytes: Int64 = 1_073_741_824", "osReserveFloorBytes: Int64 = 536_870_912")
    tamper("maxCompressedPackBytes changed", sp, "maxCompressedPackBytes: Int64 = 268_435_456", "maxCompressedPackBytes: Int64 = 134_217_728")
    tamper("maxExpansionRatioPermille loosened", sp, "maxExpansionRatioPermille: Int64 = 6_000", "maxExpansionRatioPermille: Int64 = 60_000")
    tamper("bundled budget lowered", sp, "bundledBinaryBudgetBytes: Int64 = 209_715_200", "bundledBinaryBudgetBytes: Int64 = 104_857_600")
    tamper("constrained bound moved", sp, "constrainedTierUpperBoundBytes: Int64 = 2_147_483_648", "constrainedTierUpperBoundBytes: Int64 = 2_147_483_649")
    tamper("generous bound moved", sp, "generousTierLowerBoundBytes: Int64 = 8_589_934_592", "generousTierLowerBoundBytes: Int64 = 1_073_741_824")
    tamper("cellular threshold changed", sp, "cellularWarningThresholdBytes: Int64 = 20_971_520", "cellularWarningThresholdBytes: Int64 = 0")
    tamper("low power threshold changed", sp, "lowPowerDeferThresholdBytes: Int64 = 104_857_600", "lowPowerDeferThresholdBytes: Int64 = 1")
    tamper("low water above high water", sp, "constrainedLowWaterPermille: Int64 = 700", "constrainedLowWaterPermille: Int64 = 950")
    tamper("standard region limit collapsed", sp, "standardMaxResidentRegions: Int = 4", "standardMaxResidentRegions: Int = 1")
    tamper("generous budget too small", sp, "generousPackBudgetBytes: Int64 = 6_442_450_944", "generousPackBudgetBytes: Int64 = 3_221_225_472")
    tamper("constrained budget below a pack", sp, "constrainedPackBudgetBytes: Int64 = 1_073_741_824", "constrainedPackBudgetBytes: Int64 = 536_870_912")
    tamper("schema version changed", sp, "currentPackSchemaVersion: Int = 3", "currentPackSchemaVersion: Int = 4")
    tamper("checksum length changed", sp, "checksumPrefixLength: Int = 16", "checksumPrefixLength: Int = 8")
    tamper("max uncompressed lowered", sp, "maxUncompressedPackBytes: Int64 = 1_073_741_824", "maxUncompressedPackBytes: Int64 = 838_860_800")
    tamper("taiwan checksum altered", sp, 'sha: "c4e86b5892669b54"', 'sha: "c4e86b5892669b55"')
    tamper("checksum uppercased", sp, 'sha: "e3c7f35a25d6e02d"', 'sha: "E3C7F35A25D6E02D"')
    tamper("taiwan ratio altered", sp, "uncompressed: 671_088_640, ratio: 257", "uncompressed: 671_088_640, ratio: 258")
    tamper("fukuoka total altered", sp, "compressed: 127_926_272,", "compressed: 127_926_273,")
    tamper("zip bomb layer", sp, "(.buildingFootprints, 6_291_456, 25_165_824)", "(.buildingFootprints, 6_291_456, 251_658_240)")
    tamper("zero size layer", sp, "(.timetableMetadata, 2_097_152, 10_485_760)", "(.timetableMetadata, 0, 10_485_760)")
    tamper("negative size layer", sp, "(.timetableMetadata, 2_097_152, 10_485_760)", "(.timetableMetadata, -2_097_152, 10_485_760)")
    tamper("compressed larger than unpacked", sp, "(.coastlineWater, 9_437_184, 35_651_584)", "(.coastlineWater, 35_651_584, 9_437_184)")
    tamper("required layer removed", sp, "            (.timetableMetadata, 2_097_152, 10_485_760),\n", "")
    tamper("layer duplicated", sp, "(.landcoverGrid, 12_582_912, 56_623_104)", "(.elevationDEM, 12_582_912, 56_623_104)")
    tamper("runtime layer in a pack", sp, "(.landcoverGrid, 5_242_880, 23_068_672)", "(.map3DTileCache, 5_242_880, 23_068_672)")
    tamper("region duplicated", sp, "pack(.fukuoka, sha:", "pack(.taiwan, sha:")
    tamper("second bundled region", sp, "case .taiwan: true", "case .taiwan, .jpTokyo: true")
    moved = dict(texts)
    moved[SPEC] = (texts.get(SPEC) or "").replace("case .taiwan: true", "case .taiwan, .jpTokyo: true").replace(
        ".jpNagoya, .jpTokyo, .hongKong, .finland: false", ".jpNagoya, .hongKong, .finland: false")
    record("tokyo moved into the app bundle", moved[SPEC] != texts.get(SPEC) and bool(check(moved)))
    tamper("finland mapped to no game region", sp, 'case .finland: "rovaniemi"', 'case .finland: "finland"')
    tamper("region case removed", sp, "    case finland\n", "")
    tamper("required layer set changed", sp, "case .elevationDEM, .coastlineWater, .railCorridorGeometry, .timetableMetadata: true",
           "case .elevationDEM, .coastlineWater, .railCorridorGeometry: true")
    tamper("public struct not Sendable", sp, "public struct LayerSizeBreakdown: Sendable, Equatable", "public struct LayerSizeBreakdown: Equatable")
    tamper("public enum not Equatable", en, "public enum NetworkKind: String, Sendable, Equatable,", "public enum NetworkKind: String, Sendable,")
    tamper("engine imports Foundation", en, "// MARK: - Decision 1525", "import Foundation\n\n// MARK: - Decision 1525")
    tamper("engine uses floating point", en, "let runtime = max(0, runtimeCacheBytes)", "let runtime = max(0, runtimeCacheBytes)\n        let ratio: Double = 0.5")
    tamper("engine rule removed", en, "public static func planEviction(", "public static func planRemoval(")
    tamper("engine declares a class", en, "public enum OfflineMapCacheBudgetEngine {", "public final class Extra {}\npublic enum OfflineMapCacheBudgetEngine {")
    tamper("tests below the minimum", ts, "func test", "func check", count=-1)
    tamper("tests without testable import", ts, "@testable import GamePresentation", "import GamePresentation")
    tamper("doc heading changed", dc, "### 1525. 實景地圖", "### 1526. 實景地圖")
    tamper("doc reference line altered", dc, "highWater=950 lowWater=800\n", "highWater=950 lowWater=801\n")
    tamper("doc reference line dropped", dc, "pack finland bundled=false compressed=59768832 uncompressed=217055232 ratio=275 expansion=3631 required=1350565888 sha=ec5795044339a512\n", "")
    tamper("doc constant row altered", dc, "| `osReserveFloorBytes` | 1,073,741,824", "| `osReserveFloorBytes` | 1,073,741,825")
    tamper("doc tier row altered", dc, "| `standard` | 2–8 GiB（含兩端） | 3 GiB | 4 |", "| `standard` | 2–8 GiB（含兩端） | 3 GiB | 5 |")
    tamper("doc catalogue row altered", dc, "| 2,237,661,184 B |", "| 2,237,661,185 B |")
    tamper("doc region row altered", dc, "| `finland` | `finland` | `rovaniemi` | 否", "| `finland` | `finland` | `rovaniemi` | 是")
    tamper("doc test count wrong", dc, "`OfflineMapCacheBudgetTests` ", "`OfflineMapCacheBudgetTests` 1")
    tamper("doc forbidden word", dc, "## 1. 背景", "## 1. 背景 " + "/Us" + "ers/x")
    tamper("spec forbidden word", sp, "// MARK: - Regions", "// MARK: - Regions " + "@" + "claude")
    tamper("tests forbidden word", ts, "// MARK: - Helpers", "// MARK: - Helpers " + "reference_" + "snapshot")
    tamper("engine forbidden word", en, "// MARK: Tiers", "// MARK: Tiers " + "upd" + "ate/")
    tamper("audit forbidden word", AUDIT, "# MARK: - Parsing", "# MARK: - Parsing " + "site_archive_" + "clean")
    missing = dict(texts)
    missing[DOC] = None
    record("missing decision file", bool(check(missing)))

    # The model, beside the Swift tests' scenarios.
    spec = parse_spec(texts[SPEC] or "")
    model = Model(spec["constants"]) if all(k in spec["constants"] for k in PINNED) else None
    if model is None:
        record("model constants readable", False, "spec constants missing")
    else:
        gib, mib = 1_073_741_824, 1_048_576
        packs = {p["region"]: p for p in spec["packs"]}
        bundled = {name for name, flag in spec["bundled"].items() if flag}

        def rec(region, size, access, state="verified", save=False, pin=False):
            return {"region": region, "bytes": size * mib, "access": access, "state": state, "save": save, "pin": pin}

        record("tier boundaries", [model.classify(v) for v in (2 * gib - 1, 2 * gib, 8 * gib, 8 * gib + 1, -1)]
               == ["constrained", "standard", "standard", "generous", "constrained"])
        installed = [
            rec("taiwan", 640, 0), rec("jpKansai", 646, 3), rec("jpTokyo", 887, 1, save=True),
            rec("jpSanyo", 100, 9, "corrupted"), rec("jpNagoya", 50, 8, "partialDownload"),
            rec("hongKong", 312, 7, "staleSchema"), rec("fukuoka", 466, 0, "corrupted"), rec("finland", 207, 2),
        ]
        plan = model.plan(INT64_MAX, installed, "fukuoka", bundled, spec["raw"])
        record("eviction order", [c[0] for c in plan["candidates"]] == ["jpSanyo", "jpNagoya", "hongKong", "finland", "jpKansai"])
        record("eviction protections", plan["protected"] == ["fukuoka", "jpTokyo", "taiwan"])
        ties = [rec("jpKansai", 300, 4), rec("fukuoka", 300, 4), rec("hongKong", 300, 9)]
        record("eviction tie by raw value", [c[0] for c in model.plan(300 * mib, ties, None, bundled, spec["raw"])["candidates"]] == ["fukuoka"])
        record("eviction independent of input order",
               model.plan(1000 * mib, installed, None, bundled, spec["raw"]) == model.plan(1000 * mib, installed[::-1], None, bundled, spec["raw"]))
        pinned = [rec("fukuoka", 466, 1, save=True), rec("hongKong", 312, 2)]
        record("exact shortfall when all protected",
               model.admit(packs["finland"], pinned, {"free": gib + 100 * mib, "network": "wifi"}, spec, "hongKong")
               == ("blockInsufficientFreeSpace", 171_966_464))
        need = model.required_free(packs["fukuoka"])
        record("reserve floor boundary",
               model.admit(packs["fukuoka"], [], {"free": need - 1, "network": "wifi"}, spec) == ("blockInsufficientFreeSpace", 1)
               and model.admit(packs["fukuoka"], [], {"free": need, "network": "wifi"}, spec) == ("allowDownload",))
        record("cellular warning and offline block",
               model.admit(packs["fukuoka"], [], {"free": 10 * gib, "network": "cellular"}, spec) == ("warnCellularData", 127_926_272)
               and model.admit(packs["fukuoka"], [], {"free": 10 * gib, "network": "offline"}, spec) == ("blockOffline",))
        record("low power defers a large pack",
               model.admit(packs["jpTokyo"], [], {"free": 10 * gib, "network": "wifi", "lowPower": True}, spec) == ("deferUntilCharging",))
        limit = [rec("fukuoka", 100, 1, save=True), rec("jpSanyo", 100, 2, pin=True), rec("jpNagoya", 100, 3, pin=True), rec("hongKong", 100, 4)]
        record("region limit block",
               model.admit(packs["finland"], limit, {"free": 5 * gib, "network": "wifi"}, spec, "hongKong") == ("blockRegionLimitReached", 4))
        lru = [rec("jpKansai", 646, 5), rec("jpSanyo", 374, 9), rec("jpNagoya", 456, 7), rec("hongKong", 312, 8)]
        record("region limit removes the least recently used",
               model.admit(packs["jpTokyo"], lru, {"free": 5 * gib // 2, "network": "wifi"}, spec) == ("requireEvictionFirst", ("jpKansai",)))
        broken = [rec("finland", 60, 1, "corrupted")]
        record("corrupted copy counts as free space",
               model.admit(packs["finland"], broken, {"free": model.required_free(packs["finland"]) - 50 * mib, "network": "wifi"}, spec) == ("allowDownload",))
        bomb = dict(packs["finland"], layers=[(n, c, u * 10 if n == "buildingFootprints" else u) for n, c, u in packs["finland"]["layers"]])
        record("zip bomb layer rejected", model.admit(bomb, [], {"free": 10 * gib, "network": "wifi"}, spec) == ("rejectExpansionBomb",))
        overflow = dict(packs["finland"], uncompressed=INT64_MAX, compressed=1)
        record("overflow saturates to a bomb", any(Model.is_bomb(i) for i in model.validate(overflow, spec["required"], spec["runtime"])))
        record("app version format", model.validate(packs["finland"], spec["required"], spec["runtime"], version="1.0") == [("invalidMinAppVersion",)])

    passed = sum(1 for _, ok, _ in results if ok)
    for name, ok, detail in results:
        if not ok:
            print(f"FAIL {name}: {detail}")
    print(f"PASS {passed}/{len(results)}")
    return 0 if passed == len(results) else 1


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description="Decision 1525 audit")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true", help="check the five files against each other")
    group.add_argument("--selftest", action="store_true", help="tamper with copies and check every change is caught")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest(args.root)
    problems = check(read_texts(args.root))
    for problem in problems:
        print(f"- {problem}")
    print(f"差異 {len(problems)} 項。")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
