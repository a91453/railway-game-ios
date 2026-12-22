"""GSI's elevation tiles (標高タイル) over a box, asked for once each and
kept in a folder a run that stopped goes on from (moved out of
`tools/kansai-map/build_kansai_road_levels.py`, decision 1839). Standard
library only.

https://maps.gsi.go.jp/development/demtile.html; 国土地理院コンテンツ利用規約
(compatible with CC BY 4.0), with the credit
「国土地理院の標高タイルを加工して作成」. A tile is saved as
`<layer>_<z>_<x>_<y>.png`, the names `tools/fukuoka-map/fetch_gsi_dem.py`
and `GSITileSampler` use.
"""
import bisect
import collections
import json
import math
import os
import time
import urllib.error
import urllib.request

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


def fetch_plan(region, boxes, cores=(), water=None):
    """What a fetch asks GSI for, before the 10 m answers are known:
    `{"ten": [...], "five": [...], "one": [...]}`, each a list of (x, y):
    those of `boxes` first, in their order, then the rest of `region`'s;
    the 1 m tiles over `cores` alone. `water` (a `WaterMask`) leaves out
    the 5 m and 1 m tiles that are water all over."""
    plan = {"ten": ordered_tiles(TEN_ZOOM, boxes, region), "five": ordered_tiles(FIVE_ZOOM, boxes, region),
            "one": ordered_tiles(ONE_ZOOM, cores)}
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
