#!/usr/bin/env python3
"""The six prefectures of the Kansai map (decision 1257) as OpenStreetMap
draws them: each one's box inside the map's (`kansai_packs.json`'s `box`,
which says where a part's tiles can lie) and the place of each
prefecture's capital (`kansai_region.json`'s `starts`).

    python3 -I tools/kansai-map/measure_kansai_prefectures.py kansai.pbf

Prints what it measured beside what the two files hold, and exits 1 when
they differ: the files are written by hand from this, so the numbers in
them have a measurement behind them.

The borders are `boundary=administrative`, `admin_level=4` relations
(大阪府, 京都府, 兵庫県, 奈良県, 滋賀県, 和歌山県), read whole from
osmtoday.com's Kansai extract, as `tools/fukuoka-map/split_prefectures.py`
reads Kyushu's. A prefecture on the sea has its border out at sea, and
some reach beyond the map, so a box is that of the border's parts inside
the map's box, rounded outward to 0.01°. A capital
is OpenStreetMap's `place` node of the city, rounded to 0.001° (some
100 m), as Kyushu's starts are.
"""
import math
import os
import sys

import osmium

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kansai_contracts as kc  # noqa: E402
import kansai_geometry as kg  # noqa: E402

CAPITALS = {"大阪府": "大阪市", "京都府": "京都市", "兵庫県": "神戸市", "奈良県": "奈良市", "滋賀県": "大津市", "和歌山県": "和歌山市"}


class Borders(osmium.SimpleHandler):
    def __init__(self, names):
        super().__init__()
        self.names, self.members = names, {}

    def relation(self, r):
        tags = dict(r.tags)
        if tags.get("boundary") == "administrative" and tags.get("admin_level") == "4" and tags.get("name") in self.names:
            self.members[tags["name"]] = {m.ref for m in r.members if m.type == "w"}


def shapes(extract, members, cities, extent):
    """Each prefecture's (south, north, west, east) inside the map's box
    and each city's place."""
    # A way between two prefectures is both's.
    of = {}
    for name, refs in members.items():
        for ref in refs:
            of.setdefault(ref, []).append(name)
    boxes, places = {}, {}
    ways = osmium.FileProcessor(extract).with_locations().with_filter(osmium.filter.EntityFilter(osmium.osm.WAY)) \
        .with_filter(osmium.filter.IdFilter(list(of)).enable_for(osmium.osm.WAY))
    for w in ways:
        points = [(n.lon, n.lat) for n in w.nodes]
        kept = [end for a, b in zip(points, points[1:]) for end in (kg.clip_segment(a, b, extent) or ())]
        if not kept:
            continue
        lats, lons = [p[1] for p in kept], [p[0] for p in kept]
        for name in of[w.id]:
            box = boxes.setdefault(name, [90.0, -90.0, 180.0, -180.0])
            box[0], box[1] = min(box[0], *lats), max(box[1], *lats)
            box[2], box[3] = min(box[2], *lons), max(box[3], *lons)
    nodes = osmium.FileProcessor(extract).with_filter(osmium.filter.EntityFilter(osmium.osm.NODE)) \
        .with_filter(osmium.filter.KeyFilter("place"))
    for n in nodes:
        if n.tags.get("place") == "city" and n.tags.get("name") in cities:
            places[n.tags["name"]] = (n.location.lat, n.location.lon)
    return boxes, places


def measure(extract, extent):
    borders = Borders(set(CAPITALS))
    borders.apply_file(extract, filters=[osmium.filter.EntityFilter(osmium.osm.RELATION)])
    missing = sorted(set(CAPITALS) - set(borders.members))
    if missing:
        sys.exit(f"OpenStreetMap's extract has no border of {missing}")
    boxes, places = shapes(extract, borders.members, set(CAPITALS.values()), extent)
    out = {}
    for name, (south, north, west, east) in boxes.items():
        out[name] = {
            "box": {"north": min(extent["north"], math.ceil(north * 100) / 100), "south": max(extent["south"], math.floor(south * 100) / 100),
                    "west": max(extent["west"], math.floor(west * 100) / 100), "east": min(extent["east"], math.ceil(east * 100) / 100)},
            "capital": places.get(CAPITALS[name]),
        }
    return out


def main(extract):
    region, packs = kc.load("kansai_region.json"), kc.load("kansai_packs.json")
    measured = measure(extract, region["extent"])
    differ = 0
    for pack in [packs["base"]] + packs["parts"]:
        found = measured[pack["prefecture"]]
        start = region["starts"][pack["start"]]
        capital = found["capital"]
        place = (round(capital[0], 3), round(capital[1], 3)) if capital else None
        same = found["box"] == pack.get("box") and place == (start["latitude"], start["longitude"])
        differ += not same
        print(f"{pack['folder']} {pack['prefecture']}: box {found['box']}, {CAPITALS[pack['prefecture']]} at {place}"
              + ("" if same else f"  <- the files hold {pack.get('box')} and {(start['latitude'], start['longitude'])}"))
    sys.exit(1 if differ else 0)


if __name__ == "__main__":
    main(*sys.argv[1:])
