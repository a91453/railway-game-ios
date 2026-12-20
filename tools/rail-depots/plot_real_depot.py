#!/usr/bin/env python3
"""The game's track round a depot drawn over the real one's (decision 1694):
`extract_real_depot_tracks.py`'s JSON of the site (grey land, thin real
tracks: black main, blue yard, green siding, orange spur) under the game's
track as `RealDepotTrackDumpTests` wrote it (red; purple where it is on a
viaduct or a bridge, brown in a tunnel; thick where a depot's platform is,
green where a station's is).

    REAL_DEPOT_DUMP=$PWD/game.json REAL_DEPOT_DUMP_SITE=ishiyagawa \
        swift test --skip-build --filter RealDepotTrackDumpTests
    python3 -I tools/rail-depots/plot_real_depot.py traces/ishiyagawa.json game.json out.png [S,W,N,E]

The box, when given, is what it shows. Needs matplotlib. It also prints,
for every depot platform of the game, how far its ends and its middle are
from the nearest real service track, in metres: what
`RealDepotOSMAlignmentTests` holds to 15 m.
"""
import json
import math
import sys

REAL = {"main": "black", "yard": "tab:blue", "siding": "tab:green", "spur": "tab:orange", "crossover": "tab:gray"}
GAME = {"elevated": "purple", "bridge": "purple", "tunnel": "saddlebrown"}


def offset(point, a, b, k):
    """Metres from `point` to the segment `a` to `b` (latitude, longitude)."""
    px, py = (point[1] - a[1]) * 111_320 * k, (point[0] - a[0]) * 111_320
    bx, by = (b[1] - a[1]) * 111_320 * k, (b[0] - a[0]) * 111_320
    along = 0.0 if bx == by == 0 else max(0.0, min(1.0, (px * bx + py * by) / (bx * bx + by * by)))
    return math.hypot(px - along * bx, py - along * by)


def nearest(point, tracks, k):
    best = (math.inf, None)
    for track in tracks:
        for a, b in zip(track["points"], track["points"][1:]):
            d = offset(point, a, b, k)
            if d < best[0]:
                best = (d, track["way"])
    return best


def main(argv):
    if len(argv) not in (4, 5):
        print(__doc__, file=sys.stderr)
        return 2
    with open(argv[1], encoding="utf-8") as file:
        real = json.load(file)
    with open(argv[2], encoding="utf-8") as file:
        game = json.load(file)
    box = [float(value) for value in argv[4].split(",")] if len(argv) == 5 else None
    k = math.cos(math.radians(real["box"][0]))
    service = [track for track in real["tracks"] if track["kind"] != "main"]
    for edge in game["edges"]:
        for platform in edge["platforms"]:
            if not platform["depot"]:
                continue
            a, b = platform["from"], platform["to"]
            middle = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]
            rows = [nearest(point, service, k) for point in (a, middle, b)]
            print("%s edge %s: %s over the ground %.1f m" % (
                platform["station"], edge["id"], ", ".join("%.1f m (way %s)" % row for row in rows), a[3]))

    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    figure, axes = plt.subplots(figsize=(16, 16))
    for land in real["land"]:
        axes.fill([point[1] for point in land["outline"]], [point[0] for point in land["outline"]], color="#eeeeee", ec="#999999")
    for track in real["tracks"]:
        style = "--" if track["level"] == "elevated" else (":" if track["level"] == "tunnel" else "-")
        axes.plot([point[1] for point in track["points"]], [point[0] for point in track["points"]], style,
                  color=REAL.get(track["kind"], "gray"), lw=0.8)
    for edge in game["edges"]:
        xs, ys = [point[1] for point in edge["points"]], [point[0] for point in edge["points"]]
        over = max(point[3] for point in edge["points"])
        colour = GAME.get(edge["structure"], "purple" if over > 4 else ("saddlebrown" if over < -4 else "red"))
        axes.plot(xs, ys, color=colour, lw=1.4, alpha=0.8)
        axes.plot([xs[0], xs[-1]], [ys[0], ys[-1]], ".", color=colour, ms=3)
        for platform in edge["platforms"]:
            axes.plot([platform["from"][1], platform["to"][1]], [platform["from"][0], platform["to"][0]],
                      color="red" if platform["depot"] else "green", lw=4, alpha=0.5)
    for station in game["stations"]:
        axes.plot(station["at"][1], station["at"][0], "s" if station["depot"] else "o", color="black", ms=5, mfc="none")
    if box:
        axes.set_xlim(box[1], box[3])
        axes.set_ylim(box[0], box[2])
    axes.set_aspect(1 / k)
    axes.grid(True, lw=0.3)
    figure.savefig(argv[3], dpi=110, bbox_inches="tight")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
