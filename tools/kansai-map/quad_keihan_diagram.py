"""Estimated weekday paths, anchored on Kyobashi departures. Test files only."""
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
NOON = 43200
PERIOD = 1440
# Service, northern destination, K and O departure minutes.
PATTERNS = (
    ("T", "出町柳", 7, 0), ("T", "出町柳", 19, 12),
    ("F", "枚方市", 21, 22), ("Q", "出町柳", 9, 10),
    ("L", "出町柳", 1, 6), ("L", "萱島", 13, 18),
)


def profile(layout, service, direction, short):
    """Arrival/departure pairs relative to KH04. Interpolate the two
    stretches either side of Moriguchishi after reserving intermediate dwell."""
    local = service == "L"
    stops = layout["services"][service]["calls"]
    k = direction == "K"
    times = {3: (-180, -150) if k else (120, 150), 4: (-30 if k or not local else -60, 0)}
    if local:
        middle = (660, 960) if k else (-870, -720)
        if short:
            end = (1470, 1470) if k else (-1440, -1440)
        else:
            end = (1500, 1560) if k else (-1470, -1440)
    else:
        middle = ((255, 300) if k else (-345, -300)) if "KH11" in stops else (
            (195, 195) if k else (-240, -240))
        if service == "C":
            end = (840, 870) if k else (-945, -915)
        elif "KH16" in stops:
            end = (495, 540) if k else (-645, -600)
        else:
            at = (540 if "KH11" in stops else 360) if k else (-600 if "KH11" in stops else -510)
            end = (at, at)
    times.update({11: middle, 16: end})
    distances = [round(s["dKm"] * 1000) for s in layout["stations"]]
    for a, b in ([(4, 11), (11, 16)] if k else [(16, 11), (11, 4)]):
        step = 1 if k else -1
        indices = range(a + step, b, step)
        dwell = {i: 30 if f"KH{i:02}" in stops else 0 for i in indices}
        spare = times[b][0] - times[a][1] - sum(dwell.values())
        base = times[a][1]
        for i in indices:
            fraction = (distances[i - 3] - distances[a - 3]) / (distances[b - 3] - distances[a - 3])
            arrival = base + round(spare * fraction)
            times[i] = (arrival, arrival + dwell[i])
            base += dwell[i]
    return times


def make_run(layout, kind, north, direction, departure, sample=False):
    service = layout["services"][kind]
    k, short = direction == "K", north == "萱島"
    local = service["lane"] == "local"
    south = "中之島" if local else "淀屋橋"
    source = ("N_" if local else "Y_") + direction
    track = ("B_" if local else "A_") + direction
    times = profile(layout, kind, direction, short)
    calls = []

    def add(code, key, arr, dep, face):
        calls.append(dict(code=code, trackKey=key, arrSec=departure + arr, depSec=departure + dep, faceID=face))

    west, east = layout["boundaryStops"]
    at = -300 if k else 270
    add(west, source, at, at, west + "-" + source)
    for i, station in enumerate(layout["stations"], 3):
        key = source if i == 3 else track
        face = None
        if station["code"] in service["calls"]:
            face = next(f["faceID"] for f in station["faces"] if f["trackKey"] == key)
        add(station["code"], key, *times[i], face)
    if not short:
        at = times[16][1] + 120 if k else times[16][0] - 120
        # Local and express trains share the same physical continuation.
        add(east, track, at, at, east + "-" + direction)
    if not k:
        calls.reverse()
    return dict(id=f"sample-{kind}" if sample else f"{kind}-{direction}-{departure}",
                service=kind, direction=direction, lane=service["lane"], cars=4 if short else 7 if local else 8,
                origin=south if k else north, destination=north if k else south,
                variantID=f"{source}-{track}-" + ("turn" if short else "through"),
                passes=[c["code"] for c in calls if c["faceID"] is None], calls=calls)


def build_diagram(layout):
    runs = []
    for cycle in range(5):
        for kind, north, up, down in PATTERNS:
            for direction, minute in (("K", up), ("O", down)):
                runs.append(make_run(layout, kind, north, direction, NOON + cycle * PERIOD + minute * 60))
    samples = [make_run(layout, kind, "枚方市" if kind == "F" else "出町柳",
                        "O" if kind in ("C", "Qm", "Fm") else "K", NOON, sample=True)
               for kind in layout["services"]]

    # Match against the recurring timetable, including the next window.
    returns = [(r["calls"][0]["depSec"] + shift, r["id"], shift)
               for r in runs if r["origin"] == "萱島" for shift in (0, 7200)]
    turns = []
    for run in runs:
        if run["destination"] != "萱島":
            continue
        arrival = run["calls"][-1]["arrSec"]
        depart, outbound, shift = min(t for t in returns if t[0] >= arrival + 600)
        turns.append(dict(inbound=run["id"], outbound=outbound, shiftSec=shift,
                          path=["KH16-B_K", "Neyagawa", "KH16-B_O"],
                          enterSec=arrival + 180, leaveSec=depart - 180))
    return dict(decision=1365, testDataOnly=True, realLineID=layout["realLineID"],
                layoutVersion=layout["layoutVersion"], serviceDay="weekday",
                source="Estimated JST seconds and design consists. O local branch pairing is provisional.",
                windowSec=[NOON, NOON + 7200], periodSec=PERIOD, turns=turns, samples=samples, runs=runs)


def serialize(diagram):
    # Keep each timed call on one line, as in the JR-A diagram.
    def compact(value):
        return json.dumps(value, ensure_ascii=False, separators=(",", ":"))

    header = {k: v for k, v in diagram.items() if k not in ("runs", "samples")}
    lines = [json.dumps(header, ensure_ascii=False, indent=2)[:-2]]
    for group in ("samples", "runs"):
        lines.append(f',\n  "{group}": [\n')
        trains = []
        for run in diagram[group]:
            head = compact({k: v for k, v in run.items() if k != "calls"})
            calls = ",\n".join("      " + compact(c) for c in run["calls"])
            trains.append("    " + head[:-1] + ',"calls":[\n' + calls + "\n    ]}")
        lines.append(",\n".join(trains) + "\n  ]")
    return "".join(lines) + "\n}\n"


if __name__ == "__main__":
    sys.path.insert(0, str(HERE))
    import kansai_contracts as kc

    quad = kc.load("quad_keihan_kh.json")
    errors = kc.validate_quad_keihan_kh(quad)
    if errors:
        sys.exit("\n".join(errors))
    candidate = build_diagram(quad)
    errors = kc.validate_quad_keihan_diagram(candidate, quad)
    if errors:
        sys.exit("\n".join(errors))
    (HERE / "quad_keihan_kh_daytime_runs.json").write_text(serialize(candidate), encoding="utf-8")
