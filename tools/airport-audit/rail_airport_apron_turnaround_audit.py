#!/usr/bin/env python3
"""Audit of decision 1568 (RAIL-AIRPORT-APRON-TURNAROUND-SPEC).

Reads Sources/GamePresentation/RailAirportApronTurnaroundSpec.swift,
Sources/GamePresentation/RailAirportApronTurnaroundEngine.swift,
Tests/GamePresentationTests/RailAirportApronTurnaroundTests.swift and
docs/decisions/1568.md. Parses the registry's Swift literals, checks the
constants, aircraft types, airports, airport railways, scenarios and the
decision's tables against one another, and recomputes the sixteen standard
cases with its own copy of the engine's integer rules, comparing each
output exactly with the registry, the decision and the tests.

  --check     run every check (the default)
  --selftest  tamper with in-memory copies in 30 or more ways; each must be caught
  --pending   list every value still marked gameDefault

Python standard library only; no floating point in the rules.
"""

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PATHS = {
    "spec": "Sources/GamePresentation/RailAirportApronTurnaroundSpec.swift",
    "engine": "Sources/GamePresentation/RailAirportApronTurnaroundEngine.swift",
    "tests": "Tests/GamePresentationTests/RailAirportApronTurnaroundTests.swift",
    "decision": "docs/decisions/1568.md",
    "tool": "tools/airport-audit/rail_airport_apron_turnaround_audit.py",
}
HEADING = (
    "### 1568. 空側機坪鄰位機型互鎖、跨腿同機輪轉與機場快線末班接駁保留契約"
    "（RAIL-AIRPORT-APRON-TURNAROUND-SPEC）"
)
FORMULA_VERSION = "rail-airport-apron-turnaround-v1"
SOURCES = {"exactMath", "publishedFigure", "gameDefault"}
AIRPORTS = ["NGO", "KIX", "HKG", "TPE", "TSA", "FUK"]
CURFEWED = {"TSA", "FUK"}
LINKS = ["NGO-MUSKY", "KIX-HARUKA", "KIX-RAPIT", "HKG-AEL", "TPE-AMRT"]
CONSTANTS = {
    "secondsPerMinute": ("s", "exactMath"),
    "secondsPerDay": ("s", "exactMath"),
    "landingRoundingSec": ("s", "exactMath"),
    "codeCMinWingspanMm": ("mm", "publishedFigure"),
    "codeDMinWingspanMm": ("mm", "publishedFigure"),
    "codeEMinWingspanMm": ("mm", "publishedFigure"),
    "codeFMinWingspanMm": ("mm", "publishedFigure"),
    "codeFLimitWingspanMm": ("mm", "publishedFigure"),
    "codeCClearanceMm": ("mm", "publishedFigure"),
    "codeDEFClearanceMm": ("mm", "publishedFigure"),
    "standDeferMaxSec": ("s", "gameDefault"),
    "airframeSwapThresholdSec": ("s", "gameDefault"),
    "minHoldPassengers": ("pax", "gameDefault"),
    "minimumPossessionSec": ("s", "gameDefault"),
}
BOUNDARY_WORDS = (
    "1399", "1547", "1527", "1287", "1318", "AirportTaxiConflictResolver", "Map3DAircraft", "giveRoom",
    "AirportCatalog", "MultiRegionHolidayMultiplier", "RailRopewayMountainAirport", "turnaround",
)
ENGINE_FUNCTIONS = (
    "ceilDiv", "clock", "code", "envelopeMaxMm", "clearanceMm", "pairClearanceMm", "requiredCentreDistanceMm",
    "conflicts", "lock", "clashes", "standLock", "roundedLanding", "groundSec", "open", "turnaround",
    "lastTrainHold", "evaluate", "selfCheck",
)
# Words no file of this decision may hold, kept in pieces so this file does
# not hold them either.
FORBIDDEN = [
    "@" + "claude", "/" + "Users/", "chien" + "linyeh", "railway-assets" + "-private",
    "railway-reference" + "-private", "duet" + "-ultra", "Swift" + "RailMac", "upd" + "ate/",
    "reference" + "_snapshot", "rail" + "-reference", "site_archive" + "_clean",
]
DOLLAR = chr(36)
FLOAT_TYPES = ("Double", "Float", "CGFloat", "Decimal")


# ---------------------------------------------------------------- Swift literals

TOKEN = re.compile(r'\s+|//[^\n]*|"(?:[^"\\\n]|\\.)*"|-?\d[\d_]*|[A-Za-z_][A-Za-z0-9_]*|\.\.\.|[()\[\],:.]')


def tokenize(text):
    tokens, at = [], 0
    while at < len(text):
        match = TOKEN.match(text, at)
        if not match:
            raise ValueError(f"cannot read Swift literal at {text[at:at + 30]!r}")
        token = match.group(0)
        at = match.end()
        if token.isspace() or token.startswith("//"):
            continue
        tokens.append(token)
    return tokens


class Literal:
    """Reads Swift's array, call, enum-case, string, integer and nil literals."""

    def __init__(self, tokens):
        self.tokens, self.at = tokens, 0

    def peek(self):
        return self.tokens[self.at] if self.at < len(self.tokens) else None

    def take(self, expected=None):
        token = self.peek()
        if expected is not None and token != expected:
            raise ValueError(f"expected {expected!r}, found {token!r}")
        self.at += 1
        return token

    def value(self):
        token = self.take()
        if token == "[":
            items = []
            while self.peek() != "]":
                items.append(self.value())
                if self.peek() == ",":
                    self.take()
            self.take("]")
            return items
        if token.startswith('"'):
            return token[1:-1].replace('\\"', '"')
        if re.fullmatch(r"-?\d[\d_]*", token):
            return int(token.replace("_", ""))
        if token == "nil":
            return None
        if token in ("true", "false"):
            return token == "true"
        if token == ".":
            name = self.take()
            if self.peek() == "(":
                return {"_case": name, "args": self.arguments()}
            return {"_case": name}
        if re.fullmatch(r"[A-Za-z_]\w*", token):
            if self.peek() == "(":
                return {"_type": token, **self.arguments()}
            raise ValueError(f"unexpected identifier {token!r}")
        raise ValueError(f"unexpected token {token!r}")

    def arguments(self):
        self.take("(")
        out, index = {}, 0
        while self.peek() != ")":
            if self.tokens[self.at + 1] == ":" and re.fullmatch(r"[A-Za-z_]\w*", self.peek()):
                label = self.take()
                self.take(":")
            else:
                label = f"_{index}"
            out[label] = self.value()
            index += 1
            if self.peek() == ",":
                self.take()
        self.take(")")
        return out


def swift_static(spec, name):
    """The literal assigned to `static let name` (typed or not)."""
    match = re.search(rf"static let {name}(?:: [^=]+)? = ", spec)
    if not match:
        raise ValueError(f"static let {name} not found")
    rest = spec[match.end():]
    if rest[0] in "[\"" or rest[0].isdigit() or rest[0] == "-":
        if rest[0] == "[":
            depth, end, in_string = 0, 0, False
            for index, char in enumerate(rest):
                if char == '"' and rest[index - 1] != "\\":
                    in_string = not in_string
                elif not in_string and char == "[":
                    depth += 1
                elif not in_string and char == "]":
                    depth -= 1
                    if depth == 0:
                        end = index + 1
                        break
            body = rest[:end]
        else:
            body = rest.split("\n", 1)[0]
        return Literal(tokenize(body)).value()
    raise ValueError(f"static let {name} is not a literal")


def load_registry(spec):
    reg = {
        "formulaVersion": swift_static(spec, "formulaVersion"),
        "statics": {name: swift_static(spec, name) for name in CONSTANTS},
        "constants": swift_static(spec, "constants"),
        "types": swift_static(spec, "aircraftTypes"),
        "airports": swift_static(spec, "airports"),
        "links": swift_static(spec, "railLinks"),
        "scenarios": swift_static(spec, "scenarios"),
        "cases": swift_static(spec, "cases"),
        "pending": swift_static(spec, "pendingAssumptions"),
    }
    reg["k"] = {item["name"]: item["value"] for item in reg["constants"]}
    return reg


# ---------------------------------------------------------------- the engine, again

def ceil_div(numerator, denominator):
    return (numerator + denominator - 1) // denominator


def clock(sec):
    hours, minutes, seconds = sec // 3600, (sec % 3600) // 60, sec % 60
    base = f"{hours:02d}:{minutes:02d}"
    return base if seconds == 0 else f"{base}:{seconds:02d}"


class Engine:
    def __init__(self, reg):
        self.k = reg["k"]
        self.types = {t["code"]: t for t in reg["types"]}
        self.airports = {a["code"]: a for a in reg["airports"]}
        self.links = {link["id"]: link for link in reg["links"]}

    # 1. stands
    def code(self, span):
        k = self.k
        if span < k["codeCMinWingspanMm"] or span >= k["codeFLimitWingspanMm"]:
            return None
        if span < k["codeDMinWingspanMm"]:
            return "codeC"
        if span < k["codeEMinWingspanMm"]:
            return "codeD"
        if span < k["codeFMinWingspanMm"]:
            return "codeE"
        return "codeF"

    def envelope_max(self, code):
        k = self.k
        return {
            "codeC": k["codeDMinWingspanMm"], "codeD": k["codeEMinWingspanMm"],
            "codeE": k["codeFMinWingspanMm"], "codeF": k["codeFLimitWingspanMm"],
        }[code] - 1

    def clearance(self, span):
        return self.k["codeCClearanceMm"] if span < self.k["codeDMinWingspanMm"] else self.k["codeDEFClearanceMm"]

    def conflicts(self, distance, a, b):
        return 2 * distance < a + b + 2 * max(self.clearance(a), self.clearance(b))

    def lock(self, distance, span, envelope):
        k = self.k
        widest = self.envelope_max(envelope)
        if not self.conflicts(distance, span, widest):
            return None
        wide = 2 * distance - span - 2 * k["codeDEFClearanceMm"]
        if wide >= k["codeDMinWingspanMm"]:
            return min(wide, widest)
        narrow = min(k["codeDMinWingspanMm"] - 1, 2 * distance - span - 2 * self.clearance(span))
        return narrow if narrow >= k["codeCMinWingspanMm"] else "blocked"

    def clashes(self, neighbors, span, on, off):
        out = []
        for n in neighbors:
            o = n["occupant"]
            if o and o["inSec"] < off and on < o["outSec"] and self.conflicts(n["centreDistanceMm"], span, o["wingspanMm"]):
                out.append(n)
        return out

    def stand(self, r):
        head = r["airport"] + " "
        rejected = lambda reason: f"{head}rejected {r['typeCode']}@{r['stand']} reason={reason}"
        occupants = [n["occupant"] for n in r["neighbors"] if n["occupant"]]
        if r["onSec"] < 0 or r["offSec"] < 0 or any(o["inSec"] < 0 or o["outSec"] < 0 for o in occupants):
            return rejected("negativeTime")
        fallback = r["fallbackWingspanMm"]
        if (r["wingspanMm"] <= 0 or (fallback is not None and fallback <= 0)
                or any(n["centreDistanceMm"] <= 0 for n in r["neighbors"]) or any(o["wingspanMm"] <= 0 for o in occupants)):
            return rejected("nonPositiveLength")
        if r["offSec"] <= r["onSec"] or any(o["outSec"] <= o["inSec"] for o in occupants):
            return rejected("emptyWindow")
        spans = [r["wingspanMm"]] + ([fallback] if fallback is not None else []) + [o["wingspanMm"] for o in occupants]
        if any(self.code(s) is None for s in spans):
            return rejected("outsideCodeCtoF")

        def locks_text(span):
            parts = []
            for n in r["neighbors"]:
                lock = self.lock(n["centreDistanceMm"], span, n["envelope"]["_case"])
                if lock == "blocked":
                    parts.append(f"{n['stand']}:blocked")
                elif lock is not None:
                    parts.append(f"{n['stand']}:cap={self.code(lock)}/{lock}")
            return ",".join(parts) if parts else "none"

        envelope = self.envelope_max(r["envelope"]["_case"])
        first = self.clashes(r["neighbors"], r["wingspanMm"], r["onSec"], r["offSec"])
        reason = "standEnvelope"
        if r["wingspanMm"] <= envelope:
            duration, start, waited, settled = r["offSec"] - r["onSec"], r["onSec"], [], False
            while start - r["onSec"] <= self.k["standDeferMaxSec"]:
                found = self.clashes(r["neighbors"], r["wingspanMm"], start, start + duration)
                if not found:
                    settled = True
                    break
                for n in found:
                    if n["stand"] not in waited:
                        waited.append(n["stand"])
                start = max(n["occupant"]["outSec"] for n in found)
            if settled:
                wait = start - r["onSec"]
                window = f"on={clock(start)} off={clock(start + duration)}"
                if wait == 0:
                    return f"{head}assigned {r['typeCode']}@{r['stand']} {window} locks={locks_text(r['wingspanMm'])}"
                return (f"{head}deferred {r['typeCode']}@{r['stand']} {window} wait=+{wait}s "
                        f"after={','.join(waited)} locks={locks_text(r['wingspanMm'])}")
            reason = "neighborConflict(" + ",".join(n["stand"] for n in first) + ")"
        if (r["fallbackTypeCode"] is not None and fallback is not None and fallback <= envelope
                and not self.clashes(r["neighbors"], fallback, r["onSec"], r["offSec"])):
            return (f"{head}downgrade->{r['fallbackTypeCode']}@{r['stand']} reason={reason} "
                    f"on={clock(r['onSec'])} off={clock(r['offSec'])} locks={locks_text(fallback)}")
        return rejected(reason)

    # 2. turnaround
    def body(self, span):
        return "narrow" if span < self.k["codeDMinWingspanMm"] else "wide"

    def ground(self, airport, body):
        steps = airport[body]
        return steps["deboardSec"] + steps["cleanSec"] + steps["boardSec"]

    def open(self, airport, key, sec):
        curfew = airport["curfew"]
        if curfew is None:
            return True
        day = sec % self.k["secondsPerDay"]
        return curfew["reopenSec"] <= day <= curfew[key]

    def turnaround(self, r):
        head = f"{r['tail']} {r['typeCode']}"
        rejected = lambda reason: f"{head} rejected reason={reason}"
        legs, spare = r["legs"], r["spare"]
        if (r["initialDelaySec"] < 0 or (spare is not None and spare["readySec"] < 0)
                or any(leg["scheduledOffSec"] < 0 or leg["scheduledInSec"] < 0 or leg["extraDelaySec"] < 0 for leg in legs)):
            return rejected("negativeTime")
        if (not legs or r["typeCode"] not in self.types
                or any(leg["from"] not in self.airports or leg["to"] not in self.airports for leg in legs)
                or (spare is not None and (spare["typeCode"] not in self.types or spare["airport"] not in self.airports))):
            return rejected("unknownCode")
        for before, leg in zip(legs, legs[1:]):
            if leg["from"] != before["to"]:
                return rejected(f"brokenChain({leg['flight']})")
        for before, leg in zip(legs, legs[1:]):
            if leg["scheduledOffSec"] < before["scheduledInSec"]:
                return rejected(f"airframeDoubleBooked({leg['flight']})")
        for leg in legs:
            if leg["scheduledInSec"] - self.airports[leg["to"]]["taxiInSec"] <= leg["scheduledOffSec"]:
                return rejected(f"impossibleBlockTime({leg['flight']})")
        parts, body = [head], self.body(self.types[r["typeCode"]]["wingspanMm"])
        swapped, ready_before, ended = False, 0, False
        for index, leg in enumerate(legs):
            route = f"{leg['flight']} {leg['from']}-{leg['to']}"
            if ended:
                parts.append(f"{leg['flight']} cancelled")
                continue
            origin, destination = self.airports[leg["from"]], self.airports[leg["to"]]
            off = leg["scheduledOffSec"] + r["initialDelaySec"] if index == 0 else max(leg["scheduledOffSec"], ready_before)
            note = ""
            if (index > 0 and not swapped and spare is not None and spare["airport"] == leg["from"]
                    and off - leg["scheduledOffSec"] > self.k["airframeSwapThresholdSec"]):
                spare_body = self.body(self.types[spare["typeCode"]]["wingspanMm"])
                spare_off = max(leg["scheduledOffSec"], spare["readySec"] + origin[spare_body]["boardSec"])
                if spare_off < off:
                    off, body, swapped, note = spare_off, spare_body, True, f" swap->{spare['tail']}"
            delay = off - leg["scheduledOffSec"]
            if not self.open(origin, "departureCutoffSec", off):
                parts.append(f"{route} curfewCancel off={clock(off)} cutoff={clock(origin['curfew']['departureCutoffSec'])}")
                ended = True
                continue
            airborne = leg["scheduledInSec"] - destination["taxiInSec"] - leg["scheduledOffSec"]
            land = ceil_div(off + airborne + leg["extraDelaySec"], self.k["landingRoundingSec"]) * self.k["landingRoundingSec"]
            if not self.open(destination, "arrivalCutoffSec", land):
                parts.append(f"{route}{note} off={clock(off)} land={clock(land)} divert->{destination['alternate']} delay=+{delay}s")
                ended = True
                continue
            in_block = land + destination["taxiInSec"]
            ready = in_block + self.ground(destination, body)
            parts.append(f"{route}{note} off={clock(off)} land={clock(land)} in={clock(in_block)} "
                         f"ready={clock(ready)} delay=+{delay}s")
            ready_before = ready
        return " | ".join(parts)

    # 3. last train
    def hold(self, r):
        head = f"{r['airport']} {r['flight']} "
        if r["inBlockSec"] < 0:
            return head + "rejected reason=negativeTime"
        if r["passengers"] < 0:
            return head + "rejected reason=negativeCount"
        link, airport = self.links.get(r["link"]), self.airports.get(r["airport"])
        if link is None or airport is None:
            return head + "rejected reason=unknownLink"
        if link["airport"] != airport["code"]:
            return head + "rejected reason=linkAirportMismatch"
        need = r["inBlockSec"] + airport["egressSec"]
        if need <= link["lastDepartureSec"]:
            return head + f"onTime {link['id']} need={clock(need)} last={clock(link['lastDepartureSec'])}"
        hold = need - link["lastDepartureSec"]
        released = head + f"released {link['id']} reason="
        if r["passengers"] < self.k["minHoldPassengers"]:
            return released + f"belowThreshold passengers={r['passengers']}<{self.k['minHoldPassengers']}"
        if hold > link["maxHoldSec"]:
            return released + f"exceedsMaxHold need=+{hold}s cap={link['maxHoldSec']}s"
        depart = link["lastDepartureSec"] + hold
        clear = depart + link["runSec"]
        start = max(link["possessionStartSec"], clear)
        length = link["firstTrainOutSec"] - start
        if length < self.k["minimumPossessionSec"]:
            return released + f"possessionClash need=+{hold}s possession={length}s<{self.k['minimumPossessionSec']}s"
        return head + (f"hold {link['id']} +{hold}s depart={clock(depart)} clear={clock(clear)} "
                       f"possession={clock(start)}-{clock(link['firstTrainOutSec'])}({length}s)")

    def evaluate(self, case_input):
        kind, request = case_input["_case"], case_input["args"]["_0"]
        return {"stand": self.stand, "turnaround": self.turnaround, "hold": self.hold}[kind](request)


# ---------------------------------------------------------------- the decision's tables

def number(text):
    return int(text.replace(",", "").strip())


def section(md, title):
    match = re.search(rf"^## {re.escape(title)}\n(.*?)(?=^## |\Z)", md, re.M | re.S)
    return match.group(1) if match else ""


def rows(text):
    out = []
    for line in text.splitlines():
        if line.startswith("| ") and not re.match(r"\|\s*-", line) and "---" not in line:
            inner = line.strip()[1:-1]
            out.append([cell.strip().replace("\\|", "|") for cell in re.split(r"(?<!\\)\|", inner)])
    return out[1:] if out else []


def pending_of(reg):
    out = [f"constant.{c['name']}" for c in reg["constants"] if c["source"]["_case"] == "gameDefault"]
    out += [f"airport.{a['code']}" for a in reg["airports"] if a["source"]["_case"] == "gameDefault"]
    out += [f"link.{link['id']}" for link in reg["links"] if link["source"]["_case"] == "gameDefault"]
    return out


def check(texts):
    errors = []
    err = errors.append
    spec, engine_src, tests, md, tool = (texts[key] for key in ("spec", "engine", "tests", "decision", "tool"))

    # Files: words, the dollar sign, imports, floating point, type names.
    for key, text in texts.items():
        for word in FORBIDDEN:
            if word.lower() in text.lower():
                err(f"{PATHS[key]}: forbidden word {word[:3]}…")
        if DOLLAR in text:
            err(f"{PATHS[key]}: holds a dollar sign")
    for key in ("spec", "engine"):
        imports = re.findall(r"^\s*(?:@testable\s+)?import\s+(\w+)", texts[key], re.M)
        if imports != ["Foundation"]:
            err(f"{PATHS[key]}: imports {imports}, want only Foundation")
    if re.findall(r"^\s*(?:@testable\s+)?import\s+(\w+)", tests, re.M) != ["Foundation", "XCTest", "GamePresentation"]:
        err("tests: imports must be Foundation, XCTest and GamePresentation")
    for key in ("spec", "engine", "tests"):
        for name in FLOAT_TYPES:
            if re.search(rf"\b{name}\b", texts[key]):
                err(f"{PATHS[key]}: uses {name}")
    for key in ("spec", "engine"):
        for name in re.findall(r"^(?:enum|struct|final class|class|protocol|actor) (\w+)", texts[key], re.M):
            if not name.startswith("RailAirportApron"):
                err(f"{PATHS[key]}: type {name} is not named RailAirportApron…")
    for name in ENGINE_FUNCTIONS:
        if not re.search(rf"static func {name}\(", engine_src):
            err(f"engine: static func {name} missing")

    try:
        reg = load_registry(spec)
    except (ValueError, IndexError, KeyError) as problem:
        err(f"spec: cannot read the registry: {problem}")
        return errors
    if reg["formulaVersion"] != FORMULA_VERSION:
        err(f"spec: formulaVersion {reg['formulaVersion']!r}")

    # Constants.
    names = [c["name"] for c in reg["constants"]]
    if names != list(CONSTANTS):
        err(f"spec: constants {names}")
    for c in reg["constants"]:
        unit, source = CONSTANTS.get(c["name"], (None, None))
        if (c["unit"], c["source"]["_case"]) != (unit, source):
            err(f"spec: constant {c['name']} is {c['unit']}/{c['source']['_case']}, want {unit}/{source}")
        if reg["statics"].get(c["name"]) != c["value"]:
            err(f"spec: constant {c['name']} table {c['value']} but static {reg['statics'].get(c['name'])}")
    k = reg["k"]
    if not (k.get("codeCMinWingspanMm", 0) < k.get("codeDMinWingspanMm", 0) < k.get("codeEMinWingspanMm", 0)
            < k.get("codeFMinWingspanMm", 0) < k.get("codeFLimitWingspanMm", 0)):
        err("spec: code letter bounds out of order")
    if k.get("secondsPerDay") != 86400 or k.get("secondsPerMinute") != 60 or k.get("landingRoundingSec") != 60:
        err("spec: a unit constant is wrong")
    doc_constants = {r[0].strip("`"): r for r in rows(section(md, "單位與來源"))}
    for c in reg["constants"]:
        r = doc_constants.get(c["name"])
        if not r or number(r[1]) != c["value"] or r[2] != c["unit"] or r[3] != c["source"]["_case"]:
            err(f"decision: constant row {c['name']} disagrees")
    if len(doc_constants) != len(reg["constants"]):
        err("decision: constant table has extra or missing rows")

    if len(reg["constants"]) != 14:
        err("spec: want 14 constants")
    if len(reg["airports"]) != 6:
        err("spec: want six airports")
    if len(reg["links"]) != 5:
        err("spec: want five airport railways")
    engine = Engine(reg)

    # Aircraft types.
    doc_types = {r[0].strip("`"): r for r in rows(section(md, "一、停機位翼展包絡與鄰位降階互鎖（Code C／E／F Multi-Stand Lock）"))
                 if r and r[0].startswith("`")}
    for t in reg["types"]:
        if t["source"]["_case"] != "publishedFigure":
            err(f"spec: type {t['code']} must be publishedFigure")
        letter = engine.code(t["wingspanMm"])
        if letter is None:
            err(f"spec: type {t['code']} outside code C to F")
        r = doc_types.get(t["code"])
        if not r or number(r[2]) != t["wingspanMm"] or r[3] != letter:
            err(f"decision: type row {t['code']} disagrees")
    if len(doc_types) != len(reg["types"]):
        err("decision: type table has extra or missing rows")

    # Airports.
    if [a["code"] for a in reg["airports"]] != AIRPORTS:
        err("spec: airports must be " + ", ".join(AIRPORTS))
    doc_airports = {r[0].strip("`"): r for r in rows(section(md, "二、同機跨腿輪轉最小地勤時間與單調推遲傳播（Cross-Leg Airframe Turnaround）"))
                    if r and r[0].startswith("`")}
    for a in reg["airports"]:
        if a["source"]["_case"] != "gameDefault":
            err(f"spec: airport {a['code']} must be gameDefault")
        if (a["curfew"] is not None) != (a["code"] in CURFEWED):
            err(f"spec: airport {a['code']} curfew presence wrong")
        for body in ("narrow", "wide"):
            if any(v <= 0 or v % 60 for v in (a[body]["deboardSec"], a[body]["cleanSec"], a[body]["boardSec"])):
                err(f"spec: airport {a['code']} {body} step not whole positive minutes")
        if engine.ground(a, "wide") < engine.ground(a, "narrow"):
            err(f"spec: airport {a['code']} wide turn shorter than narrow")
        r = doc_airports.get(a["code"])
        steps = lambda body: "/".join(f"{a[body][key]:,}" for key in ("deboardSec", "cleanSec", "boardSec"))
        curfew = "—" if a["curfew"] is None else "/".join(
            clock(a["curfew"][key]) for key in ("departureCutoffSec", "arrivalCutoffSec", "reopenSec"))
        want = [f"`{a['code']}`", a["title"], f"{a['taxiInSec']:,}", steps("narrow"), f"{engine.ground(a, 'narrow'):,}",
                steps("wide"), f"{engine.ground(a, 'wide'):,}", curfew, a["alternate"], f"{a['egressSec']:,}", "gameDefault"]
        if r != want:
            err(f"decision: airport row {a['code']} disagrees: {r} want {want}")
    if len(doc_airports) != 6:
        err("decision: airport table has extra or missing rows")

    # Airport railways.
    if [link["id"] for link in reg["links"]] != LINKS:
        err("spec: links must be " + ", ".join(LINKS))
    doc_links = {r[0].strip("`"): r for r in rows(section(md, "三、宵禁離場閘門與夜間末班空鐵保留視窗（Curfew & Last-Train Hold Window）"))
                 if r and r[0].startswith("`")}
    for link in reg["links"]:
        if link["source"]["_case"] != "gameDefault":
            err(f"spec: link {link['id']} must be gameDefault")
        if link["airport"] not in AIRPORTS or link["airport"] in CURFEWED:
            err(f"spec: link {link['id']} must serve a 24-hour airport")
        if link["firstTrainOutSec"] - link["possessionStartSec"] < k.get("minimumPossessionSec", 0):
            err(f"spec: link {link['id']} plans a possession shorter than the minimum")
        if link["lastDepartureSec"] + link["runSec"] > link["possessionStartSec"]:
            err(f"spec: link {link['id']} last train runs into its own possession")
        r = doc_links.get(link["id"])
        want = [f"`{link['id']}`", link["airport"], clock(link["lastDepartureSec"]), f"{link['maxHoldSec']:,}",
                f"{link['runSec']:,}", clock(link["possessionStartSec"]), clock(link["firstTrainOutSec"]), "gameDefault",
                link["title"]]
        if r != want:
            err(f"decision: link row {link['id']} disagrees: {r} want {want}")
    if len(doc_links) != 5:
        err("decision: link table has extra or missing rows")

    # Scenarios and cases.
    case_ids = [c["id"] for c in reg["cases"]]
    if case_ids != [f"C{n:02d}" for n in range(1, 17)]:
        err(f"spec: case ids {case_ids}")
    if [s["id"] for s in reg["scenarios"]] != [f"S{n:02d}" for n in range(1, 13)]:
        err("spec: want scenarios S01 to S12")
    listed = [cid for s in reg["scenarios"] for cid in s["caseIds"]]
    if sorted(listed) != sorted(case_ids) or len(listed) != len(set(listed)):
        err("spec: scenarios must list every case once")
    scenario_of = {cid: s for s in reg["scenarios"] for cid in s["caseIds"]}
    doc_scenarios = {r[0]: r for r in rows(section(md, "四、12 組多機場實景情境與 16 個標準驗算個案")) if re.fullmatch(r"S\d\d", r[0])}
    for s in reg["scenarios"]:
        r = doc_scenarios.get(s["id"])
        if not r or r[1] != s["title"] or r[2] != "、".join(s["airports"]) or r[3] != "、".join(s["caseIds"]):
            err(f"decision: scenario row {s['id']} disagrees")
        if any(a not in AIRPORTS for a in s["airports"] if a not in ("MFM", "KHH", "KKJ")):
            err(f"spec: scenario {s['id']} names an unknown airport")
    doc_cases = {r[0]: r for r in rows(section(md, "四、12 組多機場實景情境與 16 個標準驗算個案")) if re.fullmatch(r"C\d\d", r[0])}
    block = re.search(r"expectedOutputs: \[String: String\] = \[(.*?)\n    \]", tests, re.S)
    test_outputs = dict(re.findall(r'"(C\d\d)": "((?:[^"\\]|\\.)*)"', block.group(1))) if block else {}
    if len(test_outputs) != 16:
        err("tests: expectedOutputs must hold the 16 cases")
    kinds = set()
    for c in reg["cases"]:
        got = engine.evaluate(c["input"])
        kinds.add(c["input"]["_case"])
        if got != c["expected"]:
            err(f"{c['id']}: engine gives {got!r}, registry says {c['expected']!r}")
        if scenario_of.get(c["id"], {}).get("id") != c["scenario"]:
            err(f"{c['id']}: scenario {c['scenario']} does not list it")
        r = doc_cases.get(c["id"])
        if not r or r[1] != c["scenario"] or r[2] != f"`{c['expected']}`":
            err(f"decision: case row {c['id']} disagrees")
        if test_outputs.get(c["id"]) != c["expected"]:
            err(f"tests: expectedOutputs[{c['id']}] disagrees")
        request = c["input"]["args"]["_0"]
        pairs = []
        if c["input"]["_case"] == "stand":
            pairs = [(request["typeCode"], request["wingspanMm"]), (request["fallbackTypeCode"], request["fallbackWingspanMm"])]
            pairs += [(n["occupant"]["typeCode"], n["occupant"]["wingspanMm"]) for n in request["neighbors"] if n["occupant"]]
        for code, span in pairs:
            if code is not None and span is not None and span > 0 and engine.types.get(code, {}).get("wingspanMm") != span:
                err(f"{c['id']}: {code} given {span} mm, registry says otherwise")
    if kinds != {"stand", "turnaround", "hold"}:
        err("spec: cases must cover stands, turnarounds and holds")
    if len(doc_cases) != 16:
        err("decision: case table must hold 16 rows")
    for word in ("negativeTime", "nonPositiveLength", "airframeDoubleBooked", "divert->", "curfewCancel", "swap->",
                 "deferred", "downgrade->", "possessionClash", "exceedsMaxHold"):
        if not any(word in c["expected"] for c in reg["cases"]):
            err(f"spec: no standard case shows {word}")

    # Pending.
    pending = pending_of(reg)
    if reg["pending"] != pending:
        err(f"spec: pendingAssumptions {reg['pending']} want {pending}")
    doc_pending = re.findall(r"^- pending: `([^`]+)`", md, re.M)
    if doc_pending != pending:
        err(f"decision: pending list {doc_pending} want {pending}")

    # The decision's text.
    if md.split("\n", 1)[0] != HEADING:
        err("decision: first line is not the heading")
    boundary = section(md, "既有功能與型別邊界查核")
    for word in BOUNDARY_WORDS:
        if word not in boundary:
            err(f"decision: boundary check does not mention {word}")
    for word in ("exactMath", "publishedFigure", "gameDefault", "turnReadySec"):
        if word not in md:
            err(f"decision: does not mention {word}")
    if "--check" not in tests or "rail_airport_apron_turnaround_audit.py" not in tests:
        err("tests: must run the audit's --check")
    return errors


def read_texts():
    return {key: (ROOT / path).read_text(encoding="utf-8") for key, path in PATHS.items()}


# ---------------------------------------------------------------- self-test

def tamperings():
    return [
        ("constant value", "spec", 'name: "standDeferMaxSec", value: 1_800', 'name: "standDeferMaxSec", value: 1_900'),
        ("static constant", "spec", "static let codeCClearanceMm = 4_500", "static let codeCClearanceMm = 4_000"),
        ("constant source", "spec", 'name: "codeDEFClearanceMm", value: 7_500, unit: "mm", source: .publishedFigure',
         'name: "codeDEFClearanceMm", value: 7_500, unit: "mm", source: .gameDefault'),
        ("code bound", "spec", 'name: "codeDMinWingspanMm", value: 36_000', 'name: "codeDMinWingspanMm", value: 36_500'),
        ("wingspan", "spec", 'title: "Airbus A380-800", wingspanMm: 79_750', 'title: "Airbus A380-800", wingspanMm: 79_700'),
        ("taxi-in", "spec", 'code: "HKG", title: "香港國際機場（赤鱲角）", taxiInSec: 480', 'code: "HKG", title: "香港國際機場（赤鱲角）", taxiInSec: 420'),
        ("curfew", "spec", "departureCutoffSec: 79_200, arrivalCutoffSec: 79_200", "departureCutoffSec: 79_800, arrivalCutoffSec: 79_200"),
        ("alternate", "spec", 'alternate: "TPE", egressSec: 900', 'alternate: "KHH", egressSec: 900'),
        ("link hold cap", "spec", "lastDepartureSec: 84_900, maxHoldSec: 900", "lastDepartureSec: 84_900, maxHoldSec: 960"),
        ("possession", "spec", "possessionStartSec: 91_200, firstTrainOutSec: 105_600", "possessionStartSec: 91_200, firstTrainOutSec: 105_000"),
        ("link source", "spec", "possessionStartSec: 90_000, firstTrainOutSec: 106_200, source: .gameDefault",
         "possessionStartSec: 90_000, firstTrainOutSec: 106_200, source: .exactMath"),
        ("case input distance", "spec", 'stand: "W2", centreDistanceMm: 62_000', 'stand: "W2", centreDistanceMm: 64_000'),
        ("case input delay", "spec", "initialDelaySec: 2_400", "initialDelaySec: 2_460"),
        ("case input in-block", "spec", "inBlockSec: 88_080", "inBlockSec: 87_480"),
        ("case expected", "spec", 'expected: "KIX AL720 released KIX-HARUKA reason=exceedsMaxHold need=+2760s cap=900s"',
         'expected: "KIX AL720 released KIX-HARUKA reason=exceedsMaxHold need=+2700s cap=900s"'),
        ("scenario list", "spec", 'caseIds: ["C10", "C11"]', 'caseIds: ["C10"]'),
        ("pending list", "spec", '        "link.TPE-AMRT",\n', ""),
        ("formula version", "spec", '"rail-airport-apron-turnaround-v1"', '"rail-airport-apron-turnaround-v2"'),
        ("float type", "engine", "static func ceilDiv(_ numerator: Int", "static func ceilDiv(_ numerator: Double"),
        ("extra import", "engine", "import Foundation", "import Foundation\nimport GameCore"),
        ("engine function", "engine", "static func roundedLanding(", "static func roundLanding("),
        ("type prefix", "engine", "enum RailAirportApronLock:", "enum ApronLock:"),
        ("dollar sign", "engine", "// MARK: Arithmetic", "// MARK: Arithmetic " + DOLLAR + "0"),
        ("forbidden word", "decision", "## 既有功能與型別邊界查核", "## 既有功能與型別邊界查核\n\n" + FORBIDDEN[0]),
        ("decision heading", "decision", HEADING, HEADING.replace("契約", "規格")),
        ("decision case row", "decision", "| C09 | S09 |", "| C09 | S10 |"),
        ("decision constant row", "decision", "| `minHoldPassengers` | 20 |", "| `minHoldPassengers` | 25 |"),
        ("decision airport row", "decision", "| `FUK` | 福岡機場 | 300 |", "| `FUK` | 福岡機場 | 360 |"),
        ("decision link row", "decision", "| `HKG-AEL` | HKG | 24:48 |", "| `HKG-AEL` | HKG | 24:45 |"),
        ("decision boundary word", "decision", "`RailRopewayMountainAirport*`", "`RailRopeway*`"),
        ("decision pending", "decision", "- pending: `airport.TSA`\n", ""),
        ("tests mirror", "tests", '"C16": "B-99606 B789 rejected reason=airframeDoubleBooked(AL602)"',
         '"C16": "B-99606 B789 rejected reason=airframeDoubleBooked(AL601)"'),
        ("tests import", "tests", "import XCTest", "import XCTest\nimport SwiftUI"),
    ]


def selftest():
    texts = read_texts()
    base = check(texts)
    if base:
        print("selftest: the files themselves fail --check:")
        for line in base:
            print("  " + line)
        return 1
    missed = 0
    cases = tamperings()
    for name, key, old, new in cases:
        if old not in texts[key]:
            print(f"selftest: {name}: the text to tamper with is gone")
            missed += 1
            continue
        changed = dict(texts)
        changed[key] = texts[key].replace(old, new, 1)
        if not check(changed):
            print(f"selftest: {name}: not caught")
            missed += 1
    # The engine copy itself: the identity and a boundary of each rule.
    reg = load_registry(texts["spec"])
    engine = Engine(reg)
    for a in range(24000, 80000, 1250):
        for b in range(24000, 80000, 2750):
            for d in range(30000, 95000, 1700):
                need = ceil_div(a + b, 2) + max(engine.clearance(a), engine.clearance(b))
                if engine.conflicts(d, a, b) != (d < need) or engine.conflicts(d, a, b) != engine.conflicts(d, b, a):
                    print(f"selftest: identity fails at {a} {b} {d}")
                    missed += 1
    if clock(86400 + 1800) != "24:30" or clock(61) != "00:01:01":
        print("selftest: clock")
        missed += 1
    total = len(cases) + 2
    if missed:
        print(f"selftest: {missed} not caught")
        return 1
    print(f"selftest: all {len(cases)} tamperings caught; identity and clock hold ({total} groups)")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    parser.add_argument("--print-outputs", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    reg = load_registry((ROOT / PATHS["spec"]).read_text(encoding="utf-8"))
    if args.print_outputs:
        engine = Engine(reg)
        for c in reg["cases"]:
            print(c["id"], engine.evaluate(c["input"]))
        return 0
    if args.pending:
        for item in pending_of(reg):
            print(f"pending: {item}")
        print(f"pending: {len(pending_of(reg))} gameDefault values")
        return 0
    errors = check(read_texts())
    for line in errors:
        print("FAIL " + line)
    if errors:
        print(f"{len(errors)} problems")
        return 1
    print(f"decision 1568: 16 cases, 12 scenarios, {len(reg['constants'])} constants, "
          f"{len(reg['airports'])} airports, {len(reg['links'])} airport railways agree")
    return 0


if __name__ == "__main__":
    sys.exit(main())
