#!/usr/bin/env python3
"""Nagoya Wave 2 gauge, traction and loading-gauge audit (decision 1575).

    python3 -I -B tools/nagoya-map/nagoya_wave2_network_gauge_audit.py --check     # exit 1 on any problem
    python3 -I -B tools/nagoya-map/nagoya_wave2_network_gauge_audit.py --selftest  # the guards catch broken data
    python3 -I -B tools/nagoya-map/nagoya_wave2_network_gauge_audit.py --pending   # the pending ledger (JSON)
    python3 -I -B tools/nagoya-map/nagoya_wave2_network_gauge_audit.py --digest    # the canonical text's FNV-1a 64

Standard library only, offline. This file is the second, independent copy of
decision 1575's tables (Sources/GamePresentation/NagoyaWave2NetworkGaugeSpec.swift)
and of its engine's rules (NagoyaWave2NetworkGaugeEngine.swift): the seven
Wave 2 lines (all 1,067 mm), the neighbour lines they meet, the rolling stock,
the through-running junctions, the twelve operating scenarios and the sixteen
standard cases. --check recomputes every verdict and case from the tables,
pins the canonical text's 64-bit FNV-1a digest, and reads the Swift engine
(read only) to see that it pins the same digest; the Swift test recomputes the
digest from the Swift tables, so the two copies cannot drift apart unseen.
Every number is an integer (mm, tenths of a km, km/h, volts, tenths of a
minute, trains an hour). Nothing here fills in a number the public sources do
not give: those are the pending ledger, game values marked as such.
"""
import argparse
import copy
import json
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SWIFT_SPEC = ROOT / "Sources" / "GamePresentation" / "NagoyaWave2NetworkGaugeSpec.swift"
SWIFT_ENGINE = ROOT / "Sources" / "GamePresentation" / "NagoyaWave2NetworkGaugeEngine.swift"
SWIFT_TESTS = ROOT / "Tests" / "GamePresentationTests" / "NagoyaWave2NetworkGaugeTests.swift"

DECISION = 1575
TASK = "NAGOYA-WAVE2-NETWORK-GAUGE-SPEC"

# --- Traction classes and propulsion -------------------------------------

# class -> (gaugeMm, volts, collection)
TRACTION = {
    "standardDc600ThirdRail": (1435, 600, "thirdRail"),
    "standardDc1500Overhead": (1435, 1500, "overhead"),
    "capeDc1500Overhead": (1067, 1500, "overhead"),
    "capeNonelectrified": (1067, 0, "none"),
}

# propulsion -> (volts, collection, burnsFuel)
PROPULSION = {
    "dc1500Pantograph": (1500, "overhead", False),
    "dc600ThirdRailShoe": (600, "thirdRail", False),
    "dieselHybrid": (0, "none", True),
    "dieselHydraulic": (0, "none", True),
}

# The Nagoya Municipal Subway splits by line code, never one gauge for all.
SUBWAY_OPERATOR = "nagoyasubway"
SUBWAY_CODE_TRACTION = {
    "H": "standardDc600ThirdRail",
    "M": "standardDc600ThirdRail",
    "E": "standardDc600ThirdRail",
    "S": "capeDc1500Overhead",
    "T": "capeDc1500Overhead",
    "K": "capeDc1500Overhead",
}

SUBWAY_TUNNEL_MAX_WIDTH_MM = 2750

# --- The seven Wave 2 lines -------------------------------------------------


def seg(label, tph, cars=None):
    return {"label": label, "tph": tph, "cars": cars}


LINES = [
    {"id": "nagoyasubway:S", "ja": "桜通線", "from": "S01 太閤通", "to": "S21 徳重",
     "traction": "capeDc1500Overhead", "tenthKm": 191, "stations": 21,
     "peak": [seg("吹上→今池", 13, 5)], "offpeakTph": 6, "maxKmh": 75,
     "maxCarWidthMm": 2750, "allowedCars": [5], "combustionBan": True},
    {"id": "nagoyasubway:T", "ja": "鶴舞線", "from": "T01 上小田井", "to": "T20 赤池",
     "traction": "capeDc1500Overhead", "tenthKm": 204, "stations": 20,
     "peak": [seg("八事→いりなか", 13, 6)], "offpeakTph": 6, "maxKmh": 75,
     "maxCarWidthMm": 2750, "allowedCars": [6], "combustionBan": True},
    {"id": "nagoyasubway:K", "ja": "上飯田線", "from": "K01 上飯田", "to": "K02 平安通",
     "traction": "capeDc1500Overhead", "tenthKm": 8, "stations": 2,
     "peak": [seg("上飯田→平安通", 7, 4)], "offpeakTph": None, "maxKmh": 75,
     "maxCarWidthMm": 2750, "allowedCars": [4], "combustionBan": True},
    {"id": "meitetsu:NH", "ja": "名古屋本線", "from": "NH01 豊橋", "to": "NH60 名鉄岐阜",
     "traction": "capeDc1500Overhead", "tenthKm": 998, "stations": 60,
     "peak": [seg("神宮前→金山", 34), seg("栄生→名鉄名古屋", 28)], "offpeakTph": None, "maxKmh": 120,
     "maxCarWidthMm": 2750, "allowedCars": [2, 4, 6, 8], "combustionBan": False},
    {"id": "meitetsu:IY", "ja": "犬山線", "from": "IY01 下小田井", "to": "IY17 新鵜沼",
     "traction": "capeDc1500Overhead", "tenthKm": 268, "stations": 17,
     "peak": [seg("下小田井→枇杷島分岐点", 11)], "offpeakTph": None, "maxKmh": 110,
     "maxCarWidthMm": 2750, "allowedCars": [4, 6, 8], "combustionBan": False},
    {"id": "jrcentral:CJ", "ja": "関西本線", "from": "CJ00 名古屋", "to": "CJ17 亀山",
     "traction": "capeDc1500Overhead", "tenthKm": 599, "stations": 18,
     "peak": [seg("八田→名古屋", 7, 4)], "offpeakTph": None, "maxKmh": 120,
     "maxCarWidthMm": 3000, "allowedCars": [2, 3, 4, 6], "combustionBan": False},
    {"id": "jrcentral:CG", "ja": "高山本線", "from": "CG00 岐阜", "to": "猪谷",
     "traction": "capeNonelectrified", "tenthKm": 1892, "stations": None,
     "peak": [seg("岐阜→美濃太田", 2)], "offpeakTph": None, "maxKmh": None,
     "maxCarWidthMm": 3000, "allowedCars": [2, 4, 6], "combustionBan": False},
]

# --- Neighbour lines (Wave 1 and the through-running partners) --------------

NEIGHBOURS = [
    {"id": "nagoyasubway:H", "ja": "東山線", "traction": "standardDc600ThirdRail", "maxCarWidthMm": 2550, "allowedCars": [6], "combustionBan": True},
    {"id": "nagoyasubway:M", "ja": "名城線", "traction": "standardDc600ThirdRail", "maxCarWidthMm": 2550, "allowedCars": [6], "combustionBan": True},
    {"id": "nagoyasubway:E", "ja": "名港線", "traction": "standardDc600ThirdRail", "maxCarWidthMm": 2550, "allowedCars": [6], "combustionBan": True},
    {"id": "kintetsu:E", "ja": "近鉄名古屋線", "traction": "standardDc1500Overhead", "maxCarWidthMm": 2800, "allowedCars": [2, 4, 6, 8, 10], "combustionBan": False},
    {"id": "meitetsu:TT", "ja": "豊田線", "traction": "capeDc1500Overhead", "maxCarWidthMm": 2750, "allowedCars": [6], "combustionBan": False},
    {"id": "meitetsu:KM", "ja": "小牧線", "traction": "capeDc1500Overhead", "maxCarWidthMm": 2750, "allowedCars": [4], "combustionBan": False},
    {"id": "jrcentral:CA", "ja": "東海道本線", "traction": "capeDc1500Overhead", "maxCarWidthMm": 3000, "allowedCars": [2, 3, 4, 6, 8, 10], "combustionBan": False},
]

# --- Rolling stock ------------------------------------------------------------


def stock(key, ja, gauge, propulsion, length, width, height, doors, formations, pantographs):
    return {"key": key, "ja": ja, "gaugeMm": gauge, "propulsion": propulsion, "lengthMm": length,
            "widthMm": width, "heightMm": height, "doors": doors, "formations": formations,
            "pantographs": pantographs}


TRAINS = [
    stock("nagoyasubway-6000", "名古屋市交通局6000形・6050形", 1067, "dc1500Pantograph", 20000, 2746, 4140, 4, [5], 3),
    stock("nagoyasubway-n3000", "名古屋市交通局3050形・N3000形", 1067, "dc1500Pantograph", 20000, 2746, 4067, 4, [6], 3),
    stock("nagoyasubway-7000", "名古屋市交通局7000形", 1067, "dc1500Pantograph", None, 2746, None, None, [4], None),
    stock("meitetsu-100-200", "名鉄100系・200系", 1067, "dc1500Pantograph", None, 2730, None, None, [6], None),
    stock("meitetsu-300", "名鉄300系", 1067, "dc1500Pantograph", None, 2740, None, None, [4], None),
    stock("meitetsu-nh-general", "名鉄2200系・3500系・3300系・3150系・9500系", 1067, "dc1500Pantograph", None, 2700, None, None, [2, 4, 6, 8], None),
    stock("jrcentral-313", "JR東海313系", 1067, "dc1500Pantograph", None, 2978, None, None, [2, 3, 4, 6], None),
    stock("jrcentral-315", "JR東海315系", 1067, "dc1500Pantograph", None, 2978, None, None, [4, 8], None),
    stock("jrcentral-hc85", "JR東海HC85系", 1067, "dieselHybrid", None, 2930, None, None, [2, 4, 6], 0),
    stock("jrcentral-kiha25", "JR東海キハ25形", 1067, "dieselHydraulic", None, 2930, None, None, [2], 0),
    stock("jrcentral-kiha75", "JR東海キハ75形", 1067, "dieselHydraulic", None, 2930, None, None, [2, 4], 0),
    stock("nagoyasubway-n1000", "名古屋市交通局N1000形", 1435, "dc600ThirdRailShoe", None, 2546, None, None, [6], 0),
    stock("kintetsu-nagoya-commuter", "近鉄名古屋線一般車", 1435, "dc1500Pantograph", None, 2800, None, None, [2, 4, 6], None),
]

# --- Through-running junctions -------------------------------------------------

JUNCTIONS = [
    ("上小田井", "nagoyasubway:T", "meitetsu:IY"),
    ("赤池", "nagoyasubway:T", "meitetsu:TT"),
    ("上飯田", "nagoyasubway:K", "meitetsu:KM"),
    ("枇杷島分岐点", "meitetsu:NH", "meitetsu:IY"),
    ("岐阜", "jrcentral:CA", "jrcentral:CG"),
]

HIDA_DAILY_ROUND_TRIPS = 10

# --- The twelve scenarios, with the verdict each must give ---------------------

SCENARIOS = [
    ("sakuradori-6000-local", ["nagoyasubway:S"], "nagoyasubway-6000", 5, "accepted"),
    ("tsurumai-inuyama-n3000", ["nagoyasubway:T", "meitetsu:IY"], "nagoyasubway-n3000", 6, "accepted"),
    ("toyota-tsurumai-meitetsu100", ["meitetsu:TT", "nagoyasubway:T"], "meitetsu-100-200", 6, "accepted"),
    ("komaki-kamiiida-meitetsu300", ["meitetsu:KM", "nagoyasubway:K"], "meitetsu-300", 4, "accepted"),
    ("mie-kiha75-kansai", ["jrcentral:CJ"], "jrcentral-kiha75", 4, "accepted"),
    ("jr313-into-tsurumai", ["nagoyasubway:T"], "jrcentral-313", 6, "rejected:nagoyasubway:T/width:228"),
    ("jr315-into-kamiiida", ["nagoyasubway:K"], "jrcentral-315", 4, "rejected:nagoyasubway:K/width:228"),
    ("hida-hc85-gifu-takayama", ["jrcentral:CA", "jrcentral:CG"], "jrcentral-hc85", 6, "accepted"),
    ("jr313-into-takayama", ["jrcentral:CG"], "jrcentral-313", 2, "rejected:jrcentral:CG/traction:noWire"),
    ("kintetsu-into-higashiyama", ["nagoyasubway:H"], "kintetsu-nagoya-commuter", 6,
     "rejected:nagoyasubway:H/traction:volts;nagoyasubway:H/traction:collection;nagoyasubway:H/width:250"),
    ("higashiyama-n1000-into-kintetsu", ["kintetsu:E"], "nagoyasubway-n1000", 6,
     "rejected:kintetsu:E/traction:volts;kintetsu:E/traction:collection"),
    ("kiha75-into-kamiiida", ["nagoyasubway:K"], "jrcentral-kiha75", 4,
     "rejected:nagoyasubway:K/traction:combustion;nagoyasubway:K/width:180"),
]

# --- The sixteen standard cases, with the value each must give ---------------

EXPECTED_CASES = [
    ("sPeakHeadwayTenthMin", 46),
    ("tPeakHeadwayTenthMin", 46),
    ("kPeakHeadwayTenthMin", 86),
    ("sOffpeakHeadwayTenthMin", 100),
    ("nhEastPeakHeadwayTenthMin", 18),
    ("nhWestPeakHeadwayTenthMin", 21),
    ("iyPeakHeadwayTenthMin", 55),
    ("cjPeakHeadwayTenthMin", 86),
    ("cgLocalHeadwayTenthMin", 300),
    ("jr313SubwayOverrunMm", 228),
    ("subway6000MarginMm", 4),
    ("sAverageSpacingM", 955),
    ("tAverageSpacingM", 1073),
    ("sPeakCarsPerHour", 65),
    ("tConsistLengthMm", 120000),
    ("wave2RouteTenthKm", 4160),
]

# --- The fact ledger: exactMath, verified, pendingAssumption ------------------

FACTS = [
    ("split.nagoyasubway.HME", "verified", "東山・名城・名港線 1,435 mm、DC 600 V 第三軌"),
    ("split.nagoyasubway.STK", "verified", "櫻通・鶴舞・上飯田線 1,067 mm、DC 1,500 V 架空線"),
    ("loadingGauge.nagoyasubway.STK.2750", "verified", "S/T/K 隧道車寬上限 2,750 mm"),
    ("line.nagoyasubway:S.contract", "verified", "19.1 km、21 站、尖峰 13 本、日間 6 本、75 km/h"),
    ("line.nagoyasubway:T.contract", "verified", "20.4 km、20 站、尖峰 13 本、日間 6 本、75 km/h"),
    ("line.nagoyasubway:K.contract", "verified", "0.8 km、2 站、尖峰 7 本、75 km/h"),
    ("line.meitetsu:NH.contract", "verified", "99.8 km、60 站、東段 34 本、西段 28 本、120 km/h"),
    ("line.meitetsu:NH.sharedSectionKmh", "verified", "豊橋—平井信號場 JR 共用段 85 km/h"),
    ("line.meitetsu:IY.contract", "verified", "26.8 km、17 站、尖峰 11 本、110 km/h"),
    ("line.jrcentral:CJ.contract", "verified", "59.9 km、18 站、尖峰 7 本、120 km/h（名古屋—河原田）"),
    ("line.jrcentral:CG.contract", "verified", "岐阜—猪谷 189.2 km、全線非電化、岐阜—美濃太田 2 本"),
    ("constant.hidaDailyRoundTrips", "verified", "特急ひだ名古屋發每日 10 往返"),
    ("train.nagoyasubway-6000.dimensions", "verified", "20,000 × 2,746 × 4,140 mm、4 扉、5 輛、3 弓"),
    ("train.nagoyasubway-n3000.dimensions", "verified", "20,000 × 2,746 × 4,067 mm、4 扉、6 輛、3 弓"),
    ("train.nagoyasubway-7000.widthMm", "verified", "2,746 mm、4 輛"),
    ("train.jrcentral-313.widthMm", "verified", "2,978 mm"),
    ("train.jrcentral-315.widthMm", "verified", "2,978 mm"),
    ("train.jrcentral-hc85.noPantograph", "verified", "油電混動、無集電弓、4+2 增結"),
    ("junction.上小田井", "verified", "鶴舞線—名鐵犬山線直通"),
    ("junction.赤池", "verified", "鶴舞線—名鐵豊田線直通"),
    ("junction.上飯田", "verified", "上飯田線—名鐵小牧線直通"),
    ("junction.枇杷島分岐点", "verified", "名古屋本線—犬山線分岐"),
    ("junction.岐阜", "verified", "東海道本線電化區—高山本線非電化區（特急ひだ）"),
    ("rule.headwayHalfUp", "exactMath", "班距十分之一分 = (1200 + tph) / (2 × tph)，四捨五入"),
    ("rule.averageSpacingFloor", "exactMath", "平均站距公尺 = tenthKm × 100 / (站數 − 1)，捨去"),
    ("rule.widthOverrun", "exactMath", "超寬 = 車寬 − 線路車寬上限"),
    ("line.nagoyasubway:K.offpeakTph", "pendingAssumption", "上飯田線日間班次未取得"),
    ("line.meitetsu:NH.offpeakTph", "pendingAssumption", "名古屋本線日間班次未取得"),
    ("line.meitetsu:NH.maxCarWidthMm", "pendingAssumption", "名鐵車寬上限採 2,750 mm 遊戲值"),
    ("line.meitetsu:NH.stockDimensions", "pendingAssumption", "2200/3500/3300/3150/9500 系尺寸細節"),
    ("line.meitetsu:IY.offpeakTph", "pendingAssumption", "犬山線日間班次未取得"),
    ("line.meitetsu:IY.maxCarWidthMm", "pendingAssumption", "名鐵車寬上限採 2,750 mm 遊戲值"),
    ("line.meitetsu:IY.tsurumaiDaytimeThrough", "pendingAssumption", "鶴舞線日間直通犬山線有無"),
    ("line.jrcentral:CJ.offpeakTph", "pendingAssumption", "關西本線日間班次未取得"),
    ("line.jrcentral:CJ.maxCarWidthMm", "pendingAssumption", "在來線車寬上限採 3,000 mm 遊戲值"),
    ("line.jrcentral:CJ.allowedCars", "pendingAssumption", "關西本線編成 2/3/4/6 為遊戲值"),
    ("line.jrcentral:CG.stationCount", "pendingAssumption", "高山本線 JR 東海段站數口徑"),
    ("line.jrcentral:CG.maxKmh", "pendingAssumption", "高山本線最高營運速度差異"),
    ("line.jrcentral:CG.offpeakTph", "pendingAssumption", "高山本線日間班次口徑"),
    ("line.jrcentral:CG.maxCarWidthMm", "pendingAssumption", "在來線車寬上限採 3,000 mm 遊戲值"),
    ("line.jrcentral:CG.allowedCars", "pendingAssumption", "高山本線編成 2/4/6 為遊戲值"),
    ("line.jrcentral:CG.terminalCode", "pendingAssumption", "猪谷站號"),
    ("neighbour.nagoyasubway:HME.maxCarWidthMm", "pendingAssumption", "東山・名城・名港線車寬上限採 2,550 mm 遊戲值"),
    ("neighbour.kintetsu:E.maxCarWidthMm", "pendingAssumption", "近鐵車寬上限採 2,800 mm 遊戲值"),
    ("neighbour.kintetsu:E.allowedCars", "pendingAssumption", "近鐵名古屋線編成為遊戲值"),
    ("neighbour.meitetsu:TT.maxCarWidthMm", "pendingAssumption", "名鐵車寬上限採 2,750 mm 遊戲值"),
    ("neighbour.meitetsu:KM.maxCarWidthMm", "pendingAssumption", "名鐵車寬上限採 2,750 mm 遊戲值"),
    ("neighbour.jrcentral:CA.maxCarWidthMm", "pendingAssumption", "在來線車寬上限採 3,000 mm 遊戲值"),
    ("neighbour.jrcentral:CA.allowedCars", "pendingAssumption", "東海道本線編成為遊戲值"),
    ("train.nagoyasubway-7000.dimensions", "pendingAssumption", "車長、車高、扉數、弓數未取得"),
    ("train.meitetsu-100-200.widthMm", "pendingAssumption", "車寬 2,730 mm 為遊戲值（約 2,700–2,740 mm）"),
    ("train.meitetsu-100-200.dimensions", "pendingAssumption", "車長、車高、扉數、弓數未取得"),
    ("train.meitetsu-300.widthMm", "pendingAssumption", "車寬 2,740 mm 為遊戲值（約 2,700–2,740 mm）"),
    ("train.meitetsu-300.dimensions", "pendingAssumption", "車長、車高、扉數、弓數未取得"),
    ("train.meitetsu-nh-general.widthMm", "pendingAssumption", "車寬約 2,700 mm 為遊戲值"),
    ("train.meitetsu-nh-general.dimensions", "pendingAssumption", "車長、車高、扉數、弓數未取得"),
    ("train.meitetsu-nh-general.formations", "pendingAssumption", "各系編成合併為 2/4/6/8"),
    ("train.jrcentral-313.dimensions", "pendingAssumption", "車長、車高、扉數、弓數未取得"),
    ("train.jrcentral-313.formations", "pendingAssumption", "編成 2/3/4/6 為遊戲值"),
    ("train.jrcentral-315.dimensions", "pendingAssumption", "車長、車高、扉數、弓數未取得"),
    ("train.jrcentral-315.formations", "pendingAssumption", "編成 4/8 為遊戲值"),
    ("train.jrcentral-hc85.widthMm", "pendingAssumption", "車寬 2,930 mm 為遊戲值"),
    ("train.jrcentral-hc85.dimensions", "pendingAssumption", "車長、車高、扉數未取得"),
    ("train.jrcentral-kiha25.widthMm", "pendingAssumption", "車寬 2,930 mm 為遊戲值"),
    ("train.jrcentral-kiha25.dimensions", "pendingAssumption", "車長、車高、扉數未取得"),
    ("train.jrcentral-kiha25.formations", "pendingAssumption", "編成 2 為遊戲值"),
    ("train.jrcentral-kiha75.widthMm", "pendingAssumption", "車寬 2,930 mm 為遊戲值"),
    ("train.jrcentral-kiha75.dimensions", "pendingAssumption", "車長、車高、扉數未取得"),
    ("train.jrcentral-kiha75.formations", "pendingAssumption", "編成 2/4 為遊戲值"),
    ("train.nagoyasubway-n1000.widthMm", "pendingAssumption", "車寬 2,546 mm 為遊戲值"),
    ("train.nagoyasubway-n1000.dimensions", "pendingAssumption", "車長、車高、扉數未取得"),
    ("train.kintetsu-nagoya-commuter.widthMm", "pendingAssumption", "車寬 2,800 mm 為遊戲值"),
    ("train.kintetsu-nagoya-commuter.dimensions", "pendingAssumption", "車長、車高、扉數、弓數未取得"),
    ("train.kintetsu-nagoya-commuter.formations", "pendingAssumption", "編成 2/4/6 為遊戲值"),
]

EVIDENCE = ("exactMath", "verified", "pendingAssumption")

# The canonical text's digest; NagoyaWave2NetworkGaugeEngine.swift pins the same.
DIGEST_PINNED = 0xD8CC314200AC3303

# --- The engine ------------------------------------------------------------------


def parse_line_id(line_id):
    """`operator:code` -> (operator, code), or None."""
    parts = line_id.split(":")
    if len(parts) != 2 or not parts[0] or not parts[1]:
        return None
    return parts[0], parts[1]


def subway_traction(code):
    return SUBWAY_CODE_TRACTION.get(code)


def operator_gauges(lines, operator):
    found = set()
    for line in lines:
        parsed = parse_line_id(line["id"])
        if parsed and parsed[0] == operator:
            found.add(TRACTION[line["traction"]][0])
    return sorted(found)


def headway_tenth_min(tph):
    return (1200 + tph) // (2 * tph)


def average_spacing_m(tenth_km, stations):
    return tenth_km * 100 // (stations - 1)


def envelopes(data):
    table = {}
    for line in data["lines"] + data["neighbours"]:
        table[line["id"]] = line
    return table


def dispatch_blockers(line, train, cars):
    blockers = []
    gauge, volts, collection = TRACTION[line["traction"]]
    if train["gaugeMm"] != gauge:
        blockers.append("gauge")
    t_volts, t_collection, burns = PROPULSION[train["propulsion"]]
    if burns:
        if line["combustionBan"]:
            blockers.append("traction:combustion")
    elif collection == "none":
        blockers.append("traction:noWire")
    else:
        if t_volts != volts:
            blockers.append("traction:volts")
        if t_collection != collection:
            blockers.append("traction:collection")
    if train["widthMm"] > line["maxCarWidthMm"]:
        blockers.append("width:%d" % (train["widthMm"] - line["maxCarWidthMm"]))
    if cars not in line["allowedCars"]:
        blockers.append("formationLine:%d" % cars)
    if cars not in train["formations"]:
        blockers.append("formationTrain:%d" % cars)
    return blockers


def has_junction(junctions, a, b):
    return any({j[1], j[2]} == {a, b} for j in junctions)


def through_verdict(data, legs, train_key, cars):
    table = envelopes(data)
    trains = {t["key"]: t for t in data["trains"]}
    blockers = []
    train = trains.get(train_key)
    if train is None:
        blockers.append("unknownTrain:%s" % train_key)
    for index, leg in enumerate(legs):
        if index > 0 and not has_junction(data["junctions"], legs[index - 1], leg):
            blockers.append("junction:%s~%s" % (legs[index - 1], leg))
        line = table.get(leg)
        if line is None:
            blockers.append("unknownLine:%s" % leg)
            continue
        if train is not None:
            blockers.extend("%s/%s" % (leg, b) for b in dispatch_blockers(line, train, cars))
    if not legs:
        blockers.append("noLegs")
    return "accepted" if not blockers else "rejected:" + ";".join(blockers)


def line_by_id(data, line_id):
    return next(line for line in data["lines"] if line["id"] == line_id)


def train_by_key(data, key):
    return next(t for t in data["trains"] if t["key"] == key)


def standard_cases(data):
    s = line_by_id(data, "nagoyasubway:S")
    t = line_by_id(data, "nagoyasubway:T")
    k = line_by_id(data, "nagoyasubway:K")
    nh = line_by_id(data, "meitetsu:NH")
    iy = line_by_id(data, "meitetsu:IY")
    cj = line_by_id(data, "jrcentral:CJ")
    cg = line_by_id(data, "jrcentral:CG")
    s6000 = train_by_key(data, "nagoyasubway-6000")
    n3000 = train_by_key(data, "nagoyasubway-n3000")
    jr313 = train_by_key(data, "jrcentral-313")
    return [
        ("sPeakHeadwayTenthMin", headway_tenth_min(s["peak"][0]["tph"])),
        ("tPeakHeadwayTenthMin", headway_tenth_min(t["peak"][0]["tph"])),
        ("kPeakHeadwayTenthMin", headway_tenth_min(k["peak"][0]["tph"])),
        ("sOffpeakHeadwayTenthMin", headway_tenth_min(s["offpeakTph"])),
        ("nhEastPeakHeadwayTenthMin", headway_tenth_min(nh["peak"][0]["tph"])),
        ("nhWestPeakHeadwayTenthMin", headway_tenth_min(nh["peak"][1]["tph"])),
        ("iyPeakHeadwayTenthMin", headway_tenth_min(iy["peak"][0]["tph"])),
        ("cjPeakHeadwayTenthMin", headway_tenth_min(cj["peak"][0]["tph"])),
        ("cgLocalHeadwayTenthMin", headway_tenth_min(cg["peak"][0]["tph"])),
        ("jr313SubwayOverrunMm", jr313["widthMm"] - t["maxCarWidthMm"]),
        ("subway6000MarginMm", s["maxCarWidthMm"] - s6000["widthMm"]),
        ("sAverageSpacingM", average_spacing_m(s["tenthKm"], s["stations"])),
        ("tAverageSpacingM", average_spacing_m(t["tenthKm"], t["stations"])),
        ("sPeakCarsPerHour", s["peak"][0]["tph"] * s["peak"][0]["cars"]),
        ("tConsistLengthMm", n3000["lengthMm"] * t["allowedCars"][0]),
        ("wave2RouteTenthKm", sum(line["tenthKm"] for line in data["lines"])),
    ]


# --- Canonical text and digest -------------------------------------------------


def opt(value):
    return "-" if value is None else str(value)


def ints(values):
    return ",".join(str(v) for v in values)


def flag(value):
    return "1" if value else "0"


def canonical_lines(data):
    out = ["decision|%d|%s" % (DECISION, TASK)]
    for line in data["lines"]:
        gauge, volts, _ = TRACTION[line["traction"]]
        peak = ",".join("%s:%d:%s" % (p["label"], p["tph"], opt(p["cars"])) for p in line["peak"])
        out.append("line|%s|%s|%d|%d|%d|%s|%s|%s|%s|%d|%s|%s" % (
            line["id"], line["traction"], gauge, volts, line["tenthKm"], opt(line["stations"]), peak,
            opt(line["offpeakTph"]), opt(line["maxKmh"]), line["maxCarWidthMm"], ints(line["allowedCars"]),
            flag(line["combustionBan"])))
    for line in data["neighbours"]:
        out.append("neighbour|%s|%s|%d|%s|%s" % (
            line["id"], line["traction"], line["maxCarWidthMm"], ints(line["allowedCars"]), flag(line["combustionBan"])))
    for t in data["trains"]:
        out.append("train|%s|%d|%s|%s|%d|%s|%s|%s|%s" % (
            t["key"], t["gaugeMm"], t["propulsion"], opt(t["lengthMm"]), t["widthMm"], opt(t["heightMm"]),
            opt(t["doors"]), ints(t["formations"]), opt(t["pantographs"])))
    for station, a, b in data["junctions"]:
        out.append("junction|%s|%s|%s" % (station, a, b))
    out.append("constant|hidaDailyRoundTrips|%d" % data["hida"])
    for code in sorted(SUBWAY_CODE_TRACTION):
        out.append("subwayCode|%s|%s" % (code, SUBWAY_CODE_TRACTION[code]))
    for scenario_id, legs, key, cars, _ in data["scenarios"]:
        out.append("scenario|%s|%s" % (scenario_id, through_verdict(data, legs, key, cars)))
    for case_id, value in standard_cases(data):
        out.append("case|%s|%d" % (case_id, value))
    for key, evidence, _ in data["facts"]:
        out.append("fact|%s|%s" % (key, evidence))
    return out


def fnv1a64(text):
    value = 0xCBF29CE484222325
    for byte in text.encode("utf-8"):
        value ^= byte
        value = (value * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return value


def digest(data):
    return fnv1a64("\n".join(canonical_lines(data)))


def default_data():
    return copy.deepcopy({
        "lines": LINES, "neighbours": NEIGHBOURS, "trains": TRAINS, "junctions": JUNCTIONS,
        "scenarios": SCENARIOS, "facts": FACTS, "hida": HIDA_DAILY_ROUND_TRIPS,
    })


# --- Checks ------------------------------------------------------------------------


def check_data(data):
    problems = []
    lines = data["lines"]
    if len(lines) != 7:
        problems.append("Wave 2 has %d lines, not 7" % len(lines))
    for line in lines:
        if TRACTION[line["traction"]][0] != 1067:
            problems.append("%s is not 1,067 mm" % line["id"])
        parsed = parse_line_id(line["id"])
        if parsed is None:
            problems.append("%s is not operator:code" % line["id"])
            continue
        if parsed[0] == SUBWAY_OPERATOR:
            if subway_traction(parsed[1]) != line["traction"]:
                problems.append("%s breaks the subway's line-code split" % line["id"])
            if line["maxCarWidthMm"] != SUBWAY_TUNNEL_MAX_WIDTH_MM:
                problems.append("%s tunnel width is not 2,750 mm" % line["id"])
            if not line["combustionBan"]:
                problems.append("%s lets fuel burn in a subway tunnel" % line["id"])
        for field, key in (("stations", "stationCount"), ("offpeakTph", "offpeakTph"), ("maxKmh", "maxKmh")):
            if line[field] is None and not has_pending(data, "line.%s.%s" % (line["id"], key)):
                problems.append("%s.%s is missing with no pending item" % (line["id"], key))
    cg = next((line for line in lines if line["id"] == "jrcentral:CG"), None)
    if cg is None or cg["traction"] != "capeNonelectrified":
        problems.append("jrcentral:CG must be wholly non-electrified")
    for line in data["neighbours"]:
        parsed = parse_line_id(line["id"])
        if parsed and parsed[0] == SUBWAY_OPERATOR and subway_traction(parsed[1]) != line["traction"]:
            problems.append("%s breaks the subway's line-code split" % line["id"])
    if len(operator_gauges(lines + data["neighbours"], SUBWAY_OPERATOR)) != 2:
        problems.append("nagoyasubway must have two gauges, split by line code")
    for t in data["trains"]:
        if None in (t["lengthMm"], t["heightMm"], t["doors"]) and not has_pending(data, "train.%s.dimensions" % t["key"]):
            problems.append("%s dimensions are missing with no pending item" % t["key"])
        if t["formations"] != sorted(set(t["formations"])):
            problems.append("%s formations are not sorted and unique" % t["key"])
    keys = [f[0] for f in data["facts"]]
    if len(keys) != len(set(keys)):
        problems.append("the fact ledger has a duplicate key")
    for key, evidence, _ in data["facts"]:
        if evidence not in EVIDENCE:
            problems.append("%s has evidence %s" % (key, evidence))
    if len(data["scenarios"]) != 12:
        problems.append("there are %d scenarios, not 12" % len(data["scenarios"]))
    for scenario_id, legs, key, cars, expected in data["scenarios"]:
        got = through_verdict(data, legs, key, cars)
        if got != expected:
            problems.append("scenario %s gives %s, not %s" % (scenario_id, got, expected))
    got_cases = standard_cases(data)
    if len(got_cases) != 16:
        problems.append("there are %d standard cases, not 16" % len(got_cases))
    if got_cases != EXPECTED_CASES:
        for (case_id, value), (_, want) in zip(got_cases, EXPECTED_CASES):
            if value != want:
                problems.append("case %s gives %d, not %d" % (case_id, value, want))
    return problems


def has_pending(data, key):
    return any(f[0] == key and f[1] == "pendingAssumption" for f in data["facts"])


SWIFT_FORBIDDEN_TYPES = re.compile(r"\b(Double|Float|Float32|Float64|Float80|CGFloat|Decimal)\b")
SWIFT_TYPE_DECL = re.compile(r"^\s*(?:public\s+|internal\s+)?(?:struct|enum|class|final\s+class|protocol|actor)\s+([A-Za-z_][A-Za-z0-9_]*)", re.M)


def check_swift():
    problems = []
    for path in (SWIFT_SPEC, SWIFT_ENGINE, SWIFT_TESTS):
        if not path.exists():
            problems.append("%s is missing" % path.name)
            continue
        text = path.read_text(encoding="utf-8")
        if "$" in text:
            problems.append("%s has a dollar sign" % path.name)
        if SWIFT_FORBIDDEN_TYPES.search(text):
            problems.append("%s names a floating-point type" % path.name)
        imports = sorted(set(re.findall(r"^\s*(?:@testable\s+)?import\s+(\w+)", text, re.M)))
        allowed = {"Foundation"} if path != SWIFT_TESTS else {"Foundation", "GamePresentation", "XCTest"}
        if not set(imports) <= allowed:
            problems.append("%s imports %s" % (path.name, ",".join(imports)))
        if path != SWIFT_TESTS:
            for name in SWIFT_TYPE_DECL.findall(text):
                if not name.startswith("NagoyaWave2"):
                    problems.append("%s declares %s, not a NagoyaWave2 type" % (path.name, name))
    if SWIFT_ENGINE.exists():
        text = SWIFT_ENGINE.read_text(encoding="utf-8")
        found = re.search(r"canonicalDigest:\s*UInt64\s*=\s*0x([0-9A-Fa-f_]+)", text)
        if found is None:
            problems.append("the Swift engine pins no canonicalDigest")
        elif int(found.group(1).replace("_", ""), 16) != DIGEST_PINNED:
            problems.append("the Swift engine pins 0x%s, the audit 0x%016X" % (found.group(1), DIGEST_PINNED))
    return problems


def run_check():
    data = default_data()
    problems = check_data(data)
    got = digest(data)
    if got != DIGEST_PINNED:
        problems.append("canonical digest is 0x%016X, pinned 0x%016X" % (got, DIGEST_PINNED))
    problems += check_swift()
    for problem in problems:
        print("problem:", problem)
    pending = sum(1 for f in data["facts"] if f[1] == "pendingAssumption")
    print("decision %d: %d lines, %d neighbours, %d trains, %d scenarios, 16 cases, %d pending, digest 0x%016X, %d problems"
          % (DECISION, len(data["lines"]), len(data["neighbours"]), len(data["trains"]), len(data["scenarios"]),
             pending, got, len(problems)))
    return 1 if problems else 0


def run_selftest():
    failures = []

    def expect_problem(label, mutate):
        data = default_data()
        mutate(data)
        if not check_data(data):
            failures.append(label)

    if fnv1a64("") != 0xCBF29CE484222325 or fnv1a64("a") != 0xAF63DC4C8601EC8C:
        failures.append("fnv1a64 known values")
    if headway_tenth_min(13) != 46 or headway_tenth_min(7) != 86 or headway_tenth_min(11) != 55:
        failures.append("headway half-up")

    def single_gauge_subway(data):
        line_by_id(data, "nagoyasubway:S")["traction"] = "standardDc600ThirdRail"
    expect_problem("subway written as one gauge", single_gauge_subway)

    def wide_tunnel(data):
        line_by_id(data, "nagoyasubway:T")["maxCarWidthMm"] = 3000
    expect_problem("subway tunnel widened to JR size", wide_tunnel)

    def narrow_jr(data):
        train_by_key(data, "jrcentral-313")["widthMm"] = 2740
    expect_problem("JR 313 narrowed to fit", narrow_jr)

    def wire_on_takayama(data):
        line_by_id(data, "jrcentral:CG")["traction"] = "capeDc1500Overhead"
    expect_problem("Takayama line given a wire", wire_on_takayama)

    def kintetsu_third_rail(data):
        train_by_key(data, "kintetsu-nagoya-commuter")["propulsion"] = "dc600ThirdRailShoe"
    expect_problem("Kintetsu train given a shoe", kintetsu_third_rail)

    def drop_junction(data):
        data["junctions"] = [j for j in data["junctions"] if j[0] != "上小田井"]
    expect_problem("Kamiotai junction dropped", drop_junction)

    def drop_pending(data):
        data["facts"] = [f for f in data["facts"] if f[0] != "line.jrcentral:CG.stationCount"]
    expect_problem("pending item dropped", drop_pending)

    def change_tph(data):
        line_by_id(data, "nagoyasubway:K")["peak"][0]["tph"] = 8
    expect_problem("Kamiiida peak changed", change_tph)

    def subway_diesel_allowed(data):
        line_by_id(data, "nagoyasubway:K")["combustionBan"] = False
    expect_problem("diesel let into the subway", subway_diesel_allowed)

    base = digest(default_data())
    moved = default_data()
    moved["trains"][0]["widthMm"] += 1
    if digest(moved) == base:
        failures.append("digest ignores a width")

    # A route through the Sakura-dori line has no junction.
    if not through_verdict(default_data(), ["nagoyasubway:S", "meitetsu:IY"], "nagoyasubway-6000", 5).startswith("rejected:junction:"):
        failures.append("missing junction accepted")

    for label in failures:
        print("selftest failed:", label)
    print("selftest: %d failures" % len(failures))
    return 1 if failures else 0


def run_pending():
    data = default_data()
    items = [{"key": k, "note": n} for k, e, n in data["facts"] if e == "pendingAssumption"]
    print(json.dumps({"decision": DECISION, "task": TASK, "pending": items}, ensure_ascii=False, indent=2))
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    group.add_argument("--digest", action="store_true")
    args = parser.parse_args(argv)
    if args.check:
        return run_check()
    if args.selftest:
        return run_selftest()
    if args.pending:
        return run_pending()
    print("0x%016X" % digest(default_data()))
    for line in canonical_lines(default_data()):
        print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
