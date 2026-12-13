#!/usr/bin/env python3
"""Offline JR-A connection and route trial (decision 1371). All times are JST seconds."""
import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
from math import ceil
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kansai_contracts as kc  # noqa: E402


HUBS = ("JR-A38", "JR-A46", "JR-A47", "JR-A49", "JR-A54", "JR-A61", "JR-A63")
PATHS = {"sameIsland": 60, "crossIsland": 180, "changeLevel": 240}
KINDS = ["section", "switch", "crossing", "face", "siding"]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def load_inputs():
    return tuple(kc.load("quad_jrwest_a" + suffix + ".json")
                 for suffix in ("", "_daytime_runs", "_connections"))


@dataclass(frozen=True)
class Lock:
    station: str
    kind: str
    key: str
    start: int
    end: int
    train: str

    @property
    def resource(self):
        return self.station, self.kind, self.key


def conflicts(locks):
    """All intersecting reservations, including ones nested in longer holds."""
    groups = defaultdict(list)
    for lock in locks:
        require(lock.start < lock.end, f"empty interval {lock}")
        groups[lock.resource].append(lock)
    for group in groups.values():
        active = []
        for b in sorted(group, key=lambda w: (w.start, w.end, w.train)):
            active = [a for a in active if a.end > b.start]
            for a in active:
                if a.train != b.train:
                    yield a, b
            active.append(b)


def check_face(station, call, run, morning):
    code, track = station["code"], call["trackKey"]
    require(track in station["trackKeys"] and track[1] == run["direction"], f"{code}: wrong track {track}")
    if call["faceID"] is None:
        require(call["arrSec"] == call["depSec"] and not track.endswith("_STOP")
                and call.get("publicNumber") is None, f"{code}: invalid pass")
        return
    face = next((f for f in station["faces"] if f["faceID"] == call["faceID"]), None)
    require(face and face["trackKey"] == track, f"{code}: mismatched face {track}")
    number = face["publicNumber"]
    require(number not in station.get("excludedPublicTracks", []) and call.get("publicNumber", number) == number,
            f"{code}: excluded or mismatched public track")
    require(0 < run["cars"] <= face["maxCars"] and call["arrSec"] < call["depSec"], f"{code}: length or dwell")
    if face["boardRule"] == "peak_only":
        start, end = morning["windowSec"]
        require(run["service"] == "Rm" and run["id"] in morning["outerSpans"]
                and code in morning["peakFaces"] and face["peakWindowOnly"] and not face["daytimeEnabled"]
                and start <= call["arrSec"] < call["depSec"] < end, f"{code}: unauthorized peak stop")
    else:
        require(face["boardRule"] == "open" and face["operational"] and face["daytimeEnabled"],
                f"{code}: closed face")


def compile_run(run, stations, morning):
    """Overlay only named Rm spans. Retain every pass and both adjacent line tracks."""
    calls = [dict(c) for c in run["calls"]]
    direction = run["direction"]
    lines = [("E" if run["lane"] == "express" else "L") + direction] * (len(calls) - 1)
    if run["service"] == "Rm":
        codes = [c["code"] for c in calls]
        spans = morning["outerSpans"].get(run["id"], [])
        for start, end in spans:
            i, j = codes.index(start), codes.index(end)
            require({start, end} in ({"JR-A38", "JR-A54"}, {"JR-A58", "JR-A61"})
                    and i < j and all(t.startswith("L") for t in lines[i:j]), "invalid morning span")
            lines[i:j] = ["E" + direction] * (j - i)
            for call in calls[i:j + 1]:
                code = call["code"]
                track = "E" + direction + ("_STOP" if code == "JR-A54" else "")
                call["trackKey"] = track
                if call["faceID"] is not None:
                    face = next((f for f in stations[code]["faces"] if f["trackKey"] == track), None)
                    require(face, f"{code}: missing morning face")
                    call["faceID"] = face["faceID"]
        used = {c["code"] for c in calls if c["trackKey"].startswith("E") and c["code"] in morning["peakFaces"]}
        require(used == set(morning["peakFaces"]), f"{run['id']}: incomplete morning route")
    for i, call in enumerate(calls):
        check_face(stations[call["code"]], call, run, morning)
        call["entry"] = lines[i - 1] if i else call["trackKey"][:2]
        call["exit"] = lines[i] if i < len(lines) else call["trackKey"][:2]
    return dict(run, calls=calls)


def station_locks(code, train, arr, dep, track, entry, exit_track, policy, turn_side=None):
    """Station track covers passes too. A diverging route locks both switch legs."""
    margin, lead = policy["clearanceSec"], policy["approachSec"]
    yield Lock(code, "face", track, arr, dep + margin, train)
    if code not in (*HUBS, "JR-A58") and entry == exit_track == track:
        return
    for side, line, event in (("in", entry, arr), ("out", exit_track, dep)):
        start, end = event - lead, event + margin
        if side == turn_side:
            if side == "in":
                start -= policy["turnMoveSec"]
            else:
                end += policy["turnMoveSec"]
        # At Ashiya the platform branch and the platformless through line
        # share each end independently. The branch itself remains occupied.
        for leg in sorted({line, track[:2]}):
            yield Lock(code, "switch", side + "-" + leg, start, end, train)
        if line != track[:2]:
            yield Lock(code, "crossing", side + "-" + line[1], start, end, train)


def run_locks(run, sections, policy):
    calls, name = run["calls"], run["id"]
    margin = policy["clearanceSec"]
    for c in calls:
        turn_side = None
        if c is calls[0] and run["origin"] == "A49/L_TURN":
            turn_side = "in"
        if c is calls[-1] and run["destination"] == "A49/L_TURN":
            turn_side = "out"
        yield from station_locks(c["code"], name, c["arrSec"], c["depSec"], c["trackKey"],
                                 c["entry"], c["exit"], policy, turn_side)
    for a, b in zip(calls, calls[1:]):
        section = sections[tuple(sorted((a["code"], b["code"])))]
        line = a["exit"]
        dep, duration = a["depSec"], b["arrSec"] - a["depSec"]
        require(line == b["entry"] and duration * section["maxSpeedKmh"][line[0]] >= section["lengthKm"] * 3600,
                f"{name}: disconnected or too fast at {a['code']}")
        # Synthetic equal-distance blocks allow following without passing.
        n = ceil(section["lengthKm"] * 1000 / policy["blockMetres"])
        for i in range(n):
            yield Lock(a["code"], "section", f"{line}>{b['code']}/{i}", dep + duration * i // n,
                       dep + duration * (i + 1) // n + margin, name)
    for endpoint, c, event in (("origin", calls[0], "arrSec"), ("destination", calls[-1], "depSec")):
        branch = run[endpoint]
        if branch in policy["branchCrossing"]:
            t = c[event]
            move = policy["turnMoveSec"] if branch == "A49/L_TURN" else 0
            start, end = (t - move, t) if endpoint == "origin" else (t, t + move)
            yield Lock("JR-A49", "crossing", "branches", start - policy["approachSec"], end + margin, name)
            yield Lock("JR-A49", "switch", branch, start - policy["approachSec"], end + margin, name)


def turn_locks(runs, policy):
    moves = sorted((r["calls"][-1]["depSec"], r["id"]) for r in runs if r["destination"] == "A49/L_TURN")
    returns = sorted(r["calls"][0]["arrSec"] for r in runs if r["origin"] == "A49/L_TURN")
    require(len(moves) == len(returns) == 2, "unbalanced turnbacks")
    for (start, train), end in zip(moves, returns):
        require(start + policy["turnReadySec"] <= end - policy["turnMoveSec"], "turnback not ready")
        yield Lock("JR-A49", "siding", "L_TURN", start, end + policy["clearanceSec"], train)


def example_locks(spec, stations):
    policy = spec["resources"]
    example = spec["ashiyaOvertake"]
    stop, through = example["stop"], example["pass"]
    require((stop["track"], through["track"]) == ("ED_STOP", "ED")
            and stop["arrSec"] < through["atSec"] < stop["depSec"], "invalid Ashiya overtake")
    for r, arr, dep, face in ((stop, stop["arrSec"], stop["depSec"], "A54-ED_STOP"),
                              (through, through["atSec"], through["atSec"], None)):
        call = dict(trackKey=r["track"], arrSec=arr, depSec=dep, faceID=face)
        check_face(stations["JR-A54"], call, dict(direction="D", cars=12), spec["morning"])
        yield from station_locks("JR-A54", r["id"], arr, dep, r["track"], "ED", "ED", policy)

    h = spec["hyogo"]
    a, b, c = h["depSec"], h["atSec"], h["arrSec"]
    require((h["from"], h["via"], h["to"]) == ("JR-A63", "JR-A64", "depot")
            and h["tracks"] == ["ED", "LD"] and 23 * 3600 <= a < 86400 <= b < c < 100800,
            "invalid Hyogo depot route")
    margin = policy["clearanceSec"]
    entry, onward = h["tracks"]
    call = dict(trackKey=entry, arrSec=a - 30, depSec=a, faceID="A63-ED")
    check_face(stations[h["from"]], call, dict(direction="D", cars=12), spec["morning"])
    yield from station_locks(h["from"], h["id"], a - 30, a, entry, entry, entry, policy)
    yield Lock(h["from"], "section", entry + ">" + h["via"], a, b + margin, h["id"])
    yield from station_locks(h["via"], h["id"], b, b, entry, entry, onward, policy)
    yield Lock(h["via"], "section", onward + ">" + h["to"], b, c + margin, h["id"])
    yield Lock("depot", "siding", "L", c, 100800, h["id"])


@dataclass(frozen=True)
class Pair:
    code: str
    feeder: str
    receiver: str
    path: str
    seconds: int


def at(run, code):
    return next(c for c in run["calls"] if c["code"] == code)


def requests(runs, spec, window):
    """Bind a pair once against the timetable, never shop for a later train after a miss."""
    for code, hub in spec["hubs"].items():
        stops = [(r, c) for r in runs for c in r["calls"] if c["code"] == code and c["faceID"]]
        for direction in ("D", "U"):
            fast, local = hub["tracks"][direction]
            for rule in hub["pairs"]:
                source, target = rule[direction].split(">")
                candidates = defaultdict(list)
                for r, c in stops:
                    if r["direction"] != direction or r["service"] not in (source, target):
                        continue
                    if r["service"] == "P" and rule["branch"] not in (r["origin"], r["destination"]):
                        continue
                    require(c["trackKey"] == (local if r["service"] == "P" else fast),
                            f"{code}: wrong transfer face on {r['id']}")
                    candidates[r["service"]].append((r["id"], c))
                feeders = [(name, c) for name, c in candidates[source]
                           if window[0] <= c["arrSec"] < window[1]]
                require(len(feeders) == 8, f"{code}: missing feeder cycles for {rule}")
                for name, c in feeders:
                    arrival = c["arrSec"]
                    options = [(abs(t["depSec"] - arrival), t["depSec"], other)
                               for other, t in candidates[target]
                               if hub["match"] == "nearest" or t["arrSec"] >= arrival]
                    require(options, f"{code}: no receiver for {name}")
                    _, _, other = min(options)
                    path = hub["path"]
                    yield Pair(code, name, other, path, spec["transferSec"].get(path, PATHS["sameIsland"]))


def wait_cycles(edges):
    """Find every positive wait edge whose receiver is reachable from its feeder."""
    graph = defaultdict(set)
    for pair in edges:
        graph[pair.receiver].add(pair.feeder)
    for pair in edges:
        todo, seen = [pair.feeder], set()
        while todo:
            node = todo.pop()
            if node == pair.receiver:
                yield pair
                break
            if node not in seen:
                seen.add(node)
                todo.extend(graph[node])


def delayed(run, code, seconds):
    calls = []
    shift = 0
    for call in run["calls"]:
        arr = call["arrSec"] + shift
        if call["code"] == code:
            shift = seconds
        calls.append(dict(call, arrSec=arr, depSec=call["depSec"] + shift))
    return dict(run, calls=calls)


def schedule(runs, pairs, sections, policy, fixed, cap):
    """Keep baseline paths. Admit a hold atomically only if its entire suffix fits."""
    trains = {r["id"]: r for r in runs}
    locks = {name: list(run_locks(r, sections, policy)) for name, r in trains.items()}
    occupied = defaultdict(set)
    initial = fixed + [w for group in locks.values() for w in group]
    collisions = list(conflicts(initial))
    if collisions:
        return trains, initial, [], collisions
    for w in initial:
        occupied[w.resource].add(w)

    def gap(p):
        a = at(trains[p.feeder], p.code)
        b = at(trains[p.receiver], p.code)
        return a["arrSec"] + p.seconds - b["depSec"]

    def priority(p):
        return at(trains[p.receiver], p.code)["depSec"], p.code, p.receiver, p.feeder

    cycles = set(wait_cycles([p for p in pairs if 0 < gap(p) <= cap]))
    held = Counter()
    results = []
    accepted = []
    for p in sorted(pairs, key=priority):
        wait = max(0, gap(p))
        name = p.receiver
        a, b = at(trains[p.feeder], p.code), at(trains[name], p.code)
        reason = ""
        if p.path == "sameFace" and a["depSec"] + policy["clearanceSec"] > b["arrSec"]:
            reason = "同面未清空"
        elif p in cycles:
            reason = "循環等待"
        elif held[name, p.code] + wait > cap:
            reason = f"超過{cap}秒"
        elif wait:
            trial = delayed(trains[name], p.code, wait)
            proposed = list(run_locks(trial, sections, policy))
            blocked = next((w for w in proposed for old in occupied[w.resource]
                            if old.train != name and old.start < w.end and w.start < old.end), None)
            if blocked:
                reason = "占用衝突/" + blocked.kind
            elif trial["calls"][-1]["depSec"] >= 100800:
                reason = "超出營業日"
            elif any(q.feeder == name and at(trial, q.code)["arrSec"] + q.seconds >
                     at(trains[q.receiver], q.code)["depSec"] for q in accepted):
                reason = "破壞既有接續"
            else:
                for w in locks[name]:
                    occupied[w.resource].remove(w)
                for w in proposed:
                    occupied[w.resource].add(w)
                trains[name], locks[name] = trial, proposed
                held[name, p.code] += wait
        if not reason:
            accepted.append(p)
        results.append((p, wait, reason))
    final = fixed + [w for group in locks.values() for w in group]
    return trains, final, results, list(conflicts(final))


def validate_spec(spec, quad, diagram, stations):
    require(spec["decision"] == 1371 and spec["testDataOnly"] is True and spec["realLineID"] == quad["realLineID"]
            and spec["layoutVersion"] == quad["layoutVersion"] and set(spec["hubs"]) == set(HUBS)
            and "合成驗證例，核定前不冒稱實車還原" in spec["notice"], "invalid B8 header or hubs")
    require(spec["transferSec"] == PATHS and spec["maxHoldSec"] == 120 and spec["rejectWaitCycles"] is True,
            "invalid transfer policy")
    policy = spec["resources"]
    require(policy["kinds"] == KINDS and policy["clearanceSec"] == diagram["clearanceSec"]
            and policy["blockMetres"] == 500 and policy["approachSec"] == 10
            and policy["turnMoveSec"] == 60 and policy["turnReadySec"] == 360
            and set(policy["branchCrossing"]) == {"A49/Takarazuka", "A49/Tozai", "A49/L_TURN"},
            "invalid resource policy")
    morning = spec["morning"]
    require(morning["windowSec"] == [21600, 32400]
            and morning["peakFaces"] == quad["services"]["morningRapid"]["peakOnlyOuterStops"]
            and set(morning["outerSpans"]) == {r["id"] for r in diagram["runs"] if r["service"] == "Rm"},
            "invalid morning authorization")
    for code, hub in spec["hubs"].items():
        station = stations[code]
        require(hub.get("excludedPublicTracks", []) == station.get("excludedPublicTracks", []),
                f"{code}: excluded tracks disagree")
        path = hub["path"]
        require(path in (*PATHS, "sameFace") and hub["match"] in ("nearest", "next") and hub["pairs"],
                f"{code}: invalid connection rule")
        if code == "JR-A49":
            require(path in ("crossIsland", "changeLevel"), "JR-A49: island not confirmed")
        faces = {f["trackKey"]: f for f in station["faces"]}
        for direction in ("D", "U"):
            x, y = hub["tracks"][direction]
            require(x in faces and y in faces and (x == y) == (path == "sameFace"),
                    f"{code}: invalid face pair")
            if path == "sameIsland":
                require(faces[x]["islandID"] and faces[x]["islandID"] == faces[y]["islandID"],
                        f"{code}: not on same island")
            for rule in hub["pairs"]:
                require(rule[direction] in ("R>P", "P>R", "S>P", "P>S"), f"{code}: invalid pair")


def evaluate(quad, diagram, spec):
    errors = kc.validate_quad_jrwest_a(quad) + kc.validate_quad_daytime_diagram(diagram, quad)
    require(not errors, "\n".join(errors))
    stations = {s["code"]: s for s in quad["stations"]}
    sections = {(s["fromCode"], s["toCode"]): s for s in quad["sections"]}
    validate_spec(spec, quad, diagram, stations)
    runs = [compile_run(r, stations, spec["morning"]) for r in diagram["runs"]]
    policy = spec["resources"]
    overtake = spec["ashiyaOvertake"]
    names = [r["id"] for r in runs] + [overtake["stop"]["id"], overtake["pass"]["id"], spec["hyogo"]["id"]]
    require(len(set(names)) == len(names), "duplicate train ID")
    fixed = list(turn_locks(runs, policy)) + list(example_locks(spec, stations))
    pairs = list(requests(runs, spec, diagram["windowSec"]))
    require(len(set(pairs)) == len(pairs), "duplicate connection")
    return schedule(runs, pairs, sections, policy, fixed, spec["maxHoldSec"])


def report(spec, trains, locks, results, collisions):
    print(spec["notice"])
    print("站名 前車→接車 到達面→出發面 到站秒 發車秒 路徑 轉乘秒 需等秒 結果")
    for p, wait, reason in results:
        a, b = at(trains[p.feeder], p.code), at(trains[p.receiver], p.code)
        print(spec["hubs"][p.code]["name"], f"{p.feeder}→{p.receiver}", f"{a['faceID']}→{b['faceID']}",
              a["arrSec"], b["depSec"], p.path, p.seconds, wait, reason or "達成")
    print("樞紐 預定 達成 失接 有向區間 道岔 交叉區 月台股 引上線 咽喉占用秒(各資源合計)")
    for code in HUBS:
        group = [reason for p, _, reason in results if p.code == code]
        missed = sum(bool(reason) for reason in group)
        local = [w for w in locks if w.station == code]
        counts = Counter(w.kind for w in local)
        seconds = sum(w.end - w.start for w in local if w.kind in ("switch", "crossing"))
        print(spec["hubs"][code]["name"], len(group), len(group) - missed, missed,
              *(counts[k] for k in KINDS), seconds)
    reasons = Counter(reason for _, _, reason in results if reason)
    print("失接原因", " ".join(f"{reason}={n}" for reason, n in sorted(reasons.items())) or "無")
    missed = sum(reasons.values())
    print(f"路徑 {len(trains)} 預定 {len(results)} 達成 {len(results) - missed} 失接 {missed}",
          f"加等達成 {sum(wait > 0 and not reason for _, wait, reason in results)} 衝突 {len(collisions)}")
    for a, b in collisions:
        print("衝突", a.resource, a.train, b.train, max(a.start, b.start), min(a.end, b.end))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", action="store_true")
    args = parser.parse_args()
    try:
        quad, diagram, spec = load_inputs()
        result = evaluate(quad, diagram, spec)
        if args.report or result[-1]:
            report(spec, *result)
        return int(bool(result[-1]))
    except (OSError, ValueError, KeyError, TypeError, IndexError, AttributeError) as error:
        print(f"B8: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
