#!/usr/bin/env python3
"""The Kansai map's surveyed street levels (`road_levels.dat`), Fukuoka's
(`tools/fukuoka-map/build_fukuoka_road_levels.py`, decision 1223) pointed
at the six packs of `kansai_packs.json` (decision 1257).

    python3 -I tools/kansai-map/build_kansai_road_levels.py fetch <dem_dir> [--pack <folder>] [--urban-1m] [--workers N]
    python3 -I tools/kansai-map/build_kansai_road_levels.py build <dem_dir> [--pack <folder>] [--qa-dir <dir>]

`--pack` is the base pack's folder (`MapPacks/kansai`, the default); the
five parts are the folders beside it that `kansai_packs.json` names.

`fetch` saves GSI's elevation tiles (標高タイル,
https://maps.gsi.go.jp/development/demtile.html) over the map's box
(`kansai_region.json`, 34.15..35.80 N, 135.00..136.46 E) into `<dem_dir>`
as `<layer>_<z>_<x>_<y>.png`, the names `fetch_gsi_dem.py` and
`GSITileSampler` use, pack by pack in `kansai_packs.json`'s order (Osaka's
first, so a run that stops half way has made the base pack's):

1. the 10 m model (`dem_png`, zoom 14) over the whole box; a tile GSI does
   not have is the sea, and no finer tile under it is asked for;
2. the 5 m models (`dem5a_png`, then `dem5b_png`, then `dem5c_png`, zoom
   15) where the 10 m tile above is land and `water.json` is not all water;
3. with `--urban-1m`, the 1 m laser survey (`dem1a_png`, zoom 17) over the
   six cities the map begins in (`kansai_region.json`'s `starts`: Osaka,
   Kyoto, Kobe, Nara, Otsu, Wakayama), `URBAN_HALF` round each.

A tile already saved is not asked for again, and one GSI answered 404 for
is remembered as `<layer>_<z>_<x>_<y>.none`, so a run that stopped goes on
from where it was. Each tile is written whole or not at all.

`build` reads the ground roads (`transportation`, no bridges or tunnels) of
all six packs' `basemap.pmtiles`, leaves out water (`water.json`), samples
each street every 2 m from the 1 m tiles where there are some, else the
5 m, else the 10 m (`GSITileSampler`), smooths each profile over 30 m,
fades its ends, blends twice over 5 x 5 cells and writes each pack's
sparse `STRL` v2 `road_levels.dat`
(`tools/real-world-population/road_levels_grid.py`'s
`BandedRoadRasterizer`), then lists them in `MapPacks/kansai/pack.json`
(`refresh_manifest`) with `extract_kansai_runs.py`'s sources and byte
counts: `road_levels.dat` for Osaka's, `kansai-<prefecture>/road_levels.dat`
for each part's. `--qa-dir` draws four of Kansai's slopes and city centres
as SVG (`QA_SPOTS`).

`fetch` needs Python alone. `build` needs what Fukuoka's builder does:
`numpy`, `imagecodecs`, `scipy` and `mapbox_vector_tile`.

Licence: 国土地理院コンテンツ利用規約 (compatible with CC BY 4.0), with the
credit 「国土地理院の標高タイルを加工して作成」; the roads are
OpenStreetMap's (ODbL 1.0).
"""
import argparse
import bisect
import collections
import json
import math
import os
import struct
import sys
import time
import urllib.error
import urllib.request
from xml.sax.saxutils import escape

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
REPO = os.path.dirname(TOOLS)
PACK = os.path.join(REPO, "RailwayGameApp", "Resources", "MapPacks", "kansai")
sys.path.insert(0, HERE)

URL = "https://cyberjapandata.gsi.go.jp/xyz/{layer}/{z}/{x}/{y}.png"
# The layers and zooms `GSITileSampler` reads (`build_fukuoka_road_levels.py`).
ONE_LAYER, ONE_ZOOM = "dem1a_png", 17
FIVE_LAYERS, FIVE_ZOOM = ("dem5a_png", "dem5b_png", "dem5c_png"), 15
TEN_LAYER, TEN_ZOOM = "dem_png", 14
# A margin past the box, in degrees, as `fetch_gsi_dem.py`'s.
MARGIN = 0.01
WORKERS = 6
TRIES = 4
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
# Half the width and height, in degrees of longitude and latitude, of the
# 1 m tiles asked for round each city the map begins in: each city's
# centre and its nearest hills (Kobe's Kitano, Kyoto's Higashiyama).
URBAN_HALF = {
    "Osaka": (0.10, 0.08),
    "Kyoto": (0.07, 0.07),
    "Kobe": (0.09, 0.05),
    "Nara": (0.05, 0.04),
    "Otsu": (0.05, 0.04),
    "Wakayama": (0.05, 0.04),
}
# The QA figures: (file name, title, west, south, east, north).
QA_SPOTS = (
    ("kobe_sannomiya_kitanozaka", "Kobe Sannomiya - Kitano-zaka", 135.183, 34.688, 135.200, 34.705),
    ("kyoto_higashiyama_kiyomizuzaka", "Kyoto Higashiyama - Kiyomizu-zaka", 135.770, 34.990, 135.790, 35.006),
    ("osaka_umeda_nakanoshima", "Osaka Umeda - Nakanoshima", 135.485, 34.688, 135.505, 34.708),
    ("ikoma_nara_basin_rim", "Ikoma - the Nara Basin's rim", 135.680, 34.665, 135.740, 34.705),
)
ROADS_PER_BATCH = 300_000

Part = collections.namedtuple("Part", "folder path prefecture key")


def load(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as f:
        return json.load(f)


# MARK: - The packs and the box

def region_box():
    """`kansai_region.json`'s extent as (west, south, east, north)."""
    e = load("kansai_region.json")["extent"]
    return (e["west"], e["south"], e["east"], e["north"])


def discover_parts(pack, need=None):
    """The six packs in `kansai_packs.json`'s order: `pack` (Osaka's base)
    first, then each part by its `start`, from the folders beside `pack`.
    With `need`, only the packs holding that file; the base must."""
    packs = load("kansai_packs.json")
    root = os.path.dirname(os.path.abspath(pack))
    base = packs["base"]
    found = [Part(base["folder"], os.path.abspath(pack), base["prefecture"], "road_levels.dat")]
    for part in sorted(packs["parts"], key=lambda p: p["start"]):
        found.append(Part(part["folder"], os.path.join(root, part["folder"]), part["prefecture"],
                          f"{part['folder']}/road_levels.dat"))
    if need is None:
        return found
    if not os.path.isfile(os.path.join(found[0].path, need)):
        sys.exit(f"{os.path.join(found[0].path, need)}: the base pack has no {need}")
    return [part for part in found if os.path.isfile(os.path.join(part.path, need))]


def pack_boxes():
    """Each pack's box as (west, south, east, north), in `discover_parts`' order."""
    packs = load("kansai_packs.json")
    ordered = [packs["base"]] + sorted(packs["parts"], key=lambda p: p["start"])
    return [(p["folder"], (p["box"]["west"], p["box"]["south"], p["box"]["east"], p["box"]["north"])) for p in ordered]


def urban_cores():
    """The boxes the 1 m tiles are asked for over: `URBAN_HALF` round each
    of `kansai_region.json`'s `starts`, cut to the map's box."""
    west, south, east, north = region_box()
    cores = []
    for start in load("kansai_region.json")["starts"]:
        half_lon, half_lat = URBAN_HALF[start["english"]]
        cores.append((start["english"], (max(west, start["longitude"] - half_lon), max(south, start["latitude"] - half_lat),
                                         min(east, start["longitude"] + half_lon), min(north, start["latitude"] + half_lat))))
    return cores


# MARK: - The tiles

def tile_xy(lat, lon, z):
    """The Web Mercator tile holding (lat, lon) at zoom `z`."""
    n = 1 << z
    x = (lon + 180.0) / 360.0 * n
    y = (1.0 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2.0 * n
    return min(n - 1, max(0, int(x))), min(n - 1, max(0, int(y)))


def tile_bounds(x, y, z):
    """A tile's (west, south, east, north)."""
    n = float(1 << z)

    def lat(row):
        return math.degrees(math.atan(math.sinh(math.pi * (1.0 - 2.0 * row / n))))
    return (x / n * 360.0 - 180.0, lat(y + 1), (x + 1) / n * 360.0 - 180.0, lat(y))


def tiles_in(box, z, margin=MARGIN):
    """The tiles of zoom `z` over `box` and `margin` round it, row by row."""
    west, south, east, north = box
    x0, y0 = tile_xy(north + margin, west - margin, z)
    x1, y1 = tile_xy(south - margin, east + margin, z)
    return [(x, y) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)]


def ordered_tiles(z, boxes, region=None):
    """The tiles of zoom `z` over `boxes` and `region`, each once: those of
    `boxes` first, in their order, then the rest of the region's."""
    seen, out = set(), []
    for box in list(boxes) + ([region] if region is not None else []):
        for xy in tiles_in(box, z):
            if xy not in seen:
                seen.add(xy)
                out.append(xy)
    return out


def ancestor(xy, z, up_to):
    shift = z - up_to
    return xy[0] >> shift, xy[1] >> shift


class WaterMask:
    """`water.json`'s RLE mask, read with Python alone, for `fetch`."""

    def __init__(self, path):
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        self.north, self.west = float(data["north"]), float(data["west"])
        self.cell = float(data["cellDegrees"])
        self.rows, self.cols = int(data["rows"]), int(data["columns"])
        self.runs = {}
        for entry in data.get("water", ()):
            starts, ends, c = [], [], 0
            for skip, length in zip(entry[1::2], entry[2::2]):
                c += int(skip)
                starts.append(c)
                c += int(length)
                ends.append(c)
            self.runs[int(entry[0])] = (starts, ends)

    def wet(self, lat, lon):
        r = min(self.rows - 1, max(0, int(math.floor((self.north - lat) / self.cell))))
        c = min(self.cols - 1, max(0, int(math.floor((lon - self.west) / self.cell))))
        starts, ends = self.runs.get(r, ((), ()))
        i = bisect.bisect_right(starts, c) - 1
        return i >= 0 and c < ends[i]

    def all_water(self, x, y, z, samples=9):
        """Whether every one of `samples` x `samples` points over a tile is water."""
        west, south, east, north = tile_bounds(x, y, z)
        for i in range(samples):
            lat = south + (north - south) * i / (samples - 1)
            for j in range(samples):
                if not self.wet(lat, west + (east - west) * j / (samples - 1)):
                    return False
        return True


def fetch_plan(urban_1m=False, water=None):
    """What `fetch` asks GSI for, before the 10 m answers are known:
    `{"ten": [...], "five": [...], "one": [...]}`, each a list of (x, y)
    in the packs' order. `water` (a `WaterMask`) leaves out the 5 m and 1 m
    tiles that are water all over."""
    region = region_box()
    boxes = [box for _, box in pack_boxes()]
    plan = {"ten": ordered_tiles(TEN_ZOOM, boxes, region), "five": ordered_tiles(FIVE_ZOOM, boxes, region), "one": []}
    if urban_1m:
        plan["one"] = ordered_tiles(ONE_ZOOM, [box for _, box in urban_cores()])
    if water is not None:
        plan["five"] = [xy for xy in plan["five"] if not water.all_water(xy[0], xy[1], FIVE_ZOOM)]
        plan["one"] = [xy for xy in plan["one"] if not water.all_water(xy[0], xy[1], ONE_ZOOM)]
    return plan


def tile_path(dem_dir, layer, z, x, y):
    return os.path.join(dem_dir, f"{layer}_{z}_{x}_{y}.png")


def open_url(url):
    with urllib.request.urlopen(url, timeout=30) as response:
        return response.read()


def get_tile(dem_dir, layer, z, x, y, opener=open_url, sleep=time.sleep, tries=TRIES):
    """One tile into `dem_dir`: True if it is there, False if GSI has none.
    A saved tile or a remembered 404 (`.none`) is not asked for again."""
    path = tile_path(dem_dir, layer, z, x, y)
    if os.path.exists(path):
        return True
    if os.path.exists(path[:-4] + ".none"):
        return False
    for attempt in range(tries):
        try:
            data = opener(URL.format(layer=layer, z=z, x=x, y=y))
        except urllib.error.HTTPError as error:
            if error.code == 404:
                open(path[:-4] + ".none", "w").close()
                return False
            sleep(2 ** attempt)
            continue
        except OSError:
            sleep(2 ** attempt)
            continue
        if not data.startswith(PNG_SIGNATURE):
            sleep(2 ** attempt)
            continue
        # Whole or not at all: a run stopped mid-write leaves no half tile.
        partial = path + ".part"
        with open(partial, "wb") as f:
            f.write(data)
        os.replace(partial, path)
        return True
    raise RuntimeError(f"{layer} {z}/{x}/{y}: no answer after {tries} tries")


def run_plan(dem_dir, plan, workers=WORKERS, opener=open_url, sleep=time.sleep, log=print):
    """Fetch `plan` into `dem_dir`; returns how many tiles each layer has."""
    from concurrent.futures import ThreadPoolExecutor
    os.makedirs(dem_dir, exist_ok=True)
    counts = collections.Counter()

    def get(layer, z, xy):
        return get_tile(dem_dir, layer, z, xy[0], xy[1], opener=opener, sleep=sleep)

    def five(xy):
        return next((layer for layer in FIVE_LAYERS if get(layer, FIVE_ZOOM, xy)), None)

    with ThreadPoolExecutor(max(1, workers)) as pool:
        ten = dict(zip(plan["ten"], pool.map(lambda xy: get(TEN_LAYER, TEN_ZOOM, xy), plan["ten"])))
        counts[TEN_LAYER] = sum(ten.values())
        log(f"  {TEN_LAYER}: {counts[TEN_LAYER]} of {len(plan['ten'])} tiles are land", flush=True)
        # The 10 m model covers all of Japan's land: a finer tile whose
        # 10 m tile GSI does not have is the open sea (`fetch_gsi_dem.py`).
        land5 = [xy for xy in plan["five"] if ten.get(ancestor(xy, FIVE_ZOOM, TEN_ZOOM), False)]
        for layer in pool.map(five, land5):
            counts[layer or "none (5 m)"] += 1
        log(f"  5 m: {sum(counts[layer] for layer in FIVE_LAYERS)} of {len(land5)} land tiles", flush=True)
        land1 = [xy for xy in plan["one"] if ten.get(ancestor(xy, ONE_ZOOM, TEN_ZOOM), False)]
        if land1:
            counts[ONE_LAYER] = sum(pool.map(lambda xy: get(ONE_LAYER, ONE_ZOOM, xy), land1))
            log(f"  {ONE_LAYER}: {counts[ONE_LAYER]} of {len(land1)} land tiles", flush=True)
    return dict(counts)


def fetch(dem_dir, pack=PACK, urban_1m=False, workers=WORKERS, opener=open_url):
    water_path = os.path.join(pack, "water.json")
    water = WaterMask(water_path) if os.path.exists(water_path) else None
    if water is None:
        print(f"{water_path}: not there, so lakes and the sea's 5 m tiles are asked for too", flush=True)
    plan = fetch_plan(urban_1m, water)
    print(f"GSI elevation tiles: {len(plan['ten'])} of 10 m, at most {len(plan['five'])} of 5 m"
          + (f" and {len(plan['one'])} of 1 m" if urban_1m else "") + f", {workers} at once, into {dem_dir}", flush=True)
    t0 = time.time()
    counts = run_plan(dem_dir, plan, workers=workers, opener=opener)
    print(f"done in {time.time() - t0:.0f}s: {counts}", flush=True)
    return counts


# MARK: - The street levels

_SHARED = None


def shared():
    """Fukuoka's builder (`GSITileSampler`, `decode_gsi_png_tile`) and the
    shared rasterizer (`road_levels_grid`), imported when first needed so
    `fetch`, `refresh_manifest` and the tests need Python alone."""
    global _SHARED
    if _SHARED is None:
        for folder in ("hk-map", "real-world-population", "fukuoka-map"):
            path = os.path.join(TOOLS, folder)
            if path not in sys.path:
                sys.path.insert(0, path)
        import build_fukuoka_road_levels as fk
        import road_levels_grid as rlg
        _SHARED = (fk, rlg)
    return _SHARED


def tiered_eval(sampler, water, rlg):
    """The heights `BandedRoadRasterizer` asks for: `sampler`'s 1 m, then
    5 m, then 10 m, and nothing on water (`water`, `load_rle_water_mask`'s)."""
    mask, wn, ww, wcell, wrows, wcols = water

    def evaluate(lats, lons):
        return sampler.sample(lats, lons, rlg.dry_mask(lats, lons, mask, wn, ww, wcell, wrows, wcols))
    return evaluate


def build(dem_dir, pack=PACK, qa_dir=None):
    import numpy as np
    fk, rlg = shared()
    t0 = time.time()
    parts = discover_parts(pack, need="basemap.pmtiles")
    missing = [p.folder for p in discover_parts(pack) if p not in parts]
    if missing:
        print("No basemap.pmtiles in " + ", ".join(missing) + ": their streets are left out", flush=True)
    extent = region_box()
    water = rlg.load_rle_water_mask(os.path.join(pack, "water.json"))
    sampler = fk.GSITileSampler(dem_dir)
    print(f"Indexed {len(sampler.tile_paths)} GSI tiles from {dem_dir} in {time.time() - t0:.1f}s", flush=True)
    rast = rlg.BandedRoadRasterizer(extent, num_bands=16, flush_limit=3_000_000)
    evaluate = tiered_eval(sampler, water, rlg)

    for pid, part in enumerate(parts):
        t_part = time.time()
        roads = rlg.base_map_roads(os.path.join(part.path, "basemap.pmtiles"), extent, zoom=14)
        batch, points = [], 0
        for half, arr in roads:
            length = float(np.hypot(np.diff(arr[:, 0]) * rast.east_m, np.diff(arr[:, 1]) * rast.north_m).sum())
            batch.append((half, arr))
            points += max(2, int(math.ceil(length / rlg.STEP)) + 1)
            if points >= ROADS_PER_BATCH:
                rast.process_batch(batch, evaluate, part_id=pid)
                batch, points = [], 0
        rast.process_batch(batch, evaluate, part_id=pid)
        print(f"  {part.folder:16s}: {len(roads):7d} roads ({time.time() - t_part:.1f}s) tiers={sampler.tier_counts}", flush=True)

    outputs, summary = rast.build_part_bytes([p.folder for p in parts])
    write_part_outputs(parts, outputs)
    manifest = refresh_manifest(pack)
    print(f"pack.json: {len(manifest['files'])} files, {manifest['bytes']} bytes; {summary} tiers={sampler.tier_counts} "
          f"({time.time() - t0:.0f}s)", flush=True)
    if qa_dir:
        print("QA:", render_qa(pack, qa_dir), flush=True)
    return outputs, summary


def write_part_outputs(parts, outputs):
    """Writes each part's `road_levels.dat` from `outputs`.

    Decision 1297: `kansai_contracts.check_pack` requires every pack to ship
    `road_levels.dat` once ground files are present (`LATER_GROUND` is empty),
    so any discovered part missing from `outputs` fails fast before touching
    any file or `pack.json` rather than silently removing `road_levels.dat`.
    """
    empty = [part.folder for part in parts if part.folder not in outputs]
    if empty:
        raise RuntimeError(
            "no surveyed street levels produced for "
            + ", ".join(empty)
            + "; kansai_contracts requires road_levels.dat for every pack (check basemap.pmtiles and DEM coverage)"
        )
    for part in parts:
        out = os.path.join(part.path, "road_levels.dat")
        data, stats = outputs[part.folder]
        with open(out, "wb") as f:
            f.write(data)
        print(f"  wrote {part.key}: {stats['bytes'] / 1e6:.1f} MB ({stats['cells']} cells, {stats['rows']}x{stats['cols']})", flush=True)


# MARK: - The manifest

def manifest_order(packs):
    """The order `extract_kansai_runs.write_manifest` lists files in: the
    base pack's by name, then each part's, in `kansai_packs.json`'s order."""
    rank = {part["folder"]: n + 1 for n, part in enumerate(packs["parts"])}

    def key(item):
        index, name = item
        folder, _, rest = name.rpartition("/")
        if not folder:
            return (0, name, index)
        return (rank.get(folder, len(rank) + 1), rest if folder in rank else "", index)
    return key


def refresh_manifest(pack=PACK):
    """`pack.json` with every pack's `road_levels.dat` as it is on disk now:
    the earlier entries dropped, one entry for each file there, with
    `extract_kansai_runs.sources_of`'s sources and its size; the other
    files' entries kept as they are, in `write_manifest`'s order, and
    `bytes` their sum again."""
    import extract_kansai_runs as ekr
    path = os.path.join(pack, "pack.json")
    with open(path, encoding="utf-8") as f:
        manifest = json.load(f)
    files = {name: entry for name, entry in manifest.get("files", {}).items() if os.path.basename(name) != "road_levels.dat"}
    for part in discover_parts(pack):
        dat = os.path.join(part.path, "road_levels.dat")
        if os.path.isfile(dat):
            files[part.key] = {"bytes": os.path.getsize(dat), "sources": ekr.sources_of(part.key, part.prefecture)}
    order = manifest_order(load("kansai_packs.json"))
    names = [name for _, name in sorted(enumerate(files), key=order)]
    manifest["files"] = {name: files[name] for name in names}
    manifest["bytes"] = sum(entry["bytes"] for entry in manifest["files"].values())
    if any(os.path.basename(name) == "road_levels.dat" for name in files):
        licences = manifest.setdefault("licences", {})
        for name, words in ekr.GROUND_LICENCES.items():
            licences.setdefault(name, words)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")
    return manifest


# MARK: - QA

class StrlReader:
    """A `STRL` v2 `road_levels.dat`, read with Python alone: each cell's
    level (metres) and weight (the fade, 0.25 to 1)."""

    def __init__(self, data):
        magic, version, _, self.north, self.west, self.cell, self.rows, self.cols = struct.unpack("<4sHHdddII", data[:40])
        if magic != b"STRL" or version != 2:
            raise ValueError(f"not STRL v2: {magic!r} {version}")
        self.offsets = struct.unpack("<%dI" % (self.rows + 1), data[40:40 + 4 * (self.rows + 1)])
        self.body = data[40 + 4 * (self.rows + 1):]
        self.cache = {}

    @classmethod
    def open(cls, path):
        with open(path, "rb") as f:
            return cls(f.read())

    def _varint(self, at):
        value, shift = 0, 0
        while True:
            b = self.body[at]
            at += 1
            value |= (b & 0x7F) << shift
            if b < 0x80:
                return value, at
            shift += 7

    def row(self, r):
        if r in self.cache:
            return self.cache[r]
        at, end, out, h = self.offsets[r], self.offsets[r + 1], [], 0
        while at < end:
            v, at = self._varint(at)
            if v == 0:
                count, at = self._varint(at)
                out.extend([h] * count)
            else:
                h += (v >> 1) ^ -(v & 1)
                out.append(h)
        if len(out) != self.cols:
            raise ValueError(f"row {r}: {len(out)} cells, not {self.cols}")
        self.cache[r] = out
        return out

    def cell_at(self, lat, lon):
        """(level, weight) of the cell holding (lat, lon), or None."""
        r = int(math.floor((self.north - lat) / self.cell))
        c = int(math.floor((lon - self.west) / self.cell))
        if not (0 <= r < self.rows and 0 <= c < self.cols):
            return None
        u = self.row(r)[c] & 0xFFFF
        if u == 0 or u > 65532:
            return None
        return ((u - 1) // 4) * 0.25 - 100.0, ((u - 1) % 4 + 1) / 4.0


def lookup_in(readers):
    """Single-cell QA lookup returning `(level, weight)` from whichever of
    `readers` holds the cell containing `(lat, lon)` with the highest weight.
    Note: this is a nearest-cell diagnostic check, not the game's full
    `StreetLevelGrid.target` query (which bilinearly blends the four
    surrounding cell centres across aligned parts, taking each corner from
    the first covering part, and falls back to highest-weight only for
    unaligned parts); because `BandedRoadRasterizer` assigns each cell to a
    single owning part, populated cells across the six packs are disjoint."""
    def lookup(lat, lon):
        best = None
        for reader in readers:
            found = reader.cell_at(lat, lon)
            if found is not None and (best is None or found[1] > best[1]):
                best = found
        return best
    return lookup


def ramp(t):
    """A colour from low (blue) to high (orange) for 0 <= t <= 1."""
    stops = ((0.0, (37, 99, 235)), (0.5, (22, 163, 74)), (1.0, (234, 88, 12)))
    t = min(1.0, max(0.0, t))
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            f = (t - t0) / (t1 - t0)
            return "#%02x%02x%02x" % tuple(round(a + (b - a) * f) for a, b in zip(c0, c1))
    return "#%02x%02x%02x" % stops[-1][1]


def render_spot_svg(title, box, roads, lookup, size=900, pad=48, max_roads=800, per_road=12):
    """One QA figure: `roads` ((half width, [(lon, lat), ...]), widest
    first) over `box`, a dot every few points coloured by its street
    level, hollow where the level fades, red where there is none."""
    west, south, east, north = box
    sx = (size - 2 * pad) / (east - west)
    sy = (size - 2 * pad) / (north - south)

    def px(lon, lat):
        return pad + (lon - west) * sx, size - pad - (lat - south) * sy

    inside = [(half, pts) for half, pts in roads
              if any(west <= lon <= east and south <= lat <= north for lon, lat in pts)]
    inside.sort(key=lambda item: -item[0])
    inside = inside[:max_roads]
    lines, samples = [], []
    for half, pts in inside:
        lines.append('<polyline points="%s" fill="none" stroke="#c8cdd4" stroke-width="%.1f" stroke-linecap="round"/>' % (
            " ".join("%.1f,%.1f" % px(lon, lat) for lon, lat in pts), max(1.2, half * 0.45)))
        for lon, lat in pts[::max(1, len(pts) // per_road)]:
            if west <= lon <= east and south <= lat <= north:
                samples.append((lon, lat, lookup(lat, lon)))
    levels = [found[0] for _, _, found in samples if found is not None]
    low, high = (min(levels), max(levels)) if levels else (0.0, 0.0)
    dots, covered, faded, bare = [], 0, 0, 0
    for lon, lat, found in samples:
        x, y = px(lon, lat)
        if found is None:
            bare += 1
            dots.append('<circle cx="%.1f" cy="%.1f" r="2.4" fill="#dc2626"/>' % (x, y))
            continue
        level, weight = found
        colour = ramp((level - low) / (high - low) if high > low else 0.5)
        if weight >= 0.75:
            covered += 1
            dots.append('<circle cx="%.1f" cy="%.1f" r="3" fill="%s"/>' % (x, y, colour))
        else:
            faded += 1
            dots.append('<circle cx="%.1f" cy="%.1f" r="3" fill="none" stroke="%s" stroke-width="1.4"/>' % (x, y, colour))
    total = max(1, len(samples))
    legend_y = size - 24
    return "\n".join([
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {size} {size}">',
        '<rect width="100%" height="100%" fill="#f8f7f2"/>',
        f'<text x="{pad}" y="28" font-family="sans-serif" font-size="16" font-weight="700" fill="#1e293b">{escape(title)}</text>',
        *lines,
        *dots,
        f'<rect x="{pad}" y="{size - 40}" width="{size - 2 * pad}" height="28" rx="4" fill="#ffffff" fill-opacity="0.9"/>',
        f'<circle cx="{pad + 14}" cy="{legend_y}" r="4" fill="{ramp(0.0)}"/>'
        f'<text x="{pad + 22}" y="{legend_y + 4}" font-family="sans-serif" font-size="12" fill="#334155">{low:.1f} m</text>',
        f'<circle cx="{pad + 92}" cy="{legend_y}" r="4" fill="{ramp(1.0)}"/>'
        f'<text x="{pad + 100}" y="{legend_y + 4}" font-family="sans-serif" font-size="12" fill="#334155">{high:.1f} m</text>',
        f'<text x="{pad + 180}" y="{legend_y + 4}" font-family="sans-serif" font-size="12" fill="#334155">'
        f'surveyed {covered} ({100 * covered / total:.0f}%), fading {faded}, none {bare}</text>',
        "</svg>",
    ]) + "\n"


def render_qa(pack=PACK, qa_dir="qa"):
    """`QA_SPOTS`' figures from the packs' `road_levels.dat` and roads."""
    _, rlg = shared()
    os.makedirs(qa_dir, exist_ok=True)
    parts = discover_parts(pack)
    readers = [StrlReader.open(os.path.join(p.path, "road_levels.dat"))
               for p in parts if os.path.isfile(os.path.join(p.path, "road_levels.dat"))]
    lookup = lookup_in(readers)
    extent = region_box()
    west = min(s[2] for s in QA_SPOTS)
    south = min(s[3] for s in QA_SPOTS)
    east = max(s[4] for s in QA_SPOTS)
    north = max(s[5] for s in QA_SPOTS)
    roads = []
    for part in parts:
        pm = os.path.join(part.path, "basemap.pmtiles")
        if not os.path.isfile(pm):
            continue
        for half, arr in rlg.base_map_roads(pm, extent):
            lons, lats = arr[:, 0], arr[:, 1]
            if lons.max() < west or lons.min() > east or lats.max() < south or lats.min() > north:
                continue
            roads.append((half, [(float(lon), float(lat)) for lon, lat in arr]))
    written = []
    for slug, title, west, south, east, north in QA_SPOTS:
        near = [(half, pts) for half, pts in roads
                if not (max(p[0] for p in pts) < west or min(p[0] for p in pts) > east
                        or max(p[1] for p in pts) < south or min(p[1] for p in pts) > north)]
        path = os.path.join(qa_dir, f"{slug}.svg")
        with open(path, "w", encoding="utf-8") as f:
            f.write(render_spot_svg(title, (west, south, east, north), near, lookup))
        written.append(path)
    return written


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="step", required=True)
    f = sub.add_parser("fetch", help="GSI's elevation tiles into <dem_dir>")
    f.add_argument("dem_dir")
    f.add_argument("--pack", default=PACK)
    f.add_argument("--urban-1m", action="store_true", help="the 1 m tiles over the six cities too")
    f.add_argument("--workers", type=int, default=WORKERS)
    b = sub.add_parser("build", help="the six packs' road_levels.dat and pack.json")
    b.add_argument("dem_dir")
    b.add_argument("--pack", default=PACK)
    b.add_argument("--qa-dir", default=None)
    args = parser.parse_args(argv)
    if args.step == "fetch":
        fetch(args.dem_dir, os.path.abspath(args.pack), args.urban_1m, args.workers)
    else:
        build(args.dem_dir, os.path.abspath(args.pack), args.qa_dir)


if __name__ == "__main__":
    main()
