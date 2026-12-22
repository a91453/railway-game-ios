"""A map pack's surveyed street levels (`road_levels.dat`, decision 1223),
region by region: Fukuoka's builder (`tools/fukuoka-map/build_fukuoka_road_levels.py`)
pointed at a base pack and its parts (moved out of
`tools/kansai-map/build_kansai_road_levels.py`, decision 1839).

A region's own tool (`build_kansai_road_levels.py`, `build_tokyo_road_levels.py`)
is a module of names, and `StreetLevels` reads them when it runs:

| name | what |
|---|---|
| `NAME`, `CONTRACTS` | the map's name; the checker that asks for every pack's file |
| `PACK` | the base pack's folder |
| `URBAN_HALF` | half the width and height, in degrees, of the 1 m tiles round each place the map begins at |
| `QA_SPOTS` | the QA figures: (file name, title, west, south, east, north) |
| `region()`, `packs()` | the region's two files |
| `sources_of` | where a file comes from (`pack_manifest`) |
| `_SHARED` | `None`; the shared builders once imported |

`fetch`, `plan`, the manifest and the reading of a made file need Python
alone; `build` needs `numpy`, `imagecodecs`, `scipy` and
`mapbox_vector_tile`.
"""
import argparse
import math
import os
import struct
import sys
import time
from xml.sax.saxutils import escape

import gsi_tiles
import pack_config
import pack_manifest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
ROADS_PER_BATCH = 300_000


def builders():
    """Fukuoka's builder (`GSITileSampler`, `decode_gsi_png_tile`) and the
    shared rasterizer (`road_levels_grid`)."""
    for folder in ("hk-map", "real-world-population", "fukuoka-map"):
        path = os.path.join(TOOLS, folder)
        if path not in sys.path:
            sys.path.insert(0, path)
    import build_fukuoka_road_levels as fk
    import road_levels_grid as rlg
    return fk, rlg


def tiered_eval(sampler, water, rlg):
    """The heights `BandedRoadRasterizer` asks for: `sampler`'s 1 m, then
    5 m, then 10 m, and nothing on water (`water`, `load_rle_water_mask`'s)."""
    mask, wn, ww, wcell, wrows, wcols = water

    def evaluate(lats, lons):
        return sampler.sample(lats, lons, rlg.dry_mask(lats, lons, mask, wn, ww, wcell, wrows, wcols))
    return evaluate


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


class StreetLevels:
    """The street levels of the region whose module of names is `m`."""

    def __init__(self, m):
        self.m = m

    # MARK: The region

    def shared(self):
        """`builders()`, imported when first needed."""
        if self.m._SHARED is None:
            self.m._SHARED = builders()
        return self.m._SHARED

    def region_box(self):
        """The map's box as (west, south, east, north)."""
        return pack_config.edges(self.m.region()["extent"])

    def discover_parts(self, pack, need=None):
        """The packs in the game's order: `pack` (the base) first, then each
        part by its `start`, from the folders beside `pack`. With `need`,
        only the packs holding that file; the base must."""
        return pack_config.discover_parts(self.m.packs(), pack, need)

    def pack_boxes(self):
        """Each pack's (folder, (west, south, east, north)), in `discover_parts`' order."""
        return pack_config.pack_boxes(self.m.packs())

    def urban_cores(self):
        """The boxes the 1 m tiles are asked for over: `URBAN_HALF` round
        each place the map begins at, cut to the map's box."""
        west, south, east, north = self.region_box()
        cores = []
        for start in self.m.region()["starts"]:
            half_lon, half_lat = self.m.URBAN_HALF[start["english"]]
            cores.append((start["english"], (max(west, start["longitude"] - half_lon), max(south, start["latitude"] - half_lat),
                                             min(east, start["longitude"] + half_lon), min(north, start["latitude"] + half_lat))))
        return cores

    # MARK: Fetch

    def fetch_plan(self, urban_1m=False, water=None):
        """`gsi_tiles.fetch_plan` over the map, the packs' boxes in order."""
        cores = [box for _, box in self.urban_cores()] if urban_1m else []
        return gsi_tiles.fetch_plan(self.region_box(), [box for _, box in self.pack_boxes()], cores, water)

    def fetch(self, dem_dir, pack=None, urban_1m=False, workers=gsi_tiles.WORKERS, opener=gsi_tiles.open_url, dry_run=False):
        water_path = os.path.join(pack or self.m.PACK, "water.json")
        water = gsi_tiles.WaterMask(water_path) if os.path.exists(water_path) else None
        if water is None:
            print(f"{water_path}: not there, so lakes and the sea's 5 m tiles are asked for too", flush=True)
        plan = self.fetch_plan(urban_1m, water)
        print(f"GSI elevation tiles: {len(plan['ten'])} of 10 m, at most {len(plan['five'])} of 5 m"
              + (f" and {len(plan['one'])} of 1 m" if urban_1m else "") + f", {workers} at once, into {dem_dir}", flush=True)
        if dry_run:
            print("Dry run: nothing asked for, nothing written.", flush=True)
            return plan
        t0 = time.time()
        counts = gsi_tiles.run_plan(dem_dir, plan, workers=workers, opener=opener)
        print(f"done in {time.time() - t0:.0f}s: {counts}", flush=True)
        return counts

    # MARK: Build

    def plan(self, dem_dir, pack=None):
        """What `build` would read and write; touches nothing. Returns the
        packs whose base map is not there."""
        parts = self.discover_parts(pack or self.m.PACK)
        tiles = [name for name in os.listdir(dem_dir) if name.endswith(".png")] if os.path.isdir(dem_dir) else []
        print(f"{dem_dir}: {len(tiles)} elevation tiles", flush=True)
        missing = []
        for part in parts:
            there = os.path.isfile(os.path.join(part.path, "basemap.pmtiles"))
            if not there:
                missing.append(part.folder)
            print(f"  {part.folder} ({part.prefecture}): basemap.pmtiles {'there' if there else 'MISSING'}, would write {part.key}", flush=True)
        print("Dry run: nothing written.", flush=True)
        return missing

    def build(self, dem_dir, pack=None, qa_dir=None):
        import numpy as np
        fk, rlg = self.shared()
        pack = pack or self.m.PACK
        t0 = time.time()
        parts = self.discover_parts(pack, need="basemap.pmtiles")
        missing = [p.folder for p in self.discover_parts(pack) if p not in parts]
        if missing:
            print("No basemap.pmtiles in " + ", ".join(missing) + ": their streets are left out", flush=True)
        extent = self.region_box()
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
        self.write_part_outputs(parts, outputs)
        manifest = self.refresh_manifest(pack)
        print(f"pack.json: {len(manifest['files'])} files, {manifest['bytes']} bytes; {summary} tiers={sampler.tier_counts} "
              f"({time.time() - t0:.0f}s)", flush=True)
        if qa_dir:
            print("QA:", self.render_qa(pack, qa_dir), flush=True)
        return outputs, summary

    def write_part_outputs(self, parts, outputs):
        """Writes each part's `road_levels.dat` from `outputs`.

        Decision 1297: a map's checker requires every pack to ship
        `road_levels.dat` once ground files are present, so any discovered
        part missing from `outputs` fails fast before touching any file or
        `pack.json` rather than silently removing `road_levels.dat`.
        """
        empty = [part.folder for part in parts if part.folder not in outputs]
        if empty:
            raise RuntimeError(
                "no surveyed street levels produced for "
                + ", ".join(empty)
                + f"; {self.m.CONTRACTS} requires road_levels.dat for every pack (check basemap.pmtiles and DEM coverage)"
            )
        for part in parts:
            out = os.path.join(part.path, "road_levels.dat")
            data, stats = outputs[part.folder]
            with open(out, "wb") as f:
                f.write(data)
            print(f"  wrote {part.key}: {stats['bytes'] / 1e6:.1f} MB ({stats['cells']} cells, {stats['rows']}x{stats['cols']})", flush=True)

    def refresh_manifest(self, pack=None):
        """`pack_manifest.refresh_file` for every pack's `road_levels.dat`."""
        return pack_manifest.refresh_file(pack or self.m.PACK, self.m.packs(), "road_levels.dat", self.m.sources_of)

    # MARK: QA

    def render_qa(self, pack=None, qa_dir="qa"):
        """`QA_SPOTS`' figures from the packs' `road_levels.dat` and roads."""
        _, rlg = self.shared()
        os.makedirs(qa_dir, exist_ok=True)
        parts = self.discover_parts(pack or self.m.PACK)
        readers = [StrlReader.open(os.path.join(p.path, "road_levels.dat"))
                   for p in parts if os.path.isfile(os.path.join(p.path, "road_levels.dat"))]
        lookup = lookup_in(readers)
        extent = self.region_box()
        spots = self.m.QA_SPOTS
        west = min(s[2] for s in spots)
        south = min(s[3] for s in spots)
        east = max(s[4] for s in spots)
        north = max(s[5] for s in spots)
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
        for slug, title, west, south, east, north in spots:
            near = [(half, pts) for half, pts in roads
                    if not (max(p[0] for p in pts) < west or min(p[0] for p in pts) > east
                            or max(p[1] for p in pts) < south or min(p[1] for p in pts) > north)]
            path = os.path.join(qa_dir, f"{slug}.svg")
            with open(path, "w", encoding="utf-8") as f:
                f.write(render_spot_svg(title, (west, south, east, north), near, lookup))
            written.append(path)
        return written

    # MARK: The command

    def main(self, argv=None):
        parser = argparse.ArgumentParser(description=self.m.__doc__.split("\n\n")[0])
        sub = parser.add_subparsers(dest="step", required=True)
        f = sub.add_parser("fetch", help="GSI's elevation tiles into <dem_dir>")
        f.add_argument("dem_dir")
        f.add_argument("--pack", default=self.m.PACK)
        f.add_argument("--urban-1m", action="store_true", help="the 1 m tiles round the places the map begins at too")
        f.add_argument("--workers", type=int, default=gsi_tiles.WORKERS)
        f.add_argument("--dry-run", action="store_true", help="say how many tiles would be asked for; ask for none")
        b = sub.add_parser("build", help="every pack's road_levels.dat and pack.json")
        b.add_argument("dem_dir")
        b.add_argument("--pack", default=self.m.PACK)
        b.add_argument("--qa-dir", default=None)
        b.add_argument("--dry-run", action="store_true", help="say what would be read and written; write nothing")
        args = parser.parse_args(argv)
        pack = os.path.abspath(args.pack)
        if args.step == "fetch":
            self.fetch(args.dem_dir, pack, args.urban_1m, args.workers, dry_run=args.dry_run)
        elif args.dry_run:
            self.plan(args.dem_dir, pack)
        else:
            self.build(args.dem_dir, pack, args.qa_dir)
