#!/usr/bin/env python3
"""The overseas tables of elevated roads' reference points, out of the maps
the game ships.

Decision 2359. The roads are OpenStreetMap's (ODbL 1.0) as the map packs'
`basemap.pmtiles` have them at zoom 14, the tiles the 3D map draws, so each
point lies on the very line the game lays a bridge on. A road there has:

    class    motorway, trunk, primary, secondary, tertiary, minor, service
             (footways and cycleways are left out when the tiles are made,
             and railways are not in this layer)
    ramp     1 on a link road (`_link`)
    brunnel  `bridge` on a bridge
    layer    OSM's `layer`, on bridges of 2 and up only: none is the first

There is no height in them. A point's is its level's storey, ``storey(level)``:
a sign that the road is up on a viaduct there, not a measurement. A surveyed
source replaces `samples_of` alone: anything that gives `overpass_codec.Sample`
goes through the same filter into the same tables.

Only Python's standard library is used, and nothing is fetched:
    python3 -I tools/road-overpass/extract.py --self-test
    python3 -I tools/road-overpass/extract.py --report
    python3 -I tools/road-overpass/extract.py --check
    python3 -I tools/road-overpass/extract.py --write
"""

import argparse
import base64
import collections
import gzip
import json
import math
import pathlib
import struct
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import overpass_codec as codec  # noqa: E402
from overpass_codec import REGION_BOUNDS, Sample  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[2]
PACKS = ROOT / "RailwayGameApp/Resources/MapPacks"

ZOOM = 14
CLASSES = ("motorway", "trunk", "primary", "secondary", "tertiary", "minor", "service")
# How far apart along a bridge it is sampled: under half a 44 m square.
STEP_M = 20.0
# Two bridges' ends this near are one bridge cut at a tile's edge or where a
# tag changes. A tile unit is some 0.5 m.
JOIN_M = 2.0

Bridge = collections.namedtuple("Bridge", "road_class level is_ramp points")


def storey(level):
    """The height that marks a bridge of `level`, metres: the game's own
    storeys (`Map3DRoadBridges.rise(ofLevel:)`, 9 m and 6 m a level), up to
    the 27 m a table keeps. At 5 m a level a point would never hold a deck up
    to its own height: a first-level viaduct would sag from the 9 m where it
    crosses a street to 5 m between two."""
    return float(min(9 + 6 * (max(level, 1) - 1), codec.MAX_RISE_M))


# The map packs' roads

def _varint(data, at):
    value = shift = 0
    while True:
        byte = data[at]
        at += 1
        value |= (byte & 0x7F) << shift
        if byte < 0x80:
            return value, at
        shift += 7


def _varints(data):
    out, at = [], 0
    while at < len(data):
        value, at = _varint(data, at)
        out.append(value)
    return out


def _fields(data):
    """(field number, value or bytes) of a protobuf message."""
    at = 0
    while at < len(data):
        key, at = _varint(data, at)
        wire = key & 7
        if wire == 0:
            value, at = _varint(data, at)
        else:
            if wire == 2:
                length, at = _varint(data, at)
            elif wire in (1, 5):
                length = 8 if wire == 1 else 4
            else:
                raise ValueError(f"wire type {wire}")
            value, at = data[at:at + length], at + length
        yield key >> 3, value


def tile_xy(tile_id, zoom=ZOOM):
    """The column and row of a PMTiles tile id of `zoom`, or None when it is
    of another zoom."""
    first = ((1 << 2 * zoom) - 1) // 3
    d = tile_id - first
    if not 0 <= d < 1 << 2 * zoom:
        return None
    x = y = 0
    for bit in range(zoom):
        side = 1 << bit
        right = 1 & (d // 2)
        up = 1 & (d ^ right)
        if up == 0:
            if right:
                x, y = side - 1 - x, side - 1 - y
            x, y = y, x
        x, y, d = x + side * right, y + side * up, d // 4
    return x, y


def zoom_tiles(archive):
    """((column, row), unzipped bytes) of every zoom-14 tile of a PMTiles v3
    archive."""
    if archive[:8] != b"PMTiles\x03":
        raise ValueError("not a PMTiles v3 archive")
    root, root_length, _, _, leaves, _, tiles = struct.unpack_from("<7Q", archive, 8)

    def directory(offset, length):
        numbers = _varints(gzip.decompress(archive[offset:offset + length]))
        count, numbers = numbers[0], numbers[1:]
        steps, runs, lengths, places = (numbers[k * count:(k + 1) * count] for k in range(4))
        tile_id, before = 0, 0
        for step, run, size, place in zip(steps, runs, lengths, places):
            tile_id += step
            at = before if place == 0 else place - 1
            before = at + size
            if run == 0:
                yield from directory(leaves + at, size)
            else:
                yield tile_id, run, tiles + at, size

    for tile_id, run, at, size in directory(root, root_length):
        for number in range(tile_id, tile_id + run):
            place = tile_xy(number)
            if place:
                yield place, gzip.decompress(archive[at:at + size])


def _clip(a, b, extent):
    """The part of the segment `a` to `b` in the tile's own square, or None."""
    low, high = 0.0, 1.0
    for start, end in zip(a, b):
        step = end - start
        for room, way in ((start, -step), (extent - start, step)):
            if way == 0:
                if room < 0:
                    return None
            elif way > 0:
                high = min(high, room / way)
            else:
                low = max(low, room / way)
    if low >= high:
        return None
    return tuple(tuple(s if t == 0 else e if t == 1 else s + (e - s) * t for s, e in zip(a, b)) for t in (low, high))


def tile_bridges(data, column, row):
    """The road bridges of one tile, cut to its own square (tiles overlap a
    little past their edges), their points in degrees (lat, lon)."""
    across = 1 << ZOOM
    found = []
    for number, blob in _fields(data):
        if number != 3:
            continue
        name, keys, values, features, extent = "", [], [], [], 4096
        for field, value in _fields(blob):
            if field == 1:
                name = value.decode()
            elif field == 2:
                features.append(value)
            elif field == 3:
                keys.append(value.decode())
            elif field == 4:
                # Strings (1) and whole numbers (4 int, 5 uint, 6 zigzag) are all the maps have.
                kind, held = next(_fields(value))
                values.append(held.decode() if kind == 1 else held if kind in (4, 5) else (held >> 1) ^ -(held & 1) if kind == 6 else None)
            elif field == 5:
                extent = value
        if name != "transportation":
            continue

        def degrees(point):
            x, y = (column + point[0] / extent) / across, (row + point[1] / extent) / across
            return math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * y)))), x * 360 - 180

        for feature in features:
            parts = dict(_fields(feature))
            tags = _varints(parts.get(2, b""))
            tags = {keys[k]: values[v] for k, v in zip(tags[::2], tags[1::2])}
            if parts.get(3) != 2 or tags.get("brunnel") != "bridge" or tags.get("class") not in CLASSES:
                continue
            # As Map3DBaseMap.bridgeLevel(_:) reads it.
            level = min(max(int(tags.get("layer") or 1), 1), 5)
            geometry, at, x, y, lines = _varints(parts.get(4, b"")), 0, 0, 0, []
            while at < len(geometry):
                command, count = geometry[at] & 7, geometry[at] >> 3
                at += 1
                for _ in range(count if command in (1, 2) else 0):
                    x += (geometry[at] >> 1) ^ -(geometry[at] & 1)
                    y += (geometry[at + 1] >> 1) ^ -(geometry[at + 1] & 1)
                    at += 2
                    if command == 1:
                        lines.append([])
                    lines[-1].append((x, y))
            for line in lines:
                run = []
                for a, b in zip(line, line[1:]):
                    piece = _clip(a, b, extent)
                    if piece is None:
                        continue
                    if run and run[-1] != piece[0]:
                        found.append(Bridge(tags["class"], level, bool(tags.get("ramp")), [degrees(p) for p in run]))
                        run = []
                    run += piece if not run else piece[1:]
                if len(run) >= 2:
                    found.append(Bridge(tags["class"], level, bool(tags.get("ramp")), [degrees(p) for p in run]))
    return found


def pack_folders(system):
    """A map's base pack and its prefectures' parts."""
    return sorted(folder for folder in PACKS.iterdir()
                  if (folder.name == system or folder.name.startswith(system + "-")) and (folder / "basemap.pmtiles").is_file())


def stations_of(system):
    """The (lat, lon) of every station of a map."""
    features = json.loads((PACKS / system / "track_stations.geojson").read_text(encoding="utf-8"))["features"]
    return sorted({(f["geometry"]["coordinates"][1], f["geometry"]["coordinates"][0]) for f in features})


# Bridges into samples

def _metres(origin, point):
    """East and north of `origin`, both (lat, lon), over a short way."""
    return ((point[1] - origin[1]) * codec.METRES_PER_DEGREE * math.cos(math.radians(origin[0])),
            (point[0] - origin[0]) * codec.METRES_PER_DEGREE)


def chains(bridges):
    """The bridges joined end to end into whole viaducts, each a list of
    bridges in their order and way along it. A tile's edge, a change of level
    or of class does not end a viaduct. Where several ends meet, the two that
    run on straightest are one road; a turn of 60 degrees or more is another."""
    bridges = sorted(bridges, key=lambda b: (b.points, b.road_class, b.level))
    ends = []
    for number, bridge in enumerate(bridges):
        for side, points in enumerate((bridge.points, bridge.points[::-1])):
            away = next((v for v in (_metres(points[0], p) for p in points[1:]) if math.hypot(*v) >= 0.5), None)
            size = math.hypot(*away) if away else 0
            ends.append((points[0], (away[0] / size, away[1] / size) if size else None))
    squares = collections.defaultdict(list)

    def square(point):
        row = math.floor(point[0] * codec.METRES_PER_DEGREE / JOIN_M)
        middle = math.radians((row + 0.5) * JOIN_M / codec.METRES_PER_DEGREE)
        return row, point[1] * codec.METRES_PER_DEGREE * math.cos(middle) / JOIN_M

    for end, (point, _) in enumerate(ends):
        row, column = square(point)
        squares[row, math.floor(column)].append(end)
    pairs = []
    for end, (point, way) in enumerate(ends):
        if way is None:
            continue
        for row in range(square(point)[0] - 1, square(point)[0] + 2):
            middle = math.radians((row + 0.5) * JOIN_M / codec.METRES_PER_DEGREE)
            column = math.floor(point[1] * codec.METRES_PER_DEGREE * math.cos(middle) / JOIN_M)
            for other in (o for c in range(column - 1, column + 2) for o in squares.get((row, c), ())):
                if other <= end or other // 2 == end // 2 or ends[other][1] is None:
                    continue
                if math.hypot(*_metres(point, ends[other][0])) > JOIN_M:
                    continue
                turn = way[0] * ends[other][1][0] + way[1] * ends[other][1][1]
                if turn < -0.5:
                    pairs.append((round(turn, 6), end, other))
    joined = {}
    for _, a, b in sorted(pairs):
        if a not in joined and b not in joined:
            joined[a], joined[b] = b, a

    found, seen = [], set()

    def walk(end):
        """The bridges from `end` of one of them on, until an open end."""
        run = []
        while end is not None and end // 2 not in seen:
            seen.add(end // 2)
            bridge = bridges[end // 2]
            run.append(bridge if end % 2 == 0 else bridge._replace(points=bridge.points[::-1]))
            end = joined.get(end ^ 1)
        return run

    # From the open ends first; what is left are rings.
    for end in [e for e in range(len(ends)) if e not in joined] + list(range(0, len(ends), 2)):
        if end // 2 not in seen:
            found.append(walk(end))
    return found


def samples_of(bridges, height=storey):
    """`overpass_codec.Sample`s every 20 m along the road bridges, the main
    roads' and the links' each by themselves; `height` gives a level's."""
    samples = []
    for is_ramp in (False, True):
        for number, chain in enumerate(chains([b for b in bridges if b.is_ramp == is_ramp])):
            travelled, due = 0.0, 0.0
            for bridge in chain:
                for a, b in zip(bridge.points, bridge.points[1:]):
                    step = math.hypot(*_metres(a, b))
                    while due <= travelled + step and step > 0:
                        t = (due - travelled) / step
                        samples.append(Sample((is_ramp, number), a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t,
                                              height(bridge.level), is_ramp))
                        due += STEP_M
                    travelled += step
    return samples


# The tables in the two apps

Table = collections.namedtuple("Table", "region system name constant")
Output = collections.namedtuple("Output", "file title tables")
OUTPUTS = (
    Output("Kansai", "Kansai", (Table("kansai", "kansai", "kansai", "KANSAI"),)),
    Output("Kyushu", "Kyushu and Yamaguchi, west and east of 131.10° E", (
        Table("kyushu-west", "fukuoka", "kyushuWest", "KYUSHU_WEST"),
        Table("kyushu-east-yamaguchi", "fukuoka", "kyushuEastYamaguchi", "KYUSHU_EAST_YAMAGUCHI"))),
    Output("HongKong", "Hong Kong", (Table("hongkong", "hongkong", "hongKong", "HONG_KONG"),)),
    Output("Rovaniemi", "Rovaniemi", (Table("rovaniemi", "rovaniemi", "rovaniemi", "ROVANIEMI"),)),
)
SWIFT_FOLDER = ROOT / "Sources/GamePresentation"
KOTLIN_FOLDER = ROOT / "Android/app/src/main/kotlin/io/github/a91453/railwaygame"
# A string of a class file holds 65,535 bytes.
KOTLIN_LINES = 400


def extract():
    """{table name: (its bytes, `overpass_codec.Filtered`)} of the five."""
    samples, found = {}, {}
    for output in OUTPUTS:
        for table in output.tables:
            if table.system not in samples:
                bridges = [bridge for folder in pack_folders(table.system)
                           for place, data in zoom_tiles((folder / "basemap.pmtiles").read_bytes())
                           for bridge in tile_bridges(data, *place)]
                samples[table.system] = samples_of(bridges), stations_of(table.system)
            region = REGION_BOUNDS[table.region]
            kept = codec.filter_overpass_points(*samples[table.system], region)
            raw = codec.encode_cells(kept.points, region)
            if codec.encode_cells(codec.decode_bytes(raw, region), region) != raw:
                raise ValueError(f"{table.region}: not the same bytes when read back")
            found[table.name] = raw, kept
    return found


def swift_source(output, found):
    text = ["/// Decision 2359: the reference points of the elevated roads of", f"/// {output.title},",
            "/// ``Map3DRoadOverpassControlPoints``' own form. Made by",
            "/// `tools/road-overpass/extract.py` out of the game's base map",
            "/// (© OpenStreetMap contributors, ODbL 1.0): change it there.",
            "extension Map3DRoadOverpassControlPoints {"]
    for number, table in enumerate(output.tables):
        raw, kept = found[table.name]
        text += [""] * (number > 0) + [f"    /// {len(kept.points):,} points.", f'    static let {table.name} = """']
        text += ["        " + line for line in codec.format_swift_base64(raw).split("\n")] + ['        """']
    return "\n".join(text + ["}", ""])


def kotlin_source(output, found):
    text = ["package io.github.a91453.railwaygame", "", "/**",
            f" * Decision 2359: the reference points of the elevated roads of {output.title}, the same text as",
            f" * `Map3DRoadOverpassControlPoints+{output.file}.swift`. Made by `tools/road-overpass/extract.py` out of the",
            " * game's base map (© OpenStreetMap contributors, ODbL 1.0): change it there.", " */",
            f"internal object Map3DRoadOverpassControlPoints{output.file} {{"]
    for number, table in enumerate(output.tables):
        raw, kept = found[table.name]
        lines = codec.format_swift_base64(raw).split("\n")
        text += [""] * (number > 0) + [f"    /** {len(kept.points):,} points, in pieces a class file can hold. */",
                                       f"    val {table.constant}: List<String> = listOf("]
        for at in range(0, len(lines), KOTLIN_LINES):
            text += ['        """'] + ["        " + line for line in lines[at:at + KOTLIN_LINES]] + ['        """,']
        text.append("    )")
    return "\n".join(text + ["}", ""])


def sources(found):
    """{path: text} of the files the two apps read."""
    out = {}
    for output in OUTPUTS:
        out[SWIFT_FOLDER / f"Map3DRoadOverpassControlPoints+{output.file}.swift"] = swift_source(output, found)
        out[KOTLIN_FOLDER / f"Map3DRoadOverpassControlPoints{output.file}.kt"] = kotlin_source(output, found)
    return out


def report(found):
    for name, (raw, kept) in found.items():
        cells, at = 0, 0
        while at < len(raw):
            cells, at = cells + 1, at + 4 + raw[at + 3] * 3
        print(f"{name}: {len(kept.points):,} points, {cells:,} squares, {len(raw):,} bytes, {len(base64.b64encode(raw)):,} base64 characters")
        print(f"  heights: {dict(sorted(collections.Counter(int(p.rise) for p in kept.points).items()))}")
        print(f"  dropped: {dict(kept.dropped)}; squares too full: {len(kept.capped)}")


# The commands

def self_test():
    """Raise unless Taiwan's table comes out of the codec to the byte, the
    regions are apart, and the tables in the apps are whole, clear of the
    edge squares and the same in both. Returns lines to print."""
    counts = codec.verify_taiwan((SWIFT_FOLDER / "Map3DRoadOverpassControlPoints.swift").read_text(encoding="utf-8"))
    lines = [f"taiwan: {counts['points']:,} points, every byte the same"]
    if codec.overlapping_regions():
        raise ValueError(f"regions over each other: {codec.overlapping_regions()}")
    lines.append(f"regions: {len(REGION_BOUNDS)}, none over another")
    for output in OUTPUTS:
        swift = (SWIFT_FOLDER / f"Map3DRoadOverpassControlPoints+{output.file}.swift").read_text(encoding="utf-8")
        kotlin = (KOTLIN_FOLDER / f"Map3DRoadOverpassControlPoints{output.file}.kt").read_text(encoding="utf-8")
        for table in output.tables:
            region = REGION_BOUNDS[table.region]
            text = codec.read_swift_table(swift, table.name)
            pieces = kotlin.split(f"val {table.constant}: List<String> = listOf(\n")[1].split("\n    )\n")[0].split('"""')[1::2]
            if [line.strip() for piece in pieces for line in piece.strip().split("\n")] != text:
                raise ValueError(f"{table.name}: Kotlin's text is not Swift's")
            raw = base64.b64decode("".join(text), validate=True)
            points = codec.decode_bytes(raw, region)
            # Refuses edge squares and more points than a square counts.
            if codec.encode_cells(points, region) != raw:
                raise ValueError(f"{table.name}: not the same bytes when encoded again")
            if len({(p.lat, p.lon) for p in points}) != len(points):
                raise ValueError(f"{table.name}: a point comes twice")
            if not all(codec.MIN_RISE_M <= p.rise <= codec.MAX_RISE_M for p in points):
                raise ValueError(f"{table.name}: a height outside 5 to 27 m")
            lines.append(f"{table.name}: {len(points):,} points, every byte the same, edge squares empty, Swift and Kotlin alike")
    return lines


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    what = parser.add_mutually_exclusive_group(required=True)
    what.add_argument("--self-test", action="store_true", help="check the codec, the regions and the tables in the apps; reads no map")
    what.add_argument("--report", action="store_true", help="make the tables out of the maps and count them; writes nothing")
    what.add_argument("--check", action="store_true", help="make them and compare them with the apps' files")
    what.add_argument("--write", action="store_true", help="make them and write the apps' files")
    options = parser.parse_args(argv)
    try:
        if options.self_test:
            print("\n".join(self_test()))
            return 0
        found = extract()
        report(found)
        for path, text in sources(found).items() if options.check or options.write else ():
            if options.write:
                path.write_text(text, encoding="utf-8")
            elif path.read_text(encoding="utf-8") != text:
                raise ValueError(f"{path.relative_to(ROOT)} is not what the maps give")
    except (OSError, ValueError, IndexError) as error:
        print(f"FAILED: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
