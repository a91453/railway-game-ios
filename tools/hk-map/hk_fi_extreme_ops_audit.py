#!/usr/bin/env python3
"""Decision 1544: audit of the Hong Kong typhoon / black rainstorm and Finland extreme winter operations contract.

Reads, as text and without building anything:

- `Sources/GamePresentation/HkFiExtremeOpsSpec.swift` (the constants, the
  valid tropical cyclone signal codes, the pending assumptions, the twelve
  scenarios and the sixteen worked cases with their expected lines);
- `Sources/GamePresentation/HkFiExtremeOpsEngine.swift` (its imports, that
  it has no floating point, and the formulas it must keep);
- `docs/decisions/1544.md` (its heading, its constant table, the scenario
  rows, the sixteen lines and the sections the decision must have);

then recomputes every worked case with the same integer rules (division
truncating toward zero, as Swift's `/` on `Int`) and compares the lines word
for word with the Swift registry and the decision.

Usage:
    python3 -I tools/hk-map/hk_fi_extreme_ops_audit.py --check
    python3 -I tools/hk-map/hk_fi_extreme_ops_audit.py --selftest
    python3 -I tools/hk-map/hk_fi_extreme_ops_audit.py --pending
    python3 -I tools/hk-map/hk_fi_extreme_ops_audit.py --lines

Only the Python standard library.
"""

from __future__ import annotations

import argparse
import itertools
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SPEC = ROOT / "Sources/GamePresentation/HkFiExtremeOpsSpec.swift"
ENGINE = ROOT / "Sources/GamePresentation/HkFiExtremeOpsEngine.swift"
DECISION = ROOT / "docs/decisions/1544.md"

HEADING = (
    "### 1544. 香港八號風球退避縮段運行與芬蘭嚴寒轉轍器加熱／除雪降級運轉契約"
    "（HK-FI-EXTREME-OPS-SPEC）"
)

INT = r"-?\d[\d_]*"

# name: (value, unit, provenance). The audit's own copy: a value changed in
# the Swift registry alone is a difference, not a new truth.
CONSTANTS = {
    "permilleScale": (1_000, "permille", "exactMath"),
    "normalHeadwayMultiplierPermille": (1_000, "permille", "exactMath"),
    "t8HeadwayMultiplierPermille": (1_500, "permille", "gameDefault"),
    "t8OpenAirSpeedCapKmh": (60, "kmh", "gameDefault"),
    "t8SeaCrossingSpeedCapKmh": (40, "kmh", "gameDefault"),
    "t9UndergroundHeadwayMultiplierPermille": (2_000, "permille", "gameDefault"),
    "t10UndergroundHeadwayMultiplierPermille": (2_500, "permille", "gameDefault"),
    "shelterRunSpeedCapKmh": (40, "kmh", "gameDefault"),
    "blackRainstormMmPerHour": (70, "mmPerHour", "gameDefault"),
    "floodAlertDepthMm": (50, "mm", "gameDefault"),
    "lowLyingTunnelSpeedCapKmh": (40, "kmh", "gameDefault"),
    "blackRainOpenAirSpeedCapKmh": (60, "kmh", "gameDefault"),
    "blackRainHeadwayMultiplierPermille": (1_250, "permille", "gameDefault"),
    "extremeColdTempC": (-20, "tempC", "gameDefault"),
    "extremeColdHeadwayMultiplierPermille": (1_200, "permille", "gameDefault"),
    "pointLockTempC": (-15, "tempC", "gameDefault"),
    "pointFreezeLimitTempC": (-25, "tempC", "gameDefault"),
    "frozenPointsSpeedCapKmh": (40, "kmh", "gameDefault"),
    "heaterOverwhelmedTempC": (-30, "tempC", "gameDefault"),
    "snowSafetyLimitCm": (25, "cm", "gameDefault"),
    "snowUnclearedSpeedCapKmh": (30, "kmh", "gameDefault"),
    "snowStandbyLimitCm": (40, "cm", "gameDefault"),
    "snowMeltContradictionTempC": (10, "tempC", "gameDefault"),
    "minPlausibleTempC": (-60, "tempC", "gameDefault"),
    "maxPlausibleTempC": (50, "tempC", "gameDefault"),
    "maxLineSpeedKmh": (350, "kmh", "gameDefault"),
}

VALID_SIGNAL_CODES = [0, 1, 3, 8, 9, 10]

# id: (provenance, constant names). Every gameDefault constant sits in
# exactly one gameDefault assumption.
ASSUMPTIONS = {
    "A01": ("exactMath", ["permilleScale"]),
    "A02": ("exactMath", ["normalHeadwayMultiplierPermille"]),
    "A03": ("gameDefault", ["t8HeadwayMultiplierPermille", "t8OpenAirSpeedCapKmh", "t8SeaCrossingSpeedCapKmh"]),
    "A04": ("gameDefault", ["t9UndergroundHeadwayMultiplierPermille", "t10UndergroundHeadwayMultiplierPermille",
                            "shelterRunSpeedCapKmh"]),
    "A05": ("gameDefault", ["blackRainstormMmPerHour", "floodAlertDepthMm", "lowLyingTunnelSpeedCapKmh",
                            "blackRainOpenAirSpeedCapKmh", "blackRainHeadwayMultiplierPermille"]),
    "A06": ("gameDefault", ["extremeColdTempC", "extremeColdHeadwayMultiplierPermille", "pointLockTempC"]),
    "A07": ("gameDefault", ["pointFreezeLimitTempC", "frozenPointsSpeedCapKmh", "heaterOverwhelmedTempC"]),
    "A08": ("gameDefault", ["snowSafetyLimitCm", "snowUnclearedSpeedCapKmh", "snowStandbyLimitCm"]),
    "A09": ("gameDefault", ["snowMeltContradictionTempC", "minPlausibleTempC", "maxPlausibleTempC",
                            "maxLineSpeedKmh"]),
}

REGIONS = ("hongKong", "finland")
EXPOSURES = ("undergroundTunnel", "crossHarbourTunnel", "atGrade", "elevatedViaduct", "seaCrossingBridge")
UNDERGROUND = ("undergroundTunnel", "crossHarbourTunnel")
RULES = ("typhoonSignal", "blackRainstorm", "winterPoints", "snowplowGuard", "sensorGuard")

# The engine's flags, in the order the engine lists them.
FLAGS = [
    "t3Standby", "t8ReducedService", "openAirWithdrawal", "dischargeAtCurrentStation", "proceedToShelter",
    "undergroundCoreRetained", "shortFormationShuttle", "blackRainstorm", "floodgateClosureAdvised",
    "lowLyingTunnelSpeedCap", "extremeCold", "pointHeaterFailed", "heaterOverwhelmed", "pointsLockedMainLine",
    "divergingRouteRefused", "pointsFrozenLimit", "snowOverSafetyLimit", "snowplowLeads", "standbyForSnowplow",
    "rejectInvalidSignalCode", "rejectNegativeReading", "rejectTemperatureOutOfRange", "rejectSnowInHongKong",
    "rejectSignalOutsideHongKong", "rejectSnowAboveMeltPoint", "rejectInvalidLineSpeed", "rejectEmptyLineLength",
]
REJECT_FLAGS = [f for f in FLAGS if f.startswith("reject")]

INPUT_FIELDS = [
    "region", "exposure", "signalCode", "rainfallMmPerHour", "lowLyingStation", "stationWaterDepthMm", "tempC",
    "snowDepthCm", "snowCleared", "pointHeaterOperational", "divergingRouteRequested", "lineSpeedKmh",
    "undergroundLengthM", "openAirLengthM",
]

# Formulas the engine must keep, as written there.
ENGINE_FORMULAS = [
    "input.undergroundLengthM * Spec.permilleScale / total",
    "routeSharePermille * Spec.permilleScale / serviceHeadway",
    "if input.signalCode >= 9 {",
    "routeSharePermille = undergroundShare",
    "speed = min(speed, Spec.shelterRunSpeedCapKmh)",
    "if input.rainfallMmPerHour >= Spec.blackRainstormMmPerHour {",
    "if input.lowLyingStation && input.stationWaterDepthMm >= Spec.floodAlertDepthMm {",
    "input.exposure == .crossHarbourTunnel || (input.exposure == .undergroundTunnel && input.lowLyingStation)",
    "if input.tempC <= Spec.extremeColdTempC {",
    "let snowOver = input.snowDepthCm > Spec.snowSafetyLimitCm && !input.snowCleared",
    "input.pointHeaterOperational && input.tempC <= Spec.heaterOverwhelmedTempC && snowOver",
    "if heaterEffectivelyFailed && input.tempC < Spec.pointLockTempC {",
    "if input.tempC <= Spec.pointFreezeLimitTempC {",
    "if input.snowDepthCm >= Spec.snowStandbyLimitCm {",
    "if input.snowDepthCm > 0 && input.tempC >= Spec.snowMeltContradictionTempC {",
]

# Phrases the decision must have.
DECISION_PHRASES = [
    "舊版功能與外部專案查核",
    "1492",
    "1542",
    "決策 162",
    "`Map3DWeather`",
    "exactMath",
    "gameDefault",
    "T3",
    "T8",
    "T9",
    "T10",
    "70 mm",
    "40 km/h",
    "-15 °C",
    "-25 °C",
    "-30 °C",
    "25 cm",
    "30 km/h",
    "shelterWithdrawal",
    "undergroundCoreOnly",
    "rejectedSensorConflict",
    "pointsLockedMainLine",
    "floodgateClosureAdvised",
    "standbyForSnowplow",
    "Python 標準庫",
]


# MARK: - Integer arithmetic (the engine's, in Python)


def tdiv(a: int, b: int) -> int:
    """Division truncating toward zero, as Swift's `/` on `Int`."""
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b >= 0) else -q


def c(name: str) -> int:
    return CONSTANTS[name][0]


def evaluate(i: dict, mutant: str = "") -> dict:
    """The engine's rules. `mutant` names a deliberate fault for the selftest."""
    reasons = []
    if i["signalCode"] not in VALID_SIGNAL_CODES:
        reasons.append("rejectInvalidSignalCode")
    if min(i["rainfallMmPerHour"], i["stationWaterDepthMm"], i["snowDepthCm"], i["undergroundLengthM"],
           i["openAirLengthM"]) < 0:
        reasons.append("rejectNegativeReading")
    if not (c("minPlausibleTempC") <= i["tempC"] <= c("maxPlausibleTempC")):
        reasons.append("rejectTemperatureOutOfRange")
    if i["region"] == "hongKong" and i["snowDepthCm"] > 0 and mutant != "acceptSnowInHongKong":
        reasons.append("rejectSnowInHongKong")
    if i["region"] == "finland" and i["signalCode"] != 0:
        reasons.append("rejectSignalOutsideHongKong")
    if i["snowDepthCm"] > 0 and i["tempC"] >= c("snowMeltContradictionTempC"):
        reasons.append("rejectSnowAboveMeltPoint")
    if not (1 <= i["lineSpeedKmh"] <= c("maxLineSpeedKmh")):
        reasons.append("rejectInvalidLineSpeed")
    if i["undergroundLengthM"] + i["openAirLengthM"] <= 0:
        reasons.append("rejectEmptyLineLength")
    if reasons:
        return {"status": "rejectedSensorConflict", "speed": 0, "scope": "heldPendingVerification", "headway": 0,
                "underground": 0, "capacity": 0, "flags": reasons}

    total = i["undergroundLengthM"] + i["openAirLengthM"]
    underground_share = tdiv(i["undergroundLengthM"] * c("permilleScale"), total)
    speed = i["lineSpeedKmh"]
    service_headway = c("normalHeadwayMultiplierPermille")
    route_share = c("permilleScale")
    status = "normal"
    scope = "fullNetwork"
    carries = True
    flags = set()
    open_air = i["exposure"] not in UNDERGROUND

    if i["region"] == "hongKong":
        sig = i["signalCode"]
        if sig == 3:
            flags.add("t3Standby")
        if sig == 8:
            flags.add("t8ReducedService")
            service_headway = max(service_headway, c("t8HeadwayMultiplierPermille"))
            if i["exposure"] == "seaCrossingBridge":
                speed = min(speed, c("t8SeaCrossingSpeedCapKmh"))
            elif open_air:
                speed = min(speed, c("t8OpenAirSpeedCapKmh"))
            status, scope = "reducedService", "limitedService"
        if sig >= 9 and mutant != "t9KeepsOpenAir":
            route_share = underground_share
            mult = c("t10UndergroundHeadwayMultiplierPermille") if sig == 10 else c("t9UndergroundHeadwayMultiplierPermille")
            if mutant == "t10UsesT9Headway":
                mult = c("t9UndergroundHeadwayMultiplierPermille")
            service_headway = max(service_headway, mult)
            if open_air and mutant != "bridgeCountsAsUnderground":
                flags.update(["openAirWithdrawal", "dischargeAtCurrentStation", "proceedToShelter"])
                status, scope = "shelterWithdrawal", "withdrawToShelter"
                speed = min(speed, c("shelterRunSpeedCapKmh"))
                carries = False
            else:
                flags.update(["undergroundCoreRetained", "shortFormationShuttle"])
                status, scope = "undergroundCoreOnly", "undergroundShuttleOnly"
        black_at = c("blackRainstormMmPerHour") + (1 if mutant == "blackRainStrict" else 0)
        if i["rainfallMmPerHour"] >= black_at:
            flags.add("blackRainstorm")
            if i["lowLyingStation"] and i["stationWaterDepthMm"] >= c("floodAlertDepthMm") and mutant != "noFloodgate":
                flags.add("floodgateClosureAdvised")
            service_headway = max(service_headway, c("blackRainHeadwayMultiplierPermille"))
            if status != "shelterWithdrawal":
                if i["exposure"] == "crossHarbourTunnel" or (i["exposure"] == "undergroundTunnel" and i["lowLyingStation"]):
                    if mutant != "noTunnelCap":
                        speed = min(speed, c("lowLyingTunnelSpeedCapKmh"))
                        flags.add("lowLyingTunnelSpeedCap")
                elif open_air:
                    speed = min(speed, c("blackRainOpenAirSpeedCapKmh"))
                if status == "normal":
                    status, scope = "reducedService", "limitedService"
    else:
        lock_temp = c("pointLockTempC") + (1 if mutant == "lockInclusive" else 0)
        if i["tempC"] <= c("extremeColdTempC"):
            flags.add("extremeCold")
            service_headway = max(service_headway, c("extremeColdHeadwayMultiplierPermille"))
        if open_air or mutant == "winterRulesUnderground":
            snow_limit = c("snowSafetyLimitCm") - (1 if mutant == "snowInclusive" else 0)
            snow_over = i["snowDepthCm"] > snow_limit and (not i["snowCleared"] or mutant == "ignoreCleared")
            heater_failed = not i["pointHeaterOperational"]
            overwhelmed = (i["pointHeaterOperational"] and i["tempC"] <= c("heaterOverwhelmedTempC") and snow_over
                           and mutant != "noOverwhelm")
            if heater_failed:
                flags.add("pointHeaterFailed")
            if overwhelmed:
                flags.add("heaterOverwhelmed")
            if (heater_failed or overwhelmed) and i["tempC"] < lock_temp:
                flags.add("pointsLockedMainLine")
                scope = "mainLineThroughOnly"
                if i["divergingRouteRequested"] and mutant != "allowDiverging":
                    flags.add("divergingRouteRefused")
                if i["tempC"] <= c("pointFreezeLimitTempC"):
                    flags.add("pointsFrozenLimit")
                    if mutant != "noFrozenCap":
                        speed = min(speed, c("frozenPointsSpeedCapKmh"))
            if snow_over:
                flags.add("snowOverSafetyLimit")
                if i["snowDepthCm"] >= c("snowStandbyLimitCm") and mutant != "noStandby":
                    flags.add("standbyForSnowplow")
                    status, scope = "snowStandby", "standbyForSnowplow"
                    speed = 0
                    route_share = 0
                    carries = False
                else:
                    flags.add("snowplowLeads")
                    speed = min(speed, c("snowUnclearedSpeedCapKmh"))
        if status == "normal" and flags:
            status = "winterDegraded"

    if mutant == "speedAboveLine":
        speed = speed + 1
    headway = service_headway if carries else 0
    if mutant == "withdrawalKeepsHeadway":
        headway = service_headway
    capacity = tdiv(route_share * c("permilleScale"), service_headway)
    return {"status": status, "speed": speed, "scope": scope, "headway": headway, "underground": underground_share,
            "capacity": capacity, "flags": [f for f in FLAGS if f in flags]}


def summary(r: dict) -> str:
    flags = ",".join(r["flags"]) if r["flags"] else "-"
    return (f"status={r['status']} speed={r['speed']} scope={r['scope']} headway={r['headway']} "
            f"underground={r['underground']} capacity={r['capacity']} flags={flags}")


def case_line(case_id: str, i: dict, mutant: str = "") -> str:
    return f"{case_id} {summary(evaluate(i, mutant))}"


# MARK: - Invariants (each must hold for every input of the grid)


def _inv_speed_within_line(i, r):
    return r["speed"] <= i["lineSpeedKmh"]


def _inv_rejected_is_inert(i, r):
    if r["status"] != "rejectedSensorConflict":
        return True
    return (r["speed"], r["headway"], r["capacity"], r["scope"]) == (0, 0, 0, "heldPendingVerification") and \
        all(f in REJECT_FLAGS for f in r["flags"]) and r["flags"]


def _inv_reject_flags_only_when_rejected(i, r):
    has = any(f in REJECT_FLAGS for f in r["flags"])
    return has == (r["status"] == "rejectedSensorConflict")


def _inv_hk_snow_rejected(i, r):
    return not (i["region"] == "hongKong" and i["snowDepthCm"] > 0) or r["status"] == "rejectedSensorConflict"


def _inv_t9_open_air_withdraws(i, r):
    if r["status"] == "rejectedSensorConflict" or i["region"] != "hongKong" or i["signalCode"] < 9:
        return True
    if i["exposure"] in UNDERGROUND:
        return r["status"] == "undergroundCoreOnly" and r["headway"] > 0
    return r["status"] == "shelterWithdrawal" and r["headway"] == 0 and r["speed"] <= c("shelterRunSpeedCapKmh")


def _inv_t10_sparser_than_t9(i, r):
    if r["status"] != "undergroundCoreOnly" or i["signalCode"] != 10:
        return True
    return r["headway"] >= c("t10UndergroundHeadwayMultiplierPermille")


def _inv_t8_never_withdraws(i, r):
    if r["status"] == "rejectedSensorConflict" or i["signalCode"] != 8:
        return True
    return r["status"] == "reducedService" and r["headway"] >= c("t8HeadwayMultiplierPermille")


def _inv_capacity_is_share_over_headway(i, r):
    if r["status"] in ("rejectedSensorConflict", "snowStandby"):
        return r["capacity"] == 0
    if i["region"] == "hongKong" and i["signalCode"] >= 9:
        return r["capacity"] <= r["underground"]
    return r["capacity"] <= c("permilleScale")


def _inv_black_rain_flag(i, r):
    if r["status"] == "rejectedSensorConflict" or i["region"] != "hongKong":
        return "blackRainstorm" not in r["flags"]
    return ("blackRainstorm" in r["flags"]) == (i["rainfallMmPerHour"] >= c("blackRainstormMmPerHour"))


def _inv_floodgate_needs_black_and_water(i, r):
    if "floodgateClosureAdvised" not in r["flags"]:
        return not (r["status"] != "rejectedSensorConflict" and i["region"] == "hongKong"
                    and i["rainfallMmPerHour"] >= c("blackRainstormMmPerHour") and i["lowLyingStation"]
                    and i["stationWaterDepthMm"] >= c("floodAlertDepthMm"))
    return i["lowLyingStation"] and i["stationWaterDepthMm"] >= c("floodAlertDepthMm")


def _inv_low_tunnel_cap(i, r):
    if "lowLyingTunnelSpeedCap" not in r["flags"]:
        return not (r["status"] in ("reducedService", "undergroundCoreOnly") and "blackRainstorm" in r["flags"]
                    and i["exposure"] == "crossHarbourTunnel")
    return r["speed"] <= c("lowLyingTunnelSpeedCapKmh")


def _inv_locked_points_refuse_diverging(i, r):
    if "pointsLockedMainLine" not in r["flags"]:
        return "divergingRouteRefused" not in r["flags"]
    return ("divergingRouteRefused" in r["flags"]) == i["divergingRouteRequested"] and i["tempC"] < c("pointLockTempC")


def _inv_heater_failure_locks_below_minus15(i, r):
    if r["status"] == "rejectedSensorConflict" or i["region"] != "finland" or i["exposure"] in UNDERGROUND:
        return True
    if not i["pointHeaterOperational"] and i["tempC"] < c("pointLockTempC"):
        return "pointsLockedMainLine" in r["flags"]
    if i["pointHeaterOperational"] and i["tempC"] > c("heaterOverwhelmedTempC"):
        return "pointsLockedMainLine" not in r["flags"]
    snow_over = i["snowDepthCm"] > c("snowSafetyLimitCm") and not i["snowCleared"]
    if i["pointHeaterOperational"] and snow_over:
        return "pointsLockedMainLine" in r["flags"] and "heaterOverwhelmed" in r["flags"]
    return True


def _inv_frozen_cap(i, r):
    if "pointsFrozenLimit" not in r["flags"]:
        return True
    return r["speed"] <= c("frozenPointsSpeedCapKmh") and i["tempC"] <= c("pointFreezeLimitTempC")


def _inv_snow_cap(i, r):
    if r["status"] == "rejectedSensorConflict" or i["region"] != "finland" or i["exposure"] in UNDERGROUND:
        return "snowOverSafetyLimit" not in r["flags"] or i["region"] == "finland"
    over = i["snowDepthCm"] > c("snowSafetyLimitCm") and not i["snowCleared"]
    if not over:
        return "snowOverSafetyLimit" not in r["flags"]
    if i["snowDepthCm"] >= c("snowStandbyLimitCm"):
        return r["status"] == "snowStandby" and r["speed"] == 0 and r["headway"] == 0
    return r["speed"] <= c("snowUnclearedSpeedCapKmh") and "snowplowLeads" in r["flags"]


def _inv_underground_winter_sheltered(i, r):
    if i["region"] != "finland" or i["exposure"] not in UNDERGROUND:
        return True
    return not any(f in r["flags"] for f in ("pointsLockedMainLine", "snowOverSafetyLimit", "pointHeaterFailed"))


def _inv_region_rules_stay_home(i, r):
    hk = {"t3Standby", "t8ReducedService", "openAirWithdrawal", "undergroundCoreRetained", "blackRainstorm"}
    fi = {"extremeCold", "pointHeaterFailed", "pointsLockedMainLine", "snowOverSafetyLimit"}
    own = hk if i["region"] == "finland" else fi
    return not any(f in own for f in r["flags"])


def _inv_flags_sorted_unique(i, r):
    idx = [FLAGS.index(f) for f in r["flags"]]
    return idx == sorted(set(idx))


INVARIANTS = [
    ("speed never above the line's speed", _inv_speed_within_line),
    ("a rejected reading runs nothing", _inv_rejected_is_inert),
    ("reject flags exactly when rejected", _inv_reject_flags_only_when_rejected),
    ("snow in Hong Kong is rejected", _inv_hk_snow_rejected),
    ("T9/T10 withdraws open air and keeps underground", _inv_t9_open_air_withdraws),
    ("T10 underground headway at least its multiplier", _inv_t10_sparser_than_t9),
    ("T8 reduces and never withdraws", _inv_t8_never_withdraws),
    ("capacity bounded by retained share", _inv_capacity_is_share_over_headway),
    ("black rainstorm flag at 70 mm/h in Hong Kong only", _inv_black_rain_flag),
    ("floodgate needs black rain, low station and water", _inv_floodgate_needs_black_and_water),
    ("cross-harbour tunnel capped in black rain", _inv_low_tunnel_cap),
    ("locked points refuse a diverging route", _inv_locked_points_refuse_diverging),
    ("failed heater below -15 locks the points", _inv_heater_failure_locks_below_minus15),
    ("frozen points cap the speed at -25 or colder", _inv_frozen_cap),
    ("uncleared snow over 25 cm caps or holds", _inv_snow_cap),
    ("underground points are sheltered from winter", _inv_underground_winter_sheltered),
    ("each region's rules stay in that region", _inv_region_rules_stay_home),
    ("flags sorted and unique", _inv_flags_sorted_unique),
]

MUTANTS = [
    "acceptSnowInHongKong", "t9KeepsOpenAir", "t10UsesT9Headway", "bridgeCountsAsUnderground", "blackRainStrict",
    "noFloodgate", "noTunnelCap", "lockInclusive", "winterRulesUnderground", "snowInclusive", "ignoreCleared",
    "noOverwhelm", "allowDiverging", "noFrozenCap", "noStandby", "speedAboveLine", "withdrawalKeepsHeadway",
]


def grid() -> list:
    """A grid of inputs around every threshold of the contract."""
    out = []
    base = {"region": "hongKong", "exposure": "atGrade", "signalCode": 0, "rainfallMmPerHour": 0,
            "lowLyingStation": False, "stationWaterDepthMm": 0, "tempC": 25, "snowDepthCm": 0, "snowCleared": True,
            "pointHeaterOperational": True, "divergingRouteRequested": False, "lineSpeedKmh": 120,
            "undergroundLengthM": 4_000, "openAirLengthM": 36_000}
    for exp, sig, rain, low, water in itertools.product(EXPOSURES, (0, 1, 2, 3, 8, 9, 10), (0, 69, 70, 120),
                                                        (False, True), (0, 49, 50)):
        out.append(dict(base, exposure=exp, signalCode=sig, rainfallMmPerHour=rain, lowLyingStation=low,
                        stationWaterDepthMm=water))
    for speed in (30, 50, 300):
        out.append(dict(base, signalCode=8, rainfallMmPerHour=80, lineSpeedKmh=speed))
    out.append(dict(base, snowDepthCm=3))
    out.append(dict(base, snowDepthCm=3, tempC=5))
    out.append(dict(base, undergroundLengthM=0, openAirLengthM=0))
    out.append(dict(base, tempC=51))
    fbase = dict(base, region="finland", tempC=-10, lineSpeedKmh=160, undergroundLengthM=0, openAirLengthM=200_000)
    for exp, temp, snow, cleared, heater, div in itertools.product(
            ("atGrade", "undergroundTunnel", "elevatedViaduct"), (-31, -30, -26, -25, -21, -20, -16, -15, -5),
            (0, 25, 26, 39, 40, 60), (False, True), (False, True), (False, True)):
        out.append(dict(fbase, exposure=exp, tempC=temp, snowDepthCm=snow, snowCleared=cleared,
                        pointHeaterOperational=heater, divergingRouteRequested=div))
    for speed in (20, 35, 0, 351):
        out.append(dict(fbase, tempC=-28, pointHeaterOperational=False, snowDepthCm=30, snowCleared=False,
                        lineSpeedKmh=speed))
    out.append(dict(fbase, signalCode=8))
    out.append(dict(fbase, snowDepthCm=5, tempC=12))
    out.append(dict(fbase, rainfallMmPerHour=-1))
    out.append(dict(fbase, tempC=-61))
    return out


def invariant_failures(mutant: str = "", inputs: list | None = None) -> list:
    failures = []
    for i in inputs if inputs is not None else grid():
        r = evaluate(i, mutant)
        for name, fn in INVARIANTS:
            if not fn(i, r):
                failures.append((name, i))
    return failures


# MARK: - Parsing the sources


def parse_value(raw: str):
    raw = raw.strip()
    if raw in ("true", "false"):
        return raw == "true"
    if raw.startswith("."):
        return raw[1:]
    if re.fullmatch(INT, raw):
        return int(raw.replace("_", ""))
    raise ValueError(f"cannot read value {raw!r}")


def parse_static_lets(spec: str) -> dict:
    return {m.group(1): int(m.group(2).replace("_", ""))
            for m in re.finditer(rf"^\s*public static let (\w+) = ({INT})\s*$", spec, re.M)}


def parse_constant_table(spec: str) -> list:
    return re.findall(r'\.init\(name: "(\w+)", value: (\w+), unit: \.(\w+), provenance: \.(\w+)\)', spec)


def parse_signal_codes(spec: str) -> list:
    m = re.search(r"public static let validSignalCodes: \[Int\] = \[([^\]]*)\]", spec)
    if not m:
        return []
    return [int(x) for x in re.findall(r"-?\d+", m.group(1))]


def parse_assumptions(spec: str) -> dict:
    out = {}
    pattern = (r'\.init\(id: "(A\d\d)", provenance: \.(\w+), titleZh: "([^"]*)",\s*'
               r'constantNames: \[([^\]]*)\]\)')
    for m in re.finditer(pattern, spec):
        out.setdefault(m.group(1), []).append((m.group(2), re.findall(r'"(\w+)"', m.group(4)), m.group(3)))
    return out


def parse_scenarios(spec: str) -> list:
    pattern = (r'\.init\(id: "(S\d\d)", region: \.(\w+), rule: \.(\w+), titleZh: "([^"]*)",\s*'
               r'titleEn: "([^"]*)", caseIDs: \[([^\]]*)\]\)')
    out = []
    for m in re.finditer(pattern, spec):
        out.append({"id": m.group(1), "region": m.group(2), "rule": m.group(3), "titleZh": m.group(4),
                    "titleEn": m.group(5), "caseIDs": re.findall(r'"(C\d\d)"', m.group(6))})
    return out


def parse_cases(spec: str) -> list:
    pattern = (r'id: "(C\d\d)", scenarioID: "(S\d\d)",\s*input: \.init\((.*?)\),\s*'
               r'expectedLine: "([^"]*)"')
    out = []
    for m in re.finditer(pattern, spec, re.S):
        args = {}
        for arg in re.finditer(r"(\w+): ([^,()]+)", m.group(3)):
            args[arg.group(1)] = parse_value(arg.group(2))
        out.append({"id": m.group(1), "scenario": m.group(2), "input": args, "expected": m.group(4)})
    return out


def parse_decision_table(md: str) -> dict:
    rows = {}
    for m in re.finditer(rf"^\| `(\w+)` \| ({INT}) \| (\w+) \| (exactMath|gameDefault) \|", md, re.M):
        rows[m.group(1)] = (int(m.group(2).replace("_", "")), m.group(3), m.group(4))
    return rows


def parse_decision_lines(md: str) -> list:
    lines = []
    inside = False
    for line in md.splitlines():
        if line.startswith("```"):
            inside = not inside
            continue
        if inside and re.match(r"C\d\d ", line):
            lines.append(line)
    return lines


def pending_section(md: str) -> str:
    m = re.search(r"^## \d+\. 待實機微調（--pending）$(.*?)(?=^## |\Z)", md, re.M | re.S)
    return m.group(1) if m else ""


# MARK: - The check


def read_texts() -> dict:
    def read(path: Path) -> str:
        return path.read_text(encoding="utf-8") if path.exists() else ""

    return {"spec": read(SPEC), "engine": read(ENGINE), "md": read(DECISION)}


def swift_problems(name: str, source: str) -> list:
    problems = []
    imports = re.findall(r"^\s*(?:@\w+\s+)?import\s+(\w+)", source, re.M)
    if imports != ["Foundation"]:
        problems.append(f"{name}: imports {imports}, not only Foundation")
    if re.search(r"\b(Double|Float|CGFloat|Float32|Float64|Decimal)\b", source):
        problems.append(f"{name}: has a floating-point type")
    if re.search(r"\b[0-9]+\.[0-9]+\b", re.sub(r"//.*", "", source)):
        problems.append(f"{name}: has a decimal literal outside comments")
    return problems


def check(texts: dict) -> list:
    problems = []
    spec, engine, md = texts["spec"], texts["engine"], texts["md"]
    problems += swift_problems("spec", spec)
    problems += swift_problems("engine", engine)

    # Constants: the Swift lets, the Swift table and the decision's table.
    lets = parse_static_lets(spec)
    if set(lets) != set(CONSTANTS):
        problems.append(f"spec constants differ: extra {sorted(set(lets) - set(CONSTANTS))}, "
                        f"missing {sorted(set(CONSTANTS) - set(lets))}")
    for name, (value, _, _) in CONSTANTS.items():
        if name in lets and lets[name] != value:
            problems.append(f"spec {name} = {lets[name]}, audit {value}")
    table = parse_constant_table(spec)
    seen = set()
    for name, symbol, unit, provenance in table:
        if name in seen:
            problems.append(f"spec table lists {name} twice")
        seen.add(name)
        if symbol != name:
            problems.append(f"spec table row {name} takes value {symbol}")
        if name not in CONSTANTS:
            problems.append(f"spec table has unknown {name}")
        elif (unit, provenance) != CONSTANTS[name][1:]:
            problems.append(f"spec table {name} is {unit}/{provenance}, audit {CONSTANTS[name][1]}/{CONSTANTS[name][2]}")
    if seen != set(CONSTANTS):
        problems.append(f"spec table misses {sorted(set(CONSTANTS) - seen)}")
    if lets.get("normalHeadwayMultiplierPermille") != lets.get("permilleScale"):
        problems.append("spec: normalHeadwayMultiplierPermille is not permilleScale")
    if not (lets.get("heaterOverwhelmedTempC", 0) < lets.get("pointFreezeLimitTempC", 0)
            < lets.get("extremeColdTempC", 0) < lets.get("pointLockTempC", 0)):
        problems.append("spec: the cold thresholds are out of order")
    if not lets.get("snowSafetyLimitCm", 0) < lets.get("snowStandbyLimitCm", 0):
        problems.append("spec: snowSafetyLimitCm is not under snowStandbyLimitCm")
    if not (lets.get("t8HeadwayMultiplierPermille", 0) <= lets.get("t9UndergroundHeadwayMultiplierPermille", 0)
            <= lets.get("t10UndergroundHeadwayMultiplierPermille", 0)):
        problems.append("spec: T8 <= T9 <= T10 headway multipliers do not hold")
    rows = parse_decision_table(md)
    for name, expected in CONSTANTS.items():
        if rows.get(name) != expected:
            problems.append(f"decision table {name} is {rows.get(name)}, audit {expected}")
    for name in set(rows) - set(CONSTANTS):
        problems.append(f"decision table has unknown {name}")

    # Signal codes.
    if parse_signal_codes(spec) != VALID_SIGNAL_CODES:
        problems.append(f"spec validSignalCodes {parse_signal_codes(spec)}, audit {VALID_SIGNAL_CODES}")

    # Pending assumptions.
    assumptions = parse_assumptions(spec)
    for aid, rows_ in assumptions.items():
        if len(rows_) > 1:
            problems.append(f"spec assumption {aid} listed twice")
    got = {aid: (rows_[0][0], rows_[0][1]) for aid, rows_ in assumptions.items()}
    if got != ASSUMPTIONS:
        problems.append(f"spec pending assumptions differ from the audit's: {sorted(set(got) ^ set(ASSUMPTIONS))} "
                        f"or their contents")
    owners = {}
    for aid, (prov, names) in ASSUMPTIONS.items():
        for name in names:
            owners.setdefault(name, []).append(aid)
            if CONSTANTS[name][2] != prov:
                problems.append(f"audit: {aid} ({prov}) holds {name} ({CONSTANTS[name][2]})")
    for name, (_, _, prov) in CONSTANTS.items():
        if len(owners.get(name, [])) != 1:
            problems.append(f"audit: {name} is in {owners.get(name, [])} assumptions, not one")
    for aid in ASSUMPTIONS:
        if f"| {aid} |" not in md:
            problems.append(f"decision does not list assumption {aid}")

    # Scenarios.
    scenarios = parse_scenarios(spec)
    ids = [s["id"] for s in scenarios]
    if ids != [f"S{n:02d}" for n in range(1, 13)]:
        problems.append(f"scenarios are {ids}, not S01..S12")
    if {s["region"] for s in scenarios} != set(REGIONS):
        problems.append("the scenarios do not cover Hong Kong and Finland")
    if {s["rule"] for s in scenarios} != set(RULES):
        problems.append("the scenarios do not cover every rule")
    for s in scenarios:
        if s["region"] not in REGIONS:
            problems.append(f"{s['id']} has unknown region {s['region']}")
        if s["rule"] not in RULES:
            problems.append(f"{s['id']} has unknown rule {s['rule']}")
        if not s["caseIDs"]:
            problems.append(f"{s['id']} has no case")
        if not s["titleZh"] or not s["titleEn"]:
            problems.append(f"{s['id']} has an empty title")
        if f"| {s['id']} |" not in md:
            problems.append(f"decision does not list {s['id']}")

    # Cases.
    cases = parse_cases(spec)
    case_ids = [x["id"] for x in cases]
    if case_ids != [f"C{n:02d}" for n in range(1, 17)]:
        problems.append(f"cases are {case_ids}, not C01..C16")
    by_scenario = {s["id"]: s for s in scenarios}
    computed = []
    for x in cases:
        if list(x["input"]) != INPUT_FIELDS:
            problems.append(f"{x['id']} input fields {list(x['input'])}, not {INPUT_FIELDS}")
            continue
        if x["input"]["region"] not in REGIONS or x["input"]["exposure"] not in EXPOSURES:
            problems.append(f"{x['id']} has an unknown region or exposure")
            continue
        s = by_scenario.get(x["scenario"])
        if s is None:
            problems.append(f"{x['id']} names unknown scenario {x['scenario']}")
        else:
            if x["id"] not in s["caseIDs"]:
                problems.append(f"{s['id']} does not list {x['id']}")
            if s["region"] != x["input"]["region"]:
                problems.append(f"{x['id']} is set in {x['input']['region']} under a {s['region']} scenario")
        line = case_line(x["id"], x["input"])
        computed.append(line)
        if line != x["expected"]:
            problems.append(f"{x['id']} swift line differs:\n  swift  {x['expected']}\n  python {line}")
    for s in scenarios:
        for cid in s["caseIDs"]:
            if not any(x["id"] == cid and x["scenario"] == s["id"] for x in cases):
                problems.append(f"{s['id']} lists {cid}, which is not its case")

    # The decision.
    first = md.splitlines()[0] if md else ""
    if first != HEADING:
        problems.append("decision heading differs")
    for phrase in DECISION_PHRASES:
        if phrase not in md:
            problems.append(f"decision lacks {phrase!r}")
    md_lines = parse_decision_lines(md)
    if md_lines != computed:
        missing = [line for line in computed if line not in md_lines]
        extra = [line for line in md_lines if line not in computed]
        problems.append(f"decision lines differ: missing {missing}, extra {extra}")
    pending = pending_section(md)
    for name, (_, _, provenance) in CONSTANTS.items():
        if provenance == "gameDefault" and f"`{name}`" not in pending:
            problems.append(f"decision pending list lacks {name}")

    # The engine's formulas.
    for formula in ENGINE_FORMULAS:
        if formula not in engine:
            problems.append(f"engine lacks formula {formula!r}")
    return problems


# MARK: - Selftest


def selftest() -> int:
    texts = read_texts()
    failures = []

    def expect(name, cond):
        if not cond:
            failures.append(name)

    # Arithmetic and rules.
    expect("tdiv truncates toward zero", tdiv(-7, 2) == -3 and tdiv(7, 2) == 3 and tdiv(-7, -2) == 3)
    expect("pristine sources pass", check(texts) == [])
    fails = invariant_failures()
    expect(f"pristine rules hold every invariant ({len(fails)} breaks)", not fails)
    expect("at least 15 invariants", len(INVARIANTS) >= 15)
    expect("grid is wide", len(grid()) > 1_000)

    # Mutants of the rules: each must break an invariant or a worked line.
    cases = parse_cases(texts["spec"])
    mutants_caught = 0
    inputs = grid()
    for mutant in MUTANTS:
        by_invariant = bool(invariant_failures(mutant, inputs))
        by_line = any(case_line(x["id"], x["input"], mutant) != x["expected"] for x in cases)
        if by_invariant or by_line:
            mutants_caught += 1
        else:
            failures.append(f"mutant {mutant}: not caught")
    print(f"invariants: {len(INVARIANTS)} over {len(inputs)} inputs; mutants caught: {mutants_caught}/{len(MUTANTS)}")

    # Tampering with the sources: each must be caught by --check.
    tampers = []

    def tamper(name, key, old, new, count=1):
        tampers.append((name, key, old, new, count))

    for name, (value, _, _) in CONSTANTS.items():
        tamper(f"spec constant {name}", "spec", f"public static let {name} = {value:_}\n",
               f"public static let {name} = {value + 1:_}\n")
    for x in cases:
        bumped = re.sub(r"speed=(\d+)", lambda m: f"speed={int(m.group(1)) + 1}", x["expected"], count=1)
        tamper(f"spec line {x['id']}", "spec", f'"{x["expected"]}"', f'"{bumped}"')
        tamper(f"decision line {x['id']}", "md", f"\n{x['expected']}\n", f"\n{bumped}\n")
    tamper("spec signal codes", "spec", "validSignalCodes: [Int] = [0, 1, 3, 8, 9, 10]",
           "validSignalCodes: [Int] = [0, 1, 3, 8, 9]")
    tamper("spec provenance flip", "spec",
           'name: "pointFreezeLimitTempC", value: pointFreezeLimitTempC, unit: .tempC, provenance: .gameDefault',
           'name: "pointFreezeLimitTempC", value: pointFreezeLimitTempC, unit: .tempC, provenance: .exactMath')
    tamper("spec table row dropped", "spec",
           '        .init(name: "maxLineSpeedKmh", value: maxLineSpeedKmh, unit: .kmh, provenance: .gameDefault),\n', "")
    tamper("spec assumption loses a constant", "spec", '"shelterRunSpeedCapKmh"]', "]")
    tamper("spec assumption provenance", "spec", 'id: "A04", provenance: .gameDefault', 'id: "A04", provenance: .exactMath')
    tamper("spec scenario renumbered", "spec", 'id: "S12", region:', 'id: "S13", region:')
    tamper("spec scenario loses its case", "spec", 'caseIDs: ["C05"]', "caseIDs: []")
    tamper("spec scenario region", "spec", 'id: "S09", region: .finland', 'id: "S09", region: .hongKong')
    tamper("spec case scenario swapped", "spec", 'id: "C12", scenarioID: "S09"', 'id: "C12", scenarioID: "S10"')
    tamper("spec case id duplicated", "spec", 'id: "C16", scenarioID: "S12"', 'id: "C15", scenarioID: "S12"')
    tamper("spec input C01 signal", "spec", "exposure: .seaCrossingBridge, signalCode: 9,",
           "exposure: .seaCrossingBridge, signalCode: 10,")
    tamper("spec input C10 temperature", "spec", "tempC: -28,", "tempC: -24,")
    tamper("spec input C07 water", "spec", "stationWaterDepthMm: 80, tempC: 27", "stationWaterDepthMm: 40, tempC: 27")
    tamper("spec floating point", "spec", "public static let permilleScale = 1_000",
           "public static let permilleScale = 1_000\n    public static let scale: Double = 1")
    tamper("engine imports UIKit", "engine", "import Foundation\n", "import Foundation\nimport UIKit\n")
    tamper("engine decimal literal", "engine", "var speed = input.lineSpeedKmh", "var speed = input.lineSpeedKmh + Int(0.5)")
    for formula in ENGINE_FORMULAS:
        tamper(f"engine formula {formula[:40]}", "engine", formula, formula.replace(" ", "  ", 1))
    tamper("decision heading", "md", HEADING, HEADING.replace("除雪降級", "除雪"))
    tamper("decision table value", "md", "| `snowSafetyLimitCm` | 25 |", "| `snowSafetyLimitCm` | 30 |")
    tamper("decision table provenance", "md", "| `pointLockTempC` | -15 | tempC | gameDefault |",
           "| `pointLockTempC` | -15 | tempC | exactMath |")
    tamper("decision lacks review section", "md", "舊版功能與外部專案查核", "舊版功能查核", count=-1)
    tamper("decision lacks 1542", "md", "1542", "15４2", count=-1)
    tamper("decision lacks 1492", "md", "1492", "14９2", count=-1)
    tamper("decision scenario row", "md", "| S07 |", "| S7 |")
    tamper("decision assumption row", "md", "| A07 |", "| A7 |")
    tamper("decision pending loses a name", "md", "`frozenPointsSpeedCapKmh`、", "")
    tamper("decision pending heading", "md", "## 8. 待實機微調（--pending）", "## 8. 待實機微調")

    caught = 0
    for name, key, old, new, count in tampers:
        if old not in texts[key]:
            failures.append(f"tamper {name}: its text is not in the source")
            continue
        changed = dict(texts)
        changed[key] = texts[key].replace(old, new, count)
        if check(changed):
            caught += 1
        else:
            failures.append(f"tamper {name}: not caught")
    if len(tampers) < 40:
        failures.append(f"only {len(tampers)} tampers, want at least 40")
    print(f"tampers caught: {caught}/{len(tampers)}")
    for failure in failures:
        print(f"FAIL {failure}")
    print("selftest ok" if not failures else f"selftest: {len(failures)} failure(s)")
    return 0 if not failures else 1


# MARK: - Main


def pending() -> int:
    print("gameDefault assumptions still to tune (decision 1544 §8):")
    for aid, (prov, names) in ASSUMPTIONS.items():
        if prov != "gameDefault":
            continue
        values = ", ".join(f"{n}={CONSTANTS[n][0]} {CONSTANTS[n][1]}" for n in names)
        print(f"  {aid} gameDefault: {values}")
    print("exactMath (not tuned, follow from the formulas):")
    for aid, (prov, names) in ASSUMPTIONS.items():
        if prov == "exactMath":
            print(f"  {aid} exactMath: {', '.join(names)}")
    count = sum(1 for v in CONSTANTS.values() if v[2] == "gameDefault")
    print(f"{count} gameDefault constants in "
          f"{sum(1 for v in ASSUMPTIONS.values() if v[0] == 'gameDefault')} assumptions")
    return 0


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true", help="check the registry, engine and decision")
    group.add_argument("--selftest", action="store_true", help="run invariants, mutants and source tampering")
    group.add_argument("--pending", action="store_true", help="list the gameDefault values still to tune")
    group.add_argument("--lines", action="store_true", help="print the sixteen lines as recomputed here")
    args = parser.parse_args(argv)
    if args.check:
        problems = check(read_texts())
        for problem in problems:
            print(f"PROBLEM {problem}")
        print(f"check: {len(problems)} problem(s)")
        return 0 if not problems else 1
    if args.selftest:
        return selftest()
    if args.pending:
        return pending()
    for x in parse_cases(read_texts()["spec"]):
        print(case_line(x["id"], x["input"]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
