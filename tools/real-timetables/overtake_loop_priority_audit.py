#!/usr/bin/env python3
"""Independent audit tool for Decision 1545 (OVERTAKE-LOOP-PRIORITY-SPEC).

Parses `Sources/GamePresentation/OvertakeLoopPrioritySpec.swift`,
`Sources/GamePresentation/OvertakeLoopPriorityEngine.swift`,
`Tests/GamePresentationTests/OvertakeLoopPriorityTests.swift`, and
`docs/decisions/1545.md`, independently recomputes all 16 standard audit cases
with exact integer arithmetic, verifies the 64-bit FNV-1a digest, enforces
Swift 6 purity and zero-forbidden-word policies, and runs 20 mutation/invariant
checks under `--selftest`.

Usage (Python 3 standard library only):
  python3 tools/real-timetables/overtake_loop_priority_audit.py --check
  python3 tools/real-timetables/overtake_loop_priority_audit.py --selftest
  python3 tools/real-timetables/overtake_loop_priority_audit.py --pending
"""

from __future__ import annotations

import argparse
import copy
import pathlib
import re
import sys
from typing import Any

ROOT = pathlib.Path(__file__).resolve().parents[2]
PATHS = {
    "spec": "Sources/GamePresentation/OvertakeLoopPrioritySpec.swift",
    "engine": "Sources/GamePresentation/OvertakeLoopPriorityEngine.swift",
    "tests": "Tests/GamePresentationTests/OvertakeLoopPriorityTests.swift",
    "decision": "docs/decisions/1545.md",
    "tool": "tools/real-timetables/overtake_loop_priority_audit.py",
}

EXPECTED_HEADING = (
    "### 1545. 貨運／慢車待避優等列車（緩急接續）、逃げるか待避するか時間餘裕與側線防堵死優先權契約"
    "（OVERTAKE-LOOP-PRIORITY-SPEC）"
)
EXPECTED_FORMULA_VERSION = "overtake-loop-priority-v1"
PINNED_DIGEST = "8c7a68228f6825a9"

FNV_OFFSET_BASIS = 14695981039346656037
FNV_PRIME = 1099511628211

# Hex-encoded forbidden strings so this file itself contains zero literal hits.
FORBIDDEN_HEX = [
    "40636c61756465",
    "2f55736572732f",
    "636869656e6c696e796568",
    "7261696c7761792d6173736574732d70726976617465",
    "7261696c7761792d7265666572656e63652d70726976617465",
    "647565742d756c747261",
    "53776966745261696c4d6163",
    "7570646174652f",
    "7265666572656e63655f736e617073686f74",
    "7261696c2d7265666572656e6365",
    "736974655f617263686976655f636c65616e",
]
FORBIDDEN_WORDS = [bytes.fromhex(h).decode("utf-8") for h in FORBIDDEN_HEX]

BANNED_SWIFT_PATTERNS = [
    (
        "banned-import",
        re.compile(
            r"^\s*import\s+(SwiftUI|UIKit|AppKit|Metal|SpriteKit|SceneKit|GameCore)\b",
            re.MULTILINE,
        ),
    ),
    (
        "floating-point-type",
        re.compile(r"\b(Double|Float|CGFloat|Float32|Float64|Decimal)\b"),
    ),
    (
        "nondeterministic-api",
        re.compile(r"\bDate\(\)|\.random\b|\bSystemRandomNumberGenerator\b"),
    ),
]


class SwiftEnum(str):
    """Represents a Swift `.case` enum literal."""


class SwiftLiteralError(Exception):
    pass


class SwiftLiteralParser:
    """Minimal deterministic parser for Swift value literals in Spec registries."""

    def __init__(self, text: str, pos: int) -> None:
        self.text = text
        self.pos = pos

    def skip(self) -> None:
        n = len(self.text)
        while self.pos < n:
            ch = self.text[self.pos]
            if ch.isspace():
                self.pos += 1
            elif self.text.startswith("//", self.pos):
                end = self.text.find("\n", self.pos)
                self.pos = n if end < 0 else end + 1
            else:
                break

    def peek(self) -> str:
        self.skip()
        if self.pos >= len(self.text):
            raise SwiftLiteralError("unexpected EOF")
        return self.text[self.pos]

    def expect(self, char: str) -> None:
        if self.peek() != char:
            snippet = self.text[self.pos : self.pos + 24]
            raise SwiftLiteralError(f"expected {char!r} at {self.pos}, saw {snippet!r}")
        self.pos += 1

    def parse_value(self) -> Any:
        ch = self.peek()
        if ch == '"':
            return self.parse_string()
        if ch == "[":
            return self.parse_array()
        if ch == ".":
            self.pos += 1
            return SwiftEnum(self.parse_identifier())
        if ch == "-" or ch.isdigit():
            m = re.compile(r"-?\d[\d_]*").match(self.text, self.pos)
            if not m:
                raise SwiftLiteralError(f"invalid integer at {self.pos}")
            self.pos = m.end()
            return int(m.group(0).replace("_", ""))
        ident = self.parse_identifier()
        if ident == "true":
            return True
        if ident == "false":
            return False
        if ident == "nil":
            return None
        return self.parse_call(ident)

    def parse_identifier(self) -> str:
        self.skip()
        m = re.compile(r"[A-Za-z_][A-Za-z0-9_]*").match(self.text, self.pos)
        if not m:
            raise SwiftLiteralError(f"expected identifier at {self.pos}")
        self.pos = m.end()
        return m.group(0)

    def parse_string(self) -> str:
        self.expect('"')
        out: list[str] = []
        while self.pos < len(self.text) and self.text[self.pos] != '"':
            if self.text[self.pos] == "\\":
                self.pos += 1
                esc = self.text[self.pos]
                if esc == "n":
                    out.append("\n")
                elif esc == "t":
                    out.append("\t")
                else:
                    out.append(esc)
                self.pos += 1
            else:
                out.append(self.text[self.pos])
                self.pos += 1
        self.expect('"')
        return "".join(out)

    def parse_array(self) -> list[Any]:
        self.expect("[")
        items: list[Any] = []
        while self.peek() != "]":
            items.append(self.parse_value())
            if self.peek() == ",":
                self.pos += 1
        self.expect("]")
        return items

    def parse_call(self, name: str) -> dict[str, Any]:
        self.expect("(")
        fields: dict[str, Any] = {"__type__": name}
        while self.peek() != ")":
            label = self.parse_identifier()
            self.expect(":")
            if label in fields:
                raise SwiftLiteralError(f"duplicate argument {label} in {name}")
            fields[label] = self.parse_value()
            if self.peek() == ",":
                self.pos += 1
        self.expect(")")
        return fields


def parse_static_array(text: str, name: str, element_type: str) -> list[dict[str, Any]]:
    pattern = rf"public\s+static\s+let\s+{re.escape(name)}\s*:\s*\[{re.escape(element_type)}\]\s*=\s*(\[)"
    m = re.search(pattern, text)
    if not m:
        raise SwiftLiteralError(f"static let {name}: [{element_type}] not found")
    return SwiftLiteralParser(text, m.start(1)).parse_value()


def parse_static_int(text: str, name: str) -> int:
    pattern = rf"public\s+static\s+let\s+{re.escape(name)}\s*:\s*Int\s*=\s*(-?\d[\d_]*)"
    m = re.search(pattern, text)
    if not m:
        raise SwiftLiteralError(f"static let {name}: Int not found")
    return int(m.group(1).replace("_", ""))


def parse_static_string(text: str, name: str) -> str:
    pattern = rf'public\s+static\s+let\s+{re.escape(name)}\s*:\s*String\s*=\s*"([^"]+)"'
    m = re.search(pattern, text)
    if not m:
        raise SwiftLiteralError(f"static let {name}: String not found")
    return m.group(1)


def parse_spec(spec_text: str) -> dict[str, Any]:
    const_names = [
        "decisionNumber",
        "metersPerKilometer",
        "secondsPerHour",
        "permilleDenominator",
        "doubleIslandMinTracks",
        "sidingLengthOverflowToleranceM",
        "defaultPassAheadMarginSec",
        "refugeSwitchClearanceSec",
        "timedTransferWindowSec",
        "refugeReentryHeadwaySec",
        "heavyFreightMinClimbGradePermille",
        "heavyFreightMinClimbLengthM",
        "heavyFreightClimbPriorityBonusSec",
        "minEmergencyMainTracks",
        "pocketSidingLockoutThresholdPermille",
        "maxUpstreamHoldSec",
    ]
    constants = {name: parse_static_int(spec_text, name) for name in const_names}
    return {
        "formulaVersion": parse_static_string(spec_text, "formulaVersion"),
        "constants": constants,
        "assumptions": parse_static_array(spec_text, "pendingAssumptions", "OvertakeAssumption"),
        "scenarios": parse_static_array(spec_text, "standardScenarios", "OvertakeScenarioDescriptor"),
        "cases": parse_static_array(spec_text, "standardAuditCases", "OvertakeAuditCase"),
    }


# ---------------------------------------------------------------------------
# Independent Pure Integer Reference Engine
# ---------------------------------------------------------------------------


def fnv1a64_hex(text: str) -> str:
    h = FNV_OFFSET_BASIS
    for byte in text.encode("utf-8"):
        h ^= byte
        h = (h * FNV_PRIME) & 0xFFFFFFFFFFFFFFFF
    return f"{h:016x}"


def derived_run_time_sec(distance_m: int, speed_kmh: int, consts: dict[str, int]) -> int:
    num = distance_m * consts["secondsPerHour"]
    den = speed_kmh * consts["metersPerKilometer"]
    return (num + den - 1) // den


def siding_occupancy_permille(station: dict[str, Any], consts: dict[str, int]) -> int:
    if station["sidingTracks"] <= 0:
        return consts["permilleDenominator"]
    return (station["occupiedSidingTracks"] * consts["permilleDenominator"]) // station["sidingTracks"]


def is_valid_station_topology(station: dict[str, Any]) -> bool:
    if station["totalTracks"] <= 0:
        return False
    if station["mainTracks"] <= 0:
        return False
    if station["sidingTracks"] < 0:
        return False
    if station["mainTracks"] + station["sidingTracks"] != station["totalTracks"]:
        return False
    if not (0 <= station["occupiedMainTracks"] <= station["mainTracks"]):
        return False
    if not (0 <= station["occupiedSidingTracks"] <= station["sidingTracks"]):
        return False
    if station["sidingEffectiveLengthM"] < 0:
        return False
    if station["sidingTracks"] == 0 and station["sidingEffectiveLengthM"] > 0:
        return False
    return True


def can_station_accept_siding_refuge(
    station: dict[str, Any], train_length_m: int, consts: dict[str, int]
) -> bool:
    free_main = station["mainTracks"] - station["occupiedMainTracks"]
    if free_main < consts["minEmergencyMainTracks"]:
        return False
    if station["sidingTracks"] <= 0:
        return False
    if siding_occupancy_permille(station, consts) >= consts["pocketSidingLockoutThresholdPermille"]:
        return False
    return train_length_m <= station["sidingEffectiveLengthM"]


def first_validation_failure(inp: dict[str, Any]) -> str | None:
    if inp["slowTrainLengthM"] <= 0:
        return "invalidTrainLength"
    if inp["distanceToNextRefugeM"] <= 0:
        return "invalidDistance"
    if (
        inp["slowRunToNextRefugeSec"] < 0
        or inp["expressRunToNextRefugeSec"] < 0
        or inp["slowAvgSpeedKmh"] <= 0
        or inp["expressAvgSpeedKmh"] <= 0
    ):
        return "invalidSpeedOrRunTime"
    if (
        inp["minHeadwaySec"] <= 0
        or inp["passAheadMarginSec"] < 0
        or inp["switchClearanceSec"] < 0
        or inp["slowScheduledDwellSec"] < 0
        or inp["expressDwellAtCurrentStationSec"] < 0
    ):
        return "invalidTimingParameter"
    if inp["climbGradePermille"] < 0 or inp["climbLengthM"] < 0:
        return "invalidGradeParameter"
    if not is_valid_station_topology(inp["currentStation"]):
        return "invalidStationTopology"
    if inp["nextRefugeStation"] is not None and not is_valid_station_topology(inp["nextRefugeStation"]):
        return "invalidStationTopology"
    return None


def evaluate_input(inp: dict[str, Any], consts: dict[str, int]) -> dict[str, Any]:
    val_err = first_validation_failure(inp)
    if val_err is not None:
        return {
            "statusCode": "rejectedInvalidInput",
            "selectedAction": "rejectInput",
            "slowExtraHoldSec": 0,
            "expressClearMarginSec": 0,
            "flags": [val_err],
        }

    slow_run = (
        inp["slowRunToNextRefugeSec"]
        if inp["slowRunToNextRefugeSec"] > 0
        else derived_run_time_sec(inp["distanceToNextRefugeM"], inp["slowAvgSpeedKmh"], consts)
    )
    express_run = (
        inp["expressRunToNextRefugeSec"]
        if inp["expressRunToNextRefugeSec"] > 0
        else derived_run_time_sec(inp["distanceToNextRefugeM"], inp["expressAvgSpeedKmh"], consts)
    )

    express_dep_offset = inp["currentLeadSec"] + inp["expressDwellAtCurrentStationSec"]
    catch_up_loss = slow_run - express_run
    margin = express_dep_offset - catch_up_loss - inp["minHeadwaySec"] - inp["switchClearanceSec"]

    flags: list[str] = []

    climb_bonus = (
        str(inp["slowTrainClass"]) == "freightHeavy"
        and inp["climbGradePermille"] >= consts["heavyFreightMinClimbGradePermille"]
        and inp["climbLengthM"] >= consts["heavyFreightMinClimbLengthM"]
    )
    if climb_bonus:
        flags.append("heavyFreightClimbPriorityApplied")
    effective_threshold = (
        max(0, inp["passAheadMarginSec"] - consts["heavyFreightClimbPriorityBonusSec"])
        if climb_bonus
        else inp["passAheadMarginSec"]
    )
    can_escape = margin >= effective_threshold and margin >= 0

    current = inp["currentStation"]
    current_free_main = current["mainTracks"] - current["occupiedMainTracks"]
    if current_free_main < consts["minEmergencyMainTracks"]:
        flags.append("emergencyMainTrackViolated")
        return {
            "statusCode": "rejectedNoEmergencyMainTrack",
            "selectedAction": "holdAtUpstreamStation",
            "slowExtraHoldSec": 0,
            "expressClearMarginSec": margin,
            "flags": flags,
        }

    current_has_siding = current["sidingTracks"] > 0
    current_occ = siding_occupancy_permille(current, consts)
    current_siding_full = (not current_has_siding) or (
        current_occ >= consts["pocketSidingLockoutThresholdPermille"]
    )
    current_fits_length = current_has_siding and (inp["slowTrainLengthM"] <= current["sidingEffectiveLengthM"])
    is_freight = str(inp["slowTrainClass"]) in ("freightLight", "freightHeavy")
    current_can_timed_transfer = (
        current["isDoubleIslandPlatform"]
        and current["totalTracks"] >= consts["doubleIslandMinTracks"]
        and inp["expressStopsAtCurrentStation"]
        and (not is_freight)
        and inp["currentLeadSec"] >= 0
    )

    baseline_hold = max(0, express_dep_offset) + consts["refugeReentryHeadwaySec"]

    if (
        inp["requestTimedTransfer"]
        and current_has_siding
        and current_fits_length
        and (not current_siding_full)
        and current_can_timed_transfer
    ):
        transfer_ready = inp["currentLeadSec"] + consts["timedTransferWindowSec"]
        hold_sec = max(transfer_ready, baseline_hold)
        flags.append("crossPlatformTransferGuaranteed")
        if hold_sec > consts["maxUpstreamHoldSec"]:
            flags.append("excessiveHoldWarning")
        return {
            "statusCode": "okTimedTransferRefuge",
            "selectedAction": "timedTransferRefuge",
            "slowExtraHoldSec": hold_sec,
            "expressClearMarginSec": margin,
            "flags": flags,
        }

    if can_escape:
        if inp["requestTimedTransfer"]:
            if not current_can_timed_transfer:
                flags.append("timedTransferBroken")
            if not current_has_siding:
                flags.append("noSidingAvailable")
            else:
                if not current_fits_length:
                    flags.append("sidingLengthExceeded")
                if current_siding_full:
                    flags.append("sidingFullLockout")
                    if current["isPocketSiding"]:
                        flags.append("pocketSidingBlocked")
        return {
            "statusCode": "okEscapeAhead",
            "selectedAction": "escapeToNextRefuge",
            "slowExtraHoldSec": 0,
            "expressClearMarginSec": margin,
            "flags": flags,
        }

    if current_has_siding and current_fits_length and (not current_siding_full):
        if inp["requestTimedTransfer"]:
            flags.append("timedTransferBroken")
            if baseline_hold > consts["maxUpstreamHoldSec"]:
                flags.append("excessiveHoldWarning")
            return {
                "statusCode": "degradedTransferBrokenToPassRefuge",
                "selectedAction": "passThroughRefuge",
                "slowExtraHoldSec": baseline_hold,
                "expressClearMarginSec": margin,
                "flags": flags,
            }
        if baseline_hold > consts["maxUpstreamHoldSec"]:
            flags.append("excessiveHoldWarning")
        return {
            "statusCode": "okPassThroughRefuge",
            "selectedAction": "passThroughRefuge",
            "slowExtraHoldSec": baseline_hold,
            "expressClearMarginSec": margin,
            "flags": flags,
        }

    if current_has_siding and (not current_fits_length):
        if inp["requestTimedTransfer"]:
            flags.append("timedTransferBroken")
        flags.append("sidingLengthExceeded")
        if current_siding_full:
            flags.append("sidingFullLockout")
            if current["isPocketSiding"]:
                flags.append("pocketSidingBlocked")
        nxt = inp["nextRefugeStation"]
        if nxt is not None and can_station_accept_siding_refuge(nxt, inp["slowTrainLengthM"], consts):
            flags.append("skipShortSidingToFarStation")
            if margin < 0:
                flags.append("expressCautionedBehindFreight")
            return {
                "statusCode": "okSkipShortSidingToNext",
                "selectedAction": "skipToNextLongSiding",
                "slowExtraHoldSec": 0,
                "expressClearMarginSec": margin,
                "flags": flags,
            }
        if baseline_hold > consts["maxUpstreamHoldSec"]:
            flags.append("excessiveHoldWarning")
        return {
            "statusCode": "rejectedAllSidingsExceededLength",
            "selectedAction": "holdAtUpstreamStation",
            "slowExtraHoldSec": baseline_hold,
            "expressClearMarginSec": margin,
            "flags": flags,
        }

    if inp["requestTimedTransfer"]:
        flags.append("timedTransferBroken")
    if not current_has_siding:
        flags.append("noSidingAvailable")
    else:
        flags.append("sidingFullLockout")
        if current["isPocketSiding"]:
            flags.append("pocketSidingBlocked")
    if baseline_hold > consts["maxUpstreamHoldSec"]:
        flags.append("excessiveHoldWarning")
    return {
        "statusCode": "okUpstreamHoldDeadlockGuard",
        "selectedAction": "holdAtUpstreamStation",
        "slowExtraHoldSec": baseline_hold,
        "expressClearMarginSec": margin,
        "flags": flags,
    }


def canonical_summary(res: dict[str, Any]) -> str:
    rendered_flags = ",".join(res["flags"]) if res["flags"] else "none"
    return (
        f"status={res['statusCode']}"
        f"|action={res['selectedAction']}"
        f"|hold={res['slowExtraHoldSec']}"
        f"|margin={res['expressClearMarginSec']}"
        f"|flags={rendered_flags}"
    )


# ---------------------------------------------------------------------------
# Whole-Contract Audit Checks
# ---------------------------------------------------------------------------


def load_texts(root: pathlib.Path = ROOT) -> dict[str, str]:
    texts: dict[str, str] = {}
    for key, rel in PATHS.items():
        path = root / rel
        if not path.is_file():
            raise FileNotFoundError(f"missing required file: {rel}")
        texts[key] = path.read_text(encoding="utf-8")
    return texts


def run_audit_on_texts(texts: dict[str, str]) -> list[str]:
    errors: list[str] = []

    # 1. Privacy / forbidden words scan across all 5 files
    for key, text in texts.items():
        for word in FORBIDDEN_WORDS:
            if word in text:
                errors.append(f"forbidden-word in {PATHS[key]}: length={len(word)}")

    # 2. Swift 6 purity & determinism checks on Spec and Engine
    for key in ("spec", "engine"):
        for rule_name, regex in BANNED_SWIFT_PATTERNS:
            if regex.search(texts[key]):
                errors.append(f"{rule_name} violation in {PATHS[key]}")

    # 3. Parse Swift Spec
    try:
        parsed = parse_spec(texts["spec"])
    except SwiftLiteralError as exc:
        return errors + [f"spec-parse-error: {exc}"]

    consts = parsed["constants"]
    if consts["decisionNumber"] != 1545:
        errors.append(f"decisionNumber != 1545: {consts['decisionNumber']}")
    if parsed["formulaVersion"] != EXPECTED_FORMULA_VERSION:
        errors.append(f"formulaVersion mismatch: {parsed['formulaVersion']}")

    # 4. Validate assumptions match static constants and provenance tags
    assumptions = parsed["assumptions"]
    assumption_ids = [a["id"] for a in assumptions]
    if len(assumption_ids) != len(set(assumption_ids)):
        errors.append("duplicate assumption id")

    exact_count = sum(1 for a in assumptions if str(a["provenance"]) == "exactMath")
    default_count = sum(1 for a in assumptions if str(a["provenance"]) == "gameDefault")
    if exact_count < 5:
        errors.append(f"too few exactMath assumptions: {exact_count}")
    if default_count < 10:
        errors.append(f"too few gameDefault assumptions: {default_count}")

    for a in assumptions:
        name = a["name"]
        if name not in consts:
            errors.append(f"assumption {a['id']} references unknown constant {name}")
        elif consts[name] != a["value"]:
            errors.append(f"assumption {a['id']} value {a['value']} != constant {name} ({consts[name]})")

    required_default_ids = {
        "default.timedTransferWindowSec",
        "default.heavyFreightClimbPriorityBonusSec",
        "default.pocketSidingLockoutThresholdPermille",
        "default.minEmergencyMainTracks",
        "default.passAheadMarginSec",
    }
    present_default_ids = {a["id"] for a in assumptions if str(a["provenance"]) == "gameDefault"}
    missing_defaults = sorted(required_default_ids - present_default_ids)
    if missing_defaults:
        errors.append(f"missing required gameDefault assumptions: {missing_defaults}")

    # 5. Validate 12 scenarios and 16 cases structure
    scenarios = parsed["scenarios"]
    cases = parsed["cases"]
    if len(scenarios) != 12:
        errors.append(f"expected 12 standardScenarios, found {len(scenarios)}")
    if len(cases) != 16:
        errors.append(f"expected 16 standardAuditCases, found {len(cases)}")

    scenario_ids = [s["id"] for s in scenarios]
    if len(scenario_ids) != len(set(scenario_ids)):
        errors.append("duplicate scenario id")
    case_ids = [c["id"] for c in cases]
    if len(case_ids) != len(set(case_ids)):
        errors.append("duplicate audit case id")

    mapped_case_ids = [cid for s in scenarios for cid in s["caseIDs"]]
    if set(mapped_case_ids) != set(case_ids) or len(mapped_case_ids) != len(case_ids):
        errors.append("scenario caseIDs do not form an exact partition of standardAuditCases")

    # 6. Independent integer recomputation of all 16 audit cases
    summary_lines: list[str] = []
    for case in cases:
        cid = case["id"]
        if cid != case["input"]["caseID"]:
            errors.append(f"case {cid} input.caseID mismatch: {case['input']['caseID']}")
        if case["scenarioID"] not in scenario_ids:
            errors.append(f"case {cid} unknown scenarioID: {case['scenarioID']}")
        recomputed = canonical_summary(evaluate_input(case["input"], consts))
        if recomputed != case["expectedSummary"]:
            errors.append(
                f"case {cid} mismatch: expected={case['expectedSummary']} actual={recomputed}"
            )
        summary_lines.append(f"{cid}:{recomputed}")

    digest = fnv1a64_hex("\n".join(summary_lines))
    if digest != PINNED_DIGEST:
        errors.append(f"digest mismatch: expected={PINNED_DIGEST} actual={digest}")

    # 7. Decision doc (docs/decisions/1545.md) cross-checks
    doc = texts["decision"]
    first_line = doc.splitlines()[0] if doc.splitlines() else ""
    if first_line != EXPECTED_HEADING:
        errors.append(f"decision heading mismatch: {first_line!r}")

    for parallel_id in ("1531", "1534", "1536"):
        if parallel_id not in doc:
            errors.append(f"decision doc missing boundary comparison for parallel decision {parallel_id}")

    if PINNED_DIGEST not in doc:
        errors.append(f"decision doc missing pinned digest {PINNED_DIGEST}")

    for a in assumptions:
        if f"`{a['id']}`" not in doc:
            errors.append(f"decision doc missing assumption id {a['id']}")

    for case in cases:
        escaped_summary = case["expectedSummary"].replace("|", r"\|")
        if escaped_summary not in doc and case["expectedSummary"] not in doc:
            errors.append(f"decision doc missing expected summary for {case['id']}")

    # 8. Test file pinned digest cross-check
    if PINNED_DIGEST not in texts["tests"]:
        errors.append(f"test file missing pinned digest {PINNED_DIGEST}")

    return errors


# ---------------------------------------------------------------------------
# Selftest: 20 Mutation & Engine Invariant Checks
# ---------------------------------------------------------------------------


def run_selftest() -> int:
    base_texts = load_texts()
    baseline_errors = run_audit_on_texts(base_texts)
    if baseline_errors:
        print("SELFTEST ABORT: baseline --check failed:", baseline_errors, file=sys.stderr)
        return 1

    parsed = parse_spec(base_texts["spec"])
    consts = parsed["constants"]
    case_by_id = {c["id"]: c for c in parsed["cases"]}

    checks: list[tuple[str, bool, str]] = []

    def expect_caught(name: str, mutated_texts: dict[str, str]) -> None:
        errs = run_audit_on_texts(mutated_texts)
        checks.append((name, len(errs) > 0, errs[0] if errs else "NOT CAUGHT"))

    def expect_invariant(name: str, condition: bool, detail: str) -> None:
        checks.append((name, condition, detail))

    # --- Tamper / Mutation Checks (12 checks) ---

    # M01: tamper C01 expectedSummary hold time
    t = dict(base_texts)
    t["spec"] = t["spec"].replace("hold=145|margin=-215", "hold=144|margin=-215", 1)
    expect_caught("M01-tamper-case-expected-summary", t)

    # M02: tamper decision heading
    t = dict(base_texts)
    t["decision"] = t["decision"].replace("### 1545.", "### 1544.", 1)
    expect_caught("M02-tamper-decision-heading", t)

    # M03: introduce floating point type in Engine
    t = dict(base_texts)
    t["engine"] = t["engine"] + "\n// Double\n"
    expect_caught("M03-banned-floating-point-in-engine", t)

    # M04: introduce SwiftUI import in Spec
    t = dict(base_texts)
    t["spec"] = "import SwiftUI\n" + t["spec"]
    expect_caught("M04-banned-swiftui-import-in-spec", t)

    # M05: introduce nondeterministic Date() in Engine
    t = dict(base_texts)
    t["engine"] = t["engine"] + "\n// Date()\n"
    expect_caught("M05-banned-date-in-engine", t)

    # M06: inject forbidden privacy token into decision doc
    t = dict(base_texts)
    t["decision"] = t["decision"] + "\n" + FORBIDDEN_WORDS[0] + "\n"
    expect_caught("M06-forbidden-privacy-word", t)

    # M07: drift constant timedTransferWindowSec vs assumption table
    t = dict(base_texts)
    t["spec"] = t["spec"].replace(
        "public static let timedTransferWindowSec: Int = 90",
        "public static let timedTransferWindowSec: Int = 95",
        1,
    )
    expect_caught("M07-constant-vs-assumption-drift", t)

    # M08: tamper pinned digest in decision doc
    t = dict(base_texts)
    t["decision"] = t["decision"].replace(PINNED_DIGEST, "0000000000000000")
    expect_caught("M08-tamper-doc-digest", t)

    # M09: tamper pinned digest in tests
    t = dict(base_texts)
    t["tests"] = t["tests"].replace(PINNED_DIGEST, "ffffffffffffffff")
    expect_caught("M09-tamper-test-digest", t)

    # M10: remove parallel decision 1536 boundary note from doc
    t = dict(base_texts)
    t["decision"] = t["decision"].replace("1536", "0000")
    expect_caught("M10-missing-parallel-1536-boundary", t)

    # M11: remove one scenario from standardScenarios
    t = dict(base_texts)
    t["spec"] = re.sub(
        r'OvertakeScenarioDescriptor\(\s*id:\s*"S12".*?\),',
        "",
        t["spec"],
        count=1,
        flags=re.S,
    )
    expect_caught("M11-missing-scenario-S12", t)

    # M12: change provenance of timedTransferWindowSec from gameDefault to exactMath
    t = dict(base_texts)
    t["spec"] = t["spec"].replace(
        'name: "timedTransferWindowSec",\n            value: 90,\n            unit: "s",\n            provenance: .gameDefault,',
        'name: "timedTransferWindowSec",\n            value: 90,\n            unit: "s",\n            provenance: .exactMath,',
        1,
    )
    expect_caught("M12-required-gameDefault-reclassified", t)

    # --- Direct Integer Engine Invariants (8 checks; total = 20 checks) ---

    # I13: passAheadMargin exact threshold monotonicity (44 -> refuge, 45 -> escape)
    inp44 = copy.deepcopy(case_by_id["C04"]["input"])
    inp44["currentLeadSec"] = 374
    inp45 = copy.deepcopy(case_by_id["C04"]["input"])
    inp45["currentLeadSec"] = 375
    r44 = evaluate_input(inp44, consts)
    r45 = evaluate_input(inp45, consts)
    expect_invariant(
        "I13-passAhead-exact-boundary",
        r44["statusCode"] == "okPassThroughRefuge" and r45["statusCode"] == "okEscapeAhead",
        f"44->{r44['statusCode']} 45->{r45['statusCode']}",
    )

    # I14: heavy freight climb bonus never overrides negative margin
    inp_neg = copy.deepcopy(case_by_id["C10"]["input"])
    inp_neg["currentLeadSec"] = 379  # margin = -1
    inp_neg["passAheadMarginSec"] = 20
    r_neg = evaluate_input(inp_neg, consts)
    expect_invariant(
        "I14-climb-bonus-respects-nonnegative-margin",
        r_neg["statusCode"] == "okPassThroughRefuge" and r_neg["expressClearMarginSec"] == -1,
        f"status={r_neg['statusCode']} margin={r_neg['expressClearMarginSec']}",
    )

    # I15: freight length exact fit (260 <= 260) vs 1 m overflow (261 > 260)
    inp_fit = copy.deepcopy(case_by_id["C08"]["input"])
    inp_fit["slowTrainLengthM"] = 260
    inp_over = copy.deepcopy(case_by_id["C08"]["input"])
    inp_over["slowTrainLengthM"] = 261
    r_fit = evaluate_input(inp_fit, consts)
    r_over = evaluate_input(inp_over, consts)
    expect_invariant(
        "I15-siding-length-exact-inequality",
        r_fit["statusCode"] == "okPassThroughRefuge" and r_over["statusCode"] == "okSkipShortSidingToNext",
        f"260->{r_fit['statusCode']} 261->{r_over['statusCode']}",
    )

    # I16: double-island 4-track timed transfer requires express stop
    inp_nonstop = copy.deepcopy(case_by_id["C07"]["input"])
    inp_nonstop["expressStopsAtCurrentStation"] = False
    inp_nonstop["expressDwellAtCurrentStationSec"] = 0
    r_ns = evaluate_input(inp_nonstop, consts)
    expect_invariant(
        "I16-timed-transfer-requires-express-stop",
        r_ns["statusCode"] == "degradedTransferBrokenToPassRefuge" and "timedTransferBroken" in r_ns["flags"],
        f"status={r_ns['statusCode']} flags={r_ns['flags']}",
    )

    # I17: pocket siding 1/2 (500 permille) accepts, 2/2 (1000 permille) locks out
    inp_half = copy.deepcopy(case_by_id["C12"]["input"])
    inp_half["currentStation"]["occupiedSidingTracks"] = 1
    r_half = evaluate_input(inp_half, consts)
    r_full = evaluate_input(case_by_id["C12"]["input"], consts)
    expect_invariant(
        "I17-pocket-siding-lockout-threshold",
        r_half["statusCode"] == "okPassThroughRefuge" and r_full["statusCode"] == "okUpstreamHoldDeadlockGuard",
        f"half->{r_half['statusCode']} full->{r_full['statusCode']}",
    )

    # I18: emergency main track guard rejects 0 free main tracks
    r_emg = evaluate_input(case_by_id["C14"]["input"], consts)
    expect_invariant(
        "I18-emergency-main-track-guard",
        r_emg["statusCode"] == "rejectedNoEmergencyMainTrack" and "emergencyMainTrackViolated" in r_emg["flags"],
        f"status={r_emg['statusCode']} flags={r_emg['flags']}",
    )

    # I19: exact integer ceiling runtime formula (1001 m at 100 km/h -> 37 s)
    c1 = derived_run_time_sec(1000, 100, consts)
    c2 = derived_run_time_sec(1001, 100, consts)
    expect_invariant(
        "I19-exact-ceiling-runtime",
        c1 == 36 and c2 == 37,
        f"1000m->{c1}s 1001m->{c2}s",
    )

    # I20: excessiveHoldWarning triggers strictly above maxUpstreamHoldSec (600 s)
    inp_600 = copy.deepcopy(case_by_id["C12"]["input"])
    inp_600["distanceToNextRefugeM"] = 18000
    inp_600["slowRunToNextRefugeSec"] = 1200
    inp_600["expressRunToNextRefugeSec"] = 600
    inp_600["currentLeadSec"] = 540  # margin = -210, hold = 540 + 60 = 600
    inp_601 = copy.deepcopy(inp_600)
    inp_601["currentLeadSec"] = 541  # margin = -209, hold = 541 + 60 = 601
    r600 = evaluate_input(inp_600, consts)
    r601 = evaluate_input(inp_601, consts)
    expect_invariant(
        "I20-excessive-hold-warning-boundary",
        (r600["statusCode"] == "okUpstreamHoldDeadlockGuard")
        and ("excessiveHoldWarning" not in r600["flags"])
        and (r601["statusCode"] == "okUpstreamHoldDeadlockGuard")
        and ("excessiveHoldWarning" in r601["flags"]),
        f"600->{r600['flags']} 601->{r601['flags']}",
    )

    failed = [c for c in checks if not c[1]]
    for name, ok, detail in checks:
        status = "PASS" if ok else "FAIL"
        print(f"[{status}] {name}: {detail}")
    print(f"SELFTEST SUMMARY: {len(checks) - len(failed)}/{len(checks)} passed")
    return 0 if not failed else 1


def run_pending() -> int:
    texts = load_texts()
    parsed = parse_spec(texts["spec"])
    pending = [a for a in parsed["assumptions"] if str(a["provenance"]) == "gameDefault"]
    print(f"Decision 1545 pending gameDefault assumptions ({len(pending)} items):")
    for item in pending:
        print(f"- {item['id']} ({item['name']} = {item['value']} {item['unit']}): {item['rationale']}")
    return 0


def run_check() -> int:
    texts = load_texts()
    errors = run_audit_on_texts(texts)
    if errors:
        print(f"AUDIT FAILED ({len(errors)} errors):", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1
    parsed = parse_spec(texts["spec"])
    pending_count = sum(1 for a in parsed["assumptions"] if str(a["provenance"]) == "gameDefault")
    print(
        f"Decision 1545 audit OK: "
        f"{len(parsed['scenarios'])} scenarios, "
        f"{len(parsed['cases'])} cases, "
        f"{pending_count} pending gameDefault, "
        f"digest={PINNED_DIGEST}"
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Decision 1545 overtake loop priority audit")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="Run full contract and recomputation audit")
    group.add_argument("--selftest", action="store_true", help="Run 20 mutation & invariant self-tests")
    group.add_argument("--pending", action="store_true", help="List all gameDefault assumptions")
    args = parser.parse_args(argv)

    if args.selftest:
        return run_selftest()
    if args.pending:
        return run_pending()
    return run_check()


if __name__ == "__main__":
    raise SystemExit(main())
