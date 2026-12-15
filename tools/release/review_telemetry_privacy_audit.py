#!/usr/bin/env python3
"""Decision 1526: audit of the App Store review prompt and telemetry privacy contract.

Reads, as text and without building anything,

- `Sources/GamePresentation/AppStoreReviewTelemetrySpec.swift`
  (constants, the field and event whitelist, the forbidden keys, the 12
  situations and the 16 reference cases),
- `Sources/GamePresentation/AppStoreReviewTelemetryEngine.swift`
  (only Foundation, no floating point, no StoreKit or network, no
  hard-coded limits),
- `docs/decisions/1526.md` (the constants table, the whitelist and
  situation tables, the 16 canonical lines and the pending list),

and recomputes the 16 reference cases with the same integer rules, line by
line and character by character.

Python 3 standard library only:
    python3 -I tools/release/review_telemetry_privacy_audit.py --check
    python3 -I tools/release/review_telemetry_privacy_audit.py --selftest
    python3 -I tools/release/review_telemetry_privacy_audit.py --pending
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SPEC = "Sources/GamePresentation/AppStoreReviewTelemetrySpec.swift"
ENGINE = "Sources/GamePresentation/AppStoreReviewTelemetryEngine.swift"
TESTS = "Tests/GamePresentationTests/AppStoreReviewTelemetryTests.swift"
DOC = "docs/decisions/1526.md"
FILES = (SPEC, ENGINE, TESTS, DOC)

HEADING = (
    "### 1526. App Store 1.0 評分引導冷卻期、正向時刻觸發與零 PII 遙測隱私白名單契約"
    "（APPSTORE-REVIEW-TELEMETRY-PRIVACY-SPEC）"
)

# Words that never appear in these files. Written in pieces so this file
# does not contain them either.
FORBIDDEN_WORDS = (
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

SOURCES = ("exactMath", "gameDefault")

# The decision's pinned values: a change here is a change of the decision.
PINNED = {
    "secondsPerHour": (3600, "exactMath"),
    "secondsPerDay": (86400, "exactMath"),
    "rollingYearDays": (365, "exactMath"),
    "maxPromptsPerRollingYear": (3, "exactMath"),
    "maxPromptsPerAppVersion": (1, "exactMath"),
    "minCooldownDaysBetweenPrompts": (45, "exactMath"),
    "recentCrashWithinHours": (72, "gameDefault"),
    "tutorialSkipWarmupArrivals": (3, "gameDefault"),
    "minPlayMinutesBeforePrompt": (25, "gameDefault"),
    "onTimeBreakthroughPermille": (900, "gameDefault"),
    "regionMilestoneMinimumTier": (1, "gameDefault"),
    "stableNoDeadlockSeconds": (600, "gameDefault"),
    "telemetryBatchSize": (20, "gameDefault"),
    "maxEventsPerDay": (40, "gameDefault"),
    "maxBytesPerDay": (3072, "gameDefault"),
    "maxFieldsPerEvent": (6, "gameDefault"),
    "maxValueBytes": (32, "gameDefault"),
    "maxPlainKeyBytes": (32, "gameDefault"),
    "fieldSeparatorBytes": (2, "exactMath"),
    "versionMaxParts": (3, "exactMath"),
    "versionPartMaxDigits": (3, "gameDefault"),
    "ipv4Octets": (4, "exactMath"),
    "ipv4OctetMaximum": (255, "exactMath"),
    "ipv4OctetMaxDigits": (3, "exactMath"),
    "uuidLength": (36, "exactMath"),
    "coordinateFractionDigits": (4, "gameDefault"),
    "longDigitRunMinimum": (9, "gameDefault"),
}
FIELD_KEYS = ("region_id", "milestone_tier", "frame_bucket_ms", "device_tier", "app_version", "language_code")
REQUIRED_FORBIDDEN_KEYS = (
    "user_id", "apple_id", "email", "ip_address", "idfa", "idfv", "device_name",
    "latitude", "longitude", "save_raw_payload", "serial",
)
UUID_GROUPS = (8, 4, 4, 4, 12)
OTHER_DECISIONS = ("1513", "1519", "1522", "1523")
REQUIRED_REASONS = (
    "none", "rollingYearQuota", "appVersionLimit", "cooldown", "recentCrash",
    "activeDeadlock", "negativeBalance", "tutorialSkipWarmup",
)
GUIDELINES = ("5.1.1", "5.1.2", "5.6.1")
FLOAT_TYPES = re.compile(r"\b(Double|Float|Float16|Float32|Float64|Float80|CGFloat|Decimal)\b")
BANNED_APIS = re.compile(r"\b(SKStoreReviewController|requestReview|URLSession|URLRequest|ASIdentifierManager|identifierForVendor|CLLocation)\b")
ENGINE_MAGIC = re.compile(r"(?<![\w.])(3_?600|86_?400|365|45|72|25|900|600|40|3_?072|4_?096|20|255|36)(?![\w.])")
ENGINE_SYMBOLS = (
    "func evaluatePrompt(", "func inspect(", "func piiRule(", "func runScript(", "func referenceLines(",
    "func selfCheckProblems(", "mutating func flush(", "mutating func submit(",
    "guard consent == .optedIn else {\n            droppedNoConsent += 1\n            return .droppedNoConsent",
    "pending.removeAll()", "guard noticeShown else { return false }",
    "now - crash < Registry.recentCrashWithinHours * Registry.secondsPerHour",
    "now - last < Registry.minCooldownDaysBetweenPrompts * Registry.secondsPerDay",
    "yearPrompts >= Registry.maxPromptsPerRollingYear",
    "versionPrompts >= Registry.maxPromptsPerAppVersion",
)


# MARK: - Parsing


def number(text: str) -> int:
    return int(text.replace("_", "").replace(",", ""))


def strings(text: str) -> list:
    return re.findall(r'"([^"]*)"', text)


def array_of(text: str, name: str) -> list:
    m = re.search(r"static let " + name + r": \[String\] = \[(.*?)\]\n", text, re.S)
    return strings(m[1]) if m else []


def parse_spec(text: str) -> dict:
    spec: dict = {}
    spec["imports"] = re.findall(r"^\s*import\s+(\w+)", text, re.M)
    spec["constants"] = [
        (m[0], number(m[1]), m[2])
        for m in re.findall(r'(?<!\w)constant\("(\w+)", ([\d_]+), \.(\w+), "', text)
    ]
    spec["lets"] = {m[0]: number(m[1]) for m in re.findall(r"^\s*static let (\w+) = ([\d_]+)\s*$", text, re.M)}
    groups = re.search(r"static let uuidGroupLengths = \[([\d, ]*)\]", text)
    spec["uuidGroups"] = tuple(int(x) for x in re.findall(r"\d+", groups[1])) if groups else ()
    spec["fields"] = []
    for m in re.finditer(r'(?<!\w)field\("(\w+)", \.(slug|version|integerRange\((\d+), (\d+)\)|oneOf\(\[(.*?)\]\))\)', text):
        if m[2] in ("slug", "version"):
            rule = (m[2],)
        elif m[2].startswith("integerRange"):
            rule = ("integerRange", int(m[3]), int(m[4]))
        else:
            rule = ("oneOf", tuple(strings(m[5])))
        spec["fields"].append((m[1], rule))
    spec["events"] = [(m[0], tuple(strings(m[1]))) for m in re.findall(r'(?<!\w)event\("(\w+)", fields: \[(.*?)\]\)', text)]
    spec["forbiddenKeys"] = array_of(text, "forbiddenKeys")
    spec["forbiddenSegments"] = array_of(text, "forbiddenKeySegments")
    spec["scenarios"] = [
        {"id": m[0], "title": m[1], "guideline": m[2], "cases": strings(m[3])}
        for m in re.findall(r'(?<!\w)scenario\("([\w-]+)", "([^"]+)", guideline: "([\d.]+)", cases: \[(.*?)\]\)', text)
    ]
    spec["promptCases"] = []
    for m in re.finditer(
        r'(?<!\w)promptCase\("([\w-]+)", now: ([\d_]+), version: (\d+), history: \[(.*?)\], tutorial: \.(\w+), '
        r'arrivals: (\d+), crashAt: (nil|[\d_]+), deadlocks: (\d+), negative: (true|false), minutes: (\d+), '
        r'moment: (nil|\.\w+), momentValue: (\d+), expected: "([^"]*)"\)',
        text,
    ):
        spec["promptCases"].append({
            "id": m[1], "now": number(m[2]), "version": int(m[3]),
            "history": [(number(a), int(v)) for a, v in re.findall(r"record\(at: ([\d_]+), version: (\d+)\)", m[4])],
            "tutorial": m[5], "arrivals": int(m[6]), "crashAt": None if m[7] == "nil" else number(m[7]),
            "deadlocks": int(m[8]), "negative": m[9] == "true", "minutes": int(m[10]),
            "moment": None if m[11] == "nil" else (m[11][1:], int(m[12])), "expected": m[13],
        })
    spec["telemetryCases"] = [
        {"id": m[0], "script": m[1], "expected": m[2]}
        for m in re.findall(r'(?<!\w)telemetryCase\("([\w-]+)", script: "([^"]*)", expected: "([^"]*)"\)', text)
    ]
    return spec


def section(doc: str, prefix: str) -> str:
    out: list = []
    inside = False
    for line in doc.splitlines():
        if line.startswith("## "):
            inside = line.startswith(prefix)
            continue
        if inside:
            out.append(line)
    return "\n".join(out)


def parse_doc(doc: str) -> dict:
    parsed: dict = {"first": doc.splitlines()[0] if doc else ""}
    parsed["constants"] = [
        (m[0], number(m[1]), m[2])
        for m in re.findall(r"^\| `(\w+)` \| ([\d_,]+) \| (exactMath|gameDefault) \|", doc, re.M)
    ]
    parsed["fields"] = re.findall(r"^\| `(\w+)` \| `(?:slug|integerRange|oneOf|version)", doc, re.M)
    parsed["events"] = re.findall(r"^\| `(\w+)` \| `\w+`(?:、`\w+`)* \|$", doc, re.M)
    parsed["scenarios"] = re.findall(r"^\| `(s\d\d-[\w-]+)` \|", doc, re.M)
    block = re.search(r"```text\n(.*?)```", doc, re.S)
    parsed["lines"] = block[1].strip("\n").splitlines() if block else []
    parsed["pending"] = section(doc, "## 9.")
    return parsed


# MARK: - The integer rules (the Swift engine's, independently)


class Model:
    def __init__(self, spec: dict):
        self.c = {cid: value for cid, value, _ in spec["constants"]}
        self.fields = dict(spec["fields"])
        self.events = dict(spec["events"])
        self.uuid_groups = spec["uuidGroups"]
        self.forbidden_compact = {self.compact(k.encode()) for k in spec["forbiddenKeys"]}
        self.forbidden_segments = {s.encode() for s in spec["forbiddenSegments"]}

    # Review prompt.

    def evaluate(self, case: dict) -> dict:
        c, now = self.c, case["now"]
        if now < 0 or case["version"] < 1:
            raise ValueError("invalidContext")
        for at, version in case["history"]:
            if at < 0 or at > now or version < 1:
                raise ValueError("historyOutsideClock")
        crash = case["crashAt"]
        if crash is not None and (crash < 0 or crash > now):
            raise ValueError("crashOutsideClock")
        year_window = c["rollingYearDays"] * c["secondsPerDay"]
        year = sum(1 for at, _ in case["history"] if now - at < year_window)
        version = sum(1 for _, v in case["history"] if v == case["version"])
        last = max((at for at, _ in case["history"]), default=None)
        days = None if last is None else (now - last) // c["secondsPerDay"]
        hours = None if crash is None else (now - crash) // c["secondsPerHour"]
        verdict, reason = self.judge(case, year, version, last)
        return {"verdict": verdict, "reason": reason, "year": year, "version": version, "days": days, "hours": hours}

    def judge(self, case: dict, year: int, version: int, last) -> tuple:
        c, now = self.c, case["now"]
        if case["tutorial"] == "inProgress":
            return "suppressed", "tutorialIncomplete"
        if case["tutorial"] == "skipped" and case["arrivals"] < c["tutorialSkipWarmupArrivals"]:
            return "suppressed", "tutorialSkipWarmup"
        if case["crashAt"] is not None and now - case["crashAt"] < c["recentCrashWithinHours"] * c["secondsPerHour"]:
            return "suppressed", "recentCrash"
        if case["deadlocks"] > 0:
            return "suppressed", "activeDeadlock"
        if case["negative"]:
            return "suppressed", "negativeBalance"
        if year >= c["maxPromptsPerRollingYear"]:
            return "blocked", "rollingYearQuota"
        if version >= c["maxPromptsPerAppVersion"]:
            return "blocked", "appVersionLimit"
        if last is not None and now - last < c["minCooldownDaysBetweenPrompts"] * c["secondsPerDay"]:
            return "blocked", "cooldown"
        if case["minutes"] < c["minPlayMinutesBeforePrompt"]:
            return "notYet", "playTimeBelowMinimum"
        if case["moment"] is None:
            return "notYet", "noPositiveMoment"
        if not self.moment_ok(*case["moment"]):
            return "notYet", "momentBelowThreshold"
        return "prompt", "none"

    def moment_ok(self, kind: str, value: int) -> bool:
        threshold = {
            "onTimeBreakthrough": self.c["onTimeBreakthroughPermille"],
            "regionMilestone": self.c["regionMilestoneMinimumTier"],
            "stableNoDeadlock": self.c["stableNoDeadlockSeconds"],
        }[kind]
        return value >= threshold

    def prompt_line(self, case: dict) -> str:
        r = self.evaluate(case)
        moment = "none" if case["moment"] is None else f"{case['moment'][0]}:{case['moment'][1]}"
        none = lambda v: "none" if v is None else str(v)  # noqa: E731
        return " ".join([
            case["id"], f"verdict={r['verdict']}", f"reason={r['reason']}", f"tutorial={case['tutorial']}",
            f"arrivals={case['arrivals']}", f"crashHours={none(r['hours'])}", f"deadlocks={case['deadlocks']}",
            f"negative={'true' if case['negative'] else 'false'}", f"yearPrompts={r['year']}",
            f"versionPrompts={r['version']}", f"daysSinceLast={none(r['days'])}", f"minutes={case['minutes']}",
            f"moment={moment}",
        ])

    # Firewall.

    @staticmethod
    def lower(b: bytes) -> bytes:
        return bytes(x + 32 if 65 <= x <= 90 else x for x in b)

    def compact(self, b: bytes) -> bytes:
        return bytes(x for x in self.lower(b) if x not in b"_-. ")

    def pii_rule(self, key: str, value: str):
        k = key.encode()
        if self.compact(k) in self.forbidden_compact:
            return "forbiddenKey"
        segments = [s for s in re.split(rb"[^a-z0-9]", self.lower(k)) if s]
        if any(s in self.forbidden_segments for s in segments):
            return "forbiddenKey"
        return self.pattern(k) or self.pattern(value.encode())

    def pattern(self, b: bytes):
        if b"@" in b:
            return "emailLike"
        if self.ipv4(b):
            return "ipv4Like"
        if self.uuid(b):
            return "uuidLike"
        if self.coordinate(b):
            return "coordinateLike"
        if self.digit_run(b) >= self.c["longDigitRunMinimum"]:
            return "longDigitRun"
        return None

    def ipv4(self, b: bytes) -> bool:
        n = self.c["ipv4Octets"]
        for token in (t for t in re.split(rb"[^0-9.]", b) if t):
            parts = token.split(b".")
            for start in range(0, len(parts) - n + 1):
                if all(self.octet(p) for p in parts[start:start + n]):
                    return True
        return False

    def octet(self, p: bytes) -> bool:
        return 0 < len(p) <= self.c["ipv4OctetMaxDigits"] and p.isdigit() and int(p) <= self.c["ipv4OctetMaximum"]

    def uuid(self, b: bytes) -> bool:
        length = self.c["uuidLength"]
        hyphens, offset = set(), 0
        for g in self.uuid_groups[:-1]:
            offset += g
            hyphens.add(offset)
            offset += 1
        hexdigits = b"0123456789abcdefABCDEF"
        for start in range(0, len(b) - length + 1):
            window = b[start:start + length]
            if all((ch == 45) if i in hyphens else (ch in hexdigits) for i, ch in enumerate(window)):
                return True
        return False

    def coordinate(self, b: bytes) -> bool:
        for i, ch in enumerate(b):
            if ch != 46:
                continue
            before = i > 0 and 48 <= b[i - 1] <= 57
            after = 0
            j = i + 1
            while j < len(b) and 48 <= b[j] <= 57:
                after += 1
                j += 1
            if before and after >= self.c["coordinateFractionDigits"]:
                return True
        return False

    @staticmethod
    def digit_run(b: bytes) -> int:
        longest = run = 0
        for ch in b:
            run = run + 1 if 48 <= ch <= 57 else 0
            longest = max(longest, run)
        return longest

    def valid(self, value: str, rule: tuple) -> bool:
        b = value.encode()
        if not b or len(b) > self.c["maxValueBytes"]:
            return False
        if rule[0] == "slug":
            return 97 <= b[0] <= 122 and all(97 <= x <= 122 or 48 <= x <= 57 or x == 45 for x in b)
        if rule[0] == "integerRange":
            if not b.isdigit() or len(b) >= self.c["longDigitRunMinimum"]:
                return False
            if len(b) > 1 and b[0] == 48:
                return False
            return rule[1] <= int(b) <= rule[2]
        if rule[0] == "oneOf":
            return value in rule[1]
        parts = b.split(b".")
        if len(parts) > self.c["versionMaxParts"]:
            return False
        return all(p and len(p) <= self.c["versionPartMaxDigits"] and p.isdigit() for p in parts)

    def display(self, key: str) -> str:
        b = key.encode()
        plain = b and len(b) <= self.c["maxPlainKeyBytes"] and all(97 <= x <= 122 or 48 <= x <= 57 or x == 95 for x in b)
        return key if plain else "redacted"

    def inspect(self, name: str, fields: list):
        for key, value in fields:
            rule = self.pii_rule(key, value)
            if rule:
                return ("pii", f"rejectedPII:{self.display(key)}:{rule}")
        if len(fields) > self.c["maxFieldsPerEvent"]:
            return ("invalid", "rejectedOversized")
        if name not in self.events:
            return ("unlisted", "rejectedUnlistedEvent")
        seen = set()
        for key, value in fields:
            if key not in self.events[name] or key not in self.fields:
                return ("unlisted", f"rejectedUnlisted:{self.display(key)}")
            if key in seen or not self.valid(value, self.fields[key]):
                return ("invalid", f"rejectedInvalid:{key}")
            seen.add(key)
        return None

    def encoded_bytes(self, name: str, fields: list) -> int:
        return len(name.encode()) + sum(len(k.encode()) + len(v.encode()) + self.c["fieldSeparatorBytes"] for k, v in fields)

    # Consent and queue.

    def run(self, script: str) -> dict:
        q = {
            "consent": "undecided", "notice": False, "pending": [], "transmitted": 0, "transmittedBytes": 0,
            "batches": 0, "droppedNoConsent": 0, "rejectedPII": 0, "rejectedUnlisted": 0, "rejectedInvalid": 0,
            "droppedCap": 0, "purged": 0, "day": None, "dailyEvents": 0, "dailyBytes": 0, "last": "none",
        }
        clock = 0
        for step in script.split(";"):
            tokens = step.split(" ")
            op = tokens[0]
            if op in ("notice", "accept", "decline", "revoke"):
                if len(tokens) != 1:
                    raise ValueError(f"invalidScript {step}")
                self.consent(q, op)
            elif op == "flush":
                if len(tokens) != 1:
                    raise ValueError(f"invalidScript {step}")
                self.flush(q)
            elif op == "clock":
                if len(tokens) != 2 or not re.fullmatch(r"[+-]?[0-9]+", tokens[1]) or int(tokens[1]) < 0:
                    raise ValueError(f"invalidScript {step}")
                clock = int(tokens[1])
            else:
                repeats, name, fields = self.parse_send(tokens, step)
                for _ in range(repeats):
                    q["last"] = self.submit(q, name, fields, clock)
        return q

    @staticmethod
    def parse_send(tokens: list, step: str) -> tuple:
        op = tokens[0]
        if op == "send":
            repeats = 1
        elif op.startswith("send*") and re.fullmatch(r"[+-]?[0-9]+", op[5:]) and int(op[5:]) >= 1:
            repeats = int(op[5:])
        else:
            raise ValueError(f"invalidScript {step}")
        if len(tokens) < 2 or not tokens[1]:
            raise ValueError(f"invalidScript {step}")
        fields = []
        for token in tokens[2:]:
            if "=" not in token or token.startswith("="):
                raise ValueError(f"invalidScript {step}")
            key, value = token.split("=", 1)
            fields.append((key, value))
        return repeats, tokens[1], fields

    @staticmethod
    def withdraw(q: dict) -> None:
        q["purged"] += len(q["pending"])
        q["pending"] = []
        q["consent"] = "revoked"
        q["notice"] = False

    def consent(self, q: dict, op: str) -> None:
        if op == "notice":
            q["notice"] = True
        elif op == "accept":
            if q["notice"]:
                q["consent"] = "optedIn"
        elif op == "decline":
            if q["consent"] == "optedIn":
                self.withdraw(q)
            else:
                q["consent"] = "declined"
                q["notice"] = False
        elif op == "revoke" and q["consent"] == "optedIn":
            self.withdraw(q)

    def submit(self, q: dict, name: str, fields: list, at: int) -> str:
        if q["consent"] != "optedIn":
            q["droppedNoConsent"] += 1
            return "droppedNoConsent"
        refusal = self.inspect(name, fields)
        if refusal:
            kind, text = refusal
            q[{"pii": "rejectedPII", "unlisted": "rejectedUnlisted", "invalid": "rejectedInvalid"}[kind]] += 1
            return text
        size = self.encoded_bytes(name, fields)
        day = max(0, at) // self.c["secondsPerDay"]
        if q["day"] != day:
            q["day"], q["dailyEvents"], q["dailyBytes"] = day, 0, 0
        if q["dailyEvents"] + 1 > self.c["maxEventsPerDay"]:
            q["droppedCap"] += 1
            return "droppedDailyEventCap"
        if q["dailyBytes"] + size > self.c["maxBytesPerDay"]:
            q["droppedCap"] += 1
            return "droppedDailyByteCap"
        q["dailyEvents"] += 1
        q["dailyBytes"] += size
        q["pending"].append(size)
        return "queued"

    def flush(self, q: dict) -> None:
        if q["consent"] != "optedIn" or not q["pending"]:
            return
        batch = q["pending"][: self.c["telemetryBatchSize"]]
        q["pending"] = q["pending"][len(batch):]
        q["transmitted"] += len(batch)
        q["transmittedBytes"] += sum(batch)
        q["batches"] += 1

    def telemetry_line(self, case: dict) -> str:
        q = self.run(case["script"])
        keys = ("transmitted", "transmittedBytes", "batches", "droppedNoConsent", "rejectedPII",
                "rejectedUnlisted", "rejectedInvalid", "droppedCap", "purged")
        return " ".join(
            [case["id"], f"consent={q['consent']}", f"notice={'true' if q['notice'] else 'false'}", f"queued={len(q['pending'])}"]
            + [f"{k}={q[k]}" for k in keys]
            + [f"last={q['last']}"]
        )


# MARK: - The check


def read_texts(root: Path) -> dict:
    texts = {}
    for name in FILES + (Path(__file__).resolve().relative_to(root).as_posix(),):
        path = root / name
        texts[name] = path.read_text(encoding="utf-8") if path.exists() else None
    return texts


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    return re.sub(r"//[^\n]*", "", text)


def check(texts: dict) -> list:
    problems: list = []
    for name in FILES:
        if texts.get(name) is None:
            problems.append(f"{name} 不存在")
    if problems:
        return problems
    for name, text in texts.items():
        if text is None:
            continue
        for word in FORBIDDEN_WORDS:
            if word in text:
                problems.append(f"{name} 有禁止詞 {word!r}")

    spec_text, engine_text, doc_text = texts[SPEC], texts[ENGINE], texts[DOC]
    for name, text in ((SPEC, spec_text), (ENGINE, engine_text)):
        imports = re.findall(r"^\s*import\s+(\w+)", text, re.M)
        if imports != ["Foundation"]:
            problems.append(f"{name} 只能 import Foundation，現在是 {imports}")
        code = strip_comments(text)
        for m in FLOAT_TYPES.finditer(code):
            problems.append(f"{name} 用了浮點型別 {m[1]}")
        for m in BANNED_APIS.finditer(code):
            problems.append(f"{name} 用了評分、網路或識別符 API {m[1]}")
    for m in ENGINE_MAGIC.finditer(strip_comments(engine_text)):
        problems.append(f"{ENGINE} 寫死了上限 {m[1]}；改讀 AppStoreReviewTelemetryRegistry")
    for symbol in ENGINE_SYMBOLS:
        if symbol not in engine_text:
            problems.append(f"{ENGINE} 少了 {symbol}")
    for needle in ("AppStoreReviewTelemetryRegistry", "AppStoreReviewTelemetryEngine", "docs/decisions/1526.md", "review_telemetry_privacy_audit.py"):
        if needle not in texts[TESTS]:
            problems.append(f"{TESTS} 沒有用到 {needle}")

    spec = parse_spec(spec_text)
    problems += check_constants(spec)
    problems += check_whitelist(spec)
    problems += check_scenarios(spec)
    if problems:
        return problems
    model = Model(spec)
    lines = recompute_lines(spec, model, problems)
    problems += check_coverage(lines)
    problems += check_doc(doc_text, spec, lines)
    return problems


def check_constants(spec: dict) -> list:
    problems = []
    ids = [cid for cid, _, _ in spec["constants"]]
    for cid in sorted({i for i in ids if ids.count(i) > 1}):
        problems.append(f"常數 {cid} 重複")
    table = {cid: (value, source) for cid, value, source in spec["constants"]}
    for cid, (value, source) in table.items():
        if source not in SOURCES:
            problems.append(f"常數 {cid} 的來源級別 {source} 不是 {SOURCES}")
        if cid not in spec["lets"]:
            problems.append(f"常數 {cid} 沒有 static let")
        elif spec["lets"][cid] != value:
            problems.append(f"常數 {cid}：表上 {value}，static let 是 {spec['lets'][cid]}")
    for cid in spec["lets"]:
        if cid not in table:
            problems.append(f"static let {cid} 不在常數表")
    for cid, pinned in PINNED.items():
        if cid not in table:
            problems.append(f"少了常數 {cid}")
        elif table[cid] != pinned:
            problems.append(f"常數 {cid} 應該是 {pinned}，現在是 {table[cid]}")
    for cid in table:
        if cid not in PINNED:
            problems.append(f"常數 {cid} 不在決策的釘選表")
    if spec["uuidGroups"] != UUID_GROUPS:
        problems.append(f"UUID 分組應該是 {UUID_GROUPS}，現在是 {spec['uuidGroups']}")
    elif sum(UUID_GROUPS) + len(UUID_GROUPS) - 1 != table.get("uuidLength", (0,))[0]:
        problems.append("UUID 分組加連字號不等於 uuidLength")
    return problems


def check_whitelist(spec: dict) -> list:
    problems = []
    keys = tuple(k for k, _ in spec["fields"])
    if keys != FIELD_KEYS:
        problems.append(f"白名單欄位應該依序是 {FIELD_KEYS}，現在是 {keys}")
    for key, rule in spec["fields"]:
        if rule[0] == "integerRange" and not 0 <= rule[1] <= rule[2]:
            problems.append(f"欄位 {key} 的範圍 {rule[1:]} 不合理")
        if rule[0] == "oneOf" and (not rule[1] or len(set(rule[1])) != len(rule[1])):
            problems.append(f"欄位 {key} 的選項是空的或重複")
    names = [n for n, _ in spec["events"]]
    if len(names) < 3 or len(set(names)) != len(names):
        problems.append(f"白名單事件太少或重複：{names}")
    for name, fields in spec["events"]:
        for key in fields:
            if key not in keys:
                problems.append(f"事件 {name} 列了不在白名單的欄位 {key}")
    for key in REQUIRED_FORBIDDEN_KEYS:
        if key not in spec["forbiddenKeys"]:
            problems.append(f"禁止鍵名少了 {key}")
    if len(set(spec["forbiddenKeys"])) != len(spec["forbiddenKeys"]):
        problems.append("禁止鍵名重複")
    if not spec["forbiddenSegments"]:
        problems.append("禁止片段是空的")
    model_spec = dict(spec)
    model_spec["constants"] = spec["constants"] or [(k, v, s) for k, (v, s) in PINNED.items()]
    model = Model(model_spec)
    for key in keys:
        if model.pii_rule(key, "") is not None:
            problems.append(f"白名單欄位 {key} 會被禁止鍵名擋下")
    return problems


def check_scenarios(spec: dict) -> list:
    problems = []
    rows = spec["scenarios"]
    if len(rows) != 12:
        problems.append(f"情境應該是 12 組，現在是 {len(rows)}")
    ids = [r["id"] for r in rows]
    for sid in sorted({i for i in ids if ids.count(i) > 1}):
        problems.append(f"情境 {sid} 重複")
    counts = (len(spec["promptCases"]), len(spec["telemetryCases"]))
    if counts != (9, 7):
        problems.append(f"標準個案應該是 9/7 共 16 個，現在是 {counts}")
    case_ids = [c["id"] for c in spec["promptCases"]] + [c["id"] for c in spec["telemetryCases"]]
    for cid in sorted({i for i in case_ids if case_ids.count(i) > 1}):
        problems.append(f"標準個案 {cid} 重複")
    covered = {cid for r in rows for cid in r["cases"]}
    for cid in case_ids:
        if cid not in covered:
            problems.append(f"標準個案 {cid} 不屬於任何情境")
    for cid in sorted(covered - set(case_ids)):
        problems.append(f"情境引用了不存在的個案 {cid}")
    for r in rows:
        if r["guideline"] not in GUIDELINES:
            problems.append(f"情境 {r['id']} 的準則 {r['guideline']} 不是 {GUIDELINES}")
    return problems


def recompute_lines(spec: dict, model: Model, problems: list) -> list:
    lines = []
    for case in spec["promptCases"]:
        lines.append(recompute(case, model.prompt_line, problems))
    for case in spec["telemetryCases"]:
        lines.append(recompute(case, model.telemetry_line, problems))
    return [line for line in lines if line]


def recompute(case: dict, render, problems: list) -> str:
    try:
        line = render(case)
    except (ValueError, KeyError) as error:
        problems.append(f"標準個案 {case['id']} 算不出來：{error}")
        return ""
    expected = f"{case['id']} {case['expected']}"
    if line != expected:
        problems.append(f"標準個案 {case['id']}：Swift 寫 {expected!r}，重算是 {line!r}")
    return line


def check_coverage(lines: list) -> list:
    problems = []
    reasons = {m for line in lines for m in re.findall(r" reason=(\w+)", line)}
    for reason in REQUIRED_REASONS:
        if reason not in reasons:
            problems.append(f"16 個個案沒有涵蓋 reason={reason}")
    text = "\n".join(lines)
    if not re.search(r"consent=undecided .*transmitted=0 ", text):
        problems.append("16 個個案沒有「未同意零外送」")
    if not re.search(r"consent=revoked .*queued=0 .*purged=[1-9]", text):
        problems.append("16 個個案沒有「撤回即清空」")
    for rule in ("forbiddenKey", "emailLike"):
        if f":{rule}" not in text:
            problems.append(f"16 個個案沒有 PII 規則 {rule}")
    if "droppedCap=0 " in text and not re.search(r"droppedCap=[1-9]", text):
        problems.append("16 個個案沒有每日封頂")
    return problems


def check_doc(doc: str, spec: dict, lines: list) -> list:
    problems = []
    parsed = parse_doc(doc)
    if parsed["first"] != HEADING:
        problems.append(f"{DOC} 第一行應該是決策標題")
    for n in OTHER_DECISIONS:
        if f"決策 {n}" not in doc:
            problems.append(f"{DOC} 沒有交代和決策 {n} 的邊界")
    if "## 3. 舊版功能與外部專案查核" not in doc:
        problems.append(f"{DOC} 少了「舊版功能與外部專案查核」")
    if sorted(parsed["constants"]) != sorted(spec["constants"]):
        problems.append(f"{DOC} 的常數表和 Swift 不一致：文件 {sorted(parsed['constants'])}，Swift {sorted(spec['constants'])}")
    if tuple(parsed["fields"]) != tuple(k for k, _ in spec["fields"]):
        problems.append(f"{DOC} 的欄位表和 Swift 不一致：{parsed['fields']}")
    if parsed["events"] != [n for n, _ in spec["events"]]:
        problems.append(f"{DOC} 的事件表和 Swift 不一致：{parsed['events']}")
    if parsed["scenarios"] != [r["id"] for r in spec["scenarios"]]:
        problems.append(f"{DOC} 的情境表和 Swift 不一致：{parsed['scenarios']}")
    table = section(doc, "## 6.")
    for key in spec["forbiddenKeys"] + spec["forbiddenSegments"]:
        if f"`{key}`" not in table:
            problems.append(f"{DOC} 的 §6 沒有列禁止鍵名或片段 {key}")
    if parsed["lines"] != lines:
        problems.append(f"{DOC} 的 16 行逐字核對和重算不一致：文件 {parsed['lines']}，重算 {lines}")
    for cid, _, source in spec["constants"]:
        if source == "gameDefault" and f"`{cid}`" not in parsed["pending"]:
            problems.append(f"{DOC} 的未決清單（§9）沒有遊戲預設 {cid}")
    return problems


# MARK: - Output


def pending(texts: dict) -> list:
    spec = parse_spec(texts[SPEC])
    rows = []
    for cid, value, source in spec["constants"]:
        if source == "gameDefault":
            rows.append(f"常數 {cid} = {value}（gameDefault，待真實遊玩校準）")
    for line in parse_doc(texts[DOC])["pending"].splitlines():
        if re.match(r"^- \*\*P\d+", line):
            rows.append("文件 " + line[2:])
    return rows


# MARK: - Self-test


def selftest() -> int:
    failures = 0

    def expect(name: str, condition: bool) -> None:
        nonlocal failures
        if not condition:
            failures += 1
            print(f"FAIL {name}")

    texts = read_texts(ROOT)
    model = Model(parse_spec(texts[SPEC]))
    # The rules on their own.
    expect("IPv4 被認出", model.pattern(b"10.0.0.1") == "ipv4Like")
    expect("版本 1.0.0 不是 IPv4", model.pattern(b"1.0.0") is None)
    expect("256.1.1.1 不是 IPv4", not model.ipv4(b"256.1.1.1"))
    expect("大寫 UUID", model.pattern(b"6F9619FF-8B86-D011-B42D-00C04FC964FF") == "uuidLike")
    expect("座標", model.pattern(b"25.0478") == "coordinateLike")
    expect("三位小數不是座標", model.pattern(b"25.047") is None)
    expect("9 位數字", model.pattern(b"912345678") == "longDigitRun")
    expect("8 位數字放行", model.pattern(b"91234567") is None)
    expect("郵箱", model.pattern(b"a@b") == "emailLike")
    expect("鍵名 User-ID", model.pii_rule("User-ID", "x") == "forbiddenKey")
    expect("鍵名 contact_email", model.pii_rule("contact_email", "x") == "forbiddenKey")
    expect("白名單鍵不擋", all(model.pii_rule(k, "") is None for k in FIELD_KEYS))
    expect("怪鍵名紀錄成 redacted", model.display("Bad Key") == "redacted")
    expect("milestone_tier 前導零", not model.valid("01", ("integerRange", 0, 9)))
    expect("版本四段不合格", not model.valid("1.2.3.4", ("version",)))

    base = check(texts)
    expect("目前的檔案通過", base == [])
    for problem in base:
        print(f"  {problem}")

    tampers = [
        ("年度配額 3→4", SPEC, 'constant("maxPromptsPerRollingYear", 3,', 'constant("maxPromptsPerRollingYear", 4,'),
        ("年度配額 static let 不一致", SPEC, "static let maxPromptsPerRollingYear = 3", "static let maxPromptsPerRollingYear = 4"),
        ("滾動窗 365→366", SPEC, 'constant("rollingYearDays", 365,', 'constant("rollingYearDays", 366,'),
        ("冷卻 45→44", SPEC, 'constant("minCooldownDaysBetweenPrompts", 45,', 'constant("minCooldownDaysBetweenPrompts", 44,'),
        ("冷卻 static let 改 30", SPEC, "static let minCooldownDaysBetweenPrompts = 45", "static let minCooldownDaysBetweenPrompts = 30"),
        ("每版本 1→2", SPEC, 'constant("maxPromptsPerAppVersion", 1,', 'constant("maxPromptsPerAppVersion", 2,'),
        ("閃退窗 72→48", SPEC, 'constant("recentCrashWithinHours", 72,', 'constant("recentCrashWithinHours", 48,'),
        ("閃退窗標成 exactMath", SPEC, 'constant("recentCrashWithinHours", 72, .gameDefault,', 'constant("recentCrashWithinHours", 72, .exactMath,'),
        ("年度配額標成 gameDefault", SPEC, 'constant("maxPromptsPerRollingYear", 3, .exactMath,', 'constant("maxPromptsPerRollingYear", 3, .gameDefault,'),
        ("遊玩分鐘 25→20", SPEC, 'constant("minPlayMinutesBeforePrompt", 25,', 'constant("minPlayMinutesBeforePrompt", 20,'),
        ("準點門檻 900→800", SPEC, 'constant("onTimeBreakthroughPermille", 900,', 'constant("onTimeBreakthroughPermille", 800,'),
        ("每日事件 40→400", SPEC, 'constant("maxEventsPerDay", 40,', 'constant("maxEventsPerDay", 400,'),
        ("每日位元組 3072→65536", SPEC, 'constant("maxBytesPerDay", 3072,', 'constant("maxBytesPerDay", 65536,'),
        ("常數重複", SPEC, 'constant("uuidLength", 36,', 'constant("uuidLength", 36, .exactMath, "x"),\n        constant("uuidLength", 36,'),
        ("UUID 分組改了", SPEC, "static let uuidGroupLengths = [8, 4, 4, 4, 12]", "static let uuidGroupLengths = [8, 4, 4, 12]"),
        ("白名單加入 user_id", SPEC, 'field("region_id", .slug),', 'field("region_id", .slug),\n        field("user_id", .slug),'),
        ("白名單少了 language_code", SPEC, 'field("language_code",', 'xfield("language_code",'),
        ("事件列了未知欄位", SPEC, 'event("review_prompt_shown", fields: ["app_version"])', 'event("review_prompt_shown", fields: ["app_version", "player_name"])'),
        ("禁止鍵名少了 idfv", SPEC, '"idfa", "idfv", "device_name",', '"idfa", "device_name",'),
        ("禁止鍵名少了 email", SPEC, '"user_id", "apple_id", "email",', '"user_id", "apple_id",'),
        ("少一組情境", SPEC, 'scenario("s07-negative-balance",', 'xscenario("s07-negative-balance",'),
        ("情境準則寫錯", SPEC, 'guideline: "5.1.1", cases: ["tm-03', 'guideline: "4.0", cases: ["tm-03'),
        ("情境引用不存在個案", SPEC, 'cases: ["rv-08-negative-balance"]', 'cases: ["rv-08-negative-balance", "rv-99"]'),
        ("首次彈評期望改成 blocked", SPEC, 'expected: "verdict=prompt reason=none tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=false yearPrompts=0', 'expected: "verdict=blocked reason=none tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=false yearPrompts=0'),
        ("44 天寫成放行", SPEC, 'expected: "verdict=blocked reason=cooldown', 'expected: "verdict=prompt reason=none'),
        ("45 天改成 44 天輸入", SPEC, "history: [record(at: 96_112_000, version: 1)]", "history: [record(at: 96_198_400, version: 1)]"),
        ("71 小時改成 72 小時輸入", SPEC, "crashAt: 99_744_400", "crashAt: 99_740_800"),
        ("死結數歸零", SPEC, "deadlocks: 2, negative: false", "deadlocks: 0, negative: false"),
        ("未同意改成有送出", SPEC, 'expected: "consent=undecided notice=false queued=0 transmitted=0', 'expected: "consent=undecided notice=false queued=0 transmitted=1'),
        ("撤回不清空", SPEC, "droppedCap=0 purged=3 last=droppedNoConsent", "droppedCap=0 purged=0 last=droppedNoConsent"),
        ("腳本拿掉 notice（未看說明就同意）", SPEC, 'script: "notice;accept;send frame_bucket_sample frame_bucket_ms=16 idfv=', 'script: "accept;send frame_bucket_sample frame_bucket_ms=16 idfv='),
        ("位元組總數寫錯", SPEC, "transmittedBytes=189", "transmittedBytes=190"),
        ("每日封頂改成 42 次", SPEC, "send*41 frame_bucket_sample", "send*42 frame_bucket_sample"),
        ("少一個標準個案", SPEC, 'telemetryCase("tm-07-daily-event-cap"', 'xtelemetryCase("tm-07-daily-event-cap"'),
        ("Spec import StoreKit", SPEC, "import Foundation", "import Foundation\nimport StoreKit"),
        ("Spec 用 Double", SPEC, "enum AppStoreReviewTelemetryRegistry {", "enum AppStoreReviewTelemetryRegistry {\n    static let ratio: Double = 0"),
        ("Engine import SwiftUI", ENGINE, "import Foundation", "import Foundation\nimport SwiftUI"),
        ("Engine 用 Float", ENGINE, "enum AppStoreReviewTelemetryEngine {", "enum AppStoreReviewTelemetryEngine {\n    static let scale: Float = 1"),
        ("Engine 呼叫 URLSession", ENGINE, "enum AppStoreReviewTelemetryEngine {", "enum AppStoreReviewTelemetryEngine {\n    static let session = URLSession.shared"),
        ("Engine 讀 identifierForVendor", ENGINE, "enum AppStoreReviewTelemetryEngine {", "enum AppStoreReviewTelemetryEngine {\n    static let id = identifierForVendor"),
        ("Engine 寫死 365", ENGINE, "enum AppStoreReviewTelemetryEngine {", "enum AppStoreReviewTelemetryEngine {\n    static let year = 365"),
        ("Engine 寫死 45", ENGINE, "enum AppStoreReviewTelemetryEngine {", "enum AppStoreReviewTelemetryEngine {\n    static let cooldown = 45"),
        ("Engine 撤回不清空", ENGINE, "pending.removeAll()", "pending.reserveCapacity(0)"),
        ("Engine 未同意也收", ENGINE, "guard consent == .optedIn else {\n            droppedNoConsent", "guard true else {\n            droppedNoConsent"),
        ("Engine 不需說明就同意", ENGINE, "guard noticeShown else { return false }", "_ = noticeShown"),
        ("文件標題改了", DOC, "### 1526. App Store", "### 1527. App Store"),
        ("文件常數表值不一致", DOC, "| `minCooldownDaysBetweenPrompts` | 45 |", "| `minCooldownDaysBetweenPrompts` | 30 |"),
        ("文件逐字行改一字", DOC, "rv-04-cooldown-44-days verdict=blocked", "rv-04-cooldown-44-days verdict=Blocked"),
        ("文件未決清單少了遊戲預設", DOC, "`stableNoDeadlockSeconds` 600 都還沒", "stableNoDeadlockSeconds 600 都還沒"),
        ("文件沒提決策 1522", DOC, "決策 1522", "決策 X522"),
        ("文件少了查核段", DOC, "## 3. 舊版功能與外部專案查核", "## 3. 查核"),
        ("文件情境表少一列", DOC, "| `s06-active-deadlock` |", "| s06-active-deadlock |"),
        ("文件禁止鍵名少了 save_raw_payload", DOC, "`save_raw_payload`、`serial`", "`serial`"),
        ("文件出現私人路徑", DOC, "## 1. 背景", "/Us" + "ers/x\n\n## 1. 背景"),
        ("文件出現參考目錄名", DOC, "## 1. 背景", "rail-" + "reference\n\n## 1. 背景"),
        ("測試檔出現禁止詞", TESTS, "import XCTest", "import XCTest\n// " + "@" + "claude"),
        ("測試檔不見", TESTS, None, None),
    ]
    caught = 0
    for name, path, old, new in tampers:
        mutated = dict(texts)
        if old is None:
            mutated[path] = None
        else:
            if mutated[path] is None or old not in mutated[path]:
                expect(f"竄改「{name}」找不到原文 {old!r}", False)
                continue
            mutated[path] = mutated[path].replace(old, new, 1)
        if check(mutated):
            caught += 1
        else:
            expect(f"竄改「{name}」沒被攔下", False)
    expect(f"竄改測試至少 38 種（現在 {len(tampers)}）", len(tampers) >= 38)
    print(f"selftest: {caught}/{len(tampers)} 種竄改被攔下，失敗 {failures} 項")
    return 1 if failures else 0


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description="Decision 1526 audit")
    parser.add_argument("--check", action="store_true", help="檢查 Swift、文件與 16 個個案；有差異就以 1 結束")
    parser.add_argument("--selftest", action="store_true", help="規則單元測試與竄改測試")
    parser.add_argument("--pending", action="store_true", help="列出還沒校準的遊戲預設（未決清單）")
    parser.add_argument("--lines", action="store_true", help="印出重算的 16 行")
    args = parser.parse_args(argv)
    if not (args.check or args.selftest or args.pending or args.lines):
        args.check = True
    status = 0
    texts = read_texts(ROOT)
    if args.check:
        problems = check(texts)
        for problem in problems:
            print(f"差異：{problem}")
        print(f"check: 差異 {len(problems)} 項")
        status |= 1 if problems else 0
    if args.lines:
        spec = parse_spec(texts[SPEC])
        problems: list = []
        print("\n".join(recompute_lines(spec, Model(spec), problems)))
        for problem in problems:
            print(f"差異：{problem}")
    if args.pending:
        rows = pending(texts)
        print("\n".join(rows))
        print(f"pending: {len(rows)} 項")
    if args.selftest:
        status |= selftest()
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
