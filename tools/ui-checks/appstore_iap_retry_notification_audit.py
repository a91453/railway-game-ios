#!/usr/bin/env python3
"""Decision 1560: audit of the App Store 1.0 offline purchase retry queue and notification budget.

Reads Sources/GamePresentation/AppStoreIAPRetryNotificationSpec.swift,
Sources/GamePresentation/AppStoreIAPRetryNotificationEngine.swift and
docs/decisions/1560.md, recomputes the sixteen standard cases with the same
integer rules (an independent Python copy of the engine), and checks them
verbatim against the Swift registry, its FNV-1a 64 pin and the decision.

  --check     the contract (exit 1 on any finding)
  --selftest  the script's own tests and its tamper tests (every tamper must be caught)
  --pending   the exactMath and gameDefault values still waiting for the owner

Standard library only.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC_PATH = ROOT / "Sources/GamePresentation/AppStoreIAPRetryNotificationSpec.swift"
ENGINE_PATH = ROOT / "Sources/GamePresentation/AppStoreIAPRetryNotificationEngine.swift"
DOC_PATH = ROOT / "docs/decisions/1560.md"

HEADING = (
    "### 1560. App Store 1.0 無網路 IAP 收據離線重試佇列、本機推播靜音時段節制與零打擾權限閘門契約"
    "（APPSTORE-IAP-RETRY-NOTIFICATION-BUDGET-SPEC）"
)
CONTEXTS = ["offlineCachedReceipt", "pendingParentApproval", "transientStoreError", "permanentVerificationFailure"]
PHASES = ["scheduled", "awaitingApproval", "dormantManualRestore", "abandonedPermanentFailure", "resolved", "expired"]
KINDS = ["mapDownloadComplete", "dailyChallengeReminder", "purchasePromotion"]
OUTCOMES = [
    "deliverNow", "deferredUntilQuietEnd", "inAppBannerOnly", "discardedExpired", "rejectedRollingCap",
    "rejectedNotOptedIn", "rejectedNotAuthorized", "rejectedPromotional", "invalidInput",
]
VERDICTS = [
    "allowPrePrompt", "alreadyAuthorized", "systemDeniedSettingsHintOnly", "noOptInYet",
    "prePromptCooldown", "invalidInput",
]
EXACT_MATH = {
    "secondsPerMinute": 60, "secondsPerHour": 3600, "secondsPerDay": 86400, "maxBackoffExponent": 7,
}
GAME_DEFAULTS = {
    "baseBackoffSec": 15, "maxBackoffSec": 1800, "maxRetriesPerDay": 8, "askToBuyGraceHours": 72,
    "quietStartHour": 22, "quietEndHour": 8, "quietDeliveryDelayMinutes": 5,
    "maxNotificationsPerRolling24h": 1, "mapDownloadExpiryHours": 4, "dailyChallengeExpiryHours": 12,
    "permissionPrePromptCooldownDays": 14,
}
REQUIRED_EXACT_KEYS = {"backoffFormula", "maxBackoffExponent", "rollingWindow", "quietCrossMidnight", "quietDeferDelay"}
NAMESPACES = {"AppStoreIAPRetryNotificationSpec", "AppStoreIAPRetryNotificationEngine"}
# Names decision 1522's file already declares; this contract must not reuse them.
TAKEN_NAMES = {
    "IAPRegion", "IAPProductKind", "IAPProduct", "IAPTransactionState", "IAPTransactionKey",
    "IAPTransactionEvent", "IAPPurchaseVerdict", "IAPSaveStatus", "IAPSaveFileAction", "IAPNetwork",
    "IAPOfflineAccess", "IAPRestoreOutcome", "IAPLedger", "IAPPendingOwnerDecision", "IAPReviewScenario",
    "IAPStandardCase", "AppStoreIAPEntitlementRegistry", "AppStoreIAPEntitlementEngine", "IAPMergedRecord",
    "IAPMergeResult", "IAPRegionOwnership", "IAPRegionSave", "IAPEntitlementSnapshot", "IAPPurchaseDecision",
    "IAPStarterClaimResult", "IAPRestoreResult", "IAPAccessResult", "IAPScriptError",
}
# Built from pieces so this file does not itself contain the words it bans.
FORBIDDEN = [
    "@" + "claude", "/" + "Users/", "chien" + "linyeh", "railway-assets" + "-private",
    "railway-reference" + "-private", "duet" + "-ultra", "Swift" + "RailMac", "update" + "/",
    "reference" + "_snapshot", "rail" + "-reference", "site_archive" + "_clean",
]
MONEY = re.compile(r"\$( |\\\(|\"|[0-9])")
FLOAT_TYPES = re.compile(r"\b(Double|Float|Float32|Float64|Float80|CGFloat|Decimal|NSDecimalNumber|TimeInterval)\b")
BANNED_IMPORTS = re.compile(r"^\s*import\s+(SwiftUI|UIKit|AppKit|CoreGraphics|UserNotifications|StoreKit|Combine)\b", re.M)
WALL_CLOCK = re.compile(r"\bDate\(\)|\bDate\.now\b|CFAbsoluteTimeGetCurrent|ProcessInfo")
FNV_OFFSET = 0xCBF29CE484222325
FNV_PRIME = 0x100000001B3
MASK64 = (1 << 64) - 1


class AuditError(Exception):
    pass


def fnv1a64(text: str) -> int:
    value = FNV_OFFSET
    for byte in text.encode("utf-8"):
        value ^= byte
        value = (value * FNV_PRIME) & MASK64
    return value


# ---------------------------------------------------------------- parsing


def enum_cases(text: str, name: str) -> list[str]:
    match = re.search(r"public enum " + name + r"\b[^{]*\{(.*?)\n\}", text, re.S)
    if not match:
        raise AuditError(f"enum {name} not found")
    return re.findall(r"^\s*case (\w+)\s*$", match.group(1), re.M)


def int_constant(text: str, name: str) -> int:
    match = re.search(r"public static let " + name + r"(?:: Int)? = (-?[0-9_]+)\s*$", text, re.M)
    if not match:
        raise AuditError(f"constant {name} not found")
    return int(match.group(1).replace("_", ""))


def parse_spec(text: str) -> dict:
    consts = {name: int_constant(text, name) for name in list(EXACT_MATH) + list(GAME_DEFAULTS)}
    pending = re.findall(
        r'IAPRetryNotificationPendingAssumption\(key: "(\w+)", basis: \.(\w+), value: "([^"]*)", note: "([^"]*)"\)',
        text,
    )
    scenarios = [
        (sid, title, re.findall(r'"(C\d\d)"', ids))
        for sid, title, ids in re.findall(
            r'IAPRetryNotificationScenario\(id: "(S\d\d)", title: "([^"]*)", caseIDs: \[([^\]]*)\]\)', text
        )
    ]
    cases = re.findall(
        r'IAPRetryNotificationAuditCase\(\s*id: "(C\d\d)",\s*script: "([^"]*)",\s*expected: "([^"]*)"\s*\)', text
    )
    pin = re.search(r"expectedLinesFNV1a64: UInt64 = 0x([0-9A-Fa-f_]+)", text)
    if not pin:
        raise AuditError("FNV pin not found")
    return {
        "consts": consts,
        "pending": pending,
        "scenarios": scenarios,
        "cases": cases,
        "pin": int(pin.group(1).replace("_", ""), 16),
        "contexts": enum_cases(text, "IAPRetryNotificationContext"),
        "phases": enum_cases(text, "IAPRetryNotificationRetryPhase"),
        "kinds": enum_cases(text, "IAPRetryNotificationKind"),
        "outcomes": enum_cases(text, "IAPRetryNotificationDeliveryOutcome"),
        "verdicts": enum_cases(text, "IAPRetryNotificationPermissionVerdict"),
    }


# ---------------------------------------------------------------- the independent engine


class ScriptError(Exception):
    pass


class Model:
    def __init__(self, c: dict):
        self.c = c
        self.queue: dict[int, dict] = {}

    def delay(self, attempt: int) -> int:
        if attempt < 0:
            raise ScriptError("invalidAttempt")
        c = self.c
        return min(c["baseBackoffSec"] * (2 ** min(attempt, c["maxBackoffExponent"])), c["maxBackoffSec"])

    def grace(self) -> int:
        return self.c["askToBuyGraceHours"] * self.c["secondsPerHour"]

    @staticmethod
    def fmt(e: dict) -> str:
        def opt(v):
            return "-" if v is None else str(v)
        return (
            f"k={e['k']} phase={e['phase']} ctx={e['ctx']} tries={e['tries']} "
            f"next={opt(e['next'])} deadline={opt(e['deadline'])} play=1"
        )

    def get(self, k: int) -> dict:
        if k not in self.queue:
            raise ScriptError("unknownEntry")
        return self.queue[k]

    def check(self, e: dict, t: int) -> None:
        if t < 0:
            raise ScriptError("negativeTime")
        if t < e["last"]:
            raise ScriptError("timeWentBackwards")

    def enq(self, k: int, ctx: str, t: int) -> dict:
        if k <= 0:
            raise ScriptError("invalidTransactionKey")
        if t < 0:
            raise ScriptError("negativeTime")
        if k in self.queue:
            raise ScriptError("duplicateEntry")
        e = {"k": k, "ctx": ctx, "phase": "scheduled", "tries": 0, "window": t, "next": None, "deadline": None, "last": t}
        if ctx in ("offlineCachedReceipt", "transientStoreError"):
            e["next"] = t + self.delay(0)
        elif ctx == "pendingParentApproval":
            e["phase"] = "awaitingApproval"
            e["deadline"] = t + self.grace()
        else:
            e["phase"] = "abandonedPermanentFailure"
        self.queue[k] = e
        return e

    def fail(self, k: int, ctx: str, t: int) -> dict:
        e = dict(self.get(k))
        self.check(e, t)
        e["last"] = t
        if e["phase"] == "scheduled":
            e["ctx"] = ctx
            if ctx == "pendingParentApproval":
                e["phase"], e["next"], e["deadline"] = "awaitingApproval", None, t + self.grace()
            elif ctx == "permanentVerificationFailure":
                e["phase"], e["next"] = "abandonedPermanentFailure", None
            else:
                if t - e["window"] >= self.c["secondsPerDay"]:
                    e["window"], e["tries"] = t, 0
                e["tries"] += 1
                if e["tries"] >= self.c["maxRetriesPerDay"]:
                    e["phase"], e["next"] = "dormantManualRestore", None
                else:
                    e["next"] = t + self.delay(e["tries"])
        elif e["phase"] == "awaitingApproval":
            if ctx == "permanentVerificationFailure":
                e["ctx"], e["phase"] = ctx, "abandonedPermanentFailure"
        else:
            raise ScriptError("invalidTransition")
        self.queue[k] = e
        return e

    def ok(self, k: int, t: int) -> dict:
        e = dict(self.get(k))
        self.check(e, t)
        if e["phase"] == "resolved":
            raise ScriptError("invalidTransition")
        e["last"], e["phase"], e["next"] = t, "resolved", None
        self.queue[k] = e
        return e

    def tick(self, k: int, t: int) -> dict:
        e = dict(self.get(k))
        self.check(e, t)
        e["last"] = t
        if e["phase"] == "awaitingApproval" and t >= e["deadline"]:
            e["phase"] = "expired"
        self.queue[k] = e
        return e

    def restore(self, k: int, t: int) -> dict:
        e = dict(self.tick(k, t))
        if e["phase"] in ("scheduled", "dormantManualRestore", "abandonedPermanentFailure"):
            e["phase"], e["tries"], e["window"], e["next"] = "scheduled", 0, t, t
        self.queue[k] = e
        return e

    def is_quiet(self, h: int, qs: int, qe: int) -> int:
        if not all(0 <= x <= 23 for x in (h, qs, qe)):
            raise ScriptError("invalidHour")
        if qs == qe:
            return 0
        if qs < qe:
            return int(qs <= h < qe)
        return int(h >= qs or h < qe)

    def notify(self, kind: str, sod: int, t: int, fg: int, opt: int, auth: int, sent: list[int]):
        c = self.c
        qs, qe = c["quietStartHour"], c["quietEndHour"]
        if t < 0 or not (0 <= sod < c["secondsPerDay"]) or any(s < 0 or s > t for s in sent):
            return "invalidInput", None
        if kind == "purchasePromotion":
            return "rejectedPromotional", None
        if not opt:
            return "rejectedNotOptedIn", None
        if fg:
            return "inAppBannerOnly", t
        if not auth:
            return "rejectedNotAuthorized", None
        at, outcome = t, "deliverNow"
        if self.is_quiet(sod // c["secondsPerHour"], qs, qe):
            target = qe * c["secondsPerHour"] + c["quietDeliveryDelayMinutes"] * c["secondsPerMinute"]
            delay = (target - sod + c["secondsPerDay"]) % c["secondsPerDay"]
            expiry = {
                "mapDownloadComplete": c["mapDownloadExpiryHours"],
                "dailyChallengeReminder": c["dailyChallengeExpiryHours"],
            }[kind] * c["secondsPerHour"]
            if delay > expiry:
                return "discardedExpired", None
            at, outcome = t + delay, "deferredUntilQuietEnd"
        if sum(1 for s in sent if at - s < c["secondsPerDay"]) >= c["maxNotificationsPerRolling24h"]:
            return "rejectedRollingCap", None
        return outcome, at

    def perm(self, sys_status: str, dl: int, rem: int, declined, t: int) -> str:
        if t < 0 or dl < 0:
            return "invalidInput"
        if declined is not None and (declined < 0 or declined > t):
            return "invalidInput"
        if sys_status == "authorized":
            return "alreadyAuthorized"
        if sys_status == "denied":
            return "systemDeniedSettingsHintOnly"
        if dl < 1 and not rem:
            return "noOptInYet"
        if declined is not None and t - declined < self.c["permissionPrePromptCooldownDays"] * self.c["secondsPerDay"]:
            return "prePromptCooldown"
        return "allowPrePrompt"

    def run_op(self, op: str) -> str:
        words = op.split(" ")
        name, args = words[0], dict(w.split("=", 1) for w in words[1:])

        def num(key: str) -> int:
            return int(args[key])

        try:
            if name == "backoff":
                return f"backoff a={num('a')} delay={self.delay(num('a'))}"
            if name == "enq":
                return "enq " + self.fmt(self.enq(num("k"), args["ctx"], num("t")))
            if name == "fail":
                return "fail " + self.fmt(self.fail(num("k"), args["ctx"], num("t")))
            if name == "failN":
                times, last = [], None
                for _ in range(num("n")):
                    at = self.get(num("k"))["next"]
                    if at is None:
                        raise ScriptError("invalidTransition")
                    times.append(str(at))
                    last = self.fail(num("k"), args["ctx"], at)
                return "failN at=" + ",".join(times) + " " + self.fmt(last)
            if name == "ok":
                return "ok " + self.fmt(self.ok(num("k"), num("t")))
            if name == "tick":
                return "tick " + self.fmt(self.tick(num("k"), num("t")))
            if name == "restore":
                return "restore " + self.fmt(self.restore(num("k"), num("t")))
            if name == "quiet":
                qs = num("qs") if "qs" in args else self.c["quietStartHour"]
                qe = num("qe") if "qe" in args else self.c["quietEndHour"]
                return f"quiet h={num('h')} q={self.is_quiet(num('h'), qs, qe)}"
            if name == "notify":
                sent = [] if args["sent"] == "-" else [int(x) for x in args["sent"].split(",")]
                outcome, at = self.notify(
                    args["kind"], num("sod"), num("t"), num("fg"), num("opt"), num("auth"), sent
                )
                return f"notify kind={args['kind']} outcome={outcome} at={'-' if at is None else at}"
            if name == "perm":
                declined = None if args["declined"] == "-" else int(args["declined"])
                return "perm " + self.perm(args["sys"], num("dl"), num("rem"), declined, num("t"))
        except ScriptError as error:
            return f"{name} err={error}"
        raise AuditError(f"unknown op {name}")


def run_case(consts: dict, case_id: str, script: str) -> str:
    model = Model(consts)
    return "|".join([case_id] + [model.run_op(op) for op in script.split(";")])


# ---------------------------------------------------------------- the audit


def audit(spec_text: str, engine_text: str, doc_text: str) -> list[str]:
    findings: list[str] = []
    try:
        spec = parse_spec(spec_text)
    except AuditError as error:
        return [f"spec: {error}"]
    consts = spec["consts"]

    for name, value in {**EXACT_MATH, **GAME_DEFAULTS}.items():
        if consts[name] != value:
            findings.append(f"constant {name} = {consts[name]}, contract says {value}")
    if consts["baseBackoffSec"] * 2 ** consts["maxBackoffExponent"] < consts["maxBackoffSec"] or (
        consts["maxBackoffExponent"] > 0
        and consts["baseBackoffSec"] * 2 ** (consts["maxBackoffExponent"] - 1) >= consts["maxBackoffSec"]
    ):
        findings.append("maxBackoffExponent is not the smallest exponent reaching maxBackoffSec")

    for label, got, want in (
        ("contexts", spec["contexts"], CONTEXTS), ("phases", spec["phases"], PHASES),
        ("kinds", spec["kinds"], KINDS), ("outcomes", spec["outcomes"], OUTCOMES),
        ("verdicts", spec["verdicts"], VERDICTS),
    ):
        if got != want:
            findings.append(f"{label}: {got}")

    pending = {key: (basis, value) for key, basis, value, _ in spec["pending"]}
    if len(pending) != len(spec["pending"]):
        findings.append("pending keys repeat")
    for key in REQUIRED_EXACT_KEYS:
        if pending.get(key, ("",))[0] != "exactMath":
            findings.append(f"pending {key} missing or not exactMath")
    for key, value in GAME_DEFAULTS.items():
        if pending.get(key) != ("gameDefault", str(value)):
            findings.append(f"pending {key} missing or not gameDefault {value}")

    cases = spec["cases"]
    if [cid for cid, _, _ in cases] != [f"C{i:02d}" for i in range(1, 17)]:
        findings.append(f"cases: {[cid for cid, _, _ in cases]}")
    if [sid for sid, _, _ in spec["scenarios"]] != [f"S{i:02d}" for i in range(1, 13)]:
        findings.append("scenarios are not S01..S12")
    linked = {cid for _, _, ids in spec["scenarios"] for cid in ids}
    for cid, _, _ in cases:
        if cid not in linked:
            findings.append(f"{cid} has no scenario")
    for cid in linked - {cid for cid, _, _ in cases}:
        findings.append(f"scenario names unknown case {cid}")

    lines = []
    for cid, script, expected in cases:
        try:
            got = run_case(consts, cid, script)
        except (AuditError, KeyError, ValueError) as error:
            findings.append(f"{cid}: script error {error}")
            continue
        lines.append(got)
        if got != expected:
            findings.append(f"{cid}: recomputed {got}")
        if cid not in doc_text or expected not in doc_text:
            findings.append(f"{cid}: expected line not verbatim in the decision")
    joined = "\n".join(expected for _, _, expected in cases)
    if fnv1a64(joined) != spec["pin"]:
        findings.append(f"pin {spec['pin']:016x}, lines hash to {fnv1a64(joined):016x}")

    if "blocksOfflinePlay: Bool {" in engine_text:
        findings.append("blocksOfflinePlay belongs in the spec, not the engine")
    if "public var blocksOfflinePlay: Bool { false }" not in spec_text:
        findings.append("blocksOfflinePlay is not constantly false")

    for label, text in (("spec", spec_text), ("engine", engine_text)):
        if BANNED_IMPORTS.search(text):
            findings.append(f"{label}: imports a platform framework")
        if FLOAT_TYPES.search(text):
            findings.append(f"{label}: uses a floating-point type")
        if WALL_CLOCK.search(text):
            findings.append(f"{label}: reads the wall clock")
        if MONEY.search(text):
            findings.append(f"{label}: writes a currency sign")
        declared = set(re.findall(r"\b(?:struct|enum|class|protocol|typealias) (\w+)", text))
        for name in declared & TAKEN_NAMES:
            findings.append(f"{label}: {name} is already declared by decision 1522")
        for name in declared:
            if not (name.startswith("IAPRetryNotification") or name in NAMESPACES or name in {"Spec", "CodingKeys"}):
                findings.append(f"{label}: type {name} is not named for this contract")
    for label, text in (("spec", spec_text), ("engine", engine_text), ("decision", doc_text)):
        for word in FORBIDDEN:
            if word in text:
                findings.append(f"{label}: contains a forbidden word")

    if not doc_text.startswith(HEADING + "\n"):
        findings.append("decision heading")
    for needle in (
        "舊版功能與外部專案查核", "1522", "1525", "1526", "1557", "exactMath", "gameDefault", "--pending",
        "startHour > endHour", "baseBackoffSec * 2^min(attempt, maxBackoffExponent)", "08:05",
    ):
        if needle not in doc_text:
            findings.append(f"decision lacks {needle}")
    return findings


def read_all() -> tuple[str, str, str]:
    return (SPEC_PATH.read_text(encoding="utf-8"), ENGINE_PATH.read_text(encoding="utf-8"),
            DOC_PATH.read_text(encoding="utf-8"))


def cmd_check() -> int:
    findings = audit(*read_all())
    for finding in findings:
        print("FAIL", finding)
    if findings:
        return 1
    print("decision 1560: 16 cases recomputed, 12 scenarios linked, pin and decision match")
    return 0


def cmd_pending() -> int:
    spec = parse_spec(SPEC_PATH.read_text(encoding="utf-8"))
    for basis in ("exactMath", "gameDefault"):
        print(f"[{basis}]")
        for key, b, value, note in spec["pending"]:
            if b == basis:
                print(f"  {key} = {value}  ({note})")
    return 0


def cmd_print_lines() -> int:
    spec = parse_spec(SPEC_PATH.read_text(encoding="utf-8"))
    lines = [run_case(spec["consts"], cid, script) for cid, script, _ in spec["cases"]]
    print("\n".join(lines))
    print(f"pin 0x{fnv1a64(chr(10).join(lines)):016X}")
    return 0


# ---------------------------------------------------------------- self-test


def tampers(spec: str, engine: str, doc: str):
    def sub(text: str, old: str, new: str) -> str:
        if old not in text:
            raise AssertionError(f"tamper anchor missing: {old}")
        return text.replace(old, new, 1)

    yield "base backoff", sub(spec, "baseBackoffSec = 15", "baseBackoffSec = 20"), engine, doc
    yield "retry cap", sub(spec, "maxRetriesPerDay = 8", "maxRetriesPerDay = 9"), engine, doc
    yield "grace", sub(spec, "askToBuyGraceHours = 72", "askToBuyGraceHours = 48"), engine, doc
    yield "quiet start", sub(spec, "quietStartHour = 22", "quietStartHour = 23"), engine, doc
    yield "daily budget", sub(spec, "maxNotificationsPerRolling24h = 1", "maxNotificationsPerRolling24h = 2"), engine, doc
    yield "expected line", sub(spec, "next=1045", "next=1046"), engine, doc
    yield "pin", sub(spec, "expectedLinesFNV1a64: UInt64 = 0x", "expectedLinesFNV1a64: UInt64 = 0x1"), engine, doc
    yield "pending value", sub(spec, 'value: "14", note', 'value: "7", note'), engine, doc
    yield "scenario link", sub(spec, 'caseIDs: ["C16"]', 'caseIDs: []'), engine, doc
    yield "float", spec, engine + "\nlet ratio: Double = 0\n", doc
    yield "wall clock", spec, engine + "\nlet now = Date()\n", doc
    yield "import", spec, "import UserNotifications\n" + engine, doc
    yield "money", spec + '\n// let price = "' + "$" + '12"\n', engine, doc
    yield "name clash", spec + "\npublic struct IAPProduct {}\n", engine, doc
    yield "forbidden word", spec, engine, doc + "\n" + FORBIDDEN[2] + "\n"
    yield "heading", spec, engine, doc.replace("### 1560.", "### 1561.", 1)
    yield "doc line", spec, engine, sub(doc, "at=115500", "at=115501")
    yield "offline play", sub(spec, "blocksOfflinePlay: Bool { false }", "blocksOfflinePlay: Bool { true }"), engine, doc


def selftest() -> int:
    failures: list[str] = []

    def expect(name: str, condition: bool) -> None:
        if not condition:
            failures.append(name)

    consts = {**EXACT_MATH, **GAME_DEFAULTS}
    model = Model(consts)
    expect("fnv empty", fnv1a64("") == FNV_OFFSET)
    expect("fnv a", fnv1a64("a") == 0xAF63DC4C8601EC8C)
    expect("backoff table", [model.delay(a) for a in range(9)] == [15, 30, 60, 120, 240, 480, 960, 1800, 1800])
    expect("backoff large", model.delay(10_000) == 1800)
    expect("backoff negative", _raises(lambda: model.delay(-1)))
    expect("quiet cross", [model.is_quiet(h, 22, 8) for h in (21, 22, 23, 0, 7, 8)] == [0, 1, 1, 1, 1, 0])
    expect("quiet day", [model.is_quiet(h, 13, 15) for h in (12, 13, 14, 15)] == [0, 1, 1, 0])
    expect("quiet none", model.is_quiet(5, 6, 6) == 0)
    expect("quiet hour range", _raises(lambda: model.is_quiet(24, 22, 8)))
    expect("2330 map dropped", model.notify("mapDownloadComplete", 84600, 84600, 0, 1, 1, []) == ("discardedExpired", None))
    expect("0600 map deferred", model.notify("mapDownloadComplete", 21600, 21600, 0, 1, 1, []) == ("deferredUntilQuietEnd", 29100))
    expect("cap", model.notify("dailyChallengeReminder", 36000, 90000, 0, 1, 1, [86400])[0] == "rejectedRollingCap")
    expect("cap exact 24h", model.notify("dailyChallengeReminder", 36000, 172800, 0, 1, 1, [86400])[0] == "deliverNow")
    expect("first launch", model.perm("notDetermined", 0, 0, None, 0) == "noOptInYet")
    expect("cooldown edge", model.perm("notDetermined", 1, 0, 0, 14 * 86400) == "allowPrePrompt")
    q = Model(consts)
    q.enq(7, "offlineCachedReceipt", 0)
    expect("duplicate", _raises(lambda: q.enq(7, "offlineCachedReceipt", 1)))
    expect("backwards", _raises(lambda: q.tick(7, -1)) and q.get(7)["last"] == 0)

    base = read_all()
    findings = audit(*base)
    expect("repository passes: " + "; ".join(findings), not findings)
    for name, spec, engine, doc in tampers(*base):
        if not audit(spec, engine, doc):
            failures.append(f"tamper not caught: {name}")

    for failure in failures:
        print("FAIL", failure)
    if failures:
        return 1
    print("selftest: all checks and 18 tampers caught")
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
    if args.check:
        return cmd_check()
    if args.selftest:
        return selftest()
    if args.pending:
        return cmd_pending()
    return cmd_print_lines()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
