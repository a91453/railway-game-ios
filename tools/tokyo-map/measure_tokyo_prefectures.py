#!/usr/bin/env python3
"""The prefectures of the Tokyo map (decision 1839) as OpenStreetMap draws
them: whose land each 0.01° cell of the map's box is
(`tokyo_prefecture_cells.json`), each pack's box inside the map's
(`tokyo_packs.json`'s `box`) and, with an extract that has them, the places
of the three capitals (`tokyo_region.json`'s `starts`; Tokyo's own start is
Tokyo Station).

    python3 -I tools/tokyo-map/measure_tokyo_prefectures.py WORK/admin4.pbf [kanto.pbf]
    python3 -I tools/tokyo-map/measure_tokyo_prefectures.py WORK/admin4.pbf --write

`admin4.pbf` is what `build_tokyo_ground.py extract WORK` makes: every
prefecture's border, whole, from Kanto's and Chubu's extracts merged.

Prints what it measured beside what the files hold, and exits 1 when they
differ. `--write` writes the cells; the boxes are written by hand from what
it prints. Measuring needs pyosmium
(`tools/map_pack_common/prefecture_borders.py`).
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import validate_tokyo_packs as tp  # noqa: E402  (puts tools/map_pack_common on the path)
import pack_checks  # noqa: E402
import pack_config  # noqa: E402
import prefecture_borders as borders  # noqa: E402

CAPITALS = {"Yokohama": "横浜市", "Saitama": "さいたま市", "Chiba": "千葉市"}


def measure(extract, places_from=None):
    """(the cells file's value, {folder: box}, {capital: (latitude, longitude)})."""
    region, packs = tp.region(), tp.packs()
    extent = region["extent"]
    members = borders.members(extract)
    boxes, _ = borders.shapes(extract, members, (), extent)
    segments = borders.border_segments(extract, {name: members[name] for name in boxes})
    cells = borders.prefecture_cells(segments, extent)
    names = sorted(boxes)
    value = {
        "_readme": "Which prefecture holds the middle of each 0.01° cell of the Tokyo map's box: rows from the north, each a list of "
                   "[index into prefectures, how many cells] from the west, -1 the sea. A prefecture with no cell only touches the box. "
                   "Written by tools/tokyo-map/measure_tokyo_prefectures.py.",
        "decision": 1839,
        "source": "boundary=administrative, admin_level=4 of https://osmtoday.com/asia/japan/kanto.pbf and chubu.pbf",
        "licence": "ODbL 1.0, © OpenStreetMap contributors",
        "north": extent["north"], "west": extent["west"], "cellDegrees": borders.GRID, "prefectures": names,
        "rows": pack_checks.run_lengths(cells, names),
    }
    pack_boxes = {}
    for pack in pack_config.ordered(packs):
        held = [boxes[name] for name in pack_config.prefectures_of(pack) if name in boxes]
        pack_boxes[pack["folder"]] = borders.rounded(
            (min(b[0] for b in held), max(b[1] for b in held), min(b[2] for b in held), max(b[3] for b in held)), extent)
    places = borders.shapes(places_from, {}, set(CAPITALS.values()), extent)[1] if places_from else {}
    return value, pack_boxes, places


def save(value, path):
    """The cells file, a row of the map to a line."""
    rows = ",\n".join("    " + json.dumps(row, separators=(",", ":")) for row in value["rows"])
    head = json.dumps({key: item for key, item in value.items() if key != "rows"}, ensure_ascii=False, indent=2)
    with open(path, "w", encoding="utf-8") as f:
        f.write(head[:-2] + ',\n  "rows": [\n' + rows + "\n  ]\n}\n")


def main(argv):
    write = "--write" in argv
    paths = [item for item in argv if item != "--write"]
    if len(paths) not in (1, 2):
        sys.exit(__doc__)
    value, boxes, places = measure(*paths)
    if write:
        save(value, tp.CELLS)
    differ = 0
    same = tp.load(os.path.basename(tp.CELLS)) == value
    differ += not same
    counts = dict.fromkeys(["the sea"] + value["prefectures"], 0)
    for row in value["rows"]:
        for index, count in row:
            counts["the sea" if index == pack_checks.SEA else value["prefectures"][index]] += count
    print("cells: " + ", ".join(f"{name} {count}" for name, count in counts.items()) + ("" if same else "  <- the file holds others"))
    for pack in pack_config.ordered(tp.packs()):
        same = pack["box"] == boxes[pack["folder"]]
        differ += not same
        print(f"{pack['folder']} {pack_config.label_of(pack)}: box {boxes[pack['folder']]}" + ("" if same else f"  <- the file holds {pack['box']}"))
    for start in tp.region()["starts"]:
        place = places.get(CAPITALS.get(start["english"]))
        if place is not None:
            place = (round(place[0], 3), round(place[1], 3))
            same = place == (start["latitude"], start["longitude"])
            differ += not same
            print(f"{start['english']}: {place}" + ("" if same else f"  <- the file holds {(start['latitude'], start['longitude'])}"))
    sys.exit(1 if differ else 0)


if __name__ == "__main__":
    main(sys.argv[1:])
