"""`pack.json` of a map of Japan cut along the prefectures: every file the
base pack and its parts hold, with its size, where it comes from and its
licence (moved out of `tools/kansai-map/`, decision 1839). Standard library
only.
"""
import json
import os

import pack_config

OSM, OURS = "OpenStreetMap", "this project"
OSM_LICENCE = "© OpenStreetMap contributors, ODbL 1.0"
# The ground's licences, listed once its files are in the pack
# (`build_<region>_ground.py`); the words are Kyushu's `pack.json`'s.
GROUND_LICENCES = {
    "e-Stat (Statistics Bureau of Japan)": "「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成 "
                                           "(e-Stat terms of use, Government of Japan Standard Terms of Use 2.0, compatible with CC BY 4.0)",
    "GSI elevation tiles": "国土地理院の標高タイルを加工して作成 (国土地理院コンテンツ利用規約, compatible with CC BY 4.0)",
}
PLACE_NAME_LICENCES = {
    "Ministry of Internal Affairs and Communications": "National Local Government Codes (000925835.xlsx), Ministry of Internal Affairs and Communications, PDL 1.0",
    "Japan Post": "Postal code romanizations and kana readings (utf_ken_all.zip, KEN_ALL_ROME.zip), Japan Post (copyright waived)",
    "Wikidata": "Wikidata municipality labels (P429), CC0 1.0",
}


def ground_sources(builder):
    """The sources of the ground's files (a region's `sharedFiles` and
    `partFiles` that are not the railways'), as Kyushu's `pack.json` words
    them; `builder` is the region's ground tool."""
    return {
        "heights.dat": {"heights (the mean of the model's pixels in each 1.875 arc-second cell)": "GSI elevation tiles"},
        "terrain.pmtiles": {"heights (heights.dat, Terrarium-encoded)": "GSI elevation tiles"},
        "water.json": {"water (the sea, rivers and ponds)": OSM, "steep (slopes over 30 %)": "GSI elevation tiles"},
        "population.json": {"runs (residents, 2020 Population Census, 500 m grid, spread over 7.5 arc-second cells)": "e-Stat (Statistics Bureau of Japan)",
                            "jobs (workers, 2021 Economic Census for Business Activity, 500 m grid, by industry)": "e-Stat (Statistics Bureau of Japan)"},
        "place_names.json": {
            "municipality and ward boundaries and locality centroids (2020 Population Census small-area boundaries, dissolved by code)": "e-Stat (Statistics Bureau of Japan)",
            "municipal codes and official kana readings": "Ministry of Internal Affairs and Communications",
            "locality romanizations and kana readings": "Japan Post",
            "multilingual municipality labels (P429)": "Wikidata",
            "dissolve, Hepburn conversion, Traditional Chinese conversion and simplification": OURS,
        },
        "cab_stations.bin": {"offline pre-synthesized station name audio (open-weight MIT/Apache 2.0 and author-owned synthetic voice)": OURS},
        "cab_stations_index.json": {"offline pre-synthesized station name audio (open-weight MIT/Apache 2.0 and author-owned synthetic voice)": OURS},
        "no_build.json": {"the airports, military land, cemeteries, golf courses, railway land and the airports' buildings "
                          "(tools/no-build-land/build_no_build.py)": OSM},
        "airfields.json": {"runways, taxiways, aprons, stands, control tower (tools/airfields/build_airfields.py)": OSM},
        "basemap.pmtiles": {f"roads, water, land cover, parks, boundaries, place names ({builder} basemap)": OSM,
                            "the coast closed along the extract's edge": OURS},
        "buildings.pmtiles": {f"outlines, uses, tagged storeys and heights ({builder} buildings)": OSM,
                              "storeys not tagged (from the tagged buildings and population.json)": OURS},
        "road_levels.dat": {"elevations along each street (GSI 1 m / 5 m / 10 m elevation tiles)": "GSI elevation tiles",
                            "which roads are drawn": OSM, "the smoothing, the 0.00008 degree cells and the fade": OURS},
    }


# Decision 2186: of the file `OVERVIEW_FILE` the tiles of zooms 0 to
# `OVERVIEW_MAX_ZOOM`, the whole map's seen from far out, are all the base
# pack's, the one a player always has. The other files are cut at every zoom.
OVERVIEW_FILE, OVERVIEW_MAX_ZOOM = "basemap.pmtiles", 8
CUT_BY = "(tools/fukuoka-map/split_prefectures.py)"


def with_prefecture(name, sources, prefecture=None, overview=OVERVIEW_MAX_ZOOM):
    """The sources of the ground's file `name`, and which tiles a pack's
    share of a cut file holds. `name` is as `pack.json` lists it: a part's
    with its folder. What `sources` said of a share before is left out."""
    found = {words: source for words, source in sources.items() if CUT_BY not in words}
    file = os.path.basename(name)
    if not prefecture or file == "road_levels.dat":
        return found
    tiles = "the tiles"
    if file == OVERVIEW_FILE:
        tiles += f" of zoom {overview + 1} and closer"
        if file == name:
            found[f"every tile of zooms 0 to {overview} {CUT_BY}"] = OSM
    found[f"{tiles} whose middle {prefecture} holds, or is nearest {CUT_BY}"] = OSM
    return found


def save(path, manifest):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")


def write_manifest(pack, packs, header, sources_of, licences, readme):
    """`pack.json`: `header`'s fields (`pack_config.pack_header`), then what
    the base pack's folder and its parts' folders beside it hold.
    `sources_of(name, prefecture)` says where a file comes from; `licences`
    are the railways', the ground's added once its files are there."""
    files = {}
    for name in sorted(os.listdir(pack)):
        if name != "pack.json" and not name.startswith("."):
            # The base pack's share of the files cut by prefecture.
            share = pack_config.label_of(packs["base"]) if name in packs["partFiles"] else None
            files[name] = {"bytes": os.path.getsize(os.path.join(pack, name)), "sources": sources_of(name, share)}
    for part in packs["parts"]:
        folder = os.path.join(os.path.dirname(os.path.abspath(pack)), part["folder"])
        if not os.path.isdir(folder):
            continue
        for name in sorted(os.listdir(folder)):
            if not name.startswith("."):
                files[f"{part['folder']}/{name}"] = {"bytes": os.path.getsize(os.path.join(folder, name)),
                                                    "sources": sources_of(f"{part['folder']}/{name}", pack_config.label_of(part))}
    words = dict(licences)
    if any(os.path.basename(name) in GROUND_FILES for name in files):
        words.update(GROUND_LICENCES)
    if "place_names.json" in files:
        words.update(PLACE_NAME_LICENCES)
    manifest = {
        "id": header["id"], "system": header["system"], "decision": header["decision"],
        "english": header["english"], "chinese": header["chinese"],
        "_readme": readme,
        "bytes": sum(entry["bytes"] for entry in files.values()),
        "extent": header["extent"], "starts": header["starts"],
        "licences": words,
        "files": files,
        "parts": header["parts"],
        "borderPortals": header["borderPortals"], "connectedRegionIDs": header["connectedRegionIDs"],
    }
    save(os.path.join(pack, "pack.json"), manifest)
    return manifest


def manifest_order(packs):
    """The order `write_manifest` lists files in: the base pack's by name,
    then each part's, in the packs' order."""
    rank = {part["folder"]: n + 1 for n, part in enumerate(packs["parts"])}

    def key(item):
        index, name = item
        folder, _, rest = name.rpartition("/")
        if not folder:
            return (0, name, index)
        return (rank.get(folder, len(rank) + 1), rest if folder in rank else "", index)
    return key


def refresh_file(pack, packs, name, sources_of):
    """`pack.json` with every pack's `name` as it is on disk now: the
    earlier entries dropped, one entry for each file there, with its
    sources and its size; the other files' entries kept as they are, in
    `write_manifest`'s order, and `bytes` their sum again."""
    path = os.path.join(pack, "pack.json")
    with open(path, encoding="utf-8") as f:
        manifest = json.load(f)
    files = {key: entry for key, entry in manifest.get("files", {}).items() if os.path.basename(key) != name}
    for part in pack_config.discover_parts(packs, pack, name=name):
        there = os.path.join(part.path, name)
        if os.path.isfile(there):
            files[part.key] = {"bytes": os.path.getsize(there), "sources": sources_of(part.key, part.prefecture)}
    order = manifest_order(packs)
    manifest["files"] = {key: files[key] for _, key in sorted(enumerate(files), key=order)}
    manifest["bytes"] = sum(entry["bytes"] for entry in manifest["files"].values())
    if any(os.path.basename(key) == name for key in files):
        licences = manifest.setdefault("licences", {})
        for source, words in GROUND_LICENCES.items():
            licences.setdefault(source, words)
    save(path, manifest)
    return manifest


GROUND_FILES = frozenset(ground_sources(""))
