#!/usr/bin/env python3
"""Decision 1511: audit of the Japan cross-region transfer contract
(JAPAN-CROSS-REGION-TRANSFER-TIMETABLE-SPEC).

Standard library only. Reads, never writes:

- Sources/GamePresentation/JapanCrossRegionTransferSpec.swift: the
  registry's literals (constants, type bounds, the nine hubs, their links,
  hold rules, transfer discounts, through-running rules, scenarios, the
  sixteen standard cases and the provenance list), parsed with a small
  Swift-literal reader;
- Sources/GamePresentation/JapanCrossRegionTransferEngine.swift: that the
  formulas this script mirrors are still written the same way;
- docs/decisions/1511.md: its heading, the case table, the digest and the
  provenance table.

Every standard case is re-derived here with the same integer formulas and
compared character for character with the Swift `expected` string and the
decision's table; the FNV-1a digest of the sixteen signatures is pinned in
all three places.

Usage:
  python3 -I tools/japan-corridor/cross_region_transfer_audit.py --check
  python3 -I tools/japan-corridor/cross_region_transfer_audit.py --selftest
  python3 -I tools/japan-corridor/cross_region_transfer_audit.py --pending
"""

import argparse
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SPEC = "Sources/GamePresentation/JapanCrossRegionTransferSpec.swift"
ENGINE = "Sources/GamePresentation/JapanCrossRegionTransferEngine.swift"
TESTS = "Tests/GamePresentationTests/JapanCrossRegionTransferTests.swift"
DOC = "docs/decisions/1511.md"
AUDIT = "tools/japan-corridor/cross_region_transfer_audit.py"

HEADING = (
    "### 1511. 日本關西・東京・名古屋跨區轉乘接駁時刻窗、新幹線與在來線轉乘票價折扣"
    "及聯運結算契約（JAPAN-CROSS-REGION-TRANSFER-TIMETABLE-SPEC）"
)
# FNV-1a 64 of the sixteen expected signatures joined by "\n".
PINNED_DIGEST = "a249e5d88f20947c"

CONSTANTS = {
    "comfortableMarginSec": 180,
    "maxHoldCapSec": 300,
    "maxTimeSec": 172800,
    "yenRoundingUnit": 10,
    "connectionDiscountPermille": 500,
    "permilleDenominator": 1000,
    "maxTransferDiscountJPY": 100,
    "maxAmountJPY": 1000000,
    "maxLegDistanceM": 2000000,
    "maxLegs": 8,
}
TYPES = [
    "sameOperatorCrossPlatform",
    "shinkansenToConventionalGate",
    "differentOperatorWalk",
    "undergroundComplexWalk",
]
HUBS = [
    ("tokyo", "tokyo", True),
    ("shinagawa", "tokyo", True),
    ("shin-yokohama", "tokyo", True),
    ("nagoya", "nagoya", True),
    ("kyoto", "kansai", True),
    ("shin-osaka", "kansai", True),
    ("osaka-umeda", "kansai", False),
    ("osaka-namba", "kansai", False),
    ("tennoji", "kansai", False),
]
# The lines the task names at each hub; every one must have a link.
REQUIRED_LINES = {
    "tokyo": {"yamanote", "chuo-rapid", "keiyo"},
    "shinagawa": {"yamanote", "keikyu-main"},
    "shin-yokohama": {"yokohama", "sotetsu-tokyu-shin-yokohama"},
    "nagoya": {"jr-central-conventional", "meitetsu-nagoya-main", "kintetsu-nagoya", "higashiyama-sakura-dori", "aonami"},
    "kyoto": {"jr-west-biwako-nara", "kintetsu-kyoto", "karasuma"},
    "shin-osaka": {"jr-kyoto-line", "midosuji"},
    "osaka-umeda": {"hankyu-umeda", "hanshin-main", "midosuji"},
    "osaka-namba": {"hanshin-namba", "midosuji"},
    "tennoji": {"midosuji", "tanimachi", "kintetsu-minami-osaka", "hanwa"},
}
HOLD_CLASSES = [
    "highDensityShinkansen",
    "metropolitanLoop",
    "urbanCommuter",
    "crossRegionLimitedExpress",
    "regionalTrunk",
    "lastTrain",
]
NEVER_HOLD = {"highDensityShinkansen", "metropolitanLoop", "urbanCommuter"}
REQUIRED_THROUGH = {
    frozenset(["kintetsu-nara-namba", "hanshin-namba"]),
    frozenset(["midosuji", "kitakyu-namboku"]),
    frozenset(["yamanote", "keihin-tohoku"]),
}
OUTCOMES = ["comfortableConnection", "tightConnection", "holdTriggered", "missedRebookNext"]
FARE_KINDS = ["jrThroughTicket", "icMultiOperator", "physicalThroughRunning"]
PROVENANCES = {"fact.": "publicRailwayFact", "math.": "exactMath", "default.": "gameDefault"}
CASE_IDS = ["K%02d" % n for n in range(1, 17)]
SCENARIO_COUNT = 12
SPEC_NAMES = ["ShinkansenCorridorSpec", "NagoyaWave1TimetableSpec", "TokyoWave12TimetableSpec", "KansaiWave3RollingStockSpec"]
DECISIONS_NAMED = ["1479", "1480", "1481", "1483", "1484", "1486"]
# Built from pieces so this file itself never holds them.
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
FLOAT_TOKENS = re.compile(r"\b(Double|Float|Float32|Float64|CGFloat|Decimal|random|Date\(\))\b")
ENGINE_ANCHORS = [
    "link.minTransferSec + (peak ? link.peakPenaltySec : 0) + (accessible ? link.accessibleExtraSec : 0)",
    "let available = request.scheduledDepartureSec - request.actualArrivalSec",
    "let margin = available - required",
    "if margin >= Constants.comfortableMarginSec {",
    "if margin >= 0 {",
    "if maxHold > 0, shortfall <= maxHold {",
    "guard next - request.actualArrivalSec >= required else { return .failure(.noReachableDeparture) }",
    "amount - amount % Constants.yenRoundingUnit",
    "var shares = weights.map { total * $0 / sum }",
    "shares[primary] += total - shares.reduce(0, +)",
    "(Constants.permilleDenominator - Constants.connectionDiscountPermille) / Constants.permilleDenominator",
    "net = roundDown10JPY(max(0, fullAmount - deduction))",
    "net = max(0, fullAmount - boundaryDiscount(legs: legs, rules: discountRules))",
    '"\\(r.outcome.rawValue)|available=\\(r.availableSec)|required=\\(r.requiredSec)|margin=\\(r.marginSec)'
    '|hold=\\(r.holdSec)|departure=\\(r.departureSec)|wait=\\(r.passengerWaitSec)|delay=\\(r.netDelaySec)"',
    '(["fare", "net=\\(s.netPassengerFareJPY)", "discount=\\(s.discountJPY)"]',
    '"reject|\\(error.code)"',
    "0xCBF2_9CE4_8422_2325",
    "0x0000_0100_0000_01B3",
]


# MARK: - Swift literal reader


class Call(dict):
    """A constructor call or enum case with arguments; `name` is its
    type (or `.case`), unlabeled arguments are `_0`, `_1`..."""

    def __init__(self, name):
        super().__init__()
        self.name = name


class Reader:
    TOKEN = re.compile(
        r'\s*(?:(?P<str>"(?:[^"\\]|\\.)*")|(?P<num>-?\d[\d_]*)|(?P<id>[A-Za-z_][A-Za-z_0-9]*)|(?P<p>[()\[\],:.]))'
    )

    def __init__(self, text, pos=0):
        self.text = text
        self.pos = pos

    def peek(self):
        m = self.TOKEN.match(self.text, self.pos)
        if not m:
            raise ValueError("unreadable Swift at %d: %r" % (self.pos, self.text[self.pos:self.pos + 40]))
        return m

    def take(self, expected=None):
        m = self.peek()
        value = m.group(m.lastgroup)
        if expected is not None and value != expected:
            raise ValueError("expected %r, found %r at %d" % (expected, value, m.start()))
        self.pos = m.end()
        return m.lastgroup, value

    def expr(self):
        kind, value = self.take()
        if kind == "str":
            return value[1:-1].replace('\\"', '"')
        if kind == "num":
            return int(value.replace("_", ""))
        if kind == "id":
            if value in ("true", "false"):
                return value == "true"
            if value == "nil":
                return None
            if self.peek().group("p") == "(":
                return self.call(value)
            raise ValueError("bare identifier %r" % value)
        if value == ".":
            _, name = self.take()
            if self.peek().group("p") == "(":
                return self.call("." + name)
            return name
        if value == "[":
            items = []
            while self.peek().group("p") != "]":
                items.append(self.expr())
                if self.peek().group("p") == ",":
                    self.take(",")
            self.take("]")
            return items
        raise ValueError("unexpected %r" % value)

    def call(self, name):
        self.take("(")
        result = Call(name)
        index = 0
        while self.peek().group("p") != ")":
            save = self.pos
            kind, value = self.take()
            if kind == "id" and self.peek().group("p") == ":":
                self.take(":")
                key = value
            else:
                self.pos = save
                key = "_%d" % index
                index += 1
            if key in result:
                raise ValueError("argument %s given twice in %s" % (key, name))
            result[key] = self.expr()
            if self.peek().group("p") == ",":
                self.take(",")
        self.take(")")
        return result


def registry_value(spec, name):
    m = re.search(r"static let %s: \[\w+\] = " % re.escape(name), spec)
    if not m:
        raise ValueError("registry has no %s" % name)
    return Reader(spec, m.end()).expr()


def parse_constants(spec):
    m = re.search(r"enum JapanCrossRegionTransferConstants \{(.*?)\n\}", spec, re.S)
    if not m:
        raise ValueError("no JapanCrossRegionTransferConstants")
    return {k: int(v.replace("_", "")) for k, v in re.findall(r"static let (\w+) = (-?[\d_]+)\b", m.group(1))}


def parse_spec(spec):
    return {
        "constants": parse_constants(spec),
        "typeBounds": registry_value(spec, "typeBounds"),
        "hubs": registry_value(spec, "hubs"),
        "links": registry_value(spec, "links"),
        "holdRules": registry_value(spec, "holdRules"),
        "discounts": registry_value(spec, "transferDiscountRules"),
        "through": registry_value(spec, "throughRunningRules"),
        "scenarios": registry_value(spec, "scenarios"),
        "cases": registry_value(spec, "cases"),
        "provenance": registry_value(spec, "provenance"),
    }


# MARK: - The same integer formulas as the engine


class Reject(Exception):
    pass


def required_sec(link, peak, accessible):
    return link["minTransferSec"] + (link["peakPenaltySec"] if peak else 0) + (link["accessibleExtraSec"] if accessible else 0)


def evaluate_connection(r, reg, c):
    if not any(h["id"] == r["hubID"] for h in reg["hubs"]):
        raise Reject("unknownHub")
    link = next((l for l in reg["links"] if l["id"] == r["linkID"]), None)
    if link is None:
        raise Reject("unknownLink")
    if link["hubID"] != r["hubID"]:
        raise Reject("linkNotAtHub")
    times = [r["scheduledArrivalSec"], r["actualArrivalSec"], r["scheduledDepartureSec"]]
    if r["nextDepartureSec"] is not None:
        times.append(r["nextDepartureSec"])
    if any(t < 0 or t > c["maxTimeSec"] for t in times):
        raise Reject("timeOutOfRange")
    if r["scheduledDepartureSec"] < r["scheduledArrivalSec"]:
        raise Reject("departureBeforeArrival")
    if r["nextDepartureSec"] is not None and r["nextDepartureSec"] <= r["scheduledDepartureSec"]:
        raise Reject("invalidNextDeparture")
    available = r["scheduledDepartureSec"] - r["actualArrivalSec"]
    required = required_sec(link, r["peak"], r["accessible"])
    margin = available - required

    def result(outcome, hold, departure):
        return "%s|available=%d|required=%d|margin=%d|hold=%d|departure=%d|wait=%d|delay=%d" % (
            outcome, available, required, margin, hold, departure,
            departure - r["actualArrivalSec"], departure - r["scheduledDepartureSec"])

    if margin >= c["comfortableMarginSec"]:
        return result("comfortableConnection", 0, r["scheduledDepartureSec"])
    if margin >= 0:
        return result("tightConnection", 0, r["scheduledDepartureSec"])
    shortfall = -margin
    rule = next((h for h in reg["holdRules"] if h["holdClass"] == r["outboundClass"]), None)
    max_hold = min(rule["maxHoldSec"] if rule else 0, c["maxHoldCapSec"])
    if max_hold > 0 and shortfall <= max_hold:
        return result("holdTriggered", shortfall, r["scheduledDepartureSec"] + shortfall)
    if r["nextDepartureSec"] is None:
        raise Reject("noNextDeparture")
    if r["nextDepartureSec"] - r["actualArrivalSec"] < required:
        raise Reject("noReachableDeparture")
    return result("missedRebookNext", 0, r["nextDepartureSec"])


def round_down10(amount, c):
    return amount - amount % c["yenRoundingUnit"]


def primary_index(indices, legs):
    best = None
    for i in indices:
        if best is None or legs[i]["distanceM"] > legs[best]["distanceM"]:
            best = i
    return best


def zero_leak_split(total, weights, primary):
    s = sum(weights)
    if total <= 0 or s <= 0:
        return [0] * len(weights)
    shares = [total * w // s for w in weights]
    shares[primary] += total - sum(shares)
    return shares


def boundary_discount(legs, rules):
    total = 0
    for a, b in zip(legs, legs[1:]):
        oa, ob = a["operatorID"], b["operatorID"]
        if oa == ob:
            continue
        rule = next((x for x in rules if {x["operatorA"], x["operatorB"]} == {oa, ob}), None)
        total += rule["discountJPY"] if rule else 0
    return total


def settle_fare(r, reg, c):
    hub = next((h for h in reg["hubs"] if h["id"] == r["hubID"]), None)
    if hub is None:
        raise Reject("unknownHub")
    legs = r["legs"]
    kind = r["kind"]
    min_legs = 1 if kind == "jrThroughTicket" else 2
    if not (min_legs <= len(legs) <= c["maxLegs"]):
        raise Reject("invalidLegCount")
    amounts = [r["baseFareJPY"], r["shinkansenExpressJPY"], r["conventionalExpressJPY"]] + [l["fareJPY"] for l in legs]
    if any(a < 0 for a in amounts):
        raise Reject("negativeAmount")
    if any(a > c["maxAmountJPY"] for a in amounts):
        raise Reject("amountOutOfRange")
    if any(not (1 <= l["distanceM"] <= c["maxLegDistanceM"]) for l in legs):
        raise Reject("invalidDistance")
    leg_shares = [0] * len(legs)

    def add(total, indices, key):
        p = primary_index(indices, legs)
        if p is None:
            return
        split = zero_leak_split(total, [legs[i][key] for i in indices], indices.index(p))
        for pos, i in enumerate(indices):
            leg_shares[i] += split[pos]

    idx = list(range(len(legs)))
    if kind == "jrThroughTicket":
        jr = [i for i in idx if legs[i]["role"] != "otherOperator"]
        sk = [i for i in idx if legs[i]["role"] == "jrShinkansen"]
        le = [i for i in idx if legs[i]["role"] == "jrLimitedExpress"]
        other = [i for i in idx if legs[i]["role"] == "otherOperator"]
        if not jr:
            raise Reject("missingJRLeg")
        if r["baseFareJPY"] <= 0:
            raise Reject("missingBaseFare")
        unit = c["yenRoundingUnit"]
        if any(a % unit for a in (r["baseFareJPY"], r["shinkansenExpressJPY"], r["conventionalExpressJPY"])):
            raise Reject("notTenYenUnit")
        if any(legs[i]["fareJPY"] != 0 for i in jr):
            raise Reject("unexpectedLegFare")
        if (not sk) != (r["shinkansenExpressJPY"] == 0) or (not le) != (r["conventionalExpressJPY"] == 0):
            raise Reject("expressChargeMismatch")
        eligible = (r["sameDayTransfer"] and sk and le and hub["shinkansenHub"]
                    and any(l["hubID"] == hub["id"] and l["type"] == "shinkansenToConventionalGate" for l in reg["links"]))
        den = c["permilleDenominator"]
        conventional = (round_down10(r["conventionalExpressJPY"] * (den - c["connectionDiscountPermille"]) // den, c)
                        if eligible else r["conventionalExpressJPY"])
        other_fares = sum(legs[i]["fareJPY"] for i in other)
        other_part = max(0, other_fares - boundary_discount(legs, reg["discounts"]))
        add(r["baseFareJPY"], jr, "distanceM")
        add(r["shinkansenExpressJPY"], sk, "distanceM")
        add(conventional, le, "distanceM")
        add(other_part, other, "fareJPY")
        full = r["baseFareJPY"] + r["shinkansenExpressJPY"] + r["conventionalExpressJPY"] + other_fares
        net = r["baseFareJPY"] + r["shinkansenExpressJPY"] + conventional + other_part
    else:
        if r["baseFareJPY"] or r["shinkansenExpressJPY"] or r["conventionalExpressJPY"]:
            raise Reject("unexpectedJRCharge")
        full = sum(l["fareJPY"] for l in legs)
        if kind == "icMultiOperator":
            net = max(0, full - boundary_discount(legs, reg["discounts"]))
        else:
            deduction = 0
            for a, b in zip(legs, legs[1:]):
                rule = next((x for x in reg["through"] if {x["lineA"], x["lineB"]} == {a["lineID"], b["lineID"]}), None)
                if rule is None:
                    raise Reject("noThroughRunningRule")
                deduction += rule["duplicateBaseDeductionJPY"]
            net = round_down10(max(0, full - deduction), c)
        add(net, idx, "fareJPY")
    shares = []
    for i, leg in enumerate(legs):
        for entry in shares:
            if entry[0] == leg["operatorID"]:
                entry[1] += leg_shares[i]
                break
        else:
            shares.append([leg["operatorID"], leg_shares[i]])
    if sum(s for _, s in shares) != net:
        raise AssertionError("leak")
    return "|".join(["fare", "net=%d" % net, "discount=%d" % (full - net)] + ["%s=%d" % (o, s) for o, s in shares])


def run_case(item, reg, c):
    inp = item["input"]
    try:
        if inp.name == ".connection":
            return evaluate_connection(inp["_0"], reg, c)
        if inp.name == ".fare":
            return settle_fare(inp["_0"], reg, c)
        raise ValueError("unknown case input %s" % inp.name)
    except Reject as error:
        return "reject|%s" % error.args[0]


def fnv1a64(text):
    h = 0xCBF29CE484222325
    for byte in text.encode("utf-8"):
        h ^= byte
        h = (h * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return "%016x" % h


# MARK: - The checks


def read_sources(root=ROOT):
    return {key: (root / path).read_text(encoding="utf-8") for key, path in
            (("spec", SPEC), ("engine", ENGINE), ("doc", DOC), ("tests", TESTS), ("audit", AUDIT))
            if (root / path).exists() or key in ("spec", "engine", "doc")}


def doc_cases(doc):
    # Inside a table a signature's bars are written \| (GitHub's tables split on bare ones).
    return {m.group(1): m.group(2).replace("\\|", "|")
            for m in re.finditer(r"^\| (K\d\d) \|[^|\n]*\|[^|\n]*\| `([^`]+)` \|$", doc, re.M)}


def doc_provenance(doc):
    return {m.group(1): m.group(2) for m in re.finditer(r"^\| `((?:fact|math|default)\.[^`]+)` \| `(\w+)` \|", doc, re.M)}


def check(src, pinned=PINNED_DIGEST):
    problems = []
    spec, engine, doc = src["spec"], src["engine"], src["doc"]

    # Hygiene.
    for key, text in src.items():
        for word in FORBIDDEN:
            if word in text:
                problems.append("%s holds a forbidden word (%d chars)" % (key, len(word)))
    for key in ("spec", "engine"):
        imports = re.findall(r"^\s*(?:@testable\s+)?import\s+(\w+)", src[key], re.M)
        if imports != ["Foundation"]:
            problems.append("%s imports %s, not only Foundation" % (key, imports))
        if FLOAT_TOKENS.search(src[key]):
            problems.append("%s uses a floating point, random or clock token" % key)
    for anchor in ENGINE_ANCHORS:
        if anchor not in engine:
            problems.append("engine no longer has: %s" % anchor[:70])

    try:
        reg = parse_spec(spec)
    except (ValueError, KeyError) as error:
        return problems + ["spec unreadable: %s" % error]
    c = reg["constants"]
    for key, value in CONSTANTS.items():
        if c.get(key) != value:
            problems.append("constant %s is %s, expected %d" % (key, c.get(key), value))
    if set(c) != set(CONSTANTS):
        problems.append("constants differ: %s" % sorted(set(c) ^ set(CONSTANTS)))
    if problems and any(k not in c for k in CONSTANTS):
        return problems

    # Transfer types.
    bounds = {}
    for b in reg["typeBounds"]:
        if b["type"] in bounds:
            problems.append("type %s bounded twice" % b["type"])
        bounds[b["type"]] = b
        if not (0 < b["minTransferFloorSec"] <= b["minTransferCeilingSec"]):
            problems.append("type %s: floor above ceiling" % b["type"])
        if not (0 < b["minAccessibleExtraSec"] <= b["maxAccessibleExtraSec"]) or b["maxPeakPenaltySec"] < 0:
            problems.append("type %s: penalty bounds" % b["type"])
    if sorted(bounds) != sorted(TYPES):
        problems.append("transfer types %s" % sorted(bounds))

    # Hubs.
    got = [(h["id"], h["metroArea"], h["shinkansenHub"]) for h in reg["hubs"]]
    if got != HUBS:
        problems.append("hubs %s" % got)
    hub_ids = {h["id"] for h in reg["hubs"]}

    # Links.
    seen = set()
    per_hub = {}
    used_types = set()
    for link in reg["links"]:
        lid = link["id"]
        if lid in seen:
            problems.append("link %s twice" % lid)
        seen.add(lid)
        if link["hubID"] not in hub_ids or not lid.startswith(link["hubID"] + ":"):
            problems.append("link %s: hub %s" % (lid, link["hubID"]))
        per_hub.setdefault(link["hubID"], []).append(link)
        used_types.add(link["type"])
        b = bounds.get(link["type"])
        if b is None:
            problems.append("link %s: unknown type" % lid)
            continue
        if not (b["minTransferFloorSec"] <= link["minTransferSec"] <= b["minTransferCeilingSec"]):
            problems.append("link %s: minTransferSec %d outside %s" % (lid, link["minTransferSec"], link["type"]))
        if not (0 <= link["peakPenaltySec"] <= b["maxPeakPenaltySec"]):
            problems.append("link %s: peakPenaltySec %d" % (lid, link["peakPenaltySec"]))
        if not (b["minAccessibleExtraSec"] <= link["accessibleExtraSec"] <= b["maxAccessibleExtraSec"]):
            problems.append("link %s: accessibleExtraSec %d" % (lid, link["accessibleExtraSec"]))
        if link["fromLine"] == link["toLine"]:
            problems.append("link %s joins a line to itself" % lid)
        if link["type"] == "shinkansenToConventionalGate" and "shinkansen" not in link["fromLine"]:
            problems.append("link %s: a gate link must start on the Shinkansen" % lid)
    if used_types != set(TYPES):
        problems.append("transfer types used: %s" % sorted(used_types))
    for hub_id, needed in REQUIRED_LINES.items():
        links = per_hub.get(hub_id, [])
        if len(links) < 2:
            problems.append("hub %s has %d links" % (hub_id, len(links)))
        lines = {l["toLine"] for l in links} | {l["fromLine"] for l in links}
        if not needed <= lines:
            problems.append("hub %s misses %s" % (hub_id, sorted(needed - lines)))
    for hid, _, shinkansen in HUBS:
        has_gate = any(l["type"] == "shinkansenToConventionalGate" for l in per_hub.get(hid, []))
        if shinkansen and not has_gate:
            problems.append("Shinkansen hub %s has no gate link" % hid)
    if per_hub.get("tokyo") and not any(l["toLine"] == "keiyo" and l["minTransferSec"] == 540 for l in per_hub["tokyo"]):
        problems.append("Tokyo's Keiyo walk is not 540 s")

    # Hold rules.
    holds = {}
    for h in reg["holdRules"]:
        if h["holdClass"] in holds:
            problems.append("hold class %s twice" % h["holdClass"])
        holds[h["holdClass"]] = h["maxHoldSec"]
    if sorted(holds) != sorted(HOLD_CLASSES):
        problems.append("hold classes %s" % sorted(holds))
    for cls, sec in holds.items():
        if cls in NEVER_HOLD and sec != 0:
            problems.append("hold class %s may never wait, has %d" % (cls, sec))
        if cls not in NEVER_HOLD and not (0 < sec <= c["maxHoldCapSec"]):
            problems.append("hold class %s: %d outside 1...cap" % (cls, sec))

    # Discounts and through-running rules.
    pairs = set()
    for d in reg["discounts"]:
        pair = frozenset([d["operatorA"], d["operatorB"]])
        if len(pair) != 2 or pair in pairs:
            problems.append("discount pair %s" % sorted(pair))
        pairs.add(pair)
        if not (20 <= d["discountJPY"] <= c["maxTransferDiscountJPY"]):
            problems.append("discount %s: %d outside 20...%d" % (sorted(pair), d["discountJPY"], c["maxTransferDiscountJPY"]))
    tpairs = set()
    for t in reg["through"]:
        pair = frozenset([t["lineA"], t["lineB"]])
        if len(pair) != 2 or pair in tpairs:
            problems.append("through rule %s" % t["id"])
        tpairs.add(pair)
        if t["duplicateBaseDeductionJPY"] < 0 or t["duplicateBaseDeductionJPY"] % c["yenRoundingUnit"]:
            problems.append("through rule %s: deduction %d" % (t["id"], t["duplicateBaseDeductionJPY"]))
    if not REQUIRED_THROUGH <= tpairs:
        problems.append("through rules miss %s" % [sorted(p) for p in REQUIRED_THROUGH - tpairs])

    # Scenarios and cases.
    cases = reg["cases"]
    ids = [x["id"] for x in cases]
    if ids != CASE_IDS:
        problems.append("case ids %s" % ids)
    scen = reg["scenarios"]
    if len(scen) != SCENARIO_COUNT or len({s["id"] for s in scen}) != len(scen):
        problems.append("%d scenarios, expected %d unique" % (len(scen), SCENARIO_COUNT))
    listed = [cid for s in scen for cid in s["caseIDs"]]
    if sorted(listed) != sorted(CASE_IDS) or len(listed) != len(set(listed)):
        problems.append("scenarios list cases %s" % listed)
    owner = {cid: s["id"] for s in scen for cid in s["caseIDs"]}
    for s in scen:
        for hid in s["hubIDs"]:
            if hid not in hub_ids:
                problems.append("scenario %s names hub %s" % (s["id"], hid))
    signatures = {}
    for item in cases:
        if owner.get(item["id"]) != item["scenarioID"]:
            problems.append("case %s: scenario %s" % (item["id"], item["scenarioID"]))
        try:
            actual = run_case(item, reg, c)
        except (KeyError, ValueError, AssertionError, TypeError) as error:
            problems.append("case %s: %s" % (item["id"], error))
            continue
        signatures[item["id"]] = actual
        if actual != item["expected"]:
            problems.append("case %s: Swift expects %s, recomputed %s" % (item["id"], item["expected"], actual))
    outcomes = {s.split("|")[0] for s in signatures.values()}
    for outcome in OUTCOMES:
        if outcome not in outcomes:
            problems.append("no case ends %s" % outcome)
    kinds = {x["input"]["_0"]["kind"] for x in cases if x["input"].name == ".fare"}
    if kinds != set(FARE_KINDS):
        problems.append("fare kinds covered: %s" % sorted(kinds))
    if sum(1 for s in signatures.values() if s.startswith("reject|")) < 2:
        problems.append("fewer than 2 rejected cases")
    case_hubs = {x["input"]["_0"]["hubID"] for x in cases}
    if not hub_ids <= case_hubs:
        problems.append("hubs no case visits: %s" % sorted(hub_ids - case_hubs))
    if not any(s.startswith("fare") and s.count("=") >= 5 for s in signatures.values()):
        problems.append("no three-way settlement")

    digest = fnv1a64("\n".join(x["expected"] for x in cases))
    if digest != pinned:
        problems.append("digest %s, pinned %s" % (digest, pinned))

    # Provenance.
    prov = {}
    for p in reg["provenance"]:
        if p["key"] in prov:
            problems.append("provenance %s twice" % p["key"])
        prov[p["key"]] = p["provenance"]
        prefix = next((k for k in PROVENANCES if p["key"].startswith(k)), None)
        if prefix is None or PROVENANCES[prefix] != p["provenance"]:
            problems.append("provenance %s labelled %s" % (p["key"], p["provenance"]))
        if not p["note"].strip():
            problems.append("provenance %s has no note" % p["key"])
    for label in set(PROVENANCES.values()):
        if label not in prov.values():
            problems.append("no %s item" % label)
    for hid, _, _ in HUBS:
        if prov.get("default.linkSeconds." + hid) != "gameDefault":
            problems.append("hub %s's seconds are not a pending game default" % hid)

    # The decision.
    if doc.splitlines()[:1] != [HEADING]:
        problems.append("decision heading differs")
    table = doc_cases(doc)
    for item in cases:
        if table.get(item["id"]) != item["expected"]:
            problems.append("decision table %s: %s" % (item["id"], table.get(item["id"])))
    if set(table) != set(CASE_IDS):
        problems.append("decision table rows %s" % sorted(table))
    if pinned not in doc:
        problems.append("decision does not pin the digest")
    if doc_provenance(doc) != prov:
        problems.append("decision provenance table differs from the registry")
    for name in SPEC_NAMES + ["決策 " + n for n in DECISIONS_NAMED]:
        if name not in doc:
            problems.append("decision does not name %s" % name)
    if "舊版功能與外部專案查核" not in doc:
        problems.append("decision has no 舊版功能與外部專案查核")
    if "tests" in src and "class JapanCrossRegionTransferTests" not in src["tests"]:
        problems.append("tests do not declare JapanCrossRegionTransferTests")
    return problems


# MARK: - Self-test


def tamper(text, old, new, count=1):
    if old not in text:
        raise AssertionError("tamper target missing: %r" % old[:60])
    return text.replace(old, new, count)


MUTATIONS = [
    ("K01 expected", "spec", 'margin=300|hold=0|departure=36600', 'margin=300|hold=0|departure=36601'),
    ("K02 tight to comfortable", "spec", '"tightConnection|available=480', '"comfortableConnection|available=480'),
    ("K03 delay", "spec", "wait=1020|delay=600", "wait=1020|delay=0"),
    ("K04 remainder lost", "spec", "jrcentral=3262|keikyu=328", "jrcentral=3261|keikyu=328"),
    ("K05 late arrival", "spec", 'linkID: "nagoya:sk-mt", scheduledArrivalSec: 43200, actualArrivalSec: 43200', 'linkID: "nagoya:sk-mt", scheduledArrivalSec: 43200, actualArrivalSec: 43260'),
    ("K06 peak off", "spec", "outboundClass: .urbanCommuter, peak: true, accessible: false)),\n            expected: \"tightConnection|available=600",
     "outboundClass: .urbanCommuter, peak: false, accessible: false)),\n            expected: \"tightConnection|available=600"),
    ("K07 class to commuter", "spec", "outboundClass: .crossRegionLimitedExpress", "outboundClass: .urbanCommuter"),
    ("K08 Nozomi may wait", "spec", "outboundClass: .highDensityShinkansen", "outboundClass: .lastTrain"),
    ("K09 discount not rounded", "spec", "discount=870|jrcentral=5362|jrwest=2468", "discount=865|jrcentral=5362|jrwest=2473"),
    ("K10 deduction", "spec", "duplicateBaseDeductionJPY: 80", "duplicateBaseDeductionJPY: 70"),
    ("K11 three-way leak", "spec", "jreast=20|jrcentral=14700|osakametro=290", "jreast=20|jrcentral=14699|osakametro=290"),
    ("K12 accessible off", "spec", "outboundClass: .lastTrain, peak: false, accessible: true", "outboundClass: .lastTrain, peak: false, accessible: false"),
    ("K13 expected outcome", "spec", '"missedRebookNext|available=540', '"holdTriggered|available=540'),
    ("K14 discount", "spec", 'operatorB: "hankyu", discountJPY: 50', 'operatorB: "hankyu", discountJPY: 60'),
    ("K15 negative accepted", "spec", "fareJPY: -10", "fareJPY: 10"),
    ("K16 hub known", "spec", 'hubID: "osaka-kitashinchi"', 'hubID: "osaka-umeda"'),
    ("comfortable margin", "spec", "static let comfortableMarginSec = 180", "static let comfortableMarginSec = 120"),
    ("discount permille", "spec", "static let connectionDiscountPermille = 500", "static let connectionDiscountPermille = 400"),
    ("rounding unit", "spec", "static let yenRoundingUnit = 10", "static let yenRoundingUnit = 1"),
    ("Keiyo walk", "spec", "minTransferSec: 540, peakPenaltySec: 120, accessibleExtraSec: 300", "minTransferSec: 480, peakPenaltySec: 120, accessibleExtraSec: 300"),
    ("link out of bounds", "spec", 'type: .sameOperatorCrossPlatform, minTransferSec: 60, peakPenaltySec: 30', 'type: .sameOperatorCrossPlatform, minTransferSec: 30, peakPenaltySec: 30'),
    ("duplicate link", "spec", 'id: "tokyo:sk-jc"', 'id: "tokyo:sk-jy"'),
    ("hub dropped", "spec", '        JapanCrossRegionHub(id: "tennoji", metroArea: .kansai, nameJa: "天王寺", shinkansenHub: false),\n', ""),
    ("hub area", "spec", 'id: "nagoya", metroArea: .nagoya', 'id: "nagoya", metroArea: .kansai'),
    ("Shinkansen flag", "spec", 'nameJa: "京都", shinkansenHub: true', 'nameJa: "京都", shinkansenHub: false'),
    ("required line", "spec", 'toLine: "aonami"', 'toLine: "aonami-line"'),
    ("type swapped", "spec", 'toLine: "yamanote", toOperator: "jreast", type: .shinkansenToConventionalGate, minTransferSec: 300, peakPenaltySec: 120',
     'toLine: "yamanote", toOperator: "jreast", type: .sameOperatorCrossPlatform, minTransferSec: 300, peakPenaltySec: 120'),
    ("loop may hold", "spec", "holdClass: .metropolitanLoop, maxHoldSec: 0", "holdClass: .metropolitanLoop, maxHoldSec: 60"),
    ("hold above cap", "spec", "holdClass: .lastTrain, maxHoldSec: 300", "holdClass: .lastTrain, maxHoldSec: 360"),
    ("discount above 100", "spec", 'operatorB: "osakametro", discountJPY: 40', 'operatorB: "osakametro", discountJPY: 140'),
    ("through rule gone", "spec", 'lineA: "midosuji", operatorA: "osakametro", lineB: "kitakyu-namboku"', 'lineA: "midosuji", operatorA: "osakametro", lineB: "kitakyu-north"'),
    ("scenario lost a case", "spec", 'caseIDs: ["K15", "K16"]', 'caseIDs: ["K15"]'),
    ("provenance relabelled", "spec", 'key: "default.holdRules", provenance: .gameDefault', 'key: "default.holdRules", provenance: .publicRailwayFact'),
    ("fact as default", "spec", 'key: "fact.jrTicketTenYenUnit", provenance: .publicRailwayFact', 'key: "fact.jrTicketTenYenUnit", provenance: .gameDefault'),
    ("floating point", "engine", "static func roundDown10JPY(_ amount: Int) -> Int {", "static func roundDown10JPY(_ amount: Int) -> Int {\n        _ = Double(amount)"),
    ("UI import", "spec", "import Foundation\n", "import Foundation\nimport SwiftUI\n"),
    ("tight bound", "engine", "if margin >= 0 {", "if margin > 0 {"),
    ("remainder dropped", "engine", "shares[primary] += total - shares.reduce(0, +)", "shares[primary] += 0"),
    ("signature label", "engine", "|wait=\\(r.passengerWaitSec)", "|waiting=\\(r.passengerWaitSec)"),
    ("doc heading", "doc", "### 1511. 日本關西", "### 1512. 日本關西"),
    ("doc case row", "doc", "jrcentral=5362\\|jrwest=2468`", "jrcentral=5361\\|jrwest=2469`"),
    ("doc pending row", "doc", "| `default.roundDownDirection` | `gameDefault` |", "| `default.roundDownDirection` | `exactMath` |"),
    ("doc names", "doc", "KansaiWave3RollingStockSpec", "KansaiWave3Spec"),
    ("forbidden word", "doc", "## 1. ", "## 1. " + "rail" + "-reference "),
    ("private path", "engine", "// MARK: - Engine", "// MARK: - Engine " + "/" + "Users/x"),
]


def selftest():
    src = read_sources()
    base = check(src)
    if base:
        print("selftest: the clean tree already fails:", *base, sep="\n  ")
        return 1
    caught = 0
    for name, key, old, new in MUTATIONS:
        broken = dict(src)
        broken[key] = tamper(src[key], old, new)
        problems = check(broken)
        if problems:
            caught += 1
        else:
            print("selftest: NOT caught:", name)
    pinned_problems = check(src, pinned="0" * 16)
    if pinned_problems:
        caught += 1
    else:
        print("selftest: NOT caught: wrong pinned digest")
    total = len(MUTATIONS) + 1
    # The formulas themselves, on cases outside the registry.
    reg = parse_spec(src["spec"])
    c = reg["constants"]
    sanity = [
        zero_leak_split(10, [1, 1, 1], 0) == [4, 3, 3],
        zero_leak_split(0, [5, 5], 1) == [0, 0],
        zero_leak_split(7, [0, 0], 0) == [0, 0],
        round_down10(865, c) == 860 and round_down10(0, c) == 0,
        fnv1a64("") == "cbf29ce484222325",
    ]
    total += len(sanity)
    caught += sum(sanity)
    print("selftest: %d of %d tamperings and formula checks caught" % (caught, total))
    return 0 if caught == total and total >= 32 else 1


def pending():
    reg = parse_spec((ROOT / SPEC).read_text(encoding="utf-8"))
    items = [p for p in reg["provenance"] if p["provenance"] == "gameDefault"]
    for p in items:
        print("%s\t%s" % (p["key"], p["note"]))
    print("%d gameDefault items pending a source" % len(items))
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    group.add_argument("--signatures", action="store_true", help="print each case's recomputed signature")
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest()
    if args.pending:
        return pending()
    if args.signatures:
        reg = parse_spec((ROOT / SPEC).read_text(encoding="utf-8"))
        for item in reg["cases"]:
            print("%s\t%s" % (item["id"], run_case(item, reg, reg["constants"])))
        print("digest\t%s" % fnv1a64("\n".join(run_case(i, reg, reg["constants"]) for i in reg["cases"])))
        return 0
    src = read_sources()
    problems = check(src)
    if problems:
        print("cross_region_transfer_audit: %d problem(s)" % len(problems))
        for p in problems:
            print("  " + p)
        return 1
    reg = parse_spec(src["spec"])
    print("cross_region_transfer_audit: %d hubs, %d links, %d scenarios, %d cases, %d pending: OK"
          % (len(reg["hubs"]), len(reg["links"]), len(reg["scenarios"]), len(reg["cases"]),
             sum(1 for p in reg["provenance"] if p["provenance"] == "gameDefault")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
