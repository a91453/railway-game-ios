#!/usr/bin/env python3
"""Snap Japanese MapPack railway/tram geometries onto GSI Optimal Vector Tiles
RailCL centerlines (国土地理院最適化ベクトルタイル, optimal_bvmap-v1.pmtiles).

Pure Python 3 standard library (zero third-party dependencies). Offline
calibration tool shared across Wave 1A (Kumamoto & Nagasaki trams) and
subsequent Kyushu/Fukuoka MapPack waves (JR Kyushu, Shinkansen, Kagoshima
tram, Fukuoka subway).

Data source & attribution:
    出典：国土地理院最適化ベクトルタイル（国土地理院コンテンツ利用規約）
    https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/optimal_bvmap-v1.pmtiles

Algorithm overview:
  1. Load z=16 GSI `RailCL` tiles (offline from `--cache` or via PMTiles reader)
     filtered by route-class profile (e.g. `vt_rtcode == "路面"`, excluding sidings).
  2. Clip every MVT LineString strictly to `[0, extent]^2` in tile-pixel space
     before WGS84 conversion so cross-tile buffer overhangs never create duplicates.
  3. Stitch endpoints across tile seams (with T-junction splitting and tiny-stub
     cleanup), contract compatible degree-2 chains into smooth corridor edges,
     and apply gentle edge-level Douglas-Peucker simplification so co-linear
     routes traverse the exact same shared centerline geometry.
  4. Map-match dense directional probes of each original polyline onto directed
     graph edges using turn-constrained Viterbi DP (filtering perpendicular cross
     tracks and reverse directions via tangent-angle compatibility and enforcing
     forward path continuity within `max_offset_m`).
  5. Reconstruct the exact continuous forward path along the GSI `RailCL` graph,
     orthogonally project each station back onto the snapped shape within a tight
     local along-track window (preserving station order, spacing, and real stop
     locations without pulling stops longitudinally), insert station vertices,
     and recompute strictly monotonic `d` (km, 4 decimal places).
  6. Re-align `rail_structures.json` ways onto the snapped centerline and write
     updated staged files ready for `build_kyushu_shinkansen.py merge`.

Closed rings (a line with `"loop": true`, e.g. a loop line whose shape starts
and ends at the same station): the snapped shape is closed again exactly
(`shape[0] == shape[-1]`), the last station is projected onto the final
stretch before the line returns to its first station (never onto the first
station itself), `loopLen` is recomputed from the closed shape, and a bridge or
tunnel whose ends lie on either side of the closing point follows the ring
round that point rather than being drawn across the whole ring.
"""

from __future__ import annotations

import argparse
import dataclasses
import heapq
import json
import math
import os
import statistics
import sys
import time
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import optbv_query as oq  # noqa: E402

GSI_CREDIT = oq.GSI_CREDIT
GSI_NOTE_SUFFIX = " Centerlines calibrated to 国土地理院最適化ベクトルタイル (国土地理院コンテンツ利用規約)."

# Earth radius matching tools/fukuoka-map/build_fukuoka_rail.py:metres()
EARTH_RADIUS_M = 6371008.8


@dataclasses.dataclass(frozen=True)
class LateralOffsetRule:
    """Per-line local lateral offset along a collapsed single-centerline GSI corridor."""

    line_id: str
    min_lat: float
    max_lat: float
    min_lon: float
    max_lon: float
    offset_m: float
    side: str = "south"  # "south" | "north" | "east" | "west" | "left" | "right"


@dataclasses.dataclass(frozen=True)
class ExtraRtcodeZone:
    """Allow an extra GSI vt_rtcode (e.g. JR at Meinohama) only inside a local bbox."""

    rtcode: str
    min_lat: float
    max_lat: float
    min_lon: float
    max_lon: float


@dataclasses.dataclass(frozen=True)
class SystemProfile:
    """Declarative calibration profile for a Fukuoka/Kyushu MapPack subsystem."""

    name: str
    staged_subdir: str | None  # Subdir under tools/fukuoka-map/, or None for direct mappack (fksubway)
    system_id: str
    category: str  # "tram" | "jr" | "shinkansen" | "subway"
    rtcodes: tuple[str, ...]
    exclude_sngldbl: tuple[str, ...] = ("側線",)
    max_offset_m: float = 8.0
    simplify_tol_m: float = 0.25
    probe_step_m: float = 15.0
    stitch_tol_m: float = 1.5
    max_angle_deg: float = 75.0
    max_node_turn_deg: float = 130.0
    tile_buffer_m: float = 30.0
    include_sidings_near: tuple[tuple[float, float, float], ...] = ()
    extra_rtcode_zones: tuple[ExtraRtcodeZone, ...] = ()
    recover_missing_bridges: bool = False
    min_recovered_bridge_m: float = 20.0
    lateral_offsets: tuple[LateralOffsetRule, ...] = ()
    min_segment_m: float = 0.0
    lock_start_m: float = 0.0
    blend_start_m: float = 0.0
    fallback_emission_cost: float | None = None


# Extensible registry for Wave 1A + future Wave 1B / 1C / 2 / 3 systems.
SYSTEM_PROFILES: dict[str, SystemProfile] = {
    "kumamoto-tram": SystemProfile(
        name="kumamoto-tram",
        staged_subdir="kumamoto-tram",
        system_id="kumamotocity",
        category="tram",
        rtcodes=("路面",),
        max_offset_m=8.0,
        simplify_tol_m=0.25,
    ),
    "nagasaki-tram": SystemProfile(
        name="nagasaki-tram",
        staged_subdir="nagasaki-tram",
        system_id="nagasakitram",
        category="tram",
        rtcodes=("路面",),
        max_offset_m=8.0,
        simplify_tol_m=0.25,
    ),
    "kagoshima-tram": SystemProfile(
        name="kagoshima-tram",
        staged_subdir="kagoshima-tram",
        system_id="kagoshimatram",
        category="tram",
        rtcodes=("路面",),
        max_offset_m=8.0,
        simplify_tol_m=0.25,
    ),
    "relay-kamome": SystemProfile(
        name="relay-kamome",
        staged_subdir="relay-kamome",
        system_id="jrkyushu",
        category="jr",
        rtcodes=("JR",),
        max_offset_m=40.0,
        simplify_tol_m=0.5,
        probe_step_m=30.0,
        tile_buffer_m=60.0,
        # Takeo-Onsen Track 10 (cross-platform transfer across Platform 10/11
        # from Nishi-Kyushu Shinkansen Track 11) is tagged vt_rtcode="側線" in GSI.
        include_sidings_near=((33.1967, 130.0238, 350.0),),
        recover_missing_bridges=True,
        min_recovered_bridge_m=20.0,
    ),
    "hohi-line": SystemProfile(
        name="hohi-line",
        staged_subdir="hohi-line",
        system_id="jrkyushu",
        category="jr",
        rtcodes=("JR",),
        max_offset_m=30.0,
        simplify_tol_m=0.5,
        probe_step_m=30.0,
        tile_buffer_m=90.0,
        recover_missing_bridges=True,
        min_recovered_bridge_m=20.0,
        # East of Oita, GSI merges the Hohi Line and Nippo Line into one
        # multi-track corridor (~1.02 km); separate Hohi south onto its track
        # side (~8.5 m, matching real viaduct separation & origin/main's 8–13 m).
        lateral_offsets=(
            LateralOffsetRule(
                line_id="HH",
                min_lat=33.2289,
                max_lat=33.2310,
                min_lon=131.6100,
                max_lon=131.6205,
                offset_m=8.5,
                side="south",
            ),
        ),
    ),
    "nippo-line": SystemProfile(
        name="nippo-line",
        staged_subdir="nippo-line",
        system_id="jrkyushu",
        category="jr",
        rtcodes=("JR",),
        max_offset_m=35.0,
        simplify_tol_m=0.5,
        probe_step_m=30.0,
        tile_buffer_m=90.0,
        recover_missing_bridges=True,
        min_recovered_bridge_m=20.0,
    ),
    "kyushu-shinkansen": SystemProfile(
        name="kyushu-shinkansen",
        staged_subdir="kyushu-shinkansen",
        system_id="kyushushinkansen",
        category="shinkansen",
        rtcodes=("新幹線", "JR"),
        max_offset_m=130.0,
        simplify_tol_m=1.5,
        probe_step_m=50.0,
        tile_buffer_m=160.0,
        recover_missing_bridges=True,
        min_recovered_bridge_m=20.0,
        min_segment_m=60.0,
    ),
    "nishi-kyushu-shinkansen": SystemProfile(
        name="nishi-kyushu-shinkansen",
        staged_subdir="nishi-kyushu-shinkansen",
        system_id="kyushushinkansen",
        category="shinkansen",
        rtcodes=("新幹線", "JR"),
        max_offset_m=20.0,
        simplify_tol_m=0.5,
        probe_step_m=30.0,
        tile_buffer_m=40.0,
        recover_missing_bridges=True,
        min_recovered_bridge_m=20.0,
        min_segment_m=25.0,
    ),
    "sanyo-shinkansen": SystemProfile(
        name="sanyo-shinkansen",
        staged_subdir="sanyo-shinkansen",
        system_id="sanyoshinkansen",
        category="shinkansen",
        rtcodes=("新幹線", "JR"),
        max_offset_m=70.0,
        simplify_tol_m=0.8,
        probe_step_m=50.0,
        tile_buffer_m=100.0,
        recover_missing_bridges=True,
        min_recovered_bridge_m=20.0,
        min_segment_m=25.0,
    ),
    "fksubway": SystemProfile(
        name="fksubway",
        staged_subdir=None,
        system_id="fksubway",
        category="subway",
        rtcodes=("地下鉄",),
        max_offset_m=20.0,
        simplify_tol_m=0.4,
        probe_step_m=25.0,
        tile_buffer_m=40.0,
        # Meinohama (姪濱) is a joint JR Chikuhi / Fukuoka Subway Kuko Line
        # station; GSI tags the viaduct & station tracks west of Muromi as
        # vt_rtcode="JR". Allow "JR" ONLY in Meinohama so underground K/N
        # sections near Hakata never snap to surface JR tracks.
        extra_rtcode_zones=(
            ExtraRtcodeZone(
                rtcode="JR",
                min_lat=33.5800,
                max_lat=33.5880,
                min_lon=130.3150,
                max_lon=130.3350,
            ),
        ),
    ),
    "kitakyushu-monorail": SystemProfile(
        name="kitakyushu-monorail",
        staged_subdir="kitakyushu-monorail",
        system_id="kitakyushumonorail",
        category="monorail",
        rtcodes=("JR以外",),
        max_offset_m=10.0,
        simplify_tol_m=0.25,
        probe_step_m=20.0,
        tile_buffer_m=40.0,
        # Keep Kokura Station's 4F PLATEAU portal beams locked (d = 0..70 m
        # covers kokuraPoint v=-40.6 through islandSouth v=-84.0, portalFace
        # v=-95.0, modelCut v=-101.0) because GSI's station-internal endpoint
        # pulls 3.8 m west to touch JR's transfer node. Smoothly blend onto
        # GSI RailCL over d = 70..270 m (well north of Heiwa-dori at 482 m) so
        # the remaining 8.57 km (Heiwa-dori..Kikugaoka) sits dead-center on GSI.
        lock_start_m=70.0,
        blend_start_m=200.0,
    ),
}

# Default QA focus locations for Wave 1A visual verification.
WAVE1A_QA_SPOTS: dict[str, list[dict[str, Any]]] = {
    "kumamoto-tram": [
        {"slug": "kumamoto_suidocho", "title": "Kumamoto: 水道町–通町筋 (A/B 共線)", "lat": 32.8025, "lon": 130.7122, "radius_m": 220.0},
        {"slug": "kumamoto_honmyoji_gym", "title": "Kumamoto: 本妙寺入口–縣立體育館前 (B單線偏移)", "lat": 32.8130, "lon": 130.6980, "radius_m": 260.0},
        {"slug": "kumamoto_kengun_shared", "title": "Kumamoto: 健軍町–神水交差點共線段 (A/B)", "lat": 32.7825, "lon": 130.7490, "radius_m": 320.0},
        {"slug": "kumamoto_castle_cityhall", "title": "Kumamoto: 熊本城・市役所前 (A/B 共線彎道)", "lat": 32.8035, "lon": 130.7082, "radius_m": 240.0},
        {"slug": "kumamoto_karashimacho_fork", "title": "Kumamoto: 辛島町分岔口 (A/B 分流)", "lat": 32.7995, "lon": 130.7042, "radius_m": 240.0},
    ],
    "nagasaki-tram": [
        {"slug": "nagasaki_akasako_sumiyoshi", "title": "Nagasaki: 赤迫–住吉 (1/3 共線)", "lat": 32.7931, "lon": 129.8587, "radius_m": 240.0},
        {"slug": "nagasaki_meganebashi_hamano", "title": "Nagasaki: 眼鏡橋–濱町商店街 (5彎道)", "lat": 32.7460, "lon": 129.8780, "radius_m": 240.0},
        {"slug": "nagasaki_shinchi_nishihamano", "title": "Nagasaki: 新地中華街–西濱町分岔口 (1/5)", "lat": 32.7433, "lon": 129.8755, "radius_m": 220.0},
        {"slug": "nagasaki_station_fork", "title": "Nagasaki: 長崎站前分岔口 (1/3 分流)", "lat": 32.7523, "lon": 129.8720, "radius_m": 240.0},
    ],
    "relay-kamome": [
        {"slug": "rk_kohoku", "title": "RK: 江北站周邊 (原 29.3 m 真實地表偏移)", "lat": 33.2193, "lon": 130.1610, "radius_m": 450.0},
        {"slug": "rk_saga", "title": "RK: 佐賀站周邊 (原 14.2 m 站場偏移)", "lat": 33.2643, "lon": 130.2974, "radius_m": 450.0},
        {"slug": "rk_hakata_south", "title": "RK: 博多南側 (鹿兒島本線對齊＋美野島橋補齊＋並行新幹線辨別)", "lat": 33.5805, "lon": 130.4220, "radius_m": 650.0},
        {"slug": "rk_takeshita", "title": "RK: 竹下站場與新幹線跨線橋 (原 14.6 m 外側股道)", "lat": 33.5680, "lon": 130.4325, "radius_m": 450.0},
        {"slug": "rk_minami_fukuoka_bridge3", "title": "RK: 笹原–南福岡站場 (原 16.0 m 外側股道＋漏橋 #3 補齊)", "lat": 33.5438, "lon": 130.4582, "radius_m": 520.0},
        {"slug": "rk_tosu", "title": "RK: 鳥栖站場段 (中心線對齊)", "lat": 33.3740, "lon": 130.5197, "radius_m": 450.0},
        {"slug": "rk_shin_tosu_saga_bridges", "title": "RK: 新鳥栖–佐賀 河川橋補齊 (漏橋 #5/#6)", "lat": 33.2825, "lon": 130.3270, "radius_m": 520.0},
        {"slug": "rk_takeo_onsen", "title": "RK: 武雄溫泉終點段 (10番線對面接續西九州新幹線)", "lat": 33.1967, "lon": 130.0238, "radius_m": 320.0},
    ],
    "hohi-line": [
        {"slug": "hh_kumamoto", "title": "HH: 熊本站南端起點與市電高架跨線區 (中心線對齊)", "lat": 32.7898, "lon": 130.6887, "radius_m": 480.0},
        {"slug": "hh_tateno_switchback", "title": "HH: 立野–立野折返線 Z 字折返 (真實 180° 保留)", "lat": 32.8780, "lon": 130.9600, "radius_m": 720.0},
        {"slug": "hh_oita", "title": "HH: 大分站高架進站與日豐本線交會", "lat": 33.2322, "lon": 131.6068, "radius_m": 520.0},
    ],
    "nippo-line": [
        {"slug": "np_kokura", "title": "NP: 小倉站場起點段 (新幹線／JR 高架並行辨別)", "lat": 33.8867, "lon": 130.8831, "radius_m": 520.0},
        {"slug": "np_yukuhashi", "title": "NP: 行橋附近對角圖磚角落補全", "lat": 33.6921, "lon": 131.0116, "radius_m": 420.0},
        {"slug": "np_beppu", "title": "NP: 別府站高架段與別府灣海濱線", "lat": 33.2800, "lon": 131.5003, "radius_m": 480.0},
        {"slug": "ns_shigeoka", "title": "NS: 重岡站正交投影 (修正前 155m 里程飄移 -> 貼線)", "lat": 32.8405, "lon": 131.7156, "radius_m": 450.0},
        {"slug": "ns_nobeoka_bridge", "title": "NS: 延岡–五瀨川河川橋梁段", "lat": 32.5901, "lon": 131.6726, "radius_m": 520.0},
        {"slug": "ns_miyazaki", "title": "NS: 宮崎站高架進站 (宮崎終點)", "lat": 31.9161, "lon": 131.4318, "radius_m": 480.0},
    ],
    "kyushu-shinkansen": [
        {"slug": "ks_hakata", "title": "KS: 博多站新幹線月台區", "lat": 33.5897, "lon": 130.4207, "radius_m": 480.0},
        {"slug": "ks_kurume", "title": "KS: 久留米站周邊高架", "lat": 33.3195, "lon": 130.5015, "radius_m": 480.0},
        {"slug": "ks_kumamoto", "title": "KS: 熊本站新幹線段 (原 14.8 m 外側股道)", "lat": 32.7898, "lon": 130.6887, "radius_m": 480.0},
        {"slug": "ks_izumi", "title": "KS: 出水站周邊 (原 17.4 m 站點偏移)", "lat": 32.0906, "lon": 130.3587, "radius_m": 480.0},
        {"slug": "ks_sendai", "title": "KS: 川內–鹿兒島中央高架", "lat": 31.8136, "lon": 130.3125, "radius_m": 480.0},
    ],
    "sanyo-shinkansen": [
        {"slug": "sy_hakata", "title": "SY: 博多–吉塚基地連絡高架", "lat": 33.5950, "lon": 130.4220, "radius_m": 520.0},
        {"slug": "sy_kokura", "title": "SY: 小倉站新幹線高架 (JR九州並線)", "lat": 33.8867, "lon": 130.8831, "radius_m": 480.0},
        {"slug": "sy_tokuyama", "title": "SY: 德山站段 (原 14.1 m 外側股道)", "lat": 34.0513, "lon": 131.8027, "radius_m": 480.0},
        {"slug": "sy_shin_iwakuni", "title": "SY: 新岩國站終點段 (原 13.3 m 偏移)", "lat": 34.1656, "lon": 132.1489, "radius_m": 480.0},
    ],
    "kagoshima-tram": [
        {"slug": "kgt_chuo", "title": "KGT: 鹿兒島中央站前–高見馬場", "lat": 31.5840, "lon": 130.5430, "radius_m": 320.0},
        {"slug": "kgt_takamibaba", "title": "KGT: 高見馬場–天文館通 (1/2 分岔)", "lat": 31.5908, "lon": 130.5515, "radius_m": 260.0},
        {"slug": "kgt_korimoto", "title": "KGT: 郡元末端 (2號線 END_BACK 收編段)", "lat": 31.5646, "lon": 130.5453, "radius_m": 320.0},
    ],
    "nishi-kyushu-shinkansen": [
        {"slug": "nk_takeo_onsen", "title": "NK: 武雄溫泉起點與 11 番線對面轉乘接力海鷗", "lat": 33.1962, "lon": 130.0231, "radius_m": 450.0},
        {"slug": "nk_isahaya", "title": "NK: 諫早站高架彎道與河川橋補齊", "lat": 32.8520, "lon": 130.0410, "radius_m": 520.0},
        {"slug": "nk_nagasaki", "title": "NK: 長崎終點高架站區 (貼合 jp-station-nagasaki)", "lat": 32.7523, "lon": 129.8696, "radius_m": 450.0},
    ],
    "fksubway": [
        {"slug": "fks_meinohama", "title": "fksubway K: 姪濱站高架端點 (局部 JR 標籤白名單)", "lat": 33.5836, "lon": 130.3256, "radius_m": 450.0},
        {"slug": "fks_nakasu_kawabata", "title": "fksubway K/H: 中洲川端地下交會段", "lat": 33.5945, "lon": 130.4062, "radius_m": 420.0},
        {"slug": "fks_hakata_nanakuma", "title": "fksubway K/N: 博多地下段 (避免吸附地面 JR)", "lat": 33.5898, "lon": 130.4196, "radius_m": 450.0},
        {"slug": "fks_kaizuka", "title": "fksubway H: 貝塚終點段", "lat": 33.6315, "lon": 130.4254, "radius_m": 420.0},
    ],
    "kitakyushu-monorail": [
        {"slug": "km_kokura_portal", "title": "KM: 小倉站 4F 穿樓口鎖定＋出站平滑接 GSI RailCL", "lat": 33.8855, "lon": 130.8818, "radius_m": 320.0},
        {"slug": "km_jono_bridge", "title": "KM: 城野北側跨越日豐本線高架段", "lat": 33.8615, "lon": 130.8755, "radius_m": 420.0},
        {"slug": "km_kikugaoka", "title": "KM: 企救丘終點站與機廠入出庫口", "lat": 33.8200, "lon": 130.8775, "radius_m": 320.0},
    ],
}


# --- Geometry Primitives -------------------------------------------------------

def haversine_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Great-circle distance in metres (identical radius to build_fukuoka_rail.py)."""
    dlon = math.radians(lon2 - lon1)
    dlat = math.radians(lat2 - lat1)
    h = (
        math.sin(dlat / 2.0) ** 2
        + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.sin(dlon / 2.0) ** 2
    )
    return 2.0 * EARTH_RADIUS_M * math.asin(min(1.0, math.sqrt(max(0.0, h))))


def polyline_length(pts: list[tuple[float, float]]) -> float:
    return sum(math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(pts, pts[1:]))


def cumulative_lengths(pts: list[tuple[float, float]]) -> list[float]:
    cum = [0.0]
    for a, b in zip(pts, pts[1:]):
        cum.append(cum[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
    return cum


def interpolate_along(pts: list[tuple[float, float]], cum: list[float], dist: float) -> tuple[float, float]:
    if not pts:
        raise ValueError("empty polyline")
    if dist <= 0.0 or len(pts) == 1:
        return pts[0]
    if dist >= cum[-1]:
        return pts[-1]
    lo, hi = 0, len(cum) - 1
    while lo + 1 < hi:
        mid = (lo + hi) // 2
        if cum[mid] <= dist:
            lo = mid
        else:
            hi = mid
    seg_len = cum[hi] - cum[lo]
    if seg_len <= 1e-12:
        return pts[lo]
    t = (dist - cum[lo]) / seg_len
    return (
        pts[lo][0] + t * (pts[hi][0] - pts[lo][0]),
        pts[lo][1] + t * (pts[hi][1] - pts[lo][1]),
    )


def unit_vec(dx: float, dy: float) -> tuple[float, float] | None:
    ln = math.hypot(dx, dy)
    if ln <= 1e-9:
        return None
    return (dx / ln, dy / ln)


def angle_deg(u: tuple[float, float], v: tuple[float, float]) -> float:
    dot = max(-1.0, min(1.0, u[0] * v[0] + u[1] * v[1]))
    return math.degrees(math.acos(dot))


def polyline_tangent_at(
    pts: list[tuple[float, float]],
    cum: list[float],
    dist: float,
    window_m: float = 8.0,
) -> tuple[float, float]:
    total = cum[-1]
    if total <= 1e-9:
        return (1.0, 0.0)
    d0 = max(0.0, dist - window_m)
    d1 = min(total, dist + window_m)
    if d1 - d0 < 1e-6:
        d0, d1 = 0.0, total
    p0 = interpolate_along(pts, cum, d0)
    p1 = interpolate_along(pts, cum, d1)
    u = unit_vec(p1[0] - p0[0], p1[1] - p0[1])
    if u is not None:
        return u
    for a, b in zip(pts, pts[1:]):
        u2 = unit_vec(b[0] - a[0], b[1] - a[1])
        if u2 is not None:
            return u2
    return (1.0, 0.0)


def project_point_to_segment(
    px: float, py: float, ax: float, ay: float, bx: float, by: float
) -> tuple[float, float, float, float]:
    """Return (dist, t, foot_x, foot_y) for projecting (px, py) onto segment AB."""
    dx, dy = bx - ax, by - ay
    l2 = dx * dx + dy * dy
    if l2 <= 1e-12:
        return math.hypot(px - ax, py - ay), 0.0, ax, ay
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / l2))
    fx, fy = ax + t * dx, ay + t * dy
    return math.hypot(px - fx, py - fy), t, fx, fy


def project_point_to_polyline(
    pt: tuple[float, float],
    pts: list[tuple[float, float]],
    cum: list[float] | None = None,
    min_s: float | None = None,
    max_s: float | None = None,
) -> tuple[float, float, tuple[float, float], tuple[float, float]]:
    """Project `pt` onto polyline `pts`, optionally restricted to along-track [min_s, max_s].

    Returns (dist_m, along_m, foot_xy, segment_unit_tangent).
    """
    if cum is None:
        cum = cumulative_lengths(pts)
    px, py = pt
    best_d = float("inf")
    best_s = 0.0
    best_foot = pts[0]
    best_tan = (1.0, 0.0)
    for i in range(len(pts) - 1):
        s0, s1 = cum[i], cum[i + 1]
        if min_s is not None and s1 < min_s - 1e-6:
            continue
        if max_s is not None and s0 > max_s + 1e-6:
            continue
        ax, ay = pts[i]
        bx, by = pts[i + 1]
        seg_len = s1 - s0
        if seg_len <= 1e-12:
            continue
        t_lo = 0.0 if min_s is None else max(0.0, min(1.0, (min_s - s0) / seg_len))
        t_hi = 1.0 if max_s is None else max(0.0, min(1.0, (max_s - s0) / seg_len))
        if t_hi < t_lo:
            continue
        dx, dy = bx - ax, by - ay
        t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
        t = max(t_lo, min(t_hi, t))
        fx, fy = ax + t * dx, ay + t * dy
        d = math.hypot(px - fx, py - fy)
        if d < best_d:
            best_d = d
            best_s = s0 + t * seg_len
            best_foot = (fx, fy)
            best_tan = (dx / seg_len, dy / seg_len)
    return best_d, best_s, best_foot, best_tan


def extract_subpolyline(
    pts: list[tuple[float, float]], cum: list[float], s_start: float, s_end: float
) -> list[tuple[float, float]]:
    """Extract forward sub-polyline from `s_start` to `s_end` (`s_start <= s_end`)."""
    total = cum[-1]
    s0 = max(0.0, min(total, s_start))
    s1 = max(s0, min(total, s_end))
    out: list[tuple[float, float]] = [interpolate_along(pts, cum, s0)]
    for i in range(1, len(pts) - 1):
        if s0 + 1e-4 < cum[i] < s1 - 1e-4:
            out.append(pts[i])
    end_pt = interpolate_along(pts, cum, s1)
    if math.hypot(end_pt[0] - out[-1][0], end_pt[1] - out[-1][1]) > 1e-4:
        out.append(end_pt)
    return out


def douglas_peucker(pts: list[tuple[float, float]], tolerance_m: float) -> list[tuple[float, float]]:
    if len(pts) < 3 or tolerance_m <= 0.0:
        return list(pts)
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        ax, ay = pts[a]
        bx, by = pts[b]
        dx, dy = bx - ax, by - ay
        seg_len = math.hypot(dx, dy)
        worst = 0.0
        at: int | None = None
        for i in range(a + 1, b):
            if seg_len <= 1e-9:
                d = math.hypot(pts[i][0] - ax, pts[i][1] - ay)
            else:
                d = abs((pts[i][0] - ax) * dy - (pts[i][1] - ay) * dx) / seg_len
            if d > worst:
                worst = d
                at = i
        if at is not None and worst > tolerance_m:
            keep[at] = True
            stack.append((a, at))
            stack.append((at, b))
    return [p for p, k in zip(pts, keep) if k]


def dedupe_consecutive(pts: list[tuple[float, float]], min_gap_m: float = 0.08) -> list[tuple[float, float]]:
    if not pts:
        return []
    out = [pts[0]]
    for p in pts[1:]:
        if math.hypot(p[0] - out[-1][0], p[1] - out[-1][1]) >= min_gap_m:
            out.append(p)
    if len(pts) >= 2 and math.hypot(pts[-1][0] - out[-1][0], pts[-1][1] - out[-1][1]) > 1e-6:
        if len(out) == 1:
            out.append(pts[-1])
        else:
            out[-1] = pts[-1]
    return out


# --- MVT Tile Clipping & RailCL Loading ---------------------------------------

def clip_segment_to_box(
    x0: float, y0: float, x1: float, y1: float, xmin: float, ymin: float, xmax: float, ymax: float
) -> tuple[float, float, float, float] | None:
    """Liang-Barsky parametric segment clip to [xmin, xmax] x [ymin, ymax]."""
    dx, dy = x1 - x0, y1 - y0
    t0, t1 = 0.0, 1.0
    for p, q in ((-dx, x0 - xmin), (dx, xmax - x0), (-dy, y0 - ymin), (dy, ymax - y0)):
        if abs(p) < 1e-12:
            if q < 0.0:
                return None
        else:
            r = q / p
            if p < 0.0:
                if r > t1:
                    return None
                if r > t0:
                    t0 = r
            else:
                if r < t0:
                    return None
                if r < t1:
                    t1 = r
    return (x0 + t0 * dx, y0 + t0 * dy, x0 + t1 * dx, y0 + t1 * dy)


def clip_polyline_to_box(pts: list[tuple[float, float]], extent: float) -> list[list[tuple[float, float]]]:
    """Clip an MVT tile-coordinate polyline strictly to [0, extent]^2."""
    out: list[list[tuple[float, float]]] = []
    cur: list[tuple[float, float]] = []
    for i in range(len(pts) - 1):
        c = clip_segment_to_box(
            float(pts[i][0]), float(pts[i][1]), float(pts[i + 1][0]), float(pts[i + 1][1]),
            0.0, 0.0, float(extent), float(extent),
        )
        if c is None:
            if len(cur) >= 2:
                out.append(cur)
            cur = []
            continue
        cx0, cy0, cx1, cy1 = c
        if not cur:
            cur = [(cx0, cy0), (cx1, cy1)]
        elif math.hypot(cur[-1][0] - cx0, cur[-1][1] - cy0) > 1e-4:
            if len(cur) >= 2:
                out.append(cur)
            cur = [(cx0, cy0), (cx1, cy1)]
        elif math.hypot(cur[-1][0] - cx1, cur[-1][1] - cy1) > 1e-4:
            cur.append((cx1, cy1))
    if len(cur) >= 2:
        out.append(cur)
    return out


class OfflineTileCacheReader:
    """Zero-network reader directly over an optbv_query disk cache directory."""

    def __init__(self, cache_dir: str | Path):
        self.cache_dir = Path(cache_dir)
        self.stats = {"http_requests": 0, "http_bytes": 0, "cache_hits": 0, "file_reads": 0}

    def close(self) -> None:
        pass

    def get_tile(self, z: int, x: int, y: int) -> bytes | None:
        path = self.cache_dir / f"z{z}_{x}_{y}.mvt"
        if path.is_file():
            self.stats["cache_hits"] += 1
            data = path.read_bytes()
            return data if data else None
        return None


def feature_matches_profile(props: dict[str, Any], profile: SystemProfile) -> bool:
    rt = str(props.get("vt_rtcode") or "")
    sd = str(props.get("vt_sngldbl") or "")
    if profile.rtcodes and rt not in profile.rtcodes:
        return False
    if profile.exclude_sngldbl and sd in profile.exclude_sngldbl:
        return False
    return True


def collect_tiles_for_lines(
    shapes_latlon: list[list[list[float]]], buffer_m: float = 30.0, z: int = 16
) -> list[tuple[int, int]]:
    tiles: set[tuple[int, int]] = set()
    for shape in shapes_latlon:
        # Sample every 50 m along shape so long straight segments never skip an intermediate tile
        coords_lonlat = [[p[1], p[0]] for p in shape]
        samples = oq._sample_polyline_latlon(coords_lonlat, 50.0)
        for lat, lon in samples:
            for _, tx, ty in oq.tiles_for_bbox(lat, lon, buffer_m, z=z):
                tiles.add((tx, ty))
    return sorted(tiles)


@dataclasses.dataclass(frozen=True)
class ClippedRailFeature:
    """Clipped GSI RailCL polyline in local metres together with key semantic tags."""

    xy: list[tuple[float, float]]
    railstate: str
    sngldbl: str
    rtcode: str


def _feature_matches_or_local_siding(
    props: dict[str, Any],
    profile: SystemProfile,
    sample_latlon: tuple[float, float] | None = None,
) -> bool:
    if feature_matches_profile(props, profile):
        return True
    if sample_latlon is None:
        return False
    rt = str(props.get("vt_rtcode") or "")
    sd = str(props.get("vt_sngldbl") or "")
    la, lo = sample_latlon
    if profile.extra_rtcode_zones and not (profile.exclude_sngldbl and sd in profile.exclude_sngldbl):
        if any(
            z.rtcode == rt and z.min_lat <= la <= z.max_lat and z.min_lon <= lo <= z.max_lon
            for z in profile.extra_rtcode_zones
        ):
            return True
    if not profile.include_sidings_near:
        return False
    if rt != "側線" and sd != "側線":
        return False
    return any(haversine_m(la, lo, zlat, zlon) <= zrad for zlat, zlon, zrad in profile.include_sidings_near)


def load_clipped_railcl_features(
    tiles: list[tuple[int, int]],
    reader: Any,
    profile: SystemProfile,
    lat0: float,
    lon0: float,
    z: int = 16,
) -> list[ClippedRailFeature]:
    """Load, filter, clip to [0, extent]^2, and project GSI RailCL polylines with metadata."""
    features: list[ClippedRailFeature] = []
    for tx, ty in tiles:
        mvt = reader.get_tile(z, tx, ty)
        if not mvt:
            continue
        dec = oq.decode_mvt(mvt, layers={"RailCL"})
        ldata = dec.get("RailCL")
        if not ldata:
            continue
        ext = float(ldata["extent"])
        for feat in ldata["features"]:
            if feat["type"] != "LineString":
                continue
            props = feat["properties"]
            base_match = feature_matches_profile(props, profile)
            if not base_match and not profile.include_sidings_near and not profile.extra_rtcode_zones:
                continue
            state = str(props.get("vt_railstate") or "")
            sd = str(props.get("vt_sngldbl") or "")
            rt = str(props.get("vt_rtcode") or "")
            for line in feat["geometry"]:
                for clipped in clip_polyline_to_box(line, ext):
                    pts_ll = [oq.tile_pixel_to_latlon(z, tx, ty, px, py, int(ext)) for px, py in clipped]
                    if not base_match:
                        if not any(_feature_matches_or_local_siding(props, profile, p) for p in (pts_ll[0], pts_ll[-1])):
                            continue
                    pts_xy = [oq.latlon_to_local(la, lo, lat0, lon0) for la, lo in pts_ll]
                    pts_xy = dedupe_consecutive(pts_xy, min_gap_m=0.05)
                    if len(pts_xy) >= 2 and polyline_length(pts_xy) >= 0.5:
                        features.append(ClippedRailFeature(xy=pts_xy, railstate=state, sngldbl=sd, rtcode=rt))
    return features


def load_clipped_railcl_polylines(
    tiles: list[tuple[int, int]],
    reader: Any,
    profile: SystemProfile,
    lat0: float,
    lon0: float,
    z: int = 16,
) -> list[list[tuple[float, float]]]:
    """Load, filter, clip to [0, extent]^2, and project GSI RailCL polylines to local metres."""
    return [f.xy for f in load_clipped_railcl_features(tiles, reader, profile, lat0, lon0, z=z)]


# --- Topological RailCL Graph --------------------------------------------------

@dataclasses.dataclass
class GraphEdge:
    edge_id: int
    u: int
    v: int
    pts: list[tuple[float, float]]
    cum: list[float]
    length: float
    bbox: tuple[float, float, float, float]
    start_tan: tuple[float, float]  # unit tangent leaving u along edge
    end_tan: tuple[float, float]    # unit tangent arriving at v along edge


class RailCLGraph:
    """Topological planar centerline graph built from clipped GSI RailCL polylines."""

    def __init__(self, nodes: list[tuple[float, float]], edges: list[GraphEdge]):
        self.nodes = nodes
        self.edges = edges
        # Directed adjacency: node_id -> list of (edge_id, direction (+1 for u->v, -1 for v->u))
        self.adj: dict[int, list[tuple[int, int]]] = {i: [] for i in range(len(nodes))}
        for e in edges:
            self.adj[e.u].append((e.edge_id, 1))
            self.adj[e.v].append((e.edge_id, -1))
        self._sp_cache: dict[tuple[int, int, float], dict[int, tuple[float, list[tuple[int, int]]]]] = {}

    def directed_pts(self, edge_id: int, direction: int) -> tuple[list[tuple[float, float]], list[float]]:
        e = self.edges[edge_id]
        if direction == 1:
            return e.pts, e.cum
        rpts = list(reversed(e.pts))
        rcum = [e.length - c for c in reversed(e.cum)]
        return rpts, rcum

    def directed_start_node(self, edge_id: int, direction: int) -> int:
        e = self.edges[edge_id]
        return e.u if direction == 1 else e.v

    def directed_end_node(self, edge_id: int, direction: int) -> int:
        e = self.edges[edge_id]
        return e.v if direction == 1 else e.u

    def directed_enter_tan(self, edge_id: int, direction: int) -> tuple[float, float]:
        """Unit tangent at the start of directed edge (leaving start_node)."""
        e = self.edges[edge_id]
        if direction == 1:
            return e.start_tan
        return (-e.end_tan[0], -e.end_tan[1])

    def directed_exit_tan(self, edge_id: int, direction: int) -> tuple[float, float]:
        """Unit tangent at the end of directed edge (arriving at end_node)."""
        e = self.edges[edge_id]
        if direction == 1:
            return e.end_tan
        return (-e.start_tan[0], -e.start_tan[1])

    def shortest_directed_path(
        self,
        from_edge: int,
        from_dir: int,
        to_edge: int,
        to_dir: int,
        max_dist_m: float,
        max_turn_deg: float = 130.0,
    ) -> tuple[float, list[tuple[int, int]], float] | None:
        """Shortest turn-constrained path of intermediate directed edges connecting
        end of (from_edge, from_dir) to start of (to_edge, to_dir).

        Returns (intermediate_length_m, [(eid, dir), ...], total_turn_deg) or None.
        """
        start_node = self.directed_end_node(from_edge, from_dir)
        target_node = self.directed_start_node(to_edge, to_dir)
        in_tan0 = self.directed_exit_tan(from_edge, from_dir)
        out_tan_target = self.directed_enter_tan(to_edge, to_dir)

        # Direct junction transition (0 intermediate edges)
        best_result: tuple[float, list[tuple[int, int]], float] | None = None
        if start_node == target_node:
            if not (from_edge == to_edge and from_dir == -to_dir):
                turn = angle_deg(in_tan0, out_tan_target)
                if turn <= max_turn_deg:
                    best_result = (0.0, [], turn)

        # State-space Dijkstra on directed edges with turn constraint
        # State: (edge_id, direction) representing having just arrived at its end_node
        heap: list[tuple[float, float, int, int, list[tuple[int, int]]]] = []
        best_cost: dict[tuple[int, int], float] = {}

        for next_eid, next_dir in self.adj.get(start_node, ()):
            if next_eid == from_edge and next_dir == -from_dir:
                continue
            if next_eid == to_edge and next_dir == to_dir:
                continue
            turn = angle_deg(in_tan0, self.directed_enter_tan(next_eid, next_dir))
            if turn > max_turn_deg:
                continue
            el = self.edges[next_eid].length
            if el > max_dist_m:
                continue
            key = (next_eid, next_dir)
            if el < best_cost.get(key, float("inf")):
                best_cost[key] = el
                heapq.heappush(heap, (el, turn, next_eid, next_dir, [(next_eid, next_dir)]))

        while heap:
            dist, acc_turn, cur_eid, cur_dir, path = heapq.heappop(heap)
            if best_result is not None and dist >= best_result[0]:
                break
            if dist > best_cost.get((cur_eid, cur_dir), float("inf")) + 1e-6:
                continue
            cur_end = self.directed_end_node(cur_eid, cur_dir)
            cur_tan = self.directed_exit_tan(cur_eid, cur_dir)

            if cur_end == target_node and not (cur_eid == to_edge and cur_dir == -to_dir):
                final_turn = angle_deg(cur_tan, out_tan_target)
                if final_turn <= max_turn_deg:
                    cand = (dist, path, acc_turn + final_turn)
                    if best_result is None or cand[0] < best_result[0]:
                        best_result = cand
                    continue

            if len(path) >= 8:
                continue
            for next_eid, next_dir in self.adj.get(cur_end, ()):
                if next_eid == cur_eid and next_dir == -cur_dir:
                    continue
                if next_eid == to_edge and next_dir == to_dir:
                    continue
                turn = angle_deg(cur_tan, self.directed_enter_tan(next_eid, next_dir))
                if turn > max_turn_deg:
                    continue
                nd = dist + self.edges[next_eid].length
                if nd > max_dist_m:
                    continue
                key = (next_eid, next_dir)
                if nd < best_cost.get(key, float("inf")):
                    best_cost[key] = nd
                    heapq.heappush(heap, (nd, acc_turn + turn, next_eid, next_dir, path + [(next_eid, next_dir)]))

        return best_result


def _split_polylines_at_tjunctions(
    polylines: list[list[tuple[float, float]]], tol_m: float
) -> list[list[tuple[float, float]]]:
    """If any polyline endpoint lands within `tol_m` of another polyline's interior,
    split that other polyline at the projected foot so T-junctions become graph nodes."""
    endpoints: list[tuple[float, float]] = []
    for pl in polylines:
        endpoints.append(pl[0])
        endpoints.append(pl[-1])

    out: list[list[tuple[float, float]]] = []
    for pl in polylines:
        cum = cumulative_lengths(pl)
        total = cum[-1]
        if total <= 2.0 * tol_m:
            out.append(pl)
            continue
        xs = [p[0] for p in pl]
        ys = [p[1] for p in pl]
        min_x, max_x = min(xs) - tol_m, max(xs) + tol_m
        min_y, max_y = min(ys) - tol_m, max(ys) + tol_m
        split_s: list[float] = []
        for ep in endpoints:
            if not (min_x <= ep[0] <= max_x and min_y <= ep[1] <= max_y):
                continue
            d, s, _, _ = project_point_to_polyline(ep, pl, cum)
            if d <= tol_m and tol_m < s < total - tol_m:
                split_s.append(s)
        if not split_s:
            out.append(pl)
            continue
        split_s.sort()
        merged_s: list[float] = []
        for s in split_s:
            if not merged_s or s - merged_s[-1] > tol_m:
                merged_s.append(s)
        cuts = [0.0] + merged_s + [total]
        for s0, s1 in zip(cuts, cuts[1:]):
            piece = dedupe_consecutive(extract_subpolyline(pl, cum, s0, s1), min_gap_m=0.05)
            if len(piece) >= 2 and polyline_length(piece) >= 0.5:
                out.append(piece)
    return out


def _make_graph_edge(edge_id: int, u: int, v: int, pts: list[tuple[float, float]]) -> GraphEdge:
    pts = dedupe_consecutive(pts, min_gap_m=0.05)
    cum = cumulative_lengths(pts)
    length = cum[-1]
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    start_tan = polyline_tangent_at(pts, cum, 0.0, window_m=min(8.0, max(1.0, length)))
    end_tan = polyline_tangent_at(pts, cum, length, window_m=min(8.0, max(1.0, length)))
    return GraphEdge(
        edge_id=edge_id,
        u=u,
        v=v,
        pts=pts,
        cum=cum,
        length=length,
        bbox=(min(xs), min(ys), max(xs), max(ys)),
        start_tan=start_tan,
        end_tan=end_tan,
    )


def build_railcl_graph(
    raw_polylines: list[list[tuple[float, float]]],
    stitch_tol_m: float = 1.5,
    simplify_tol_m: float = 0.25,
    contract_turn_deg: float = 65.0,
) -> RailCLGraph:
    """Build a stitched, T-junction-connected, degree-2-contracted topological graph."""
    if not raw_polylines:
        return RailCLGraph([], [])

    polylines = _split_polylines_at_tjunctions(raw_polylines, stitch_tol_m)

    # Cluster endpoints within stitch_tol_m via grid + greedy centroid clustering
    clusters: list[list[tuple[float, float]]] = []
    centroids: list[tuple[float, float]] = []

    def assign_cluster(pt: tuple[float, float]) -> int:
        best_i: int | None = None
        best_d = stitch_tol_m
        for idx, c in enumerate(centroids):
            d = math.hypot(pt[0] - c[0], pt[1] - c[1])
            if d <= best_d:
                best_d = d
                best_i = idx
        if best_i is not None:
            clusters[best_i].append(pt)
            n = len(clusters[best_i])
            centroids[best_i] = (
                sum(p[0] for p in clusters[best_i]) / n,
                sum(p[1] for p in clusters[best_i]) / n,
            )
            return best_i
        clusters.append([pt])
        centroids.append(pt)
        return len(centroids) - 1

    prelim: list[tuple[int, int, list[tuple[float, float]]]] = []
    for pl in polylines:
        u = assign_cluster(pl[0])
        v = assign_cluster(pl[-1])
        prelim.append((u, v, pl))

    # Snap polyline endpoints onto cluster centroids & drop tiny self-loops / duplicates
    raw_edges: list[tuple[int, int, list[tuple[float, float]]]] = []
    for u, v, pl in prelim:
        pts = list(pl)
        pts[0] = centroids[u]
        pts[-1] = centroids[v]
        pts = dedupe_consecutive(pts, min_gap_m=0.05)
        if len(pts) < 2:
            continue
        ln = polyline_length(pts)
        if u == v and ln < max(2.5, stitch_tol_m * 2.0):
            continue
        if ln < 0.5:
            continue
        # Deduplicate overlapping parallel edges between identical endpoints
        is_dup = False
        mid = interpolate_along(pts, cumulative_lengths(pts), ln * 0.5)
        for eu, ev, epts in raw_edges:
            if (eu == u and ev == v) or (eu == v and ev == u):
                eln = polyline_length(epts)
                if abs(eln - ln) < 1.5:
                    d_mid, _, _, _ = project_point_to_polyline(mid, epts)
                    if d_mid < 0.8:
                        is_dup = True
                        break
        if not is_dup:
            raw_edges.append((u, v, pts))

    # Contract compatible degree-2 chains into continuous corridor edges
    # Build incidence map
    inc: dict[int, list[int]] = {i: [] for i in range(len(centroids))}
    for eid, (u, v, _) in enumerate(raw_edges):
        inc[u].append(eid)
        inc[v].append(eid)

    def can_contract(node_id: int) -> bool:
        eids = inc[node_id]
        if len(eids) != 2 or eids[0] == eids[1]:
            return False
        e0, e1 = raw_edges[eids[0]], raw_edges[eids[1]]
        # Direction arriving into node_id along e0, and leaving node_id along e1
        p0 = e0[2] if e0[1] == node_id else list(reversed(e0[2]))
        p1 = e1[2] if e1[0] == node_id else list(reversed(e1[2]))
        c0, c1 = cumulative_lengths(p0), cumulative_lengths(p1)
        t0 = polyline_tangent_at(p0, c0, c0[-1], window_m=min(6.0, max(1.0, c0[-1])))
        t1 = polyline_tangent_at(p1, c1, 0.0, window_m=min(6.0, max(1.0, c1[-1])))
        return angle_deg(t0, t1) <= contract_turn_deg

    contractable = {i for i in range(len(centroids)) if can_contract(i)}
    used_edge = [False] * len(raw_edges)
    contracted_edges: list[tuple[int, int, list[tuple[float, float]]]] = []

    def walk_chain(start_node: int, first_eid: int) -> tuple[int, int, list[tuple[float, float]]]:
        cur_node = start_node
        cur_eid = first_eid
        pts: list[tuple[float, float]] = []
        while True:
            used_edge[cur_eid] = True
            u, v, epts = raw_edges[cur_eid]
            if u == cur_node:
                seg = epts
                nxt_node = v
            else:
                seg = list(reversed(epts))
                nxt_node = u
            if not pts:
                pts.extend(seg)
            else:
                pts.extend(seg[1:])
            cur_node = nxt_node
            if cur_node not in contractable or cur_node == start_node:
                break
            eids = inc[cur_node]
            nxt_eid = eids[1] if eids[0] == cur_eid else eids[0]
            if used_edge[nxt_eid]:
                break
            cur_eid = nxt_eid
        return start_node, cur_node, pts

    # Start from all non-contractable nodes first
    for nid in range(len(centroids)):
        if nid in contractable:
            continue
        for eid in inc[nid]:
            if not used_edge[eid]:
                contracted_edges.append(walk_chain(nid, eid))

    # Any pure cycle of contractable nodes
    for eid in range(len(raw_edges)):
        if not used_edge[eid]:
            u = raw_edges[eid][0]
            contracted_edges.append(walk_chain(u, eid))

    # Remap surviving nodes and apply edge-level Douglas-Peucker simplification
    node_remap: dict[int, int] = {}
    final_nodes: list[tuple[float, float]] = []

    def remap(old_id: int) -> int:
        if old_id not in node_remap:
            node_remap[old_id] = len(final_nodes)
            final_nodes.append(centroids[old_id])
        return node_remap[old_id]

    final_edges: list[GraphEdge] = []
    for u_old, v_old, pts in contracted_edges:
        u_new = remap(u_old)
        v_new = remap(v_old)
        simp = douglas_peucker(pts, simplify_tol_m) if simplify_tol_m > 0.0 else list(pts)
        simp[0] = final_nodes[u_new]
        simp[-1] = final_nodes[v_new]
        simp = dedupe_consecutive(simp, min_gap_m=0.05)
        if len(simp) >= 2 and polyline_length(simp) >= 0.5:
            final_edges.append(_make_graph_edge(len(final_edges), u_new, v_new, simp))

    return RailCLGraph(final_nodes, final_edges)


# --- Viterbi Map-Matching & Continuous Path Reconstruction --------------------

@dataclasses.dataclass(frozen=True)
class ProbeCandidate:
    edge_id: int  # -1 for fallback original point
    direction: int  # +1 or -1 (0 for fallback)
    along_m: float  # distance along directed edge from its start
    foot_xy: tuple[float, float]
    offset_m: float
    angle_diff_deg: float
    emission_cost: float


def _probe_original_polyline(
    orig_xy: list[tuple[float, float]], probe_step_m: float = 15.0
) -> list[tuple[float, tuple[float, float], tuple[float, float]]]:
    """Return dense directional probes [(along_s, xy, unit_tangent), ...] including all vertices."""
    cum = cumulative_lengths(orig_xy)
    total = cum[-1]
    if total <= 1e-6:
        return [(0.0, orig_xy[0], (1.0, 0.0))]
    probe_s: list[float] = [0.0]
    for i in range(len(orig_xy) - 1):
        s0, s1 = cum[i], cum[i + 1]
        seg_len = s1 - s0
        if seg_len <= 1e-4:
            continue
        steps = max(1, int(math.ceil(seg_len / probe_step_m)))
        for k in range(1, steps + 1):
            s = s0 + seg_len * (k / steps)
            if s - probe_s[-1] >= 0.5 or (i == len(orig_xy) - 2 and k == steps):
                probe_s.append(s)
    if probe_s[-1] < total - 1e-4:
        probe_s.append(total)
    else:
        probe_s[-1] = total

    probes: list[tuple[float, tuple[float, float], tuple[float, float]]] = []
    tan_win = min(10.0, max(3.0, probe_step_m * 0.6))
    for s in probe_s:
        xy = interpolate_along(orig_xy, cum, s)
        tan = polyline_tangent_at(orig_xy, cum, s, window_m=tan_win)
        probes.append((s, xy, tan))
    return probes


def _candidates_for_probe(
    pt: tuple[float, float],
    probe_tan: tuple[float, float],
    graph: RailCLGraph,
    max_offset_m: float,
    max_angle_deg: float,
    fallback_emission_cost: float | None = None,
) -> list[ProbeCandidate]:
    """Generate angle-compatible directed-edge projection candidates within max_offset_m."""
    px, py = pt
    cands: list[ProbeCandidate] = []
    for e in graph.edges:
        x0, y0, x1, y1 = e.bbox
        if px < x0 - max_offset_m or px > x1 + max_offset_m or py < y0 - max_offset_m or py > y1 + max_offset_m:
            continue
        # Evaluate every sub-segment to handle curved/looping edges cleanly
        best_by_dir: dict[int, ProbeCandidate] = {}
        for i in range(len(e.pts) - 1):
            ax, ay = e.pts[i]
            bx, by = e.pts[i + 1]
            seg_len = e.cum[i + 1] - e.cum[i]
            if seg_len <= 1e-9:
                continue
            d, t, fx, fy = project_point_to_segment(px, py, ax, ay, bx, by)
            if d > max_offset_m:
                continue
            seg_tan = ((bx - ax) / seg_len, (by - ay) / seg_len)
            s_fwd = e.cum[i] + t * seg_len
            for direction in (1, -1):
                dtan = seg_tan if direction == 1 else (-seg_tan[0], -seg_tan[1])
                ang = angle_deg(probe_tan, dtan)
                if ang > max_angle_deg:
                    continue
                along = s_fwd if direction == 1 else (e.length - s_fwd)
                # Penalize lateral offset + angular deviation
                ang_pen = 3.0 * max(0.0, ang - 12.0) / 30.0
                cost = d + ang_pen
                prev = best_by_dir.get(direction)
                if prev is None or cost < prev.emission_cost:
                    best_by_dir[direction] = ProbeCandidate(
                        edge_id=e.edge_id,
                        direction=direction,
                        along_m=along,
                        foot_xy=(fx, fy),
                        offset_m=d,
                        angle_diff_deg=ang,
                        emission_cost=cost,
                    )
        cands.extend(best_by_dir.values())

    cands.sort(key=lambda c: c.emission_cost)
    # Keep top 8 graph candidates + fallback original state
    cands = cands[:8]
    cands.append(
        ProbeCandidate(
            edge_id=-1,
            direction=0,
            along_m=0.0,
            foot_xy=pt,
            offset_m=0.0,
            angle_diff_deg=0.0,
            emission_cost=(max_offset_m + 60.0) if fallback_emission_cost is None else fallback_emission_cost,
        )
    )
    return cands


def snap_polyline_to_graph(
    orig_xy: list[tuple[float, float]],
    graph: RailCLGraph,
    *,
    max_offset_m: float = 8.0,
    probe_step_m: float = 15.0,
    max_angle_deg: float = 75.0,
    max_node_turn_deg: float = 130.0,
    fallback_emission_cost: float | None = None,
) -> tuple[list[tuple[float, float]], dict[str, Any]]:
    """Map-match `orig_xy` continuously onto `graph` and reconstruct exact centerline path."""
    if len(orig_xy) < 2 or not graph.edges:
        return list(orig_xy), {"matched_probes": 0, "total_probes": len(orig_xy), "fallback_probes": len(orig_xy)}

    probes = _probe_original_polyline(orig_xy, probe_step_m=probe_step_m)
    all_cands = [
        _candidates_for_probe(
            xy,
            tan,
            graph,
            max_offset_m=max_offset_m,
            max_angle_deg=max_angle_deg,
            fallback_emission_cost=fallback_emission_cost,
        )
        for _, xy, tan in probes
    ]

    # Viterbi DP
    n = len(probes)
    dp: list[list[float]] = [[float("inf")] * len(all_cands[i]) for i in range(n)]
    parent: list[list[int]] = [[-1] * len(all_cands[i]) for i in range(n)]
    bridge_path: dict[tuple[int, int, int], list[tuple[int, int]]] = {}

    for j, c in enumerate(all_cands[0]):
        dp[0][j] = c.emission_cost

    for i in range(1, n):
        ds_orig = probes[i][0] - probes[i - 1][0]
        max_graph_step = max(2.6 * ds_orig + 35.0, 55.0)
        prev_cands = all_cands[i - 1]
        cur_cands = all_cands[i]

        for j, cur in enumerate(cur_cands):
            best_total = float("inf")
            best_p = -1
            best_mid: list[tuple[int, int]] | None = None

            for p_idx, prev in enumerate(prev_cands):
                prev_cost = dp[i - 1][p_idx]
                if prev_cost >= 1e15:
                    continue

                if prev.edge_id == -1 or cur.edge_id == -1:
                    eucl = math.hypot(cur.foot_xy[0] - prev.foot_xy[0], cur.foot_xy[1] - prev.foot_xy[1])
                    trans = abs(eucl - ds_orig) + 8.0
                    cand_mid: list[tuple[int, int]] | None = None
                elif prev.edge_id == cur.edge_id and prev.direction == cur.direction:
                    delta = cur.along_m - prev.along_m
                    edge = graph.edges[cur.edge_id]
                    if delta < -2.0 and edge.u == edge.v:
                        # A ring GSI draws as one edge from a node back to
                        # itself: go on round past that node.
                        wrap = edge.length - prev.along_m + cur.along_m
                        if wrap > max_graph_step:
                            continue
                        trans = abs(wrap - ds_orig)
                        cand_mid = []
                    elif delta < -2.0 or delta > max_graph_step:
                        continue
                    else:
                        back_pen = 6.0 * abs(delta) if delta < 0.0 else 0.0
                        trans = abs(max(0.0, delta) - ds_orig) + back_pen
                        cand_mid = []
                else:
                    rem_prev = graph.edges[prev.edge_id].length - prev.along_m
                    rem_budget = max_graph_step - rem_prev - cur.along_m
                    if rem_budget < -1e-6:
                        continue
                    sp = graph.shortest_directed_path(
                        prev.edge_id,
                        prev.direction,
                        cur.edge_id,
                        cur.direction,
                        max_dist_m=max(0.0, rem_budget),
                        max_turn_deg=max_node_turn_deg,
                    )
                    if sp is None:
                        continue
                    mid_len, mid_edges, total_turn = sp
                    graph_dist = rem_prev + mid_len + cur.along_m
                    trans = abs(graph_dist - ds_orig) + 0.04 * total_turn
                    cand_mid = mid_edges

                total_cost = prev_cost + trans + cur.emission_cost
                if total_cost < best_total:
                    best_total = total_cost
                    best_p = p_idx
                    best_mid = cand_mid

            # Graceful rescue if every graph edge was unreachable across a small real gap
            if best_p == -1:
                for p_idx, prev in enumerate(prev_cands):
                    prev_cost = dp[i - 1][p_idx]
                    if prev_cost >= 1e15:
                        continue
                    eucl = math.hypot(cur.foot_xy[0] - prev.foot_xy[0], cur.foot_xy[1] - prev.foot_xy[1])
                    total_cost = prev_cost + abs(eucl - ds_orig) + 45.0 + cur.emission_cost
                    if total_cost < best_total:
                        best_total = total_cost
                        best_p = p_idx
                        best_mid = None

            dp[i][j] = best_total
            parent[i][j] = best_p
            if best_mid is not None:
                bridge_path[(i, best_p, j)] = best_mid

    # Backtrack best sequence
    best_last = min(range(len(all_cands[-1])), key=lambda j: dp[-1][j])
    chosen_idx = [0] * n
    chosen_idx[-1] = best_last
    for i in range(n - 1, 0, -1):
        chosen_idx[i - 1] = parent[i][chosen_idx[i]]

    chosen = [all_cands[i][chosen_idx[i]] for i in range(n)]

    # Reconstruct continuous forward path along exact GSI graph edges.
    # Coalesce consecutive probes on the same directed edge into a single
    # (start_s, end_s) span so straight segments keep only true graph vertices
    # (never inserting redundant per-probe vertices) and co-linear lines share
    # bit-identical vertices along every shared edge.
    out_pts: list[tuple[float, float]] = [chosen[0].foot_xy]
    cur_edge_id = chosen[0].edge_id
    cur_dir = chosen[0].direction
    cur_span_start = chosen[0].along_m
    cur_span_end = chosen[0].along_m
    gap_jumps = 0

    def flush_edge_span(end_s: float) -> None:
        if cur_edge_id == -1:
            return
        if end_s > cur_span_start + 1e-4:
            dpts, dcum = graph.directed_pts(cur_edge_id, cur_dir)
            seg = extract_subpolyline(dpts, dcum, cur_span_start, end_s)
            out_pts.extend(seg[1:])

    for i in range(1, n):
        prev = chosen[i - 1]
        cur = chosen[i]
        key = (i, chosen_idx[i - 1], chosen_idx[i])

        if prev.edge_id == -1 or cur.edge_id == -1:
            if prev.edge_id != -1:
                flush_edge_span(cur_span_end)
            out_pts.append(cur.foot_xy)
            cur_edge_id = cur.edge_id
            cur_dir = cur.direction
            cur_span_start = cur.along_m
            cur_span_end = cur.along_m
            continue

        if prev.edge_id == cur.edge_id and prev.direction == cur.direction:
            edge = graph.edges[cur.edge_id]
            if edge.u == edge.v and cur.along_m < prev.along_m - 2.0:
                # Round a single-edge ring past its node (see the Viterbi step).
                flush_edge_span(edge.length)
                cur_span_start = 0.0
                cur_span_end = cur.along_m
                continue
            cur_span_end = max(cur_span_end, cur.along_m)
            continue

        mid = bridge_path.get(key)
        if mid is not None:
            # Finish previous directed edge cleanly to its end node
            flush_edge_span(graph.edges[cur_edge_id].length)
            # Emit intermediate graph edges
            for mid_eid, mid_dir in mid:
                m_pts, _ = graph.directed_pts(mid_eid, mid_dir)
                out_pts.extend(m_pts[1:])
            # Start tracking the new directed edge from its start node (0.0)
            cur_edge_id = cur.edge_id
            cur_dir = cur.direction
            cur_span_start = 0.0
            cur_span_end = cur.along_m
        else:
            flush_edge_span(cur_span_end)
            gap_jumps += 1
            out_pts.append(cur.foot_xy)
            cur_edge_id = cur.edge_id
            cur_dir = cur.direction
            cur_span_start = cur.along_m
            cur_span_end = cur.along_m

    if cur_edge_id != -1:
        flush_edge_span(cur_span_end)

    out_pts = dedupe_consecutive(out_pts, min_gap_m=0.08)
    matched = sum(1 for c in chosen if c.edge_id != -1)
    stats = {
        "total_probes": n,
        "matched_probes": matched,
        "fallback_probes": n - matched,
        "gap_jumps": gap_jumps,
    }
    return out_pts, stats


# --- Closed Rings ---------------------------------------------------------------

RING_CLOSE_SNAP_M = 0.5


def close_ring(pts: list[tuple[float, float]], snap_m: float = RING_CLOSE_SNAP_M) -> list[tuple[float, float]]:
    """Close a snapped ring exactly on its first point.

    The ring's two ends come from the same original point, so they normally
    land on the same foot; an end within `snap_m` of the start is moved onto
    it, a farther one is joined to it, and a vertex left a few centimetres
    short of the closing point is dropped."""
    if len(pts) < 3:
        return list(pts)
    out = list(pts)
    first = out[0]
    if math.hypot(out[-1][0] - first[0], out[-1][1] - first[1]) <= snap_m:
        out[-1] = first
    else:
        out.append(first)
    while len(out) > 3 and math.hypot(out[-2][0] - first[0], out[-2][1] - first[1]) < 0.08:
        out.pop(-2)
    return out


def ring_span(
    pts: list[tuple[float, float]], cum: list[float], s_from: float, s_to: float
) -> list[tuple[float, float]]:
    """The stretch of a closed ring from `s_from` forward through its closing
    point to `s_to` (`s_to < s_from`), following the track round."""
    total = cum[-1]
    tail = extract_subpolyline(pts, cum, s_from, total)
    head = extract_subpolyline(pts, cum, 0.0, s_to)
    out = list(tail)
    for p in head:
        if math.hypot(p[0] - out[-1][0], p[1] - out[-1][1]) > 1e-4:
            out.append(p)
    return out


def ring_intervals(
    s0: float, s1: float, total: float, loop: bool, own_length_m: float | None = None
) -> list[tuple[float, float]]:
    """The along-track pieces `[a, b]` a span between `s0` and `s1` covers.

    On an open line that is `[min, max]`. On a closed ring the span may
    instead run round the closing point: it does when the way round is nearer
    the span's own length (or, without one, shorter than the way inside),
    and then it is the two pieces `[max, total]` and `[0, min]`."""
    lo, hi = min(s0, s1), max(s0, s1)
    if not loop or total <= 0.0:
        return [(lo, hi)]
    inside = hi - lo
    around = total - inside
    if own_length_m is None:
        wraps = around < inside
    else:
        wraps = abs(around - own_length_m) < abs(inside - own_length_m)
    if not wraps:
        return [(lo, hi)]
    return [(a, b) for a, b in ((hi, total), (0.0, lo)) if b - a > 1e-6]


# --- Station Projection & Monotonic Distance Recomputation --------------------

def clean_micro_segments(
    pts: list[tuple[float, float]],
    station_vertex_idx: dict[int, int],
    min_segment_m: float,
) -> tuple[list[tuple[float, float]], dict[int, int]]:
    """Collapse sub-`min_segment_m` tile-seam jogs and near-station micro-segments
    on high-speed corridors so synthetic MVT kinks never trigger curve speed penalties,
    while preserving every station coordinate and both polyline endpoints verbatim."""
    if min_segment_m <= 0.0 or len(pts) < 3:
        return pts, station_vertex_idx
    out = list(pts)
    st_map = dict(station_vertex_idx)
    while len(out) >= 3:
        pinned = {0, len(out) - 1} | set(st_map.values())
        best_i = -1
        best_d = min_segment_m
        for i in range(len(out) - 1):
            if i in pinned and (i + 1) in pinned:
                continue
            d = math.hypot(out[i + 1][0] - out[i][0], out[i + 1][1] - out[i][1])
            if d < best_d:
                best_d = d
                best_i = i
        if best_i < 0:
            break
        i = best_i
        if i in pinned:
            drop = i + 1
        elif (i + 1) in pinned:
            drop = i
        else:
            # Collapse both ends of a non-station short seam edge into their midpoint.
            out[i] = ((out[i][0] + out[i + 1][0]) * 0.5, (out[i][1] + out[i + 1][1]) * 0.5)
            drop = i + 1
        out.pop(drop)
        for st_idx, v_idx in list(st_map.items()):
            if v_idx > drop:
                st_map[st_idx] = v_idx - 1
    return out, st_map


def project_stations_and_insert_vertices(
    snapped_xy: list[tuple[float, float]],
    orig_stations: list[dict[str, Any]],
    lat0: float,
    lon0: float,
    max_offset_m: float,
    min_segment_m: float = 0.0,
    *,
    loop: bool = False,
    loop_len_km: float | None = None,
) -> tuple[list[list[float]], list[dict[str, Any]], dict[str, Any]]:
    """Orthogonally project stations onto `snapped_xy`, insert them as exact vertices,
    and recompute strictly monotonic `d` (km, 4 dp).

    Stations are never pulled longitudinally to distant stops: each intermediate
    station searches only within a local along-track window around its original
    cumulative distance.

    With `loop`, `snapped_xy` is a closed ring (`snapped_xy[0] == snapped_xy[-1]`)
    and `loop_len_km` the original way round: only the first station sits on
    the closing point, the last station is projected like any other onto the
    final stretch before the ring returns, the returned shape stays exactly
    closed, and `st_stats["loop_len_km"]` is the new way round.
    """
    if loop:
        if len(snapped_xy) < 3 or snapped_xy[0] != snapped_xy[-1]:
            raise ValueError("a ring's snapped shape must end exactly where it began")
        if loop_len_km is None:
            raise ValueError("a ring needs its original loopLen")
    cum = cumulative_lengths(snapped_xy)
    total_len = cum[-1]
    n_st = len(orig_stations)
    if n_st == 0:
        shape_ll = [
            [round(la, 6), round(lo, 6)]
            for la, lo in (oq.local_to_latlon(x, y, lat0, lon0) for x, y in snapped_xy)
        ]
        return shape_ll, [], {"station_shifts_m": [], "max_station_shift_m": 0.0}

    if loop:
        orig_total_m = float(loop_len_km) * 1000.0
    else:
        orig_total_m = float(orig_stations[-1]["d"]) * 1000.0 if n_st > 1 else total_len
    scale = (total_len / orig_total_m) if orig_total_m > 1.0 else 1.0
    # Stretches still to come after station `idx` before the line's end: on a
    # ring the last station has one more, back to the first.
    after = 1 if loop else 0
    window_m = max(45.0, max_offset_m * 3.0)

    projected_s: list[float] = []
    projected_xy: list[tuple[float, float]] = []
    shifts_m: list[float] = []

    for idx, st in enumerate(orig_stations):
        st_xy = oq.latlon_to_local(float(st["lat"]), float(st["lon"]), lat0, lon0)
        if idx == 0:
            s_val = 0.0
            foot = snapped_xy[0]
            shift = math.hypot(st_xy[0] - foot[0], st_xy[1] - foot[1])
        elif idx == n_st - 1 and not loop:
            s_val = total_len
            foot = snapped_xy[-1]
            shift = math.hypot(st_xy[0] - foot[0], st_xy[1] - foot[1])
        else:
            next_d = float(orig_stations[idx + 1]["d"]) if idx + 1 < n_st else float(loop_len_km)
            prev_gap_m = max(10.0, (float(st["d"]) - float(orig_stations[idx - 1]["d"])) * 1000.0)
            next_gap_m = max(10.0, (next_d - float(st["d"])) * 1000.0)
            expected_s = projected_s[-1] + prev_gap_m * scale
            local_win = max(
                window_m,
                min(0.4 * min(prev_gap_m, next_gap_m), max(250.0, prev_gap_m * 0.08)),
            )
            lo_s = max(projected_s[-1] + 1.0, expected_s - local_win)
            hi_s = min(total_len - 1.0 * (n_st - 1 - idx + after), expected_s + local_win)
            if hi_s <= lo_s:
                lo_s = projected_s[-1] + 0.5
                hi_s = total_len - 0.5 * (n_st - 1 - idx + after)
            d_m, s_val, foot, _ = project_point_to_polyline(st_xy, snapped_xy, cum, min_s=lo_s, max_s=hi_s)
            shift = d_m
        projected_s.append(s_val)
        projected_xy.append(foot)
        shifts_m.append(shift)

    # Insert all projected station coordinates into the polyline in along-track order
    # preserving exact vertex alignment (every station is an exact vertex of `shape`).
    events: list[tuple[float, int, tuple[float, float]]] = []
    for i, p in enumerate(snapped_xy):
        events.append((cum[i], -1, p))
    for st_idx, (s_val, foot) in enumerate(zip(projected_s, projected_xy)):
        events.append((s_val, st_idx, foot))
    events.sort(key=lambda item: (item[0], 0 if item[1] >= 0 else 1))

    merged_xy: list[tuple[float, float]] = []
    station_vertex_idx: dict[int, int] = {}
    for s_val, st_idx, pt in events:
        if st_idx >= 0:
            if merged_xy and math.hypot(pt[0] - merged_xy[-1][0], pt[1] - merged_xy[-1][1]) < 0.15:
                # Replace near-coincident non-station vertex with exact station point
                if (len(merged_xy) - 1) not in station_vertex_idx.values():
                    merged_xy[-1] = pt
                    station_vertex_idx[st_idx] = len(merged_xy) - 1
                else:
                    merged_xy.append(pt)
                    station_vertex_idx[st_idx] = len(merged_xy) - 1
            else:
                merged_xy.append(pt)
                station_vertex_idx[st_idx] = len(merged_xy) - 1
        else:
            if not merged_xy:
                merged_xy.append(pt)
            else:
                if math.hypot(pt[0] - merged_xy[-1][0], pt[1] - merged_xy[-1][1]) >= 0.15:
                    merged_xy.append(pt)

    if loop:
        # The closing vertex can be swallowed by a vertex a few centimetres
        # before it; the ring ends exactly on its first point again.
        first = merged_xy[0]
        last_i = len(merged_xy) - 1
        if merged_xy[-1] != first:
            if (
                math.hypot(merged_xy[-1][0] - first[0], merged_xy[-1][1] - first[1]) < 0.15
                and last_i not in station_vertex_idx.values()
            ):
                merged_xy[-1] = first
            else:
                merged_xy.append(first)

    if min_segment_m > 0.0:
        merged_xy, station_vertex_idx = clean_micro_segments(merged_xy, station_vertex_idx, min_segment_m)

    # Convert merged vertices to 6-decimal rounded WGS84 [lat, lon]
    shape_latlon: list[list[float]] = []
    for x, y in merged_xy:
        la, lo = oq.local_to_latlon(x, y, lat0, lon0)
        shape_latlon.append([round(la, 6), round(lo, 6)])

    # Recompute cumulative haversine distance from the rounded shape (identical to build_fukuoka_rail.py)
    along_m = [0.0]
    for a, b in zip(shape_latlon, shape_latlon[1:]):
        along_m.append(along_m[-1] + haversine_m(a[0], a[1], b[0], b[1]))

    new_stations: list[dict[str, Any]] = []
    for idx, st in enumerate(orig_stations):
        v_idx = station_vertex_idx[idx]
        lat_r, lon_r = shape_latlon[v_idx]
        d_km = 0.0 if idx == 0 else round(along_m[v_idx] / 1000.0, 4)
        if idx > 0 and d_km <= new_stations[-1]["d"]:
            d_km = round(new_stations[-1]["d"] + 0.0001, 4)
        new_st = dict(st)
        new_st["lat"] = lat_r
        new_st["lon"] = lon_r
        new_st["d"] = d_km
        new_stations.append(new_st)

    st_stats = {
        "station_shifts_m": [round(s, 2) for s in shifts_m],
        "median_station_shift_m": round(statistics.median(shifts_m), 2) if shifts_m else 0.0,
        "max_station_shift_m": round(max(shifts_m), 2) if shifts_m else 0.0,
        "orig_total_km": round(float(orig_stations[-1]["d"]), 4) if n_st else 0.0,
        "new_total_km": new_stations[-1]["d"] if new_stations else 0.0,
    }
    if loop:
        if shape_latlon[0] != shape_latlon[-1]:
            raise ValueError("a ring's shape no longer ends where it began")
        new_loop_km = round(along_m[-1] / 1000.0, 4)
        if new_stations and new_stations[-1]["d"] >= new_loop_km:
            raise ValueError("a ring's last station reached its first")
        st_stats["loop"] = True
        st_stats["orig_total_km"] = round(float(loop_len_km), 4)
        st_stats["new_total_km"] = new_loop_km
        st_stats["loop_len_km"] = new_loop_km
    return shape_latlon, new_stations, st_stats


def apply_lateral_offsets(
    pts_xy: list[tuple[float, float]],
    line_id: str,
    rules: tuple[LateralOffsetRule, ...],
    lat0: float,
    lon0: float,
) -> list[tuple[float, float]]:
    """Shift vertices matched by any ``LateralOffsetRule`` along the local normal."""
    matching = [r for r in rules if r.line_id == line_id]
    if not matching or len(pts_xy) < 2:
        return pts_xy
    out = list(pts_xy)
    for i, (x, y) in enumerate(pts_xy):
        la, lo = oq.local_to_latlon(x, y, lat0, lon0)
        rule = next(
            (r for r in matching if r.min_lat <= la <= r.max_lat and r.min_lon <= lo <= r.max_lon),
            None,
        )
        if rule is None:
            continue
        a = pts_xy[max(0, i - 1)]
        b = pts_xy[min(len(pts_xy) - 1, i + 1)]
        tang = unit_vec(b[0] - a[0], b[1] - a[1])
        if tang is None:
            continue
        nx, ny = -tang[1], tang[0]  # left normal
        if rule.side == "right":
            nx, ny = -nx, -ny
        elif rule.side == "south" and ny > 0:
            nx, ny = -nx, -ny
        elif rule.side == "north" and ny < 0:
            nx, ny = -nx, -ny
        elif rule.side == "east" and nx < 0:
            nx, ny = -nx, -ny
        elif rule.side == "west" and nx > 0:
            nx, ny = -nx, -ny
        out[i] = (x + rule.offset_m * nx, y + rule.offset_m * ny)
    return out


def apply_start_anchor_lock(
    orig_xy: list[tuple[float, float]],
    snapped_xy: list[tuple[float, float]],
    lock_start_m: float,
    blend_start_m: float,
) -> list[tuple[float, float]]:
    """Lock the opening `0..lock_start_m` prefix to `orig_xy` and smoothly cosine-blend
    onto `snapped_xy` across the following `blend_start_m` metres (C1-continuous)."""
    if lock_start_m <= 0.0 or len(orig_xy) < 2 or len(snapped_xy) < 2:
        return snapped_xy
    orig_cum = cumulative_lengths(orig_xy)
    snap_cum = cumulative_lengths(snapped_xy)
    orig_total = orig_cum[-1]
    snap_total = snap_cum[-1]
    if orig_total <= lock_start_m + 1.0 or snap_total <= lock_start_m + 1.0:
        return snapped_xy

    locked = extract_subpolyline(orig_xy, orig_cum, 0.0, lock_start_m)
    lock_pt = locked[-1]
    _, s_snap_lock, _, _ = project_point_to_polyline(lock_pt, snapped_xy, snap_cum, max_s=min(snap_total, lock_start_m + 80.0))

    blend_len = max(0.0, min(blend_start_m, orig_total - lock_start_m, snap_total - s_snap_lock))
    s_snap_end = min(snap_total, s_snap_lock + blend_len)

    blended: list[tuple[float, float]] = list(locked)
    if blend_len >= 1.0:
        steps = max(6, int(round(blend_len / 20.0)))
        for k in range(1, steps):
            t = k / steps
            w = 0.5 - 0.5 * math.cos(math.pi * t)
            po = interpolate_along(orig_xy, orig_cum, lock_start_m + t * blend_len)
            ps = interpolate_along(snapped_xy, snap_cum, s_snap_lock + t * (s_snap_end - s_snap_lock))
            pt = ((1.0 - w) * po[0] + w * ps[0], (1.0 - w) * po[1] + w * ps[1])
            if math.hypot(pt[0] - blended[-1][0], pt[1] - blended[-1][1]) >= 0.2:
                blended.append(pt)

    suffix = extract_subpolyline(snapped_xy, snap_cum, s_snap_end, snap_total)
    for pt in suffix:
        if math.hypot(pt[0] - blended[-1][0], pt[1] - blended[-1][1]) >= 0.2:
            blended.append(pt)
    return blended


def _merge_along_intervals(intervals: list[tuple[float, float]], gap_m: float = 3.0) -> list[tuple[float, float]]:
    if not intervals:
        return []
    ordered = sorted(intervals)
    merged: list[list[float]] = [[ordered[0][0], ordered[0][1]]]
    for a, b in ordered[1:]:
        if a <= merged[-1][1] + gap_m:
            merged[-1][1] = max(merged[-1][1], b)
        else:
            merged.append([a, b])
    return [(a, b) for a, b in merged]


def _subtract_intervals(
    base: list[tuple[float, float]], covered: list[tuple[float, float]]
) -> list[tuple[float, float]]:
    out: list[tuple[float, float]] = []
    for ga, gb in base:
        pieces = [(ga, gb)]
        for ea, eb in covered:
            nxt: list[tuple[float, float]] = []
            for pa, pb in pieces:
                if eb <= pa or ea >= pb:
                    nxt.append((pa, pb))
                else:
                    if pa < ea:
                        nxt.append((pa, ea))
                    if pb > eb:
                        nxt.append((eb, pb))
            pieces = nxt
        out.extend(pieces)
    return out


GSI_RECOVERED_BRIDGE_NOTE = "Recovered from GSI optimal_bvmap RailCL (橋・高架)"


def recover_missing_bridges_for_line(
    structures: list[dict[str, Any]],
    system_id: str,
    line_id: str,
    shape_latlon: list[list[float]],
    railcl_features: list[ClippedRailFeature],
    lat0: float,
    lon0: float,
    *,
    match_tol_m: float = 3.0,
    max_angle_deg: float = 25.0,
    min_bridge_len_m: float = 20.0,
    seam_gap_m: float = 3.0,
    loop: bool = False,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    """Append missing GSI `橋・高架` bridge spans along a snapped centerline without
    removing or modifying existing `rail_structures.json` entries (preserving benign
    short OSM bridges, manual station viaducts, and tunnels).

    Matches only GSI `橋・高架` sub-segments that lie within `match_tol_m` AND have
    tangent angle <= `max_angle_deg` relative to the snapped centerline, preventing
    parallel viaducts (e.g. Kyushu Shinkansen beside Kagoshima Main Line) or overhead
    crossings from being misattributed to this line.

    With `loop` (a closed ring), spans are measured round the closing point:
    a GSI bridge or an existing structure across it counts on both sides, and
    a recovered bridge across it follows the ring round rather than being
    split in two or drawn across the ring.
    """
    shape_xy = [oq.latlon_to_local(p[0], p[1], lat0, lon0) for p in shape_latlon]
    cum = cumulative_lengths(shape_xy)
    total = cum[-1]
    if total < 1.0:
        return list(structures), {"recovered_count": 0, "recovered_total_m": 0.0, "recovered_spans": []}

    # Project every tangent-compatible GSI 橋・高架 sub-segment lying directly on shape_xy
    gsi_bridge_ivs: list[tuple[float, float]] = []
    for feat in railcl_features:
        if feat.railstate != "橋・高架":
            continue
        pl = feat.xy
        for i in range(len(pl) - 1):
            a, b = pl[i], pl[i + 1]
            slen = math.hypot(b[0] - a[0], b[1] - a[1])
            if slen < 0.2:
                continue
            mid = (0.5 * (a[0] + b[0]), 0.5 * (a[1] + b[1]))
            dm, sm, _, mtan = project_point_to_polyline(mid, shape_xy, cum)
            if dm > match_tol_m:
                continue
            stan = ((b[0] - a[0]) / slen, (b[1] - a[1]) / slen)
            ang = angle_deg(stan, mtan)
            if min(ang, 180.0 - ang) > max_angle_deg:
                continue
            win_lo = max(0.0, sm - slen - 10.0)
            win_hi = min(total, sm + slen + 10.0)
            da, sa, _, _ = project_point_to_polyline(a, shape_xy, cum, min_s=win_lo, max_s=win_hi)
            db, sb, _, _ = project_point_to_polyline(b, shape_xy, cum, min_s=win_lo, max_s=win_hi)
            if loop:
                # Near the closing point the window wraps round to the
                # ring's other end.
                if sm - slen - 10.0 < 0.0 or sm + slen + 10.0 > total:
                    wrap_lo = (sm - slen - 10.0) % total
                    wrap_hi = (sm + slen + 10.0) % total
                    for wlo, whi in ((wrap_lo, total), (0.0, wrap_hi)):
                        da2, sa2, _, _ = project_point_to_polyline(a, shape_xy, cum, min_s=wlo, max_s=whi)
                        db2, sb2, _, _ = project_point_to_polyline(b, shape_xy, cum, min_s=wlo, max_s=whi)
                        if da2 < da - 1e-6:
                            da, sa = da2, sa2
                        if db2 < db - 1e-6:
                            db, sb = db2, sb2
                if da <= match_tol_m and db <= match_tol_m:
                    pieces = ring_intervals(sa, sb, total, True, slen)
                    if sum(y - x for x, y in pieces) >= 0.5:
                        gsi_bridge_ivs.extend(pieces)
                continue
            if da <= match_tol_m and db <= match_tol_m and abs(sb - sa) >= 0.5:
                gsi_bridge_ivs.append((min(sa, sb), max(sa, sb)))

    gsi_merged = _merge_along_intervals(gsi_bridge_ivs, gap_m=seam_gap_m)

    # Collect intervals already covered by existing bridge or tunnel structures on this line
    existing_ivs: list[tuple[float, float]] = []
    for st in structures:
        if st.get("line") != line_id:
            continue
        if st.get("kind") not in ("bridge", "tunnel"):
            continue
        pts_lonlat = st.get("points", [])
        if len(pts_lonlat) < 2:
            continue
        p0 = oq.latlon_to_local(pts_lonlat[0][1], pts_lonlat[0][0], lat0, lon0)
        p1 = oq.latlon_to_local(pts_lonlat[-1][1], pts_lonlat[-1][0], lat0, lon0)
        d0, s0, _, _ = project_point_to_polyline(p0, shape_xy, cum)
        d1, s1, _, _ = project_point_to_polyline(p1, shape_xy, cum)
        if loop:
            own_m = sum(haversine_m(a[1], a[0], b[1], b[0]) for a, b in zip(pts_lonlat, pts_lonlat[1:]))
            pieces = ring_intervals(s0, s1, total, True, own_m)
            if d0 <= 25.0 and d1 <= 25.0 and sum(b - a for a, b in pieces) >= 0.5:
                existing_ivs.extend(pieces)
            continue
        if d0 <= 25.0 and d1 <= 25.0 and abs(s1 - s0) >= 0.5:
            existing_ivs.append((min(s0, s1), max(s0, s1)))
    existing_merged = _merge_along_intervals(existing_ivs, gap_m=2.0)

    uncovered = _subtract_intervals(gsi_merged, existing_merged)
    # On a ring, a span ending at the closing point and one starting there are
    # one bridge across it: (start, end) with start > end runs round.
    spans: list[tuple[float, float]] = list(uncovered)
    if loop and len(spans) >= 2:
        spans.sort()
        head, tail = spans[0], spans[-1]
        if head[0] <= seam_gap_m and tail[1] >= total - seam_gap_m:
            spans = spans[1:-1] + [(tail[0], head[1])]
    out = list(structures)
    recovered_spans: list[dict[str, Any]] = []
    recovered_total = 0.0

    for pa, pb in spans:
        wraps = pa > pb
        span_len = (total - pa + pb) if wraps else (pb - pa)
        if span_len < min_bridge_len_m:
            continue
        sub = ring_span(shape_xy, cum, pa, pb) if wraps else extract_subpolyline(shape_xy, cum, pa, pb)
        sub = douglas_peucker(sub, 0.25)
        if len(sub) < 2:
            continue
        pts_lonlat: list[list[float]] = []
        for x, y in sub:
            la, lo = oq.local_to_latlon(x, y, lat0, lon0)
            pts_lonlat.append([round(lo, 6), round(la, 6)])
        out.append({
            "way": None,
            "system": system_id,
            "kind": "bridge",
            "points": pts_lonlat,
            "note": GSI_RECOVERED_BRIDGE_NOTE,
            "line": line_id,
        })
        recovered_total += span_len
        recovered_spans.append({
            "start_m": round(pa, 1),
            "end_m": round(pb, 1),
            "length_m": round(span_len, 1),
            "start": [pts_lonlat[0][1], pts_lonlat[0][0]],
            "end": [pts_lonlat[-1][1], pts_lonlat[-1][0]],
        })

    return out, {
        "recovered_count": len(recovered_spans),
        "recovered_total_m": round(recovered_total, 1),
        "recovered_spans": recovered_spans,
    }


def snap_structures_for_line(
    structures: list[dict[str, Any]],
    line_id: str,
    shape_latlon: list[list[float]],
    lat0: float,
    lon0: float,
    max_offset_m: float,
    *,
    loop: bool = False,
) -> list[dict[str, Any]]:
    """Orthogonally re-center rail_structures.json points onto the snapped shape.

    With `loop` (a closed ring), a structure whose ends lie either side of the
    ring's closing point follows the ring round that point."""
    shape_xy = [oq.latlon_to_local(p[0], p[1], lat0, lon0) for p in shape_latlon]
    cum = cumulative_lengths(shape_xy)
    total = cum[-1]
    out: list[dict[str, Any]] = []
    reach = max_offset_m + 6.0
    for st in structures:
        if st.get("line") != line_id:
            out.append(st)
            continue
        pts_lonlat = st.get("points", [])
        if len(pts_lonlat) < 2:
            out.append(st)
            continue
        start_xy = oq.latlon_to_local(pts_lonlat[0][1], pts_lonlat[0][0], lat0, lon0)
        end_xy = oq.latlon_to_local(pts_lonlat[-1][1], pts_lonlat[-1][0], lat0, lon0)
        d0, s0, _, _ = project_point_to_polyline(start_xy, shape_xy, cum)
        d1, s1, _, _ = project_point_to_polyline(end_xy, shape_xy, cum)
        own_m = None
        if loop:
            own_m = sum(
                haversine_m(a[1], a[0], b[1], b[0]) for a, b in zip(pts_lonlat, pts_lonlat[1:])
            )
        pieces = ring_intervals(s0, s1, total, loop, own_m)
        covered = sum(b - a for a, b in pieces)
        if d0 <= reach and d1 <= reach and covered >= 1.0:
            if len(pieces) == 1 and pieces[0] == (min(s0, s1), max(s0, s1)):
                sub = extract_subpolyline(shape_xy, cum, min(s0, s1), max(s0, s1))
                if s1 < s0:
                    sub = list(reversed(sub))
            elif s0 > s1:
                # Forward round the closing point: s0 -> end -> start -> s1.
                sub = ring_span(shape_xy, cum, s0, s1)
            else:
                sub = list(reversed(ring_span(shape_xy, cum, s1, s0)))
            sub = douglas_peucker(sub, 0.25)
            new_pts = []
            for x, y in sub:
                la, lo = oq.local_to_latlon(x, y, lat0, lon0)
                new_pts.append([round(lo, 6), round(la, 6)])
            updated = dict(st)
            updated["points"] = new_pts
            out.append(updated)
        else:
            out.append(st)
    return out


# --- Quantitative Verification & QA Metrics -----------------------------------

def _percentile(sorted_vals: list[float], pct: float) -> float:
    if not sorted_vals:
        return 0.0
    idx = min(len(sorted_vals) - 1, int(round((len(sorted_vals) - 1) * pct)))
    return sorted_vals[idx]


def evaluate_line_against_railcl(
    shape_latlon: list[list[float]],
    railcl_polylines_xy: list[list[tuple[float, float]]],
    lat0: float,
    lon0: float,
    sample_step_m: float = 5.0,
    loop: bool = False,
) -> dict[str, Any]:
    """Compute RailCL offset distribution and turn-angle smoothness diagnostics.

    With `loop` and a closed shape, the turn at the closing point counts too."""
    coords_lonlat = [[p[1], p[0]] for p in shape_latlon]
    samples_ll = oq._sample_polyline_latlon(coords_lonlat, sample_step_m)
    samples_xy = [oq.latlon_to_local(la, lo, lat0, lon0) for la, lo in samples_ll]

    # Precompute bboxes for fast lookup
    poly_boxes = []
    for pl in railcl_polylines_xy:
        xs = [p[0] for p in pl]
        ys = [p[1] for p in pl]
        poly_boxes.append((min(xs), min(ys), max(xs), max(ys), pl))

    offsets: list[float] = []
    for x, y in samples_xy:
        best = float("inf")
        for x0, y0, x1, y1, pl in poly_boxes:
            if x < x0 - best or x > x1 + best or y < y0 - best or y > y1 + best:
                continue
            d, _, _, _ = project_point_to_polyline((x, y), pl)
            if d < best:
                best = d
        offsets.append(best)
    offsets.sort()

    # Turn-angle anomaly check on vertices
    verts_xy = [oq.latlon_to_local(p[0], p[1], lat0, lon0) for p in shape_latlon]
    turns: list[float] = []
    for i in range(1, len(verts_xy) - 1):
        u = unit_vec(verts_xy[i][0] - verts_xy[i - 1][0], verts_xy[i][1] - verts_xy[i - 1][1])
        v = unit_vec(verts_xy[i + 1][0] - verts_xy[i][0], verts_xy[i + 1][1] - verts_xy[i][1])
        if u is not None and v is not None:
            turns.append(angle_deg(u, v))
    if loop and len(verts_xy) >= 4 and shape_latlon[0] == shape_latlon[-1]:
        u = unit_vec(verts_xy[-1][0] - verts_xy[-2][0], verts_xy[-1][1] - verts_xy[-2][1])
        v = unit_vec(verts_xy[1][0] - verts_xy[0][0], verts_xy[1][1] - verts_xy[0][1])
        if u is not None and v is not None:
            turns.append(angle_deg(u, v))

    return {
        "vertices": len(shape_latlon),
        "samples": len(offsets),
        "median_m": round(statistics.median(offsets), 3) if offsets else 0.0,
        "p90_m": round(_percentile(offsets, 0.90), 3),
        "p95_m": round(_percentile(offsets, 0.95), 3),
        "max_m": round(offsets[-1], 3) if offsets else 0.0,
        "mean_m": round(statistics.mean(offsets), 3) if offsets else 0.0,
        "gt_1m": sum(1 for d in offsets if d > 1.0),
        "gt_2_5m": sum(1 for d in offsets if d > 2.5),
        "gt_5m": sum(1 for d in offsets if d > 5.0),
        "max_turn_deg": round(max(turns), 1) if turns else 0.0,
        "turns_gt_115": sum(1 for t in turns if t > 115.0),
        "turns_gt_145": sum(1 for t in turns if t > 145.0),
    }


def evaluate_colinear_divergence(
    shape_a_latlon: list[list[float]],
    shape_b_latlon: list[list[float]],
    lat0: float,
    lon0: float,
    corridor_tol_m: float = 10.0,
    sample_step_m: float = 5.0,
) -> dict[str, Any]:
    """Measure lateral separation between two lines on their shared corridor."""
    a_samples_ll = oq._sample_polyline_latlon([[p[1], p[0]] for p in shape_a_latlon], sample_step_m)
    a_xy = [oq.latlon_to_local(la, lo, lat0, lon0) for la, lo in a_samples_ll]
    b_xy = [oq.latlon_to_local(p[0], p[1], lat0, lon0) for p in shape_b_latlon]
    b_cum = cumulative_lengths(b_xy)
    a_cum = cumulative_lengths(a_xy)

    dists: list[float] = []
    for i, pt in enumerate(a_xy):
        d, _, _, btan = project_point_to_polyline(pt, b_xy, b_cum)
        if d > corridor_tol_m:
            continue
        atan = polyline_tangent_at(a_xy, a_cum, a_cum[i], window_m=8.0)
        ang = angle_deg(atan, btan)
        # Only count truly parallel/anti-parallel co-linear segments (not perpendicular crossings)
        if min(ang, 180.0 - ang) <= 25.0:
            dists.append(d)
    dists.sort()
    return {
        "shared_samples": len(dists),
        "median_m": round(statistics.median(dists), 3) if dists else 0.0,
        "p90_m": round(_percentile(dists, 0.90), 3),
        "max_m": round(dists[-1], 3) if dists else 0.0,
        "gt_0_5m": sum(1 for d in dists if d > 0.5),
        "gt_2_5m": sum(1 for d in dists if d > 2.5),
    }


# --- Before / After Comparison SVG Renderer -----------------------------------

def render_comparison_svg(
    center_lat: float,
    center_lon: float,
    radius_m: float,
    title: str,
    reader: Any,
    before_lines: list[dict[str, Any]],
    after_lines: list[dict[str, Any]],
    out_path: Path,
    profile: SystemProfile,
    structures_after: list[dict[str, Any]] | None = None,
    context_shapes: list[list[list[float]]] | None = None,
) -> None:
    """Render a top-down Before(red) / After(green) / GSI RailCL(blue/orange) / RdEdg(gray) QA SVG."""
    size = 1000
    header_h = 46
    footer_h = 68
    pad_top = 14
    plot_size = size - header_h - footer_h - pad_top * 2
    pad_x = (size - plot_size) // 2
    plot_y = header_h + pad_top
    view = max(40.0, float(radius_m))
    scale = plot_size / (2.0 * view)

    def pt(x: float, y: float) -> tuple[float, float]:
        return pad_x + (x + view) * scale, plot_y + (view - y) * scale

    def pts_str(seq: list[tuple[float, float]]) -> str:
        return " ".join(f"{pt(p[0], p[1])[0]:.1f},{pt(p[0], p[1])[1]:.1f}" for p in seq)

    # Load RdEdg and RailCL around spot
    tiles = oq.tiles_for_bbox(center_lat, center_lon, radius_m + 30.0, z=16)
    rdedg_lines: list[list[tuple[float, float]]] = []
    railcl_surface: list[list[tuple[float, float]]] = []
    railcl_bridge: list[list[tuple[float, float]]] = []
    railcl_other: list[list[tuple[float, float]]] = []

    for tz, tx, ty in tiles:
        mvt = reader.get_tile(tz, tx, ty)
        if not mvt:
            continue
        dec = oq.decode_mvt(mvt, layers={"RdEdg", "RailCL"})
        for lname in ("RdEdg", "RailCL"):
            ldata = dec.get(lname)
            if not ldata:
                continue
            ext = float(ldata["extent"])
            for feat in ldata["features"]:
                if feat["type"] != "LineString":
                    continue
                props = feat["properties"]
                state = str(props.get("vt_railstate") or "")
                for line in feat["geometry"]:
                    for clipped in clip_polyline_to_box(line, ext):
                        pts_ll = [oq.tile_pixel_to_latlon(tz, tx, ty, px, py, int(ext)) for px, py in clipped]
                        xy = [oq.latlon_to_local(la, lo, center_lat, center_lon) for la, lo in pts_ll]
                        if not oq._point_in_radius(xy, radius_m + 20.0):
                            continue
                        if lname == "RdEdg":
                            rdedg_lines.append(xy)
                        elif feature_matches_profile(props, profile) or any(
                            _feature_matches_or_local_siding(props, profile, p) for p in (pts_ll[0], pts_ll[-1])
                        ):
                            if state == "橋・高架":
                                railcl_bridge.append(xy)
                            else:
                                railcl_surface.append(xy)
                        else:
                            railcl_other.append(xy)

    esc = oq._xml_escape
    out: list[str] = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {size} {size}" font-family="sans-serif" font-size="12">',
        f'<rect width="{size}" height="{size}" fill="#f8f7f3"/>',
        f'<rect x="0" y="0" width="{size}" height="{header_h}" fill="#ffffff"/>',
        f'<text x="{pad_x}" y="30" font-size="16" font-weight="bold" fill="#0f172a">{esc(title)}</text>',
        f'<defs><clipPath id="clip"><rect x="{pad_x}" y="{plot_y}" width="{plot_size}" height="{plot_size}"/></clipPath></defs>',
        f'<rect x="{pad_x}" y="{plot_y}" width="{plot_size}" height="{plot_size}" fill="#f4f2ec" stroke="#cbd5e1" stroke-width="1"/>',
        '<g clip-path="url(#clip)">',
    ]

    # RdEdg (gray)
    for xy in rdedg_lines:
        out.append(f'<polyline points="{pts_str(xy)}" fill="none" stroke="#94a3b8" stroke-width="1.0" opacity="0.8"/>')

    # Other RailCL (faint slate dashed)
    for xy in railcl_other:
        out.append(f'<polyline points="{pts_str(xy)}" fill="none" stroke="#94a3b8" stroke-width="1.4" stroke-dasharray="4 3" opacity="0.6"/>')

    # Target GSI RailCL surface (blue) & bridge/viaduct (orange)
    for xy in railcl_surface:
        out.append(f'<polyline points="{pts_str(xy)}" fill="none" stroke="#2563eb" stroke-width="5.5" stroke-linecap="round" opacity="0.45"/>')
    for xy in railcl_bridge:
        out.append(f'<polyline points="{pts_str(xy)}" fill="none" stroke="#ea580c" stroke-width="6.0" stroke-linecap="round" opacity="0.50"/>')

    # Context lines (e.g. parallel/connecting Shinkansen in cyan dashed)
    if context_shapes:
        for cshape in context_shapes:
            cxy = [oq.latlon_to_local(p[0], p[1], center_lat, center_lon) for p in cshape]
            if oq._point_in_radius(cxy, radius_m + 30.0):
                out.append(f'<polyline points="{pts_str(cxy)}" fill="none" stroke="#0891b2" stroke-width="2.2" stroke-dasharray="7 3" opacity="0.85"/>')

    # After rail_structures bridges (gold halo for recovered GSI bridges, subtle amber for existing)
    if structures_after:
        for st in structures_after:
            if st.get("kind") != "bridge":
                continue
            sxy = [oq.latlon_to_local(p[1], p[0], center_lat, center_lon) for p in st.get("points", [])]
            if not oq._point_in_radius(sxy, radius_m + 20.0):
                continue
            is_rec = st.get("note") == GSI_RECOVERED_BRIDGE_NOTE
            if is_rec:
                out.append(f'<polyline points="{pts_str(sxy)}" fill="none" stroke="#f59e0b" stroke-width="8.0" stroke-linecap="round" opacity="0.85"/>')
            else:
                out.append(f'<polyline points="{pts_str(sxy)}" fill="none" stroke="#fbbf24" stroke-width="6.5" stroke-linecap="round" opacity="0.35"/>')

    # Before lines (red)
    for line in before_lines:
        xy = [oq.latlon_to_local(p[0], p[1], center_lat, center_lon) for p in line["shape"]]
        out.append(f'<polyline points="{pts_str(xy)}" fill="none" stroke="#dc2626" stroke-width="2.2" stroke-dasharray="6 3" opacity="0.85"/>')

    # After lines (green): crisp emerald base stroke for every line + bright inner highlight for secondary lines
    for line in after_lines:
        xy = [oq.latlon_to_local(p[0], p[1], center_lat, center_lon) for p in line["shape"]]
        out.append(f'<polyline points="{pts_str(xy)}" fill="none" stroke="#16a34a" stroke-width="3.0" stroke-linecap="round" stroke-linejoin="round" opacity="0.95"/>')
    for line in after_lines[1:]:
        xy = [oq.latlon_to_local(p[0], p[1], center_lat, center_lon) for p in line["shape"]]
        out.append(f'<polyline points="{pts_str(xy)}" fill="none" stroke="#bbf7d0" stroke-width="1.1" stroke-linecap="round" stroke-linejoin="round" opacity="0.95"/>')

    # Stations before (red hollow) & after (green filled) + labels
    labeled: set[str] = set()
    for line in before_lines:
        for st in line["stations"]:
            x, y = oq.latlon_to_local(st["lat"], st["lon"], center_lat, center_lon)
            if abs(x) <= view and abs(y) <= view:
                sx, sy = pt(x, y)
                out.append(f'<circle cx="{sx:.1f}" cy="{sy:.1f}" r="4.5" fill="none" stroke="#dc2626" stroke-width="1.6"/>')
    for line in after_lines:
        for st in line["stations"]:
            x, y = oq.latlon_to_local(st["lat"], st["lon"], center_lat, center_lon)
            if abs(x) <= view and abs(y) <= view:
                sx, sy = pt(x, y)
                out.append(f'<circle cx="{sx:.1f}" cy="{sy:.1f}" r="3.6" fill="#15803d" stroke="#ffffff" stroke-width="1.0"/>')
                name = st["name"]
                if name not in labeled:
                    labeled.add(name)
                    out.append(f'<text x="{sx + 7:.1f}" y="{sy - 6:.1f}" font-size="11" font-weight="bold" fill="#0f172a" stroke="#ffffff" stroke-width="3" paint-order="stroke">{esc(name)}</text>')

    out.append("</g>")

    # North arrow
    nx, ny = pad_x + plot_size - 34, plot_y + 26
    out.append(f'<rect x="{nx - 6}" y="{ny - 18}" width="32" height="24" rx="4" fill="#ffffff" fill-opacity="0.88"/>')
    out.append(f'<text x="{nx}" y="{ny}" font-size="16" font-weight="bold" fill="#0f172a">N↑</text>')

    # Adaptive scale bar
    bar_y = plot_y + plot_size + 18
    if view >= 500.0:
        bar_m = 100.0
    elif view >= 300.0:
        bar_m = 50.0
    elif view >= 160.0:
        bar_m = 20.0
    else:
        bar_m = 10.0
    bar_px = bar_m * scale
    out.append(f'<line x1="{pad_x}" y1="{bar_y}" x2="{pad_x + bar_px:.1f}" y2="{bar_y}" stroke="#0f172a" stroke-width="2.5"/>')
    out.append(f'<line x1="{pad_x}" y1="{bar_y - 4}" x2="{pad_x}" y2="{bar_y + 4}" stroke="#0f172a" stroke-width="1.5"/>')
    out.append(f'<line x1="{pad_x + bar_px:.1f}" y1="{bar_y - 4}" x2="{pad_x + bar_px:.1f}" y2="{bar_y + 4}" stroke="#0f172a" stroke-width="1.5"/>')
    out.append(f'<text x="{pad_x + bar_px + 8:.1f}" y="{bar_y + 4}" fill="#0f172a" font-weight="bold">{int(bar_m)} m</text>')

    # Legend & credit
    ly = bar_y + 24
    legend = [
        ("#dc2626", "4 2", "Before (OSM)"),
        ("#16a34a", "", "After (中心線)"),
        ("#2563eb", "", "GSI RailCL"),
        ("#ea580c", "", "GSI 橋・高架"),
        ("#f59e0b", "", "補齊橋梁"),
    ]
    lx = pad_x
    for col, dash, lbl in legend:
        da = f' stroke-dasharray="{dash}"' if dash else ""
        out.append(f'<line x1="{lx}" y1="{ly - 4}" x2="{lx + 18}" y2="{ly - 4}" stroke="{col}" stroke-width="3.2"{da}/>')
        out.append(f'<text x="{lx + 24}" y="{ly}" fill="#1e293b" font-size="11">{esc(lbl)}</text>')
        lx += 165
    out.append(f'<text x="{pad_x}" y="{ly + 20}" fill="#64748b" font-size="10">{esc(GSI_CREDIT)}</text>')
    out.append("</svg>\n")

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("\n".join(out), encoding="utf-8")


# --- File Sync Helpers ---------------------------------------------------------

def _write_compact_json(path: Path, obj: Any) -> None:
    path.write_text(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")


def _append_gsi_note(text: str) -> str:
    if "国土地理院最適化ベクトルタイル" in text:
        return text
    return text.rstrip() + GSI_NOTE_SUFFIX


def calibrate_system(
    profile: SystemProfile,
    *,
    staged_root: Path,
    mappack_dir: Path,
    reader: Any,
    dry_run: bool = False,
    svg_dir: Path | None = None,
    max_offset_override: float | None = None,
    line_ids: set[str] | None = None,
) -> dict[str, Any]:
    """Calibrate lines in one system profile (all lines, or only `line_ids` when given)
    and optionally write back to staged dir."""
    t0 = time.perf_counter()
    target_dir = (staged_root / profile.staged_subdir) if profile.staged_subdir else mappack_dir
    sys_json_path = target_dir / f"{profile.system_id}.json"
    tl_path = target_dir / "track_lines.geojson"
    ts_path = target_dir / "track_stations.geojson"
    rs_path = target_dir / "rail_structures.json"

    sys_doc = json.loads(sys_json_path.read_text(encoding="utf-8"))
    tl_doc = json.loads(tl_path.read_text(encoding="utf-8"))
    ts_doc = json.loads(ts_path.read_text(encoding="utf-8"))
    rs_doc = json.loads(rs_path.read_text(encoding="utf-8")) if rs_path.is_file() else None

    max_off = max_offset_override if max_offset_override is not None else profile.max_offset_m

    lines_before = [json.loads(json.dumps(line)) for line in sys_doc["lines"]]
    active_before = [line for line in lines_before if line_ids is None or line["id"] in line_ids]
    all_lats = [p[0] for line in active_before for p in line["shape"]]
    all_lons = [p[1] for line in active_before for p in line["shape"]]
    lat0 = sum(all_lats) / len(all_lats)
    lon0 = sum(all_lons) / len(all_lons)

    tiles = collect_tiles_for_lines([line["shape"] for line in active_before], buffer_m=profile.tile_buffer_m, z=16)
    raw_features = load_clipped_railcl_features(tiles, reader, profile, lat0, lon0, z=16)
    raw_polylines = [f.xy for f in raw_features]
    graph = build_railcl_graph(
        raw_polylines,
        stitch_tol_m=profile.stitch_tol_m,
        simplify_tol_m=profile.simplify_tol_m,
    )

    line_reports: list[dict[str, Any]] = []
    updated_lines: list[dict[str, Any]] = []
    calibrated_ids: set[str] = set()
    new_structures = list(rs_doc["structures"]) if rs_doc is not None else []

    for line in sys_doc["lines"]:
        lid = line["id"]
        if line_ids is not None and lid not in line_ids:
            updated_lines.append(dict(line))
            continue
        calibrated_ids.add(lid)
        orig_shape = line["shape"]
        orig_xy = [oq.latlon_to_local(p[0], p[1], lat0, lon0) for p in orig_shape]
        is_loop = line.get("loop") is True
        orig_loop_km: float | None = None
        if is_loop:
            if orig_shape[0] != orig_shape[-1]:
                raise ValueError(f"{profile.system_id}|{lid}: a ring whose shape does not end where it began")
            orig_loop_km = float(line["loopLen"]) if "loopLen" in line else round(
                sum(haversine_m(a[0], a[1], b[0], b[1]) for a, b in zip(orig_shape, orig_shape[1:])) / 1000.0, 4
            )

        before_eval = evaluate_line_against_railcl(orig_shape, raw_polylines, lat0, lon0, loop=is_loop)
        snapped_xy, match_stats = snap_polyline_to_graph(
            orig_xy,
            graph,
            max_offset_m=max_off,
            probe_step_m=profile.probe_step_m,
            max_angle_deg=profile.max_angle_deg,
            max_node_turn_deg=profile.max_node_turn_deg,
            fallback_emission_cost=profile.fallback_emission_cost,
        )
        snapped_xy = apply_lateral_offsets(snapped_xy, lid, profile.lateral_offsets, lat0, lon0)
        if profile.lock_start_m > 0.0:
            snapped_xy = apply_start_anchor_lock(orig_xy, snapped_xy, profile.lock_start_m, profile.blend_start_m)
        if is_loop:
            snapped_xy = close_ring(snapped_xy)
        new_shape, new_stations, st_stats = project_stations_and_insert_vertices(
            snapped_xy,
            line["stations"],
            lat0,
            lon0,
            max_offset_m=max_off,
            min_segment_m=profile.min_segment_m,
            loop=is_loop,
            loop_len_km=orig_loop_km,
        )
        after_eval = evaluate_line_against_railcl(new_shape, raw_polylines, lat0, lon0, loop=is_loop)

        updated = dict(line)
        updated["shape"] = new_shape
        updated["stations"] = new_stations
        if is_loop:
            updated["loopLen"] = st_stats["loop_len_km"]
        updated_lines.append(updated)

        bridge_rec: dict[str, Any] = {"recovered_count": 0, "recovered_total_m": 0.0, "recovered_spans": []}
        if rs_doc is not None:
            new_structures = snap_structures_for_line(
                new_structures, lid, new_shape, lat0, lon0, max_offset_m=max_off, loop=is_loop
            )
            if profile.recover_missing_bridges:
                new_structures, bridge_rec = recover_missing_bridges_for_line(
                    new_structures,
                    profile.system_id,
                    lid,
                    new_shape,
                    raw_features,
                    lat0,
                    lon0,
                    min_bridge_len_m=profile.min_recovered_bridge_m,
                    loop=is_loop,
                )

        line_reports.append({
            "lineKey": f"{profile.system_id}|{lid}",
            "id": lid,
            "name": line["name"],
            "loop": is_loop,
            "stations": len(new_stations),
            "match": match_stats,
            "before": before_eval,
            "after": after_eval,
            "station_stats": st_stats,
            "bridge_recovery": bridge_rec,
        })

    # Pairwise co-linear divergence before & after
    colinear_reports: list[dict[str, Any]] = []
    for i in range(len(lines_before)):
        for j in range(i + 1, len(lines_before)):
            la_b, lb_b = lines_before[i], lines_before[j]
            la_a, lb_a = updated_lines[i], updated_lines[j]
            before_co = evaluate_colinear_divergence(la_b["shape"], lb_b["shape"], lat0, lon0)
            if before_co["shared_samples"] == 0:
                continue
            after_co = evaluate_colinear_divergence(la_a["shape"], lb_a["shape"], lat0, lon0)
            colinear_reports.append({
                "pair": f"{la_b['id']} vs {lb_b['id']}",
                "before": before_co,
                "after": after_co,
            })

    # Optional QA SVGs
    svg_paths: list[str] = []
    if svg_dir is not None:
        spots = WAVE1A_QA_SPOTS.get(profile.name, [])
        context_shapes: list[list[list[float]]] = []
        if profile.category == "jr":
            ks_path = mappack_dir / "kyushushinkansen.json"
            if ks_path.is_file():
                ks_doc = json.loads(ks_path.read_text(encoding="utf-8"))
                context_shapes = [ln["shape"] for ln in ks_doc.get("lines", []) if ln.get("shape")]
        for spot in spots:
            out_svg = svg_dir / f"{spot['slug']}.svg"
            render_comparison_svg(
                spot["lat"],
                spot["lon"],
                spot["radius_m"],
                spot["title"],
                reader,
                lines_before,
                updated_lines,
                out_svg,
                profile,
                structures_after=new_structures if rs_doc is not None else None,
                context_shapes=context_shapes or None,
            )
            svg_paths.append(str(out_svg))

    # Write back to staged directory when not --dry-run
    if not dry_run:
        by_id = {line["id"]: line for line in updated_lines if line["id"] in calibrated_ids}
        sys_doc["lines"] = updated_lines
        if "source_notes" in sys_doc:
            sys_doc["source_notes"] = _append_gsi_note(sys_doc["source_notes"])
        _write_compact_json(sys_json_path, sys_doc)

        # Update track_lines.geojson ([lon, lat])
        if "source" in tl_doc:
            tl_doc["source"] = _append_gsi_note(tl_doc["source"])
        for feat in tl_doc.get("features", []):
            props = feat.get("properties", {})
            if props.get("sys") == profile.system_id and props.get("id") in by_id:
                line = by_id[props["id"]]
                feat["geometry"]["coordinates"] = [[p[1], p[0]] for p in line["shape"]]
        _write_compact_json(tl_path, tl_doc)

        # Update track_stations.geojson ([lon, lat]) matching station order per line
        if "source" in ts_doc:
            ts_doc["source"] = _append_gsi_note(ts_doc["source"])
        per_line_idx: dict[str, int] = {}
        for feat in ts_doc.get("features", []):
            props = feat.get("properties", {})
            lid = props.get("lineId")
            if props.get("sys") == profile.system_id and lid in by_id:
                st_i = per_line_idx.get(lid, 0)
                st_list = by_id[lid]["stations"]
                if st_i >= len(st_list) or st_list[st_i]["name"] != props.get("name"):
                    raise RuntimeError(
                        f"station order mismatch in {ts_path}: {lid}[{st_i}] expected {props.get('name')}"
                    )
                st = st_list[st_i]
                feat["geometry"]["coordinates"] = [st["lon"], st["lat"]]
                per_line_idx[lid] = st_i + 1
        _write_compact_json(ts_path, ts_doc)

        # Update rail_structures.json
        if rs_doc is not None:
            if "_readme" in rs_doc:
                rs_doc["_readme"] = _append_gsi_note(rs_doc["_readme"])
            rs_doc["structures"] = new_structures
            _write_compact_json(rs_path, rs_doc)

    return {
        "system": profile.name,
        "system_id": profile.system_id,
        "category": profile.category,
        "staged_dir": str(target_dir),
        "dry_run": dry_run,
        "tiles_loaded": len(tiles),
        "railcl_polylines": len(raw_polylines),
        "graph_nodes": len(graph.nodes),
        "graph_edges": len(graph.edges),
        "elapsed_sec": round(time.perf_counter() - t0, 3),
        "lines": line_reports,
        "colinear": colinear_reports,
        "svgs": svg_paths,
    }


def _print_summary(report: dict[str, Any]) -> None:
    print(f"Credit: {report['credit']}")
    for sys_rep in report["systems"]:
        mode = "DRY-RUN" if sys_rep["dry_run"] else "APPLIED"
        print(
            f"\n=== [{mode}] {sys_rep['system']} ({sys_rep['system_id']}) — "
            f"{sys_rep['tiles_loaded']} tiles, {sys_rep['graph_nodes']} nodes / "
            f"{sys_rep['graph_edges']} edges, {sys_rep['elapsed_sec']}s ==="
        )
        for lr in sys_rep["lines"]:
            b, a, st = lr["before"], lr["after"], lr["station_stats"]
            br = lr.get("bridge_recovery") or {}
            br_str = f" | +bridges {br['recovered_count']} ({br['recovered_total_m']:.0f}m)" if br.get("recovered_count") else ""
            print(
                f"  {lr['lineKey']} {lr['name']}: "
                f"RailCL med {b['median_m']:.2f}->{a['median_m']:.2f}m | "
                f"p90 {b['p90_m']:.2f}->{a['p90_m']:.2f}m | "
                f"max {b['max_m']:.2f}->{a['max_m']:.2f}m | "
                f"verts {b['vertices']}->{a['vertices']} | "
                f"maxTurn {a['max_turn_deg']:.1f}° (spikes>145°: {a['turns_gt_145']}) | "
                f"stShift med/max {st['median_station_shift_m']:.2f}/{st['max_station_shift_m']:.2f}m | "
                f"len {st['orig_total_km']:.4f}->{st['new_total_km']:.4f}km{br_str}"
            )
        for cr in sys_rep["colinear"]:
            cb, ca = cr["before"], cr["after"]
            print(
                f"  Co-linear {cr['pair']}: "
                f"med {cb['median_m']:.2f}->{ca['median_m']:.2f}m | "
                f"p90 {cb['p90_m']:.2f}->{ca['p90_m']:.2f}m | "
                f"max {cb['max_m']:.2f}->{ca['max_m']:.2f}m | "
                f">2.5m {cb['gt_2_5m']}->{ca['gt_2_5m']}"
            )
        if sys_rep["svgs"]:
            print(f"  SVGs written: {len(sys_rep['svgs'])}")


def main(argv: list[str] | None = None) -> int:
    repo_root = HERE.parent.parent
    parser = argparse.ArgumentParser(
        description="Snap Japanese MapPack railway/tram centerlines to GSI optimal_bvmap RailCL."
    )
    parser.add_argument(
        "--systems",
        nargs="+",
        required=True,
        choices=sorted(SYSTEM_PROFILES.keys()),
        help="Subsystems to calibrate (e.g. kumamoto-tram nagasaki-tram).",
    )
    parser.add_argument(
        "--cache",
        type=Path,
        default=Path("/tmp/optbv-cache"),
        help="Local z=16 GSI optbv tile cache directory (default: /tmp/optbv-cache).",
    )
    parser.add_argument(
        "--source",
        default=oq.GSI_OPTBV_URL,
        help="PMTiles URL or local PMTiles file (ignored when --offline is set).",
    )
    parser.add_argument(
        "--offline",
        action="store_true",
        help="Read strictly from --cache without touching network.",
    )
    parser.add_argument(
        "--staged-root",
        type=Path,
        default=repo_root / "tools" / "fukuoka-map",
        help="Root directory of staged fukuoka-map folders.",
    )
    parser.add_argument(
        "--mappack",
        type=Path,
        default=repo_root / "RailwayGameApp" / "Resources" / "MapPacks" / "fukuoka",
        help="Target MapPacks/fukuoka directory.",
    )
    parser.add_argument("--dry-run", action="store_true", help="Compute and report without modifying files.")
    parser.add_argument("--svg-dir", type=Path, default=None, help="Directory for before/after QA SVGs.")
    parser.add_argument("--report-json", type=Path, default=None, help="Write full JSON metrics report here.")
    parser.add_argument("--max-offset-m", type=float, default=None, help="Override per-profile max_offset_m.")
    args = parser.parse_args(argv)

    reader: Any
    if args.offline:
        reader = OfflineTileCacheReader(args.cache)
    else:
        reader = oq.PMTilesReader(source=args.source, cache_dir=args.cache)

    try:
        sys_reports = []
        for sys_name in args.systems:
            prof = SYSTEM_PROFILES[sys_name]
            sys_reports.append(
                calibrate_system(
                    prof,
                    staged_root=args.staged_root,
                    mappack_dir=args.mappack,
                    reader=reader,
                    dry_run=args.dry_run,
                    svg_dir=args.svg_dir,
                    max_offset_override=args.max_offset_m,
                )
            )
    finally:
        reader.close()

    report = {
        "credit": GSI_CREDIT,
        "offline": args.offline,
        "io_stats": dict(reader.stats),
        "systems": sys_reports,
    }
    _print_summary(report)
    if args.report_json is not None:
        args.report_json.parent.mkdir(parents=True, exist_ok=True)
        args.report_json.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
