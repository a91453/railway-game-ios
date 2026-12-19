#!/usr/bin/env python3
"""Decision 1565 (aligned by Decision 1653 / IAP-0): audit of the App Store 1.0
deep-link, sandbox isolation and share-card contract.

Reads Sources/GamePresentation/AppStoreDeepLinkSandboxGuardSpec.swift,
Sources/GamePresentation/AppStoreDeepLinkSandboxGuardEngine.swift,
Sources/GamePresentation/AppStoreIAPEntitlementSpec.swift,
Tests/GamePresentationTests/AppStoreDeepLinkSandboxGuardTests.swift and
docs/decisions/1653.md, recomputes the eighteen standard cases with its own
copy of the rules (deep-link sanitizer, environment latch, share redactor),
and checks them verbatim against the Swift registry, its FNV-1a 64 pin and
the decision text.

  --check     the contract (exit 1 on any finding)
  --selftest  the model's own tests and the tamper tests (every tamper must be caught)
  --pending   every exactMath and gameDefault value, and what still waits

Standard library only.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC_PATH = ROOT / "Sources/GamePresentation/AppStoreDeepLinkSandboxGuardSpec.swift"
ENGINE_PATH = ROOT / "Sources/GamePresentation/AppStoreDeepLinkSandboxGuardEngine.swift"
TESTS_PATH = ROOT / "Tests/GamePresentationTests/AppStoreDeepLinkSandboxGuardTests.swift"
DOC_PATH = ROOT / "docs/decisions/1653.md"
IAP_SPEC_PATH = ROOT / "Sources/GamePresentation/AppStoreIAPEntitlementSpec.swift"

HEADING = (
    "### 1653. App Store 1.0 深層連結淨化白名單對齊 IAP-0 四區與單一全地圖解鎖"
    "（APPSTORE-DEEPLINK-SANDBOX-GUARD-ALIGN）"
)
EXPECTED_REGIONS = ["taiwan", "hongKong", "kyushuYamaguchi", "kansai"]
EXPECTED_PACKS = ["allRegionsBundle"]
EXPECTED_IAP_PRODUCT_KINDS = ["starterFreeRegion", "allRegionsBundle"]
REJECTED_FALLBACKS = ["ignoreSilently"]
EXPECTED_REGION_BINDING = r"AppStoreIAPEntitlementRegistry.regions.map(\.rawValue)"
EXPECTED_PACK_BINDING = r"AppStoreIAPEntitlementRegistry.storeKitProductKinds.map(\.rawValue)"
ACTIONS = ["openRegion", "openLine", "openDailyChallenge", "openStorePack"]
PARAMETERS = ["region", "line", "pack", "zoom", "day", "seed"]
ENVIRONMENTS = ["productionAppStore", "testFlightBeta", "storeKitSandbox", "appReviewDemo"]
REJECTIONS = [
    "emptyInput", "urlTooLong", "unknownScheme", "pathTraversal", "disallowedCharacter", "unknownHost",
    "unknownPath", "unknownAction", "malformedQuery", "tooManyParameters", "valueTooLong",
    "forbiddenSideEffect", "unknownParameter", "duplicateParameter", "missingParameter", "invalidValue",
    "outOfRange",
]
REQUIRED = {"openRegion": ["region"], "openLine": ["region", "line"], "openDailyChallenge": [], "openStorePack": ["pack"]}
OPTIONAL = {"openRegion": ["zoom"], "openLine": ["zoom"], "openDailyChallenge": ["day", "seed"], "openStorePack": []}
LANDING = {"openRegion": "mapCameraOnly", "openLine": "mapCameraOnly",
           "openDailyChallenge": "challengeSandboxSlot", "openStorePack": "storePageAwaitingTap"}
# environment: (revenue, leaderboard, saveTarget, demoUnlock, exportable): the contract, not read from Swift.
POLICY = {
    "productionAppStore": (True, True, "mainSave", False, True),
    "testFlightBeta": (False, False, "mainSave", False, True),
    "storeKitSandbox": (False, False, "previewSlot", False, False),
    "appReviewDemo": (False, False, "previewSlot", True, False),
}
EXACT_MATH = {
    "microDegreesPerDegree": 1_000_000, "latitudeLimitMicroDegrees": 90_000_000,
    "longitudeLimitMicroDegrees": 180_000_000, "uuidLength": 36, "seedMaximum": 4_294_967_295,
}
GAME_DEFAULTS = [
    "maxURLChars", "maxQueryValueChars", "maxQueryItems", "maxNumberDigits", "maxLineIDChars", "minZoomLevel",
    "maxZoomLevel", "dailyChallengeArchiveDays", "maxShareTextChars", "deviceHexRunMinimum",
    "coordinateFractionDigits",
]
CONTRACT_LIMITS = {"maxURLChars": 1024, "maxQueryValueChars": 128}
REQUIRED_PENDING = {"customScheme", "universalLinkHost", "maxURLChars", "maxQueryValueChars", "forbiddenShareMarkers"}
NAMESPACES = {"AppStoreDeepLinkSandboxGuardRegistry", "AppStoreDeepLinkSandboxGuardEngine"}
DOC_NEEDLES = ["舊版功能與既有契約邊界", "1522", "1526", "1535", "1560", "1565", "1649",
               "exactMath", "gameDefault", "--pending", "exportableToMainSave", "5.1.1"]
# Built from pieces so this file does not itself hold the words it bans.
FORBIDDEN = [
    "@" + "claude", "/" + "Users/", "chien" + "linyeh", "railway-assets" + "-private",
    "railway-reference" + "-private", "duet" + "-ultra", "Swift" + "RailMac", "update" + "/",
    "reference" + "_snapshot", "rail" + "-reference", "site_archive" + "_clean",
]
DOLLAR = chr(36)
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


# ---------------------------------------------------------------- parsing the Swift


def swift_unescape(text: str) -> str:
    out, i = [], 0
    while i < len(text):
        ch = text[i]
        if ch != "\\":
            out.append(ch)
            i += 1
            continue
        nxt = text[i + 1]
        if nxt in "\\\"'":
            out.append(nxt)
            i += 2
        elif nxt == "n":
            out.append("\n")
            i += 2
        elif nxt == "u":
            end = text.index("}", i)
            out.append(chr(int(text[i + 3:end], 16)))
            i = end + 1
        else:
            raise AuditError(f"unsupported escape \\{nxt}")
    return "".join(out)


STRING = r'"((?:[^"\\]|\\.)*)"'


def enum_cases(text: str, name: str) -> list[str]:
    match = re.search(r"public enum " + name + r"\b[^{]*\{(.*?)\n\}", text, re.S)
    if not match:
        raise AuditError(f"enum {name} not found")
    return re.findall(r"^    case (\w+)\s*$", match.group(1), re.M)


def int_constant(text: str, name: str) -> int:
    match = re.search(r"public static let " + name + r": Int64 = (-?[0-9_]+)\s*$", text, re.M)
    if not match:
        raise AuditError(f"constant {name} not found")
    return int(match.group(1).replace("_", ""))


def str_constant(text: str, name: str) -> str:
    match = re.search(r"public static let " + name + r": String = " + STRING, text)
    if not match:
        raise AuditError(f"string {name} not found")
    return swift_unescape(match.group(1))


def list_constant(text: str, name: str) -> list[str]:
    match = re.search(r"public static let " + name + r": \[String\] = \[(.*?)\]\s*$", text, re.S | re.M)
    if not match:
        raise AuditError(f"list {name} not found")
    return [swift_unescape(item) for item in re.findall(STRING, match.group(1))]


def derived_list_expr(text: str, name: str) -> str:
    match = re.search(r"public static let " + name + r": \[String\] = (.+?)\s*$", text, re.M)
    if not match:
        raise AuditError(f"derived list {name} not found")
    return match.group(1).strip()


def parse_iap_source(iap_spec_text: str) -> dict:
    regions = enum_cases(iap_spec_text, "IAPRegion")
    kinds = enum_cases(iap_spec_text, "IAPProductKind")
    match = re.search(r"public var isStoreKitProduct: Bool \{ self == \.(\w+) \}", iap_spec_text)
    if not match:
        raise AuditError("IAPProductKind.isStoreKitProduct not found")
    storekit_kind = match.group(1)
    storekit_packs = [kind for kind in kinds if kind == storekit_kind]
    return {
        "regions": regions,
        "productKinds": kinds,
        "storeKitProductKinds": storekit_packs,
    }


def parse_spec(text: str, iap_spec_text: str) -> dict:
    iap = parse_iap_source(iap_spec_text)
    spec: dict = {
        "actions": enum_cases(text, "DeepLinkSandboxAction"),
        "parameters": enum_cases(text, "DeepLinkSandboxParameter"),
        "environments": enum_cases(text, "DeepLinkSandboxEnvironment"),
        "rejections": enum_cases(text, "DeepLinkSandboxRejection"),
        "rejectedFallbacks": enum_cases(text, "DeepLinkSandboxRejectedFallback"),
        "allowedRegionExpr": derived_list_expr(text, "allowedRegionIDs"),
        "allowedPackExpr": derived_list_expr(text, "allowedPackIDs"),
        "allowedRegionIDs": iap["regions"],
        "allowedPackIDs": iap["storeKitProductKinds"],
        "iapProductKinds": iap["productKinds"],
    }
    for name in list(EXACT_MATH) + GAME_DEFAULTS + ["decisionNumber", "alignedDecisionNumber", "referenceTodayDayIndex"]:
        spec[name] = int_constant(text, name)
    for name in ("customScheme", "universalLinkScheme", "universalLinkHost", "universalLinkPathPrefix"):
        spec[name] = str_constant(text, name)
    for name in ("forbiddenSideEffectKeys", "traversalMarkers", "deviceKeys", "forbiddenShareMarkers"):
        spec[name] = list_constant(text, name)
    spec["constants"] = [
        {"name": n, "value": v, "source": s, "note": t}
        for n, v, s, t in re.findall(
            r'DeepLinkSandboxConstant\(name: "(\w+)", value: (\w+), source: \.(\w+), note: "([^"]*)"\)', text)
    ]
    spec["pending"] = [
        {"key": k, "gameDefault": g, "source": s, "note": n}
        for k, g, s, n in re.findall(
            r'DeepLinkSandboxPendingAssumption\(key: "([^"]*)", gameDefault: "([^"]*)", source: \.(\w+), '
            r'note: "([^"]*)"\)', text)
    ]
    spec["scenarios"] = [
        {"id": i, "title": t, "guideline": g, "caseIDs": re.findall(r'"([^"]*)"', c)}
        for i, t, g, c in re.findall(
            r'DeepLinkSandboxScenario\(id: "([^"]*)", title: "([^"]*)", guideline: "([^"]*)", '
            r'caseIDs: \[([^\]]*)\]\)', text)
    ]
    spec["cases"] = [
        {"id": i, "kind": k, "input": swift_unescape(n), "expected": swift_unescape(e)}
        for i, k, n, e in re.findall(
            r'DeepLinkSandboxAuditCase\(id: "([^"]*)", kind: \.(\w+), input: ' + STRING
            + r', expected: ' + STRING + r'\)', text)
    ]
    digest = re.search(r"standardCasesDigestFNV1a64: UInt64 = 0x([0-9A-Fa-f_]+)", text)
    if not digest:
        raise AuditError("standardCasesDigestFNV1a64 not found")
    spec["digest"] = int(digest.group(1).replace("_", ""), 16)
    return spec


def parse_param_table(spec_text: str, function: str) -> dict[str, list[str]]:
    match = re.search(r"func " + function + r"\(of action: DeepLinkSandboxAction\)[^{]*\{(.*?)\n    \}", spec_text, re.S)
    if not match:
        raise AuditError(f"{function} not found")
    return {a: re.findall(r"\.(\w+)", p) for a, p in re.findall(r"case \.(\w+): return \[([^\]]*)\]", match.group(1))}


def parse_landing(spec_text: str) -> dict[str, str]:
    match = re.search(r"func landing\(of action: DeepLinkSandboxAction\)[^{]*\{(.*?)\n    \}", spec_text, re.S)
    if not match:
        raise AuditError("landing(of:) not found")
    table: dict[str, str] = {}
    for actions, landing in re.findall(r"case ([.\w, ]+): return \.(\w+)", match.group(1)):
        for action in re.findall(r"\.(\w+)", actions):
            table[action] = landing
    return table


def parse_policy(engine_text: str) -> dict[str, tuple]:
    table = {}
    for env, rev, board, target, demo, export in re.findall(
            r"environment: \.(\w+), revenueAnalyticsAllowed: (true|false), leaderboardUploadAllowed: (true|false),"
            r"\s*saveTarget: \.(\w+), demoShowcaseUnlocked: (true|false), exportableToMainSave: (true|false)\)",
            engine_text):
        table[env] = (rev == "true", board == "true", target, demo == "true", export == "true")
    return table


# ---------------------------------------------------------------- the rules, again


def alower(text: str) -> str:
    return "".join(chr(ord(c) + 32) if "A" <= c <= "Z" else c for c in text)


def is_digit(c: str) -> bool:
    return "0" <= c <= "9"


def is_hex(c: str) -> bool:
    return is_digit(c) or "a" <= c <= "f" or "A" <= c <= "F"


def is_link_char(c: str) -> bool:
    return is_digit(c) or "a" <= c <= "z" or "A" <= c <= "Z" or c in "-._~/?=&"


class Model:
    def __init__(self, spec: dict):
        self.s = spec

    # --- deep links

    def parse_number(self, value: str):
        if not value or len(value) > self.s["maxNumberDigits"] or not all(is_digit(c) for c in value):
            return None
        if len(value) > 1 and value[0] == "0":
            return None
        return int(value)

    def is_line_slug(self, value: str) -> bool:
        if not value or not ("a" <= value[0] <= "z") or len(value) > self.s["maxLineIDChars"]:
            return False
        return all("a" <= c <= "z" or is_digit(c) or c == "-" for c in value)

    def sanitize(self, raw: str, today: int):
        s = self.s
        if raw == "":
            return ("rejected", "emptyInput")
        if len(raw) > s["maxURLChars"]:
            return ("rejected", "urlTooLong")
        sep = raw.find("://")
        if sep < 0:
            return ("rejected", "unknownScheme")
        scheme = alower(raw[:sep])
        is_custom = scheme == s["customScheme"]
        if not is_custom and scheme != s["universalLinkScheme"]:
            return ("rejected", "unknownScheme")
        tail = raw[sep + 3:]
        low = alower(tail)
        if any(marker in low for marker in s["traversalMarkers"]):
            return ("rejected", "pathTraversal")
        if not all(is_link_char(c) for c in tail):
            return ("rejected", "disallowedCharacter")
        if "?" in tail:
            q = tail.index("?")
            path_part, query = tail[:q], tail[q + 1:]
        else:
            path_part, query = tail, None
        if "/" in path_part:
            slash = path_part.index("/")
            authority, path = path_part[:slash], path_part[slash:]
        else:
            authority, path = path_part, ""
        if is_custom:
            action = authority
            if path not in ("", "/"):
                return ("rejected", "unknownPath")
        else:
            if alower(authority) != s["universalLinkHost"]:
                return ("rejected", "unknownHost")
            prefix = s["universalLinkPathPrefix"]
            if not path.startswith(prefix):
                return ("rejected", "unknownPath")
            rest = path[len(prefix):]
            if not rest or "/" in rest:
                return ("rejected", "unknownPath")
            action = rest
        if action not in ACTIONS:
            return ("rejected", "unknownAction")

        items: list[tuple[str, str]] = []
        if query:
            if "?" in query:
                return ("rejected", "malformedQuery")
            pieces = query.split("&")
            if len(pieces) > s["maxQueryItems"]:
                return ("rejected", "tooManyParameters")
            allowed = REQUIRED[action] + OPTIONAL[action]
            for piece in pieces:
                parts = piece.split("=")
                if len(parts) != 2 or not parts[0] or not parts[1]:
                    return ("rejected", "malformedQuery")
                key, value = parts
                if len(value) > s["maxQueryValueChars"]:
                    return ("rejected", "valueTooLong")
                if alower(key) in s["forbiddenSideEffectKeys"]:
                    return ("rejected", "forbiddenSideEffect")
                if key not in PARAMETERS or key not in allowed:
                    return ("rejected", "unknownParameter")
                if any(k == key for k, _ in items):
                    return ("rejected", "duplicateParameter")
                items.append((key, value))
        given = dict(items)
        for required in REQUIRED[action]:
            if required not in given:
                return ("rejected", "missingParameter")

        params: dict[str, str] = {}
        clamped: list[str] = []
        for name in PARAMETERS:
            if name not in given:
                continue
            value = given[name]
            if name == "region":
                if value not in s["allowedRegionIDs"]:
                    return ("rejected", "invalidValue")
                params[name] = value
            elif name == "line":
                if not self.is_line_slug(value):
                    return ("rejected", "invalidValue")
                params[name] = value
            elif name == "pack":
                if value not in s["allowedPackIDs"]:
                    return ("rejected", "invalidValue")
                params[name] = value
            else:
                number = self.parse_number(value)
                if number is None:
                    return ("rejected", "invalidValue")
                if name == "zoom":
                    kept = min(max(number, s["minZoomLevel"]), s["maxZoomLevel"])
                elif name == "day":
                    kept = min(max(number, today - (s["dailyChallengeArchiveDays"] - 1)), today)
                else:
                    if number > s["seedMaximum"]:
                        return ("rejected", "outOfRange")
                    kept = number
                if kept != number:
                    clamped.append(name)
                params[name] = str(kept)
        if action == "openDailyChallenge" and "day" not in params:
            params["day"] = str(today)
        return ("accepted", action, sorted(params.items()), sorted(clamped), LANDING[action])

    def format_link(self, case_id: str, raw: str, verdict) -> str:
        chars = f"chars={len(raw)}"
        if verdict[0] == "rejected":
            return " ".join([case_id, "verdict=rejected", f"reason={verdict[1]}", "action=none", "params=none",
                             "clamped=none", "landing=none", "purchase=false", "saveWrite=false", chars])
        _, action, params, clamped, landing = verdict
        ptext = ",".join(f"{k}:{v}" for k, v in params) or "none"
        return " ".join([case_id, "verdict=accepted", "reason=none", f"action={action}", f"params={ptext}",
                         "clamped=" + (",".join(clamped) or "none"), f"landing={landing}", "purchase=false",
                         "saveWrite=false", chars])

    # --- environments

    @staticmethod
    def resolve(channel: str, store: str, demo: bool) -> str:
        if store == "production":
            return "productionAppStore"
        if demo and channel == "appStoreRelease":
            return "appReviewDemo"
        if channel == "testFlightBeta":
            return "testFlightBeta"
        return "storeKitSandbox"

    def run_sandbox(self, case_id: str, script: str) -> str:
        env = None
        n = dict.fromkeys(["main", "preview", "revSent", "revBlocked", "boardSent", "boardBlocked", "exports",
                           "exportsRejected", "relatch", "demoIgnored"], 0)
        for step in script.split(";"):
            words = step.split(" ")
            head = words[0].split("*")
            if len(head) == 2:
                repeats = self.parse_number(head[1])
                if not repeats:
                    raise AuditError(f"bad repeat {step!r}")
            elif len(head) == 1:
                repeats = 1
            else:
                raise AuditError(f"bad step {step!r}")
            verb = head[0]
            if verb == "launch":
                if len(words) != 4 or words[1] not in ("appStoreRelease", "testFlightBeta", "debug") \
                        or words[2] not in ("production", "sandbox", "xcode") or words[3] not in ("0", "1"):
                    raise AuditError(f"bad launch {step!r}")
            elif verb not in ("save", "revenue", "board", "export") or len(words) != 1:
                raise AuditError(f"bad step {step!r}")
            for _ in range(repeats):
                rev, board, target, _demo, export = POLICY[env or "storeKitSandbox"]
                if verb == "launch":
                    if env is not None:
                        n["relatch"] += 1
                    else:
                        env = self.resolve(words[1], words[2], words[3] == "1")
                        if words[3] == "1" and env != "appReviewDemo":
                            n["demoIgnored"] += 1
                elif verb == "save":
                    n["main" if target == "mainSave" else "preview"] += 1
                elif verb == "revenue":
                    n["revSent" if rev else "revBlocked"] += 1
                elif verb == "board":
                    n["boardSent" if board else "boardBlocked"] += 1
                else:
                    n["exports" if export else "exportsRejected"] += 1
        _rev, _board, target, demo, export = POLICY[env or "storeKitSandbox"]
        b = lambda v: "true" if v else "false"  # noqa: E731
        return " ".join([
            case_id, f"env={env or 'unresolved'}", f"save={target}", f"mainWrites={n['main']}",
            f"previewWrites={n['preview']}", f"revenueSent={n['revSent']}", f"revenueBlocked={n['revBlocked']}",
            f"boardSent={n['boardSent']}", f"boardBlocked={n['boardBlocked']}", f"demoUnlock={b(demo)}",
            f"exportable={b(export)}", f"exports={n['exports']}", f"exportsRejected={n['exportsRejected']}",
            f"relatchRejected={n['relatch']}", f"demoIgnored={n['demoIgnored']}",
        ])

    # --- share cards

    def has_uuid(self, t: str) -> bool:
        length = self.s["uuidLength"]
        for start in range(0, len(t) - length + 1):
            window = t[start:start + length]
            if all((c == "-") if i in (8, 13, 18, 23) else is_hex(c) for i, c in enumerate(window)):
                return True
        return False

    def has_hex_run(self, t: str) -> bool:
        run, digit = 0, False
        for c in t:
            if is_hex(c):
                run += 1
                digit = digit or is_digit(c)
                if run >= self.s["deviceHexRunMinimum"] and digit:
                    return True
            else:
                run, digit = 0, False
        return False

    def has_coordinate(self, t: str) -> bool:
        need = self.s["coordinateFractionDigits"]
        for i, c in enumerate(t):
            if c == "." and i > 0 and is_digit(t[i - 1]):
                j = i + 1
                while j < len(t) and is_digit(t[j]):
                    j += 1
                if j - i - 1 >= need:
                    return True
        return False

    def kind(self, token: str):
        t = alower(token)
        if t.startswith("~/") or t.startswith("file:") or (t.startswith("/") and t.count("/") >= 2):
            return "path"
        if "@" in t:
            return "email"
        if "=" in t and t[:t.index("=")] in self.s["deviceKeys"]:
            return "id"
        if self.has_uuid(t) or self.has_hex_run(t):
            return "id"
        if self.has_coordinate(t):
            return "loc"
        if any(marker in t for marker in self.s["forbiddenShareMarkers"]):
            return "word"
        return None

    def redact(self, text: str, region: str, lat, lon) -> dict:
        counts = dict.fromkeys(["path", "email", "id", "loc", "word"], 0)
        out = []
        for token in text.split(" "):
            k = self.kind(token)
            if k:
                counts[k] += 1
                out.append(f"[{k}]")
            else:
                out.append(token)
        joined = " ".join(out)[: self.s["maxShareTextChars"]]
        has_coord = lat is not None or lon is not None
        if region:
            area, handling = region, ("droppedForRegionName" if has_coord else "none")
        elif lat is not None and lon is not None and abs(lat) <= self.s["latitudeLimitMicroDegrees"] \
                and abs(lon) <= self.s["longitudeLimitMicroDegrees"]:
            unit = self.s["microDegreesPerDegree"]
            area = f"~{abs(lat) // unit}{'S' if lat < 0 else 'N'}{abs(lon) // unit}{'W' if lon < 0 else 'E'}"
            handling = "coarsened"
        else:
            area, handling = "none", ("invalidDropped" if has_coord else "none")
        return {"text": joined, "area": area, "coord": handling, **counts}

    @staticmethod
    def parse_share(script: str):
        region, lat, lon, rest = "", None, None, script
        while rest:
            if rest.startswith("text="):
                return rest[5:], region, lat, lon
            if ";" not in rest:
                raise AuditError(f"share script without text= {script!r}")
            field, rest = rest.split(";", 1)
            if field.startswith("region="):
                region = field[7:]
            elif field.startswith("lat=") or field.startswith("lon="):
                raw = field[4:]
                digits = raw[1:] if raw.startswith("-") else raw
                if not digits.isdigit() or not digits.isascii():
                    raise AuditError(f"bad number {field!r}")
                value = int(raw)
                if field.startswith("lat="):
                    lat = value
                else:
                    lon = value
            else:
                raise AuditError(f"bad share field {field!r}")
        raise AuditError(f"share script without text= {script!r}")

    def run_share(self, case_id: str, script: str) -> str:
        r = self.redact(*self.parse_share(script))
        total = r["path"] + r["email"] + r["id"] + r["loc"] + r["word"]
        return " ".join([case_id, f"redactions={total}", f"path={r['path']}", f"email={r['email']}", f"id={r['id']}",
                         f"loc={r['loc']}", f"word={r['word']}", f"area={r['area']}", f"coord={r['coord']}",
                         f"chars={len(r['text'])}", f'after="{r["text"]}"'])

    def run(self, item: dict) -> str:
        if item["kind"] == "deepLink":
            return self.format_link(item["id"], item["input"],
                                    self.sanitize(item["input"], self.s["referenceTodayDayIndex"]))
        if item["kind"] == "sandbox":
            return self.run_sandbox(item["id"], item["input"])
        if item["kind"] == "share":
            return self.run_share(item["id"], item["input"])
        raise AuditError(f"unknown case kind {item['kind']!r}")


# ---------------------------------------------------------------- the audit


def code_lines(text: str) -> list[str]:
    return [line for line in text.splitlines() if not line.strip().startswith("//")]


def audit(spec_text: str, engine_text: str, tests_text: str, doc_text: str, iap_spec_text: str) -> list[str]:
    errors: list[str] = []
    try:
        spec = parse_spec(spec_text, iap_spec_text)
        required = parse_param_table(spec_text, "requiredParameters")
        optional = parse_param_table(spec_text, "optionalParameters")
        landing = parse_landing(spec_text)
        policy = parse_policy(engine_text)
    except (AuditError, ValueError) as error:
        return [str(error)]

    for label, text in (("spec", spec_text), ("engine", engine_text)):
        imports = re.findall(r"^\s*import\s+(\S+)", text, re.M)
        if imports != ["Foundation"]:
            errors.append(f"{label}: imports {imports}, only Foundation allowed")
        found = FLOAT_TYPES.search(text)
        if found:
            errors.append(f"{label}: floating-point type {found.group(1)}")
        for name, conformances in re.findall(r"public (?:struct|enum) (\w+)([^{]*)\{", text):
            if not (name.startswith("DeepLinkSandbox") or name.startswith("AppStoreDeepLinkSandbox")):
                errors.append(f"{label}: public type {name} lacks the DeepLinkSandbox prefix")
            if name in NAMESPACES:
                continue
            for needed in ("Sendable", "Equatable", "Hashable"):
                if needed not in conformances:
                    errors.append(f"{label}: {name} is not {needed}")
    tests_imports = re.findall(r"^\s*import\s+(\S+)", tests_text, re.M)
    if "GameCore" in tests_imports:
        errors.append("tests import GameCore")
    for label, text in (("spec", spec_text), ("engine", engine_text), ("tests", tests_text)):
        if any(DOLLAR in line for line in code_lines(text)):
            errors.append(f"{label}: a dollar sign on a code line")

    for field, expected in (("actions", ACTIONS), ("parameters", PARAMETERS), ("environments", ENVIRONMENTS),
                            ("rejections", REJECTIONS), ("rejectedFallbacks", REJECTED_FALLBACKS)):
        if spec[field] != expected:
            errors.append(f"{field}: {spec[field]} != {expected}")
    if spec["allowedRegionExpr"] != EXPECTED_REGION_BINDING:
        errors.append(f"allowedRegionIDs must derive directly from AppStoreIAPEntitlementRegistry: {spec['allowedRegionExpr']!r}")
    if spec["allowedPackExpr"] != EXPECTED_PACK_BINDING:
        errors.append(f"allowedPackIDs must derive directly from AppStoreIAPEntitlementRegistry: {spec['allowedPackExpr']!r}")
    if spec["allowedRegionIDs"] != EXPECTED_REGIONS:
        errors.append(f"allowedRegionIDs {spec['allowedRegionIDs']} != IAP-0 launch regions {EXPECTED_REGIONS}")
    if spec["allowedPackIDs"] != EXPECTED_PACKS:
        errors.append(f"allowedPackIDs {spec['allowedPackIDs']} != IAP-0 single bundle {EXPECTED_PACKS}")
    if spec["iapProductKinds"] != EXPECTED_IAP_PRODUCT_KINDS:
        errors.append(f"IAPProductKind {spec['iapProductKinds']} != {EXPECTED_IAP_PRODUCT_KINDS}")
    if required != REQUIRED:
        errors.append(f"requiredParameters {required} != {REQUIRED}")
    if optional != OPTIONAL:
        errors.append(f"optionalParameters {optional} != {OPTIONAL}")
    if landing != LANDING:
        errors.append(f"landing {landing} != {LANDING}")
    if policy != POLICY:
        errors.append(f"engine policy table {policy} != contract {POLICY}")
    for marker in ("purchaseTriggered: false", "saveSlotWritten: false"):
        if marker not in engine_text:
            errors.append(f"engine does not set {marker}")
    if re.search(r"(purchaseTriggered|saveSlotWritten): true", engine_text):
        errors.append("engine sets a purchase or save write to true")

    if spec["decisionNumber"] != 1565:
        errors.append(f"decisionNumber {spec['decisionNumber']}")
    if spec["alignedDecisionNumber"] != 1653:
        errors.append(f"alignedDecisionNumber {spec['alignedDecisionNumber']}")
    for name, value in EXACT_MATH.items():
        if spec[name] != value:
            errors.append(f"{name} = {spec[name]}, exactMath says {value}")
    for name, value in CONTRACT_LIMITS.items():
        if spec[name] != value:
            errors.append(f"{name} = {spec[name]}, the contract says {value}")
    if not spec["minZoomLevel"] < spec["maxZoomLevel"]:
        errors.append("zoom range empty")
    if spec["dailyChallengeArchiveDays"] < 1:
        errors.append("archive window empty")
    for marker in ("..", "//", "%00", "\\", "\x00"):
        if marker not in spec["traversalMarkers"]:
            errors.append(f"traversal marker {marker!r} missing")
    for key in ("buy", "purchase", "overwrite", "slot"):
        if key not in spec["forbiddenSideEffectKeys"]:
            errors.append(f"side-effect key {key!r} missing")
    for name in PARAMETERS:
        if name in spec["forbiddenSideEffectKeys"]:
            errors.append(f"parameter {name} is also a forbidden key")

    by_name = {c["name"]: c for c in spec["constants"]}
    if sorted(by_name) != sorted(list(EXACT_MATH) + GAME_DEFAULTS) or len(by_name) != len(spec["constants"]):
        errors.append(f"constants table names {sorted(by_name)}")
    for name in EXACT_MATH:
        if name in by_name and by_name[name]["source"] != "exactMath":
            errors.append(f"{name} must be exactMath")
    for name in GAME_DEFAULTS:
        if name in by_name and by_name[name]["source"] != "gameDefault":
            errors.append(f"{name} must be gameDefault")
    pending = {p["key"]: p for p in spec["pending"]}
    if not REQUIRED_PENDING <= set(pending):
        errors.append(f"pending lacks {sorted(REQUIRED_PENDING - set(pending))}")
    for item in spec["pending"]:
        if not item["gameDefault"]:
            errors.append(f"pending {item['key']} has no gameDefault")
        if item["key"] in spec and isinstance(spec[item["key"]], int) and item["gameDefault"] != str(spec[item["key"]]):
            errors.append(f"pending {item['key']} gameDefault {item['gameDefault']} != constant {spec[item['key']]}")
        if item["key"] in ("customScheme", "universalLinkHost", "universalLinkPathPrefix") \
                and item["gameDefault"] != spec[item["key"]]:
            errors.append(f"pending {item['key']} gameDefault differs from the constant")
    if "forbiddenShareMarkers" in pending and pending["forbiddenShareMarkers"]["gameDefault"] != ",".join(
            spec["forbiddenShareMarkers"]):
        errors.append("pending forbiddenShareMarkers differs from the list")

    case_ids = [c["id"] for c in spec["cases"]]
    if len(case_ids) != 18 or len(set(case_ids)) != 18:
        errors.append(f"standard cases {case_ids}, need 18 distinct")
    kinds = [c["kind"] for c in spec["cases"]]
    if kinds.count("deepLink") < 10 or kinds.count("sandbox") < 3 or kinds.count("share") < 2:
        errors.append(f"case kinds {kinds}")
    for required_case in ("dl-12-unlaunched-region-rejected", "dl-13-retired-pack-rejected"):
        if required_case not in case_ids:
            errors.append(f"missing IAP-0 rejection case {required_case}")
    scenario_ids = [s["id"] for s in spec["scenarios"]]
    if scenario_ids != [f"S{n:02d}" for n in range(1, 13)]:
        errors.append(f"scenarios {scenario_ids}, need S01..S12 once each")
    covered = set()
    for scenario in spec["scenarios"]:
        for case_id in scenario["caseIDs"]:
            covered.add(case_id)
            if case_id not in case_ids:
                errors.append(f"scenario {scenario['id']} points to missing case {case_id}")
    for case_id in case_ids:
        if case_id not in covered:
            errors.append(f"case {case_id} is in no scenario")

    model = Model(spec)
    lines = []
    for item in spec["cases"]:
        try:
            line = model.run(item)
        except (AuditError, ValueError, IndexError, KeyError) as error:
            errors.append(f"{item['id']}: script fails: {error}")
            continue
        lines.append(line)
        if line != item["expected"]:
            errors.append(f"{item['id']}: expected\n  {item['expected']}\nrecomputed\n  {line}")
        if item["kind"] == "deepLink" and ("purchase=false" not in line or "saveWrite=false" not in line):
            errors.append(f"{item['id']}: a link bought or wrote a save")
        if item["kind"] == "share":
            text, _region, lat, lon = Model.parse_share(item["input"])
            for value in (lat, lon):
                if value is not None and str(value) in line.split(" area=")[1]:
                    errors.append(f"{item['id']}: raw coordinate leaked")
    if fnv1a64("\n".join(lines)) != spec["digest"]:
        errors.append(f"digest pin 0x{spec['digest']:016x} != recomputed 0x{fnv1a64(chr(10).join(lines)):016x}")
    test_pin = re.search(r"pythonAuditDigest: UInt64 = 0x([0-9A-Fa-f_]+)", tests_text)
    if not test_pin or int(test_pin.group(1).replace("_", ""), 16) != spec["digest"]:
        errors.append("the tests' pythonAuditDigest differs from the registry pin")

    doc_lines = doc_text.splitlines()
    if not doc_lines or doc_lines[0] != HEADING:
        errors.append("decision heading differs")
    for line in lines:
        if line not in doc_lines:
            errors.append(f"decision lacks the verbatim line of {line.split(' ')[0]}")
    for needle in DOC_NEEDLES:
        if needle not in doc_text:
            errors.append(f"decision lacks {needle!r}")

    for label, text in (("spec", spec_text), ("engine", engine_text), ("tests", tests_text), ("decision", doc_text)):
        for word in FORBIDDEN:
            if word in text:
                errors.append(f"{label}: forbidden word")
    return errors


def read_all() -> tuple[str, str, str, str, str]:
    return tuple(
        path.read_text(encoding="utf-8")
        for path in (SPEC_PATH, ENGINE_PATH, TESTS_PATH, DOC_PATH, IAP_SPEC_PATH)
    )


def recompute_lines(spec_text: str, iap_spec_text: str) -> list[str]:
    spec = parse_spec(spec_text, iap_spec_text)
    model = Model(spec)
    return [model.run(c) for c in spec["cases"]]


def cmd_check() -> int:
    texts = read_all()
    errors = audit(*texts)
    for error in errors:
        print(f"FAIL {error}")
    if errors:
        return 1
    spec = parse_spec(texts[0], texts[4])
    print(f"OK decision 1565 (aligned by {spec['alignedDecisionNumber']}): {len(spec['cases'])} standard cases verbatim, "
          f"{len(spec['scenarios'])} scenarios, digest 0x{spec['digest']:016x}, "
          f"{len(spec['constants'])} constants, {len(spec['pending'])} pending")
    return 0


def cmd_pending() -> int:
    spec = parse_spec(SPEC_PATH.read_text(encoding="utf-8"), IAP_SPEC_PATH.read_text(encoding="utf-8"))
    print("Decision 1565 / 1653 IAP-0 single-source-of-truth whitelists (ownerDecided via Decision 1649):")
    print(f"  [ownerDecided] allowedRegionIDs = {','.join(spec['allowedRegionIDs'])} (from AppStoreIAPEntitlementRegistry.regions)")
    print(f"  [ownerDecided] allowedPackIDs = {','.join(spec['allowedPackIDs'])} (from AppStoreIAPEntitlementRegistry.storeKitProductKinds)")
    print("Decision 1565 / 1653 constants (exactMath is fixed arithmetic; gameDefault is used until measured):")
    for item in spec["constants"]:
        print(f"  [{item['source']}] {item['name']} = {spec[item['name']]} - {item['note']}")
    print("Decision 1565 / 1653 values waiting for the owner or for real data:")
    for item in spec["pending"]:
        print(f"  [{item['source']}] {item['key']}: gameDefault {item['gameDefault']} - {item['note']}")
    return 0


def tampers(spec: str, engine: str, tests: str, doc: str, iap_spec: str):
    """(name, spec, engine, tests, doc, iap_spec) variants that each must fail."""
    def sub(text: str, old: str, new: str) -> str:
        if old not in text:
            raise AuditError(f"tamper anchor missing: {old[:50]!r}")
        return text.replace(old, new, 1)

    def esc(text: str) -> str:
        return text.replace("\\", "\\\\").replace('"', '\\"')

    parsed = parse_spec(spec, iap_spec)
    for item in parsed["cases"]:
        expected = esc(item["expected"])
        broken = expected.replace("=", "=x", 1)
        yield f"expected {item['id']}", sub(spec, f'expected: "{expected}"', f'expected: "{broken}"'), engine, tests, doc, iap_spec
    for item in parsed["cases"]:
        if item["kind"] != "deepLink":
            continue
        raw = esc(item["input"])
        yield f"input {item['id']}", sub(spec, f'input: "{raw}"', f'input: "{raw}9"'), engine, tests, doc, iap_spec
    for name, old, new in (
        ("aligned decision", "alignedDecisionNumber: Int64 = 1653", "alignedDecisionNumber: Int64 = 1654"),
        ("url limit", "maxURLChars: Int64 = 1024", "maxURLChars: Int64 = 2048"),
        ("value limit", "maxQueryValueChars: Int64 = 128", "maxQueryValueChars: Int64 = 130"),
        ("zoom ceiling", "maxZoomLevel: Int64 = 16", "maxZoomLevel: Int64 = 18"),
        ("archive days", "dailyChallengeArchiveDays: Int64 = 7", "dailyChallengeArchiveDays: Int64 = 9"),
        ("seed maximum", "seedMaximum: Int64 = 4_294_967_295", "seedMaximum: Int64 = 9_999_999_999"),
        ("micro degrees", "microDegreesPerDegree: Int64 = 1_000_000", "microDegreesPerDegree: Int64 = 100_000"),
        ("uuid length", "uuidLength: Int64 = 36", "uuidLength: Int64 = 32"),
        ("host", 'universalLinkHost: String = "alongtheline.example"', 'universalLinkHost: String = "alongtheline.example.evil.test"'),
        ("scheme", 'customScheme: String = "alongtheline"', 'customScheme: String = "atl"'),
        ("traversal dropped", '["..", "//", ', '["//", '),
        ("nul dropped", ', "\\u{0}"]', "]"),
        ("buy key dropped", '"buy", "purchase", "autobuy", ', '"purchase", '),
        ("device key dropped", '"idfv", "idfa", ', '"idfa", '),
        ("share marker dropped", '"debug", "sandbox", "testflight", ', '"sandbox", '),
        ("region hardcoded", EXPECTED_REGION_BINDING, '["taiwan", "hongKong", "kyushuYamaguchi", "kansai"]'),
        ("region hardcoded with tokyo", EXPECTED_REGION_BINDING, '["taiwan", "hongKong", "kyushuYamaguchi", "kansai", "japanTokyo"]'),
        ("pack hardcoded", EXPECTED_PACK_BINDING, '["allRegionsBundle"]'),
        ("pack hardcoded with regionPack", EXPECTED_PACK_BINDING, '["regionPack.kansai", "allRegionsBundle"]'),
        ("rejected fallback dropped", "    case ignoreSilently\n", ""),
        ("rejected fallback extra", "    case ignoreSilently\n", "    case ignoreSilently\n    case openStore\n"),
        ("optional seed dropped", "case .openDailyChallenge: return [.day, .seed]", "case .openDailyChallenge: return [.day]"),
        ("landing changed", "case .openStorePack: return .storePageAwaitingTap", "case .openStorePack: return .mapCameraOnly"),
        ("action renamed", "    case openStorePack\n", "    case openStore\n"),
        ("environment dropped", "    case appReviewDemo\n", ""),
        ("rejection dropped", "    case forbiddenSideEffect\n", ""),
        ("source swapped", 'name: "seedMaximum", value: seedMaximum, source: .exactMath', 'name: "seedMaximum", value: seedMaximum, source: .gameDefault'),
        ("default swapped", 'name: "maxURLChars", value: maxURLChars, source: .gameDefault', 'name: "maxURLChars", value: maxURLChars, source: .exactMath'),
        ("pending host dropped", 'DeepLinkSandboxPendingAssumption(key: "universalLinkHost"', 'DeepLinkSandboxPendingAssumption(key: "linkHost"'),
        ("pending value drift", 'key: "maxQueryItems", gameDefault: "8"', 'key: "maxQueryItems", gameDefault: "9"'),
        ("pending empty", 'gameDefault: "blocked"', 'gameDefault: ""'),
        ("scenario dropped", 'DeepLinkSandboxScenario(id: "S12"', 'DeepLinkSandboxScenarioGone(id: "S12"'),
        ("scenario dangling", 'caseIDs: ["dl-08-foreign-host"]', 'caseIDs: ["dl-99-missing"]'),
        ("case dropped", 'DeepLinkSandboxAuditCase(id: "sh-02', 'DeepLinkSandboxAuditCaseGone(id: "sh-02'),
        ("digest pin", "standardCasesDigestFNV1a64: UInt64 = 0x", "standardCasesDigestFNV1a64: UInt64 = 0x1"),
        ("not Hashable", "public struct DeepLinkSandboxRoute: Sendable, Equatable, Hashable, Codable",
         "public struct DeepLinkSandboxRoute: Sendable, Equatable, Codable"),
        ("unprefixed type", "public enum DeepLinkSandboxCaseKind:", "public enum LinkCaseKind:"),
        ("import SwiftUI", "import Foundation", "import SwiftUI"),
        ("Double", "public static let uuidLength: Int64 = 36", "public static let uuidLength: Int64 = 36\n    public static let ratio: Double = 0"),
        ("dollar", "    public static let decisionNumber: Int64 = 1565", "    public static let decisionNumber: Int64 = 1565\n    static let sign = \"" + DOLLAR + "\""),
    ):
        yield name, sub(spec, old, new), engine, tests, doc, iap_spec
    for name, old, new in (
        ("import GameCore", "import Foundation", "import Foundation\nimport GameCore"),
        ("purchase true", "purchaseTriggered: false", "purchaseTriggered: true"),
        ("save write true", "saveSlotWritten: false", "saveSlotWritten: true"),
        ("sandbox revenue", "environment: .storeKitSandbox, revenueAnalyticsAllowed: false", "environment: .storeKitSandbox, revenueAnalyticsAllowed: true"),
        ("demo exportable", "saveTarget: .previewSlot, demoShowcaseUnlocked: true, exportableToMainSave: false", "saveTarget: .previewSlot, demoShowcaseUnlocked: true, exportableToMainSave: true"),
        ("sandbox main save", "environment: .storeKitSandbox, revenueAnalyticsAllowed: false, leaderboardUploadAllowed: false,\n                saveTarget: .previewSlot", "environment: .storeKitSandbox, revenueAnalyticsAllowed: false, leaderboardUploadAllowed: false,\n                saveTarget: .mainSave"),
        ("engine forbidden word", "import Foundation", "import Foundation\n// " + FORBIDDEN[9]),
    ):
        yield name, spec, sub(engine, old, new), tests, doc, iap_spec
    for name, old, new in (
        ("iap region dropped", "    case kyushuYamaguchi\n", ""),
        ("iap unlaunched region added", "    case kansai\n", "    case kansai\n    case japanTokyo\n"),
        ("iap regionPack reintroduced", "    case allRegionsBundle\n", "    case regionPack\n    case allRegionsBundle\n"),
    ):
        yield name, spec, engine, tests, doc, sub(iap_spec, old, new)
    yield "tests pin", spec, engine, re.sub(r"(pythonAuditDigest: UInt64 = 0x)", r"\g<1>1", tests, count=1), doc, iap_spec
    yield "tests dollar", spec, engine, tests + "\nlet x = \"" + DOLLAR + " 5\"\n", doc, iap_spec
    yield "tests GameCore", spec, engine, "import GameCore\n" + tests, doc, iap_spec
    yield "heading", spec, engine, tests, sub(doc, "### 1653.", "### 1654."), iap_spec
    yield "doc line dropped", spec, engine, tests, sub(doc, parsed["cases"][3]["expected"], "dl-04|"), iap_spec
    yield "doc lacks boundary", spec, engine, tests, doc.replace("舊版功能與既有契約邊界", "邊界"), iap_spec
    yield "doc lacks 1560", spec, engine, tests, doc.replace("1560", "15x60"), iap_spec
    yield "doc lacks 1649", spec, engine, tests, doc.replace("1649", "16x49"), iap_spec
    yield "doc forbidden word", spec, engine, tests, doc + "\n" + FORBIDDEN[1] + "x\n", iap_spec


def selftest() -> int:
    failures: list[str] = []

    def expect(name: str, condition: bool) -> None:
        if not condition:
            failures.append(name)

    expect("fnv empty", fnv1a64("") == 0xCBF29CE484222325)
    expect("fnv a", fnv1a64("a") == 0xAF63DC4C8601EC8C)
    expect("fnv foobar", fnv1a64("foobar") == 0x85944171F73967E8)
    expect("unescape", swift_unescape('a\\\\b\\u{0}\\"') == 'a\\b\x00"')

    texts = read_all()
    spec = parse_spec(texts[0], texts[4])
    model = Model(spec)
    today = spec["referenceTodayDayIndex"]
    reason = lambda raw: model.sanitize(raw, today)[1] if model.sanitize(raw, today)[0] == "rejected" else "accepted"  # noqa: E731
    ok = "alongtheline://openRegion?region=taiwan"
    expect("pristine passes", audit(*texts) == [])
    expect("plain accepted", reason(ok) == "accepted")
    for launch_region in EXPECTED_REGIONS:
        expect(f"launch region {launch_region}", reason(f"alongtheline://openRegion?region={launch_region}") == "accepted")
        expect(f"launch line {launch_region}", reason(f"https://alongtheline.example/link/openLine?region={launch_region}&line=main-1") == "accepted")
    expect("sole bundle pack accepted", reason("alongtheline://openStorePack?pack=allRegionsBundle") == "accepted")
    for retired_region in ("japanTokyo", "japanNagoya", "japanKansai", "rovaniemi"):
        expect(f"retired region {retired_region} rejected", reason(f"alongtheline://openRegion?region={retired_region}") == "invalidValue")
        expect(f"retired line region {retired_region} rejected", reason(f"https://alongtheline.example/link/openLine?region={retired_region}&line=main-1") == "invalidValue")
    for retired_pack in (
        "regionPack.taiwan", "regionPack.hongKong", "regionPack.kyushuYamaguchi", "regionPack.kansai",
        "regionPack.japanKansai", "regionPack.japanTokyo", "regionPack.japanNagoya", "regionPack.hongKong",
        "starterFreeRegion.taiwan", "starterFreeRegion.hongKong", "starterFreeRegion.kyushuYamaguchi",
        "starterFreeRegion.kansai", "allRegionsBundle.taiwan",
    ):
        expect(f"retired pack {retired_pack} rejected", reason(f"alongtheline://openStorePack?pack={retired_pack}") == "invalidValue")
    expect("empty", reason("") == "emptyInput")
    expect("zoom ok", reason(ok + "&zoom=8") == "accepted")
    at_limit = "alongtheline://openLine?region=taiwan&line=a" + "b" * 127
    expect("128-char value passes the length check", reason(at_limit) == "invalidValue")
    expect("129-char value too long", reason(at_limit + "b") == "valueTooLong")
    base = "alongtheline://openLine?region=taiwan&line="
    expect("1024 chars passes the length check", reason(base + "a" * (1024 - len(base))) == "valueTooLong")
    expect("1025 chars too long", reason(base + "a" * (1025 - len(base))) == "urlTooLong")
    expect("1025 rejected", reason("alongtheline://openRegion?region=taiwan&x=" + "a" * 1000) == "urlTooLong")
    expect("http rejected", reason("http://alongtheline.example/link/openRegion?region=taiwan") == "unknownScheme")
    expect("backslash", reason("alongtheline://openRegion?region=a\\b") == "pathTraversal")
    expect("raw nul", reason("alongtheline://openRegion?region=a\x00b") == "pathTraversal")
    expect("encoded dot", reason("alongtheline://openRegion?region=%2E%2Etaiwan") == "pathTraversal")
    expect("space", reason("alongtheline://openRegion?region=tai wan") == "disallowedCharacter")
    expect("fragment", reason("alongtheline://openRegion?region=taiwan#x") == "disallowedCharacter")
    expect("userinfo", reason("https://a@alongtheline.example/link/openRegion?region=taiwan") == "disallowedCharacter")
    expect("host case", reason("https://AlongTheLine.Example/link/openRegion?region=taiwan") == "accepted")
    expect("unknown action", reason("alongtheline://deleteSave") == "unknownAction")
    expect("custom path", reason("alongtheline://openRegion/x?region=taiwan") == "unknownPath")
    expect("too many", reason("alongtheline://openRegion?" + "&".join(["region=taiwan"] * 9)) == "tooManyParameters")
    expect("duplicate", reason("alongtheline://openRegion?region=taiwan&region=hongKong") == "duplicateParameter")
    expect("malformed", reason("alongtheline://openRegion?region") == "malformedQuery")
    expect("overwrite", reason("alongtheline://openDailyChallenge?overwrite=1") == "forbiddenSideEffect")
    expect("unknown param", reason("alongtheline://openRegion?region=taiwan&seed=1") == "unknownParameter")
    expect("missing", reason("alongtheline://openLine?region=taiwan") == "missingParameter")
    expect("leading zero", reason("alongtheline://openRegion?region=taiwan&zoom=08") == "invalidValue")
    expect("starter not a pack", reason("alongtheline://openStorePack?pack=starterFreeRegion.taiwan") == "invalidValue")
    old_day = model.sanitize("alongtheline://openDailyChallenge?day=1", today)
    expect("old day clamped", old_day[2] == [("day", str(today - 6))] and old_day[3] == ["day"])
    expect("seed max ok", reason("alongtheline://openDailyChallenge?seed=4294967295") == "accepted")
    expect("resolve testflight", Model.resolve("testFlightBeta", "sandbox", False) == "testFlightBeta")
    expect("resolve demo debug", Model.resolve("debug", "sandbox", True) == "storeKitSandbox")
    expect("resolve demo production", Model.resolve("appStoreRelease", "production", True) == "productionAppStore")
    expect("unresolved is sandbox", "env=unresolved save=previewSlot" in model.run_sandbox("x", "save"))
    card = model.redact("file:///tmp/a x@y.z serial=9 abcdef0123456 1.5 v1.234 Localhost ok", "", None, None)
    expect("redact kinds", card["text"] == "[path] [email] [id] [id] 1.5 [loc] [word] ok")
    expect("redact cap", len(model.redact("a" * 400, "", None, None)["text"]) == spec["maxShareTextChars"])
    expect("invalid coordinate", model.redact("x", "", 91_000_000, 0)["coord"] == "invalidDropped")
    expect("bad case kind raises", _raises(lambda: model.run({"id": "x", "kind": "other", "input": ""})))
    expect("bad sandbox raises", _raises(lambda: model.run_sandbox("x", "launch debug moon 0")))

    count = 0
    for name, s, e, t, d, iap in tampers(*texts):
        count += 1
        if not audit(s, e, t, d, iap):
            failures.append(f"tamper not caught: {name}")
    expect("at least 80 tampers", count >= 80)

    for failure in failures:
        print(f"FAIL {failure}")
    if failures:
        return 1
    print(f"OK selftest: {count} tampers all caught, model checks pass")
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
    group.add_argument("--lines", action="store_true", help="print the eighteen recomputed lines")
    args = parser.parse_args(argv)
    if args.lines:
        lines = recompute_lines(
            SPEC_PATH.read_text(encoding="utf-8"),
            IAP_SPEC_PATH.read_text(encoding="utf-8"),
        )
        print("\n".join(lines))
        return 0
    if args.check:
        return cmd_check()
    if args.selftest:
        return selftest()
    return cmd_pending()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
