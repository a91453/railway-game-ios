#!/usr/bin/env python3
"""A real depot's tracks from a whole OpenStreetMap extract (decision 1694):
its railway land, its leads from the main line, the switches of its throat
and each of its stabling tracks as it really lies, as JSON and as the Swift
table the game lays the depot from (`RealLineDepotTraces.swift`).

    python3 -I tools/rail-depots/extract_real_depot_tracks.py taiwan.pbf \
        --site chaozhou=22.5300,120.5340,22.5480,120.5420 --out traces/
    python3 -I tools/rail-depots/extract_real_depot_tracks.py --suggest traces/chaozhou.json 7444071601 --count 12 --need 300
    python3 -I tools/rail-depots/extract_real_depot_tracks.py --swift traces/chaozhou.json \
        --berths chaozhou=7444071601:596563797,596563807

A box is south, west, north, east. One pass reads every site of the same
extract (about a minute for Taiwan's). Needs pyosmium (`pip install osmium`,
BSD 2-Clause; decision 93). The data is OpenStreetMap's, ODbL 1.0.

What it writes for a site (`<name>.json`):

- `source`: the extract's file name, size and sha256.
- `land`: every `landuse=railway` ring that touches the box (way id, name,
  outline).
- `tracks`: every railway way that touches the box: id, `kind` (`main` for
  one with no `service`, else its `service`: `yard`, `siding`, `spur`,
  `crossover`), `level` (`elevated` for `bridge`, `tunnel` for `tunnel` or
  a covered way under the ground, else `surface`, a track through a shed,
  `tunnel=building_passage`, too; with OSM's `layer`), gauge, length in
  metres, node ids and points.
- `switches`: every node two or more of those ways share, or tagged
  `railway=switch`, with the ways there.
- `stabling`: the service tracks trains stand on, each with the lead that
  reaches it from the main line: a way of `yard`, `siding` or `spur` at
  least `--shortest` metres long (60 by default) that is not itself on the
  way to another. `lead` is the node path from the main line's switch to
  the track's near end, over service ways only.

The rules of what counts as stabling are a first reading: nothing of
`stabling` reaches the game. What does is the table `--swift` prints,
of the root node and the ways `--berths` names: for each track, the way a
train takes from the root (the switch the lead leaves the line at) over
the service tracks to the track's far end, node by node, every node with
how the track there stands. `--suggest` proposes the ways: side by side,
each with `--need` metres at its far end at least `--apart` metres from
every other's (the game stands no two trains nearer than 4 m, and real
yard tracks are often nearer, so every second or third track is taken).
"""
import argparse
import hashlib
import heapq
import json
import math
import os
import sys

RAIL = {"rail", "light_rail", "subway", "tram", "narrow_gauge", "monorail"}
STABLING = {"yard", "siding", "spur"}
KEPT = ("railway", "service", "name", "operator", "bridge", "tunnel", "covered", "layer", "gauge", "usage", "electrified", "ref")
METRES_A_DEGREE = 111_320.0


def metres(a, b):
    """Metres from `a` to `b`, (latitude, longitude) pairs."""
    return math.hypot((b[0] - a[0]) * METRES_A_DEGREE, (b[1] - a[1]) * METRES_A_DEGREE * math.cos(math.radians(a[0])))


def length(points):
    return sum(metres(a, b) for a, b in zip(points, points[1:]))


def touches(points, box):
    south, west, north, east = box
    return any(south <= latitude <= north and west <= longitude <= east for latitude, longitude in points)


def level(tags):
    """How a way stands: on a bridge, in a tunnel (or under a cover), or
    on the ground; and OSM's layer, 0 where it has none."""
    try:
        layer = int(float(tags.get("layer", "0")))
    except ValueError:
        layer = 0
    if tags.get("bridge", "no") not in ("no", ""):
        return "elevated", layer
    tunnel = tags.get("tunnel", "no")
    # A track through a shed (`building_passage`) stands on the ground.
    if tunnel not in ("no", "", "building_passage") or (layer < 0 and tags.get("covered", "no") not in ("no", "")):
        return "tunnel", layer
    return "surface", layer


def kind(tags):
    return tags.get("service") or "main"


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as file:
        for block in iter(lambda: file.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def read(path, boxes):
    """Every railway way and railway land of `path` touching one of
    `boxes` (name -> box), and the switch nodes among their nodes."""
    import osmium

    found = {name: {"land": [], "tracks": []} for name in boxes}
    wanted = set()

    class Ways(osmium.SimpleHandler):
        def way(self, way):
            tags = dict(way.tags)
            land = tags.get("landuse") == "railway"
            if tags.get("railway") not in RAIL and not land:
                return
            try:
                points = [(node.lat, node.lon) for node in way.nodes]
            except osmium.InvalidLocationError:
                return
            nodes = [node.ref for node in way.nodes]
            for name, box in boxes.items():
                if not touches(points, box):
                    continue
                if land:
                    found[name]["land"].append({"way": way.id, "name": tags.get("name"), "outline": [list(point) for point in points]})
                if tags.get("railway") in RAIL:
                    stands, layer = level(tags)
                    found[name]["tracks"].append({
                        "way": way.id, "kind": kind(tags), "level": stands, "layer": layer, "gauge": tags.get("gauge"),
                        "length": round(length(points), 1), "tags": {key: tags[key] for key in KEPT if key in tags},
                        "nodes": nodes, "points": [[round(latitude, 7), round(longitude, 7)] for latitude, longitude in points],
                    })
                    wanted.update(nodes)

    Ways().apply_file(path, locations=True)

    switches = set()

    class Nodes(osmium.SimpleHandler):
        def node(self, node):
            if node.id in wanted and node.tags.get("railway") == "switch":
                switches.add(node.id)

    Nodes().apply_file(path)
    return found, switches


def classify(site, tagged_switches, shortest):
    """Adds `switches` and `stabling` to `site` (see the module's text)."""
    tracks = sorted(site["tracks"], key=lambda track: track["way"])
    site["tracks"] = tracks
    site["land"].sort(key=lambda land: land["way"])
    at = {}
    position = {}
    for track in tracks:
        for node, point in zip(track["nodes"], track["points"]):
            at.setdefault(node, []).append(track["way"])
            position[node] = point
    site["switches"] = [
        {"node": node, "point": position[node], "ways": sorted(set(ways)), "tagged": node in tagged_switches}
        for node, ways in sorted(at.items()) if len(set(ways)) > 1 or node in tagged_switches
    ]

    # The service tracks' graph: an edge between consecutive nodes of every
    # way that is not a main track; its sources the nodes main tracks share
    # with it.
    main_nodes = {node for track in tracks if track["kind"] == "main" for node in track["nodes"]}
    edges = {}
    for track in tracks:
        if track["kind"] == "main":
            continue
        for (a, pa), (b, pb) in zip(zip(track["nodes"], track["points"]), zip(track["nodes"][1:], track["points"][1:])):
            d = metres(pa, pb)
            edges.setdefault(a, []).append((b, d, track["way"]))
            edges.setdefault(b, []).append((a, d, track["way"]))
    distance, before = {}, {}
    queue = [(0.0, node) for node in sorted(main_nodes) if node in edges]
    for _, node in queue:
        distance[node] = 0.0
    heapq.heapify(queue)
    while queue:
        d, node = heapq.heappop(queue)
        if d > distance.get(node, math.inf):
            continue
        for other, step, way in edges.get(node, []):
            if d + step < distance.get(other, math.inf):
                distance[other] = d + step
                before[other] = (node, way)
                heapq.heappush(queue, (d + step, other))

    def lead(node):
        path, ways = [node], []
        while path[-1] in before:
            previous, way = before[path[-1]]
            path.append(previous)
            if not ways or ways[-1] != way:
                ways.append(way)
        return list(reversed(path)), list(reversed(ways))

    # A way is on the way to another when a lead of some other track's near
    # end runs over more than its end node.
    stabling = []
    candidates = [track for track in tracks if track["kind"] in STABLING and track["length"] >= shortest]
    through = set()
    for track in candidates:
        ends = [node for node in (track["nodes"][0], track["nodes"][-1]) if node in distance]
        if not ends:
            continue
        near = min(ends, key=lambda node: distance[node])
        _, ways = lead(near)
        through.update(way for way in ways if way != track["way"])
    for track in candidates:
        ends = [node for node in (track["nodes"][0], track["nodes"][-1]) if node in distance]
        if not ends or track["way"] in through:
            continue
        near = min(ends, key=lambda node: distance[node])
        nodes, ways = lead(near)
        points = track["points"] if near == track["nodes"][0] else list(reversed(track["points"]))
        far = track["nodes"][-1] if near == track["nodes"][0] else track["nodes"][0]
        stabling.append({
            "way": track["way"], "kind": track["kind"], "level": track["level"], "layer": track["layer"], "length": track["length"],
            "near": points[0], "far": points[-1], "points": points,
            "open": len(set(at.get(far, []))) > 1,
            "lead": {"from": nodes[0], "ways": ways, "length": round(distance[near], 1), "points": [position[node] for node in nodes]},
        })
    site["stabling"] = sorted(stabling, key=lambda track: track["way"])


def turns(a, b, c):
    """Whether a train can run from `a` through `b` on to `c` (points):
    not where that is a reversal, as from one leg of a switch to the other."""
    return (b[0] - a[0]) * (c[0] - b[0]) + (b[1] - a[1]) * (c[1] - b[1]) * math.cos(math.radians(b[0])) ** 2 > 0


def reach(site, root):
    """Every way of running over the service tracks of `site` from the
    node `root` (the switch a lead leaves the line at) without reversing:
    for each (node before, node) a train can arrive by, its metres from
    `root`, and the (node before, node) and way before it on the shortest
    way there."""
    position, edges = {}, {}
    for track in site["tracks"]:
        for node, point in zip(track["nodes"], track["points"]):
            position[node] = point
    for track in site["tracks"]:
        if track["kind"] == "main":
            continue
        for a, b in zip(track["nodes"], track["nodes"][1:]):
            d = metres(position[a], position[b])
            edges.setdefault(a, []).append((b, d, track["way"]))
            edges.setdefault(b, []).append((a, d, track["way"]))
    start = (0, root)
    distance, before = {start: 0.0}, {}
    queue = [(0.0, start)]
    while queue:
        d, state = heapq.heappop(queue)
        if d > distance.get(state, math.inf):
            continue
        previous, node = state
        for other, step, way in sorted(edges.get(node, [])):
            if other == previous or (previous and not turns(position[previous], position[node], position[other])):
                continue
            onward = (node, other)
            if d + step < distance.get(onward, math.inf):
                distance[onward] = d + step
                before[onward] = (state, way)
                heapq.heappush(queue, (d + step, onward))
    return position, distance, before


def berth(site, root, way, reached=None):
    """The way a train takes from `root` to the far end of the stabling
    track `way`, entering it at the end nearer by track: its nodes, and
    the way each is reached over (the first node's the second's). `None`
    where no train from `root` runs the length of it."""
    position, distance, before = reached or reach(site, root)
    track = next((track for track in site["tracks"] if track["way"] == way), None)
    if track is None or len(track["nodes"]) < 2:
        return None
    best = None
    for nodes in (track["nodes"], list(reversed(track["nodes"]))):
        state = (nodes[-2], nodes[-1])
        if state in distance and (best is None or distance[state] < best[0]):
            best = (distance[state], state, nodes)
    if best is None:
        return None
    state, nodes = best[1], best[2]
    path, ways = [state[1]], []
    while state in before:
        state, over = before[state]
        path.append(state[1])
        ways.append(over)
    path.reverse()
    ways.reverse()
    if len(set(path)) != len(path):
        return None
    # How much of it the train runs along at the end: all of it, or from
    # a switch part of the way along it.
    own = 0
    while own < len(ways) and ways[-1 - own] == way:
        own += 1
    stands = round(length([position[node] for node in path[-1 - own:]]), 1)
    return {"way": way, "nodes": path, "over": ways[:1] + ways, "length": round(length([position[node] for node in path]), 1), "own": stands}


def flat(points):
    """`points` in metres east and north of the first."""
    origin = points[0]
    east = METRES_A_DEGREE * math.cos(math.radians(origin[0]))
    return [((longitude - origin[1]) * east, (latitude - origin[0]) * METRES_A_DEGREE) for latitude, longitude in points]


def tail(points, need, step=5.0):
    """A point every `step` metres of the last `need` metres of `points`
    (latitude, longitude), far end first."""
    points = list(reversed(points))
    out, left, at = [points[0]], need, step
    for a, b in zip(points, points[1:]):
        d = metres(a, b)
        while at <= d and left > 0:
            t = at / d
            out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
            at += step
            left -= step
        at -= d
        if left <= 0:
            break
    return out


def apart(a, b):
    """The least metres between two rows of points, each read as a line
    through its points."""
    origin = a[0]
    a, b = flat([origin] + list(a))[1:], flat([origin] + list(b))[1:]

    def to(p, q, r):
        dx, dy = r[0] - q[0], r[1] - q[1]
        t = 0.0 if dx == dy == 0 else max(0.0, min(1.0, ((p[0] - q[0]) * dx + (p[1] - q[1]) * dy) / (dx * dx + dy * dy)))
        return math.hypot(p[0] - q[0] - t * dx, p[1] - q[1] - t * dy)

    return min(
        min(to(p, q, r) for p in a for q, r in zip(b, b[1:] or b)),
        min(to(p, q, r) for p in b for q, r in zip(a, a[1:] or a)),
    )


def beyond(points, far):
    """`points` from `far` metres along them on."""
    for index, (a, b) in enumerate(zip(points, points[1:])):
        d = metres(a, b)
        if far < d:
            t = far / d
            return [(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)] + list(points[index + 1:])
        far -= d
    return []


def beside(a, b, least, parted=400.0):
    """Whether the game can lay both of two tracks (each its way from the
    root, the points a train stands on at its far end, and its way's
    points): a train standing on either is `least` metres from the other's
    way once they part, and the two ways, `parted` metres past the switch
    they part at, are that far apart (GameCore lets two tracks be nearer
    than its 4 m only within 512 m of a switch they share)."""
    shared = 0
    while shared < min(len(a[0]["nodes"]), len(b[0]["nodes"])) and a[0]["nodes"][shared] == b[0]["nodes"][shared]:
        shared += 1
    own = [entry[2][max(0, shared - 1):] for entry in (a, b)]
    if apart(a[1], own[1]) < least or apart(b[1], own[0]) < least:
        return False
    far = [beyond(points, parted) for points in own]
    return not (len(far[0]) > 1 and len(far[1]) > 1) or apart(far[0], far[1]) >= least


def suggest(site, root, count, need, least):
    """`count` stabling tracks of `site` to stand trains on, each with
    `need` metres at its far end at least `least` metres from every other's
    (the game stands no two trains nearer than its track spacing, 4 m,
    and a real yard's tracks are often nearer), side by side, the group
    nearest `root`: the ways, in the order they lie."""
    reached = reach(site, root)
    position = reached[0]
    found = []
    for track in site["tracks"]:
        if track["kind"] not in STABLING:
            continue
        path = berth(site, root, track["way"], reached)
        if path is None or path["own"] < need + 40:
            continue
        points = [position[node] for node in path["nodes"]]
        found.append((path, tail(points, need), points))
    # Not a track others are reached over (a lead, a ladder).
    # Nor one another is reached over the far end of.
    ends = {entry[0]["way"]: set(entry[0]["nodes"][-2:]) for entry in found}
    found = [entry for entry in found if not any(
        other[0]["way"] != entry[0]["way"] and ends[entry[0]["way"]] <= set(other[0]["nodes"]) for other in found)]
    if not found:
        return []
    # Each track in turn with those that lie beside it (within 8 degrees
    # of its way and 150 m across), in the order they lie across the yard; of every such row with `count`
    # tracks far enough apart, the one with the least track from `root`.
    def bearing(entry):
        a, b = flat([entry[1][-1], entry[1][0]])
        return math.atan2(b[1] - a[1], b[0] - a[0])

    best = None
    for first in found:
        way, origin = bearing(first), first[1][0]

        def placed(entry):
            x, y = flat([origin, entry[1][0]])[1]
            return x * math.cos(way) + y * math.sin(way), -x * math.sin(way) + y * math.cos(way)

        row = sorted(
            (entry for entry in found
             if abs(math.remainder(bearing(entry) - way, 2 * math.pi)) < math.radians(8) and abs(placed(entry)[1]) < 150),
            key=lambda entry: placed(entry)[1])
        for start in range(len(row)):
            chosen = [row[start]]
            for entry in row[start + 1:]:
                if len(chosen) == count:
                    break
                if all(beside(entry, other, least) for other in chosen):
                    chosen.append(entry)
            if len(chosen) == count:
                cost = sum(entry[0]["length"] for entry in chosen)
                if best is None or cost < best[0]:
                    best = (cost, chosen)
    return [entry[0]["way"] for entry in best[1]] if best else []


def trace(site, root, ways):
    """The table the game lays a depot from: every node of the ways from
    `root` to the far ends of the stabling tracks `ways`, once each, with
    how the track reaches it stands; and each track's way there as indices
    into them. The ways there are those of one shortest-way tree, so two
    share their nodes up to the switch they part at and none after."""
    reached = reach(site, root)
    position = reached[0]
    levels = {track["way"]: track["level"] for track in site["tracks"]}
    index, nodes, berths = {}, [], []
    for way in ways:
        path = berth(site, root, way, reached)
        if path is None:
            raise SystemExit("way %d is not a track the service tracks reach from node %d at one end" % (way, root))
        for node, over in zip(path["nodes"], path["over"]):
            if node not in index:
                index[node] = len(nodes)
                nodes.append({"node": node, "point": position[node], "level": levels[over]})
        berths.append({"way": way, "length": path["length"], "own": path["own"], "nodes": [index[node] for node in path["nodes"]]})
    return {"root": root, "nodes": nodes, "berths": berths}


def swift(sites):
    """The Swift table of `sites` (name -> (its JSON, its trace))."""
    lines = [
        "// Generated by tools/rail-depots/extract_real_depot_tracks.py --swift; do not edit by hand.",
        "// The tracks are OpenStreetMap's (© OpenStreetMap contributors, ODbL 1.0).",
        "",
        "extension RealLineDepotTrace {",
    ]
    for name in sorted(sites):
        site, table = sites[name]
        lines.append("    /// %s (%d bytes, sha256 %s)," % (site["source"]["file"], site["source"]["bytes"], site["source"]["sha256"]))
        lines.append("    /// from node %d: %s." % (table["root"], ", ".join("way %d (%d m of %d)" % (b["way"], b["own"], b["length"]) for b in table["berths"])))
        lines.append("    static let %s = RealLineDepotTrace(" % name)
        lines.append("        root: %d," % table["root"])
        lines.append("        nodes: [")
        for node in table["nodes"]:
            lines.append("            Node(%.7f, %.7f, .%s)," % (node["point"][0], node["point"][1], node["level"]))
        lines.append("        ],")
        lines.append("        berths: [")
        for b in table["berths"]:
            lines.append("            Berth(way: %d, nodes: [%s])," % (b["way"], ", ".join(str(i) for i in b["nodes"])))
        lines.append("        ]")
        lines.append("    )")
        lines.append("")
    lines[-1] = "}"
    return "\n".join(lines) + "\n"


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("extract", nargs="?", help="the whole extract (.osm.pbf)")
    parser.add_argument("--site", action="append", default=[], metavar="NAME=S,W,N,E", help="a depot and its box; may repeat")
    parser.add_argument("--out", default=".", help="the folder its JSON goes to")
    parser.add_argument("--shortest", type=float, default=60.0, help="the shortest stabling track, metres")
    parser.add_argument("--swift", nargs="+", metavar="JSON", help="print the Swift table of these sites' JSON instead")
    parser.add_argument("--berths", action="append", default=[], metavar="NAME=ROOT:WAY,WAY", help="with --swift: a site's root node and the stabling tracks it lays, in order")
    parser.add_argument("--suggest", nargs=2, metavar=("JSON", "ROOT"), help="print stabling tracks of this site's JSON to lay from the node ROOT instead")
    parser.add_argument("--count", type=int, default=8, help="with --suggest: how many tracks")
    parser.add_argument("--need", type=float, default=300.0, help="with --suggest: the metres a train stands on at a track's far end")
    parser.add_argument("--apart", type=float, default=4.5, help="with --suggest: the least metres between two trains standing")
    parser.add_argument("--also", default="", metavar="WAY,WAY", help="with --suggest and --swift: ways mapped with no `service` that are a depot's own tracks, read as yard tracks")
    parser.add_argument("--decked", action="append", default=[], metavar="NAME", help="with --swift: a site whose service tracks mapped as tunnels are a yard under a deck, level with the tracks into it: read as on the ground; may repeat")
    arguments = parser.parse_args(argv[1:])
    also = {int(way) for way in arguments.also.split(",") if way}

    def load(path):
        with open(path, encoding="utf-8") as file:
            site = json.load(file)
        decked = os.path.splitext(os.path.basename(path))[0] in arguments.decked
        for track in site["tracks"]:
            if decked and track["kind"] != "main" and track["level"] == "tunnel":
                track["level"] = "surface"
            if track["way"] in also and track["kind"] == "main":
                track["kind"] = "yard"
        return site

    if arguments.suggest:
        site = load(arguments.suggest[0])
        ways = suggest(site, int(arguments.suggest[1]), arguments.count, arguments.need, arguments.apart)
        if len(ways) < arguments.count:
            print("no %d tracks with %.0f m each %.1f m apart from node %s" % (arguments.count, arguments.need, arguments.apart, arguments.suggest[1]), file=sys.stderr)
            return 1
        print("%s:%s" % (arguments.suggest[1], ",".join(str(way) for way in ways)))
        return 0

    if arguments.swift:
        berths = {}
        for entry in arguments.berths:
            name, _, rest = entry.partition("=")
            root, _, ways = rest.partition(":")
            berths[name] = (int(root), [int(way) for way in ways.split(",") if way])
        sites = {}
        for path in arguments.swift:
            site = load(path)
            name = os.path.splitext(os.path.basename(path))[0]
            if name not in berths:
                print("no --berths for %s" % name, file=sys.stderr)
                return 2
            sites[name] = (site, trace(site, *berths[name]))
        sys.stdout.write(swift(sites))
        return 0

    if not arguments.extract or not arguments.site:
        parser.print_usage(sys.stderr)
        return 2
    boxes = {}
    for entry in arguments.site:
        name, _, box = entry.partition("=")
        values = [float(value) for value in box.split(",")]
        if len(values) != 4 or not name.isidentifier():
            print("not a site: %r (NAME=S,W,N,E)" % entry, file=sys.stderr)
            return 2
        boxes[name] = tuple(values)
    found, switches = read(arguments.extract, boxes)
    source = {"file": os.path.basename(arguments.extract), "bytes": os.path.getsize(arguments.extract), "sha256": sha256(arguments.extract)}
    os.makedirs(arguments.out, exist_ok=True)
    for name, site in found.items():
        site["source"] = source
        site["box"] = list(boxes[name])
        classify(site, switches, arguments.shortest)
        path = os.path.join(arguments.out, name + ".json")
        with open(path, "w", encoding="utf-8") as file:
            json.dump(site, file, ensure_ascii=False, indent=1, sort_keys=True)
            file.write("\n")
        print("%s: %d ways, %d land, %d switches, %d stabling tracks -> %s" % (
            name, len(site["tracks"]), len(site["land"]), len(site["switches"]), len(site["stabling"]), path))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
