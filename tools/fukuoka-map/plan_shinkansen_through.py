#!/usr/bin/env python3
"""Decision 1126 (SHINKANSEN-THROUGH-KAGOSHIMA): which of the Kyushu
Shinkansen's Mizuho and Sakura between Kagoshima-Chuo and Hakata run on
to Kokura as the through service, and how long each stands at Hakata.

Reads the fukuoka map pack's metro_runs.json (the Kyushu Shinkansen's
timetable and the Sanyo Shinkansen's estimated one, decision 1120) and
prints the table `ShinkansenThroughRuns.kagoshimaRuns` holds:

    python3 -I tools/fukuoka-map/plan_shinkansen_through.py

1. A run is a Mizuho or Sakura when it runs the whole way between
   Kagoshima-Chuo and Hakata and passes a stop (Mizuho pass Shin-Tosu).
2. Each is carried on to Kokura (17 minutes past Hakata) with the shortest
   stand at Hakata, from two minutes in 30-second steps up to six, at
   which it keeps three minutes behind and two minutes clear of the Sanyo
   Shinkansen's trains and the through trains already placed, at Kokura.
3. Which of them the through line takes is chosen so both lines start and
   end the day with their sets where they stand (no more than two of the
   Kyushu Shinkansen's at Hakata, two through sets at Kokura, ten at
   Kumamoto's depot, nine at Kagoshima-Chuo and Sendai), and no set at
   Kokura is one more than the runs leaving within the hour need, of the
   sets there and those on their way in (decision 609 would send it to
   Kumamoto), taking as many as that allows (a hill climb from a fixed
   random seed, so the table is the same every run).
"""
import json
import pathlib
import random

PACK = pathlib.Path(__file__).resolve().parents[2] / "RailwayGameApp/Resources/MapPacks/fukuoka"
HAKATA_TO_KOKURA = 17 * 60
HEADWAY, CLEAR, TURN = 180, 120, 10 * 60
KOKURA_SETS, KAGOSHIMA_SETS, SURPLUS = 2, 5, 60 * 60


def main():
    data = json.loads((PACK / "metro_runs.json").read_text())

    def line(id_):
        return next(l for l in data["lines"] if l["id"] == id_ and not ({"to", "after", "through"} & l.keys()))

    ks, sy = line("kyushushinkansen:KS"), line("sanyoshinkansen:SY")
    cands = []
    for r in ks["runs"]:
        names = [c[0] for c in r["calls"]]
        passes = set(r.get("passes", []))
        if passes and {names[0], names[-1]} == {"博多", "鹿兒島中央"}:
            cands.append(("M" if "新鳥栖" in passes else "S", r))

    # Kokura times of the Sanyo Shinkansen's trains: (northbound, arrival, departure).
    sanyo = []
    for r in sy["runs"]:
        at = {c[0]: (c[1], c[2]) for c in r["calls"]}
        if "小倉" in at:
            sanyo.append((r["calls"][0][0] == "博多", *at["小倉"]))

    def clash(trains):
        for north in (True, False):
            ts = sorted((t for t in trains if t[0] == north), key=lambda t: t[2])
            for f, n in zip(ts, ts[1:]):
                if n[2] - f[2] < HEADWAY or n[1] - f[2] < CLEAR:
                    return True
        return False

    placed, ext = [], {}
    for kind, r in sorted(cands, key=lambda x: x[1]["calls"][0][1]):
        c = r["calls"]
        north = c[0][0] == "鹿兒島中央"
        for dwell in range(120, 361, 30):
            if north:
                kk = c[-1][1] + dwell + HAKATA_TO_KOKURA
            else:
                kk = c[0][2] - dwell - HAKATA_TO_KOKURA
            t = (north, kk, kk)
            if not clash(sanyo + placed + [t]):
                placed.append(t)
                ext[r["train"]] = dict(north=north, kind=kind, run=r, dwell=dwell, kokura=kk)
                break

    def span(r):
        c = r["calls"]
        return c[0][0], c[0][2], c[-1][0], c[-1][1]

    def need(runs):
        events = {}
        for f, d, t, a in runs:
            events.setdefault(f, []).append((d, -1))
            events.setdefault(t, []).append((a + TURN, +1))
        low, end = {}, {}
        for st, es in events.items():
            es.sort(key=lambda x: (x[0], -x[1]))
            bal = least = 0
            for _, x in es:
                bal += x
                least = min(least, bal)
            low[st], end[st] = -least, bal
        return low, end

    def kokura_waits(th):
        # A set standing at Kokura is sent to the line's depot, far off in
        # Kumamoto, when the runs leaving there within the hour each find a
        # set without it, of those standing there and those already on
        # their way in (decision 609, ``runTrainsReady``): count the
        # moments one would be.
        ins = [(d, a) for f, d, t, a in th if t == "小倉"]
        departures = sorted(d for f, d, t, a in th if f == "小倉")
        if not departures:
            return 0
        # The sets standing there overnight are kept only for the runs that
        # leave before the first set comes in (decision 954); one more is
        # sent to the depot at dawn.
        first_in = min((a for _, a in ins), default=departures[-1])
        bad = abs(KOKURA_SETS - sum(1 for d in departures if d < first_in + TURN))
        moments = {a for _, a in ins} | set(departures) | {d - SURPLUS for d in departures}
        for when in sorted(moments):
            if not departures[0] <= when <= departures[-1]:
                continue
            waiting = KOKURA_SETS + sum(1 for _, a in ins if a <= when) - sum(1 for d in departures if d <= when)
            bad += max(0, waiting - 2)
            if waiting < 1:
                continue
            soon = [d for d in departures if when < d <= when + SURPLUS]
            ready = [when] * (waiting - 1) + sorted(a for d, a in ins if d <= when < a)
            covered, i = 0, 0
            for d in soon:
                if i < len(ready) and ready[i] <= d:
                    covered += 1
                    i += 1
            if covered == len(soon):
                bad += 1
        return bad

    def score(chosen):
        rest = [span(r) for r in ks["runs"] if r["train"] not in chosen]
        th = []
        for x in chosen:
            t = ext[x]
            c = t["run"]["calls"]
            th.append((c[0][0], c[0][2], "小倉", t["kokura"]) if t["north"] else ("小倉", t["kokura"], c[-1][0], c[-1][1]))
        (kn, kb), (tn, tb) = need(rest), need(th)
        pen = max(0, kn.get("博多", 0) - 2) + max(0, tn.get("小倉", 0) - KOKURA_SETS) + max(0, tn.get("博多", 0) - 1)
        pen += sum(map(abs, kb.values())) + sum(map(abs, tb.values()))
        pen += max(0, kn.get("熊本", 0) + tn.get("熊本", 0) - 10)
        pen += max(0, kn.get("鹿兒島中央", 0) + tn.get("鹿兒島中央", 0) + kn.get("川內", 0) - 9)
        pen += kokura_waits(th) + max(0, tn.get("鹿兒島中央", 0) - KAGOSHIMA_SETS)
        return pen * 1000 - len(chosen) * 3 + sum(kn.values()) + sum(tn.values()), kn, tn

    ids = sorted(ext, key=lambda x: ext[x]["run"]["calls"][0][1])
    best = None
    rng = random.Random(2)
    for attempt in range(120):
        share = (0.2, 0.4, 0.6)[attempt % 3]
        cur = {x for x in ids if rng.random() < share}
        s = score(cur)[0]
        better = True
        while better:
            better = False
            for x in ids:
                if (s2 := score(cur ^ {x})[0]) < s:
                    cur, s, better = cur ^ {x}, s2, True
            for x in ids:
                for y in ids:
                    if x < y and (s2 := score(cur ^ {x, y})[0]) < s:
                        cur, s, better = cur ^ {x, y}, s2, True
        if best is None or s < best[0]:
            best = (s, cur)
    s, kn, tn = score(best[1])
    print(f"// score {s}")
    chosen = sorted(best[1], key=lambda x: (not ext[x]["north"], ext[x]["kokura"]))
    print(f"// {len(chosen)} runs; Kyushu Shinkansen sets {kn}; through sets {tn}")
    for x in chosen:
        t = ext[x]
        c = t["run"]["calls"]
        minute = (c[-1][1] if t["north"] else c[0][2]) // 60
        print(f"({'true' if t['north'] else 'false'}, {minute}, {t['dwell']}),  // {t['kind']} {x}")


if __name__ == "__main__":
    main()
