#!/usr/bin/env python3
"""LANDMARK-OSM-ALIGN (decision 1175): lay every landmark and station model the
game stands on its real maps over OpenStreetMap's building outlines.

The game side comes from `LandmarkAlignmentDumpTests` (the models seen from
straight above where the game stands them: middle, turn, ground); this tool
reads OpenStreetMap from the whole extracts (CLAUDE.md: osmtoday.com, read with
pyosmium, never Overpass), matches each model to the outlines it stands on and
measures how far it is off:

  overlap  the area both cover over the area either covers (IoU)
  move     the move (metres east, north), and turn (degrees about its
           middle), that lays the model best over the outlines: the most
           overlap within 40 m and 45 degrees, found by cross-correlating
           the two drawn on a grid; it counts only where it raises the
           overlap by 0.10 (a turn by 0.08 more), so a model that is only
           part of its outlines, or more than them, keeps its place

and draws one overlay a model, straight down at 2.5 px/m, the way the studio's
`osm-overlay-check.jpg` does (red: the outlines it is matched to; blue: the
other buildings round it; grey: the model; black cross: its middle), with an
overview of those that need fixing and a Markdown table of all of them.

Run (on the Mac; the dump holds the owner's models and is never committed):

  LANDMARK_ALIGN_OUT=$PWD/work/landmark-align/items.json \\
      swift test --skip-build --filter LandmarkAlignmentDumpTests
  uv run --with osmium --with shapely --with pillow python -I tools/landmark-align/align.py \\
      --items work/landmark-align/items.json \\
      --pbf taiwan=taiwan.pbf --pbf fukuoka=kyushu.pbf --pbf fukuoka=chugoku.pbf \\
      --pbf hongkong=hong_kong.pbf --pbf rovaniemi=lapland.pbf \\
      --cache work/landmark-align/osm --out work/landmark-align/out

Self-test (no extract needed): `python3 -I tools/landmark-align/align.py --selftest`
(needs shapely: `uv run --with shapely python -I ... --selftest`).
"""

import argparse
import json
import math
import os
import sys

PX_PER_M = 2.5
REACH_M = 160.0          # outlines read round each model's middle
# Verdict thresholds (decision 1175).
OFFSET_OK, OFFSET_FIX = 3.0, 5.0
TURN_FIX = 5.0
SEARCH_M = 40.0         # how far a better place is looked for
TURN_SEARCH = 45        # degrees either way
GAIN = 0.10             # the overlap a move must add to count
TURN_GAIN = 0.08        # and a turn over the best move
SUNK_M = 0.5             # the ground tests' half metre
FLOAT_M = 0.5

KEYS = ("building", "man_made", "amenity", "historic")
NOTABLE = ("wikidata", "wikipedia", "historic", "tourism", "heritage")
MAN_MADE = {"storage_tank", "water_tower", "tower", "bridge", "silo", "gasometer"}

VERDICTS = {
    "fix-offset": "要修：位移",
    "fix-turn": "要修：轉角",
    "fix-both": "要修：位移＋轉角",
    "no-overlap": "沒蓋到外框（要人看）",
    "shape": "形狀和外框不同（位置、方向對）",
    "ok": "對準",
    "site": "只有整片基地外框",
    "no-osm": "沒有外框",
}
ORDER = ["no-overlap", "fix-both", "fix-offset", "fix-turn", "shape", "site", "no-osm", "ok"]


# --- OpenStreetMap -------------------------------------------------------------

def cell(lat, lon):
    return (int(math.floor(lat * 100)), int(math.floor(lon * 100)))


def read_osm(pbfs, items, cache):
    """The building outlines within REACH_M of any of `items`, from the
    extracts `pbfs`; cached as JSON at `cache`."""
    if cache and os.path.exists(cache):
        with open(cache) as f:
            return json.load(f)
    import osmium
    wanted = set()
    for item in items:
        dlat = (REACH_M + 300) / 111_000
        dlon = dlat / max(math.cos(math.radians(item["latitude"])), 0.2)
        for a in range(int(math.floor((item["latitude"] - dlat) * 100)), int(math.floor((item["latitude"] + dlat) * 100)) + 1):
            for b in range(int(math.floor((item["longitude"] - dlon) * 100)), int(math.floor((item["longitude"] + dlon) * 100)) + 1):
                wanted.add((a, b))
    outlines, seen = [], set()
    for pbf in pbfs:
        processor = osmium.FileProcessor(pbf).with_areas(osmium.filter.KeyFilter(*KEYS)) \
            .with_filter(osmium.filter.EntityFilter(osmium.osm.AREA))
        for area in processor:
            tags = area.tags
            building = tags.get("building")
            man_made = tags.get("man_made")
            # A temple or shrine is often mapped as a place of worship with
            # no building tag (Wanhua's Qingshui, Shilin's Cixian).
            worship = tags.get("amenity") == "place_of_worship"
            if not building and man_made not in MAN_MADE and not worship and "historic" not in tags:
                continue
            rings = []
            try:
                for outer in area.outer_rings():
                    ring = [(n.lat, n.lon) for n in outer]
                    if len(ring) < 4:
                        continue
                    if not rings and cell(*ring[0]) not in wanted:
                        break
                    holes = [[(n.lat, n.lon) for n in inner] for inner in area.inner_rings(outer)]
                    rings.append({"outer": ring, "holes": holes})
            except Exception:  # an unclosed or broken multipolygon
                continue
            if not rings:
                continue
            key = ("w" if area.from_way() else "r") + str(area.orig_id())
            if key in seen:
                continue
            seen.add(key)
            notable = any(k in tags for k in NOTABLE) or tags.get("amenity") == "place_of_worship"
            outlines.append({"id": key, "name": tags.get("name", ""), "building": building or "",
                             "man_made": man_made or "", "notable": notable, "rings": rings})
    if cache:
        os.makedirs(os.path.dirname(cache), exist_ok=True)
        with open(cache, "w") as f:
            json.dump(outlines, f)
    return outlines


def _load_optbv():
    tools_jp_gsi = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "jp-gsi"))
    if tools_jp_gsi not in sys.path:
        sys.path.insert(0, tools_jp_gsi)
    import optbv_query
    return optbv_query


NON_JAPAN_MAPS = {"taiwan", "hongkong", "rovaniemi"}
JAPAN_MAP_PREFIXES = ("fukuoka", "kyushu", "tokyo", "osaka", "nagoya", "sapporo", "sendai", "japan", "jp")


def is_japan_map(map_name, group):
    m = (map_name or "").lower()
    if m in NON_JAPAN_MAPS:
        return False
    if any(m.startswith(p) for p in JAPAN_MAP_PREFIXES):
        return True
    return bool(group) and all(
        24.0 <= float(i.get("latitude", 0)) <= 46.0 and 122.5 <= float(i.get("longitude", 0)) <= 154.0
        for i in group
    )


def read_gsi_optbv(items, cache_dir=None, source=None):
    """Read official GSI optimal_bvmap BldA building outlines round `items` (Japan).
    No 355 MB kyushu.pbf needed; tiles are cached in `cache_dir`."""
    oq = _load_optbv()
    src = source or oq.GSI_OPTBV_URL
    outlines, seen = [], set()
    with oq.PMTilesReader(source=src, cache_dir=cache_dir) as rdr:
        for item in items:
            found = oq.extract_building_outlines(
                item["latitude"], item["longitude"], REACH_M, reader=rdr
            )
            for o in found:
                if o["id"] not in seen:
                    seen.add(o["id"])
                    outlines.append(o)
    return outlines


# --- Geometry ------------------------------------------------------------------

def model_shape(item):
    from shapely.geometry import Polygon
    from shapely.ops import unary_union
    parts = []
    for t in item["triangles"]:
        p = Polygon([(t[0], t[1]), (t[2], t[3]), (t[4], t[5])])
        if p.area > 1e-4:
            parts.append(p)
    if not parts:
        return None
    return unary_union(parts).buffer(0.05).buffer(-0.05)


def local(item, ring):
    lat0, lon0 = item["latitude"], item["longitude"]
    ke, kn = item["eastPerDegree"], item["northPerDegree"]
    return [((lon - lon0) * ke, (lat - lat0) * kn) for lat, lon in ring]


def osm_shapes(item, outlines):
    from shapely.geometry import Polygon
    shapes = []
    for o in outlines:
        polys = []
        for r in o["rings"]:
            outer = local(item, r["outer"])
            if min(math.hypot(x, y) for x, y in outer) > REACH_M:
                continue
            try:
                polys.append(Polygon(outer, [local(item, h) for h in r["holes"]]).buffer(0))
            except Exception:
                continue
        for p in polys:
            if p.area > 1:
                shapes.append((o, p))
    return shapes


def match(model, shapes):
    """The outlines `model` stands on: each no bigger than twice it that
    it covers half of, or no bigger than three times it that covers a
    third of it. A bigger outline round it (a podium, a precinct, a park)
    is the match only when nothing else is, and says so (`site`)."""
    hits, sites = [], []
    for o, p in shapes:
        inter = model.intersection(p).area
        if inter <= 0:
            continue
        if (inter >= 0.5 * p.area and p.area <= 2 * model.area) or (inter >= 0.3 * model.area and p.area <= 3 * model.area):
            hits.append((o, p))
        elif inter >= 0.3 * model.area:
            sites.append((o, p))
    if hits:
        return hits, False
    return sites[:1], bool(sites)


def measure(item, model, shapes):
    from shapely.ops import unary_union
    from shapely import affinity
    hits, site = match(model, shapes)
    result = {"site": site, "matched": [o["id"] for o, _ in hits], "names": sorted({o["name"] for o, _ in hits if o["name"]})}
    nearest = False
    if not hits:
        # Nothing under it: the nearest notable outline (a name with a
        # wikidata, historic, tourism or worship tag) within 80 m, else the
        # nearest of much its size (half to twice) within 40 m. Either is
        # only a guess for a person to look at.
        best = None
        for o, p in shapes:
            d = model.distance(p)
            if o.get("notable") and o.get("name") and d <= 80 and (best is None or d < best[0]):
                best = (d, o, p)
        if best is None:
            for o, p in shapes:
                ratio = p.area / max(model.area, 1e-6)
                d = model.distance(p)
                if 0.5 <= ratio <= 2 and d <= 40 and (best is None or d < best[0]):
                    best = (d, o, p)
        if best is None:
            result.update(verdict="no-osm", iou=None, offset=None, turn=None)
            return result, []
        hits, nearest = [(best[1], best[2])], True
        result["matched"] = [best[1]["id"]]
        result["names"] = [best[1]["name"]] if best[1]["name"] else []
    target = unary_union([p for _, p in hits])
    iou = model.intersection(target).area / max(model.union(target).area, 1e-6)
    dx = model.centroid.x - target.centroid.x
    dy = model.centroid.y - target.centroid.y
    fit = best_fit(model, target)
    move = math.hypot(*fit["shift"])
    # A big building may be off a little more: 5 m, or a twentieth of its size.
    off_fix = move > max(OFFSET_FIX, 0.05 * math.sqrt(target.area)) and fit["shift_iou"] - iou >= GAIN
    turn_fix = abs(fit["turn"]) > TURN_FIX and fit["iou"] - fit["shift_iou"] >= TURN_GAIN
    if nearest:
        verdict = "no-overlap"
    elif site:
        verdict = "site"
    elif off_fix and turn_fix:
        verdict = "fix-both"
    elif off_fix:
        verdict = "fix-offset"
    elif turn_fix:
        verdict = "fix-turn"
    elif iou >= 0.4 or math.hypot(dx, dy) <= OFFSET_OK:
        verdict = "ok"
    else:
        verdict = "shape"
    turned = turn_fix
    move = fit["turned_shift"] if turned else fit["shift"]
    fixing = (off_fix or turn_fix) and not nearest
    result.update(verdict=verdict, iou=round(iou, 3), centroid=round(math.hypot(dx, dy), 1),
                  dx=round(float(move[0]), 1) if fixing else None, dy=round(float(move[1]), 1) if fixing else None,
                  offset=round(math.hypot(*move), 1) if fixing else None,
                  turn=round(fit["turn"], 1), fitted_iou=round(fit["iou"] if turned else fit["shift_iou"], 3),
                  model_area=round(model.area), osm_area=round(target.area))
    return result, hits


def best_fit(model, target, reach=SEARCH_M, turns=range(-TURN_SEARCH, TURN_SEARCH + 1, 2)):
    """The move (metres east, north) of `model`, and its turn (degrees
    counter-clockwise about its middle, the point 0, 0) with the move
    after it, that lay it best over `target`: the most overlap (IoU)
    within `reach` metres, found by cross-correlating the two drawn on a
    grid. A model that is only part of the outlines, or more than them,
    keeps its place: only a move that raises the overlap counts."""
    import numpy as np
    from PIL import Image, ImageDraw
    from shapely import affinity
    minx, miny, maxx, maxy = model.union(target).bounds
    minx, miny, maxx, maxy = minx - reach - 25, miny - reach - 25, maxx + reach + 25, maxy + reach + 25
    res = max(0.5, max(maxx - minx, maxy - miny) / 700)
    w, h = int((maxx - minx) / res) + 1, int((maxy - miny) / res) + 1

    def raster(shape):
        img = Image.new("L", (w, h), 0)
        d = ImageDraw.Draw(img)
        for g in getattr(shape, "geoms", [shape]):
            if g.geom_type != "Polygon" or g.is_empty:
                continue
            d.polygon([((x - minx) / res, (maxy - y) / res) for x, y in g.exterior.coords], fill=1)
            for hole in g.interiors:
                d.polygon([((x - minx) / res, (maxy - y) / res) for x, y in hole.coords], fill=0)
        return np.asarray(img, dtype=np.float64)

    t = raster(target)
    ft = np.fft.rfft2(t)
    area_t = t.sum()
    r = int(reach / res)
    rows = np.fft.fftfreq(h, 1 / h).round().astype(int)
    cols = np.fft.fftfreq(w, 1 / w).round().astype(int)
    near = (np.abs(rows)[:, None] <= r) & (np.abs(cols)[None, :] <= r)

    def best(angle):
        m = raster(affinity.rotate(model, angle, origin=(0, 0)) if angle else model)
        inter = np.fft.irfft2(ft * np.conj(np.fft.rfft2(m)), s=(h, w))
        iou = np.where(near, inter / np.maximum(area_t + m.sum() - inter, 1e-9), -1)
        k = np.unravel_index(int(np.argmax(iou)), iou.shape)
        return float(iou[k]), (cols[k[1]] * res, -rows[k[0]] * res)

    shift_iou, shift = best(0)
    top = (shift_iou, 0.0, shift)
    for angle in turns:
        if angle:
            got = best(angle)
            if got[0] > top[0]:
                top = (got[0], float(angle), got[1])
    for angle in (top[1] - 1, top[1] + 1):
        if angle and abs(angle) <= TURN_SEARCH:
            got = best(angle)
            if got[0] > top[0]:
                top = (got[0], float(angle), got[1])
    return {"shift": shift, "shift_iou": shift_iou, "iou": top[0], "turn": top[1], "turned_shift": top[2]}


CLASH_M2 = 2.0           # a drawn building into the model by more than this
# Where a footprint's storeys came from (Map3DFootprints.StoreysFrom): those
# that name an official building map, whose outline came with it where the
# map took the official outlines in (Taichung 1015, Hong Kong 729, Finland
# 1009; PLATEAU 1001 added its buildings where OpenStreetMap had none).
OFFICIAL = {2: "政府圖", 3: "使用執照", 5: "地政總署", 6: "芬蘭測量局"}
OUTLINE_OFFICIAL = {2, 5, 6}


def game_layer(item, model):
    """The game's own buildings round `item` (its footprint tiles: Overture's
    in Taiwan, the map packs' elsewhere): the overlap with those it stands
    in the place of, how far their middle is from OSM's, and the drawn ones
    still standing in it."""
    from shapely.geometry import Polygon
    from shapely.ops import unary_union
    shapes, sources, source_of, shape_drawn = [], item.get("footprintSources") or [], {}, []
    drawn_flags = item.get("footprintDrawn")
    for i, ring in enumerate(item.get("footprints", [])):
        try:
            p = Polygon(ring).buffer(0)
        except Exception:
            continue
        if p.area > 1:
            shapes.append((ring, p))
            source_of[id(p)] = sources[i] if i < len(sources) else 0
            shape_drawn.append(bool(drawn_flags[i]) if drawn_flags is not None and i < len(drawn_flags) else False)
    hits, _ = match(model, [({"id": str(i)}, p) for i, (_, p) in enumerate(shapes)])
    out = {"game_shapes": shapes, "game_hits": [p for _, p in hits], "official": {k for k, v in source_of.items() if v in OUTLINE_OFFICIAL}}
    official = [source_of[id(p)] for _, p in hits if source_of[id(p)] in OUTLINE_OFFICIAL]
    if hits:
        out["game_source"] = OFFICIAL[official[0]] if len(official) * 2 >= len(hits) else "OSM／Overture"
    if hits:
        target = unary_union([p for _, p in hits])
        out["game_iou"] = round(model.intersection(target).area / max(model.union(target).area, 1e-6), 3)
        out["game_centre"] = (target.centroid.x, target.centroid.y)
    # Which the game still draws beside it, as the dump read it from the
    # game's own rule (registered and Hong Kong landmarks; a landmark on a
    # podium of its own height stands on the drawn podium on purpose).
    drawn = item.get("footprintDrawn")
    if drawn is not None and not (item.get("ground") or {}).get("baseHeight"):
        clashes = []
        for (ring, p), flag in zip(shapes, shape_drawn):
            if flag and model.intersection(p).area > CLASH_M2:
                clashes.append(p)
        out["clashes"] = clashes
    return out


LOOSE = ("no-osm", "no-overlap", "site")


def judge(item, model, osm, game, secondary_ruler="OSM"):
    """The verdict against the buildings the game draws (its tiles merge,
    map by map, the official outlines, OpenStreetMap and Overture in the
    order each map's decision set; the houses it makes up where none is
    are not in them), with OpenStreetMap (or GSI BldA when `--gsi-optbv` is
    used on Japan maps) as the second ruler: it decides where the game's tiles
    have nothing under the model and the reference outline layer has."""
    tiles = [({"id": f"g{i}", "name": "", "notable": False}, p) for i, (_, p) in enumerate(game.get("game_shapes", []))]
    by_tiles, tile_hits = measure(item, model, tiles) if tiles else ({"verdict": "no-osm", "iou": None, "offset": None, "turn": None}, [])
    by_osm, osm_hits = measure(item, model, osm)
    hit_is_gsi = bool(osm_hits) and all(str(o.get("id", "")).startswith("gsi:") for o, _ in osm_hits)
    sec_label = "GSI BldA" if hit_is_gsi else secondary_ruler
    if by_tiles["verdict"] in LOOSE and by_osm["verdict"] not in LOOSE:
        result, hits, ruler = dict(by_osm), osm_hits, sec_label
    elif by_tiles["verdict"] == "no-osm" and by_osm["verdict"] != "no-osm":
        result, hits, ruler = dict(by_osm), osm_hits, sec_label
    else:
        result, hits, ruler = dict(by_tiles), tile_hits, game.get("game_source") or "遊戲建物"
    result["game_source"] = game.get("game_source")
    result["osm_verdict"], result["osm_iou"] = by_osm["verdict"], by_osm.get("iou")
    result["osm_names"] = by_osm.get("names", [])
    result["osm_matched"] = by_osm.get("matched", [])
    if osm_hits and tile_hits:
        from shapely.ops import unary_union
        a = unary_union([p for _, p in osm_hits]).centroid
        b = unary_union([p for _, p in tile_hits]).centroid
        result["osm_vs_game"] = round(math.hypot(a.x - b.x, a.y - b.y), 1)
    return result, hits, ruler


def ground_flags(item):
    g = item.get("ground")
    if not g:
        return None, None
    sunk = g["sunk"] if g["sunk"] >= SUNK_M and not g["byDesign"] else None
    # One on a podium of its own height (baseHeight) stands over the ground on purpose.
    floating = g["shown"] if g["shown"] >= FLOAT_M and not g["based"] and not g.get("baseHeight") else None
    return sunk, floating


# --- Drawing -------------------------------------------------------------------

def font(size):
    from PIL import ImageFont
    for path in ("/System/Library/Fonts/STHeiti Medium.ttc", "/System/Library/Fonts/Hiragino Sans GB.ttc",
                 "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"):
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def draw(item, model, shapes, hits, result, path, game=None):
    from PIL import Image, ImageDraw
    from shapely.ops import unary_union
    geoms = [model] + [p for _, p in hits]
    minx, miny, maxx, maxy = unary_union(geoms).bounds
    margin = 20
    minx, miny, maxx, maxy = minx - margin, miny - margin, maxx + margin, maxy + margin
    ppm = PX_PER_M
    if max(maxx - minx, maxy - miny) * ppm > 1600:
        ppm = 1600 / max(maxx - minx, maxy - miny)
    head = 54
    w, h = int((maxx - minx) * ppm), int((maxy - miny) * ppm) + head
    img = Image.new("RGB", (max(w, 420), h), (246, 244, 238))
    d = ImageDraw.Draw(img)

    def px(x, y):
        return ((x - minx) * ppm, head + (maxy - y) * ppm)

    def polygon(p, fill=None, outline=None, width=1):
        for g in getattr(p, "geoms", [p]):
            if g.is_empty or g.geom_type != "Polygon":
                continue
            ring = [px(x, y) for x, y in g.exterior.coords]
            if fill:
                d.polygon(ring, fill=fill)
                for hole in g.interiors:
                    d.polygon([px(x, y) for x, y in hole.coords], fill=(246, 244, 238))
            if outline:
                d.line(ring, fill=outline, width=width)

    matched = {id(p) for _, p in hits}
    for o, p in shapes:
        if id(p) not in matched:
            polygon(p, outline=(60, 110, 220), width=1)
    polygon(model, fill=(196, 196, 196), outline=(80, 80, 80), width=1)
    # The game's own buildings (Overture / the map packs): green, and orange
    # where one it does not leave out stands in the model.
    for p in (game or {}).get("clashes", []):
        polygon(p.intersection(model), fill=(245, 150, 40))
    for _, p in (game or {}).get("game_shapes", []):
        official = id(p) in game.get("official", ())
        polygon(p, outline=(140, 60, 170) if official else (30, 150, 70), width=1)
    small = font(12)
    for o, p in shapes:
        if o.get("name") and (o.get("notable") or id(p) in matched):
            x, y = px(p.representative_point().x, p.representative_point().y)
            if 0 <= x < img.width and head <= y < img.height:
                d.text((x - 20, y - 6), o["name"][:16], fill=(30, 60, 160) if id(p) not in matched else (170, 20, 20), font=small)
    for _, p in hits:
        polygon(p, outline=(220, 30, 30), width=3)
    cx, cy = px(0, 0)
    d.line([(cx - 6, cy), (cx + 6, cy)], fill=(0, 0, 0), width=2)
    d.line([(cx, cy - 6), (cx, cy + 6)], fill=(0, 0, 0), width=2)
    # 10 m bar and north.
    bx, by = 10, img.height - 14
    d.line([(bx, by), (bx + 10 * ppm, by)], fill=(0, 0, 0), width=3)
    f = font(13)
    d.text((bx + 10 * ppm + 6, by - 9), "10 m", fill=(0, 0, 0), font=f)
    d.text((img.width - 22, head + 4), "N↑", fill=(0, 0, 0), font=f)
    d.rectangle([0, 0, img.width, head], fill=(255, 255, 255))
    d.text((8, 4), f"{item['id']}  ({item['kind']}, {item['map']})", fill=(0, 0, 0), font=font(16))
    d.text((8, 28), line(result), fill=(160, 20, 20) if result["verdict"] not in ("ok",) else (20, 110, 40), font=font(14))
    img.save(path, quality=85)
    return img


def line(result):
    parts = [VERDICTS[result["verdict"]]]
    if result.get("offset") is not None:
        parts.append(f"該移 {result['offset']} m（東 {result['dx']:+} 北 {result['dy']:+}）")
    if result["verdict"] in ("fix-turn", "fix-both"):
        parts.append(f"轉 {result['turn']:+}°")
    if result.get("iou") is not None:
        parts.append(f"重疊 {result['iou']:.0%}")
    if result.get("ruler"):
        parts.insert(0, f"［{result['ruler']}］")
    if result.get("clashes"):
        parts.append(f"壓到 {result['clashes']} 棟")
    if result.get("sunk"):
        parts.append(f"埋 {result['sunk']} m")
    if result.get("floating"):
        parts.append(f"浮 {result['floating']} m")
    return "，".join(parts)


def overview(entries, path, title):
    from PIL import Image, ImageDraw
    thumb, cols, label = 300, 5, 40
    rows = max(1, math.ceil(len(entries) / cols))
    sheet = Image.new("RGB", (cols * thumb, 50 + rows * (thumb + label)), (255, 255, 255))
    d = ImageDraw.Draw(sheet)
    d.text((10, 12), title, fill=(0, 0, 0), font=font(20))
    for i, (result, img_path) in enumerate(entries):
        img = Image.open(img_path)
        img = img.crop((0, 54, img.width, img.height))
        img.thumbnail((thumb - 8, thumb - 8))
        x, y = (i % cols) * thumb, 50 + (i // cols) * (thumb + label)
        sheet.paste(img, (x + (thumb - img.width) // 2, y + (thumb - img.height) // 2))
        d.text((x + 6, y + thumb), result["id"], fill=(0, 0, 0), font=font(13))
        short = VERDICTS[result["verdict"]].replace("要修：", "")
        bits = [short]
        if result.get("offset") is not None:
            bits.append(f"{result['offset']} m")
        if result["verdict"] in ("fix-turn", "fix-both"):
            bits.append(f"{result['turn']:+}°")
        if result.get("iou") is not None:
            bits.append(f"{result['iou']:.0%}")
        if result.get("clashes"):
            bits.append(f"壓{result['clashes']}棟")
        if result.get("sunk"):
            bits.append(f"埋{result['sunk']}m")
        if result.get("floating"):
            bits.append(f"浮{result['floating']}m")
        d.text((x + 6, y + thumb + 18), " ".join(bits), fill=(160, 20, 20), font=font(12))
    sheet.save(path, quality=85)


# --- Report --------------------------------------------------------------------

def report(results, path):
    def cell_(v, fmt="{}"):
        return "" if v is None else fmt.format(v)
    lines = ["| 地標 | 類別 | 地圖 | 判定 | 該移 m（東, 北） | 該轉 ° | 重疊 | 移正後重疊 | 中心差 m | 尺 | 對 OSM 判定 | OSM 重疊 | 壓到的建物（棟／m²） | OSM 與遊戲建物差 m | 埋 m | 浮 m | OSM |",
             "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for r in sorted(results, key=lambda r: (ORDER.index(r["verdict"]), -(r.get("offset") or 0), r["id"])):
        offset = "" if r.get("offset") is None else f"{r['offset']}（{r['dx']:+}, {r['dy']:+}）"
        clash = f"{r['clashes']}／{r['clash_m2']}" if r.get("clashes") else ("0" if "clashes" in r else "")
        turn = f"{r['turn']:+}" if r["verdict"] in ("fix-turn", "fix-both") else ""
        ids = r.get("osm_matched", [])
        osm = ", ".join(ids[:3]) + (" …" if len(ids) > 3 else "")
        lines.append(f"| `{r['id']}` | {r['kind']} | {r['map']} | {VERDICTS[r['verdict']]} | {offset} | {turn} "
                     f"| {cell_(r.get('iou'), '{:.0%}')} | {cell_(r.get('fitted_iou'), '{:.0%}')} | {cell_(r.get('centroid'))} "
                     f"| {r.get('ruler', '')} | {VERDICTS.get(r.get('osm_verdict'), '')} | {cell_(r.get('osm_iou'), '{:.0%}')} | {clash} | {cell_(r.get('osm_vs_game'))} | {cell_(r.get('sunk'))} "
                     f"| {cell_(r.get('floating'))} | {osm} |")
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")


def run(args):
    with open(args.items) as f:
        items = json.load(f)
    pbfs = {}
    for spec in args.pbf:
        m, p = spec.split("=", 1)
        pbfs.setdefault(m, []).append(p)
    os.makedirs(args.out, exist_ok=True)
    os.makedirs(os.path.join(args.out, "overlays"), exist_ok=True)
    results, drawn = [], {}
    for m in sorted({i["map"] for i in items}):
        group = [i for i in items if i["map"] == m]
        if args.only:
            active_group = [i for i in group if i["id"] in args.only]
        else:
            active_group = group
        use_gsi = bool(getattr(args, "gsi_optbv", False)) and is_japan_map(m, active_group or group)
        if m not in pbfs and not use_gsi:
            print(f"no extract for {m}: {len(group)} skipped", file=sys.stderr)
            continue
        outlines = []
        secondary_ruler = "OSM"
        if m in pbfs:
            outlines.extend(read_osm(pbfs[m], group, os.path.join(args.cache, f"{m}.json") if args.cache else None))
        if use_gsi:
            gsi_cache = getattr(args, "optbv_cache", None) or (os.path.join(args.cache, "gsi-optbv") if args.cache else os.path.join(args.out, "optbv-cache"))
            gsi_outlines = read_gsi_optbv(
                active_group or group,
                cache_dir=gsi_cache,
                source=getattr(args, "optbv_source", None),
            )
            outlines.extend(gsi_outlines)
            if m not in pbfs:
                secondary_ruler = "GSI BldA"
            print(f"{m}: +{len(gsi_outlines)} GSI optimal_bvmap BldA outlines (出典：国土地理院最適化ベクトルタイル)", file=sys.stderr)
        print(f"{m}: {len(group)} models, {len(outlines)} outlines", file=sys.stderr)
        for item in group:
            if args.only and item["id"] not in args.only:
                continue
            model = model_shape(item)
            if model is None:
                continue
            shapes = osm_shapes(item, outlines)
            game = game_layer(item, model)
            result, hits, ruler = judge(item, model, shapes, game, secondary_ruler=secondary_ruler)
            result["ruler"] = ruler
            if "clashes" in game:
                result["clashes"] = len(game["clashes"])
                result["clash_m2"] = round(sum(model.intersection(p).area for p in game["clashes"]), 1)
            result.update(id=item["id"], kind=item["kind"], map=m, height=item["height"])
            result["sunk"], result["floating"] = ground_flags(item)
            img = os.path.join(args.out, "overlays", item["id"] + ".jpg")
            draw(item, model, shapes, hits, result, img, game)
            drawn[item["id"]] = img
            results.append(result)
    with open(os.path.join(args.out, "results.json"), "w") as f:
        json.dump(results, f, ensure_ascii=False, indent=1)
    report(results, os.path.join(args.out, "report.md"))
    if args.pick:
        # The ones a person looked at and kept, in their order.
        with open(args.pick) as f:
            picked = [line.split()[0] for line in f if line.strip() and not line.startswith("#")]
        by_id = {r["id"]: r for r in results}
        flagged = [by_id[i] for i in picked if i in by_id]
    else:
        flagged = [r for r in results if r["verdict"].startswith("fix") or r.get("sunk") or r.get("floating")]
        flagged.sort(key=lambda r: (ORDER.index(r["verdict"]), -(r.get("offset") or 0)))
    if flagged:
        overview([(r, drawn[r["id"]]) for r in flagged], os.path.join(args.out, "overview.jpg"),
                 f"要修或要看的 {len(flagged)} 個（共 {len(results)} 個；紅＝對到的外框，綠＝遊戲建物（OSM／Overture），紫＝政府圖，藍＝OSM，橘＝壓進模型的，灰＝模型）")
    counts = {}
    for r in results:
        counts[r["verdict"]] = counts.get(r["verdict"], 0) + 1
    print(json.dumps(counts, ensure_ascii=False), file=sys.stderr)


def selftest():
    from shapely.geometry import Polygon, box
    from shapely import affinity
    osm = box(-20, -5, 20, 5)
    item = {"id": "t", "kind": "registry", "map": "x", "latitude": 0, "longitude": 0, "eastPerDegree": 1, "northPerDegree": 1}
    shapes = [({"id": "w1", "name": "a"}, osm), ({"id": "w2", "name": ""}, box(40, 40, 50, 50))]
    r, _ = measure(item, box(-19, -5, 21, 5), shapes)
    assert r["verdict"] == "ok" and abs(r["centroid"] - 1) < 0.01, r
    r, _ = measure(item, affinity.translate(osm, 7, 0), shapes)
    assert r["verdict"] == "fix-offset" and abs(r["dx"] + 7) <= 0.5 and r["fitted_iou"] > 0.95, r
    r, _ = measure(item, affinity.rotate(osm, 20, origin=(0, 0)), shapes)
    assert r["verdict"] == "fix-turn" and abs(r["turn"] + 20) <= 1, r
    r, _ = measure(item, affinity.translate(osm, 0, 30), shapes)
    assert r["verdict"] == "no-overlap", r
    r, _ = measure(item, box(200, 200, 210, 210), shapes)
    assert r["verdict"] == "no-osm", r
    # A square turned 80 degrees is 10 off.
    sq = box(-10, -10, 10, 10)
    r, _ = measure(item, affinity.rotate(sq, 3, origin=(0, 0)), [({"id": "s", "name": ""}, sq)])
    assert r["verdict"] == "ok", r
    # A model that is only half of its outline stays where it is.
    r, _ = measure(item, box(-20, -5, 0, 5), shapes)
    assert r["verdict"] == "ok" and r["offset"] is None, r
    # The model from triangles.
    tri = {"triangles": [[0, 0, 4, 0, 4, 4], [0, 0, 4, 4, 0, 4]]}
    assert abs(model_shape(tri).area - 16) < 0.1
    assert ground_flags({"ground": {"sunk": 0.8, "shown": 0, "based": True, "byDesign": False}}) == (0.8, None)
    assert ground_flags({"ground": {"sunk": 0.8, "shown": 0.9, "based": False, "byDesign": True}}) == (None, 0.9)
    # The game's own buildings: one under the model is left out, one
    # the game still draws beside it that reaches into it stands in it.
    game = game_layer({"kind": "registry", "footprints": [[[2, 2], [8, 2], [8, 8], [2, 8], [2, 2]],
                                                        [[6, 5], [20, 2], [25, 5], [20, 8], [6, 5]],
                                                        [[30, 30], [40, 30], [40, 40], [30, 30]]],
                       "footprintDrawn": [False, True, True]}, box(0, 0, 10, 10))
    assert len(game["clashes"]) == 1 and game["clashes"][0].intersection(box(0, 0, 10, 10)).area > 2, game
    assert game_layer({"kind": "taipei", "footprints": []}, box(0, 0, 10, 10)).get("clashes") is None
    print("selftest ok")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--items")
    ap.add_argument("--pbf", action="append", default=[], help="MAP=extract.pbf (repeat; several for one map)")
    ap.add_argument("--cache", help="folder for the outlines read from each map's extracts")
    ap.add_argument("--gsi-optbv", action="store_true",
                    help="use/supplement Japan maps (e.g. fukuoka) with GSI optimal_bvmap BldA outlines (no kyushu.pbf needed)")
    ap.add_argument("--optbv-cache", help="folder caching GSI optimal_bvmap PMTiles (default CACHE/gsi-optbv or OUT/optbv-cache)")
    ap.add_argument("--optbv-source", help="override GSI optimal_bvmap PMTiles URL or local path")
    ap.add_argument("--out")
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--pick", help="a file of ids (one a line, # for comments) to put in the overview instead of every flagged one")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        selftest()
        return
    if not (args.items and args.out):
        ap.error("--items and --out are needed")
    run(args)


if __name__ == "__main__":
    main()
