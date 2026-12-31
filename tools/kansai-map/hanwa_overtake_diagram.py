"""Decision 2416: a day's timetable of the Hanwa Line and the Haruka on one
pair of tracks between Tennoji and Hineno. `extract_kansai_runs.py` takes the
two lines' trips from here (`trips`, `positioning`) into the map pack;
`hanwa_overtake_plan.json` (`--write`) is what was found, to be read.

The Hanwa Line's trains call everywhere, four each half hour each way; the
Haruka comes twice an hour and catches four or five of them on the way.
The game stands a train aside for a faster one where its timetable already
has the pass (decisions 59 and 294), so the passes are put in the timetable:
each of the half hour's four trains leaves at its own second and stands
longer at one or two stations with a real passing loop. Every half hour is
the same, so four trains each way are all there is to find.

`find` looks for them, `conflicts` checks any timetable on its own (it knows
nothing of how `find` works), and the tests hold the two against each other.

    python3 -I tools/kansai-map/hanwa_overtake_diagram.py            # find, check, print
    python3 -I tools/kansai-map/hanwa_overtake_diagram.py --write
"""
import argparse
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))  # `extract_kansai_runs`, with python3 -I too
STAGED = HERE / "staged/jrwest/jrwest.json"
PLAN = HERE / "hanwa_overtake_plan.json"

HALF_HOUR, DAY = 1800, 86400
NORTH, SOUTH = "天王寺", "日根野"
# Stations with a passing loop between the two (Wikipedia, 阪和線, facts only).
LOOPS = ("鶴之丘", "杉本町", "上野芝", "鳳", "和泉府中", "東岸和田", "東貝塚", "熊取")
# Of them, those no train toward the airport is passed at. From Kumatori the
# two run on into Hineno on tracks of their own, and the game, which looks for
# a pass between two stations they run through on one, stood the train at
# Higashi-Kaizuka instead: the next train found that loop taken and ran on in
# the Haruka's way, which came to Hineno five minutes late all day.
NOT_SOUTH = ("熊取",)

# Seconds, read from the game's own rules or measured in it (decision 2416):
# in the loop this long before the Haruka passes, and out this long after;
# otherwise the Haruka is this far behind a train leaving, or ahead of one
# coming in.
STANDS_BEFORE, LEAVES_AFTER, BEHIND, AHEAD = 100, 50, 110, 70
# The game holds a train for a late one 300 s past its time at the most; a
# longer call than this is not planned.
LONGEST_CALL = 330
CLOSEST = 300  # between two Hanwa trains leaving the same end
FURTHEST = {"south": 600, "north": 800}
# The Haruka comes onto the line at Hineno from the airport's track, and the
# game keeps its way through for it from this long before: a train from
# Wakayama due there in those minutes stood outside, came after it, and was in
# the next one's way at Tennoji half an hour later, all day.
CLEAR_AT_HINENO = 330
# Toward the airport no Hanwa train leaves Tennoji this soon after the Haruka:
# a minute after it, it got out first when the Haruka stood a little longer,
# and that and every pass after it went wrong for the rest of the day.
CLEAR_AT_TENNOJI = 150
SAME_WAY = 150                # and between them at every station
STEP = 15                     # seconds between the departures tried
CALL = 25                     # an ordinary call (`extract_metro_runs.DWELL`)
# What the Haruka takes from Tennoji to Hineno. The pack's 1,212 s is the
# least on a track of its own; on the Hanwa Line's the train cannot keep it,
# and the game then plans no pass at all.
HARUKA_LEG = 1340
# Taken off the Hanwa Line's running times, one way, in proportion: of the
# 300 s they have to spare.
TRIM = 100
# Until `MORNING_UNTIL` only these run, by when they leave: the first of the
# day bring the trains out of the depot. Hineno Depot's real lead opens toward
# Hineno station only, so a train out of it turns round there first. Sent on
# from there toward Wakayama, empty or in service, it ran against the trains
# the other way: the shortest way on from the platform it comes in at is their
# track. So all nineteen of the depot's run from Hineno to Tennoji.
# Each comes out about seven minutes before it leaves, and the next follows
# five minutes after it has gone; past its own time, the line behind it is late
# all morning. So until all nineteen are out:
# - a half hour holds one train from Wakayama, then three of the depot's from
#   nine minutes after it (eight, the first), seven minutes apart. Sooner after it, the game
#   brought the depot's out first and kept that train outside;
# - the depot sends its first out only when the ends need what stands there. A
#   train an end does not want within two hours (one, under the simple rules)
#   goes in as soon as a siding is free, over the one way out: with the first
#   out at 04:41, one from Tennoji shut the depot for 20 minutes, and the simple
#   rules' second day had a gap of 47 minutes at 09:00. So the first leaves at
#   05:07, when all that still stands at either end is wanted within the hour.
# A time that is none of the half hour's four gets passes of its own, with
# `BEHIND` ahead of the Haruka at Hineno, not `CLEAR_AT_HINENO`: the first four
# from Wakayama then come to Tennoji seven minutes late, which at this hour
# makes no other train late. By day, twice an hour, it did, and the Haruka too.
MORNING_UNTIL = {"south": 7 * 3600, "north": 8 * 3600 + 15 * 60}
MORNING = {"south": ("05:07", "05:17", "05:22", "05:37", "05:52", "06:17", "06:22", "06:27", "06:37", "06:47", "06:52", "06:57"),
           "north": ("04:29", "04:59", "05:29", "05:59", "06:59", "07:23", "07:41", "07:46", "07:53", "08:06", "08:11")}
FROM_DEPOT = ("05:07", "05:12", "05:18", "05:23", "05:39", "05:46", "05:53", "06:09", "06:16", "06:23",
              "06:39", "06:46", "06:53", "07:09", "07:16", "07:23", "07:39", "07:46", "08:06")
# From `EVENING_FROM` on only these run, those of `THROUGH` all the way, those
# of `TO_DEPOT` as far as Hineno and into the depot, nineteen of them: every
# train ends the day where the next begins and none ever runs empty. The game
# sends a train into the depot from Wakayama when more wait there than leave
# within the hour, while the depot has a siding free, and does not count what
# the morning wants there: such a train took another's siding, and that one
# stood at Hineno all night in the airport line's way. So every train into
# Wakayama leaves it again until the depot is full, at `DEPOT_FULL`, and the
# four that stay come in after (`stays_out_of_order`). Found by a search over
# the half hour's trains for the most of them, a through train every fifty
# minutes at the least.
EVENING_FROM = 21 * 3600 + 30 * 60
DEPOT_FULL = 24 * 3600
THROUGH = {"south": ("21:47", "22:37", "23:07", "23:17", "23:22"), "north": ("21:36", "22:23", "22:41", "22:46", "22:53", "23:06")}
TO_DEPOT = {"south": ("21:37", "21:52", "21:57", "22:07", "22:17", "22:22", "22:27", "22:47", "22:52"),
            "north": ("21:41", "21:46", "21:53", "22:06", "22:11", "22:16", "22:36", "23:11", "23:16", "23:23")}
# Where the Haruka's six stand overnight. Not at Hineno: on shared tracks its
# platforms are the Hanwa Line's main tracks, and one standing there from
# midnight held sixteen trains on their way to the depot till morning. The
# two that stand at Tennoji and Osaka are on the platforms toward the
# airport, one each, the way they leave in the morning.
HARUKA_OVERNIGHT = {"京都": 2, "新大阪": 1, "大阪": 1, "天王寺": 1, "關西機場": 1}
HANWA_OVERNIGHT = {"天王寺": 5, "和歌山": 4, "日根野": 19}
OVERNIGHT = {"jrwest:R": HANWA_OVERNIGHT, "jrwest:HRK": HARUKA_OVERNIGHT}
# The empty runs that bring the Haruka's sets to where they start the day and
# take them back after it, (from, to, about when it leaves), each at the
# seconds of the half hour the others keep: minutes off them, the first of the
# day met the airport line's train. At night each leaves Kyoto before the next
# comes in: its two platforms held the day's spare and the one that had just
# come, the last stood outside, and the game freed it by sending a set of its
# own to the airport, then another back, against those standing for the night.
EMPTY = ((NORTH, "關西機場", 5 * 3600 + 15 * 60), ("大阪", "關西機場", 5 * 3600 + 37 * 60), ("新大阪", "京都", 5 * 3600 + 38 * 60),
         ("京都", NORTH, 22 * 3600 + 39 * 60), ("京都", "大阪", 23 * 3600 + 9 * 60), ("關西機場", "新大阪", 23 * 3600 + 23 * 60))

# Where the Haruka is on the way, in thousandths of the time from Tennoji to
# Hineno, as the game's own train passes (measured, decision 2416).
PASSES = {
    "south": {"天王寺": 0, "美章園": 71, "南田邊": 110, "鶴之丘": 134, "長居": 159, "我孫子町": 187, "杉本町": 218,
              "淺香": 239, "堺市": 264, "三國丘": 303, "百舌鳥": 326, "上野芝": 362, "津久野": 396, "鳳": 434,
              "富木": 465, "北信太": 509, "信太山": 547, "和泉府中": 587, "久米田": 666, "下松": 699,
              "東岸和田": 734, "東貝塚": 790, "和泉橋本": 856, "東佐野": 896, "熊取": 932, "日根野": 1000},
    "north": {"日根野": 0, "熊取": 78, "東佐野": 114, "和泉橋本": 153, "東貝塚": 218, "東岸和田": 275, "下松": 310,
              "久米田": 343, "和泉府中": 420, "信太山": 459, "北信太": 497, "富木": 541, "鳳": 571, "津久野": 608,
              "上野芝": 642, "百舌鳥": 677, "三國丘": 700, "堺市": 739, "淺香": 763, "杉本町": 784,
              "我孫子町": 814, "長居": 842, "鶴之丘": 867, "南田邊": 890, "美章園": 930, "天王寺": 1000},
}


def lines():
    """The two lines as their headways alone lay them out (`SERVICE` in
    `extract_kansai_runs.py`): stops, and each run's calls."""
    import extract_kansai_runs as kansai

    network = {line["id"]: line for line in json.loads(STAGED.read_text(encoding="utf-8"))["lines"]}
    out = []
    for name in ("R", "HRK"):
        line = network[name]
        stops = [s["name"] for s in line["stations"]]
        runs = []
        for trip in kansai.day_trips(line, kansai.SERVICE[f"jrwest:{name}"]):
            calls = [[stops[i], at - CALL, at] for i, at in zip(trip[::2], trip[1::2])]
            calls[0][1], calls[-1][2] = calls[0][2], calls[-1][2]
            calls[-1][1] = calls[-1][2]
            runs.append({"calls": calls})
        out.append({"stops": stops, "runs": runs})
    return tuple(out)


def hanwa_way(line, way):
    """One train's calls, [station, arrival, departure] from its start, the
    running times trimmed."""
    start = NORTH if way == "south" else line["stops"][-1]
    run = next(r for r in line["runs"] if r["calls"][0][0] == start and len(r["calls"]) == len(line["stops"]))
    calls = run["calls"]
    running = [b[1] - a[2] for a, b in zip(calls, calls[1:])]
    out, gone, zero = [[calls[0][0], 0, 0]], 0, calls[0][2]
    for seconds, call in zip(running, calls[1:]):
        gone += seconds
        less = round(TRIM * gone / sum(running))
        out.append([call[0], call[1] - zero - less, call[2] - zero - less])
    return out


def haruka(line):
    """The Haruka's day with the shared stretch at `HARUKA_LEG`: the times on
    the airport's side stay as they are, those on Kyoto's move. With its
    `EMPTY` runs."""
    def shifted(calls):
        at = {c[0]: c for c in calls}
        south = at[NORTH][1] < at[SOUTH][1]
        leg = at[SOUTH][1] - at[NORTH][2] if south else at[NORTH][1] - at[SOUTH][2]
        more = HARUKA_LEG - leg
        cut = [c[0] for c in calls].index(NORTH)
        if south:
            return [[s, a - more, d - more] if i <= cut else [s, a, d] for i, (s, a, d) in enumerate(calls)]
        return [[s, a + more, d + more] if i >= cut else [s, a, d] for i, (s, a, d) in enumerate(calls)]

    out = [shifted(run["calls"]) for run in line["runs"]]
    order = line["stops"].index
    for first, last, about in EMPTY:
        full = next(r for r in out if len(r) == len(line["stops"]) and (order(first) < order(last)) == (r[0][0] == line["stops"][0]))
        at = [c[0] for c in full]
        later = round((about - full[at.index(first)][2]) / HALF_HOUR) * HALF_HOUR
        calls = [[s, a + later, d + later] for s, a, d in full[at.index(first):at.index(last) + 1]]
        calls[0][1], calls[-1][2] = calls[0][2], calls[-1][1]
        out.append(calls)
    return sorted(out, key=lambda c: (c[0][2], c[0][0]))


def haruka_passes(runs, way):
    """Second of the half hour the Haruka is at each shared station."""
    order = (NORTH, SOUTH) if way == "south" else (SOUTH, NORTH)
    for calls in runs:
        names = [c[0] for c in calls]
        if NORTH in names and SOUTH in names and (names.index(NORTH) < names.index(SOUTH)) == (way == "south"):
            leaves = calls[names.index(order[0])][2] % HALF_HOUR
            return {s: leaves + PASSES[way][s] * HARUKA_LEG / 1000 for s in PASSES[way]}
    raise ValueError(f"no Haruka goes {way}")


def one_train(calls, passes, start, stands=25, before_haruka=CLEAR_AT_HINENO):
    """The least extra seconds a train leaving at `start` stands at the loops
    to keep clear of every Haruka: (seconds, {station: seconds}), or None."""
    best = None
    names = [c[0] for c in calls]
    slots = [HALF_HOUR * n for n in range(-6, 8)]

    def clear(station, arrival, departure, besides=None):
        stay = stands if station == SOUTH else 0
        behind = before_haruka if station == SOUTH and names[0] != NORTH else BEHIND
        return all(n == besides or passes[station] + n >= departure + behind or passes[station] + n + stay + AHEAD <= arrival
                   for n in slots)

    def go(k, late, extra):
        nonlocal best
        if best and late >= best[0]:
            return
        if k == len(calls):
            best = (late, dict(extra))
            return
        station, arrival, departure = names[k], start + calls[k][1] + late, start + calls[k][2] + late
        if station not in passes or station == NORTH:
            return go(k + 1, late, extra)
        before = names[k - 1] if k else None
        if before in passes and before != NORTH:
            left = start + calls[k - 1][2] + late
            if any((passes[before] + n < left) != (passes[station] + n < arrival) for n in slots):
                return  # passed between two stations
        if clear(station, arrival, departure):
            go(k + 1, late, extra)
        if station in LOOPS and not (names[0] == NORTH and station in NOT_SOUTH):
            n = next((n for n in slots if passes[station] + n >= arrival + STANDS_BEFORE), None)
            if n is not None:
                leaves = max(departure, passes[station] + n + LEAVES_AFTER)
                if leaves - arrival <= LONGEST_CALL and clear(station, arrival, leaves, besides=n):
                    go(k + 1, late + leaves - departure, extra + ((station, leaves - departure),))

    go(0, 0, ())
    return best


def with_extra(calls, start, extra):
    late, out = 0, []
    for station, arrival, departure in calls:
        a = start + arrival + late
        late += extra.get(station, 0)
        out.append([station, round(a), round(start + departure + late)])
    return out


def find(calls, passes, way):
    """The four trains of a half hour, [(start, {station: seconds})], whose
    longest wait and most uneven headway are the least."""
    leaves = passes[NORTH] if way == "south" else None
    found = {s: t for s in range(0, HALF_HOUR, STEP) if (leaves is None or BEHIND <= (leaves - s) % HALF_HOUR <= HALF_HOUR - CLEAR_AT_TENNOJI)
             and (t := one_train(calls, passes, s))}
    times = {s: with_extra(calls, s, found[s][1]) for s in found}

    def follows(a, b, later=0):
        return CLOSEST <= b + later - a <= FURTHEST[way] and all(
            y[1] + later - x[2] >= SAME_WAY for x, y in zip(times[a], times[b]))

    after = {a: [b for b in found if b > a and follows(a, b)] for a in found}
    best = None
    for a in (s for s in found if s < FURTHEST[way]):
        for b in after[a]:
            for c in after[b]:
                for d in after[c]:
                    if not follows(d, a, HALF_HOUR):
                        continue
                    four = (a, b, c, d)
                    gaps = [(four[(i + 1) % 4] - four[i]) % HALF_HOUR for i in range(4)]
                    score = (max(found[s][0] for s in four) + max(abs(g - 450) for g in gaps), four)
                    if best is None or score < best:
                        best = score
    if best is None:
        raise ValueError("no four trains of a half hour keep clear of the Haruka")
    return [(s, {k: round(v) for k, v in found[s][1].items()}) for s in best[1]]


def clock(second):
    second = int(second)
    return f"{second // 3600:02d}:{second // 60 % 60:02d}"


def hanwa(line, plan, passes):
    """The Hanwa Line's day from the half hour's four trains each way."""
    out = []
    for way, four in plan.items():
        calls = hanwa_way(line, way)
        at = [c[0] for c in calls].index(SOUTH)
        slots = {clock(half + second): (half + second, extra)
                 for half in range(-3 * HALF_HOUR, DAY, HALF_HOUR) for second, extra in four}

        def leaving(time, calls):
            """A train at a time none of the four leaves."""
            start = int(time[:2]) * 3600 + int(time[3:]) * 60
            return with_extra(calls, start, dict(one_train(calls, passes[way], start % HALF_HOUR, before_haruka=BEHIND)[1]))

        for time in MORNING[way]:
            out.append(with_extra(calls, *slots[time]) if time in slots else leaving(time, calls))
        for time, (start, extra) in slots.items():
            run = with_extra(calls, start, extra)
            if start >= EVENING_FROM:
                if time in THROUGH[way]:
                    out.append(run)
                elif time in TO_DEPOT[way]:
                    out.append(run[:at + 1])
            elif start >= MORNING_UNTIL[way]:
                out.append(run)
        if way == "north":
            there = {clock(run[at][2]): run[at:] for run in (with_extra(calls, *slot) for slot in slots.values())}
            rest = [[s, a - calls[at][2], d - calls[at][2]] for s, a, d in calls[at:]]
            out += [there.get(time) or leaving(time, rest) for time in FROM_DEPOT]
    for calls in out:
        calls[0][1], calls[-1][2] = calls[0][2], calls[-1][1]
    return sorted(out, key=lambda c: (c[0][2], c[0][0]))


def stays_out_of_order(runs):
    """Every train in the evening that would wait at Wakayama for more than
    the runs leaving there within the hour while the depot still has a siding
    free, and every one into the depot after `DEPOT_FULL`."""
    end = runs_end(runs)
    leaves = sorted(r[0][2] for r in runs if r[0][0] == end)
    comes = sorted(r[-1][1] for r in runs if r[-1][0] == end)
    found = [("depot", r[-1][1]) for r in runs if r[-1][0] == SOUTH and r[-1][1] > DEPOT_FULL]
    for at in comes:
        if EVENING_FROM <= at < DEPOT_FULL + 5 * 60:
            stands = HANWA_OVERNIGHT[end] + sum(c <= at for c in comes) - sum(d <= at for d in leaves)
            if stands > sum(at < d <= at + 3600 for d in leaves):
                found.append((end, at))
    return found


def runs_end(runs):
    """The line's far end, Wakayama."""
    return next(r[-1][0] for r in runs if r[0][0] == NORTH and r[-1][0] != SOUTH)


def heads(calls):
    """Which way a run goes."""
    names = [c[0] for c in calls]
    if SOUTH in names[1:]:
        return "south" if names[0] in PASSES["south"] else "north"
    return "north" if names[1] in PASSES["north"] else "south"


def conflicts(hanwa_runs, haruka_runs):
    """Every place a Haruka and a Hanwa train going the same way are too
    close, or change places where there is no loop or not enough time.
    Knows only the two timetables and the constants above."""
    found = []
    for fast in haruka_runs:
        names = [c[0] for c in fast]
        if NORTH not in names or SOUTH not in names:
            continue
        way = "south" if names.index(NORTH) < names.index(SOUTH) else "north"
        near, far = (NORTH, SOUTH) if way == "south" else (SOUTH, NORTH)
        leaves, comes = fast[names.index(near)][2], fast[names.index(far)][1]
        at = {s: leaves + p * (comes - leaves) / 1000 for s, p in PASSES[way].items()}
        for slow in hanwa_runs:
            if heads(slow) != way:
                continue
            ahead = None  # whether the Hanwa train left the last station first
            for station, arrival, departure in slow:
                if station not in at or station == NORTH:
                    continue
                here = at[station]
                gone = here + (25 if station == SOUTH else 0)
                if ahead is not None and ahead != (arrival < here):
                    found.append((station, round(here), "passed on the open line"))
                if arrival <= here and gone <= departure:
                    if station not in LOOPS:
                        found.append((station, round(here), "passed without a loop"))
                    elif here - arrival < STANDS_BEFORE - 1 or departure - gone < LEAVES_AFTER - 1:
                        found.append((station, round(here), "too short a stand"))
                elif here > arrival and here < departure + BEHIND - 1 or here <= arrival and gone > arrival - AHEAD + 1:
                    found.append((station, round(here), "too close"))
                ahead = departure <= here
    return found


def passed(hanwa_runs, haruka_runs):
    """How many Hanwa trains stand aside in a day, by station."""
    count = {}
    for fast in haruka_runs:
        names = [c[0] for c in fast]
        if NORTH not in names or SOUTH not in names:
            continue
        way = "south" if names.index(NORTH) < names.index(SOUTH) else "north"
        near, far = (NORTH, SOUTH) if way == "south" else (SOUTH, NORTH)
        leaves, comes = fast[names.index(near)][2], fast[names.index(far)][1]
        for slow in hanwa_runs:
            if heads(slow) == way:
                for station, arrival, departure in slow:
                    if station in LOOPS and arrival < leaves + PASSES[way][station] * (comes - leaves) / 1000 < departure:
                        count[station] = count.get(station, 0) + 1
    return count


def build():
    slow, fast = lines()
    fast_runs = haruka(fast)
    plan = {way: find(hanwa_way(slow, way), haruka_passes(fast_runs, way), way) for way in ("south", "north")}
    return plan, hanwa(slow, plan, {way: haruka_passes(fast_runs, way) for way in plan}), fast_runs


def is_empty(calls):
    return (calls[0][0], calls[-1][0]) in {(a, b) for a, b, _ in EMPTY}


def trips():
    """By line ID: the day's trips as `<system>_times.json` holds them (a
    station's index and the second it is left, and so on), and the longer
    calls among them (the trip's number, the station's index, seconds)."""
    slow, fast = lines()
    _, slow_runs, fast_runs = build()
    out = {}
    for key, line, runs in (("jrwest:R", slow, slow_runs), ("jrwest:HRK", fast, [r for r in fast_runs if not is_empty(r)])):
        index = {name: i for i, name in enumerate(line["stops"])}
        out[key] = ([[x for name, _, leaves in calls for x in (index[name], leaves)] for calls in runs],
                    [[n, index[name], leaves - comes] for n, calls in enumerate(runs) for name, comes, leaves in calls[1:-1] if leaves - comes != CALL])
    return out


def positioning():
    """The Haruka's `EMPTY` runs, each its calls."""
    return [calls for calls in build()[2] if is_empty(calls)]


def document(plan, slow_runs, fast_runs):
    return {
        "note": "Decision 2416, estimated times, not the operator's timetable; the runs are in the map pack.",
        "halfHour": {way: [{"leaves": s, "standsLonger": extra} for s, extra in four] for way, four in plan.items()},
        "harukaLeg": HARUKA_LEG, "trimmed": TRIM, 
        "morning": {"until": MORNING_UNTIL, "through": MORNING, "fromTheDepot": FROM_DEPOT},
        "evening": {"from": EVENING_FROM, "through": THROUGH, "toTheDepot": TO_DEPOT, "depotFull": DEPOT_FULL}, "overnight": OVERNIGHT,
        "runs": {"jrwest:R": len(slow_runs), "jrwest:HRK": len(fast_runs)},
        "standAside": dict(sorted(passed(slow_runs, fast_runs).items())),
    }


def text(doc):
    return json.dumps(doc, ensure_ascii=False, indent=1) + "\n"


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--write", action="store_true", help=f"write {PLAN.name}")
    options = parser.parse_args(arguments)
    plan, slow_runs, fast_runs = build()
    wrong = conflicts(slow_runs, fast_runs)
    if wrong:
        raise SystemExit(f"{len(wrong)} conflicts, the first {wrong[:3]}")
    if out := stays_out_of_order(slow_runs):
        raise SystemExit(f"trains the game would send into the depot early: {out}")
    doc = document(plan, slow_runs, fast_runs)
    print(text(doc), end="")
    if options.write:
        PLAN.write_text(text(doc), encoding="utf-8")


if __name__ == "__main__":
    main()
