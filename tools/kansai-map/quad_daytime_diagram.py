"""Estimated JR-A capacity trial (decision 1362). Never writes a map pack.

Times are continuous JST seconds from midnight, including the previous and
following cycles needed to count actual traffic at both ends of the window.
"""
import json
from collections import defaultdict
from pathlib import Path


CANDIDATE = Path(__file__).with_name("quad_jrwest_a_daytime_runs.json")
NOON = 12 * 3600
PERIOD = 900
# Kyoto-order timing points, departure to arrival, excluding dwell at either
# end. Mirror local traffic in time for U, keeping the same passing order.
# S has different running times in the two directions.
LEGS = {
    "SD": [(31, 47, 1680), (47, 61, 1260), (61, 63, 180)],
    "SU": [(31, 47, 1740), (47, 61, 1380), (61, 63, 180)],
    "R": [(31, 38, 1260), (38, 47, 1200), (47, 61, 1620), (61, 63, 300)],
    "P": [(38, 47, 1440), (47, 61, 2100), (61, 63, 300)],
    "positioning": [(34, 49, 2040)],
}
# (service, eastern holding point, western holding point, Osaka D departure
# phase, Osaka dwell). Tozai uses a virtual anchor only, trimmed at A49.
PATTERNS = (
    ("S", "A31/E", "A63/E", 0, 120),
    ("R", "A31/L", "A63/L", 420, 120),
    ("P", "A38/L_LOOP", "A49/Takarazuka", 0, 180),
    ("P", "A38/L_LOOP", "A63/Suma", 510, 300),
    ("P", "A49/Tozai", "A63/NishiAkashi", 690, 180),
)


def profile(quad, legs, stops, osaka_dwell):
    """Reserve minimum travel times first, then distribute spare seconds by
    distance. Stop allowances are estimates, not a traction simulation."""
    times = {}
    now = 0
    for a, b, seconds in legs:
        dwell = {i: (osaka_dwell if i == 47 else 60 if i in (38, 46, 49, 61) else 30)
                 if i in stops else 0 for i in range(a, b + 1)}
        if not times:
            times[a] = (-dwell[a], 0)
        sections = quad["sections"][a - 31:b - 31]
        lengths = [round(s["lengthKm"] * 1000) for s in sections]
        # Even the E trials fit the more restrictive L speed cap.
        floors = [(m * 36 + 1199) // 1200 + 10 * ((i in stops) + (i + 1 in stops))
                  for i, m in enumerate(lengths, a)]
        spare = seconds - sum(floors) - sum(dwell[i] for i in range(a + 1, b))
        if spare < 0:
            raise ValueError(f"A{a}–A{b}: leg too short")
        total = sum(lengths)
        carry = 0
        for i, (length, minimum) in enumerate(zip(lengths, floors), a + 1):
            extra, carry = divmod(spare * length + carry, total)
            arrival = now + minimum + extra
            now = arrival + dwell[i]
            times[i] = (arrival, now)
    return times


def stock_ledger(runs):
    """Minimum initial stock by offline holding track and formation.

    Withdraw before entering the origin face. Credit only after the
    destination has cleared and the formation has had time to turn.
    """
    events = defaultdict(list)
    crossing = []
    for run in runs:
        if run["service"] == "F":
            continue  # External freight reserves a path only, never a passenger set.
        first, last = run["calls"][0], run["calls"][-1]
        cars = run["cars"]
        entry = first["arrSec"]
        ready = last["depSec"] + (600 if cars >= 8 else 360)
        events[run["origin"], cars].append((entry, -1))
        events[run["destination"], cars].append((ready, 1))
        if entry < 86400 <= ready:
            crossing.append(run["id"])
    tracks = []
    for (track, cars), moves in sorted(events.items()):
        net = minimum = midnight = 0
        # A set ready at the requested instant is already available.
        for at, change in sorted(moves, key=lambda event: (event[0], -event[1])):
            net += change
            minimum = min(minimum, net)
            if at < 86400:
                midnight = net
        tracks.append(dict(track=track, cars=cars, opening=-minimum,
                           midnight=midnight - minimum, closing=net - minimum))
    return dict(tracks=tracks, awayAtMidnight=sorted(crossing))


def build_diagram(quad):
    services = {s["code"]: s for s in quad["services"].values()}
    stations = {s["code"]: s for s in quad["stations"]}
    runs = []

    def add(kind, direction, east, west, anchor, phase=0, dwell=120):
        down = direction == "D"
        service = services.get(kind)
        if service:
            stops = {int(code[-2:]) for code in service["calls"]}
            lane, cars = service["lane"], service["designCars"][0]
        elif kind == "positioning":
            stops, lane, cars = {34, 49}, "local", 7
        else:
            stops = {31, 46, 47, 61, 63} if kind == "T" else set()
            lane, cars = "express", 8
        key = "S" + direction if lane == "express" else "R" if kind == "Rm" else kind
        times = profile(quad, LEGS[key], stops, dwell)
        start, end = int(east[1:3]), int(west[1:3])
        if kind == "positioning":
            shift = anchor if down else anchor + times[end][0]
        elif lane == "express":
            shift = anchor - times[47][1] if down else anchor + times[47][0]
        else:
            # Reflect around t+390. A D arrival at +300 becomes a U
            # departure at +480, preserving the R/P exchange at Osaka.
            base = phase - times[47][1]
            shift = anchor + (base if down else 780 - base)
        calls = []
        for i in (range(start, end + 1) if down else range(end, start - 1, -1)):
            code = f"JR-A{i}"
            arr, dep = times[i]
            if not down:
                arr, dep = -dep, -arr
            track = ("E" if lane == "express" else "L") + direction
            if i == 54 and kind == "S":
                track += "_STOP"
            if i == 38 and kind == "P":
                track += "_LOOP"
            if i in (46, 47) and kind == "R":
                track = "E" + direction  # shared face, still L between stations
            face = None
            if i in stops:
                face = next(f["faceID"] for f in stations[code]["faces"] if f["trackKey"] == track)
            calls.append(dict(code=code, arrSec=shift + arr, depSec=shift + dep, trackKey=track, faceID=face))
        origin, destination = (east, west) if down else (west, east)
        runs.append(dict(id=f"{kind}-{direction}-{origin}-{calls[0]['depSec']}", service=kind,
                         direction=direction, lane=lane, cars=cars, origin=origin, destination=destination,
                         positioning=kind == "positioning", calls=calls))

    for direction in ("D", "U"):
        # Eight measured cycles with three to spare at either edge.
        for cycle in range(-3, 11):
            for kind, east, west, phase, dwell in PATTERNS:
                add(kind, direction, east, west, NOON + PERIOD * cycle, phase, dwell)
        add("Rm", direction, "A31/L", "A63/L", 7 * 3600 + 1800)
        for kind, offset in (("T", 210), ("F", 640)):
            add(kind, direction, "A31/E", "A63/E", NOON + offset)
        for at in (4 * 3600 + 600, 22 * 3600 + 2400):
            add("positioning", direction, "A34/L_DEPOT", "A49/L_TURN", at + (0 if direction == "D" else 3600))

    return dict(decision=1362, testDataOnly=True, realLineID=quad["realLineID"], layoutVersion=quad["layoutVersion"],
                source="Synthetic capacity trial in JST seconds (24:xx allowed). No change to the shipped pack.",
                windowSec=[NOON, NOON + 7200], clearanceSec=30,
                carPolicy="cars is a synthetic design load, not a verified consist. Unknown or zero face limits forbid stops.",
                callPolicy="A null faceID means passage only. trackKey reserves the station track even on a pass.",
                labels={"R": {"A31-A38": "普通", "A38-A63": "快速", "sameTrain": True},
                        "Rm": "Synthetic morning call template only. No peak-only faces enabled.",
                        "T": "Synthetic limited express", "F": "Synthetic freight path only"},
                boundaries="A49 branch flows only. Suma turnback and NishiAkashi continuation beyond A63 reserved.",
                overnight=stock_ledger(runs),
                runs=sorted(runs, key=lambda r: (r["calls"][0]["depSec"], r["id"])))


def serialize(diagram):
    """One timed station per line so changes to individual calls stay visible."""
    def compact(obj):
        return json.dumps(obj, ensure_ascii=False, separators=(",", ":"))

    header = {k: v for k, v in diagram.items() if k != "runs"}
    lines = [json.dumps(header, ensure_ascii=False, indent=2)[:-2] + ',', '  "runs": [']
    for run in diagram["runs"]:
        head = compact({k: v for k, v in run.items() if k != "calls"})
        lines.append("    " + head[:-1] + ',"calls":[')
        lines.append(",\n".join("      " + compact(c) for c in run["calls"]))
        lines.append("    ]},")
    lines[-1] = "    ]}"
    return "\n".join(lines) + "\n  ]\n}\n"
