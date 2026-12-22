"""Whether a map's packs are whole, belong to one place each and are small
enough to download (decision 1839): the sizes and the files of every pack
on disk, and whose pack every cell of the map's box is. Standard library
only; each `check_...` returns the problems it found, one sentence each.

Sizes are bytes on disk of the files a pack holds, in decimal megabytes
(1 MB = 1,000,000 bytes) wherever they are printed.
"""
import json
import os

import box_geometry
import pack_config

# No pack may be larger, whatever a region's file says: 110 MB, the
# stricter reading of the limit (110 MiB would be 115,343,360 bytes).
MAX_PACK_BYTES = 110_000_000


def megabytes(size):
    return f"{size / 1e6:.1f} MB"


# MARK: - The files and their sizes

def files_of(packs):
    """{folder: the files its pack must hold}: the base its share of the
    cut files and every shared one, a part its share alone."""
    held = {part["folder"]: list(packs["partFiles"]) for part in packs["parts"]}
    return {packs["base"]["folder"]: list(packs["sharedFiles"]) + list(packs["partFiles"]), **held}


def sizes_on_disk(packs, base_path):
    """{folder: {file: bytes}} of the packs whose folders are there."""
    found = {}
    for part in pack_config.discover_parts(packs, base_path):
        if os.path.isdir(part.path):
            found[part.folder] = {name: os.path.getsize(os.path.join(part.path, name))
                                  for name in sorted(os.listdir(part.path)) if not name.startswith(".")}
    return found


def check_lists(packs):
    """The file lists and the limit of a region's packs."""
    problems = []
    limit = packs.get("maxPackBytes")
    if type(limit) is not int or not 0 < limit <= MAX_PACK_BYTES:
        problems.append(f"maxPackBytes is a whole number of bytes, {MAX_PACK_BYTES} at most, not {limit!r}")
    listed = list(packs["partFiles"]) + list(packs["sharedFiles"])
    for name in sorted({name for name in listed if listed.count(name) > 1}):
        problems.append(f"{name}: listed twice; a file is one pack's or cut among them all")
    if "pack.json" not in packs["sharedFiles"]:
        problems.append("the base pack holds pack.json")
    return problems


def check_files(packs, sizes, required=None):
    """Whether each pack holds its files and no other. `required` names the
    files that must be there already (every one of the lists when `None`);
    the others may still be to come, but are nobody else's."""
    problems = []
    for folder, names in files_of(packs).items():
        there = sizes.get(folder)
        wanted = [name for name in names if required is None or name in required]
        if there is None:
            if wanted:
                problems.append(f"{folder}: the pack is not there")
            continue
        for name in wanted:
            if name not in there:
                problems.append(f"{folder}: {name} is missing")
        for name, size in there.items():
            if name not in names:
                owner = " (the base pack's)" if name in packs["sharedFiles"] else ""
                problems.append(f"{folder}: {name} is not one of its files{owner}")
            elif size == 0:
                problems.append(f"{folder}: {name} is empty")
    return problems


def check_sizes(packs, sizes):
    """Whether each pack, every file in its folder counted, is within the
    region's `maxPackBytes` and `MAX_PACK_BYTES`."""
    stated = packs.get("maxPackBytes")
    limit = min(stated, MAX_PACK_BYTES) if type(stated) is int else MAX_PACK_BYTES
    problems = []
    for folder, files in sizes.items():
        total = sum(files.values())
        if total > limit:
            largest = ", ".join(f"{name} {megabytes(files[name])}" for name in sorted(files, key=files.get, reverse=True)[:3])
            problems.append(f"{folder}: {total} bytes, {total - limit} over the {limit} a pack may be ({largest})")
    return problems


# MARK: - Whose land is whose

SEA = -1


def run_lengths(cells, names):
    """Rows of prefecture names as `[index into names, how many]` runs."""
    rows = []
    for row in cells:
        runs = []
        for name in row:
            index = SEA if name is None else names.index(name)
            if runs and runs[-1][0] == index:
                runs[-1][1] += 1
            else:
                runs.append([index, 1])
        rows.append(runs)
    return rows


class PrefectureCells:
    """`<region>_prefecture_cells.json`: which prefecture holds each cell of
    the map's box, as the region's `measure_...` tool wrote it."""

    def __init__(self, data):
        self.north, self.west, self.cell = data["north"], data["west"], data["cellDegrees"]
        self.names = list(data["prefectures"])
        self.rows = [[index for index, count in runs for _ in range(count)] for runs in data["rows"]]

    @classmethod
    def open(cls, path):
        with open(path, encoding="utf-8") as f:
            return cls(json.load(f))

    def middle(self, row, column):
        """The (longitude, latitude) of a cell's middle."""
        return self.west + (column + 0.5) * self.cell, self.north - (row + 0.5) * self.cell

    def prefecture_at(self, latitude, longitude):
        """The prefecture of a place on the map: its cell's, or at sea the
        nearest cell's that has one, as the tiles are cut."""
        row = min(max(int((self.north - latitude) / self.cell), 0), len(self.rows) - 1)
        column = min(max(int((longitude - self.west) / self.cell), 0), len(self.rows[row]) - 1)
        index = self.rows[row][column]
        if index == SEA:
            _, index = min(((r - row) ** 2 + (c - column) ** 2, held) for r, line in enumerate(self.rows)
                           for c, held in enumerate(line) if held != SEA)
        return self.names[index]


def pack_of_prefecture(packs):
    """{prefecture: the folder of the pack that holds its land}."""
    return {name: pack["folder"] for pack in [packs["base"]] + packs["parts"] for name in pack_config.prefectures_of(pack)}


def check_cells(cells, packs, region):
    """Whether the cells cover the map's box and each is land of a
    prefecture some pack holds, inside that pack's box, or sea."""
    problems = []
    extent = region["extent"]
    wanted = (round((extent["north"] - extent["south"]) / cells.cell), round((extent["east"] - extent["west"]) / cells.cell))
    shape = (len(cells.rows), {len(row) for row in cells.rows})
    if (cells.north, cells.west) != (extent["north"], extent["west"]) or shape != (wanted[0], {wanted[1]}):
        return ["the prefectures' cells are not the map's box: measure them again"]
    owner = pack_of_prefecture(packs)
    boxes = {pack["folder"]: pack["box"] for pack in [packs["base"]] + packs["parts"]}
    count, outside = dict.fromkeys(cells.names, 0), {}
    for r, row in enumerate(cells.rows):
        for c, index in enumerate(row):
            if index == SEA:
                continue
            name = cells.names[index]
            count[name] += 1
            if name in owner and not box_geometry.inside(boxes[owner[name]], cells.middle(r, c)):
                outside[name] = outside.get(name, 0) + 1
    for name in cells.names:
        if name not in owner:
            problems.append(f"{name}: no pack holds its {count[name]} cells of the map")
        elif name in outside:
            problems.append(f"{name}: {outside[name]} of its cells are outside {owner[name]}'s box")
    for name in owner:
        if name not in cells.names:
            problems.append(f"{name}: {owner[name]} holds it, but the map does not reach it")
    return problems


def check_points(points, cells, packs, region):
    """Whether each of `points` ({"name", "latitude", "longitude", "pack"})
    is on the map and in the pack it names."""
    problems = []
    owner = pack_of_prefecture(packs)
    for point in points:
        latitude, longitude = point["latitude"], point["longitude"]
        if not box_geometry.inside(region["extent"], (longitude, latitude)):
            problems.append(f"{point['name']}: it is outside the map's box")
            continue
        prefecture = cells.prefecture_at(latitude, longitude)
        found = owner.get(prefecture)
        if found != point["pack"]:
            problems.append(f"{point['name']}: it is in {prefecture}, {found or 'no pack'}'s, not {point['pack']}'s")
    return problems
