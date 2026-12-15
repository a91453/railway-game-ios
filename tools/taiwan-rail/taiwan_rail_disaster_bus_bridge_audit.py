#!/usr/bin/env python3
"""Decision 1564 (TW-RAIL-DISASTER-BUS-BRIDGE-SPEC): an independent audit of
the Taiwan Railway / THSR disaster coach bridge, guidance and turnback
contract.

It reads Sources/GamePresentation/TaiwanRailDisasterBusBridgeSpec.swift,
Sources/GamePresentation/TaiwanRailDisasterBusBridgeEngine.swift and
docs/decisions/1564.md; checks the constants, the alternate-trunk rules,
the guidance order and the formulas against its own copy; checks the twelve
scenarios and sixteen cases; recomputes every case with the same
whole-number rules; and compares each line with the Swift `expected` string
and with the decision's `text` block.

  --check      run the audit (exit 1 on any difference)
  --selftest   the audit passes, then each of a list of tamperings fails it
  --pending    list every game default still to be checked

Python standard library only; writes nothing.
"""

import argparse
import pathlib
import re
import sys

sys.dont_write_bytecode = True

ROOT = pathlib.Path(__file__).resolve().parents[2]
PATHS = {
    "spec": "Sources/GamePresentation/TaiwanRailDisasterBusBridgeSpec.swift",
    "engine": "Sources/GamePresentation/TaiwanRailDisasterBusBridgeEngine.swift",
    "tests": "Tests/GamePresentationTests/TaiwanRailDisasterBusBridgeTests.swift",
    "doc": "docs/decisions/1564.md",
    "tool": "tools/taiwan-rail/taiwan_rail_disaster_bus_bridge_audit.py",
}
HEADING = (
    "### 1564. 臺鐵／高鐵災害中斷公路接駁、越站轉乘誘導與單區間封閉時刻表重排契約"
    "（TW-RAIL-DISASTER-BUS-BRIDGE-SPEC）"
)
SPEC_ID = "TW-RAIL-DISASTER-BUS-BRIDGE-SPEC"
FORMULA_VERSION = "tw-rail-disaster-bus-bridge-v1"

# The audit's own copy: name -> (value, unit, status).
CONSTANTS = {
    "defaultBusCapacityPax": (42, "passengers", "gameDefault"),
    "standingPaxAllowed": (0, "passengers", "gameDefault"),
    "maxBusSeatsPax": (60, "passengers", "gameDefault"),
    "defaultTurnLoadSec": (600, "seconds", "gameDefault"),
    "defaultTurnUnloadSec": (300, "seconds", "gameDefault"),
    "bridgeOnlyMaxDrainMin": (90, "minutes", "gameDefault"),
    "suspendTicketingCutPermille": (700, "permille", "gameDefault"),
    "baseDispatchFeeNtd": (6000, "ntd", "gameDefault"),
    "perKmFeeNtd": (40, "ntd", "gameDefault"),
    "driverShiftSec": (28800, "seconds", "gameDefault"),
    "overtimeNtdPerHour": (300, "ntd", "gameDefault"),
    "emergencyCalloutPermille": (1500, "permille", "gameDefault"),
    "secondsPerHour": (3600, "seconds", "exactMath"),
    "secondsPerMinute": (60, "seconds", "exactMath"),
    "metersPerKilometer": (1000, "meters", "exactMath"),
    "permilleDenominator": (1000, "permille", "exactMath"),
    "disasterRefundFeeNtd": (0, "ntd", "exactMath"),
    "disasterReputationPenalty": (0, "points", "exactMath"),
    "passengerExtraFareNtd": (0, "ntd", "exactMath"),
    "maximumInputValue": (1000000, "any", "exactMath"),
    "maximumBuses": (10000, "buses", "exactMath"),
}
ALTERNATES = {"coastLine": 200, "mountainLine": 200, "traWestTrunk": 300, "thsr": 300}
# Which railway each of S01 ... S12 is about.
SCENARIO_OPERATORS = ["tra", "tra", "tra", "thsr", "tra", "tra", "tra", "tra", "tra", "thsr", "tra", "thsr"]
GUIDANCE_ORDER = ["busBridgeOnly", "rerouteViaOtherTrunk", "suspendOriginTicketing", "emergencyEvacWithRefund"]
FORMULAS = [
    "cycleSec", "requiredBuses", "dispatchedBuses", "headwaySec", "hourlyCapacityPax", "netDrainPerHour", "drainMin",
    "sideCycleSec", "trainsetsNeeded", "sidePairsPerHour", "blockedCorridorGuard", "payableNtd", "zeroPassengerCharge",
]
PENDING_COUNT = sum(1 for _, _, s in CONSTANTS.values() if s == "gameDefault") + len(ALTERNATES) + 1
C = {name: row[0] for name, row in CONSTANTS.items()}

# Lines the engine must keep: each formula as the decision states it.
ENGINE_LINES = [
    "(numerator + denominator - 1) / denominator",
    "let cycleSec = request.outboundSec + request.turnLoadSec + request.returnSec + request.turnUnloadSec",
    "let requiredBuses = ceilDiv(cycleSec, request.targetHeadwaySec)",
    "let dispatchedBuses = request.roadOpen ? min(requiredBuses, request.availableBuses) : 0",
    "let headwaySec = max(request.targetHeadwaySec, ceilDiv(cycleSec, dispatchedBuses))",
    "let tripsPerHour = C.secondsPerHour / headwaySec",
    "let net = capacity - request.arrivalRatePerHour",
    "if netDrainPerHour > 0 { return ceilDiv(strandedPax * C.secondsPerMinute, netDrainPerHour) }",
    "let northCycle = 2 * (request.north.runSec + request.north.turnaroundSec)",
    "min(pairs, sets * C.secondsPerHour / cycle)",
    "if request.north.chainageMeters > request.blockedFromMeters { throw Failure.turnbackInsideBlockedCorridor(station: request.north.station) }",
    "if let south = request.south, south.chainageMeters < request.blockedToMeters { throw Failure.turnbackInsideBlockedCorridor(station: south.station) }",
    "guard request.standingPax == C.standingPaxAllowed else { throw Failure.standingNotAllowed }",
    "guard request.requestedPassengerExtraFareNtd == C.passengerExtraFareNtd else { throw Failure.passengerExtraFareForbidden }",
    "let mileageNtd = ceilDiv(request.tripsOperated * request.tripMeters * C.perKmFeeNtd, C.metersPerKilometer)",
]
FLOAT_TYPES = re.compile(r"\b(Double|Float|CGFloat|Float32|Float64|Decimal|NSNumber)\b")
# The sign is built from its code point so this file carries none of its own.
DOLLAR = chr(36)
BANNED_IMPORTS = re.compile(r"^\s*import\s+(SwiftUI|UIKit|AppKit|Metal|MetalKit|SpriteKit|SceneKit|GameCore)\b", re.M)
# Words no file of this decision may hold, kept hex-encoded so this file
# does not hold them either.
FORBIDDEN_HEX = [
    "40636c61756465", "2f55736572732f", "636869656e6c696e796568",
    "7261696c7761792d6173736574732d70726976617465", "7261696c7761792d7265666572656e63652d70726976617465",
    "647565742d756c747261", "53776966745261696c4d6163", "7570646174652f",
    "7265666572656e63655f736e617073686f74", "7261696c2d7265666572656e6365", "736974655f617263686976655f636c65616e",
]
FORBIDDEN = [bytes.fromhex(word).decode("utf-8") for word in FORBIDDEN_HEX]


def ceil_div(a, b):
    return (a + b - 1) // b


# ---------------------------------------------------------------- Swift literals

class Enum(str):
    """A Swift `.case` value."""


class Call:
    """A constructor call or an enum case with associated values."""

    def __init__(self, name, args):
        self.name = name
        self.args = args  # list of (label or None, value)

    def kw(self):
        return {label: value for label, value in self.args}


class Parser:
    """The literal subset the registry uses: integers, strings, booleans,
    nil, `.case`, `.case(value)`, arrays and labelled constructor calls."""

    TOKEN = re.compile(r'\s*(?:(-?[0-9][0-9_]*)|"((?:[^"\\]|\\.)*)"|(\.[A-Za-z]\w*|[A-Za-z]\w*)|(.))', re.S)

    def __init__(self, text):
        self.tokens = []
        for match in self.TOKEN.finditer(text):
            number, string, word, other = match.groups()
            if number is not None:
                self.tokens.append(("int", int(number.replace("_", ""))))
            elif string is not None:
                self.tokens.append(("str", string))
            elif word is not None:
                self.tokens.append(("word", word))
            elif other is not None and other.strip():
                self.tokens.append(("sym", other))
        self.i = 0

    def peek(self):
        return self.tokens[self.i] if self.i < len(self.tokens) else ("end", None)

    def take(self, kind=None, value=None):
        token = self.peek()
        if (kind and token[0] != kind) or (value is not None and token[1] != value):
            raise ValueError("expected %s %s, found %s" % (kind, value, token))
        self.i += 1
        return token

    def value(self):
        kind, val = self.take()
        if kind in ("int", "str"):
            return val
        if kind == "sym" and val == "[":
            items = []
            while self.peek() != ("sym", "]"):
                items.append(self.value())
                if self.peek() == ("sym", ","):
                    self.take()
            self.take("sym", "]")
            return items
        if kind == "word":
            if val in ("true", "false"):
                return val == "true"
            if val == "nil":
                return None
            if self.peek() == ("sym", "("):
                return Call(val.lstrip("."), self.arguments())
            if val.startswith("."):
                return Enum(val[1:])
        raise ValueError("unexpected %s %s" % (kind, val))

    def arguments(self):
        self.take("sym", "(")
        args = []
        while self.peek() != ("sym", ")"):
            label = None
            if self.peek()[0] == "word" and self.i + 1 < len(self.tokens) and self.tokens[self.i + 1] == ("sym", ":"):
                label = self.take()[1]
                self.take("sym", ":")
            args.append((label, self.value()))
            if self.peek() == ("sym", ","):
                self.take()
        self.take("sym", ")")
        return args


def array_after(spec, marker):
    """The array literal that follows `marker` in the spec."""
    start = spec.find(marker)
    if start < 0:
        raise ValueError("missing " + marker)
    parser = Parser(spec[start + len(marker):])
    return parser.value()


def as_dict(call):
    out = {}
    for label, value in call.kw().items():
        out[label] = as_dict(value) if isinstance(value, Call) else value
    return out


# ---------------------------------------------------------------- recompute

def validate_identifier(text):
    if not text or len(text) > 32 or not re.fullmatch(r"[a-z0-9-]+", text):
        raise Reject("invalidIdentifier")


class Reject(Exception):
    pass


def check_range(value, field, minimum=0, maximum=None):
    maximum = C["maximumInputValue"] if maximum is None else maximum
    if not minimum <= value <= maximum:
        raise Reject("outOfRange field=" + field)


def validate_bridge(r):
    validate_identifier(r["corridorID"])
    check_range(r["outboundSec"], "outboundSec", 1)
    check_range(r["turnLoadSec"], "turnLoadSec")
    check_range(r["returnSec"], "returnSec", 1)
    check_range(r["turnUnloadSec"], "turnUnloadSec")
    check_range(r["targetHeadwaySec"], "targetHeadwaySec", 1)
    check_range(r["availableBuses"], "availableBuses", 0, C["maximumBuses"])
    check_range(r["busCapacityPax"], "busCapacityPax", 1, C["maxBusSeatsPax"])
    check_range(r["standingPax"], "standingPax")
    if r["standingPax"] != C["standingPaxAllowed"]:
        raise Reject("standingNotAllowed")
    check_range(r["strandedPax"], "strandedPax")
    check_range(r["arrivalRatePerHour"], "arrivalRatePerHour")
    check_range(r["alternateSparePaxPerHour"], "alternateSparePaxPerHour")
    if r["alternate"] == "noAlternate" and r["alternateSparePaxPerHour"] > 0:
        raise Reject("spareSeatsWithoutAlternate")


def drain_minutes(stranded, net):
    if net > 0:
        return ceil_div(stranded * C["secondsPerMinute"], net)
    if net == 0 and stranded == 0:
        return 0
    return None


def bridge(r):
    validate_bridge(r)
    cycle = r["outboundSec"] + r["turnLoadSec"] + r["returnSec"] + r["turnUnloadSec"]
    required = ceil_div(cycle, r["targetHeadwaySec"])
    dispatched = min(required, r["availableBuses"]) if r["roadOpen"] else 0
    if dispatched > 0:
        headway = max(r["targetHeadwaySec"], ceil_div(cycle, dispatched))
        trips = C["secondsPerHour"] // headway
    else:
        headway, trips = None, 0
    capacity = trips * r["busCapacityPax"]
    net = capacity - r["arrivalRatePerHour"]
    drain = drain_minutes(r["strandedPax"], net)
    if capacity > 0 and drain is not None and drain <= C["bridgeOnlyMaxDrainMin"]:
        guidance, after_net = "busBridgeOnly", net
    elif r["alternate"] in ALTERNATES and r["alternateSparePaxPerHour"] >= ALTERNATES[r["alternate"]]:
        guidance, after_net = "rerouteViaOtherTrunk", capacity + r["alternateSparePaxPerHour"] - r["arrivalRatePerHour"]
    elif capacity > 0:
        still = ceil_div(r["arrivalRatePerHour"] * (C["permilleDenominator"] - C["suspendTicketingCutPermille"]), C["permilleDenominator"])
        guidance, after_net = "suspendOriginTicketing", capacity - still
    else:
        guidance, after_net = "emergencyEvacWithRefund", None
    after = None if after_net is None else drain_minutes(r["strandedPax"], after_net)
    return {
        "cycle": cycle, "required": required, "dispatched": dispatched, "shortfall": required - dispatched,
        "headway": headway, "trips": trips, "capacity": capacity, "net": net, "drain": drain,
        "guidance": guidance, "afterNet": after_net, "after": after,
    }


def validate_side(side):
    if not side["station"] or len(side["station"]) > 16:
        raise Reject("invalidIdentifier")
    check_range(side["chainageMeters"], "chainageMeters")
    check_range(side["turnbackTracks"], "turnbackTracks")
    if side["turnbackTracks"] == 0:
        raise Reject("noTurnbackTrack station=" + side["station"])
    check_range(side["runSec"], "runSec", 1)
    check_range(side["turnaroundSec"], "turnaroundSec")


def turnback(r):
    validate_identifier(r["corridorID"])
    check_range(r["blockedFromMeters"], "blockedFromMeters")
    check_range(r["blockedToMeters"], "blockedToMeters", r["blockedFromMeters"] + 1)
    north, south = r["north"], r["south"]
    validate_side(north)
    if south is not None:
        validate_side(south)
    check_range(r["scheduledPairsPerHour"], "scheduledPairsPerHour")
    check_range(r["availableTrainsets"], "availableTrainsets", 0, C["maximumBuses"])
    if north["chainageMeters"] > r["blockedFromMeters"]:
        raise Reject("turnbackInsideBlockedCorridor station=" + north["station"])
    if south is not None and south["chainageMeters"] < r["blockedToMeters"]:
        raise Reject("turnbackInsideBlockedCorridor station=" + south["station"])
    pairs, available = r["scheduledPairsPerHour"], r["availableTrainsets"]
    n_cycle = 2 * (north["runSec"] + north["turnaroundSec"])
    n_need = ceil_div(n_cycle * pairs, C["secondsPerHour"])
    s_cycle = None if south is None else 2 * (south["runSec"] + south["turnaroundSec"])
    s_need = 0 if south is None else ceil_div(s_cycle * pairs, C["secondsPerHour"])
    if available >= n_need + s_need:
        n_sets, s_sets = n_need, s_need
    else:
        n_sets = available * n_need // (n_need + s_need)
        s_sets = available - n_sets
    sides = [(north, n_cycle, n_need, n_sets, min(pairs, n_sets * C["secondsPerHour"] // n_cycle))]
    if south is not None:
        sides.append((south, s_cycle, s_need, s_sets, min(pairs, s_sets * C["secondsPerHour"] // s_cycle)))
    spare = available - n_sets - (0 if south is None else s_sets)
    return sides, spare


def settle(r):
    validate_identifier(r["corridorID"])
    operators = r["operators"]
    if not operators:
        raise Reject("noOperators")
    seen = set()
    for share in operators:
        validate_identifier(share["operatorID"])
        check_range(share["buses"], "buses", 1, C["maximumBuses"])
        if share["operatorID"] in seen:
            raise Reject("duplicateOperator")
        seen.add(share["operatorID"])
    total = sum(share["buses"] for share in operators)
    check_range(total, "totalBuses", 0, C["maximumBuses"])
    check_range(r["tripsOperated"], "tripsOperated")
    check_range(r["tripMeters"], "tripMeters")
    check_range(r["serviceSecPerBus"], "serviceSecPerBus")
    check_range(r["requestedPassengerExtraFareNtd"], "requestedPassengerExtraFareNtd")
    if r["requestedPassengerExtraFareNtd"] != C["passengerExtraFareNtd"]:
        raise Reject("passengerExtraFareForbidden")
    base = total * C["baseDispatchFeeNtd"]
    if r["emergencyCallout"]:
        base = ceil_div(base * C["emergencyCalloutPermille"], C["permilleDenominator"])
    mileage = ceil_div(r["tripsOperated"] * r["tripMeters"] * C["perKmFeeNtd"], C["metersPerKilometer"])
    overtime_sec = max(0, r["serviceSecPerBus"] - C["driverShiftSec"])
    overtime = ceil_div(overtime_sec * total * C["overtimeNtdPerHour"], C["secondsPerHour"])
    payable = base + mileage + overtime
    shares = [payable * share["buses"] // total for share in operators]
    shares[0] += payable - sum(shares)
    return total, base, mileage, overtime_sec, overtime, payable, [(s["operatorID"], v) for s, v in zip(operators, shares)]


def minutes_text(value):
    return "diverging" if value is None else "%dmin" % value


def format_case(case):
    cid, kind, r = case["id"], case["kind"], case["data"]
    head = "%s %s corridor=%s" % (cid, kind, r["corridorID"])
    try:
        if kind == "bridge":
            b = bridge(r)
            parts = [
                "operator=" + r["railOperator"], "road=" + ("open" if r["roadOpen"] else "closed"),
                "cycle=%ds" % b["cycle"], "required=%d" % b["required"], "available=%d" % r["availableBuses"],
                "dispatched=%d" % b["dispatched"], "shortfall=%d" % b["shortfall"],
                "headway=" + ("-" if b["headway"] is None else "%ds" % b["headway"]),
                "tripsPerHour=%d" % b["trips"], "capacity=%dpph" % b["capacity"], "stranded=%d" % r["strandedPax"],
                "arrival=%dpph" % r["arrivalRatePerHour"], "net=%dpph" % b["net"], "drain=" + minutes_text(b["drain"]),
                "guidance=" + b["guidance"], "alternate=" + r["alternate"], "spare=%dpph" % r["alternateSparePaxPerHour"],
                "afterNet=" + ("-" if b["afterNet"] is None else "%dpph" % b["afterNet"]),
                "after=" + ("-" if b["afterNet"] is None else minutes_text(b["after"])),
                "refund=" + ("all" if b["guidance"] == "emergencyEvacWithRefund" else "onRequest"),
                "fee=%dntd" % C["disasterRefundFeeNtd"], "reputation=%d" % C["disasterReputationPenalty"],
                "extraFare=%dntd" % C["passengerExtraFareNtd"],
            ]
            return head + " " + " ".join(parts)
        if kind == "turnback":
            sides, spare = turnback(r)

            def side_text(side):
                s, cycle, need, sets, pairs = side
                return "%s@%dm cycle=%ds need=%d got=%d pairs=%d" % (s["station"], s["chainageMeters"], cycle, need, sets, pairs)

            south = side_text(sides[1]) if len(sides) > 1 else "none"
            return head + " blocked=%dm..%dm scheduled=%d available=%d north=%s south=%s spare=%d guard=true" % (
                r["blockedFromMeters"], r["blockedToMeters"], r["scheduledPairsPerHour"], r["availableTrainsets"], side_text(sides[0]), south, spare)
        total, base, mileage, ot_sec, overtime, payable, split = settle(r)
        return head + " buses=%d trips=%d tripMeters=%d callout=%s base=%dntd mileage=%dntd overtimeSec=%ds overtime=%dntd payable=%dntd split=[%s] extraFare=%dntd" % (
            total, r["tripsOperated"], r["tripMeters"], "emergency" if r["emergencyCallout"] else "normal", base, mileage, ot_sec, overtime, payable,
            ",".join("%s:%d" % pair for pair in split), C["passengerExtraFareNtd"])
    except Reject as reason:
        return head + " rejected=" + str(reason)


# ---------------------------------------------------------------- parsing

def parse_spec(spec):
    errors = []
    block = re.search(r"enum TaiwanRailDisasterBusBridgeConstants \{(.*?)\n\}", spec, re.S)
    enum_values = {} if not block else {n: int(v.replace("_", "")) for n, v in re.findall(r"static let (\w+) = ([\d_]+)", block.group(1))}
    rows = {}
    for row in array_after(spec, "static let constants: [DisasterBusBridgeContractConstant] = "):
        kw = row.kw()
        if kw["name"] in rows:
            errors.append("constant %s listed twice" % kw["name"])
        rows[kw["name"]] = (kw["value"], kw["unit"], str(kw["status"]))
    alternates = {}
    for row in array_after(spec, "static let alternateRules: [DisasterBusBridgeAlternateRule] = "):
        kw = row.kw()
        alternates[str(kw["alternate"])] = kw["minSparePaxPerHour"]
        if kw["status"] != "gameDefault":
            errors.append("alternate %s is %s, not gameDefault" % (kw["alternate"], kw["status"]))
    order = [str(x) for x in array_after(spec, "static let guidanceOrder: [DisasterBusBridgeGuidance] = ")]
    formulas = [(row.kw()["id"], str(row.kw()["status"])) for row in array_after(spec, "static let formulas: [DisasterBusBridgeFormula] = ")]
    scenarios = []
    for row in array_after(spec, "static let standardScenarios: [DisasterBusBridgeScenario] = "):
        kw = row.kw()
        scenarios.append((kw["id"], str(kw["railOperator"]), list(kw["caseIDs"]), kw["title"]))
    cases = []
    for row in array_after(spec, "static let standardAuditCases: [DisasterBusBridgeAuditCase] = "):
        kw = row.kw()
        wrapped = kw["input"]
        payload = wrapped.args[0][1]
        data = as_dict(payload)
        if wrapped.name == "settlement":
            data["operators"] = [as_dict(share) for share in payload.kw()["operators"]]
        for key, value in list(data.items()):
            if isinstance(value, Enum):
                data[key] = str(value)
        cases.append({"id": kw["id"], "scenario": kw["scenarioID"], "kind": wrapped.name, "data": data, "expected": kw["expected"]})
    return enum_values, rows, alternates, order, formulas, scenarios, cases, errors


def doc_block(doc):
    for block in re.findall(r"```text\n(.*?)```", doc, re.S):
        lines = block.strip("\n").split("\n")
        if lines and lines[0].startswith("C01 "):
            return lines
    return []


# ---------------------------------------------------------------- the audit

def audit(texts):
    spec, engine, doc = texts["spec"], texts["engine"], texts["doc"]
    errors = []
    try:
        enum_values, rows, alternates, order, formulas, scenarios, cases, parse_errors = parse_spec(spec)
    except (ValueError, KeyError, IndexError, AttributeError) as error:
        return ["the spec does not parse: %r" % (error,)]
    errors += parse_errors

    if 'static let specID = "%s"' % SPEC_ID not in spec or "static let decision = 1564" not in spec:
        errors.append("the spec's decision number or ID differs")
    if 'static let formulaVersion = "%s"' % FORMULA_VERSION not in spec:
        errors.append("the spec's formula version differs")

    # Constants: the enum, the table and the audit's copy agree.
    if set(enum_values) != set(CONSTANTS):
        errors.append("constants enum names differ: %s" % sorted(set(enum_values) ^ set(CONSTANTS)))
    if set(rows) != set(CONSTANTS):
        errors.append("constants table names differ: %s" % sorted(set(rows) ^ set(CONSTANTS)))
    for name, (value, unit, status) in CONSTANTS.items():
        if enum_values.get(name) != value:
            errors.append("constant %s is %s in the enum, %d here" % (name, enum_values.get(name), value))
        if rows.get(name) != (value, unit, status):
            errors.append("constant %s row is %s, expected %s" % (name, rows.get(name), (value, unit, status)))
    if alternates != ALTERNATES:
        errors.append("alternate rules differ: %s" % alternates)
    if order != GUIDANCE_ORDER:
        errors.append("guidance order differs: %s" % order)
    if [f for f, _ in formulas] != FORMULAS or any(s != "exactMath" for _, s in formulas):
        errors.append("formulas differ: %s" % formulas)

    # Scenarios and cases.
    if [s[0] for s in scenarios] != ["S%02d" % i for i in range(1, 13)]:
        errors.append("scenarios are not S01 ... S12: %s" % [s[0] for s in scenarios])
    if [c["id"] for c in cases] != ["C%02d" % i for i in range(1, 17)]:
        errors.append("cases are not C01 ... C16: %s" % [c["id"] for c in cases])
    listed = sorted(cid for s in scenarios for cid in s[2])
    if listed != sorted(c["id"] for c in cases):
        errors.append("scenarios list the cases %s" % listed)
    by_scenario = {s[0]: s[2] for s in scenarios}
    operator_of = {s[0]: s[1] for s in scenarios}
    for c in cases:
        if c["id"] not in by_scenario.get(c["scenario"], []):
            errors.append("%s is not listed by %s" % (c["id"], c["scenario"]))
        if c["kind"] == "bridge" and c["data"].get("railOperator") != operator_of.get(c["scenario"]):
            errors.append("%s runs for %s but %s is a %s scenario" % (c["id"], c["data"].get("railOperator"), c["scenario"], operator_of.get(c["scenario"])))
    if [s[1] for s in scenarios] != SCENARIO_OPERATORS:
        errors.append("scenario operators are %s" % [s[1] for s in scenarios])
    for operator in ("tra", "thsr"):
        if sum(1 for s in scenarios if s[1] == operator) < 2:
            errors.append("operator %s has fewer than two scenarios" % operator)
    if {c["kind"] for c in cases} != {"bridge", "turnback", "settlement"}:
        errors.append("case kinds are %s" % sorted({c["kind"] for c in cases}))

    # Recompute, then compare with Swift and with the decision.
    computed = []
    for c in cases:
        try:
            line = format_case(c)
        except (KeyError, ValueError, ZeroDivisionError, TypeError) as error:
            errors.append("%s does not compute: %r" % (c["id"], error))
            continue
        computed.append(line)
        if line != c["expected"]:
            errors.append("%s Swift expects\n  %s\nrecomputed\n  %s" % (c["id"], c["expected"], line))
    if doc_block(doc) != computed:
        errors.append("the decision's text block differs from the recomputed lines")
    guidances = {m for line in computed for m in re.findall(r" guidance=(\w+)", line)}
    if guidances != set(GUIDANCE_ORDER):
        errors.append("bridge cases pin the guidance %s, not all four" % sorted(guidances))
    if not any("drain=diverging" in line for line in computed):
        errors.append("no case pins a diverging queue")
    if not any("shortfall=" in line and " shortfall=0 " not in line for line in computed):
        errors.append("no case pins a fleet shortfall")
    if not any(" south=none " in line for line in computed):
        errors.append("no case pins a one-sided turnback")
    rejections = set(re.findall(r"rejected=(\w+)", " ".join(computed)))
    for needed in ("standingNotAllowed", "outOfRange", "turnbackInsideBlockedCorridor", "passengerExtraFareForbidden"):
        if needed not in rejections:
            errors.append("no case is rejected with %s" % needed)
    for line in computed:
        if "rejected=" not in line and " extraFare=0ntd" not in line and " turnback " not in line:
            errors.append("%s charges passengers an extra fare" % line.split(" ")[0])

    # The decision: heading, tables and the pending count.
    if not doc.startswith(HEADING + "\n"):
        errors.append("the decision does not open with its heading")
    doc_constants = {n: (int(v), u, s) for n, v, u, s in re.findall(r"^\| `(\w+)` \| (\d+) \| (\S+) \| (exactMath|gameDefault) \|", doc, re.M)}
    if doc_constants != CONSTANTS:
        errors.append("the decision's constants table differs: %s" % sorted(set(doc_constants.items()) ^ set(CONSTANTS.items())))
    doc_alternates = {a: int(v) for a, v in re.findall(r"^\| `(coastLine|mountainLine|traWestTrunk|thsr)` \| (\d+) \| gameDefault \|", doc, re.M)}
    if doc_alternates != ALTERNATES:
        errors.append("the decision's alternate table differs: %s" % doc_alternates)
    count = re.search(r"`--pending` 共列 (\d+) 項", doc)
    if not count or int(count.group(1)) != PENDING_COUNT:
        errors.append("the decision's pending count is not %d" % PENDING_COUNT)
    for word in ("1521", "1542", "1559", "舊版功能與既有契約邊界"):
        if word not in doc:
            errors.append("the decision does not mention %s" % word)

    # The Swift files: Foundation only, whole numbers only, no currency sign.
    for name in ("spec", "engine"):
        text = texts[name]
        imports = re.findall(r"^import (\w+)", text, re.M)
        if imports != ["Foundation"]:
            errors.append("%s imports %s" % (name, imports))
        code = "\n".join(line for line in text.split("\n") if not line.strip().startswith("//"))
        if FLOAT_TYPES.search(code):
            errors.append("%s uses a floating-point type" % name)
    for name in ("spec", "engine", "tests"):
        text = texts.get(name, "")
        if BANNED_IMPORTS.search(text):
            errors.append("%s imports a platform framework or GameCore" % name)
        for number, line in enumerate(text.split("\n"), 1):
            if DOLLAR in line and not line.strip().startswith("//"):
                errors.append("%s:%d writes a dollar sign" % (name, number))
    for name, text in texts.items():
        for word in FORBIDDEN:
            if word in text:
                errors.append("%s holds a forbidden word" % name)
    for line in ENGINE_LINES:
        if line not in engine:
            errors.append("the engine lost the line: %s" % line)
    return errors


def load():
    texts = {}
    for key, path in PATHS.items():
        full = ROOT / path
        texts[key] = full.read_text(encoding="utf-8") if full.exists() else ""
    return texts


def pending_items(texts):
    _, rows, alternates, order, _, _, _, _ = parse_spec(texts["spec"])
    items = ["constant.%s = %d %s" % (n, v, u) for n, (v, u, s) in rows.items() if s == "gameDefault"]
    items += ["alternate.%s = %d passengers/hour" % (a, v) for a, v in alternates.items()]
    items.append("guidanceOrder = %s" % ">".join(order))
    return items


def tamperings():
    """(name, file, old, new): each must make the audit fail."""
    return [
        ("enum constant", "spec", "static let defaultBusCapacityPax = 42", "static let defaultBusCapacityPax = 45"),
        ("table constant", "spec", 'name: "bridgeOnlyMaxDrainMin", value: 90,', 'name: "bridgeOnlyMaxDrainMin", value: 120,'),
        ("both constant copies", "spec", "static let perKmFeeNtd = 40", "static let perKmFeeNtd = 45"),
        ("constant status", "spec", 'name: "secondsPerHour", value: 3_600, unit: "seconds", status: .exactMath', 'name: "secondsPerHour", value: 3_600, unit: "seconds", status: .gameDefault'),
        ("zero refund fee", "spec", "static let disasterRefundFeeNtd = 0", "static let disasterRefundFeeNtd = 20"),
        ("standing allowed", "spec", "static let standingPaxAllowed = 0", "static let standingPaxAllowed = 8"),
        ("alternate threshold", "spec", "alternate: .traWestTrunk, minSparePaxPerHour: 300", "alternate: .traWestTrunk, minSparePaxPerHour: 3_000"),
        ("alternate status", "spec", "alternate: .thsr, minSparePaxPerHour: 300, status: .gameDefault", "alternate: .thsr, minSparePaxPerHour: 300, status: .exactMath"),
        ("guidance order", "spec", "= [.busBridgeOnly, .rerouteViaOtherTrunk,", "= [.rerouteViaOtherTrunk, .busBridgeOnly,"),
        ("formula status", "spec", 'expression: "ceil(cycleSec / targetHeadwaySec)", status: .exactMath', 'expression: "ceil(cycleSec / targetHeadwaySec)", status: .gameDefault'),
        ("case fleet input", "spec", "targetHeadwaySec: 600, availableBuses: 18", "targetHeadwaySec: 600, availableBuses: 19"),
        ("case road", "spec", 'corridorID: "zhuoshui-checheng", railOperator: .tra, roadOpen: false', 'corridorID: "zhuoshui-checheng", railOperator: .tra, roadOpen: true'),
        ("case alternate", "spec", "alternate: .coastLine, alternateSparePaxPerHour: 500", "alternate: .coastLine, alternateSparePaxPerHour: 150"),
        ("case standing", "spec", "standingPax: 8", "standingPax: 0"),
        ("case negative", "spec", "strandedPax: -30", "strandedPax: 30"),
        ("case turnback inside", "spec", 'station: "台南", chainageMeters: 299_000', 'station: "台南", chainageMeters: 314_000'),
        ("case trainsets", "spec", "scheduledPairsPerHour: 6, availableTrainsets: 22", "scheduledPairsPerHour: 6, availableTrainsets: 27"),
        ("case operators", "spec", 'operatorID: "pingtung-bus", buses: 8', 'operatorID: "pingtung-bus", buses: 9'),
        ("case extra fare", "spec", "requestedPassengerExtraFareNtd: 50", "requestedPassengerExtraFareNtd: 0"),
        ("case callout", "spec", "serviceSecPerBus: 36_000, emergencyCallout: true", "serviceSecPerBus: 36_000, emergencyCallout: false"),
        ("expected line", "spec", "split=[kuo-kuang:151200]", "split=[kuo-kuang:151201]"),
        ("duplicate case id", "spec", 'id: "C16", scenarioID: "S12"', 'id: "C15", scenarioID: "S12"'),
        ("scenario misses a case", "spec", 'caseIDs: ["C07", "C08"]', 'caseIDs: ["C07"]'),
        ("scenario operator", "spec", 'id: "S04", railOperator: .thsr', 'id: "S04", railOperator: .tra'),
        ("scenario operator pinned", "spec", 'id: "S10", railOperator: .thsr, caseIDs: ["C14"]', 'id: "S10", railOperator: .tra, caseIDs: ["C14"]'),
        ("dollar in Swift", "spec", 'note: "unit"),', 'note: "' + DOLLAR + ' unit"),'),
        ("float in engine", "engine", "static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {", "static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {\n        let ignored: Double = 0; _ = ignored"),
        ("extra import", "engine", "import Foundation", "import Foundation\nimport GameCore"),
        ("ceil becomes floor", "engine", "(numerator + denominator - 1) / denominator", "numerator / denominator"),
        ("cycle drops a turn", "engine", "let cycleSec = request.outboundSec + request.turnLoadSec + request.returnSec + request.turnUnloadSec", "let cycleSec = request.outboundSec + request.returnSec"),
        ("guard removed", "engine", "if let south = request.south, south.chainageMeters < request.blockedToMeters { throw Failure.turnbackInsideBlockedCorridor(station: south.station) }", ""),
        ("standing check removed", "engine", "guard request.standingPax == C.standingPaxAllowed else { throw Failure.standingNotAllowed }", ""),
        ("extra fare check removed", "engine", "guard request.requestedPassengerExtraFareNtd == C.passengerExtraFareNtd else { throw Failure.passengerExtraFareForbidden }", ""),
        ("forbidden word", "tests", "import XCTest", "import XCTest\n// " + bytes.fromhex(FORBIDDEN_HEX[1]).decode("utf-8")),
        ("platform import in tests", "tests", "import XCTest", "import XCTest\nimport SwiftUI"),
        ("doc heading", "doc", "### 1564. 臺鐵／高鐵災害中斷", "### 1564. 臺鐵災害中斷"),
        ("doc text line", "doc", "C16 settlement corridor=thsr-hsinchu-miaoli buses=10", "C16 settlement corridor=thsr-hsinchu-miaoli buses=11"),
        ("doc constant", "doc", "| `defaultBusCapacityPax` | 42 |", "| `defaultBusCapacityPax` | 45 |"),
        ("doc alternate", "doc", "| `coastLine` | 200 | gameDefault |", "| `coastLine` | 250 | gameDefault |"),
        ("doc pending count", "doc", "`--pending` 共列 %d 項" % PENDING_COUNT, "`--pending` 共列 %d 項" % (PENDING_COUNT + 1)),
        ("doc boundary", "doc", "舊版功能與既有契約邊界", "舊版功能"),
    ]


def selftest():
    texts = load()
    base = audit(texts)
    if base:
        print("selftest: the untouched files fail the audit:\n" + "\n".join(base))
        return 1
    missed = []
    for name, key, old, new in tamperings():
        if old not in texts[key]:
            missed.append("%s: the text to tamper with is gone" % name)
            continue
        changed = dict(texts)
        changed[key] = texts[key].replace(old, new, 1)
        if not audit(changed):
            missed.append("%s: not caught" % name)
    # The recomputation itself.
    if ceil_div(10, 5) != 2 or ceil_div(11, 5) != 3 or ceil_div(0, 5) != 0:
        missed.append("ceil_div is wrong")
    if drain_minutes(10, 0) is not None or drain_minutes(0, 0) != 0 or drain_minutes(0, -1) is not None or drain_minutes(7, 60) != 7:
        missed.append("drain_minutes is wrong")
    if missed:
        print("selftest: FAILED\n" + "\n".join(missed))
        return 1
    print("selftest: OK (%d tamperings all caught)" % len(tamperings()))
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--pending", action="store_true")
    parser.add_argument("--print-lines", action="store_true", help="print the sixteen recomputed lines")
    args = parser.parse_args(argv)
    if not (args.check or args.selftest or args.pending or args.print_lines):
        args.check = True
    status = 0
    if args.print_lines:
        for case in parse_spec(load()["spec"])[6]:
            print(format_case(case))
    if args.check:
        errors = audit(load())
        if errors:
            print("check: FAILED\n" + "\n".join(errors))
            status = 1
        else:
            print("check: OK (%d constants, %d alternate rules, %d formulas, 12 scenarios, 16 cases recomputed)" % (len(CONSTANTS), len(ALTERNATES), len(FORMULAS)))
    if args.selftest:
        status = max(status, selftest())
    if args.pending:
        items = pending_items(load())
        print("pending: %d gameDefault items to check against the operators' practice" % len(items))
        for item in items:
            print("  " + item)
        if len(items) != PENDING_COUNT:
            print("pending: expected %d" % PENDING_COUNT)
            status = 1
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
