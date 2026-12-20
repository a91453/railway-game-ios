#!/usr/bin/env python3
"""Decision 1569 (aligned by Decision 1649 / IAP-0b): audit of the StoreKit 2
family sharing, local/Keychain free-pick sync and IAP-0 option 4A revocation
preservation contract.

Reads Sources/GamePresentation/AppStoreStoreKitFamilyRevocationSpec.swift,
Sources/GamePresentation/AppStoreStoreKitFamilyRevocationEngine.swift and
docs/decisions/1649.md, recomputes the sixteen standard cases with the same
integer and set rules (an independent Python copy of the engine), and checks
them verbatim against the Swift registry, its FNV-1a 64 pin and the decision.

  --check     the contract (exit 1 on any finding)
  --selftest  the script's own tests and its tamper tests (every tamper must be caught)
  --pending   the exactMath, ownerDecided and gameDefault values

Standard library only.
"""

from __future__ import annotations

import argparse
from hashlib import sha256
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from audit_hygiene import FORBIDDEN, TEST_DIGESTS, contains_forbidden

SPEC_PATH = ROOT / "Sources/GamePresentation/AppStoreStoreKitFamilyRevocationSpec.swift"
ENGINE_PATH = ROOT / "Sources/GamePresentation/AppStoreStoreKitFamilyRevocationEngine.swift"
DOC_PATH = ROOT / "docs/decisions/1649.md"

HEADING = (
    "### 1649. App Store 1.0 內購規格定案對齊：單一全地圖解鎖、四選一實景區、4A 存檔保護與五層首區回推"
    "（IAP-0b）"
)
REGIONS = ["taiwan", "hongKong", "kyushuYamaguchi", "kansai"]
# Enum order is the origin hierarchy: the first origin that grants a region is the one shown.
ORIGINS = ["bundleAllRegions", "familyShared", "promoOrTestFlight", "freeStarterPick"]
PAID = {"bundleAllRegions"}
REASONS = ["refunded", "familySharingExited", "entitlementExpired"]
REJECTIONS = [
    "emptyTransactionID", "emptyAccountToken", "negativeTimestamp", "verifiedBeforePurchase", "scopeMismatch",
    "conflictingDuplicate", "unknownTransaction", "revocationBeforePurchase",
]
STATUSES = ["playable", "existingSavePlayableNewGameLocked", "locked"]
PICK_VERDICTS = ["winner", "released", "concurrentLost", "lateDuplicate"]
ASK_STATES = ["awaitingParent", "approved", "expired"]
PURCHASE_GATES = ["allowed", "alreadyEntitled", "awaitingParentBlocked", "singleRegionPackNotOffered"]
PICK_GATES = ["allowed", "alreadyEntitled", "refundedRegionNotEligible", "slotLocked"]
OUTCOMES = ["success", "pending", "userCancelled", "failed"]
NOTICES = {"success": ("unlocked", 0), "pending": ("awaitingParentApproval", 0),
           "userCancelled": ("none", 0), "failed": ("retryLater", 1)}
NOTICE_CASES = ["unlocked", "awaitingParentApproval", "none", "retryLater"]
VALUE_BASES = ["exactMath", "ownerDecided", "gameDefault"]
ENUMS = {
    "StoreKitFamilyRevocationRegion": REGIONS,
    "StoreKitFamilyRevocationOrigin": ORIGINS,
    "StoreKitFamilyRevocationReason": REASONS,
    "StoreKitFamilyRevocationRejection": REJECTIONS,
    "StoreKitFamilyRevocationRegionStatus": STATUSES,
    "StoreKitFamilyRevocationPickVerdict": PICK_VERDICTS,
    "StoreKitFamilyRevocationAskState": ASK_STATES,
    "StoreKitFamilyRevocationPurchaseGate": PURCHASE_GATES,
    "StoreKitFamilyRevocationPickGate": PICK_GATES,
    "StoreKitFamilyRevocationPurchaseOutcome": OUTCOMES,
    "StoreKitFamilyRevocationNotice": NOTICE_CASES,
    "StoreKitFamilyRevocationValueBasis": VALUE_BASES,
}
EXACT_MATH = {"decisionNumber": 1569, "alignedDecisionNumber": 1649, "secondsPerDay": 86400}
GAME_DEFAULTS = {"askToBuyHoldWindowSec": 86400, "familyExitCooldownSec": 259200, "freePickConflictWindowSec": 600}
REQUIRED_EXACT_KEYS = {
    "monotonicEffectiveTime", "entitlementUnion", "originHierarchy", "earliestVerifiedPickWins",
    "singleFreeHolder", "paidRegionNeverRevertsToFree", "revocationEarliestSticky", "saveFilesNeverDeleted",
}
REQUIRED_DECIDED_KEYS = {
    "productLineup": "singleAllRegionsBundle",
    "revokedSavePolicy": "existingSavePlayableNewGameLocked",
    "starterRegionPersistence": "fiveLayerLocalKeychainFallback",
}
PREFIXES = ("StoreKitFamilyRevocation", "AppStoreStoreKitFamily")
DOLLAR = chr(36)  # the currency sign, kept out of this file's own text
MONEY = re.compile(re.escape(DOLLAR) + r"( |\\\(|\"|[0-9])")
FLOAT_TYPES = re.compile(r"\b(Double|Float|Float32|Float64|Float80|CGFloat|Decimal|NSDecimalNumber|TimeInterval)\b")
IMPORTS = re.compile(r"^\s*import\s+(\w+)", re.M)
WALL_CLOCK = re.compile(r"\bDate\(\)|\bDate\.now\b|CFAbsoluteTimeGetCurrent|ProcessInfo")
FNV_OFFSET = 0xCBF29CE484222325
FNV_PRIME = 0x100000001B3
MASK64 = (1 << 64) - 1
BLANK = "<blank>"


class AuditError(Exception):
    pass


class ScriptError(Exception):
    pass


def fnv1a64(text: str) -> int:
    value = FNV_OFFSET
    for byte in text.encode("utf-8"):
        value ^= byte
        value = (value * FNV_PRIME) & MASK64
    return value


# ---------------------------------------------------------------- the model


def is_blank(text: str) -> bool:
    return text.strip(" ") == ""


def covers(scope, region: str) -> bool:
    return scope is None or scope == region


def scope_token(scope) -> str:
    return "all" if scope is None else scope


def validate(g: dict):
    if is_blank(g["tx"]):
        return "emptyTransactionID"
    if is_blank(g["acct"]):
        return "emptyAccountToken"
    if g["p"] < 0 or g["v"] < 0:
        return "negativeTimestamp"
    if g["v"] < g["p"]:
        return "verifiedBeforePurchase"
    origin, scope = g["origin"], g["scope"]
    if origin == "freeStarterPick" and scope is None:
        return "scopeMismatch"
    if origin in ("bundleAllRegions", "familyShared") and scope is not None:
        return "scopeMismatch"
    return None


def show_id(tx: str) -> str:
    return BLANK if is_blank(tx) else tx


def merge(grants: list, revocations: list):
    rejected = []
    groups: dict = {}
    for g in grants:
        reason = validate(g)
        if reason:
            rejected.append((show_id(g["tx"]), reason))
        else:
            groups.setdefault(g["tx"], []).append(g)
    merged = {}
    for tx in sorted(groups):
        items = groups[tx]
        keys = {(g["acct"], g["origin"], g["scope"], g["p"], g["dev"]) for g in items}
        if len(keys) > 1:
            rejected.append((tx, "conflictingDuplicate"))
            continue
        first = dict(items[0])
        first["v"] = min(g["v"] for g in items)
        merged[tx] = first
    revoked: dict = {}
    for rv in revocations:
        rid = "revoke." + show_id(rv["tx"])
        if is_blank(rv["tx"]):
            rejected.append((rid, "emptyTransactionID"))
        elif rv["at"] < 0:
            rejected.append((rid, "negativeTimestamp"))
        elif rv["tx"] not in merged:
            rejected.append((rid, "unknownTransaction"))
        elif rv["at"] < merged[rv["tx"]]["p"]:
            rejected.append((rid, "revocationBeforePurchase"))
        else:
            candidate = (rv["at"], REASONS.index(rv["reason"]))
            current = revoked.get(rv["tx"])
            if current is None or candidate < current:
                revoked[rv["tx"]] = candidate
    return merged, revoked, sorted(rejected)


class State:
    def __init__(self, consts: dict):
        self.consts = consts
        self.acct = "A"
        self.now = 0
        self.grants: list = []
        self.revocations: list = []
        self.asks: list = []
        self.saves: set = set()

    def copy_reversed(self) -> "State":
        other = State(self.consts)
        other.acct, other.now, other.saves = self.acct, self.now, set(self.saves)
        other.grants = list(reversed(self.grants))
        other.revocations = list(reversed(self.revocations))
        other.asks = list(reversed(self.asks))
        return other

    def snapshot(self) -> dict:
        merged, revoked, rejected = merge(self.grants, self.revocations)
        now, acct = self.now, self.acct
        cur = [g for tx, g in sorted(merged.items()) if g["acct"] == acct]
        isolated = sum(1 for g in merged.values() if g["acct"] != acct)
        active = [g for g in cur if g["tx"] not in revoked]
        paid = [g for g in cur if g["origin"] in PAID]

        def ever_paid(region, t):
            return any(covers(g["scope"], region) and g["v"] <= t for g in paid)

        def active_paid_at(region, t):
            return any(
                covers(g["scope"], region) and g["v"] <= t and (g["tx"] not in revoked or t < revoked[g["tx"]][0])
                for g in paid
            )

        def active_paid_now(region):
            return any(covers(g["scope"], region) and g["tx"] not in revoked for g in paid)

        picks = sorted(
            (g for g in cur if g["origin"] == "freeStarterPick" and g["tx"] not in revoked),
            key=lambda g: (g["v"], g["dev"], g["tx"]),
        )
        verdicts = {}
        holder = None
        for c in picks:
            if ever_paid(c["scope"], c["v"]):
                verdicts[c["tx"]] = "released"
                continue
            if holder is None:
                holder = c
                verdicts[c["tx"]] = "winner"
            elif active_paid_at(holder["scope"], c["v"]):
                verdicts[holder["tx"]] = "released"
                holder = c
                verdicts[c["tx"]] = "winner"
            elif c["v"] - holder["v"] <= self.consts["freePickConflictWindowSec"]:
                verdicts[c["tx"]] = "concurrentLost"
            else:
                verdicts[c["tx"]] = "lateDuplicate"
        if holder is not None and active_paid_now(holder["scope"]):
            verdicts[holder["tx"]] = "released"
            holder = None

        regions = {}
        for region in REGIONS:
            origins = {g["origin"] for g in active if g["origin"] != "freeStarterPick" and covers(g["scope"], region)}
            if holder is not None and holder["scope"] == region:
                origins.add("freeStarterPick")
            primary = min(origins, key=ORIGINS.index) if origins else None
            if primary:
                status = "playable"
            elif region in self.saves:
                status = "existingSavePlayableNewGameLocked"
            else:
                status = "locked"
            notice = status != "playable" and any(
                g["tx"] in revoked and g["origin"] != "freeStarterPick" and covers(g["scope"], region)
                and now - revoked[g["tx"]][0] < self.consts["familyExitCooldownSec"]
                for g in cur
            )
            regions[region] = {"origins": origins, "primary": primary, "status": status, "notice": notice}

        asks = []
        for ask in sorted((a for a in self.asks if a["acct"] == acct), key=lambda a: (a["at"], scope_token(a["scope"]))):
            approved = any(
                g["origin"] in PAID and g["v"] >= ask["at"]
                and (g["scope"] is None if ask["scope"] is None else covers(g["scope"], ask["scope"]))
                for g in active
            )
            if approved:
                state = "approved"
            elif now - ask["at"] < self.consts["askToBuyHoldWindowSec"]:
                state = "awaitingParent"
            else:
                state = "expired"
            asks.append((ask["scope"], state))

        return {
            "now": now, "acct": acct, "regions": regions,
            "holder": None if holder is None else holder["scope"],
            "picks": [(c["tx"], verdicts[c["tx"]]) for c in picks],
            "asks": asks,
            "revoked": [(tx, REASONS[revoked[tx][1]]) for tx in sorted(revoked) if merged[tx]["acct"] == acct],
            "rejected": rejected, "isolated": isolated, "ever_paid": ever_paid,
        }

    def purchase_gate(self, scope) -> str:
        if scope is not None:
            return "singleRegionPackNotOffered"
        snap = self.snapshot()
        strong = {"bundleAllRegions", "familyShared"}
        if all(snap["regions"][r]["origins"] & strong for r in REGIONS):
            return "alreadyEntitled"
        if any(s is None and state == "awaitingParent" for s, state in snap["asks"]):
            return "awaitingParentBlocked"
        return "allowed"

    def pick_gate(self, region: str) -> str:
        snap = self.snapshot()
        if snap["regions"][region]["primary"]:
            return "alreadyEntitled"
        if snap["ever_paid"](region, self.now):
            return "refundedRegionNotEligible"
        if snap["holder"] is not None:
            return "slotLocked"
        return "allowed"


def join(items) -> str:
    items = list(items)
    return ",".join(items) if items else "-"


def format_snapshot(snap: dict) -> str:
    regions = snap["regions"]
    return " ".join([
        "snap",
        f"now={snap['now']}",
        f"acct={snap['acct']}",
        "play=" + join(f"{r}/{regions[r]['primary']}" for r in REGIONS if regions[r]["status"] == "playable"),
        "existingSave=" + join(r for r in REGIONS if regions[r]["status"] == "existingSavePlayableNewGameLocked"),
        "notice=" + join(r for r in REGIONS if regions[r]["notice"]),
        "pick=" + ("open" if snap["holder"] is None else "held:" + snap["holder"]),
        "picks=" + join(f"{tx}:{v}" for tx, v in snap["picks"]),
        "asks=" + join(f"{scope_token(s)}:{st}" for s, st in snap["asks"]),
        "revoked=" + join(f"{tx}:{reason}" for tx, reason in snap["revoked"]),
        "rejected=" + join(f"{i}:{reason}" for i, reason in snap["rejected"]),
        f"isolated={snap['isolated']}",
        "deleted=0",
    ])


def parse_int(token: str) -> int:
    if not re.fullmatch(r"-?[0-9]+", token):
        raise ScriptError(f"not an integer: {token}")
    return int(token)


def parse_region(token: str) -> str:
    if token not in REGIONS:
        raise ScriptError(f"unknown region: {token}")
    return token


def parse_scope(token: str):
    return None if token == "all" else parse_region(token)


def parse_text(token: str) -> str:
    return "" if token == BLANK else token


def run_case(consts: dict, case_id: str, script: str) -> str:
    state = State(consts)
    out = []
    for command in script.split("; "):
        parts = command.split(" ")
        name, args = parts[0], parts[1:]
        arity = {"acct": 1, "now": 1, "grant": 7, "revoke": 3, "save": 1, "ask": 1, "buy": 1, "pick": 2,
                 "outcome": 1, "snap": 0, "replay": 0}
        if name not in arity:
            raise ScriptError(f"unknown command: {name}")
        if len(args) != arity[name]:
            raise ScriptError(f"{name} takes {arity[name]} arguments")
        if name == "acct":
            if is_blank(parse_text(args[0])):
                raise ScriptError("blank account")
            state.acct = args[0]
        elif name == "now":
            value = parse_int(args[0])
            if value < 0:
                out.append("now=rejected:negativeTimestamp")
            else:
                state.now = max(state.now, value)
        elif name == "grant":
            if args[2] not in ORIGINS:
                raise ScriptError(f"unknown origin: {args[2]}")
            state.grants.append({
                "tx": parse_text(args[0]), "acct": parse_text(args[1]), "origin": args[2],
                "scope": parse_scope(args[3]), "p": parse_int(args[4]), "v": parse_int(args[5]),
                "dev": "" if args[6] == "-" else args[6],
            })
        elif name == "revoke":
            if args[2] not in REASONS:
                raise ScriptError(f"unknown reason: {args[2]}")
            state.revocations.append({"tx": parse_text(args[0]), "at": parse_int(args[1]), "reason": args[2]})
        elif name == "save":
            state.saves.add(parse_region(args[0]))
        elif name == "ask":
            scope = parse_scope(args[0])
            gate = state.purchase_gate(scope)
            if gate == "allowed":
                state.asks.append({"acct": state.acct, "scope": scope, "at": state.now})
                out.append(f"ask {args[0]}=awaitingParent error=0")
            else:
                out.append(f"ask {args[0]}={gate}")
        elif name == "buy":
            out.append(f"buy {args[0]}={state.purchase_gate(parse_scope(args[0]))}")
        elif name == "pick":
            region = parse_region(args[0])
            if args[1] == "-":
                raise ScriptError("a pick needs a device")
            gate = state.pick_gate(region)
            if gate == "allowed":
                state.grants.append({
                    "tx": f"pick.{args[1]}.{state.now}", "acct": state.acct, "origin": "freeStarterPick",
                    "scope": region, "p": state.now, "v": state.now, "dev": args[1],
                })
            out.append(f"pick {region}={gate}")
        elif name == "outcome":
            if args[0] not in NOTICES:
                raise ScriptError(f"unknown outcome: {args[0]}")
            notice, error = NOTICES[args[0]]
            out.append(f"outcome {args[0]}={notice} error={error}")
        elif name == "snap":
            out.append(format_snapshot(state.snapshot()))
        elif name == "replay":
            forward = format_snapshot(state.snapshot())
            backward = format_snapshot(state.copy_reversed().snapshot())
            out.append("replay=" + ("stable" if forward == backward else "unstable"))
    return "|".join([case_id] + out)


# ---------------------------------------------------------------- parsing


def enum_cases(text: str, name: str) -> list[str]:
    match = re.search(r"public enum " + name + r"\b[^{]*\{(.*?)\n\}", text, re.S)
    if not match:
        raise AuditError(f"enum {name} not found")
    return re.findall(r"^    case (\w+)[ \t]*(?=\n|\Z)", match.group(1), re.M)


def int_constant(text: str, name: str) -> int:
    match = re.search(r"public static let " + name + r"(?:: Int64)? = (-?[0-9_]+)[ \t]*(?=\n|\Z)", text, re.M)
    if not match:
        raise AuditError(f"constant {name} not found")
    return int(match.group(1).replace("_", ""))


def parse_spec(text: str) -> dict:
    consts = {name: int_constant(text, name) for name in list(EXACT_MATH) + list(GAME_DEFAULTS)}
    pending = re.findall(
        r'StoreKitFamilyRevocationPendingAssumption\(key: "(\w+)", basis: \.(\w+), value: "([^"]*)", note: "([^"]*)"\)',
        text,
    )
    scenarios = [
        (sid, title, re.findall(r'"(C\d\d)"', ids))
        for sid, title, ids in re.findall(
            r'StoreKitFamilyRevocationScenario\(id: "(S\d\d)", title: "([^"]*)", caseIDs: \[([^\]]*)\]\)', text
        )
    ]
    cases = re.findall(
        r'StoreKitFamilyRevocationStandardCase\(\s*id: "(C\d\d)",\s*title: "[^"]*",\s*'
        r'script: "([^"]*)",\s*expected: "([^"]*)"\s*\)',
        text,
    )
    pin = re.search(r"standardCasesDigestFNV1a64: UInt64 = 0x([0-9A-Fa-f_]+)", text)
    if not pin:
        raise AuditError("FNV pin not found")
    return {
        "consts": consts, "pending": pending, "scenarios": scenarios, "cases": cases,
        "pin": int(pin.group(1).replace("_", ""), 16),
        "enums": {name: enum_cases(text, name) for name in ENUMS},
    }


def doc_block(doc_text: str) -> list[str]:
    match = re.search(r"```text-family-revocation\n(.*?)```", doc_text, re.S)
    return match.group(1).splitlines() if match else []


def audit(
    spec_text: str,
    engine_text: str,
    doc_text: str,
    test_text: str | None = None,
    audit_text: str | None = None,
    *,
    digests=FORBIDDEN,
) -> list[str]:
    findings: list[str] = []
    try:
        spec = parse_spec(spec_text)
    except AuditError as error:
        return [f"spec: {error}"]
    consts = spec["consts"]
    for name, value in {**EXACT_MATH, **GAME_DEFAULTS}.items():
        if consts[name] != value:
            findings.append(f"constant {name} = {consts[name]}, contract says {value}")
    for name, want in ENUMS.items():
        if spec["enums"][name] != want:
            findings.append(f"enum {name}: {spec['enums'][name]}")

    pending = {key: (basis, value) for key, basis, value, _ in spec["pending"]}
    if len(pending) != len(spec["pending"]):
        findings.append("pending keys repeat")
    for key in REQUIRED_EXACT_KEYS:
        if pending.get(key, ("",))[0] != "exactMath":
            findings.append(f"pending {key} missing or not exactMath")
    for key, value in REQUIRED_DECIDED_KEYS.items():
        if pending.get(key) != ("ownerDecided", value):
            findings.append(f"pending {key} missing or not ownerDecided {value}")
    for key, value in GAME_DEFAULTS.items():
        if pending.get(key) != ("gameDefault", str(value)):
            findings.append(f"pending {key} missing or not gameDefault {value}")
    for key, (basis, _) in pending.items():
        if basis not in VALUE_BASES:
            findings.append(f"pending {key} has basis {basis}")

    cases = spec["cases"]
    ids = [cid for cid, _, _ in cases]
    if ids != [f"C{i:02d}" for i in range(1, 17)]:
        findings.append(f"cases: {ids}")
    if [sid for sid, _, _ in spec["scenarios"]] != [f"S{i:02d}" for i in range(1, 13)]:
        findings.append("scenarios are not S01..S12")
    linked = {cid for _, _, refs in spec["scenarios"] for cid in refs}
    for _, _, refs in spec["scenarios"]:
        if not refs:
            findings.append("a scenario names no case")
    for cid in ids:
        if cid not in linked:
            findings.append(f"{cid} has no scenario")
    for cid in sorted(linked - set(ids)):
        findings.append(f"scenario names unknown case {cid}")

    lines = []
    for cid, script, expected in cases:
        try:
            got = run_case(consts, cid, script)
        except (ScriptError, KeyError, ValueError) as error:
            findings.append(f"{cid}: script error {error}")
            continue
        lines.append(got)
        if got != expected:
            findings.append(f"{cid}: recomputed {got}")
        if "deleted=0" not in expected and "snap " in expected:
            findings.append(f"{cid}: a snapshot deletes saves")
        if "replay=unstable" in got:
            findings.append(f"{cid}: replay is not order independent")
    expected_lines = [expected for _, _, expected in cases]
    joined = "\n".join(expected_lines)
    if fnv1a64(joined) != spec["pin"]:
        findings.append(f"pin {spec['pin']:016x}, lines hash to {fnv1a64(joined):016x}")
    if doc_block(doc_text) != expected_lines:
        findings.append("the decision's text-family-revocation block is not the sixteen expected lines verbatim")
    if f"0x{spec['pin']:016x}" not in doc_text.lower():
        findings.append("the decision does not quote the FNV pin")

    if "saveFilesDeletedByEngine: Int { 0 }" not in spec_text:
        findings.append("saveFilesDeletedByEngine is not constantly 0")

    for label, text in (("spec", spec_text), ("engine", engine_text)):
        imports = IMPORTS.findall(text)
        if imports != ["Foundation"]:
            findings.append(f"{label}: imports {imports}, only Foundation is allowed")
        if FLOAT_TYPES.search(text):
            findings.append(f"{label}: uses a floating-point type")
        if WALL_CLOCK.search(text):
            findings.append(f"{label}: reads the wall clock")
        if DOLLAR in text:
            findings.append(f"{label}: contains a dollar sign")
        for kind, name, rest in re.findall(r"^public (struct|enum|final class|class) (\w+)([^{]*)\{", text, re.M):
            if not name.startswith(PREFIXES):
                findings.append(f"{label}: type {name} is not named for this contract")
            if "Sendable" not in rest:
                findings.append(f"{label}: type {name} is not Sendable")
    for label, text in (
        ("spec", spec_text),
        ("engine", engine_text),
        ("decision", doc_text),
        ("tests", test_text or ""),
        ("audit", audit_text or ""),
    ):
        if contains_forbidden(text, digests):
            findings.append(f"{label}: contains a forbidden word")
        if MONEY.search(text):
            findings.append(f"{label}: writes a currency sign")

    if not doc_text.startswith(HEADING + "\n"):
        findings.append("decision heading")
    for needle in (
        "1522", "1569", "1A", "2A", "3A", "4A", "5A",
        "exactMath", "ownerDecided", "gameDefault", "--pending",
        "existingSavePlayableNewGameLocked", "singleRegionPackNotOffered",
        "AppStoreIAPEntitlementEngine", "freeStarterPick", "familyShared",
        "promoOrTestFlight", "bundleAllRegions",
    ):
        if needle not in doc_text:
            findings.append(f"decision lacks {needle}")
    return findings


def read_all() -> tuple[str, str, str]:
    return (SPEC_PATH.read_text(encoding="utf-8"), ENGINE_PATH.read_text(encoding="utf-8"),
            DOC_PATH.read_text(encoding="utf-8"))


def read_tests() -> str | None:
    path = ROOT / "Tests/GamePresentationTests/AppStoreStoreKitFamilyRevocationTests.swift"
    return path.read_text(encoding="utf-8") if path.exists() else None


def read_self() -> str:
    return Path(__file__).read_text(encoding="utf-8")


def cmd_check() -> int:
    findings = audit(*read_all(), read_tests(), read_self())
    for finding in findings:
        print("FAIL", finding)
    if findings:
        return 1
    spec = parse_spec(SPEC_PATH.read_text(encoding="utf-8"))
    print(f"decision 1569 (aligned 1649): 16 cases recomputed, 12 scenarios linked, digest 0x{spec['pin']:016x}, pin and decision match")
    return 0


def cmd_pending() -> int:
    spec = parse_spec(SPEC_PATH.read_text(encoding="utf-8"))
    for basis in VALUE_BASES:
        print(f"[{basis}]")
        for key, b, value, note in spec["pending"]:
            if b == basis:
                print(f"  {key} = {value}  ({note})")
    return 0


def cmd_print_lines() -> int:
    spec = parse_spec(SPEC_PATH.read_text(encoding="utf-8"))
    lines = [run_case(spec["consts"], cid, script) for cid, script, _ in spec["cases"]]
    print("\n".join(lines))
    return 0


# ---------------------------------------------------------------- self-test


def tampers(spec: str, engine: str, doc: str):
    def sub(text: str, old: str, new: str) -> str:
        if old not in text:
            raise AssertionError(f"tamper anchor missing: {old}")
        return text.replace(old, new, 1)

    yield "ask window", sub(spec, "askToBuyHoldWindowSec: Int64 = 86_400", "askToBuyHoldWindowSec: Int64 = 86_401"), engine, doc
    yield "cooldown", sub(spec, "familyExitCooldownSec: Int64 = 259_200", "familyExitCooldownSec: Int64 = 172_800"), engine, doc
    yield "conflict window", sub(spec, "freePickConflictWindowSec: Int64 = 600", "freePickConflictWindowSec: Int64 = 700"), engine, doc
    yield "day length", sub(spec, "secondsPerDay: Int64 = 86_400", "secondsPerDay: Int64 = 86_000"), engine, doc
    yield "origin order", sub(sub(spec, "    case bundleAllRegions\n", ""), "    case freeStarterPick\n",
                              "    case freeStarterPick\n    case bundleAllRegions\n"), engine, doc
    yield "directPurchase reintroduced", sub(spec, "    case bundleAllRegions\n", "    case directPurchase\n    case bundleAllRegions\n"), engine, doc
    yield "4A status removed", sub(spec, "    case existingSavePlayableNewGameLocked\n", ""), engine, doc
    yield "region removed", sub(spec, "    case kansai\n", ""), engine, doc
    yield "unlaunched region added", sub(spec, "    case kansai\n", "    case kansai\n    case japanTokyo\n"), engine, doc
    yield "purchase gate dropped", sub(spec, "    case singleRegionPackNotOffered\n", ""), engine, doc
    yield "reason order", sub(sub(spec, "    case refunded\n", ""), "    case entitlementExpired\n",
                              "    case entitlementExpired\n    case refunded\n"), engine, doc
    yield "expected line", sub(spec, "p2:concurrentLost", "p2:lateDuplicate"), engine, doc
    yield "deleted flag", sub(spec, "saveFilesDeletedByEngine: Int { 0 }", "saveFilesDeletedByEngine: Int { 1 }"), engine, doc
    yield "pin", sub(spec, "standardCasesDigestFNV1a64: UInt64 = 0x", "standardCasesDigestFNV1a64: UInt64 = 0x1"), engine, doc
    yield "pending value", sub(spec, 'value: "600", note', 'value: "60", note'), engine, doc
    yield "pending basis", sub(spec, 'key: "singleFreeHolder", basis: .exactMath', 'key: "singleFreeHolder", basis: .gameDefault'), engine, doc
    yield "decided policy tampered", sub(spec, 'value: "existingSavePlayableNewGameLocked"', 'value: "preservedReadOnly"'), engine, doc
    yield "scenario link", sub(spec, 'caseIDs: ["C01"]', 'caseIDs: ["C99"]'), engine, doc
    yield "case removed", re.sub(r'StoreKitFamilyRevocationStandardCase\(\s*id: "C16".*?\n        \),?\n', "", spec, flags=re.S), engine, doc
    yield "float", spec, engine + "\nlet ratio: Double = 0\n", doc
    yield "wall clock", spec, engine + "\nlet now = Date()\n", doc
    yield "import", spec, "import StoreKit\n" + engine, doc
    yield "dollar", spec + "\n// " + DOLLAR + "\n", engine, doc
    yield "money", spec, engine, doc + '\nprice "' + DOLLAR + '5"\n'
    yield "prefix", spec + "\npublic enum FamilyThing: Sendable {}\n", engine, doc
    yield "sendable", spec, engine + "\npublic struct StoreKitFamilyRevocationLoose {}\n", doc
    yield "heading", spec, engine, doc.replace("### 1649.", "### 1650.", 1)
    yield "doc line", spec, engine, sub(doc, "p2:concurrentLost", "p2:winner")
    yield "doc lacks 4A", spec, engine, doc.replace("4A", "4B")


def selftest() -> int:
    failures: list[str] = []

    def expect(name: str, condition: bool) -> None:
        if not condition:
            failures.append(name)

    consts = {**EXACT_MATH, **GAME_DEFAULTS}
    expect("fnv empty", fnv1a64("") == FNV_OFFSET)
    expect("fnv a", fnv1a64("a") == 0xAF63DC4C8601EC8C)
    base_grant = {"tx": "t", "acct": "A", "origin": "bundleAllRegions", "scope": None, "p": 1, "v": 1, "dev": ""}
    expect("valid bundle grant", validate(base_grant) is None)
    expect("blank tx", validate({**base_grant, "tx": "  "}) == "emptyTransactionID")
    expect("blank acct", validate({**base_grant, "acct": ""}) == "emptyAccountToken")
    expect("negative", validate({**base_grant, "p": -1, "v": 0}) == "negativeTimestamp")
    expect("verified early", validate({**base_grant, "p": 5, "v": 4}) == "verifiedBeforePurchase")
    expect("bundle region mismatch", validate({**base_grant, "scope": "taiwan"}) == "scopeMismatch")
    expect("family region mismatch", validate({**base_grant, "origin": "familyShared", "scope": "kansai"}) == "scopeMismatch")
    expect("family all ok", validate({**base_grant, "origin": "familyShared", "scope": None}) is None)
    expect("pick all mismatch", validate({**base_grant, "origin": "freeStarterPick", "scope": None}) == "scopeMismatch")
    expect("pick region ok", validate({**base_grant, "origin": "freeStarterPick", "scope": "taiwan"}) is None)
    # Single-region pack purchase gate returns singleRegionPackNotOffered under 1A.
    expect("single region pack not offered", "buy kansai=singleRegionPackNotOffered" in run_case(consts, "X", "buy kansai"))
    # The free pick: the earliest verified pick wins, ties go to the device then the transaction.
    tie = run_case(consts, "X", "grant a A freeStarterPick taiwan 5 5 iPhone; grant b A freeStarterPick hongKong 5 5 iPad; snap")
    expect("tie by device", "pick=held:hongKong" in tie and "b:winner,a:concurrentLost" in tie)
    edge = run_case(consts, "X", "grant a A freeStarterPick taiwan 0 0 x; grant b A freeStarterPick hongKong 600 600 x; "
                                 "grant c A freeStarterPick kyushuYamaguchi 601 601 x; snap")
    expect("window edge", "b:concurrentLost,c:lateDuplicate" in edge)
    clock = run_case(consts, "X", "now 50; now 10; snap; now -1")
    expect("monotonic", "now=50" in clock and clock.endswith("now=rejected:negativeTimestamp"))
    for bad in ("fly", "now x", "save mars", "save japanTokyo", "grant a A directPurchase taiwan 1 1 -", "pick taiwan -",
                "acct <blank>", "revoke a 1 lost", "outcome maybe", "snap now"):
        expect(f"script error {bad}", _raises(lambda bad=bad: run_case(consts, "X", bad)))

    base = read_all()
    test_text, audit_text = read_tests(), read_self()
    findings = audit(*base, test_text, audit_text)
    expect("repository passes: " + "; ".join(findings), not findings)
    expect(
        "shared TEST_DIGESTS catches clean files",
        any("contains a forbidden word" in f for f in audit(*base, test_text, audit_text, digests=TEST_DIGESTS)),
    )
    probe = "hygiene" + "_probe_1656"
    marker_digest = {len(probe): {sha256(probe.encode("utf-8")).hexdigest()}}
    expect("marker digest clean", audit(*base, test_text, audit_text, digests=marker_digest) == [])
    expect(
        "doc forbidden word caught",
        audit(base[0], base[1], base[2] + "\n" + probe.swapcase() + "\n", test_text, audit_text, digests=marker_digest)
        == ["decision: contains a forbidden word"],
    )
    expect(
        "engine forbidden word caught",
        audit(base[0], base[1] + "\n// " + probe + "\n", base[2], test_text, audit_text, digests=marker_digest)
        == ["engine: contains a forbidden word"],
    )
    expect(
        "spec forbidden word caught",
        audit(base[0] + "\n// " + probe + "\n", base[1], base[2], test_text, audit_text, digests=marker_digest)
        == ["spec: contains a forbidden word"],
    )
    expect(
        "tests forbidden word caught",
        audit(base[0], base[1], base[2], (test_text or "") + "\n// " + probe + "\n", audit_text, digests=marker_digest)
        == ["tests: contains a forbidden word"],
    )
    expect(
        "audit forbidden word caught",
        audit(base[0], base[1], base[2], test_text, audit_text + "\n# " + probe + "\n", digests=marker_digest)
        == ["audit: contains a forbidden word"],
    )

    count = 0
    for name, spec, engine, doc in tampers(*base):
        count += 1
        if not audit(spec, engine, doc, digests={}):
            failures.append(f"tamper not caught: {name}")
    expect("tamper count", count >= 28)

    for failure in failures:
        print("FAIL", failure)
    if failures:
        return 1
    print(f"selftest: all checks pass and {count} tampers caught")
    return 0


def _raises(call) -> bool:
    try:
        call()
    except ScriptError:
        return True
    return False


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    group.add_argument("--print-lines", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    if args.print_lines:
        return cmd_print_lines()
    if args.check:
        return cmd_check()
    if args.selftest:
        return selftest()
    return cmd_pending()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
