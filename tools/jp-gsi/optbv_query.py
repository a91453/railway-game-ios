#!/usr/bin/env python3
"""Query and calibrate Japanese map data against GSI Optimal Vector Tiles
(国土地理院最適化ベクトルタイル, optimal_bvmap-v1.pmtiles).

Pure Python 3 standard library (zero third-party dependencies). Offline
development / calibration / studio surveying tool only — never used by the
iOS runtime.

Data source & attribution:
    国土地理院最適化ベクトルタイル
    https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/optimal_bvmap-v1.pmtiles
    Licence: 国土地理院コンテンツ利用規約（出典：国土地理院最適化ベクトルタイル）

Subcommands:
    query        Fetch/decode z=16 GSI layers around (lat, lon) -> JSON + optional SVG
    audit-rail   Compare MapPack track_lines.geojson & rail_structures.json against GSI RailCL
    audit-roads  Compare MapPack basemap.pmtiles z=14 roads against GSI RdCL widths & levels
"""

from __future__ import annotations

import argparse
import gzip
import json
import math
import os
import statistics
import struct
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Iterator

GSI_OPTBV_URL = "https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/optimal_bvmap-v1.pmtiles"
GSI_CREDIT = "出典：国土地理院最適化ベクトルタイル（国土地理院コンテンツ利用規約）"
UA = "railway-game-jp-gsi/1.0"

DEFAULT_LAYERS = ("BldA", "RailCL", "RailTrCL", "RdCL", "RdEdg")
ALL_KNOWN_LAYERS = (
    "BldA",
    "RailCL",
    "RailTrCL",
    "RdCL",
    "RdEdg",
    "RdCompt",
    "StrctArea",
    "StrctLine",
    "WA",
    "WL",
    "Cntr",
    "Anno",
)

# Built-in Kyushu hub presets for audit-roads
KYUSHU_HUBS: dict[str, tuple[float, float]] = {
    "hakata": (33.5900, 130.4204),
    "tenjin": (33.5904, 130.3989),
    "nagasaki": (32.7523, 129.8691),
    "kagoshima": (31.5838, 130.5410),
    "kumamoto": (32.7903, 130.6889),
    "kokura": (33.8867, 130.8825),
    "oita": (33.2328, 131.6066),
    "tosu": (33.3740, 130.5197),
    "miyazaki": (31.9157, 131.4319),
    "saga": (33.2643, 130.2974),
}

# --- Semantic code tables ------------------------------------------------------

BLDA_CODE_LABELS: dict[int, tuple[str, str]] = {
    3101: ("ordinary_building", "普通建物"),
    3102: ("solid_building", "堅ろう建物"),
    3103: ("ordinary_wallless", "普通無壁舎"),
    3111: ("wallless_canopy", "普通無壁舎（車站雨棚等）"),
    3112: ("solid_wallless_canopy", "堅ろう無壁舎（大型雨棚等）"),
}
BLDA_CANOPY_CODES = {3103, 3111, 3112}

RAILCL_STATE_TO_KIND: dict[str, str] = {
    "通常部": "surface",
    "橋・高架": "bridge",
    "トンネル": "tunnel",
    "地下": "underground",
    "雪覆い": "snow_shed",
    "路面": "tram_surface",
}

RAILTRCL_CODE_INFO: dict[int, tuple[str, str]] = {
    2801: ("conventional", "surface"),
    2802: ("conventional", "bridge"),
    2803: ("conventional", "tunnel"),
    2804: ("conventional", "underground"),
    2805: ("conventional", "snow_shed"),
    2811: ("special", "surface"),
    2812: ("special", "bridge"),
    2813: ("special", "tunnel"),
    2814: ("special", "underground"),
    2821: ("tram", "surface"),
    2822: ("tram", "bridge"),
    2823: ("tram", "tunnel"),
    2841: ("shinkansen", "surface"),
    2842: ("shinkansen", "bridge"),
    2843: ("shinkansen", "tunnel"),
    2844: ("shinkansen", "underground"),
    2845: ("shinkansen", "snow_shed"),
}

RDCL_BRIDGE_CODES = {2703, 2713, 2723, 2733}
RDCL_TUNNEL_CODES = {2704, 2714, 2724, 2734}

RDCOMPT_CODE_LABELS: dict[int, tuple[str, str]] = {
    2401: ("tunnel_road", "隧道內道"),
    2411: ("median", "中央分隔島"),
}

# Expected typical width range (m) for OpenMapTiles transportation classes (heuristic for audit-roads)
ROAD_CLASS_EXPECTED_WIDTH_M: dict[str, tuple[float, float]] = {
    "motorway": (12.0, 45.0),
    "trunk": (10.0, 45.0),
    "primary": (8.0, 45.0),
    "secondary": (5.5, 35.0),
    "tertiary": (4.0, 25.0),
    "minor": (2.0, 15.0),
    "service": (1.5, 12.0),
    "track": (1.0, 8.0),
}


def _int_or_none(val: Any) -> int | None:
    if isinstance(val, bool) or val is None:
        return None
    if isinstance(val, int):
        return val
    try:
        return int(str(val).strip())
    except (ValueError, TypeError):
        return None


def classify_feature(layer_name: str, props: dict[str, Any]) -> dict[str, Any]:
    """Return structured semantic metadata decoded from GSI optimal_bvmap properties."""
    code = _int_or_none(props.get("vt_code"))
    lvorder = _int_or_none(props.get("vt_lvorder"))
    sem: dict[str, Any] = {}
    if code is not None:
        sem["vt_code"] = code
    if lvorder is not None:
        sem["lvorder"] = lvorder

    if layer_name == "BldA":
        cat, label = BLDA_CODE_LABELS.get(code or -1, ("other_building", f"建物({code})"))
        sem["category"] = cat
        sem["label"] = label
        sem["is_canopy"] = code in BLDA_CANOPY_CODES
    elif layer_name == "RailCL":
        state = str(props.get("vt_railstate") or "")
        sem["railstate"] = state
        sem["structure_kind"] = RAILCL_STATE_TO_KIND.get(state, "unknown")
        sem["sngldbl"] = str(props.get("vt_sngldbl") or "")
        sem["rtcode"] = str(props.get("vt_rtcode") or "")
    elif layer_name == "RailTrCL":
        rail_class, struct_kind = RAILTRCL_CODE_INFO.get(code or -1, ("other", "unknown"))
        sem["rail_class"] = rail_class
        sem["structure_kind"] = struct_kind
    elif layer_name == "RdCL":
        width_cm = _int_or_none(props.get("vt_width"))
        if width_cm is not None and width_cm > 0:
            sem["width_cm"] = width_cm
            sem["width_m"] = round(width_cm / 100.0, 2)
        sem["rnkwidth"] = str(props.get("vt_rnkwidth") or "")
        sem["rdctg"] = str(props.get("vt_rdctg") or "")
        if code in RDCL_BRIDGE_CODES:
            sem["structure_kind"] = "bridge"
        elif code in RDCL_TUNNEL_CODES:
            sem["structure_kind"] = "tunnel"
        else:
            sem["structure_kind"] = "surface"
    elif layer_name == "RdCompt":
        cat, label = RDCOMPT_CODE_LABELS.get(code or -1, ("road_component", f"道路構成({code})"))
        sem["category"] = cat
        sem["label"] = label
    elif layer_name == "RdEdg":
        sem["category"] = "bridge_edge" if code in (2223, 2224) else "road_edge"
    elif layer_name == "Cntr":
        alti = props.get("vt_alti")
        if alti is not None:
            sem["altitude_m"] = alti
    elif layer_name == "Anno":
        if "vt_text" in props:
            sem["text"] = str(props["vt_text"])
    return sem


# --- Coordinates & Hilbert Curve (PMTiles v3) ----------------------------------

def zxy_to_tileid(z: int, x: int, y: int) -> int:
    """Convert slippy tile (z, x, y) to PMTiles v3 Hilbert tile ID."""
    if z < 0:
        raise ValueError(f"negative zoom: {z}")
    if z == 0:
        if x != 0 or y != 0:
            raise ValueError(f"invalid z=0 tile: ({x}, {y})")
        return 0
    n = 1 << z
    if not (0 <= x < n and 0 <= y < n):
        raise ValueError(f"tile ({z}, {x}, {y}) out of bounds")
    base = ((1 << (2 * z)) - 1) // 3
    d = 0
    tx, ty = x, y
    s = 1 << (z - 1)
    while s > 0:
        rx = 1 if (tx & s) else 0
        ry = 1 if (ty & s) else 0
        d += s * s * ((3 * rx) ^ ry)
        if ry == 0:
            if rx == 1:
                tx = n - 1 - tx
                ty = n - 1 - ty
            tx, ty = ty, tx
        s >>= 1
    return base + d


def tileid_to_zxy(tid: int) -> tuple[int, int, int]:
    """Inverse of zxy_to_tileid: PMTiles v3 Hilbert tile ID -> (z, x, y)."""
    if tid < 0:
        raise ValueError(f"negative tile id: {tid}")
    z = 0
    while ((1 << (2 * (z + 1))) - 1) // 3 <= tid:
        z += 1
    d = tid - ((1 << (2 * z)) - 1) // 3
    x = y = 0
    s = 1
    while s < (1 << z):
        rx = 1 & (d // 2)
        ry = 1 & (d ^ rx)
        if ry == 0:
            if rx == 1:
                x = s - 1 - x
                y = s - 1 - y
            x, y = y, x
        x += s * rx
        y += s * ry
        d //= 4
        s *= 2
    return z, x, y


def latlon_to_tile(lat: float, lon: float, z: int) -> tuple[int, int]:
    """Slippy tile (x, y) containing (lat, lon) at zoom z."""
    n = 1 << z
    x = int(math.floor((lon + 180.0) / 360.0 * n))
    lat_rad = math.radians(max(-85.05112878, min(85.05112878, lat)))
    y = int(math.floor((1.0 - math.asinh(math.tan(lat_rad)) / math.pi) / 2.0 * n))
    return max(0, min(n - 1, x)), max(0, min(n - 1, y))


def tile_pixel_to_latlon(z: int, x: int, y: int, px: float, py: float, extent: int = 4096) -> tuple[float, float]:
    """Convert MVT tile pixel coordinate (px, py) to WGS84 (lat, lon)."""
    n = 1 << z
    lon = (x + px / extent) / n * 360.0 - 180.0
    lat_rad = math.atan(math.sinh(math.pi * (1.0 - 2.0 * (y + py / extent) / n)))
    return math.degrees(lat_rad), lon


def latlon_to_local(lat: float, lon: float, lat0: float, lon0: float) -> tuple[float, float]:
    """Local metres (x_east, y_north) relative to (lat0, lon0), matching survey.py."""
    x_east = (lon - lon0) * 111320.0 * math.cos(math.radians(lat0))
    y_north = (lat - lat0) * 110574.0
    return x_east, y_north


def local_to_latlon(x_east: float, y_north: float, lat0: float, lon0: float) -> tuple[float, float]:
    """Inverse of latlon_to_local."""
    lat = lat0 + y_north / 110574.0
    lon = lon0 + x_east / (111320.0 * math.cos(math.radians(lat0)))
    return lat, lon


def tiles_for_bbox(lat: float, lon: float, radius_m: float, z: int = 16) -> list[tuple[int, int, int]]:
    """All (z, x, y) tiles intersecting a square of half-size radius_m around (lat, lon)."""
    dlat = radius_m / 110574.0
    dlon = radius_m / (111320.0 * max(math.cos(math.radians(lat)), 0.01))
    x_min, y_min = latlon_to_tile(lat + dlat, lon - dlon, z)
    x_max, y_max = latlon_to_tile(lat - dlat, lon + dlon, z)
    tiles: list[tuple[int, int, int]] = []
    for tx in range(min(x_min, x_max), max(x_min, x_max) + 1):
        for ty in range(min(y_min, y_max), max(y_min, y_max) + 1):
            tiles.append((z, tx, ty))
    return tiles


# --- Protobuf / Varint / PMTiles v3 Reader -------------------------------------

def _read_varint(buf: bytes, pos: int) -> tuple[int, int]:
    val = 0
    shift = 0
    n = len(buf)
    while pos < n:
        b = buf[pos]
        pos += 1
        val |= (b & 0x7F) << shift
        if b < 0x80:
            return val, pos
        shift += 7
    raise ValueError("truncated varint")


def _zigzag_decode(v: int) -> int:
    return (v >> 1) ^ -(v & 1)


def decode_pmtiles_directory(raw: bytes) -> list[tuple[int, int, int, int]]:
    """Decode PMTiles v3 directory -> list of (tile_id, offset, length, run_length)."""
    if not raw:
        return []
    num_entries, pos = _read_varint(raw, 0)
    tile_ids: list[int] = []
    last_id = 0
    for _ in range(num_entries):
        delta, pos = _read_varint(raw, pos)
        last_id += delta
        tile_ids.append(last_id)
    run_lengths: list[int] = []
    for _ in range(num_entries):
        rl, pos = _read_varint(raw, pos)
        run_lengths.append(rl)
    lengths: list[int] = []
    for _ in range(num_entries):
        ln, pos = _read_varint(raw, pos)
        lengths.append(ln)
    offsets: list[int] = []
    for i in range(num_entries):
        val, pos = _read_varint(raw, pos)
        if val == 0 and i > 0:
            offsets.append(offsets[i - 1] + lengths[i - 1])
        else:
            offsets.append(val - 1)
    return list(zip(tile_ids, offsets, lengths, run_lengths))


def _find_dir_entry(entries: list[tuple[int, int, int, int]], tid: int) -> tuple[int, int, int, int] | None:
    lo, hi = 0, len(entries) - 1
    while lo <= hi:
        mid = (lo + hi) // 2
        if entries[mid][0] <= tid:
            lo = mid + 1
        else:
            hi = mid - 1
    if hi < 0:
        return None
    return entries[hi]


def _decompress(data: bytes, compression: int) -> bytes:
    if compression in (0, 1):
        return data
    if compression == 2:
        return gzip.decompress(data)
    raise ValueError(f"unsupported PMTiles compression code: {compression}")


class PMTilesReader:
    """PMTiles v3 reader supporting HTTP Range requests and local files, with disk cache."""

    def __init__(self, source: str | Path = GSI_OPTBV_URL, cache_dir: str | Path | None = None, timeout: int = 30):
        self.source = str(source)
        self.is_url = self.source.startswith(("http://", "https://"))
        self.cache_dir = Path(cache_dir) if cache_dir else None
        self.timeout = timeout
        self._header: dict[str, Any] | None = None
        self._root_dir: list[tuple[int, int, int, int]] | None = None
        self._leaf_cache: dict[tuple[int, int], list[tuple[int, int, int, int]]] = {}
        self._local_fh = None
        self.stats = {"http_requests": 0, "http_bytes": 0, "cache_hits": 0, "file_reads": 0}

    def close(self) -> None:
        if self._local_fh is not None:
            self._local_fh.close()
            self._local_fh = None

    def __enter__(self) -> PMTilesReader:
        return self

    def __exit__(self, *_exc: Any) -> None:
        self.close()

    def _read_range(self, offset: int, length: int) -> bytes:
        if length <= 0:
            return b""
        if not self.is_url:
            if self._local_fh is None:
                self._local_fh = open(self.source, "rb")
            self._local_fh.seek(offset)
            self.stats["file_reads"] += 1
            return self._local_fh.read(length)
        end = offset + length - 1
        req = urllib.request.Request(
            self.source,
            headers={"Range": f"bytes={offset}-{end}", "User-Agent": UA},
        )
        last_err: Exception | None = None
        for attempt in range(3):
            try:
                with urllib.request.urlopen(req, timeout=self.timeout) as resp:
                    data = resp.read()
                self.stats["http_requests"] += 1
                self.stats["http_bytes"] += len(data)
                return data
            except (urllib.error.URLError, TimeoutError) as exc:
                last_err = exc
                if attempt < 2:
                    time.sleep(0.4 * (attempt + 1))
        raise RuntimeError(f"Range fetch failed ({offset}..{end}) from {self.source}: {last_err}")

    def _cache_read(self, name: str) -> bytes | None:
        if not self.cache_dir:
            return None
        path = self.cache_dir / name
        if path.is_file():
            self.stats["cache_hits"] += 1
            return path.read_bytes()
        return None

    def _cache_write(self, name: str, data: bytes) -> None:
        if not self.cache_dir:
            return
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        path = self.cache_dir / name
        tmp = path.with_suffix(path.suffix + ".tmp")
        tmp.write_bytes(data)
        os.replace(tmp, path)

    @property
    def header(self) -> dict[str, Any]:
        if self._header is None:
            raw = self._cache_read("header.bin")
            if raw is None:
                raw = self._read_range(0, 127)
                if len(raw) < 127 or raw[:7] != b"PMTiles" or raw[7] != 3:
                    raise ValueError(f"not a valid PMTiles v3 archive: {self.source}")
                self._cache_write("header.bin", raw)
            f = struct.unpack_from("<BQQQQQQQQQQQBBBBBBiiiiBii", raw, 7)
            self._header = {
                "version": f[0],
                "root_dir_offset": f[1],
                "root_dir_length": f[2],
                "metadata_offset": f[3],
                "metadata_length": f[4],
                "leaf_dirs_offset": f[5],
                "leaf_dirs_length": f[6],
                "tile_data_offset": f[7],
                "tile_data_length": f[8],
                "n_addressed_tiles": f[9],
                "n_tile_entries": f[10],
                "n_tile_contents": f[11],
                "clustered": bool(f[12]),
                "internal_compression": f[13],
                "tile_compression": f[14],
                "tile_type": f[15],
                "min_zoom": f[16],
                "max_zoom": f[17],
                "bounds": (f[18] / 1e7, f[19] / 1e7, f[20] / 1e7, f[21] / 1e7),
                "center": (f[23] / 1e7, f[24] / 1e7, f[22]),
            }
        return self._header

    def metadata(self) -> dict[str, Any]:
        cached = self._cache_read("metadata.json")
        if cached is not None:
            return json.loads(cached.decode("utf-8"))
        h = self.header
        raw = self._read_range(h["metadata_offset"], h["metadata_length"])
        dec = _decompress(raw, h["internal_compression"])
        self._cache_write("metadata.json", dec)
        return json.loads(dec.decode("utf-8"))

    def _get_root_dir(self) -> list[tuple[int, int, int, int]]:
        if self._root_dir is None:
            raw = self._cache_read("root_dir.bin")
            h = self.header
            if raw is None:
                raw = self._read_range(h["root_dir_offset"], h["root_dir_length"])
                self._cache_write("root_dir.bin", raw)
            self._root_dir = decode_pmtiles_directory(_decompress(raw, h["internal_compression"]))
        return self._root_dir

    def _get_leaf_dir(self, offset: int, length: int) -> list[tuple[int, int, int, int]]:
        key = (offset, length)
        if key not in self._leaf_cache:
            cname = f"leaf_{offset}_{length}.bin"
            raw = self._cache_read(cname)
            h = self.header
            if raw is None:
                raw = self._read_range(h["leaf_dirs_offset"] + offset, length)
                self._cache_write(cname, raw)
            self._leaf_cache[key] = decode_pmtiles_directory(_decompress(raw, h["internal_compression"]))
        return self._leaf_cache[key]

    def get_tile(self, z: int, x: int, y: int) -> bytes | None:
        """Return decompressed MVT bytes for (z, x, y), or None if absent."""
        cname = f"z{z}_{x}_{y}.mvt"
        cached = self._cache_read(cname)
        if cached is not None:
            return cached if cached else None

        tid = zxy_to_tileid(z, x, y)
        entries = self._get_root_dir()
        for _depth in range(4):
            entry = _find_dir_entry(entries, tid)
            if entry is None:
                return None
            eid, eoff, elen, erun = entry
            if erun == 0:
                entries = self._get_leaf_dir(eoff, elen)
            else:
                if tid >= eid + erun:
                    return None
                h = self.header
                raw = self._read_range(h["tile_data_offset"] + eoff, elen)
                mvt = _decompress(raw, h["tile_compression"])
                self._cache_write(cname, mvt)
                return mvt
        return None


# --- MVT v2.1 Protobuf Decoder -------------------------------------------------

def _iter_pb_fields(buf: bytes) -> Iterator[tuple[int, int, Any]]:
    pos = 0
    n = len(buf)
    while pos < n:
        key, pos = _read_varint(buf, pos)
        field_num, wire_type = key >> 3, key & 7
        if wire_type == 0:
            val, pos = _read_varint(buf, pos)
            yield field_num, wire_type, val
        elif wire_type == 1:
            val = buf[pos : pos + 8]
            pos += 8
            yield field_num, wire_type, val
        elif wire_type == 2:
            length, pos = _read_varint(buf, pos)
            val = buf[pos : pos + length]
            pos += length
            yield field_num, wire_type, val
        elif wire_type == 5:
            val = buf[pos : pos + 4]
            pos += 4
            yield field_num, wire_type, val
        else:
            raise ValueError(f"unsupported protobuf wire type: {wire_type}")


def _decode_packed_varints(buf: bytes) -> list[int]:
    out: list[int] = []
    pos = 0
    n = len(buf)
    while pos < n:
        b = buf[pos]
        pos += 1
        if b < 0x80:
            out.append(b)
        else:
            val = b & 0x7F
            shift = 7
            while True:
                b = buf[pos]
                pos += 1
                val |= (b & 0x7F) << shift
                if b < 0x80:
                    out.append(val)
                    break
                shift += 7
    return out


def _decode_mvt_value(buf: bytes) -> Any:
    for fn, _wt, val in _iter_pb_fields(buf):
        if fn == 1:
            return val.decode("utf-8", errors="replace")
        if fn == 2:
            return struct.unpack("<f", val)[0]
        if fn == 3:
            return struct.unpack("<d", val)[0]
        if fn == 4:
            return val - (1 << 64) if val >= (1 << 63) else val
        if fn == 5:
            return val
        if fn == 6:
            return _zigzag_decode(val)
        if fn == 7:
            return bool(val)
    return None


def _signed_area_tile(ring: list[tuple[int, int]]) -> float:
    """Shoelace signed area in tile coordinates (+x right, +y down).
    Per MVT v2.1 spec §4.3.4.4: exterior rings are CW (positive area),
    interior hole rings are CCW (negative area)."""
    n = len(ring)
    if n < 3:
        return 0.0
    acc = 0
    for i in range(n):
        x1, y1 = ring[i]
        x2, y2 = ring[(i + 1) % n]
        acc += x1 * y2 - x2 * y1
    return 0.5 * acc


def decode_mvt_geometry(geom_type: int, cmds: list[int]) -> tuple[str, Any]:
    """Decode MVT v2.1 command integers into tile-coordinate geometries.

    Returns:
      - ("Point", [(x, y), ...])
      - ("LineString", [[(x, y), ...], ...])
      - ("Polygon", [{"outer": [(x, y), ...], "holes": [[(x, y), ...], ...]}, ...])
    """
    i = 0
    n = len(cmds)
    cx = cy = 0

    if geom_type == 1:  # POINT
        pts: list[tuple[int, int]] = []
        while i < n:
            cmd = cmds[i]
            cid, count = cmd & 0x7, cmd >> 3
            i += 1
            if cid == 1:  # MoveTo
                for _ in range(count):
                    cx += _zigzag_decode(cmds[i])
                    cy += _zigzag_decode(cmds[i + 1])
                    i += 2
                    pts.append((cx, cy))
            else:
                break
        return "Point", pts

    if geom_type == 2:  # LINESTRING
        lines: list[list[tuple[int, int]]] = []
        cur: list[tuple[int, int]] = []
        while i < n:
            cmd = cmds[i]
            cid, count = cmd & 0x7, cmd >> 3
            i += 1
            if cid == 1:  # MoveTo starts a new linestring
                if len(cur) >= 2:
                    lines.append(cur)
                cur = []
                for _ in range(count):
                    cx += _zigzag_decode(cmds[i])
                    cy += _zigzag_decode(cmds[i + 1])
                    i += 2
                    cur.append((cx, cy))
            elif cid == 2:  # LineTo
                for _ in range(count):
                    cx += _zigzag_decode(cmds[i])
                    cy += _zigzag_decode(cmds[i + 1])
                    i += 2
                    cur.append((cx, cy))
            elif cid == 7:  # ClosePath (rare on LineString)
                if cur:
                    cur.append(cur[0])
        if len(cur) >= 2:
            lines.append(cur)
        return "LineString", lines

    if geom_type == 3:  # POLYGON
        rings: list[list[tuple[int, int]]] = []
        cur_ring: list[tuple[int, int]] = []
        while i < n:
            cmd = cmds[i]
            cid, count = cmd & 0x7, cmd >> 3
            i += 1
            if cid == 1:  # MoveTo
                if len(cur_ring) >= 3:
                    rings.append(cur_ring)
                cur_ring = []
                for _ in range(count):
                    cx += _zigzag_decode(cmds[i])
                    cy += _zigzag_decode(cmds[i + 1])
                    i += 2
                    cur_ring.append((cx, cy))
            elif cid == 2:  # LineTo
                for _ in range(count):
                    cx += _zigzag_decode(cmds[i])
                    cy += _zigzag_decode(cmds[i + 1])
                    i += 2
                    cur_ring.append((cx, cy))
            elif cid == 7:  # ClosePath
                if len(cur_ring) >= 3:
                    rings.append(cur_ring)
                cur_ring = []
        if len(cur_ring) >= 3:
            rings.append(cur_ring)

        polygons: list[dict[str, Any]] = []
        for ring in rings:
            area = _signed_area_tile(ring)
            if area > 0:
                polygons.append({"outer": ring, "holes": []})
            elif area < 0:
                if polygons:
                    polygons[-1]["holes"].append(ring)
                else:
                    # Fallback for malformed negative-only polygon: flip to outer
                    polygons.append({"outer": list(reversed(ring)), "holes": []})
        return "Polygon", polygons

    return "Unknown", []


def decode_mvt(raw: bytes, layers: set[str] | None = None) -> dict[str, dict[str, Any]]:
    """Decode raw (uncompressed) MVT v2.1 bytes into {layer_name: {name, extent, features}}."""
    result: dict[str, dict[str, Any]] = {}
    for fn, wt, layer_buf in _iter_pb_fields(raw):
        if fn != 3 or wt != 2:
            continue
        name = ""
        extent = 4096
        keys: list[str] = []
        values: list[Any] = []
        raw_features: list[bytes] = []
        for lfn, _lwt, lval in _iter_pb_fields(layer_buf):
            if lfn == 1:
                name = lval.decode("utf-8", errors="replace")
            elif lfn == 5:
                extent = lval
            elif lfn == 3:
                keys.append(lval.decode("utf-8", errors="replace"))
            elif lfn == 4:
                values.append(_decode_mvt_value(lval))
            elif lfn == 2:
                raw_features.append(lval)
        if layers is not None and name not in layers:
            continue
        features: list[dict[str, Any]] = []
        for fbuf in raw_features:
            fid: int | None = None
            tags: list[int] = []
            gtype = 0
            geom_cmds: list[int] = []
            for ffn, _fwt, fval in _iter_pb_fields(fbuf):
                if ffn == 1:
                    fid = fval
                elif ffn == 2:
                    tags = _decode_packed_varints(fval)
                elif ffn == 3:
                    gtype = fval
                elif ffn == 4:
                    geom_cmds = _decode_packed_varints(fval)
            props: dict[str, Any] = {}
            for k_idx in range(0, len(tags) - 1, 2):
                ki, vi = tags[k_idx], tags[k_idx + 1]
                if ki < len(keys) and vi < len(values):
                    props[keys[ki]] = values[vi]
            gname, geom = decode_mvt_geometry(gtype, geom_cmds)
            features.append({"id": fid, "type": gname, "properties": props, "geometry": geom})
        result[name] = {"name": name, "extent": extent, "features": features}
    return result


# --- Geometry & Query Helpers --------------------------------------------------

def _point_in_radius(pts: list[tuple[float, float]], radius: float) -> bool:
    """True if any vertex or the bounding box of `pts` intersects [-radius, radius]^2."""
    if not pts:
        return False
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    return max(xs) >= -radius and min(xs) <= radius and max(ys) >= -radius and min(ys) <= radius


def _tile_pixel_bounds(z: int, tx: int, ty: int, extent: int, lat0: float, lon0: float, radius_m: float) -> tuple[float, float, float, float]:
    """Approximate tile pixel bounds (px_min, py_min, px_max, py_max) for radius_m around (lat0, lon0)."""
    dlat = radius_m / 110574.0
    dlon = radius_m / (111320.0 * max(math.cos(math.radians(lat0)), 0.01))
    n = 1 << z
    px_min = ((lon0 - dlon + 180.0) / 360.0 * n - tx) * extent
    px_max = ((lon0 + dlon + 180.0) / 360.0 * n - tx) * extent
    y_north = (1.0 - math.asinh(math.tan(math.radians(lat0 + dlat))) / math.pi) / 2.0 * n
    y_south = (1.0 - math.asinh(math.tan(math.radians(lat0 - dlat))) / math.pi) / 2.0 * n
    py_min = (y_north - ty) * extent
    py_max = (y_south - ty) * extent
    return px_min, py_min, px_max, py_max


def _geom_hits_px_box(gtype: str, geom: Any, box: tuple[float, float, float, float]) -> bool:
    px0, py0, px1, py1 = box
    if gtype == "Point":
        return any(px0 <= x <= px1 and py0 <= y <= py1 for x, y in geom)
    if gtype == "LineString":
        for line in geom:
            xs = [p[0] for p in line]
            ys = [p[1] for p in line]
            if max(xs) >= px0 and min(xs) <= px1 and max(ys) >= py0 and min(ys) <= py1:
                return True
        return False
    if gtype == "Polygon":
        for poly in geom:
            outer = poly["outer"]
            xs = [p[0] for p in outer]
            ys = [p[1] for p in outer]
            if max(xs) >= px0 and min(xs) <= px1 and max(ys) >= py0 and min(ys) <= py1:
                return True
        return False
    return False


def _project_feature(
    feat: dict[str, Any],
    z: int,
    tx: int,
    ty: int,
    extent: int,
    lat0: float,
    lon0: float,
    layer_name: str,
    radius_m: float | None = None,
    px_box: tuple[float, float, float, float] | None = None,
) -> dict[str, Any] | None:
    """Convert a decoded MVT feature from tile coords to WGS84 & local metres."""
    gtype = feat["type"]
    geom = feat["geometry"]
    if px_box is not None and not _geom_hits_px_box(gtype, geom, px_box):
        return None

    n = float(1 << z)
    inv_ext = 1.0 / extent
    kx = 111320.0 * math.cos(math.radians(lat0))
    ky = 110574.0
    pi = math.pi
    sinh = math.sinh
    atan = math.atan
    degrees = math.degrees

    def conv_pts(pts: list[tuple[int, int]]) -> tuple[list[list[float]], list[list[float]]]:
        wgs: list[list[float]] = []
        loc: list[list[float]] = []
        for px, py in pts:
            lon = (tx + px * inv_ext) / n * 360.0 - 180.0
            lat = degrees(atan(sinh(pi * (1.0 - 2.0 * (ty + py * inv_ext) / n))))
            wgs.append([round(lat, 7), round(lon, 7)])
            loc.append([round((lon - lon0) * kx, 2), round((lat - lat0) * ky, 2)])
        return wgs, loc

    all_loc: list[tuple[float, float]] = []
    if gtype == "Point":
        wgs_pts, loc_pts = conv_pts(geom)
        all_loc = [(p[0], p[1]) for p in loc_pts]
        geom_wgs: Any = wgs_pts
        geom_loc: Any = loc_pts
    elif gtype == "LineString":
        wgs_lines, loc_lines = [], []
        for line in geom:
            w, l = conv_pts(line)
            if len(l) >= 2:
                wgs_lines.append(w)
                loc_lines.append(l)
                all_loc.extend((p[0], p[1]) for p in l)
        if not loc_lines:
            return None
        geom_wgs = wgs_lines
        geom_loc = loc_lines
    elif gtype == "Polygon":
        wgs_polys, loc_polys = [], []
        for poly in geom:
            wo, lo = conv_pts(poly["outer"])
            if len(lo) < 3:
                continue
            wh, lh = [], []
            for h in poly["holes"]:
                w_hole, l_hole = conv_pts(h)
                if len(l_hole) >= 3:
                    wh.append(w_hole)
                    lh.append(l_hole)
            wgs_polys.append({"outer": wo, "holes": wh})
            loc_polys.append({"outer": lo, "holes": lh})
            all_loc.extend((p[0], p[1]) for p in lo)
        if not loc_polys:
            return None
        geom_wgs = wgs_polys
        geom_loc = loc_polys
    else:
        return None

    if radius_m is not None and not _point_in_radius(all_loc, radius_m):
        return None

    props = feat["properties"]
    return {
        "id": feat["id"],
        "tile": [z, tx, ty],
        "type": gtype,
        "properties": props,
        "semantic": classify_feature(layer_name, props),
        "wgs84": geom_wgs,
        "local_m": geom_loc,
    }


def _summarize_layers(layers_out: dict[str, list[dict[str, Any]]]) -> dict[str, Any]:
    summary: dict[str, Any] = {}
    for lname, feats in layers_out.items():
        info: dict[str, Any] = {"count": len(feats)}
        if lname == "BldA":
            by_code: dict[str, int] = {}
            canopies = 0
            for f in feats:
                c = str(f["semantic"].get("vt_code", "unknown"))
                by_code[c] = by_code.get(c, 0) + 1
                if f["semantic"].get("is_canopy"):
                    canopies += 1
            info["by_vt_code"] = by_code
            info["canopy_count"] = canopies
        elif lname == "RailCL":
            by_state: dict[str, int] = {}
            by_sngldbl: dict[str, int] = {}
            by_rtcode: dict[str, int] = {}
            for f in feats:
                s = f["semantic"].get("railstate") or "unknown"
                by_state[s] = by_state.get(s, 0) + 1
                sd = f["semantic"].get("sngldbl") or "unknown"
                by_sngldbl[sd] = by_sngldbl.get(sd, 0) + 1
                rt = f["semantic"].get("rtcode") or "unknown"
                by_rtcode[rt] = by_rtcode.get(rt, 0) + 1
            info["by_railstate"] = by_state
            info["by_sngldbl"] = by_sngldbl
            info["by_rtcode"] = by_rtcode
        elif lname == "RailTrCL":
            by_class: dict[str, int] = {}
            by_struct: dict[str, int] = {}
            for f in feats:
                rc = f["semantic"].get("rail_class", "other")
                st = f["semantic"].get("structure_kind", "unknown")
                by_class[rc] = by_class.get(rc, 0) + 1
                by_struct[st] = by_struct.get(st, 0) + 1
            info["by_rail_class"] = by_class
            info["by_structure_kind"] = by_struct
        elif lname == "RdCL":
            widths = [f["semantic"]["width_m"] for f in feats if "width_m" in f["semantic"]]
            by_struct: dict[str, int] = {}
            by_rdctg: dict[str, int] = {}
            for f in feats:
                st = f["semantic"].get("structure_kind", "surface")
                by_struct[st] = by_struct.get(st, 0) + 1
                ctg = f["semantic"].get("rdctg") or "unknown"
                by_rdctg[ctg] = by_rdctg.get(ctg, 0) + 1
            info["with_width_cm"] = len(widths)
            if widths:
                info["width_m_min"] = min(widths)
                info["width_m_median"] = round(statistics.median(widths), 2)
                info["width_m_max"] = max(widths)
            info["by_structure_kind"] = by_struct
            info["by_rdctg"] = by_rdctg
        elif lname == "RdCompt":
            by_cat: dict[str, int] = {}
            for f in feats:
                cat = f["semantic"].get("category", "other")
                by_cat[cat] = by_cat.get(cat, 0) + 1
            info["by_category"] = by_cat
        summary[lname] = info
    return summary


def query_area(
    lat: float,
    lon: float,
    radius_m: float,
    layers: tuple[str, ...] | list[str] = DEFAULT_LAYERS,
    *,
    z: int = 16,
    source: str | Path = GSI_OPTBV_URL,
    cache_dir: str | Path | None = None,
    reader: PMTilesReader | None = None,
) -> dict[str, Any]:
    """Query GSI optimal_bvmap tiles around (lat, lon) within radius_m."""
    t0 = time.perf_counter()
    wanted = list(dict.fromkeys(layers))
    wanted_set = set(wanted)
    tiles = tiles_for_bbox(lat, lon, radius_m, z=z)

    own_reader = reader is None
    rdr = reader if reader is not None else PMTilesReader(source=source, cache_dir=cache_dir)
    layers_out: dict[str, list[dict[str, Any]]] = {name: [] for name in wanted}
    tiles_present: list[list[int]] = []
    try:
        for tz, tx, ty in tiles:
            mvt = rdr.get_tile(tz, tx, ty)
            if mvt is None:
                continue
            tiles_present.append([tz, tx, ty])
            decoded = decode_mvt(mvt, layers=wanted_set)
            for lname, ldata in decoded.items():
                extent = ldata["extent"]
                px_box = _tile_pixel_bounds(tz, tx, ty, extent, lat, lon, radius_m + 5.0)
                for feat in ldata["features"]:
                    proj = _project_feature(
                        feat, tz, tx, ty, extent, lat, lon, lname, radius_m=radius_m, px_box=px_box
                    )
                    if proj is not None:
                        layers_out[lname].append(proj)
    finally:
        if own_reader:
            rdr.close()

    elapsed_ms = round((time.perf_counter() - t0) * 1000.0, 2)
    return {
        "credit": GSI_CREDIT,
        "source": str(source),
        "center": {"lat": round(lat, 7), "lon": round(lon, 7)},
        "radius_m": radius_m,
        "zoom": z,
        "tiles_queried": [list(t) for t in tiles],
        "tiles_present": tiles_present,
        "elapsed_ms": elapsed_ms,
        "io_stats": dict(rdr.stats),
        "summary": _summarize_layers(layers_out),
        "layers": layers_out,
    }


def extract_building_outlines(
    lat: float,
    lon: float,
    radius_m: float,
    *,
    source: str | Path = GSI_OPTBV_URL,
    cache_dir: str | Path | None = None,
    reader: PMTilesReader | None = None,
    include_canopies: bool = True,
) -> list[dict[str, Any]]:
    """Return GSI BldA polygons formatted for landmark-align / landmark-survey integration.

    Each outline has: id, name, building, man_made, notable, vt_code, is_canopy,
    source ("gsi_optbv"), rings: [{"outer": [(lat, lon), ...], "holes": [[(lat, lon), ...]]}].
    """
    res = query_area(lat, lon, radius_m, layers=("BldA",), source=source, cache_dir=cache_dir, reader=reader)
    outlines: list[dict[str, Any]] = []
    for idx, feat in enumerate(res["layers"].get("BldA", [])):
        is_canopy = bool(feat["semantic"].get("is_canopy"))
        if is_canopy and not include_canopies:
            continue
        code = feat["semantic"].get("vt_code")
        rings = []
        for poly in feat["wgs84"]:
            outer = [(p[0], p[1]) for p in poly["outer"]]
            if len(outer) >= 3:
                if outer[0] != outer[-1]:
                    outer.append(outer[0])
                holes = []
                for h in poly["holes"]:
                    hr = [(p[0], p[1]) for p in h]
                    if len(hr) >= 3:
                        if hr[0] != hr[-1]:
                            hr.append(hr[0])
                        holes.append(hr)
                rings.append({"outer": outer, "holes": holes})
        if not rings:
            continue
        tz, tx, ty = feat["tile"]
        fid = feat["id"] if feat["id"] is not None else idx
        outlines.append({
            "id": f"gsi:{tz}/{tx}/{ty}/{fid}",
            "name": "",
            "building": "roof" if is_canopy else "yes",
            "man_made": "",
            "notable": False,
            "vt_code": code,
            "is_canopy": is_canopy,
            "lvorder": feat["semantic"].get("lvorder", 0),
            "source": "gsi_optbv",
            "rings": rings,
        })
    return outlines


# --- Top-down Calibration SVG --------------------------------------------------

def _xml_escape(text: str) -> str:
    return (
        text.replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace('"', "&quot;")
    )


def render_svg(result: dict[str, Any], out_path: str | Path | None = None, title: str | None = None) -> str:
    """Render a top-down calibration SVG distinguishing BldA, 3111/3112 canopy,
    RailTrCL tracks, RailCL states, and RdEdg road edges, with 10 m bar & N↑."""
    size = 960
    header_h = 44
    footer_h = 68
    pad_top = 14
    plot_size = size - header_h - footer_h - pad_top * 2
    pad_x = (size - plot_size) // 2
    plot_y = header_h + pad_top
    view = max(20.0, float(result["radius_m"]))
    scale = plot_size / (2.0 * view)

    def pt(x: float, y: float) -> tuple[float, float]:
        sx = pad_x + (x + view) * scale
        sy = plot_y + (view - y) * scale
        return sx, sy

    def pts_str(seq: list[list[float]]) -> str:
        return " ".join(f"{pt(p[0], p[1])[0]:.1f},{pt(p[0], p[1])[1]:.1f}" for p in seq)

    def poly_path(poly: dict[str, Any]) -> str:
        parts = []
        outer = poly["outer"]
        if len(outer) >= 3:
            sx, sy = pt(outer[0][0], outer[0][1])
            segs = [f"M{sx:.1f},{sy:.1f}"] + [f"L{pt(q[0], q[1])[0]:.1f},{pt(q[0], q[1])[1]:.1f}" for q in outer[1:]] + ["Z"]
            parts.append("".join(segs))
        for hole in poly.get("holes", []):
            if len(hole) >= 3:
                sx, sy = pt(hole[0][0], hole[0][1])
                segs = [f"M{sx:.1f},{sy:.1f}"] + [f"L{pt(q[0], q[1])[0]:.1f},{pt(q[0], q[1])[1]:.1f}" for q in hole[1:]] + ["Z"]
                parts.append("".join(segs))
        return " ".join(parts)

    layers = result.get("layers", {})
    c = result["center"]
    heading = title or f"GSI optimal_bvmap  ({c['lat']:.5f}, {c['lon']:.5f})  R={view:.0f} m"

    out: list[str] = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" '
        f'viewBox="0 0 {size} {size}" font-family="sans-serif" font-size="12">',
        f'<rect width="{size}" height="{size}" fill="#f7f5ef"/>',
        f'<rect x="0" y="0" width="{size}" height="{header_h}" fill="#ffffff"/>',
        f'<text x="{pad_x}" y="28" font-size="15" font-weight="bold" fill="#1e293b">{_xml_escape(heading)}</text>',
        f'<defs><clipPath id="plotClip"><rect x="{pad_x}" y="{plot_y}" width="{plot_size}" height="{plot_size}"/></clipPath></defs>',
        f'<rect x="{pad_x}" y="{plot_y}" width="{plot_size}" height="{plot_size}" fill="#f3f0e8" stroke="#cbd5e1" stroke-width="1"/>',
        '<g clip-path="url(#plotClip)">',
    ]

    # Water (WA / WL)
    for feat in layers.get("WA", []):
        for poly in feat["local_m"]:
            d = poly_path(poly)
            if d:
                out.append(f'<path d="{d}" fill="#cde3ef" stroke="#7fb3d5" stroke-width="0.6" fill-rule="evenodd"/>')
    for feat in layers.get("WL", []):
        for line in feat["local_m"]:
            out.append(f'<polyline points="{pts_str(line)}" fill="none" stroke="#6aa6c8" stroke-width="0.9"/>')

    # Contours (Cntr)
    for feat in layers.get("Cntr", []):
        for line in feat["local_m"]:
            out.append(f'<polyline points="{pts_str(line)}" fill="none" stroke="#c8b89a" stroke-width="0.7"/>')

    # Road centerlines (RdCL)
    for feat in layers.get("RdCL", []):
        st = feat["semantic"].get("structure_kind", "surface")
        stroke = "#94a3b8" if st == "surface" else ("#d97706" if st == "bridge" else "#6366f1")
        dash = ' stroke-dasharray="4 3"' if st == "tunnel" else ""
        for line in feat["local_m"]:
            out.append(f'<polyline points="{pts_str(line)}" fill="none" stroke="{stroke}" stroke-width="0.9" opacity="0.65"{dash}/>')

    # Road edges (RdEdg)
    for feat in layers.get("RdEdg", []):
        for line in feat["local_m"]:
            out.append(f'<polyline points="{pts_str(line)}" fill="none" stroke="#475569" stroke-width="1.0"/>')

    # Road components (RdCompt: medians & tunnel roads)
    for feat in layers.get("RdCompt", []):
        for line in feat["local_m"]:
            out.append(f'<polyline points="{pts_str(line)}" fill="none" stroke="#b45309" stroke-width="0.9" stroke-dasharray="2 2"/>')

    # Buildings (BldA): ordinary/solid first, then canopies (3111/3112) on top
    blda_regular = [f for f in layers.get("BldA", []) if not f["semantic"].get("is_canopy")]
    blda_canopy = [f for f in layers.get("BldA", []) if f["semantic"].get("is_canopy")]
    for feat in blda_regular:
        solid = feat["semantic"].get("vt_code") == 3102
        fill = "#cfc7b8" if solid else "#dfd9cc"
        stroke = "#78716c" if solid else "#9c9488"
        for poly in feat["local_m"]:
            d = poly_path(poly)
            if d:
                out.append(f'<path d="{d}" fill="{fill}" stroke="{stroke}" stroke-width="0.7" fill-rule="evenodd"/>')
    for feat in blda_canopy:
        for poly in feat["local_m"]:
            d = poly_path(poly)
            if d:
                out.append(
                    f'<path d="{d}" fill="#93d5dc" fill-opacity="0.7" stroke="#0f766e" '
                    f'stroke-width="1.1" stroke-dasharray="3 2" fill-rule="evenodd"/>'
                )

    # Structures (StrctArea / StrctLine)
    for feat in layers.get("StrctArea", []):
        for poly in feat["local_m"]:
            d = poly_path(poly)
            if d:
                out.append(f'<path d="{d}" fill="#ddd6fe" fill-opacity="0.45" stroke="#7c3aed" stroke-width="0.8" fill-rule="evenodd"/>')
    for feat in layers.get("StrctLine", []):
        for line in feat["local_m"]:
            out.append(f'<polyline points="{pts_str(line)}" fill="none" stroke="#7c3aed" stroke-width="1.0"/>')

    # Rail centerlines (RailCL)
    for feat in layers.get("RailCL", []):
        st = feat["semantic"].get("structure_kind", "surface")
        if st == "bridge":
            stroke, dash = "#ea580c", ""
        elif st in ("tunnel", "underground"):
            stroke, dash = "#6d28d9", ' stroke-dasharray="5 3"'
        else:
            stroke, dash = "#334155", ""
        for line in feat["local_m"]:
            out.append(f'<polyline points="{pts_str(line)}" fill="none" stroke="{stroke}" stroke-width="2.0" opacity="0.75"{dash}/>')

    # Individual tracks (RailTrCL)
    for feat in layers.get("RailTrCL", []):
        is_shinkansen = feat["semantic"].get("rail_class") == "shinkansen"
        stroke = "#0284c7" if is_shinkansen else "#b91c1c"
        for line in feat["local_m"]:
            out.append(f'<polyline points="{pts_str(line)}" fill="none" stroke="{stroke}" stroke-width="1.2"/>')

    # Centre crosshair
    cx, cy = pt(0.0, 0.0)
    out.append(f'<line x1="{cx - 8:.1f}" y1="{cy:.1f}" x2="{cx + 8:.1f}" y2="{cy:.1f}" stroke="#0f172a" stroke-width="1.6"/>')
    out.append(f'<line x1="{cx:.1f}" y1="{cy - 8:.1f}" x2="{cx:.1f}" y2="{cy + 8:.1f}" stroke="#0f172a" stroke-width="1.6"/>')
    out.append("</g>")

    # North arrow
    nx, ny = pad_x + plot_size - 32, plot_y + 24
    out.append(f'<rect x="{nx - 6}" y="{ny - 18}" width="32" height="24" rx="4" fill="#ffffff" fill-opacity="0.85"/>')
    out.append(f'<text x="{nx}" y="{ny}" font-size="16" font-weight="bold" fill="#0f172a">N↑</text>')

    # 10 m scale bar
    bar_y = plot_y + plot_size + 16
    bar10 = 10.0 * scale
    out.append(f'<line x1="{pad_x}" y1="{bar_y}" x2="{pad_x + bar10:.1f}" y2="{bar_y}" stroke="#0f172a" stroke-width="2.5"/>')
    out.append(f'<line x1="{pad_x}" y1="{bar_y - 4}" x2="{pad_x}" y2="{bar_y + 4}" stroke="#0f172a" stroke-width="1.5"/>')
    out.append(f'<line x1="{pad_x + bar10:.1f}" y1="{bar_y - 4}" x2="{pad_x + bar10:.1f}" y2="{bar_y + 4}" stroke="#0f172a" stroke-width="1.5"/>')
    out.append(f'<text x="{pad_x + bar10 + 6:.1f}" y="{bar_y + 4}" fill="#0f172a" font-weight="bold">10 m</text>')

    # Legend + GSI attribution in footer
    ly = bar_y + 24
    legend_items = [
        ("#cfc7b8", "#78716c", "rect", "BldA 建物"),
        ("#93d5dc", "#0f766e", "rect", "BldA 3111/3112 雨棚"),
        ("#b91c1c", "#b91c1c", "line", "RailTrCL 股道"),
        ("#0284c7", "#0284c7", "line", "RailTrCL 新幹線"),
        ("#ea580c", "#ea580c", "line", "RailCL 高架/橋"),
        ("#475569", "#475569", "line", "RdEdg 路緣"),
    ]
    lx = pad_x
    for fill, stroke, shape, lbl in legend_items:
        if shape == "rect":
            out.append(f'<rect x="{lx}" y="{ly - 9}" width="12" height="10" fill="{fill}" stroke="{stroke}" stroke-width="1"/>')
        else:
            out.append(f'<line x1="{lx}" y1="{ly - 4}" x2="{lx + 14}" y2="{ly - 4}" stroke="{stroke}" stroke-width="2.2"/>')
        out.append(f'<text x="{lx + 18}" y="{ly}" fill="#1e293b" font-size="11">{_xml_escape(lbl)}</text>')
        lx += 136

    out.append(f'<text x="{pad_x}" y="{ly + 20}" fill="#64748b" font-size="10">{_xml_escape(GSI_CREDIT)}</text>')
    out.append("</svg>\n")
    svg_text = "\n".join(out)
    if out_path is not None:
        Path(out_path).parent.mkdir(parents=True, exist_ok=True)
        Path(out_path).write_text(svg_text, encoding="utf-8")
    return svg_text


# --- Geometric Distance Utilities (for audit-rail & audit-roads) ---------------

def _point_to_segment_dist_m(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    dx, dy = bx - ax, by - ay
    l2 = dx * dx + dy * dy
    if l2 <= 1e-12:
        return math.hypot(px - ax, py - ay)
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / l2))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def _point_to_polyline_dist_m(lat: float, lon: float, pts_latlon: list[tuple[float, float]]) -> float:
    best = float("inf")
    if not pts_latlon:
        return best
    cos_lat = math.cos(math.radians(lat))
    kx = 111320.0 * cos_lat
    ky = 110574.0
    prev_x = (pts_latlon[0][1] - lon) * kx
    prev_y = (pts_latlon[0][0] - lat) * ky
    if len(pts_latlon) == 1:
        return math.hypot(prev_x, prev_y)
    for i in range(1, len(pts_latlon)):
        cur_x = (pts_latlon[i][1] - lon) * kx
        cur_y = (pts_latlon[i][0] - lat) * ky
        d = _point_to_segment_dist_m(0.0, 0.0, prev_x, prev_y, cur_x, cur_y)
        if d < best:
            best = d
        prev_x, prev_y = cur_x, cur_y
    return best


def _sample_polyline_latlon(coords_lonlat: list[list[float]], step_m: float) -> list[tuple[float, float]]:
    """Sample a GeoJSON LineString [[lon, lat], ...] every ~step_m metres -> [(lat, lon), ...]."""
    if not coords_lonlat:
        return []
    out: list[tuple[float, float]] = [(coords_lonlat[0][1], coords_lonlat[0][0])]
    accum = 0.0
    for i in range(1, len(coords_lonlat)):
        lon0, lat0 = coords_lonlat[i - 1][0], coords_lonlat[i - 1][1]
        lon1, lat1 = coords_lonlat[i][0], coords_lonlat[i][1]
        dx = (lon1 - lon0) * 111320.0 * math.cos(math.radians(0.5 * (lat0 + lat1)))
        dy = (lat1 - lat0) * 110574.0
        seg_len = math.hypot(dx, dy)
        if seg_len < 1e-6:
            continue
        rem = step_m - accum
        dist = rem
        while dist <= seg_len:
            frac = dist / seg_len
            out.append((lat0 + frac * (lat1 - lat0), lon0 + frac * (lon1 - lon0)))
            dist += step_m
        accum = seg_len - (dist - step_m)
    last = (coords_lonlat[-1][1], coords_lonlat[-1][0])
    if out[-1] != last:
        out.append(last)
    return out


# --- audit-rail ----------------------------------------------------------------

def _preferred_rtcodes(sys_id: str) -> set[str]:
    s = sys_id.lower()
    if "subway" in s:
        return {"地下鉄"}
    if "tram" in s or "kumamotocity" in s:
        return {"路面"}
    if "shinkansen" in s:
        return {"新幹線", "JR"}
    if "jr" in s:
        return {"JR"}
    return set()


def _normalize_gsi_rail_state(gsi_state: str) -> str:
    """Map GSI vt_railstate into game-comparable structure class: surface / bridge / tunnel / other."""
    if gsi_state in ("通常部", "路面"):
        return "surface"
    if gsi_state == "橋・高架":
        return "bridge"
    if gsi_state in ("トンネル", "地下"):
        return "tunnel"
    if gsi_state == "雪覆い":
        return "snow_shed"
    return "unknown"


def _index_rail_structures(structures: list[dict[str, Any]]) -> dict[tuple[str, int, int], list[dict[str, Any]]]:
    """Spatial grid index (0.01 deg cells) of rail_structures.json entries."""
    grid: dict[tuple[str, int, int], list[dict[str, Any]]] = {}
    for st in structures:
        pts = [(p[1], p[0]) for p in st.get("points", [])]
        if len(pts) < 2:
            continue
        rec = {"way": st.get("way"), "system": st.get("system", ""), "kind": st.get("kind", ""), "pts": pts}
        lats = [p[0] for p in pts]
        lons = [p[1] for p in pts]
        r0, r1 = int(math.floor(min(lats) * 100)), int(math.floor(max(lats) * 100))
        c0, c1 = int(math.floor(min(lons) * 100)), int(math.floor(max(lons) * 100))
        for r in range(r0, r1 + 1):
            for c in range(c0, c1 + 1):
                grid.setdefault((rec["system"], r, c), []).append(rec)
                grid.setdefault(("*", r, c), []).append(rec)
    return grid


def _game_structure_at(
    lat: float,
    lon: float,
    system: str,
    grid: dict[tuple[str, int, int], list[dict[str, Any]]],
    tol_m: float = 22.0,
) -> tuple[str, int | None]:
    r, c = int(math.floor(lat * 100)), int(math.floor(lon * 100))
    best_d = tol_m
    best_kind = "surface"
    best_way: int | None = None
    seen: set[int] = set()
    for sys_key in (system, "*"):
        for dr in (-1, 0, 1):
            for dc in (-1, 0, 1):
                for rec in grid.get((sys_key, r + dr, c + dc), ()):
                    rid = id(rec)
                    if rid in seen:
                        continue
                    seen.add(rid)
                    d = _point_to_polyline_dist_m(lat, lon, rec["pts"])
                    if d < best_d:
                        best_d = d
                        best_kind = rec["kind"]
                        best_way = rec["way"]
        if best_kind != "surface":
            break
    return best_kind, best_way


def audit_rail(
    mappack_dir: str | Path,
    *,
    source: str | Path = GSI_OPTBV_URL,
    cache_dir: str | Path | None = None,
    sample_step_m: float = 80.0,
    offset_threshold_m: float = 15.0,
    search_radius_m: float = 120.0,
    lines_filter: list[str] | None = None,
    limit_tiles: int | None = None,
    reader: PMTilesReader | None = None,
) -> dict[str, Any]:
    """Audit MapPack track_lines.geojson + rail_structures.json against GSI RailCL."""
    mp = Path(mappack_dir)
    tl_path = mp / "track_lines.geojson"
    rs_path = mp / "rail_structures.json"
    with tl_path.open(encoding="utf-8") as f:
        track_lines = json.load(f)
    structures_list: list[dict[str, Any]] = []
    if rs_path.is_file():
        with rs_path.open(encoding="utf-8") as f:
            rs_doc = json.load(f)
        structures_list = rs_doc.get("structures", []) if isinstance(rs_doc, dict) else rs_doc
    struct_grid = _index_rail_structures(structures_list)

    # Filter lines
    selected_features = []
    filters = [s.strip().lower() for s in (lines_filter or []) if s.strip()]
    for feat in track_lines.get("features", []):
        props = feat.get("properties", {})
        if filters:
            hay = " ".join(str(props.get(k, "")) for k in ("lineKey", "sys", "id", "name")).lower()
            if not any(flt in hay for flt in filters):
                continue
        selected_features.append(feat)

    # Sample points along each selected line and determine z=16 tiles needed
    line_samples: list[tuple[dict[str, Any], list[tuple[float, float]]]] = []
    tile_order: list[tuple[int, int]] = []
    tile_seen: set[tuple[int, int]] = set()
    for feat in selected_features:
        geom = feat.get("geometry", {})
        gtype = geom.get("type")
        coords_list = [geom["coordinates"]] if gtype == "LineString" else (geom.get("coordinates", []) if gtype == "MultiLineString" else [])
        pts: list[tuple[float, float]] = []
        for coords in coords_list:
            pts.extend(_sample_polyline_latlon(coords, sample_step_m))
        line_samples.append((feat.get("properties", {}), pts))
        for lat, lon in pts:
            tx, ty = latlon_to_tile(lat, lon, 16)
            if (tx, ty) not in tile_seen:
                tile_seen.add((tx, ty))
                tile_order.append((tx, ty))

    allowed_tiles = set(tile_order[:limit_tiles] if limit_tiles is not None else tile_order)

    # Fetch and decode RailCL for allowed z=16 tiles
    own_reader = reader is None
    rdr = reader if reader is not None else PMTilesReader(source=source, cache_dir=cache_dir)
    tile_rail_features: dict[tuple[int, int], list[dict[str, Any]]] = {}
    try:
        for tx, ty in sorted(allowed_tiles):
            mvt = rdr.get_tile(16, tx, ty)
            if not mvt:
                tile_rail_features[(tx, ty)] = []
                continue
            decoded = decode_mvt(mvt, layers={"RailCL"})
            ldata = decoded.get("RailCL")
            if not ldata:
                tile_rail_features[(tx, ty)] = []
                continue
            extent = ldata["extent"]
            feats_parsed: list[dict[str, Any]] = []
            for f in ldata["features"]:
                if f["type"] != "LineString":
                    continue
                sem = classify_feature("RailCL", f["properties"])
                for line in f["geometry"]:
                    pts_ll = [tile_pixel_to_latlon(16, tx, ty, px, py, extent) for px, py in line]
                    if len(pts_ll) >= 2:
                        feats_parsed.append({"pts": pts_ll, "semantic": sem, "properties": f["properties"]})
            tile_rail_features[(tx, ty)] = feats_parsed
    finally:
        if own_reader:
            rdr.close()

    # Evaluate every sample
    line_reports: list[dict[str, Any]] = []
    state_mismatches: list[dict[str, Any]] = []
    offset_outliers: list[dict[str, Any]] = []

    for props, pts in line_samples:
        lkey = props.get("lineKey", "")
        lname = props.get("name", lkey)
        sys_id = props.get("sys", "")
        evaluated = 0
        matched = 0
        no_gsi = 0
        offsets: list[float] = []
        state_bad = 0
        offset_bad = 0

        # Group contiguous anomalies per line
        cur_state_seg: dict[str, Any] | None = None
        cur_offset_seg: dict[str, Any] | None = None

        def flush_state() -> None:
            nonlocal cur_state_seg
            if cur_state_seg is not None:
                state_mismatches.append(cur_state_seg)
                cur_state_seg = None

        def flush_offset() -> None:
            nonlocal cur_offset_seg
            if cur_offset_seg is not None:
                offset_outliers.append(cur_offset_seg)
                cur_offset_seg = None

        for idx, (lat, lon) in enumerate(pts):
            tx, ty = latlon_to_tile(lat, lon, 16)
            if (tx, ty) not in allowed_tiles:
                flush_state()
                flush_offset()
                continue
            evaluated += 1
            game_kind, game_way = _game_structure_at(lat, lon, sys_id, struct_grid)

            # Search RailCL in current tile and any already-fetched 8-neighbours.
            # Prefer matching operator family (rtcode) and structure kind when multiple
            # rail layers cross or run in parallel (e.g. subway beneath JR at Hakata).
            pref_rt = _preferred_rtcodes(sys_id)
            best_score = float("inf")
            best_d = search_radius_m
            best_gsi: dict[str, Any] | None = None
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    for gf in tile_rail_features.get((tx + dx, ty + dy), ()):
                        d = _point_to_polyline_dist_m(lat, lon, gf["pts"])
                        if d >= search_radius_m:
                            continue
                        rt = gf["semantic"].get("rtcode", "")
                        g_norm = _normalize_gsi_rail_state(gf["semantic"].get("railstate", ""))
                        score = d
                        if pref_rt and rt not in pref_rt:
                            score += 18.0
                        if g_norm != game_kind:
                            score += 6.0
                        if score < best_score:
                            best_score = score
                            best_d = d
                            best_gsi = gf

            if best_gsi is None:
                no_gsi += 1
                flush_state()
                flush_offset()
                continue

            matched += 1
            offsets.append(best_d)
            gsi_raw_state = best_gsi["semantic"].get("railstate", "")
            gsi_norm = _normalize_gsi_rail_state(gsi_raw_state)
            gsi_rtcode = best_gsi["semantic"].get("rtcode", "")
            gsi_sngldbl = best_gsi["semantic"].get("sngldbl", "")

            # Structure state comparison (only when track is reasonably close <= 35 m to avoid matching a parallel line)
            is_state_mismatch = best_d <= 35.0 and gsi_norm in ("surface", "bridge", "tunnel") and gsi_norm != game_kind
            if is_state_mismatch:
                state_bad += 1
                if (
                    cur_state_seg is not None
                    and cur_state_seg["game_state"] == game_kind
                    and cur_state_seg["gsi_railstate"] == gsi_raw_state
                    and idx == cur_state_seg["_last_idx"] + 1
                ):
                    cur_state_seg["samples"] += 1
                    cur_state_seg["end"] = [round(lat, 6), round(lon, 6)]
                    cur_state_seg["max_offset_m"] = round(max(cur_state_seg["max_offset_m"], best_d), 1)
                    cur_state_seg["_last_idx"] = idx
                else:
                    flush_state()
                    cur_state_seg = {
                        "lineKey": lkey,
                        "name": lname,
                        "game_state": game_kind,
                        "game_way": game_way,
                        "gsi_railstate": gsi_raw_state,
                        "gsi_norm": gsi_norm,
                        "gsi_rtcode": gsi_rtcode,
                        "gsi_sngldbl": gsi_sngldbl,
                        "samples": 1,
                        "start": [round(lat, 6), round(lon, 6)],
                        "end": [round(lat, 6), round(lon, 6)],
                        "max_offset_m": round(best_d, 1),
                        "_last_idx": idx,
                    }
            else:
                flush_state()

            # Lateral offset > threshold
            if best_d > offset_threshold_m:
                offset_bad += 1
                if cur_offset_seg is not None and idx == cur_offset_seg["_last_idx"] + 1:
                    cur_offset_seg["samples"] += 1
                    cur_offset_seg["end"] = [round(lat, 6), round(lon, 6)]
                    cur_offset_seg["max_offset_m"] = round(max(cur_offset_seg["max_offset_m"], best_d), 1)
                    cur_offset_seg["_last_idx"] = idx
                else:
                    flush_offset()
                    cur_offset_seg = {
                        "lineKey": lkey,
                        "name": lname,
                        "samples": 1,
                        "start": [round(lat, 6), round(lon, 6)],
                        "end": [round(lat, 6), round(lon, 6)],
                        "max_offset_m": round(best_d, 1),
                        "gsi_rtcode": gsi_rtcode,
                        "gsi_railstate": gsi_raw_state,
                        "_last_idx": idx,
                    }
            else:
                flush_offset()

        flush_state()
        flush_offset()

        line_reports.append({
            "lineKey": lkey,
            "name": lname,
            "total_samples": len(pts),
            "evaluated_samples": evaluated,
            "matched_samples": matched,
            "no_gsi_rail_samples": no_gsi,
            "median_offset_m": round(statistics.median(offsets), 2) if offsets else None,
            "p95_offset_m": round(sorted(offsets)[int(0.95 * (len(offsets) - 1))], 2) if offsets else None,
            "max_offset_m": round(max(offsets), 2) if offsets else None,
            "state_mismatch_samples": state_bad,
            "offset_outlier_samples": offset_bad,
        })

    for seg in state_mismatches:
        seg.pop("_last_idx", None)
    for seg in offset_outliers:
        seg.pop("_last_idx", None)

    state_mismatches.sort(key=lambda s: (-s["samples"], s["lineKey"]))
    offset_outliers.sort(key=lambda s: (-s["max_offset_m"], -s["samples"], s["lineKey"]))

    return {
        "credit": GSI_CREDIT,
        "mappack": str(mp),
        "sample_step_m": sample_step_m,
        "offset_threshold_m": offset_threshold_m,
        "tiles_needed_total": len(tile_order),
        "tiles_evaluated": len(allowed_tiles),
        "io_stats": dict(rdr.stats),
        "lines": line_reports,
        "state_mismatch_candidates": state_mismatches,
        "offset_outlier_candidates": offset_outliers,
    }


def format_audit_rail_markdown(rep: dict[str, Any]) -> str:
    lines = [
        "# 鐵道結構與軌跡校正報告（MapPack vs 国土地理院最適化ベクトルタイル）",
        "",
        f"- 地圖包：`{rep['mappack']}`",
        f"- 取樣步距：`{rep['sample_step_m']} m`，偏移警戒閾值：`>{rep['offset_threshold_m']} m`",
        f"- 評估圖磚（z=16）：`{rep['tiles_evaluated']}` / `{rep['tiles_needed_total']}`（HTTP 請求 {rep['io_stats'].get('http_requests', 0)} 次，快取命中 {rep['io_stats'].get('cache_hits', 0)} 次）",
        f"- {rep['credit']}",
        "",
        "## 各路線彙總",
        "",
        "| 路線 | 名稱 | 評估點 | 配對 | 中位偏移 m | P95 偏移 m | 最大偏移 m | 結構不一致點 | 偏移超標點 |",
        "| --- | --- | --: | --: | --: | --: | --: | --: | --: |",
    ]
    for lr in rep["lines"]:
        med = f"{lr['median_offset_m']:.1f}" if lr["median_offset_m"] is not None else "—"
        p95 = f"{lr['p95_offset_m']:.1f}" if lr["p95_offset_m"] is not None else "—"
        mx = f"{lr['max_offset_m']:.1f}" if lr["max_offset_m"] is not None else "—"
        lines.append(
            f"| `{lr['lineKey']}` | {lr['name']} | {lr['evaluated_samples']} | {lr['matched_samples']} | "
            f"{med} | {p95} | {mx} | {lr['state_mismatch_samples']} | {lr['offset_outlier_samples']} |"
        )

    lines += [
        "",
        f"## 高架／橋梁／隧道不一致候選（共 {len(rep['state_mismatch_candidates'])} 段，前 30 段）",
        "",
        "| 路線 | 名稱 | 遊戲判定 | GSI `vt_railstate` | 樣本數 | 起點 (lat, lon) | 終點 (lat, lon) | 最大距離 m |",
        "| --- | --- | --- | --- | --: | --- | --- | --: |",
    ]
    for seg in rep["state_mismatch_candidates"][:30]:
        lines.append(
            f"| `{seg['lineKey']}` | {seg['name']} | `{seg['game_state']}` | `{seg['gsi_railstate']}` ({seg['gsi_rtcode']}) | "
            f"{seg['samples']} | {seg['start'][0]}, {seg['start'][1]} | {seg['end'][0]}, {seg['end'][1]} | {seg['max_offset_m']} |"
        )

    lines += [
        "",
        f"## 軌道偏移 > {rep['offset_threshold_m']} m 候選（共 {len(rep['offset_outlier_candidates'])} 段，前 30 段）",
        "",
        "| 路線 | 名稱 | 樣本數 | 最大偏移 m | GSI 狀態 | 起點 (lat, lon) | 終點 (lat, lon) |",
        "| --- | --- | --: | --: | --- | --- | --- |",
    ]
    for seg in rep["offset_outlier_candidates"][:30]:
        lines.append(
            f"| `{seg['lineKey']}` | {seg['name']} | {seg['samples']} | {seg['max_offset_m']} | "
            f"`{seg['gsi_railstate']}` ({seg['gsi_rtcode']}) | {seg['start'][0]}, {seg['start'][1]} | {seg['end'][0]}, {seg['end'][1]} |"
        )
    lines.append("")
    return "\n".join(lines)


# --- audit-roads ---------------------------------------------------------------

def _parse_hub_spec(spec: str) -> tuple[str, float, float]:
    s = spec.strip()
    if ":" in s:
        name, coords = s.split(":", 1)
        lat_s, lon_s = coords.split(",", 1)
        return name.strip(), float(lat_s), float(lon_s)
    key = s.lower()
    if key in KYUSHU_HUBS:
        lat, lon = KYUSHU_HUBS[key]
        return key, lat, lon
    raise ValueError(f"unknown hub {spec!r}; known: {', '.join(sorted(KYUSHU_HUBS))} or name:lat,lon")


def _line_midpoint_and_heading(pts_ll: list[tuple[float, float]]) -> tuple[tuple[float, float], float]:
    mid_i = len(pts_ll) // 2
    mid = pts_ll[mid_i]
    a = pts_ll[max(0, mid_i - 1)]
    b = pts_ll[min(len(pts_ll) - 1, mid_i + 1)]
    dx = (b[1] - a[1]) * math.cos(math.radians(mid[0]))
    dy = b[0] - a[0]
    if abs(dx) < 1e-12 and abs(dy) < 1e-12:
        a, b = pts_ll[0], pts_ll[-1]
        dx = (b[1] - a[1]) * math.cos(math.radians(mid[0]))
        dy = b[0] - a[0]
    ang = math.degrees(math.atan2(dy, dx)) % 180.0
    return mid, ang


def _point_to_polyline_dist_and_heading(
    lat: float, lon: float, pts_latlon: list[tuple[float, float]]
) -> tuple[float, float]:
    """Return (distance_m, local_segment_heading_deg_mod_180) from (lat, lon) to polyline."""
    best = float("inf")
    best_ang = 0.0
    if len(pts_latlon) < 2:
        return best, best_ang
    kx = 111320.0 * math.cos(math.radians(lat))
    ky = 110574.0
    prev_x = (pts_latlon[0][1] - lon) * kx
    prev_y = (pts_latlon[0][0] - lat) * ky
    for i in range(1, len(pts_latlon)):
        cur_x = (pts_latlon[i][1] - lon) * kx
        cur_y = (pts_latlon[i][0] - lat) * ky
        d = _point_to_segment_dist_m(0.0, 0.0, prev_x, prev_y, cur_x, cur_y)
        if d < best:
            best = d
            best_ang = math.degrees(math.atan2(cur_y - prev_y, cur_x - prev_x)) % 180.0
        prev_x, prev_y = cur_x, cur_y
    return best, best_ang


def _discover_basemap_archives(mp: Path) -> list[Path]:
    """Return [mp/basemap.pmtiles] plus any sibling prefecture part basemaps from pack.json."""
    archives: list[Path] = []
    main_bm = mp / "basemap.pmtiles"
    if main_bm.is_file():
        archives.append(main_bm)
    pack_json = mp / "pack.json"
    if pack_json.is_file():
        try:
            pk = json.loads(pack_json.read_text(encoding="utf-8"))
            for part_name in (pk.get("parts") or {}):
                cand = mp.parent / part_name / "basemap.pmtiles"
                if cand.is_file() and cand not in archives:
                    archives.append(cand)
        except (OSError, ValueError):
            pass
    return archives


def _angle_diff_180(a: float, b: float) -> float:
    d = abs(a - b) % 180.0
    return min(d, 180.0 - d)


def audit_roads(
    mappack_dir: str | Path,
    hubs: list[str],
    *,
    radius_m: float = 250.0,
    source: str | Path = GSI_OPTBV_URL,
    cache_dir: str | Path | None = None,
    reader: PMTilesReader | None = None,
) -> dict[str, Any]:
    """Compare MapPack basemap.pmtiles z=14 transportation roads against GSI RdCL widths & levels."""
    mp = Path(mappack_dir)
    basemap_paths = _discover_basemap_archives(mp)
    if not basemap_paths:
        raise FileNotFoundError(f"basemap.pmtiles not found in {mp}")

    parsed_hubs = [_parse_hub_spec(h) for h in hubs]
    own_reader = reader is None
    gsi_rdr = reader if reader is not None else PMTilesReader(source=source, cache_dir=cache_dir)

    hub_reports: list[dict[str, Any]] = []
    class_widths_global: dict[str, list[float]] = {}
    brunnel_mismatches_global: list[dict[str, Any]] = []
    width_anomalies_global: list[dict[str, Any]] = []

    base_readers = [PMTilesReader(source=p) for p in basemap_paths]
    try:
        for hub_name, lat0, lon0 in parsed_hubs:
            # 1) Read basemap.pmtiles z=14 transportation (across main pack + prefecture parts)
            base_tiles = tiles_for_bbox(lat0, lon0, radius_m, z=14)
            base_roads: list[dict[str, Any]] = []
            basemap_sources_used: set[str] = set()
            for tz, tx, ty in base_tiles:
                mvt = None
                for brdr in base_readers:
                    mvt = brdr.get_tile(tz, tx, ty)
                    if mvt:
                        basemap_sources_used.add(Path(brdr.source).parent.name)
                        break
                if not mvt:
                    continue
                dec = decode_mvt(mvt, layers={"transportation"})
                ldata = dec.get("transportation")
                if not ldata:
                    continue
                ext = ldata["extent"]
                for feat in ldata["features"]:
                    if feat["type"] != "LineString":
                        continue
                    props = feat["properties"]
                    cls = str(props.get("class") or "")
                    if cls in ("rail", "transit", "ferry", "path", ""):
                        continue
                    for line in feat["geometry"]:
                        pts_ll = [tile_pixel_to_latlon(tz, tx, ty, px, py, ext) for px, py in line]
                        if len(pts_ll) < 2:
                            continue
                        locs = [latlon_to_local(p[0], p[1], lat0, lon0) for p in pts_ll]
                        if not _point_in_radius(locs, radius_m):
                            continue
                        mid, ang = _line_midpoint_and_heading(pts_ll)
                        base_roads.append({
                            "class": cls,
                            "brunnel": str(props.get("brunnel") or ""),
                            "layer": _int_or_none(props.get("layer")) or 0,
                            "pts": pts_ll,
                            "mid": mid,
                            "angle": ang,
                        })

            # 2) Read GSI z=16 RdCL
            gsi_res = query_area(lat0, lon0, radius_m + 30.0, layers=("RdCL",), z=16, reader=gsi_rdr)
            gsi_roads: list[dict[str, Any]] = []
            for feat in gsi_res["layers"].get("RdCL", []):
                for line in feat["wgs84"]:
                    pts_ll = [(p[0], p[1]) for p in line]
                    if len(pts_ll) < 2:
                        continue
                    gsi_roads.append({
                        "pts": pts_ll,
                        "semantic": feat["semantic"],
                    })

            # 3) Match each basemap road segment to nearest heading-aligned GSI RdCL
            matched = 0
            with_width = 0
            hub_class_widths: dict[str, list[float]] = {}
            hub_brunnel_diff = 0
            hub_width_anom = 0

            for br in base_roads:
                mlat, mlon = br["mid"]
                best_score = float("inf")
                best_dist = float("inf")
                best_gr: dict[str, Any] | None = None
                for gr in gsi_roads:
                    d, g_ang = _point_to_polyline_dist_and_heading(mlat, mlon, gr["pts"])
                    if d > 16.0:
                        continue
                    adiff = _angle_diff_180(br["angle"], g_ang)
                    if adiff > 35.0:
                        continue
                    score = d + 0.15 * adiff
                    if score < best_score:
                        best_score = score
                        best_dist = d
                        best_gr = gr
                if best_gr is None:
                    continue
                matched += 1
                sem = best_gr["semantic"]
                cls = br["class"]
                w_m = sem.get("width_m")
                if w_m is not None:
                    with_width += 1
                    hub_class_widths.setdefault(cls, []).append(w_m)
                    class_widths_global.setdefault(cls, []).append(w_m)
                    lo, hi = ROAD_CLASS_EXPECTED_WIDTH_M.get(cls, (0.0, 999.0))
                    if w_m < lo or w_m > hi:
                        hub_width_anom += 1
                        width_anomalies_global.append({
                            "hub": hub_name,
                            "basemap_class": cls,
                            "gsi_width_m": w_m,
                            "gsi_rnkwidth": sem.get("rnkwidth", ""),
                            "gsi_rdctg": sem.get("rdctg", ""),
                            "expected_range_m": [lo, hi],
                            "at": [round(mlat, 6), round(mlon, 6)],
                            "match_dist_m": round(best_dist, 1),
                        })

                base_struct = br["brunnel"] if br["brunnel"] in ("bridge", "tunnel") else "surface"
                gsi_struct = sem.get("structure_kind", "surface")
                gsi_lv = sem.get("lvorder", 0)
                if base_struct != gsi_struct:
                    hub_brunnel_diff += 1
                    brunnel_mismatches_global.append({
                        "hub": hub_name,
                        "basemap_class": cls,
                        "basemap_brunnel": base_struct,
                        "basemap_layer": br["layer"],
                        "gsi_structure": gsi_struct,
                        "gsi_lvorder": gsi_lv,
                        "gsi_width_m": w_m,
                        "at": [round(mlat, 6), round(mlon, 6)],
                    })

            hub_class_summary = {}
            for cls, ws in sorted(hub_class_widths.items()):
                hub_class_summary[cls] = {
                    "count": len(ws),
                    "min_m": min(ws),
                    "median_m": round(statistics.median(ws), 2),
                    "mean_m": round(statistics.mean(ws), 2),
                    "max_m": max(ws),
                }
            hub_reports.append({
                "hub": hub_name,
                "center": {"lat": lat0, "lon": lon0},
                "basemap_packs": sorted(basemap_sources_used),
                "basemap_segments": len(base_roads),
                "gsi_rdcl_segments": len(gsi_roads),
                "matched_segments": matched,
                "matched_with_width_cm": with_width,
                "width_anomalies": hub_width_anom,
                "brunnel_mismatches": hub_brunnel_diff,
                "by_class": hub_class_summary,
            })
    finally:
        for brdr in base_readers:
            brdr.close()
        if own_reader:
            gsi_rdr.close()

    global_class_summary: dict[str, dict[str, Any]] = {}
    for cls, ws in sorted(class_widths_global.items()):
        global_class_summary[cls] = {
            "count": len(ws),
            "min_m": min(ws),
            "median_m": round(statistics.median(ws), 2),
            "mean_m": round(statistics.mean(ws), 2),
            "max_m": max(ws),
        }

    width_anomalies_global.sort(key=lambda x: -abs(x["gsi_width_m"] - statistics.mean(x["expected_range_m"])))

    return {
        "credit": GSI_CREDIT,
        "mappack": str(mp),
        "radius_m": radius_m,
        "io_stats": dict(gsi_rdr.stats),
        "hubs": hub_reports,
        "global_by_class": global_class_summary,
        "width_anomalies": width_anomalies_global,
        "brunnel_mismatches": brunnel_mismatches_global,
    }


def format_audit_roads_markdown(rep: dict[str, Any]) -> str:
    lines = [
        "# 道路等級與實測路寬比對報告（basemap.pmtiles z=14 vs 国土地理院 `RdCL`）",
        "",
        f"- 地圖包：`{rep['mappack']}`（各樞紐半徑 `{rep['radius_m']} m`）",
        f"- GSI I/O：HTTP 請求 {rep['io_stats'].get('http_requests', 0)} 次，快取命中 {rep['io_stats'].get('cache_hits', 0)} 次",
        f"- {rep['credit']}",
        "",
        "## 各樞紐彙總",
        "",
        "| 樞紐 | basemap z14 路段 | GSI RdCL 路段 | 配對路段 | 含 `vt_width` | 寬度越界候選 | 橋隧差異候選 |",
        "| --- | --: | --: | --: | --: | --: | --: |",
    ]
    for h in rep["hubs"]:
        lines.append(
            f"| `{h['hub']}` | {h['basemap_segments']} | {h['gsi_rdcl_segments']} | "
            f"{h['matched_segments']} | {h['matched_with_width_cm']} | {h['width_anomalies']} | {h['brunnel_mismatches']} |"
        )

    lines += [
        "",
        "## 全樞紐 `basemap` 道路等級 vs GSI 實測路寬（公尺）",
        "",
        "| basemap `class` | 樣本數 | 最小寬 m | 中位寬 m | 平均寬 m | 最大寬 m | 預期區間 m |",
        "| --- | --: | --: | --: | --: | --: | --- |",
    ]
    for cls, st in rep["global_by_class"].items():
        lo, hi = ROAD_CLASS_EXPECTED_WIDTH_M.get(cls, (0.0, 999.0))
        lines.append(
            f"| `{cls}` | {st['count']} | {st['min_m']:.2f} | {st['median_m']:.2f} | "
            f"{st['mean_m']:.2f} | {st['max_m']:.2f} | {lo:.1f}–{hi:.1f} |"
        )

    lines += [
        "",
        f"## 路寬異常候選（共 {len(rep['width_anomalies'])} 處，前 25 處）",
        "",
        "| 樞紐 | basemap `class` | GSI 實測寬 m | GSI 區間／種別 | 位置 (lat, lon) |",
        "| --- | --- | --: | --- | --- |",
    ]
    for a in rep["width_anomalies"][:25]:
        lines.append(
            f"| `{a['hub']}` | `{a['basemap_class']}` | {a['gsi_width_m']:.2f} | "
            f"{a['gsi_rnkwidth']} / {a['gsi_rdctg']} | {a['at'][0]}, {a['at'][1]} |"
        )

    lines += [
        "",
        f"## 橋梁／隧道層級差異候選（共 {len(rep['brunnel_mismatches'])} 處，前 25 處）",
        "",
        "| 樞紐 | basemap `class` | basemap `brunnel`/`layer` | GSI 結構/`vt_lvorder` | GSI 寬 m | 位置 (lat, lon) |",
        "| --- | --- | --- | --- | --: | --- |",
    ]
    for b in rep["brunnel_mismatches"][:25]:
        w_str = f"{b['gsi_width_m']:.2f}" if b["gsi_width_m"] is not None else "—"
        lines.append(
            f"| `{b['hub']}` | `{b['basemap_class']}` | `{b['basemap_brunnel']}` (L={b['basemap_layer']}) | "
            f"`{b['gsi_structure']}` (lv={b['gsi_lvorder']}) | {w_str} | {b['at'][0]}, {b['at'][1]} |"
        )
    lines.append("")
    return "\n".join(lines)


# --- CLI -----------------------------------------------------------------------

def _cmd_query(args: argparse.Namespace) -> int:
    layers = [s.strip() for s in args.layers.split(",") if s.strip()]
    res = query_area(
        args.lat,
        args.lon,
        args.radius,
        layers=layers,
        z=args.zoom,
        source=args.source,
        cache_dir=args.cache,
    )
    if args.out:
        Path(args.out).parent.mkdir(parents=True, exist_ok=True)
        Path(args.out).write_text(json.dumps(res, ensure_ascii=False, indent=1), encoding="utf-8")
    if args.svg:
        render_svg(res, out_path=args.svg, title=args.title)

    parts = [f"{k}={v['count']}" for k, v in res["summary"].items()]
    canopies = res["summary"].get("BldA", {}).get("canopy_count")
    if canopies is not None:
        parts.append(f"canopies={canopies}")
    print(
        f"GSI optbv z={res['zoom']} ({args.lat:.5f}, {args.lon:.5f}) R={args.radius:.0f}m: "
        + ", ".join(parts)
        + f" | tiles={len(res['tiles_present'])}/{len(res['tiles_queried'])} "
        + f"http={res['io_stats']['http_requests']} cache={res['io_stats']['cache_hits']} "
        + f"in {res['elapsed_ms']:.1f} ms"
    )
    if not args.out and not args.svg:
        print(json.dumps(res["summary"], ensure_ascii=False, indent=2))
    return 0


def _cmd_audit_rail(args: argparse.Namespace) -> int:
    lines_filter = [s.strip() for s in args.line.split(",") if s.strip()] if args.line else None
    rep = audit_rail(
        args.mappack,
        source=args.source,
        cache_dir=args.cache,
        sample_step_m=args.sample_step,
        offset_threshold_m=args.offset_threshold,
        lines_filter=lines_filter,
        limit_tiles=args.limit_tiles,
    )
    md = format_audit_rail_markdown(rep)
    if args.out:
        Path(args.out).parent.mkdir(parents=True, exist_ok=True)
        Path(args.out).write_text(md, encoding="utf-8")
    if args.json:
        Path(args.json).parent.mkdir(parents=True, exist_ok=True)
        Path(args.json).write_text(json.dumps(rep, ensure_ascii=False, indent=1), encoding="utf-8")
    print(
        f"audit-rail {args.mappack}: {len(rep['lines'])} lines, "
        f"{rep['tiles_evaluated']}/{rep['tiles_needed_total']} z16 tiles, "
        f"{len(rep['state_mismatch_candidates'])} structure-mismatch segments, "
        f"{len(rep['offset_outlier_candidates'])} offset>{args.offset_threshold}m segments "
        f"(http={rep['io_stats']['http_requests']}, cache={rep['io_stats']['cache_hits']})"
    )
    if not args.out:
        print(md)
    return 0


def _cmd_audit_roads(args: argparse.Namespace) -> int:
    hubs = [h.strip() for h in args.hubs.split(",") if h.strip()]
    rep = audit_roads(
        args.mappack,
        hubs=hubs,
        radius_m=args.radius,
        source=args.source,
        cache_dir=args.cache,
    )
    md = format_audit_roads_markdown(rep)
    if args.out:
        Path(args.out).parent.mkdir(parents=True, exist_ok=True)
        Path(args.out).write_text(md, encoding="utf-8")
    if args.json:
        Path(args.json).parent.mkdir(parents=True, exist_ok=True)
        Path(args.json).write_text(json.dumps(rep, ensure_ascii=False, indent=1), encoding="utf-8")
    print(
        f"audit-roads {args.mappack}: {len(rep['hubs'])} hubs, "
        f"{len(rep['width_anomalies'])} width anomalies, "
        f"{len(rep['brunnel_mismatches'])} brunnel diffs "
        f"(http={rep['io_stats']['http_requests']}, cache={rep['io_stats']['cache_hits']})"
    )
    if not args.out:
        print(md)
    return 0


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="command", required=True)

    q = sub.add_parser("query", help="Query GSI optimal_bvmap layers around a coordinate")
    q.add_argument("--lat", type=float, required=True)
    q.add_argument("--lon", type=float, required=True)
    q.add_argument("--radius", type=float, default=180.0, help="Query half-size in metres (default 180)")
    q.add_argument("--layers", default=",".join(DEFAULT_LAYERS), help="Comma-separated GSI layer names")
    q.add_argument("--zoom", type=int, default=16, help="PMTiles zoom level (default 16)")
    q.add_argument("--source", default=GSI_OPTBV_URL, help="PMTiles URL or local path")
    q.add_argument("--cache", help="Local cache directory for header, leaf dirs and z16_x_y.mvt tiles")
    q.add_argument("--out", help="Write full JSON output to FILE")
    q.add_argument("--svg", help="Write top-down calibration SVG to FILE")
    q.add_argument("--title", help="Optional SVG header title")
    q.set_defaults(func=_cmd_query)

    ar = sub.add_parser("audit-rail", help="Compare MapPack track_lines & rail_structures against GSI RailCL")
    ar.add_argument("--mappack", required=True, help="MapPack directory containing track_lines.geojson")
    ar.add_argument("--line", help="Comma-separated substring filter on lineKey/sys/id/name")
    ar.add_argument("--sample-step", type=float, default=80.0, help="Track sampling interval in metres (default 80)")
    ar.add_argument("--offset-threshold", type=float, default=15.0, help="Lateral offset alert threshold in m (default 15)")
    ar.add_argument("--limit-tiles", type=int, help="Optional cap on number of z=16 tiles fetched")
    ar.add_argument("--source", default=GSI_OPTBV_URL, help="PMTiles URL or local path")
    ar.add_argument("--cache", help="Local cache directory")
    ar.add_argument("--out", help="Write Markdown report to FILE")
    ar.add_argument("--json", help="Write structured JSON report to FILE")
    ar.set_defaults(func=_cmd_audit_rail)

    ard = sub.add_parser("audit-roads", help="Compare MapPack basemap.pmtiles z=14 roads against GSI RdCL")
    ard.add_argument("--mappack", required=True, help="MapPack directory containing basemap.pmtiles")
    ard.add_argument(
        "--hubs",
        default="hakata,tenjin,nagasaki,kagoshima,kumamoto",
        help="Comma-separated hub names (or name:lat,lon)",
    )
    ard.add_argument("--radius", type=float, default=250.0, help="Radius around each hub in metres (default 250)")
    ard.add_argument("--source", default=GSI_OPTBV_URL, help="PMTiles URL or local path")
    ard.add_argument("--cache", help="Local cache directory")
    ard.add_argument("--out", help="Write Markdown report to FILE")
    ard.add_argument("--json", help="Write structured JSON report to FILE")
    ard.set_defaults(func=_cmd_audit_roads)

    return ap


def main(argv: list[str] | None = None) -> int:
    ap = build_parser()
    args = ap.parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
