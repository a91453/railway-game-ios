#!/usr/bin/env python3
"""Decision 1566: independent audit of the cross-operator IC fare clearing gates.

Reads the literals of `Sources/GamePresentation/RailICFareClearingGateSpec.swift`
(card rules, fares, stations, through and transfer rules, rider profiles,
sources and the 28 pinned cases), replays every case with its own integer
implementation of the tap-in / through-boundary / tap-out state machine,
and checks the result character for character against the Swift `expected`
strings, the tables of `docs/decisions/1566.md` and the pinned digest.

    --check       the comparison above, plus source hygiene (exit 1 on any difference)
    --selftest    this tool's own tests (rules, rounding, tamper detection)
    --pending     the game defaults still to be checked against a source
    --signatures  print the signatures this tool computes (for pinning)

Standard library only; integers only.
"""

import argparse
import copy
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = ROOT / "Sources/GamePresentation/RailICFareClearingGateSpec.swift"
ENGINE = ROOT / "Sources/GamePresentation/RailICFareClearingGateEngine.swift"
TESTS = ROOT / "Tests/GamePresentationTests/RailICFareClearingGateTests.swift"
DOC = ROOT / "docs/decisions/1566.md"

PERMILLE = 1000
MAX_AMOUNT = 100_000_000
MAX_TIME = 172_800

KV = re.compile(r'(\w+): ("(?:[^"\\]|\\.)*"|-?[0-9][0-9_]*|\.\w+|true|false|nil)')
RECORD_LINE = re.compile(r'^\s*(RailICFareClearing\w+)\((.*)\),?\s*$')


class Reject(Exception):
    def __init__(self, reason):
        super().__init__(reason)
        self.reason = reason


# MARK: - Parsing the Swift literals

def value(raw):
    if raw.startswith('"'):
        return raw[1:-1].replace('\\"', '"').replace("\\\\", "\\")
    if raw.startswith("."):
        return raw[1:]
    if raw in ("true", "false"):
        return raw == "true"
    if raw == "nil":
        return None
    return int(raw.replace("_", ""))


def fields(text):
    return {m.group(1): value(m.group(2)) for m in KV.finditer(text)}


def parse_cases(text):
    cases = []
    for block in re.findall(r'RailICFareClearingCase\((.*?expected: "(?:[^"\\]|\\.)*")\s*\)', text, re.S):
        head = fields(block.split("card:")[0])
        card = re.search(r'RailICFareClearingCardSeed\(([^\n]*)\),\n', block)
        events = [fields(e) for e in re.findall(r'RailICFareClearingEvent\(([^\n]*)\),\n', block)]
        expected = re.search(r'expected: ("(?:[^"\\]|\\.)*")', block).group(1)
        cases.append({
            "id": head["id"], "region": head["region"], "title": head["title"],
            "card": fields(card.group(1)), "events": events, "expected": value(expected),
        })
    return cases


def parse_spec(text):
    registry = {"cardRules": {}, "operators": {}, "stations": {}, "throughRules": [],
                "transferRules": [], "profileRules": {}, "provenance": []}
    head, _, rest = text.partition("static let standardScenarios")
    scenarios_text, _, audit_text = rest.partition("static let standardAuditCases")
    for line in head.splitlines():
        match = RECORD_LINE.match(line)
        if not match:
            continue
        kind, record = match.group(1), fields(match.group(2))
        if kind == "RailICFareClearingCardRule":
            registry["cardRules"][record["system"]] = record
        elif kind == "RailICFareClearingOperator":
            registry["operators"][record["id"]] = record
        elif kind == "RailICFareClearingStation":
            registry["stations"][record["id"]] = record
        elif kind == "RailICFareClearingThroughRule":
            registry["throughRules"].append(record)
        elif kind == "RailICFareClearingTransferRule":
            registry["transferRules"].append(record)
        elif kind == "RailICFareClearingProfileRule":
            registry["profileRules"][(record["system"], record["profile"])] = record
        elif kind == "RailICFareClearingProvenance":
            registry["provenance"].append(record)
    digest = re.search(r'static let expectedDigest = "([^"]*)"', text)
    return registry, parse_cases(scenarios_text), parse_cases(audit_text), digest.group(1) if digest else None


# MARK: - The rules, written again

def ceil_div(n, d):
    return -(-n // d)


def leg_fare(op, meters):
    extra = max(0, meters - op["baseMeters"])
    return min(op["maxFareMinor"], op["baseFareMinor"] + ceil_div(extra, op["stepMeters"]) * op["stepFareMinor"])


def concession(registry, system, profile, amount):
    rule = registry["profileRules"][(system, profile)]
    fare = amount * rule["permille"] // PERMILLE
    return min(fare, rule["capMinor"]) if rule["capMinor"] > 0 else fare


def allocate(total, weights):
    """Largest remainder; ties go to the earlier index; all to the first when the weights are 0."""
    whole = sum(weights)
    if whole == 0:
        return [total] + [0] * (len(weights) - 1)
    shares = [total * w // whole for w in weights]
    remainders = [total * w % whole for w in weights]
    left = total - sum(shares)
    for index in sorted(range(len(weights)), key=lambda i: (-remainders[i], i))[:left]:
        shares[index] += 1
    return shares


def through_rule(registry, first, second):
    for rule in registry["throughRules"]:
        if {rule["operatorA"], rule["operatorB"]} == {first, second} and first != second:
            return rule
    return None


def transfer_rule(registry, source, target):
    for rule in registry["transferRules"]:
        if rule["fromOperatorID"] == source and rule["toOperatorID"] == target:
            return rule
    return None


def charge_text(c):
    gap = "none" if c["gap"] is None else str(c["gap"])
    alloc = ",".join(f"{party}:{minor}" for party, minor in c["alloc"])
    return (f"gross={c['gross']} thr={c['thr']} conc={c['conc']} xfer={c['xfer']} gap={gap} "
            f"net={c['net']} fee={c['fee']} alloc={alloc} od={c['od']}")


def step_text(kind, gate, state, charge=None, need=0):
    parts = [kind, gate]
    if charge is not None:
        parts.append(charge_text(charge))
    if need > 0:
        parts.append(f"need={need}")
    parts.append(f"bal={state['balance']} lock={state['lock']}")
    return " ".join(parts)


def settle(registry, state, rule, net, parties, weights, gross, thr, conc, xfer, gap):
    """Charge `net`: fee, allocation, overdraft. Returns the charge or None plus the shortfall."""
    limit = rule["overdraftLimitMinor"]
    if state["balance"] - net < -limit:
        return None, net - limit - state["balance"]
    fee = net * rule["clearingFeePermille"] // PERMILLE
    shares = allocate(net - fee, weights)
    old = state["balance"]
    state["balance"] = old - net
    od = max(0, -state["balance"]) - max(0, -old)
    charge = {"gross": gross, "thr": thr, "conc": conc, "xfer": xfer, "gap": gap, "net": net,
              "fee": fee, "alloc": list(zip(parties, shares)), "od": od}
    assert sum(shares) + fee == net and min(shares) >= 0 and xfer >= 0 and thr >= 0
    return charge, 0


def relock(state, review=False):
    if review or state["lock"] == "review":
        state["lock"] = "review"
    else:
        state["lock"] = "topUp" if state["balance"] < 0 else "none"


def process(registry, state, event):
    rule = registry["cardRules"][state["system"]]
    time = event["timeSec"]
    if time < 0:
        raise Reject("negativeTime")
    if time > MAX_TIME:
        raise Reject("timeOutOfRange")
    if time < state["last"]:
        raise Reject("timeWentBackwards")
    kind = event["kind"]
    s = copy.deepcopy(state)
    s["last"] = time

    if kind == "topUp":
        amount = event["amountMinor"]
        if amount <= 0:
            raise Reject("nonPositiveAmount")
        if s["balance"] + amount > MAX_AMOUNT:
            raise Reject("amountOutOfRange")
        s["balance"] += amount
        if s["lock"] == "topUp" and s["balance"] >= 0:
            s["lock"] = "none"
        return s, step_text("topUp", "service", s)
    if kind == "counterClear":
        if s["lock"] == "review":
            s["lock"] = "none" if s["balance"] >= 0 else "topUp"
        return s, step_text("counter", "service", s)

    station = registry["stations"].get(event["stationID"])
    if station is None:
        raise Reject("unknownStation")
    op = registry["operators"][station["operatorID"]]
    if op["system"] != s["system"]:
        raise Reject("cardNotAccepted")

    if kind == "tapIn":
        kind_name, charge = "entry", None
        if s["open"] is not None:
            previous = registry["operators"][s["open"]["operatorID"]]
            gross = previous["maxFareMinor"]
            conc = concession(registry, s["system"], s["profile"], gross)
            charge, need = settle(registry, s, rule, conc, [previous["id"]], [gross], gross, 0, conc, 0, None)
            if charge is None:
                t = copy.deepcopy(state)
                t["last"] = time
                return t, step_text("missedOut", "blockedTopUp", t, need=need)
            relock(s)
            s["open"], s["trip"], kind_name = None, None, "missedOut"
        if s["lock"] != "none":
            return s, step_text(kind_name, "blockedLocked", s, charge)
        floor = rule["entryMinimumMinor"]
        if rule["entryNeedsBaseFare"]:
            floor = max(floor, op["baseFareMinor"])
        if s["balance"] < floor:
            return s, step_text(kind_name, "blockedBalance", s, charge)
        s["open"] = {"stationID": station["id"], "operatorID": op["id"], "timeSec": time}
        return s, step_text(kind_name, "open", s, charge)

    # tapOut
    entry = s["open"]
    if entry is None:
        policy = rule["missingEntryPolicy"]
        if policy == "blockAtGate":
            return s, step_text("noEntry", "blockedNoEntry", s)
        if policy == "chargeMinimumPenalty":
            gross = op["baseFareMinor"] + rule["missingEntryPenaltyMinor"]
            conc = concession(registry, s["system"], s["profile"], op["baseFareMinor"]) + rule["missingEntryPenaltyMinor"]
        else:
            gross = op["maxFareMinor"]
            conc = concession(registry, s["system"], s["profile"], gross)
        charge, need = settle(registry, s, rule, conc, [op["id"]], [gross], gross, 0, conc, 0, None)
        if charge is None:
            return s, step_text("noEntry", "blockedTopUp", s, need=need)
        relock(s, review=policy == "maxFareLockPending")
        s["trip"] = None
        return s, step_text("noEntry", "open", s, charge)

    if entry["stationID"] == station["id"]:
        if time - entry["timeSec"] <= rule["sameStationWindowSec"]:
            s["open"], s["trip"] = None, None
            return s, step_text("sameFree", "open", s)
        gross = op["baseFareMinor"]
        conc = concession(registry, s["system"], s["profile"], gross)
        charge, need = settle(registry, s, rule, conc, [op["id"]], [gross], gross, 0, conc, 0, None)
        if charge is None:
            return s, step_text("sameCharged", "blockedTopUp", s, need=need)
        relock(s)
        s["open"], s["trip"] = None, None
        return s, step_text("sameCharged", "open", s, charge)

    entry_station = registry["stations"][entry["stationID"]]
    if entry["operatorID"] == op["id"]:
        kind_name = "single"
        legs = [(op["id"], leg_fare(op, abs(entry_station["positionMeters"] - station["positionMeters"])))]
        thr = 0
    else:
        through = through_rule(registry, entry["operatorID"], op["id"])
        if through is None:
            raise Reject("noThroughRoute")
        kind_name = "through"
        a_is_entry = through["operatorA"] == entry["operatorID"]
        boundary_entry = registry["stations"][through["boundaryStationA" if a_is_entry else "boundaryStationB"]]
        boundary_exit = registry["stations"][through["boundaryStationB" if a_is_entry else "boundaryStationA"]]
        entry_op = registry["operators"][entry["operatorID"]]
        legs = [
            (entry_op["id"], leg_fare(entry_op, abs(entry_station["positionMeters"] - boundary_entry["positionMeters"]))),
            (op["id"], leg_fare(op, abs(boundary_exit["positionMeters"] - station["positionMeters"]))),
        ]
        thr = min(through["throughDiscountMinor"], min(fare for _, fare in legs))
    gross = sum(fare for _, fare in legs)
    conc = concession(registry, s["system"], s["profile"], gross - thr)
    trip, gap, xfer, eligible = s["trip"], None, 0, False
    if trip is not None:
        gap = entry["timeSec"] - trip["exitTimeSec"]
        t_rule = transfer_rule(registry, trip["exitOperatorID"], entry["operatorID"])
        if t_rule is not None and trip["chainLength"] < t_rule["maxChain"] and gap >= 0:
            if t_rule["anchor"] == "previousExit":
                within = gap <= t_rule["windowSec"]
            else:
                within = entry["timeSec"] - trip["chainStartSec"] <= t_rule["windowSec"]
            if within:
                eligible = True
                if t_rule["mode"] == "upgradeDifference":
                    xfer = min(conc, trip["chainBestFareMinor"])
                else:
                    xfer = min(t_rule["discountMinor"], conc)
    net = conc - xfer
    charge, need = settle(registry, s, rule, net, [p for p, _ in legs], [f for _, f in legs], gross, thr, conc, xfer, gap)
    if charge is None:
        return s, step_text(kind_name, "blockedTopUp", s, need=need)
    relock(s)
    if eligible:
        s["trip"] = {"exitOperatorID": op["id"], "exitTimeSec": time, "chainStartSec": trip["chainStartSec"],
                     "chainLength": trip["chainLength"] + 1,
                     "chainBestFareMinor": max(trip["chainBestFareMinor"], conc)}
    else:
        s["trip"] = {"exitOperatorID": op["id"], "exitTimeSec": time, "chainStartSec": entry["timeSec"],
                     "chainLength": 0, "chainBestFareMinor": conc}
    s["open"] = None
    return s, step_text(kind_name, "open", s, charge)


def run_case(registry, case):
    card = case["card"]
    if (not card["cardID"] or not 0 <= card["balanceMinor"] <= MAX_AMOUNT
            or card["system"] not in registry["cardRules"]
            or (card["system"], card["profile"]) not in registry["profileRules"]):
        return "reject:invalidCard"
    state = {"system": card["system"], "profile": card["profile"], "balance": card["balanceMinor"],
             "lock": "none", "open": None, "trip": None, "last": 0}
    steps = []
    for event in case["events"]:
        try:
            state, text = process(registry, state, event)
        except Reject as reject:
            steps.append(f"reject:{reject.reason}")
            break
        steps.append(text)
    return " ; ".join(steps)


def fnv1a64(text):
    h = 14695981039346656037
    for byte in text.encode("utf-8"):
        h ^= byte
        h = (h * 1099511628211) % (1 << 64)
    return f"{h:016x}"


# MARK: - Checks

FLOAT_TOKENS = re.compile(r'\b(Double|Float|CGFloat|Float32|Float64|Decimal)\b')
DOLLAR = re.compile(r'\$')


def doc_rows(doc_text):
    rows = {}
    for match in re.finditer(r'^\| `([a-z0-9-]+)` \|[^\n]*\| `([^`\n]+)` \|\s*$', doc_text, re.M):
        rows[match.group(1)] = match.group(2)
    return rows


def check(spec_text, doc_text, engine_text, tests_text):
    problems = []
    registry, scenarios, audits, digest = parse_spec(spec_text)
    if len(scenarios) != 12:
        problems.append(f"standardScenarios has {len(scenarios)} cases, not 12")
    if len(audits) != 16:
        problems.append(f"standardAuditCases has {len(audits)} cases, not 16")
    if len(registry["cardRules"]) != 4:
        problems.append("there are not four card systems")
    if len(registry["profileRules"]) != 16:
        problems.append("there are not sixteen profile rules")
    cases = scenarios + audits
    ids = [case["id"] for case in cases]
    if len(set(ids)) != len(ids):
        problems.append("a case id is used twice")
    rows = doc_rows(doc_text)
    computed = []
    for case in cases:
        signature = run_case(registry, case)
        computed.append(signature)
        if signature != case["expected"]:
            problems.append(f"{case['id']}: Swift expects {case['expected']!r}, the audit computes {signature!r}")
        if rows.get(case["id"]) != signature:
            problems.append(f"{case['id']}: the decision's table says {rows.get(case['id'])!r}, the audit computes {signature!r}")
    whole = fnv1a64("\n".join(computed))
    if digest != whole:
        problems.append(f"expectedDigest is {digest!r}, the audit computes {whole!r}")
    if f"`{whole}`" not in doc_text:
        problems.append(f"the decision does not pin the digest `{whole}`")
    for key in (p["key"] for p in registry["provenance"] if p["kind"] == "gameDefault"):
        if f"`{key}`" not in doc_text:
            problems.append(f"the decision does not list the game default `{key}`")
    for name, text in (("Spec", spec_text), ("Engine", engine_text)):
        imports = sorted(set(re.findall(r'^import (\w+)', text, re.M)))
        if imports != ["Foundation"]:
            problems.append(f"{name} imports {imports}, only Foundation is allowed")
        for number, line in enumerate(text.splitlines(), 1):
            code = line.split("//")[0]
            if FLOAT_TOKENS.search(code):
                problems.append(f"{name}:{number} uses a floating or decimal type")
    for name, text in (("Spec", spec_text), ("Engine", engine_text), ("Tests", tests_text)):
        for number, line in enumerate(text.splitlines(), 1):
            if not line.strip().startswith("//") and DOLLAR.search(line):
                problems.append(f"{name}:{number} has a dollar sign in code")
    if "Sendable" not in spec_text or "RailICFareClearingRegistry" not in engine_text:
        problems.append("the Spec or the Engine lost its main types")
    return problems, computed, whole


# MARK: - Self-test

def selftest():
    spec_text = SPEC.read_text(encoding="utf-8")
    registry, scenarios, audits, _ = parse_spec(spec_text)
    ops = registry["operators"]
    assert leg_fare(ops["trtc"], 0) == 20
    assert leg_fare(ops["trtc"], 5_000) == 20
    assert leg_fare(ops["trtc"], 5_001) == 25
    assert leg_fare(ops["trtc"], 400_000) == 65, "the highest fare caps"
    assert leg_fare(ops["tymetro"], 10_600) == 60
    assert concession(registry, "octopusHKD", "senior", 1590) == 200, "the senior cap"
    assert concession(registry, "manacaSuicaJPY", "child", 571) == 285, "child fares round down"
    assert allocate(7, [1, 1]) == [4, 3], "ties go to the earlier leg"
    assert allocate(565, [320, 290]) == [296, 269]
    assert allocate(5, [0, 0]) == [5, 0]
    for total in range(0, 500, 7):
        for weights in ([3, 5], [1, 1, 1], [370, 370], [0, 9], [17]):
            shares = allocate(total, weights)
            assert sum(shares) == total and min(shares) >= 0
    assert fnv1a64("") == "cbf29ce484222325"
    assert fnv1a64("a") == "af63dc4c8601ec8c"
    assert ceil_div(1, 3) == 1 and ceil_div(0, 3) == 0 and ceil_div(6, 3) == 2

    cases = {case["id"]: case for case in scenarios + audits}
    base = run_case(registry, cases["s04-taipei-tra-songshan-transfer"])
    assert "xfer=8 gap=600" in base, base

    tampered = copy.deepcopy(registry)
    for rule in tampered["transferRules"]:
        if rule["id"] == "tra-to-trtc":
            rule["windowSec"] = 599
    assert "xfer=0 gap=600" in run_case(tampered, cases["s04-taipei-tra-songshan-transfer"])

    tampered = copy.deepcopy(registry)
    tampered["cardRules"]["octopusHKD"]["overdraftLimitMinor"] = 4999
    assert "noEntry blockedTopUp need=1" in run_case(tampered, cases["c06-octopus-overdraft-at-limit"])

    bad = copy.deepcopy(cases["c01-same-station-free-at-window"])
    bad["card"]["balanceMinor"] = -1
    assert run_case(registry, bad) == "reject:invalidCard"
    bad["card"]["balanceMinor"] = 100
    bad["events"] = [{"kind": "tapIn", "stationID": "trtc-ximen", "timeSec": -1, "amountMinor": 0}]
    assert run_case(registry, bad) == "reject:negativeTime"
    bad["events"] = [{"kind": "tapIn", "stationID": "meitetsu-iwakura", "timeSec": 0, "amountMinor": 0}]
    assert run_case(registry, bad) == "reject:cardNotAccepted"

    # Tampering with the Swift expected string or the decision is caught.
    doc_text = DOC.read_text(encoding="utf-8")
    engine_text = ENGINE.read_text(encoding="utf-8")
    tests_text = TESTS.read_text(encoding="utf-8")
    problems, computed, _ = check(spec_text, doc_text, engine_text, tests_text)
    assert not problems, problems
    first = computed[0]
    swapped = spec_text.replace(f'expected: "{first}"', f'expected: "{first} "', 1)
    assert any("Swift expects" in p for p in check(swapped, doc_text, engine_text, tests_text)[0])
    swapped_doc = doc_text.replace(f"`{first}`", f"`{first} x`", 1)
    assert any("decision's table" in p for p in check(spec_text, swapped_doc, engine_text, tests_text)[0])
    floaty = engine_text.replace("import Foundation", "import Foundation\nlet x: Double = 1", 1)
    assert any("floating" in p for p in check(spec_text, doc_text, floaty, tests_text)[0])
    print("selftest: OK")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--pending", action="store_true")
    parser.add_argument("--signatures", action="store_true")
    args = parser.parse_args(argv)
    spec_text = SPEC.read_text(encoding="utf-8")
    if args.selftest:
        return selftest()
    if args.pending:
        registry, _, _, _ = parse_spec(spec_text)
        pending = [p for p in registry["provenance"] if p["kind"] == "gameDefault"]
        for item in pending:
            print(f"{item['key']}: {item['note']}")
        print(f"{len(pending)} game defaults pending")
        return 0
    if args.signatures:
        registry, scenarios, audits, _ = parse_spec(spec_text)
        computed = []
        for case in scenarios + audits:
            signature = run_case(registry, case)
            computed.append(signature)
            print(f"{case['id']}\t{signature}")
        print(f"digest\t{fnv1a64(chr(10).join(computed))}")
        return 0
    problems, computed, whole = check(
        spec_text, DOC.read_text(encoding="utf-8"),
        ENGINE.read_text(encoding="utf-8"), TESTS.read_text(encoding="utf-8"))
    if problems:
        for problem in problems:
            print(f"FAIL {problem}")
        return 1
    print(f"check: OK ({len(computed)} cases, digest {whole})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
