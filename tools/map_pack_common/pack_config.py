"""One region's map as its two files describe it, `<region>_region.json`
(the box, the portals, where a game begins) and `<region>_packs.json` (the
base pack, the parts cut along the prefectures, which files are cut and
which stay whole): reading them, and the checks every region's must pass.
Moved out of `tools/kansai-map/` (decision 1839). Standard library only.

A pack names its own prefecture in `prefecture`. One that holds land of
others too (Tokyo's packs, whose box reaches into four more prefectures)
lists them all in `prefectures`, its own first.
"""
import collections
import json
import os
import re
import sys

import box_geometry as box
import game_portals as portals

Part = collections.namedtuple("Part", "folder path prefecture key")
# Decision 1245's two questions about the regions' edges.
RULINGS = {"mishima", "tsuruga"}


def load(name, folder):
    with open(os.path.join(folder, name), encoding="utf-8") as f:
        return json.load(f)


# MARK: - The box

def edges(extent):
    """A box as (west, south, east, north)."""
    return (extent["west"], extent["south"], extent["east"], extent["north"])


def margin_box(extent, margin):
    """The box and `margin` degrees round it, as (west, south, east, north)."""
    return (round(extent["west"] - margin, 2), round(extent["south"] - margin, 2),
            round(extent["east"] + margin, 2), round(extent["north"] + margin, 2))


# MARK: - The packs

def ordered(packs):
    """Every pack in the game's order: the base, then each part by its `start`."""
    return [packs["base"]] + sorted(packs["parts"], key=lambda part: part["start"])


def prefectures_of(pack):
    """The prefectures whose land a pack holds, its own first."""
    return list(pack.get("prefectures") or [pack["prefecture"]])


def label_of(pack):
    """The prefectures of a pack in the words of `pack.json`'s sources."""
    return "、".join(prefectures_of(pack))


def pack_boxes(packs):
    """Each pack's (folder, (west, south, east, north)), in `ordered`'s order."""
    return [(pack["folder"], edges(pack["box"])) for pack in ordered(packs)]


def discover_parts(packs, base_path, need=None, name="road_levels.dat"):
    """The packs in `ordered`'s order as `Part`s, `key` the name `pack.json`
    lists each one's `name` by: `base_path` first, then the folders beside
    it. With `need`, only the packs holding that file; the base must."""
    root = os.path.dirname(os.path.abspath(base_path))
    base, *rest = ordered(packs)
    found = [Part(base["folder"], os.path.abspath(base_path), label_of(base), name)]
    for part in rest:
        found.append(Part(part["folder"], os.path.join(root, part["folder"]), label_of(part), f"{part['folder']}/{name}"))
    if need is None:
        return found
    if not os.path.isfile(os.path.join(found[0].path, need)):
        sys.exit(f"{os.path.join(found[0].path, need)}: the base pack has no {need}")
    return [part for part in found if os.path.isfile(os.path.join(part.path, need))]


def pack_header(region, packs, catalog, names, decision):
    """The first fields of the `pack.json` the map's pack has: the fields
    the game's packs have (`MapPack.Manifest`, decision 991's `parts`) and
    decision 1245's two."""
    region_id = region["regionID"]
    return {
        "id": packs["base"]["folder"],
        "system": packs["system"],
        "decision": decision,
        "english": packs["english"],
        "chinese": packs["chinese"],
        "extent": dict(region["extent"]),
        "starts": [dict(start) for start in region["starts"]],
        "parts": {part["folder"]: part["prefecture"] for part in packs["parts"]},
        "borderPortals": portals.portals_touching(region_id, catalog),
        "connectedRegionIDs": portals.neighbours(region_id, catalog, names),
    }


# MARK: - The checks

def check_region(region, catalog, names, region_id, line_problems=None):
    """What is wrong with a region's file, one sentence each.
    `line_problems(entry, line)` adds what the region's own lines say of a
    portal of the map's first wave."""
    problems = []
    if region.get("regionID") != region_id or region_id not in names.values():
        problems.append(f"the region is {region_id}, one of the game's")
    extent = region["extent"]
    if not (extent["south"] < extent["north"] and extent["west"] < extent["east"]):
        problems.append("the box is not the right way up")
    touching = portals.portals_touching(region_id, catalog)
    listed = [p["id"] for p in region["portals"]]
    if listed != [p["id"] for p in touching]:
        problems.append("the region's portals are the game's, in the game's order")
    margin = region["portalMarginDegrees"]
    by_id = {p["id"]: p for p in catalog}
    for entry in region["portals"]:
        portal = by_id.get(entry["id"])
        if portal is None:
            continue
        across = portal["toRegion"] if portal["fromRegion"] == region_id else portal["fromRegion"]
        if entry["neighbour"] != across:
            problems.append(f"{entry['id']}: it leads to {across}")
        if not box.inside(extent, portals.portal_point(portal), margin):
            problems.append(f"{entry['id']}: it is not {margin}° or more inside the box")
        if entry["wave"] not in ("first", "later"):
            problems.append(f"{entry['id']}: a wave is first or later")
        line = entry.get("line")
        if entry["wave"] == "first" and not line:
            problems.append(f"{entry['id']}: a portal of the first wave has its line")
        if line:
            if line["system"] not in portal["systemIDs"]:
                problems.append(f"{entry['id']}: {line['system']} does not run through it")
            if line_problems is not None:
                problems += line_problems(entry, line)
    starts = region["starts"]
    if not starts:
        problems.append("the region has nowhere to begin")
    for start in starts:
        if not box.inside(extent, (start["longitude"], start["latitude"])):
            problems.append(f"{start['english']}: it begins outside the box")
    if {ruling["id"] for ruling in region["boundaryRulings"]} != RULINGS:
        problems.append("decision 1245's two questions, Mishima and Tsuruga, are each answered once")
    return problems


def check_packs(packs, region, japan_pack=None):
    """What is wrong with a region's packs, one sentence each. `japan_pack`
    is the `pack.json` of Japan's first map, whose parts say which files a
    part holds (decision 1229)."""
    problems = []
    base = packs["base"]
    folder = base["folder"]
    if not re.fullmatch(r"[a-z]+", folder):
        problems.append("the base pack's folder is lower-case letters")
    if base["assetPackID"] != f"mappack-{folder}":
        problems.append("an asset pack is mappack-<folder> (decision 1229)")
    folders = [part["folder"] for part in packs["parts"]]
    prefectures = [name for pack in [base] + packs["parts"] for name in prefectures_of(pack)]
    if len(set(folders)) != len(folders) or len(set(prefectures)) != len(prefectures):
        problems.append("a part or a prefecture is listed twice")
    for pack in [base] + packs["parts"]:
        if prefectures_of(pack)[0] != pack["prefecture"]:
            problems.append(f"{pack['folder']}: its own prefecture is the first of its prefectures")
    extent = region["extent"]
    starts = region["starts"]
    if base.get("start") != 0:
        problems.append("the base pack's start is the first")
    for part in packs["parts"]:
        name = part["folder"]
        if not name.startswith(folder + "-") or not re.fullmatch(r"[a-z]+-[a-z]+", name):
            problems.append(f"{name}: a part is <base>-<prefecture>")
        if part["assetPackID"] != f"mappack-{name}":
            problems.append(f"{name}: an asset pack is mappack-<folder>")
        if not isinstance(part.get("start"), int) or not 0 < part["start"] < len(starts):
            problems.append(f"{name}: it has no start of its own")
        area = part.get("box")
        if not area or not (extent["south"] <= area["south"] < area["north"] <= extent["north"]
                            and extent["west"] <= area["west"] < area["east"] <= extent["east"]):
            problems.append(f"{name}: its box is not inside the map's")
        elif isinstance(part.get("start"), int) and 0 <= part["start"] < len(starts):
            start = starts[part["start"]]
            if not box.inside(area, (start["longitude"], start["latitude"])):
                problems.append(f"{name}: {start['english']} is not in its prefecture's box")
    used = [base.get("start")] + [part.get("start") for part in packs["parts"]]
    if sorted(used, key=str) != sorted(range(len(starts)), key=str):
        problems.append("each start is one pack's")
    if set(packs["partFiles"]) & set(packs["sharedFiles"]):
        problems.append("a file is either cut along the prefectures or whole in the base pack")
    if japan_pack is not None and os.path.isfile(japan_pack):
        with open(japan_pack, encoding="utf-8") as f:
            japan = json.load(f)
        # Decision 1229: what a part of Japan's map holds, as Kyushu's do.
        cut = sorted({name.split("/", 1)[1] for name in japan["files"] if "/" in name})
        if sorted(packs["partFiles"]) != cut:
            problems.append(f"a part holds {cut}, as Kyushu's parts do")
    return problems


def check_systems(packs, systems):
    """Whether the base pack holds the file of each of the lines' systems."""
    problems = []
    if packs["system"] not in systems:
        problems.append("the pack's own system is one of its lines'")
    missing = [f"{system}.json" for system in systems if f"{system}.json" not in packs["sharedFiles"]]
    if missing:
        problems.append(f"the base pack does not hold {', '.join(missing)}")
    return problems
