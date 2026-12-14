#!/usr/bin/env python3
"""Audits decision 1488's delay recovery engine (MULTI-REGION-DELAY-
RECOVERY-DISPATCH-SPEC): `Sources/GameCore/World/MultiRegionDelayDispatchSpec.swift`
and `Sources/GameCore/World/MultiRegionDelayRecoveryEngine.swift`.

What it checks (`--check`):
- no floating point in either file (`Double`, `Float`, `CGFloat`,
  `TimeInterval`, a decimal literal) and no `import` at all (GameCore
  imports nothing, not even Foundation);
- `DispatchPriorityTier` has exactly the seven tiers, in order, ranked
  1 to 7, and outranking is strict;
- the defaults (headways 180/150/120 s, clearance 60 s, turnarounds
  720/180 s) are the values this model uses;
- the invariants are written in the engine: an overtake needs a passing
  loop, a strictly higher tier and a train that calls there; the
  turnaround is `min(delay, max(0, scheduled - minimum))` of a delay
  clamped at zero;
- every row of the turnaround and overtake tables in
  `Tests/GameCoreTests/MultiRegionDelayRecoveryTests.swift` is what this
  model computes, the tests' five-region timetable is this model's call for
  call, and scenario A's rows and summary there are this model's, so the
  Swift tests and the model agree on the numbers.

`--selftest` runs the model on 20 boundary cases with known answers, the
model's own invariants (no delay gives no delay, no overtake where there is
no loop, nothing negative, the same report twice and for the trains in any
order), and the static checks on planted bad snippets.

Python 3 standard library only:
    python3 -I tools/japan-corridor/delay_recovery_audit.py --check
    python3 -I tools/japan-corridor/delay_recovery_audit.py --selftest
"""

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SPEC = "Sources/GameCore/World/MultiRegionDelayDispatchSpec.swift"
ENGINE = "Sources/GameCore/World/MultiRegionDelayRecoveryEngine.swift"
TESTS = "Tests/GameCoreTests/MultiRegionDelayRecoveryTests.swift"

TIERS = [
    "shinkansenSuperExpress",
    "shinkansenExpress",
    "shinkansenLocal",
    "conventionalLimitedExpress",
    "conventionalRapid",
    "conventionalLocal",
    "deadhead",
]
RANK = {name: index + 1 for index, name in enumerate(TIERS)}
DEFAULTS = {
    "shinkansenStandardHeadwaySeconds": 180,
    "shinkansenPeakHeadwaySeconds": 150,
    "metropolitanTrunkHeadwaySeconds": 120,
    "overtakeClearanceSeconds": 60,
    "shinkansenMinimumTurnaroundSeconds": 720,
    "metroMinimumTurnaroundSeconds": 180,
}


# ---------------------------------------------------------------- the model


def outranks(a, b):
    return RANK[a] < RANK[b]


def turnaround(arrival_delay, scheduled, minimum):
    """computeTurnaroundRecovery: (absorbed, propagated)."""
    delay = max(0, arrival_delay)
    slack = max(0, scheduled - minimum)
    absorbed = min(delay, slack)
    return absorbed, delay - absorbed


def depart(state, section, headway):
    """departure(of:into:minHeadwaySeconds:): (departure, arrival)."""
    departure = state["ready"]
    if section[0] is not None:
        departure = max(departure, section[0] + headway)
    arrival = max(state["arrNext"], departure + state["minRun"])
    if section[1] is not None:
        arrival = max(arrival, section[1] + headway)
    return departure, arrival


def evaluate_overtake(ahead, behind, loop_tracks, clearance, headway, section=(None, None)):
    """evaluateOvertake: None, or the decision as a dict."""
    if not (loop_tracks > 0 and ahead["canWait"] and outranks(behind["tier"], ahead["tier"]) and ahead["id"] != behind["id"]):
        return None
    following = depart(ahead, section, headway)
    behind_following = depart(behind, following, headway)
    behind_first = depart(behind, section, headway)
    if not behind_first[1] < behind_following[1]:
        return None
    held = dict(ahead)
    held["ready"] = max(ahead["ready"], behind_first[0] + clearance)
    held_after = depart(held, behind_first, headway)
    return {
        "held": ahead["id"],
        "overtaking": behind["id"],
        "overtakingDeparture": behind_first[0],
        "overtakingArrival": behind_first[1],
        "heldEarliest": held["ready"],
        "heldExtra": held_after[0] - following[0],
        "saved": behind_following[1] - behind_first[1],
        "planned": behind["schedDep"] < ahead["schedDep"],
    }


def _state(train, position, ready):
    call, nxt = train["calls"][position], train["calls"][position + 1]
    return {
        "id": train["id"],
        "tier": train["tier"],
        "ready": ready,
        "schedDep": call["dep"],
        "canWait": call.get("stops", True),
        "minRun": nxt["arr"] - call["dep"] - call.get("allow", 0),
        "arrNext": nxt["arr"],
    }


def simulate(stations, trains, delays, headway, clearance):
    """run(stations:trains:initialDelays:...), on inputs already checked.

    stations: [{"id", "region", "loop": tracks (0 for none), "dwell",
    "sectionHeadway": None or s, "portal": None or id}]; trains: [{"id",
    "tier", "calls": [{"station", "arr", "dep", "stops", "allow"}],
    "turnaround": None or (scheduled, minimum)}]; delays: [(train, station,
    seconds)].
    """
    index_of = {s["id"]: i for i, s in enumerate(stations)}
    first = [index_of[t["calls"][0]["station"]] for t in trains]
    extra = [[0] * len(t["calls"]) for t in trains]
    by_id = {t["id"]: i for i, t in enumerate(trains)}
    for train_id, station_id, seconds in delays:
        t = by_id[train_id]
        position = [c["station"] for c in trains[t]["calls"]].index(station_id)
        extra[t][position] += seconds
    arrivals = [[None] * len(t["calls"]) for t in trains]
    departures = [[None] * len(t["calls"]) for t in trains]
    overtakes = []
    coming_in = []
    for index, station in enumerate(stations):
        waiting = []
        for t in coming_in:
            position = index - first[t]
            if position + 1 >= len(trains[t]["calls"]) or arrivals[t][position] is None:
                continue
            call = trains[t]["calls"][position]
            arrival = arrivals[t][position]
            dwell = min(station.get("dwell", 0), call["dep"] - call["arr"]) if call.get("stops", True) else 0
            ready = max(call["dep"], arrival + dwell) + extra[t][position]
            waiting.append({"train": t, "key": arrival, "starts": False, "state": _state(trains[t], position, ready)})
        for t, f in enumerate(first):
            if f == index:
                ready = trains[t]["calls"][0]["dep"] + extra[t][0]
                waiting.append({"train": t, "key": ready, "starts": True, "state": _state(trains[t], 0, ready)})
        waiting.sort(key=lambda w: (w["key"], w["starts"], w["state"]["id"]))
        hw = max(headway, station.get("sectionHeadway") or 0)
        section = (None, None)
        going_out = []
        while waiting:
            head = waiting[0]
            decision = None
            if len(waiting) >= 2:
                decision = evaluate_overtake(head["state"], waiting[1]["state"], station.get("loop", 0), clearance, hw, section)
            if decision is not None:
                passing = waiting[1]["train"]
                position = index - first[passing]
                departures[passing][position] = decision["overtakingDeparture"]
                arrivals[passing][position + 1] = decision["overtakingArrival"]
                section = (decision["overtakingDeparture"], decision["overtakingArrival"])
                going_out.append(passing)
                head["state"]["ready"] = decision["heldEarliest"]
                del waiting[1]
                decision["station"] = station["id"]
                overtakes.append(decision)
                continue
            leaving = depart(head["state"], section, hw)
            position = index - first[head["train"]]
            departures[head["train"]][position] = leaving[0]
            arrivals[head["train"]][position + 1] = leaving[1]
            section = leaving
            going_out.append(head["train"])
            del waiting[0]
        coming_in = going_out

    outcomes = []
    for t, train in enumerate(trains):
        records = []
        n = len(train["calls"])
        for position, call in enumerate(train["calls"]):
            came = None if position == 0 else arrivals[t][position]
            left = None if position + 1 == n else departures[t][position]
            arr_delay = 0 if came is None else came - call["arr"]
            dep_delay = 0 if left is None else left - call["dep"]
            records.append({
                "station": call["station"], "arr": came, "dep": left, "arrDelay": arr_delay, "depDelay": dep_delay,
                "delay": arr_delay if left is None else dep_delay,
            })
        worst = max(max(r["arrDelay"], r["depDelay"]) for r in records)
        terminal = records[-1]["arrDelay"]
        recovery = None
        late = [i for i, r in enumerate(records) if r["arrDelay"] > 0 or r["delay"] > 0]
        if late:
            last_late = late[-1]
            if records[last_late]["delay"] == 0:
                recovery = last_late
            elif last_late + 1 < n:
                recovery = last_late + 1
        turn = None
        if train.get("turnaround") is not None:
            turn = turnaround(terminal, *train["turnaround"])
        outcomes.append({
            "id": train["id"], "records": records, "worst": worst, "terminal": terminal,
            "recovery": None if recovery is None else records[recovery]["station"],
            "recoveredAt": None if recovery is None else (
                records[recovery]["dep"] if records[recovery]["dep"] is not None else records[recovery]["arr"]),
            "turnaround": turn,
        })
    outcomes.sort(key=lambda o: (trains[by_id[o["id"]]]["calls"][0]["dep"], o["id"]))

    snapshots = []
    for index, station in enumerate(stations):
        if station.get("portal") is None or index + 1 >= len(stations):
            continue
        crossing = []
        for t, train in enumerate(trains):
            position = index - first[t]
            if position < 0 or position + 1 >= len(train["calls"]):
                continue
            left, came = departures[t][position], arrivals[t][position + 1]
            sched_dep, sched_arr = train["calls"][position]["dep"], train["calls"][position + 1]["arr"]
            actual = left + (came - left) // 2
            scheduled = sched_dep + (sched_arr - sched_dep) // 2
            crossing.append({
                "portal": station["portal"], "from": station["region"], "to": stations[index + 1]["region"],
                "train": train["id"], "crossing": actual, "delay": actual - scheduled,
            })
        crossing.sort(key=lambda c: (c["crossing"], c["train"]))
        snapshots += crossing

    summary = {
        "maximumDelaySeconds": max([o["worst"] for o in outcomes], default=0),
        "affectedTrainCount": sum(1 for o in outcomes if o["worst"] > 0),
        "unrecoveredTrainCount": sum(1 for o in outcomes if o["terminal"] > 0),
        "totalTerminalDelaySeconds": sum(o["terminal"] for o in outcomes),
        "totalAbsorbedSeconds": sum(o["turnaround"][0] for o in outcomes if o["turnaround"]),
        "totalPropagatedReturnDelaySeconds": sum(o["turnaround"][1] for o in outcomes if o["turnaround"]),
        "crossRegionSpilloverSeconds": sum(s["delay"] for s in snapshots),
        "unplannedOvertakeCount": sum(1 for o in overtakes if not o["planned"]),
    }
    return {"trains": outcomes, "overtakes": overtakes, "snapshots": snapshots, "summary": summary}


def runs_on_time(stations, trains, headway, clearance):
    report = simulate(stations, trains, [], headway, clearance)
    return all(r["arrDelay"] == 0 and r["depDelay"] == 0 for o in report["trains"] for r in o["records"])


# ------------------------------------------------------------ the fixtures
# The five-region line of the Swift tests (MultiRegionDelayRecoveryTests),
# kept the same here so the two agree.

def corridor():
    def s(sid, region, loop, dwell=30, portal=None):
        return {"id": sid, "region": region, "loop": loop, "dwell": dwell, "sectionHeadway": None, "portal": portal}
    return [
        s("tokyo", "jp-tokyo", 0),
        s("atami", "jp-tokyo", 0, portal="portal-tokaido-east"),
        s("hamamatsu", "jp-nagoya", 2),
        s("nagoya", "jp-nagoya", 0, portal="portal-tokaido-central"),
        s("maibara", "jp-kansai", 2),
        s("shin-kobe", "jp-kansai", 0, portal="portal-sanyo-kansai"),
        s("himeji", "jp-sanyo", 2),
        s("okayama", "jp-sanyo", 0),
        s("fukuyama", "jp-sanyo", 2),
        s("hiroshima", "jp-sanyo", 0, portal="portal-kanmon"),
        s("hakata", "fukuoka", 0),
    ]


def call(station, arr, dep, allow, stops=True):
    return {"station": station, "arr": arr, "dep": dep, "stops": stops, "allow": allow}


def five_region_trains():
    """Tokyo 06:00 to Hakata: a Kodama calling everywhere, two Nozomi and a
    Hikari. The Kodama waits at Hamamatsu for Nozomi 1 and Hikari 501 and at
    Himeji for Nozomi 3 (planned overtakes); every other pair keeps the
    headway. Recovery time 60 s a section for the Kodama, 30 s for the
    others; a minimum stop of 30 s everywhere."""
    def fast(start, stops):
        names = ["tokyo", "atami", "hamamatsu", "nagoya", "maibara", "shin-kobe", "himeji", "okayama", "fukuyama", "hiroshima", "hakata"]
        runs = [2400, 2100, 1200, 1200, 1500, 900, 900, 900, 1200, 3000]
        calls = [call("tokyo", start, start, 30)]
        t = start
        for i, run in enumerate(runs):
            t += run
            name = names[i + 1]
            if name == "hakata":
                calls.append(call(name, t, t, 0))
            elif name in stops:
                calls.append(call(name, t, t + 60, 30))
                t += 60
            else:
                calls.append(call(name, t, t, 30, stops=False))
        return calls
    nozomi_stops = {"nagoya", "shin-kobe", "okayama", "hiroshima"}
    kodama = [
        call("tokyo", 21600, 21600, 60),
        call("atami", 24300, 24360, 60),
        call("hamamatsu", 26760, 27480, 60),
        call("nagoya", 28980, 29040, 60),
        call("maibara", 30540, 30600, 60),
        call("shin-kobe", 32400, 32460, 60),
        call("himeji", 33660, 34200, 60),
        call("okayama", 35400, 35460, 60),
        call("fukuyama", 36660, 36720, 60),
        call("hiroshima", 38220, 38280, 60),
        call("hakata", 41880, 41880, 0),
    ]
    return [
        {"id": "kodama-701", "tier": "shinkansenLocal", "calls": kodama, "turnaround": (1200, 720)},
        {"id": "nozomi-1", "tier": "shinkansenSuperExpress", "calls": fast(22500, nozomi_stops), "turnaround": (900, 720)},
        {"id": "hikari-501", "tier": "shinkansenExpress", "calls": fast(22800, nozomi_stops), "turnaround": None},
        {"id": "nozomi-3", "tier": "shinkansenSuperExpress", "calls": fast(24600, nozomi_stops), "turnaround": None},
    ]


SCENARIO_A = [("kodama-701", "tokyo", 600)]
CASCADE_A = [
    ("kodama-701", 600, 0, "shin-kobe"),
    ("nozomi-1", 390, 30, None),
    ("hikari-501", 270, 0, "fukuyama"),
    ("nozomi-3", 0, 0, None),
]


# --------------------------------------------------------- the 20 cases


def selftest_cases():
    """20 boundary cases with known answers."""
    cases = []
    # 1-6: turnaround (arrival delay, scheduled, minimum) -> (absorbed, propagated)
    for args, want in [
        ((0, 900, 720), (0, 0)),
        ((120, 900, 720), (120, 0)),
        ((180, 900, 720), (180, 0)),
        ((600, 900, 720), (180, 420)),
        ((-90, 900, 720), (0, 0)),
        ((300, 600, 720), (0, 300)),
    ]:
        cases.append(("turnaround %s" % (args,), turnaround(*args), want))

    def st(tid, tier, ready, sched, wait, run, arr_next):
        return {"id": tid, "tier": tier, "ready": ready, "schedDep": sched, "canWait": wait, "minRun": run, "arrNext": arr_next}

    kodama = st("kodama", "shinkansenLocal", 1000, 1000, True, 600, 1600)
    nozomi = st("nozomi", "shinkansenSuperExpress", 1100, 1100, False, 300, 1400)
    # 7: Hamamatsu, nozomi 100 s behind a kodama: held, kodama leaves 60 s
    # after nozomi, nozomi saves 380 s (1780 - 1400).
    d = evaluate_overtake(kodama, nozomi, 2, 60, 180)
    cases.append(("overtake at a loop", d and (d["overtakingDeparture"], d["heldEarliest"], d["heldExtra"], d["saved"], d["planned"]),
                  (1100, 1160, 280, 380, False)))
    # 8: the same pair where there is no loop: never.
    cases.append(("no overtake without a loop", evaluate_overtake(kodama, nozomi, 0, 60, 180), None))
    # 9: same tier: never.
    hikari_a = dict(kodama, tier="shinkansenExpress", id="a")
    hikari_b = dict(nozomi, tier="shinkansenExpress", id="b")
    cases.append(("no overtake of the same tier", evaluate_overtake(hikari_a, hikari_b, 2, 60, 180), None))
    # 10: lower tier never passes a higher one.
    cases.append(("no overtake by a lower tier", evaluate_overtake(dict(nozomi, canWait=True), dict(kodama, ready=1100), 2, 60, 180), None))
    # 11: a passing (non-stopping) train is never held.
    cases.append(("no hold of a passing train", evaluate_overtake(dict(kodama, canWait=False), nozomi, 2, 60, 180), None))
    # 12: nozomi an hour behind does not catch up: no overtake.
    cases.append(("no overtake when it would not catch up",
                  evaluate_overtake(kodama, dict(nozomi, ready=4700, schedDep=4700, arrNext=5000), 2, 60, 180), None))
    # 13: a clearance longer than the headway decides when the held train goes.
    d = evaluate_overtake(kodama, nozomi, 1, 300, 180)
    cases.append(("clearance longer than the headway", d and (d["heldEarliest"], d["heldExtra"]), (1400, 400)))

    stations = corridor()
    trains = five_region_trains()
    # 14: the line runs on time with no delay.
    on_time = simulate(stations, trains, [], 180, 60)
    cases.append(("no delay gives no delay", (on_time["summary"]["totalTerminalDelaySeconds"], on_time["summary"]["maximumDelaySeconds"],
                                              on_time["summary"]["affectedTrainCount"]), (0, 0, 0)))
    # 15: and only the planned overtakes happen.
    cases.append(("only planned overtakes", [(o["station"], o["overtaking"], o["planned"]) for o in on_time["overtakes"]],
                  [("hamamatsu", "nozomi-1", True), ("hamamatsu", "hikari-501", True), ("himeji", "nozomi-3", True)]))
    # 16: scenario A (the Kodama 600 s late out of Tokyo), train by train.
    late = simulate(stations, trains, SCENARIO_A, 180, 60)
    cases.append(("scenario A", [(o["id"], o["worst"], o["terminal"], o["recovery"]) for o in late["trains"]], CASCADE_A))
    # 17: no recovery time and no stop to shorten: still late at the end.
    stiff = [dict(st, dwell=3600) for st in stations]
    kodama = dict(trains[0], calls=[dict(c, allow=0) for c in trains[0]["calls"]])
    stuck = simulate(stiff, [kodama], SCENARIO_A, 180, 60)
    cases.append(("no slack, no recovery", (stuck["trains"][0]["terminal"], stuck["trains"][0]["recovery"]), (600, None)))
    # 18: four portals crossed, in the line's order.
    portals = []
    for snapshot in late["snapshots"]:
        if snapshot["portal"] not in portals:
            portals.append(snapshot["portal"])
    cases.append(("four portals", (portals, len(late["snapshots"])),
                  (["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"], 16)))
    # 19: scenario D: Nozomi 3 follows the Kodama out of Shin-Kobe (no loop)
    # and passes it only at Himeji.
    held = simulate(stations, trains, [("kodama-701", "shin-kobe", 1800)], 180, 60)
    nozomi3 = [o for o in held["trains"] if o["id"] == "nozomi-3"][0]
    shin_kobe = [r for r in nozomi3["records"] if r["station"] == "shin-kobe"][0]
    cases.append(("no overtake without a loop, scenario D", ([o["station"] for o in held["overtakes"]], shin_kobe["depDelay"]),
                  (["hamamatsu", "hamamatsu", "himeji"], 1320)))
    # 20: the order the trains are listed in changes nothing.
    both = SCENARIO_A + [("nozomi-1", "nagoya", 300)]
    cases.append(("the trains' order changes nothing",
                  simulate(stations, list(reversed(trains)), list(reversed(both)), 180, 60) == simulate(stations, trains, both, 180, 60), True))
    return cases


def invariants(report):
    problems = []
    for o in report["trains"]:
        for r in o["records"]:
            if r["arrDelay"] < 0 or r["depDelay"] < 0:
                problems.append("negative delay: %s at %s" % (o["id"], r["station"]))
        if o["turnaround"] is not None and min(o["turnaround"]) < 0:
            problems.append("negative turnaround: %s" % o["id"])
    for s in report["snapshots"]:
        if s["delay"] < 0:
            problems.append("negative portal delay: %s" % s["train"])
    return problems


# ------------------------------------------------------- the static checks


def strip_comments(source):
    source = re.sub(r"/\*.*?\*/", "", source, flags=re.S)
    return "\n".join(re.sub(r"//.*", "", line) for line in source.splitlines())


def static_problems(spec_source, engine_source):
    problems = []
    for name, source in (("spec", spec_source), ("engine", engine_source)):
        code = strip_comments(source)
        for word in ("Double", "Float", "CGFloat", "TimeInterval", "Float32", "Float64"):
            if re.search(r"\b%s\b" % word, code):
                problems.append("%s: floating point type %s" % (name, word))
        if re.search(r"(?<![\w.])\d+\.\d+(?![\w.])", re.sub(r'"[^"\n]*"', '""', code)):
            problems.append("%s: a decimal literal" % name)
        if re.search(r"^\s*import\s", code, flags=re.M):
            problems.append("%s: an import (GameCore imports nothing)" % name)
    match = re.search(r"enum DispatchPriorityTier\b[^{]*\{(.*?)\n    public var rank", strip_comments(spec_source), flags=re.S)
    if not match:
        problems.append("spec: DispatchPriorityTier or its rank is missing")
    else:
        cases = re.findall(r"^\s*case (\w+)\s*$", match.group(1), flags=re.M)
        if cases != TIERS:
            problems.append("spec: DispatchPriorityTier's tiers are %s, not the seven in order" % cases)
    for tier, rank in RANK.items():
        if not re.search(r"case \.%s: %d\b" % (tier, rank), spec_source):
            problems.append("spec: %s is not ranked %d" % (tier, rank))
    if not re.search(r"rank < other\.rank", spec_source):
        problems.append("spec: outranks is not strict (rank < other.rank)")
    for name, value in DEFAULTS.items():
        if not re.search(r"static let %s: Int64 = %d\b" % (name, value), spec_source):
            problems.append("spec: %s is not %d" % (name, value))
    engine = strip_comments(engine_source)
    for pattern, what in [
        (r"passingCapability\.allowsOvertake,\s*ahead\.canWaitHere,\s*behind\.tier\.outranks\(ahead\.tier\)", "the overtake guard (loop, a train that calls, a strictly higher tier)"),
        (r"let delay = max\(0, arrivalDelaySeconds\)", "the turnaround's delay clamped at zero"),
        (r"let absorbed = min\(delay, slack\)", "the turnaround's absorbed = min(delay, slack)"),
        (r"propagatedReturnDelaySeconds: delay - absorbed", "the turnaround's propagated = delay - absorbed"),
        (r"public static func computeTurnaroundRecovery\(arrivalDelaySeconds: Int64, policy: TurnaroundPolicy\)", "computeTurnaroundRecovery(arrivalDelaySeconds:policy:)"),
        (r"public static func evaluateOvertake\(\s*ahead: DispatchTrainState, behind: DispatchTrainState, at station: CorridorDispatchStation,\s*clearanceSeconds:", "evaluateOvertake(ahead:behind:at:clearanceSeconds:...)"),
        (r"public static func simulateCorridorCascade\(\s*stations: \[CorridorDispatchStation\], trains: \[ScheduledTrainLeg\], initialDelays: \[DelayInjection\],\s*minHeadwaySeconds: Int64[^,]*,\s*overtakeClearanceSeconds:", "simulateCorridorCascade(stations:trains:initialDelays:minHeadwaySeconds:overtakeClearanceSeconds:...)"),
        (r"public static func validateInputs\(", "validateInputs(...)"),
    ]:
        if not re.search(pattern, engine):
            problems.append("engine: %s is missing" % what)
    if "max(0, scheduledTurnaroundSeconds - minTurnaroundSeconds)" not in spec_source:
        problems.append("spec: the turnaround slack is not max(0, scheduled - minimum)")
    return problems


TURNAROUND_ROW = re.compile(
    r"TurnaroundRow\(arrival: (-?\d+), scheduled: (\d+), minimum: (\d+), absorbed: (\d+), propagated: (\d+)\)")
OVERTAKE_ROW = re.compile(
    r"OvertakeRow\(aheadReady: (\d+), behindReady: (\d+), aheadRun: (\d+), behindRun: (\d+), clearance: (\d+), headway: (\d+), "
    r"held: (\d+), extra: (\d+), saved: (\d+)\)")


def table_problems(test_source):
    """Every row of the Swift tests' tables against the model."""
    problems = []
    turn_rows = TURNAROUND_ROW.findall(test_source)
    take_rows = OVERTAKE_ROW.findall(test_source)
    if len(turn_rows) < 5:
        problems.append("tests: %d turnaround rows, fewer than 5" % len(turn_rows))
    if len(take_rows) < 3:
        problems.append("tests: %d overtake rows, fewer than 3" % len(take_rows))
    for row in turn_rows:
        arrival, scheduled, minimum, absorbed, propagated = map(int, row)
        got = turnaround(arrival, scheduled, minimum)
        if got != (absorbed, propagated):
            problems.append("tests: turnaround %s gives %s, the table says %s" % (row[:3], got, (absorbed, propagated)))
    for row in take_rows:
        a_ready, b_ready, a_run, b_run, clearance, headway, held, extra, saved = map(int, row)
        ahead = {"id": "slow", "tier": "shinkansenLocal", "ready": a_ready, "schedDep": a_ready, "canWait": True,
                 "minRun": a_run, "arrNext": a_ready + a_run}
        behind = {"id": "fast", "tier": "shinkansenSuperExpress", "ready": b_ready, "schedDep": b_ready, "canWait": False,
                  "minRun": b_run, "arrNext": b_ready + b_run}
        d = evaluate_overtake(ahead, behind, 2, clearance, headway)
        got = None if d is None else (d["heldEarliest"], d["heldExtra"], d["saved"])
        if got != (held, extra, saved):
            problems.append("tests: overtake %s gives %s, the table says %s" % (row[:6], got, (held, extra, saved)))
    return problems


def read(relative):
    with open(os.path.join(ROOT, relative), encoding="utf-8") as handle:
        return handle.read()


CALL_ROW = re.compile(r'(stop|pass)\("([\w-]+)", (\d+)(?:, (\d+))?, allow: (\d+)\)')
CASCADE_ROW = re.compile(r'CascadeRow\(train: "([\w-]+)", worst: (\d+), terminal: (\d+), recovery: (nil|"[\w-]+")\)')
SUMMARY_A = re.compile(r"expectedSummaryA = DelayCascadeReport\.Summary\((.*?)\)", re.S)


def fixture_problems(test_source):
    """The Swift tests' timetable, scenario A's rows and summary against
    this model's."""
    problems = []
    swift_calls = []
    for kind, station, first, second, allow in CALL_ROW.findall(test_source):
        arrival = int(first)
        departure = int(second) if kind == "stop" else arrival
        swift_calls.append((station, arrival, departure, kind == "stop", int(allow)))
    model_calls = [(c["station"], c["arr"], c["dep"], c["stops"], c["allow"]) for t in five_region_trains() for c in t["calls"]]
    if swift_calls != model_calls:
        problems.append("tests: the fixture's %d calls are not the model's %d" % (len(swift_calls), len(model_calls)))
    rows = [(train, int(worst), int(terminal), None if recovery == "nil" else recovery.strip('"'))
            for train, worst, terminal, recovery in CASCADE_ROW.findall(test_source)]
    if rows != CASCADE_A:
        problems.append("tests: scenario A's rows %s are not the model's %s" % (rows, CASCADE_A))
    report = simulate(corridor(), five_region_trains(), SCENARIO_A, 180, 60)
    got = [(o["id"], o["worst"], o["terminal"], o["recovery"]) for o in report["trains"]]
    if got != CASCADE_A:
        problems.append("model: scenario A gives %s" % got)
    match = SUMMARY_A.search(test_source)
    if not match:
        problems.append("tests: expectedSummaryA is missing")
    else:
        fields = {k: int(v) for k, v in re.findall(r"(\w+): (\d+)", match.group(1))}
        if fields != report["summary"]:
            problems.append("tests: expectedSummaryA %s is not the model's %s" % (fields, report["summary"]))
    return problems


def check():
    test_source = read(TESTS)
    problems = static_problems(read(SPEC), read(ENGINE)) + table_problems(test_source) + fixture_problems(test_source)
    if not runs_on_time(corridor(), five_region_trains(), 180, 60):
        problems.append("model: the five-region fixture does not run on time")
    for problem in problems:
        print("- " + problem)
    print("delay_recovery_audit: %s" % ("%d problem(s)" % len(problems) if problems else "OK"))
    return 1 if problems else 0


def selftest():
    failures = []
    cases = selftest_cases()
    if len(cases) != 20:
        failures.append("%d cases, not 20" % len(cases))
    for name, got, want in cases:
        if got != want:
            failures.append("%s: got %r, want %r" % (name, got, want))
    stations = corridor()
    trains = five_region_trains()
    names = [st["id"] for st in stations[:-1]]
    for train_id in ("kodama-701", "nozomi-1"):
        for station_id in names:
            for delay in (0, 1, 59, 60, 179, 180, 600, 1800, 7200):
                delays = [(train_id, station_id, delay)] if delay else []
                first = simulate(stations, trains, delays, 180, 60)
                if simulate(stations, trains, delays, 180, 60) != first:
                    failures.append("%s %s %d: two runs differ" % (train_id, station_id, delay))
                failures += ["%s %s %d: %s" % (train_id, station_id, delay, p) for p in invariants(first)]
                loops = {st["id"] for st in stations if st["loop"] > 0}
                if any(o["station"] not in loops for o in first["overtakes"]):
                    failures.append("%s %s %d: an overtake without a loop" % (train_id, station_id, delay))
                if delay == 0 and first["summary"]["totalTerminalDelaySeconds"] != 0:
                    failures.append("no delay gave a delay")
    good_spec = 'enum DispatchPriorityTier: String {\n' + "".join("    case %s\n" % t for t in TIERS) + "    public var rank: Int {\n"
    good_spec += "".join("        case .%s: %d\n" % (t, r) for t, r in RANK.items())
    good_spec += "rank < other.rank\nmax(0, scheduledTurnaroundSeconds - minTurnaroundSeconds)\n"
    good_spec += "".join("public static let %s: Int64 = %d\n" % kv for kv in DEFAULTS.items())
    good_engine = read(ENGINE)
    if static_problems(good_spec, good_engine):
        failures.append("the static checks reject a good file: %s" % static_problems(good_spec, good_engine))
    for planted, expected in [
        (good_spec + "let x: Double = 1\n", "Double"),
        (good_spec + "let y = 0.5\n", "decimal literal"),
        (good_spec + "import Foundation\n", "import"),
        (good_spec.replace("    case deadhead\n", ""), "seven in order"),
        (good_spec.replace("rank < other.rank", "rank <= other.rank"), "not strict"),
        (good_spec.replace("= 180\n", "= 200\n", 1), "is not 180"),
    ]:
        found = static_problems(planted, good_engine)
        if not any(expected in p for p in found):
            failures.append("a planted %r was not caught: %s" % (expected, found))
    if static_problems(good_spec + "// a Double in a comment\n", good_engine):
        failures.append("a Double in a comment was taken for code")
    bad_rows = "TurnaroundRow(arrival: 600, scheduled: 900, minimum: 720, absorbed: 600, propagated: 0)"
    if not table_problems(bad_rows):
        failures.append("a wrong turnaround row was not caught")
    for failure in failures:
        print("- " + failure)
    print("delay_recovery_audit selftest: %s (%d cases)" % ("FAILED" if failures else "OK", len(cases)))
    return 1 if failures else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--check", action="store_true", help="audit the Swift files; exit 1 on a problem")
    parser.add_argument("--selftest", action="store_true", help="run the model's 20 cases and the checks' own tests")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    return check()


if __name__ == "__main__":
    sys.exit(main())
