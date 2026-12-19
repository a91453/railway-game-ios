#!/usr/bin/env python3
"""Decision 1522 (aligned by Decision 1649 / IAP-0b and Decision 1656): audit of
the App Store 1.0 region-unlock entitlement contract.

Reads Sources/GamePresentation/AppStoreIAPEntitlementSpec.swift,
Sources/GamePresentation/AppStoreIAPEntitlementEngine.swift and
docs/decisions/1656.md, recomputes the sixteen standard cases with the same
integer and set rules (an independent Python copy of the engine), and checks
them verbatim against the Swift registry, its FNV-1a 64 pin and the decision.

  --check     the contract (exit 1 on any finding)
  --selftest  the script's own tests and its tamper tests (every tamper must be caught)
  --pending   the ratified IAP-0 decisions and remaining owner-pending values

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

SPEC_PATH = ROOT / "Sources/GamePresentation/AppStoreIAPEntitlementSpec.swift"
ENGINE_PATH = ROOT / "Sources/GamePresentation/AppStoreIAPEntitlementEngine.swift"
TESTS_PATH = ROOT / "Tests/GamePresentationTests/AppStoreIAPEntitlementTests.swift"
DOC_PATH = ROOT / "docs/decisions/1656.md"

HEADING = (
    "### 1656. 對齊 AppStoreIAPEntitlementEngine 退款區禁轉免費首區保護並遷移兩支 IAP 審計腳本至共用衛生摘要"
    "（2026-12-20）"
)
REGIONS = ["taiwan", "hongKong", "kyushuYamaguchi", "kansai"]
KINDS = ["starterFreeRegion", "allRegionsBundle"]
STARTER_SOURCES = [
    "launcherPreferencesFreeMap",
    "keychainFreeMap",
    "airRoutesOpenedFirst",
    "earliestRealWorldSave",
    "unselectedFirstLaunch",
]
STATES = ["verifiedActive", "pendingAskToBuy", "revokedRefunded", "unverifiedSignatureRejected"]
SAVE_STATUSES = ["playable", "existingSavePlayableNewGameLocked", "notOwned"]
RESTORE_OUTCOMES = ["restoredCount", "noPurchasesFound", "networkUnavailableKeptLocalCache"]
ACCESS = ["verifiedOnline", "cachedPlayable", "cachedPlayableReverifyWhenOnline"]
VERDICTS = [
    "allowedPurchase", "allowedFreeClaim", "alreadyOwnedBlocked",
    "awaitingApprovalBlocked", "refundedRegionNotEligible",
    "starterAlreadyLockedBlocked", "notPurchasable",
]
NAMESPACES = {"AppStoreIAPEntitlementRegistry", "AppStoreIAPEntitlementEngine"}
REQUIRED_RESOLVED = {
    "productLineup",
    "allRegionsBundlePriceMinorUnits",
    "trainCatalogAndTrademarkPolicy",
    "revokedSavePolicy",
    "starterRegionChoice",
}
REQUIRED_PENDING = {
    "appStoreProductIdentifiers",
    "familySharingEnrollment",
    "legacyFreeUpgradeFirstLockedBuild",
}
FLOAT_TYPES = re.compile(r"\b(Double|Float|Float32|Float64|Float80|CGFloat|Decimal|NSDecimalNumber)\b")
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
    return re.findall(r"^\s*case (\w+)", match.group(1), re.M)


def int_constant(text: str, name: str) -> int:
    match = re.search(r"static let " + name + r"(?:: (?:Int64|Int))? = ([0-9_]+)\s*$", text, re.M)
    if not match:
        raise AuditError(f"constant {name} not found")
    return int(match.group(1).replace("_", ""))


def parse_spec(text: str) -> dict:
    spec = {
        "regions": enum_cases(text, "IAPRegion"),
        "kinds": enum_cases(text, "IAPProductKind"),
        "starterSources": enum_cases(text, "IAPStarterRegionSource"),
        "states": enum_cases(text, "IAPTransactionState"),
        "verdicts": enum_cases(text, "IAPPurchaseVerdict"),
        "saveStatuses": enum_cases(text, "IAPSaveStatus"),
        "saveActions": enum_cases(text, "IAPSaveFileAction"),
        "access": enum_cases(text, "IAPOfflineAccess"),
        "restore": [c for c in enum_cases(text, "IAPRestoreOutcome")],
    }
    for name in (
        "offlineGraceDays",
        "secondsPerDay",
        "allRegionsBundleEarlyBirdPriceMinorUnits",
        "allRegionsBundleExpansionPriceMinorUnits",
        "allRegionsBundlePriceMinorUnits",
        "saveFilesDeletedByEngine",
        "decisionNumber",
        "alignedDecisionNumber",
    ):
        spec[name] = int_constant(text, name)
    spec["resolved"] = [
        {"key": k, "option": o, "value": v, "note": n}
        for k, o, v, n in re.findall(
            r'IAPResolvedOwnerDecision\(key: "([^"]*)", option: "([^"]*)", value: "([^"]*)", note: "([^"]*)"\)',
            text,
        )
    ]
    spec["pending"] = [
        {"key": k, "gameDefault": g, "note": n}
        for k, g, n in re.findall(
            r'IAPPendingOwnerDecision\(key: "([^"]*)", gameDefault: "([^"]*)", note: "([^"]*)"\)',
            text,
        )
    ]
    spec["scenarios"] = [
        {"id": i, "title": t, "caseID": c}
        for i, t, c in re.findall(
            r'IAPReviewScenario\(id: "([^"]*)", title: "([^"]*)", caseID: "([^"]*)"\)',
            text,
        )
    ]
    spec["cases"] = [
        {"id": i, "title": t, "script": s, "expected": e}
        for i, t, s, e in re.findall(
            r'IAPStandardCase\(id: "([^"]*)", title: "([^"]*)", script: "([^"]*)", expected: "([^"]*)"\)',
            text,
        )
    ]
    digest = re.search(r"standardCasesDigestFNV1a64: UInt64 = 0x([0-9A-Fa-f_]+)", text)
    if not digest:
        raise AuditError("standardCasesDigestFNV1a64 not found")
    spec["digest"] = int(digest.group(1).replace("_", ""), 16)
    return spec


def parse_ranks(engine_text: str) -> dict[str, int]:
    match = re.search(r"// stateRank:begin(.*?)// stateRank:end", engine_text, re.S)
    if not match:
        raise AuditError("stateRank block not found in the engine")
    return {name: int(rank) for name, rank in re.findall(r"case \.(\w+): return (\d+)", match.group(1))}


def doc_block(doc_text: str) -> list[str]:
    match = re.search(r"```text-iap-entitlement\n(.*?)```", doc_text, re.S)
    return match.group(1).splitlines() if match else []


# ---------------------------------------------------------------- the engine, again


class Model:
    def __init__(self, spec: dict, ranks: dict[str, int]):
        self.regions = spec["regions"]
        self.ranks = ranks
        self.grace = spec["offlineGraceDays"] * spec["secondsPerDay"]
        self.day = spec["secondsPerDay"]
        self.bundle_price = spec["allRegionsBundlePriceMinorUnits"]

    # products are (kind, region-or-None)
    def product(self, key: str):
        if key == "allRegionsBundle":
            return ("allRegionsBundle", None)
        parts = key.split(".")
        if len(parts) != 2 or parts[0] != "starterFreeRegion" or parts[1] not in self.regions:
            raise AuditError(f"bad product {key!r}")
        return (parts[0], parts[1])

    @staticmethod
    def is_storekit(product) -> bool:
        return product[0] == "allRegionsBundle"

    @staticmethod
    def key_of(product) -> str:
        return product[0] if product[1] is None else f"{product[0]}.{product[1]}"

    def sort_index(self, product) -> int:
        kind, region = product
        if kind == "starterFreeRegion":
            return self.regions.index(region)
        return len(self.regions)

    @staticmethod
    def resolve_starter(fallback: dict) -> tuple[str | None, str]:
        for key, source in (
            ("prefs", "launcherPreferencesFreeMap"),
            ("keychain", "keychainFreeMap"),
            ("airroute", "airRoutesOpenedFirst"),
            ("save", "earliestRealWorldSave"),
        ):
            if fallback.get(key) is not None:
                return fallback[key], source
        return None, "unselectedFirstLaunch"

    def merge(self, events):
        groups: dict[tuple[int, int], list] = {}
        for event in events:
            groups.setdefault(event[0], []).append(event)
        records, rejected, conflicts = [], 0, 0
        for key in sorted(groups):
            trusted = [
                e for e in groups[key]
                if e[2] != "unverifiedSignatureRejected" and key[0] > 0 and key[1] >= 0
            ]
            if not trusted:
                rejected += 1
                continue
            if any(e[1] != trusted[0][1] for e in trusted):
                conflicts += 1
                continue
            state = trusted[0][2]
            for e in trusted:
                if self.ranks[e[2]] > self.ranks[state]:
                    state = e[2]
            records.append((key, trusted[0][1], state))
        return records, rejected, conflicts

    def snapshot(self, events, fallback: dict | None = None) -> dict:
        fallback = fallback or {}
        records, rejected, conflicts = self.merge(events)
        fb_region, fb_source = self.resolve_starter(fallback)
        paid_storekit = [
            r for r in records
            if self.is_storekit(r[1]) and r[2] in ("verifiedActive", "revokedRefunded")
        ]
        starters = [r for r in records if r[1][0] == "starterFreeRegion"]
        live = sorted(
            (
                r for r in starters
                if r[2] == "verifiedActive"
                and not any(p[0][1] <= r[0][1] for p in paid_storekit)
            ),
            key=lambda r: (r[0][1], r[0][0]),
        )
        if fb_region is not None:
            starter, source = fb_region, fb_source
        elif live:
            starter, source = live[0][1][1], "keychainFreeMap"
        else:
            starter, source = None, "unselectedFirstLaunch"
        locked = (
            (fb_region is not None)
            or bool(live)
            or any(r[2] == "revokedRefunded" for r in starters)
        )
        active = [r for r in records if r[2] == "verifiedActive"]
        active_storekit = [r for r in active if self.is_storekit(r[1])]
        bundle = any(r[1][0] == "allRegionsBundle" for r in active_storekit)
        owned = [g for g in self.regions if g == starter or bundle]
        revoked = [r for r in records if r[2] == "revokedRefunded"]
        revoked_regions: set[str] = set()
        for r in revoked:
            if r[1][1] is None:
                revoked_regions.update(self.regions)
            else:
                revoked_regions.add(r[1][1])
        saves = []
        for g in self.regions:
            if g in owned:
                saves.append((g, "playable"))
            elif g in revoked_regions:
                saves.append((g, "existingSavePlayableNewGameLocked"))
        pending = [r[1] for r in records if r[2] == "pendingAskToBuy" and not self.is_owned(r[1], set(owned))]
        return {
            "owned": owned,
            "starter": starter,
            "source": source,
            "locked": locked,
            "bundle": bundle,
            "pending": self.sorted_unique(pending),
            "revoked": self.sorted_unique([r[1] for r in revoked]),
            "revoked_regions": [g for g in self.regions if g in revoked_regions],
            "saves": saves,
            "rejected": rejected,
            "conflicts": conflicts,
        }

    def is_owned(self, product, owned: set) -> bool:
        return product[1] in owned if product[1] is not None else len(owned) == len(self.regions)

    def sorted_unique(self, products):
        return sorted(set(products), key=self.sort_index)

    @staticmethod
    def lst(items) -> str:
        return ",".join(items) if items else "-"

    def fmt_snap(self, s: dict) -> str:
        return (
            f"snap owned={self.lst(s['owned'])} starter={s['starter'] or '-'}"
            f" source={s['source']} locked={int(s['locked'])}"
            f" bundle={int(s['bundle'])} pending={self.lst([self.key_of(p) for p in s['pending']])}"
            f" revoked={self.lst([self.key_of(p) for p in s['revoked']])}"
            f" saves={self.lst([f'{g}:{st}' for g, st in s['saves']])}"
            f" rejected={s['rejected']} conflicts={s['conflicts']}"
        )

    def buy(self, product, events, fallback: dict | None = None) -> str:
        key = self.key_of(product)
        s = self.snapshot(events, fallback)
        owned = set(s["owned"])
        if not self.is_storekit(product):
            return f"buy {key}=notPurchasable charge=0"
        if self.is_owned(product, owned):
            return f"buy {key}=alreadyOwnedBlocked charge=0"
        if product in s["pending"]:
            return f"buy {key}=awaitingApprovalBlocked charge=0"
        return f"buy {key}=allowedPurchase charge={self.bundle_price}"

    def run(self, case_id: str, script: str) -> str:
        events: list = []
        fetched: list = []
        fallback: dict = {}
        last = 0
        out = [case_id]
        for command in script.split(";"):
            words = command.split()
            if not words:
                continue
            verb, args = words[0], words[1:]
            if verb in ("ev", "fetch"):
                if len(args) != 4 or args[3] not in self.ranks:
                    raise AuditError(f"bad command {command!r}")
                event = ((int(args[0]), int(args[1])), self.product(args[2]), args[3])
                (events if verb == "ev" else fetched).append(event)
            elif verb == "verified":
                if len(args) != 1:
                    raise AuditError(f"bad command {command!r}")
                last = int(args[0])
            elif verb == "fallback":
                if len(args) != 2 or args[0] not in ("prefs", "keychain", "airroute", "save") or args[1] not in self.regions:
                    raise AuditError(f"bad command {command!r}")
                fallback[args[0]] = args[1]
            elif verb == "claim":
                if len(args) != 1 or args[0] not in self.regions:
                    raise AuditError(f"bad command {command!r}")
                region = args[0]
                s = self.snapshot(events, fallback)
                if region in s["owned"]:
                    verdict = "alreadyOwnedBlocked"
                elif region in s["revoked_regions"]:
                    verdict = "refundedRegionNotEligible"
                elif s["locked"]:
                    verdict = "starterAlreadyLockedBlocked"
                else:
                    verdict = "allowedFreeClaim"
                    fallback["prefs"] = region
                    fallback["keychain"] = region
                out.append(f"claim {region}={verdict}")
            elif verb == "buy":
                if len(args) != 1:
                    raise AuditError(f"bad command {command!r}")
                out.append(self.buy(self.product(args[0]), events, fallback))
            elif verb == "restore":
                if len(args) != 2:
                    raise AuditError(f"bad command {command!r}")
                network, now = args[0], int(args[1])
                if network == "online":
                    count = sum(
                        1 for r in self.merge(fetched)[0]
                        if r[2] == "verifiedActive" and self.is_storekit(r[1])
                    )
                    events.extend(fetched)
                    last = max(last, now)
                    out.append(f"restore=restoredCount({count})" if count else "restore=noPurchasesFound")
                else:
                    out.append("restore=networkUnavailableKeptLocalCache")
                fetched = []
            elif verb == "access":
                if len(args) != 2:
                    raise AuditError(f"bad command {command!r}")
                network, now = args[0], int(args[1])
                elapsed = max(0, now - last)
                days = elapsed // self.day
                regions = self.lst(self.snapshot(events, fallback)["owned"])
                if network == "online":
                    last = max(last, now)
                    access = "verifiedOnline"
                else:
                    access = "cachedPlayable" if elapsed <= self.grace else "cachedPlayableReverifyWhenOnline"
                out.append(f"{network}={access} days={days} regions={regions}")
            elif verb == "replay":
                if args:
                    raise AuditError(f"bad command {command!r}")
                before = self.snapshot(events, fallback)
                events = events + list(reversed(events))
                out.append("replay=stable" if self.snapshot(events, fallback) == before else "replay=diverged")
            elif verb == "snap":
                if args:
                    raise AuditError(f"bad command {command!r}")
                out.append(self.fmt_snap(self.snapshot(events, fallback)))
            else:
                raise AuditError(f"unknown command {verb!r}")
        return "|".join(out)


# ---------------------------------------------------------------- the audit


def audit(
    spec_text: str,
    engine_text: str,
    doc_text: str,
    test_text: str | None = None,
    audit_text: str | None = None,
    *,
    digests=FORBIDDEN,
) -> list[str]:
    errors: list[str] = []
    try:
        spec = parse_spec(spec_text)
        ranks = parse_ranks(engine_text)
    except AuditError as error:
        return [str(error)]

    for label, text in (("spec", spec_text), ("engine", engine_text)):
        imports = re.findall(r"^\s*import\s+(\S+)", text, re.M)
        if imports != ["Foundation"]:
            errors.append(f"{label}: imports {imports}, only Foundation allowed")
        if FLOAT_TYPES.search(text):
            errors.append(f"{label}: floating-point type {FLOAT_TYPES.search(text).group(1)}")
        for name, conformances in re.findall(r"public (?:struct|enum) (\w+)([^{]*)\{", text):
            if name not in NAMESPACES and "Sendable" not in conformances:
                errors.append(f"{label}: {name} is not Sendable")

    for field, expected in (
        ("regions", REGIONS),
        ("kinds", KINDS),
        ("starterSources", STARTER_SOURCES),
        ("states", STATES),
        ("verdicts", VERDICTS),
        ("saveStatuses", SAVE_STATUSES),
        ("access", ACCESS),
        ("restore", RESTORE_OUTCOMES),
    ):
        if spec[field] != expected:
            errors.append(f"{field}: {spec[field]} != {expected}")
    if spec["saveActions"] != ["keepUntouched"]:
        errors.append(f"save file actions {spec['saveActions']}: the engine must never delete a save")
    for name, value in (
        ("offlineGraceDays", 36500),
        ("secondsPerDay", 86400),
        ("allRegionsBundleEarlyBirdPriceMinorUnits", 15000),
        ("allRegionsBundleExpansionPriceMinorUnits", 22000),
        ("allRegionsBundlePriceMinorUnits", 15000),
        ("saveFilesDeletedByEngine", 0),
        ("decisionNumber", 1522),
        ("alignedDecisionNumber", 1649),
    ):
        if spec[name] != value:
            errors.append(f"{name} = {spec[name]}, contract says {value}")

    if sorted(ranks) != sorted(STATES):
        errors.append(f"stateRank covers {sorted(ranks)}")
        return errors
    if not (
        ranks["unverifiedSignatureRejected"] < ranks["pendingAskToBuy"]
        < ranks["verifiedActive"] < ranks["revokedRefunded"]
    ):
        errors.append(f"stateRank order broken: {ranks}")

    resolved_keys = {r["key"] for r in spec["resolved"]}
    if not REQUIRED_RESOLVED <= resolved_keys:
        errors.append(f"resolved lacks {sorted(REQUIRED_RESOLVED - resolved_keys)}")
    resolved_by_key = {r["key"]: r["value"] for r in spec["resolved"]}
    if resolved_by_key.get("allRegionsBundlePriceMinorUnits") != str(spec["allRegionsBundlePriceMinorUnits"]):
        errors.append("resolved allRegionsBundlePriceMinorUnits disagrees with constant")
    if resolved_by_key.get("productLineup") != "singleAllRegionsBundle":
        errors.append("resolved productLineup must be singleAllRegionsBundle")
    if resolved_by_key.get("revokedSavePolicy") != "existingSavePlayableNewGameLocked":
        errors.append("resolved revokedSavePolicy must be existingSavePlayableNewGameLocked")

    pending_keys = {p["key"] for p in spec["pending"]}
    if not REQUIRED_PENDING <= pending_keys:
        errors.append(f"pending lacks {sorted(REQUIRED_PENDING - pending_keys)}")
    for item in spec["pending"]:
        if not item["gameDefault"]:
            errors.append(f"pending {item['key']} has no gameDefault")

    case_ids = [c["id"] for c in spec["cases"]]
    if case_ids != [f"C{n:02d}" for n in range(1, 17)]:
        errors.append(f"standard cases {case_ids}, need C01..C16 once each")
    scenario_ids = [s["id"] for s in spec["scenarios"]]
    if scenario_ids != [f"S{n:02d}" for n in range(1, 13)]:
        errors.append(f"scenarios {scenario_ids}, need S01..S12 once each")
    for scenario in spec["scenarios"]:
        if scenario["caseID"] not in case_ids:
            errors.append(f"scenario {scenario['id']} points to missing case {scenario['caseID']}")

    model = Model(spec, ranks)
    lines = []
    for item in spec["cases"]:
        try:
            line = model.run(item["id"], item["script"])
        except (AuditError, ValueError, IndexError) as error:
            errors.append(f"{item['id']}: script fails: {error}")
            continue
        lines.append(line)
        if line != item["expected"]:
            errors.append(f"{item['id']}: expected\n  {item['expected']}\nrecomputed\n  {line}")
    if fnv1a64("\n".join(lines)) != spec["digest"]:
        errors.append(f"digest pin 0x{spec['digest']:016x} != recomputed 0x{fnv1a64(chr(10).join(lines)):016x}")

    doc_lines = doc_text.splitlines()
    if not doc_lines or doc_lines[0] != HEADING:
        errors.append("decision heading differs")
    if doc_block(doc_text) != lines:
        errors.append("decision text-iap-entitlement block differs from the sixteen expected lines")
    if f"0x{spec['digest']:016x}" not in doc_text.lower():
        errors.append("decision does not quote the FNV-1a 64 digest")
    for needle in (
        "1522",
        "1569",
        "1649",
        "1A",
        "2A",
        "3A",
        "4A",
        "5A",
        "existingSavePlayableNewGameLocked",
        "launcherPreferencesFreeMap",
        "refundedRegionNotEligible",
        "--pending",
    ):
        if needle not in doc_text:
            errors.append(f"decision lacks {needle!r}")

    for label, text in (
        ("spec", spec_text),
        ("engine", engine_text),
        ("decision", doc_text),
        ("tests", test_text or ""),
        ("audit", audit_text or ""),
    ):
        if contains_forbidden(text, digests):
            errors.append(f"{label}: forbidden word")
    return errors


def read_all() -> tuple[str, str, str]:
    return (
        SPEC_PATH.read_text(encoding="utf-8"),
        ENGINE_PATH.read_text(encoding="utf-8"),
        DOC_PATH.read_text(encoding="utf-8"),
    )


def read_tests() -> str | None:
    return TESTS_PATH.read_text(encoding="utf-8") if TESTS_PATH.exists() else None


def read_self() -> str:
    return Path(__file__).read_text(encoding="utf-8")


def cmd_check() -> int:
    errors = audit(*read_all(), read_tests(), read_self())
    for error in errors:
        print(f"FAIL {error}")
    if errors:
        return 1
    spec = parse_spec(read_all()[0])
    print(
        f"OK decision 1522 (aligned 1649 / 1656): {len(spec['cases'])} standard cases verbatim, "
        f"{len(spec['scenarios'])} scenarios, digest 0x{spec['digest']:016x}, "
        f"{len(spec['resolved'])} resolved IAP-0 decisions, {len(spec['pending'])} pending ASC values"
    )
    return 0


def cmd_pending() -> int:
    spec = parse_spec(read_all()[0])
    print("Decision 1522 / 1649 ratified IAP-0 decisions:")
    for item in spec["resolved"]:
        print(f"  [{item['option']}] {item['key']} = {item['value']} - {item['note']}")
    print("Remaining values waiting for App Store Connect / release setup:")
    for item in spec["pending"]:
        print(f"  {item['key']}: gameDefault {item['gameDefault']} - {item['note']}")
    return 0


def tampers(spec: str, engine: str, doc: str):
    """(name, spec, engine, doc) variants that each must fail."""
    def sub(text: str, old: str, new: str, count: int = 1) -> str:
        if old not in text:
            raise AuditError(f"tamper anchor missing: {old[:40]!r}")
        return text.replace(old, new, count)

    parsed = parse_spec(spec)
    for item in parsed["cases"]:
        expected = item["expected"]
        broken = expected.replace("=", "=x", 1) if "=" in expected else expected + "x"
        yield f"expected {item['id']}", sub(spec, f'expected: "{expected}"', f'expected: "{broken}"'), engine, doc
    yield "grace 365", sub(spec, "offlineGraceDays: Int64 = 36500", "offlineGraceDays: Int64 = 365"), engine, doc
    yield "day length", sub(spec, "secondsPerDay: Int64 = 86400", "secondsPerDay: Int64 = 86000"), engine, doc
    yield "early bird price", sub(spec, "allRegionsBundleEarlyBirdPriceMinorUnits: Int64 = 15000", "allRegionsBundleEarlyBirdPriceMinorUnits: Int64 = 15001"), engine, doc
    yield "expansion price", sub(spec, "allRegionsBundleExpansionPriceMinorUnits: Int64 = 22000", "allRegionsBundleExpansionPriceMinorUnits: Int64 = 23000"), engine, doc
    yield "bundle price", sub(spec, "allRegionsBundlePriceMinorUnits: Int64 = 15000", "allRegionsBundlePriceMinorUnits: Int64 = 39000"), engine, doc
    yield "import StoreKit", spec, sub(engine, "import Foundation", "import Foundation\nimport StoreKit"), doc
    yield "import SwiftUI", sub(spec, "import Foundation", "import SwiftUI"), engine, doc
    yield "Double in engine", spec, sub(engine, "let days = elapsed", "let ratio: Double = 0\n        let days = elapsed"), doc
    yield "Float in spec", sub(spec, "public static let offlineGraceDays", "public static let ratio: Float = 0\n    public static let offlineGraceDays"), engine, doc
    yield "region dropped", sub(spec, "    case kansai\n", "", 1), engine, doc
    yield "unlaunched region added", sub(spec, "    case kansai\n", "    case kansai\n    case japanTokyo\n", 1), engine, doc
    yield "regionPack reintroduced", sub(spec, "    case allRegionsBundle\n", "    case regionPack\n    case allRegionsBundle\n", 1), engine, doc
    yield "starter source dropped", sub(spec, "    case airRoutesOpenedFirst\n", "", 1), engine, doc
    yield "state renamed", sub(spec, "    case pendingAskToBuy\n", "    case pendingApproval\n"), engine, doc
    yield "4A save status dropped", sub(spec, "    case existingSavePlayableNewGameLocked\n", ""), engine, doc
    yield "delete action", sub(spec, "    case keepUntouched\n", "    case keepUntouched\n    case deleteSaveFile\n"), engine, doc
    yield "rank swapped", spec, sub(sub(engine, "case .verifiedActive: return 2", "case .verifiedActive: return 9"),
                                    "case .revokedRefunded: return 3", "case .revokedRefunded: return 2"), doc
    yield "unverified rank raised", spec, sub(engine, "case .unverifiedSignatureRejected: return 0", "case .unverifiedSignatureRejected: return 5"), doc
    yield "digest pin", re.sub(r"(standardCasesDigestFNV1a64: UInt64 = 0x)([0-9A-Fa-f_]+)", r"\g<1>0000000000000001", spec), engine, doc
    last_case = parsed["cases"][-1]
    yield "case dropped", sub(spec, f'IAPStandardCase(id: "{last_case["id"]}"', 'IAPStandardCaseRemoved(id: "C16"'), engine, doc
    yield "case id duplicated", sub(spec, 'IAPStandardCase(id: "C02"', 'IAPStandardCase(id: "C01"'), engine, doc
    yield "scenario dropped", sub(spec, 'IAPReviewScenario(id: "S12"', 'IAPReviewScenarioRemoved(id: "S12"'), engine, doc
    yield "scenario dangling", sub(spec, 'caseID: "C11"', 'caseID: "C99"'), engine, doc
    yield "resolved lineup changed", sub(spec, 'value: "singleAllRegionsBundle"', 'value: "fivePacksPlusBundle"'), engine, doc
    yield "resolved save policy changed", sub(spec, 'value: "existingSavePlayableNewGameLocked"', 'value: "readOnlyLockedUntilRepurchased"'), engine, doc
    yield "pending ASC key dropped", sub(spec, 'IAPPendingOwnerDecision(key: "appStoreProductIdentifiers"', 'IAPPendingOwnerDecision(key: "appStoreIds"'), engine, doc
    yield "pending gameDefault empty", sub(spec, 'gameDefault: "none"', 'gameDefault: ""'), engine, doc
    yield "heading", spec, engine, sub(doc, "### 1656.", "### 1657.")
    yield "doc line dropped", spec, engine, sub(doc, parsed["cases"][4]["expected"], "C05|")
    yield "doc lacks 4A", spec, engine, doc.replace("4A", "4B")
    yield "not Sendable", sub(spec, "public struct IAPLedger: Sendable, Equatable, Codable", "public struct IAPLedger: Equatable, Codable"), engine, doc
    yield "save files deleted", sub(spec, "saveFilesDeletedByEngine = 0", "saveFilesDeletedByEngine = 1"), engine, doc
    yield "restore outcome renamed", sub(spec, "    case noPurchasesFound\n", "    case nothingRestored\n"), engine, doc
    yield "verdict dropped", sub(spec, "    case alreadyOwnedBlocked\n", ""), engine, doc
    yield "refunded verdict dropped", sub(spec, "    case refundedRegionNotEligible\n", ""), engine, doc
    yield "script changed", sub(spec, "access offline 269205", "access offline 9269205"), engine, doc


def selftest() -> int:
    failures: list[str] = []

    def expect(name: str, condition: bool) -> None:
        if not condition:
            failures.append(name)

    expect("fnv empty", fnv1a64("") == 0xCBF29CE484222325)
    expect("fnv a", fnv1a64("a") == 0xAF63DC4C8601EC8C)
    expect("fnv foobar", fnv1a64("foobar") == 0x85944171F73967E8)

    spec_text, engine_text, doc_text = read_all()
    test_text, audit_text = read_tests(), read_self()
    spec = parse_spec(spec_text)
    ranks = parse_ranks(engine_text)
    model = Model(spec, ranks)

    expect("pristine passes", audit(spec_text, engine_text, doc_text, test_text, audit_text) == [])
    ev = lambda i, s, key, state: ((i, s), model.product(key), state)  # noqa: E731
    one = [ev(5, 10, "allRegionsBundle", "verifiedActive"), ev(5, 10, "allRegionsBundle", "revokedRefunded")]
    expect("merge order free", model.merge(one) == model.merge(list(reversed(one))))
    expect("merge idempotent", model.merge(one + one) == model.merge(one))
    expect(
        "unverified cannot revoke",
        model.merge([
            ev(5, 10, "allRegionsBundle", "verifiedActive"),
            ev(5, 10, "allRegionsBundle", "unverifiedSignatureRejected"),
        ])[0][0][2] == "verifiedActive",
    )
    union = model.snapshot([
        ev(1, 1, "allRegionsBundle", "revokedRefunded"),
        ev(2, 2, "allRegionsBundle", "verifiedActive"),
    ])
    expect("union keeps all 4 regions", union["owned"] == REGIONS)
    expect("bundle early-bird charge", model.buy(("allRegionsBundle", None), []).endswith("charge=15000"))
    expect("starter not for sale", "notPurchasable" in model.buy(("starterFreeRegion", "taiwan"), []))
    expect("regionPack rejected", _raises(lambda: model.product("regionPack.taiwan")))
    expect("tokyo rejected", _raises(lambda: model.product("starterFreeRegion.japanTokyo")))
    expect("5-layer fallback order", model.resolve_starter({"airroute": "kyushuYamaguchi", "save": "kansai"}) == ("kyushuYamaguchi", "airRoutesOpenedFirst"))
    expect("bad command raises", _raises(lambda: model.run("X", "teleport")))

    refund_claim = model.run(
        "R1",
        "ev 3001 100 allRegionsBundle verifiedActive; ev 3001 100 allRegionsBundle revokedRefunded; claim taiwan; claim kansai; snap",
    )
    expect(
        "refunded bundle blocks unselected starter claim",
        "claim taiwan=refundedRegionNotEligible|claim kansai=refundedRegionNotEligible|snap owned=- starter=- source=unselectedFirstLaunch locked=0"
        in refund_claim,
    )
    single_revoked = model.run(
        "R2",
        "ev 1001 100 starterFreeRegion.taiwan revokedRefunded; claim taiwan; claim hongKong",
    )
    expect(
        "single-region revoked starter blocks refunded region and locks other region",
        single_revoked == "R2|claim taiwan=refundedRegionNotEligible|claim hongKong=starterAlreadyLockedBlocked",
    )
    post_refund_legacy = model.snapshot([
        ev(3001, 100, "allRegionsBundle", "verifiedActive"),
        ev(3001, 100, "allRegionsBundle", "revokedRefunded"),
        ev(9001, 250, "starterFreeRegion.kansai", "verifiedActive"),
    ])
    expect(
        "post-purchase legacy starter cannot reclaim refunded bundle",
        post_refund_legacy["owned"] == [] and post_refund_legacy["starter"] is None and not post_refund_legacy["locked"],
    )

    expect(
        "shared TEST_DIGESTS catches clean files",
        any("forbidden word" in e for e in audit(spec_text, engine_text, doc_text, test_text, audit_text, digests=TEST_DIGESTS)),
    )
    probe = "hygiene" + "_probe_1656"
    marker_digest = {len(probe): {sha256(probe.encode("utf-8")).hexdigest()}}
    expect("marker digest clean", audit(spec_text, engine_text, doc_text, test_text, audit_text, digests=marker_digest) == [])
    expect(
        "doc forbidden word caught",
        audit(spec_text, engine_text, doc_text + "\n" + probe.swapcase() + "\n", test_text, audit_text, digests=marker_digest)
        == ["decision: forbidden word"],
    )
    expect(
        "engine forbidden word caught",
        audit(spec_text, engine_text + "\n// " + probe + "\n", doc_text, test_text, audit_text, digests=marker_digest)
        == ["engine: forbidden word"],
    )
    expect(
        "spec forbidden word caught",
        audit(spec_text + "\n// " + probe + "\n", engine_text, doc_text, test_text, audit_text, digests=marker_digest)
        == ["spec: forbidden word"],
    )
    expect(
        "tests forbidden word caught",
        audit(spec_text, engine_text, doc_text, (test_text or "") + "\n// " + probe + "\n", audit_text, digests=marker_digest)
        == ["tests: forbidden word"],
    )
    expect(
        "audit forbidden word caught",
        audit(spec_text, engine_text, doc_text, test_text, audit_text + "\n# " + probe + "\n", digests=marker_digest)
        == ["audit: forbidden word"],
    )

    count = 0
    for name, s, e, d in tampers(spec_text, engine_text, doc_text):
        count += 1
        if not audit(s, e, d, digests={}):
            failures.append(f"tamper not caught: {name}")
    expect("at least 40 tampers", count >= 40)

    for failure in failures:
        print(f"FAIL {failure}")
    if failures:
        return 1
    print(f"OK selftest: {count} tampers all caught, reference model checks pass")
    return 0


def _raises(call) -> bool:
    try:
        call()
    except AuditError:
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
        spec_text = SPEC_PATH.read_text(encoding="utf-8")
        engine_text = ENGINE_PATH.read_text(encoding="utf-8")
        spec = parse_spec(spec_text)
        model = Model(spec, parse_ranks(engine_text))
        lines = [model.run(c["id"], c["script"]) for c in spec["cases"]]
        print("\n".join(lines))
        print(f"digest 0x{fnv1a64(chr(10).join(lines)):016x}")
        return 0
    if args.check:
        return cmd_check()
    if args.selftest:
        return selftest()
    return cmd_pending()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
