#!/usr/bin/env python3
"""Audit decision 1576: the 64 m Morton shadow proxy, body/detail and GPU residency budget contract.

Reads `Sources/GamePresentation/Map3DShadowProxySubgridSpec.swift`,
`Sources/GamePresentation/Map3DShadowProxySubgridEngine.swift` and
`docs/decisions/1576.md` as text, checks the values the contract takes from
`Map3DScene`, `Map3DSeeThrough` and `Map3DSunShadow` are still what those
files declare, recomputes the 12 operating scenarios and the 16 standard
cases with the same integer formulas (an independent copy of the engine),
and compares every line, and their FNV-1a 64 digest, verbatim with what the
Swift registry and the decision write.

    python3 -I tools/map3d-preview/map3d_shadow_proxy_64m_audit.py --check
    python3 -I tools/map3d-preview/map3d_shadow_proxy_64m_audit.py --selftest
    python3 -I tools/map3d-preview/map3d_shadow_proxy_64m_audit.py --pending

Standard library only. Every number is an integer.
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC = ROOT / "Sources/GamePresentation/Map3DShadowProxySubgridSpec.swift"
ENGINE = ROOT / "Sources/GamePresentation/Map3DShadowProxySubgridEngine.swift"
TESTS = ROOT / "Tests/GamePresentationTests/Map3DShadowProxySubgridTests.swift"
DECISION = ROOT / "docs/decisions/1576.md"

HEADING = (
    "### 1576. Map3D 64 m Morton 建築陰影代理子格、body/detail 雙段分離與 GPU 記憶體帳本／時間切片卸載合約"
    "（MAP3D-SHADOW-PROXY-64M-BUDGET-SPEC）"
)

MASK = (1 << 64) - 1
STATES = ["normal", "sheddingActive", "emergencyShedding"]
DEVICES = ["gb4", "gb6", "gb8", "gb12Plus"]
MODES = ["singleDrawRange", "mergedRanges"]
KINDS = ["mortonEncode", "mortonDecode", "mortonBijection", "proxyBox", "rangeMerge", "extentClamp", "residency",
         "ledger", "dropSlice", "rebuildSlice", "lookahead"]

# The contract the ticket set: (value, kind). A change here is a decision change.
CONTRACT = {
    "chunkSizeMeters": (512, "exactMath"),
    "subgridCellsPerSide": (8, "exactMath"),
    "subgridCellMeters": (64, "exactMath"),
    "subgridCellCount": (64, "exactMath"),
    "mortonBitsPerAxis": (3, "exactMath"),
    "mapDetailRadiusMeters": (2000, "exactMath"),
    "singleBoxTriangles": (12, "exactMath"),
    "singleBoxIndices": (36, "exactMath"),
    "singleBoxVertices": (8, "exactMath"),
    "steppedBoxTriangles": (24, "exactMath"),
    "steppedBoxIndices": (72, "exactMath"),
    "steppedBoxVertices": (16, "exactMath"),
    "indicesPerTriangle": (3, "exactMath"),
    "proxyVertexStrideBytes": (12, "exactMath"),
    "indexBytes": (4, "exactMath"),
    "sceneVertexStrideBytes": (32, "exactMath"),
    "shadowExtentMinMeters": (220, "exactMath"),
    "shadowExtentMaxMeters": (1800, "exactMath"),
    "shadowCoverPermille": (1415, "exactMath"),
    "mebibyteBytes": (1048576, "exactMath"),
    "permilleBase": (1000, "exactMath"),
    "metresPerKilometre": (1000, "exactMath"),
    "secondsPerHour": (3600, "exactMath"),
    "maxMergedRanges": (4, "gameDefault"),
    "casterReachPermille": (2000, "gameDefault"),
    "residencyHysteresisMeters": (64, "gameDefault"),
    "hysteresisMiB": (32, "gameDefault"),
    "dropSliceBudgetUs": (4000, "gameDefault"),
    "emergencyDropSliceBudgetUs": (6000, "gameDefault"),
    "rebuildSliceBudgetUs": (6000, "gameDefault"),
    "dropFixedCostUs": (120, "gameDefault"),
    "dropBytesPerMicrosecond": (65536, "gameDefault"),
    "rebuildFixedCostUs": (200, "gameDefault"),
    "rebuildVerticesPerMicrosecond": (24, "gameDefault"),
    "prefetchLookaheadSeconds": (10, "gameDefault"),
    "frameMilliseconds": (16, "gameDefault"),
    "sheddingBodyRadiusPermille": (750, "gameDefault"),
    "sheddingDetailRadiusPermille": (500, "gameDefault"),
    "emergencyBodyRadiusPermille": (500, "gameDefault"),
    "emergencyDetailRadiusPermille": (250, "gameDefault"),
    "detailSummaryBytesPerChunk": (64, "gameDefault"),
    "detailSummaryBytesPerLot": (8, "gameDefault"),
    "lotHalfMinMeters": (4, "gameDefault"),
    "lotHalfSpanMeters": (13, "gameDefault"),
    "lotMinHeightMeters": (8, "gameDefault"),
}

# Published algorithm constants (SplitMix64, FNV-1a 64) and the chunk seed mix.
ALGORITHM = {
    "splitMixIncrement": 0x9E3779B97F4A7C15,
    "splitMixMultiplierA": 0xBF58476D1CE4E5B9,
    "splitMixMultiplierB": 0x94D049BB133111EB,
    "splitMixShiftA": 30,
    "splitMixShiftB": 27,
    "splitMixShiftC": 31,
    "chunkSeedRowMultiplier": 0xD6E8FEB86659FD93,
    "chunkSeedColumnMultiplier": 0xC2B2AE3D27D4EB4F,
    "fnvOffsetBasis": 0xCBF29CE484222325,
    "fnvPrime": 0x100000001B3,
    "hexRadix": 16,
    "digestHexDigits": 16,
}

# device: (bodyRadiusMeters, detailRadiusMeters, thresholdMiB, hardCeilingMiB), all gameDefault.
CONTRACT_DEVICES = {
    "gb4": (600, 200, 260, 320),
    "gb6": (900, 280, 380, 460),
    "gb8": (1_200, 360, 520, 620),
    "gb12Plus": (1_600, 480, 720, 860),
}
DEVICE_FIELDS = ["bodyRadiusMeters", "detailRadiusMeters", "thresholdMiB", "hardCeilingMiB"]
DEVICE_UNITS = ["m", "m", "MiB", "MiB"]

# symbol: (file, name, literal, value, unit): what existing code must still declare.
CONTRACT_BOUNDARIES = {
    "Map3DScene.chunkSize": ("Sources/GamePresentation/Map3DScene.swift", "chunkSize", "512", 512, "m"),
    "Map3DScene.detailRadius": ("Sources/GamePresentation/Map3DScene.swift", "detailRadius", "2_000", 2000, "m"),
    "Map3DSeeThrough.cells": ("Sources/GamePresentation/Map3DSeeThrough.swift", "cells", "8", 8, "cells"),
    "Map3DSunShadow.nearest": ("Sources/GamePresentation/Map3DSunShadow.swift", "nearest", "220", 220, "m"),
    "Map3DSunShadow.farthest": ("Sources/GamePresentation/Map3DSunShadow.swift", "farthest", "1_800", 1800, "m"),
    "Map3DSunShadow.interval": ("Sources/GamePresentation/Map3DSunShadow.swift", "interval", "0.25", 250, "ms"),
    "Map3DSunShadow.loweredInterval": ("Sources/GamePresentation/Map3DSunShadow.swift", "loweredInterval", "1.0", 1000, "ms"),
}

SCENARIO_SLUGS = [
    "taipei-main-station-gb4-follow", "taipei-xinyi-hover-gb6", "thsr-300kmh-taichung-gb6",
    "thsr-300kmh-dense-gb4-prefetch", "tokyo-marunouchi-gb8-north", "osaka-umeda-gb12plus-south",
    "hong-kong-kowloon-gb4-emergency", "hualien-town-gb4-sparse", "riverside-holes-merge-gb6",
    "riverside-single-draw-range-gb6", "threshold-hover-hysteresis-gb6", "kaohsiung-harbour-gb8-west",
]

# FNV-1a 64 of the 28 lines; the registry and the decision write the same.
EXPECTED_DIGEST = "e0eb5545750ec7a2"

BOUNDARY_WORDS = [
    "Map3DScene", "chunkSize", "detailRadius", "Map3DSeeThrough", "Map3DSunShadow", "Map3DFarBoxBatch",
    "Map3DSceneBudget", "Map3DCityDenseLODBatchRegistry", "Map3DPackedVertex", "Map3DMetalView", "drawSunMap",
    "1512", "exactMath", "gameDefault",
]

ENGINE_FUNCTIONS = ["func mortonEncode(", "func mortonDecode(", "func chunk(", "func selectedCells(", "func ranges(",
                    "func radii(", "func transition(", "func admission(", "func slice(", "func rebuildFrames(",
                    "func run(", "func summary(of", "func outcome(of", "func fnv1a64(", "func replayDigest("]
FLOAT_TYPES = re.compile(r"\b(Double|Float|Float32|Float64|Float80|CGFloat|Decimal)\b")
FORBIDDEN_IMPORTS = re.compile(r"^\s*import\s+(?!Foundation\b|XCTest\b)(\w+)", re.M)


def number(text: str) -> int:
    text = text.replace("_", "")
    return int(text, 16) if text.lower().startswith(("0x", "-0x")) else int(text)


# MARK: parsing

def parse_statics(spec: str) -> dict[str, int]:
    return {m.group(1): number(m.group(2))
            for m in re.finditer(r"public static let (\w+)(?:: UInt64)? = (0x[0-9A-Fa-f_]+|[\d_]+)\n", spec)}


def parse_constants(spec: str) -> list[dict]:
    pattern = re.compile(r'\.init\(name: "(\w+)", value: (\w+), unit: "(\w+)", kind: \.(\w+), note: "([^"]*)"\)')
    return [dict(name=m.group(1), ref=m.group(2), unit=m.group(3), kind=m.group(4)) for m in pattern.finditer(spec)]


def parse_devices(spec: str) -> list[tuple[str, tuple[int, ...]]]:
    pattern = re.compile(r"\.init\(device: \.(\w+), bodyRadiusMeters: ([\d_]+), detailRadiusMeters: ([\d_]+), "
                         r"thresholdMiB: ([\d_]+), hardCeilingMiB: ([\d_]+)\)")
    return [(m.group(1), tuple(number(m.group(i)) for i in range(2, 6))) for m in pattern.finditer(spec)]


def parse_boundaries(spec: str) -> dict[str, tuple]:
    pattern = re.compile(r'\.init\(symbol: "([\w.]+)", file: "([^"]+)", name: "(\w+)", literal: "([^"]+)", '
                         r'value: ([\d_]+), unit: "(\w+)"\)')
    return {m.group(1): (m.group(2), m.group(3), m.group(4), number(m.group(5)), m.group(6)) for m in pattern.finditer(spec)}


FIELD = re.compile(r'(\w+): ("[^"]*"|\.\w+|-?0x[0-9A-Fa-f_]+|-?[\d_]+)')
SCENARIO = re.compile(r'\.init\(id: "(S\d\d)", (.*?),\n\s*expected: "([^"]*)"\)')


def parse_scenarios(spec: str) -> list[dict]:
    out = []
    for m in SCENARIO.finditer(spec):
        fields = {"id": m.group(1), "expected": m.group(3)}
        for f in FIELD.finditer(m.group(2)):
            raw = f.group(2)
            if raw.startswith('"'):
                fields[f.group(1)] = raw[1:-1]
            elif raw.startswith("."):
                fields[f.group(1)] = raw[1:]
            else:
                fields[f.group(1)] = number(raw)
        out.append(fields)
    return out


CASE = re.compile(r'\.init\(id: "(C\d\d)", title: "([^"]*)", kind: \.(\w+), inputs: \[([^\]]*)\], expected: "([^"]*)"\)')


def parse_cases(spec: str) -> list[dict]:
    return [dict(id=m.group(1), kind=m.group(3),
                 inputs=[number(v.strip()) for v in m.group(4).split(",") if v.strip()], expected=m.group(5))
            for m in CASE.finditer(spec)]


def parse_digest(spec: str) -> str | None:
    m = re.search(r'public static let expectedDigest = "([0-9a-f]+)"', spec)
    return m.group(1) if m else None


SCENARIO_FIELDS = ["slug", "title", "device", "originColumn", "originRow", "columns", "rows", "seed", "lots",
                   "steppedPermille", "emptyCellMask", "bodyTrianglesSingle", "bodyTrianglesStepped", "detailTriangles",
                   "maxHeightMeters", "startX", "startZ", "headingX", "headingZ", "speedKmh", "frames",
                   "shadowExtentMeters", "rangeMode", "fixedResidentMiB", "spikeMiB", "spikeFromFrame",
                   "spikeUntilFrame", "spikePeriodFrames"]


# MARK: the formulas (an independent copy of the engine)

class Model:
    def __init__(self, c, devices):
        self.c = c
        self.devices = devices  # name -> (body, detail, threshold, hard)
        self._chunks = {}

    # Morton
    def morton_encode(self, column, row):
        side = self.c["subgridCellsPerSide"]
        if not (0 <= column < side and 0 <= row < side):
            return None
        code = 0
        for bit in range(self.c["mortonBitsPerAxis"]):
            code |= ((column >> bit) & 1) << (bit + bit)
            code |= ((row >> bit) & 1) << (bit + bit + 1)
        return code

    def morton_decode(self, code):
        if not (0 <= code < self.c["subgridCellCount"]):
            return None
        column = row = 0
        for bit in range(self.c["mortonBitsPerAxis"]):
            column |= ((code >> (bit + bit)) & 1) << bit
            row |= ((code >> (bit + bit + 1)) & 1) << bit
        return column, row

    # Generator
    def splitmix(self, state):
        state = (state + self.c["splitMixIncrement"]) & MASK
        z = state
        z = ((z ^ (z >> self.c["splitMixShiftA"])) * self.c["splitMixMultiplierA"]) & MASK
        z = ((z ^ (z >> self.c["splitMixShiftB"])) * self.c["splitMixMultiplierB"]) & MASK
        return state, z ^ (z >> self.c["splitMixShiftC"])

    def chunk_seed(self, seed, column, row):
        return (seed + row * self.c["chunkSeedRowMultiplier"] + column * self.c["chunkSeedColumnMultiplier"]) & MASK

    def lots(self, sc, column, row):
        """Buildings of one chunk: (id, minX, minZ, maxX, maxZ, height, stepped, code)."""
        c = self.c
        size = c["chunkSizeMeters"]
        cell = c["subgridCellMeters"]
        side = c["subgridCellsPerSide"]
        span = c["lotHalfSpanMeters"]
        heights = sc["maxHeightMeters"] - c["lotMinHeightMeters"] + 1
        state = self.chunk_seed(sc["seed"], column, row)
        out = []
        for i in range(sc["lots"]):
            state, v = self.splitmix(state)
            cx = v % size; v //= size
            cz = v % size; v //= size
            hw = c["lotHalfMinMeters"] + v % span; v //= span
            hd = c["lotHalfMinMeters"] + v % span; v //= span
            height = c["lotMinHeightMeters"] + v % heights; v //= heights
            stepped = v % c["permilleBase"] < sc["steppedPermille"]
            col, rw = cx // cell, cz // cell
            if (sc["emptyCellMask"] >> (rw * side + col)) & 1:
                continue
            out.append((i, max(cx - hw, 0), max(cz - hd, 0), min(cx + hw, size), min(cz + hd, size), height, stepped,
                        self.morton_encode(col, rw)))
        return out

    def proxy_shape(self, stepped):
        c = self.c
        if stepped:
            return c["steppedBoxTriangles"], c["steppedBoxIndices"], c["steppedBoxVertices"]
        return c["singleBoxTriangles"], c["singleBoxIndices"], c["singleBoxVertices"]

    def chunk(self, sc, column, row):
        key = (sc["id"], column, row)
        if key in self._chunks:
            return self._chunks[key]
        c = self.c
        lots = sorted(self.lots(sc, column, row), key=lambda b: (b[7], b[0]))
        cells = []
        start = 0
        k = 0
        body_tris = detail_tris = proxy_idx = proxy_vtx = baseline = body_idx = 0
        for code in range(c["subgridCellCount"]):
            count = 0
            bounds = None
            while k < len(lots) and lots[k][7] == code:
                b = lots[k]
                _, idx, vtx = self.proxy_shape(b[6])
                count += idx
                proxy_vtx += vtx
                bt = sc["bodyTrianglesStepped"] if b[6] else sc["bodyTrianglesSingle"]
                body_tris += bt
                detail_tris += sc["detailTriangles"]
                baseline += (bt + sc["detailTriangles"]) * c["indicesPerTriangle"]
                body_idx += bt * c["indicesPerTriangle"]
                if bounds is None:
                    bounds = [b[1], b[2], b[3], b[4], b[5]]
                else:
                    bounds = [min(bounds[0], b[1]), min(bounds[1], b[2]), max(bounds[2], b[3]), max(bounds[3], b[4]),
                              max(bounds[4], b[5])]
                k += 1
            cells.append((start, count, tuple(bounds) if bounds else (0, 0, 0, 0, 0)))
            start += count
            proxy_idx += count
        tri_bytes = c["indicesPerTriangle"] * (c["sceneVertexStrideBytes"] + c["indexBytes"])
        result = dict(
            column=column, row=row, lots=len(lots), cells=cells, proxyIndices=proxy_idx,
            bodyBytes=body_tris * tri_bytes, detailBytes=detail_tris * tri_bytes,
            proxyBytes=proxy_vtx * c["proxyVertexStrideBytes"] + proxy_idx * c["indexBytes"],
            detailVertices=detail_tris * c["indicesPerTriangle"], baselineIndices=baseline, bodyIndices=body_idx,
            maxHeight=max([b[5] for b in lots], default=0),
            summaryBytes=c["detailSummaryBytesPerChunk"] + c["detailSummaryBytesPerLot"] * len(lots),
            digest=self.lot_digest(sc, column, row, lots),
        )
        self._chunks[key] = result
        return result

    def lot_digest(self, sc, column, row, lots):
        text = "\n".join(f"{b[0]}:{b[1]},{b[2]},{b[3]},{b[4]},{b[5]},{int(b[6])},{b[7]}" for b in lots)
        return self.fnv(f"{column},{row},{sc['detailTriangles']}\n{text}")

    def fnv(self, text):
        h = self.c["fnvOffsetBasis"]
        for byte in text.encode("utf-8"):
            h ^= byte
            h = (h * self.c["fnvPrime"]) & MASK
        return h

    # Shadow
    def clamp_extent(self, extent):
        return min(max(extent, self.c["shadowExtentMinMeters"]), self.c["shadowExtentMaxMeters"])

    def cover(self, extent):
        return self.clamp_extent(extent) * self.c["shadowCoverPermille"] // self.c["permilleBase"]

    def margin(self, height):
        return height * self.c["casterReachPermille"] // self.c["permilleBase"]

    def chunk_meets_region(self, ch, px, pz, cover):
        size = self.c["chunkSizeMeters"]
        x0, z0 = ch["column"] * size, ch["row"] * size
        m = self.margin(ch["maxHeight"])
        return x0 - m <= px + cover and x0 + size + m >= px - cover and z0 - m <= pz + cover and z0 + size + m >= pz - cover

    def selected_cells(self, ch, px, pz, cover):
        size = self.c["chunkSizeMeters"]
        x0, z0 = ch["column"] * size, ch["row"] * size
        out = []
        for code, (start, count, b) in enumerate(ch["cells"]):
            if count == 0:
                continue
            m = self.margin(b[4])
            if (x0 + b[0] - m <= px + cover and x0 + b[2] + m >= px - cover
                    and z0 + b[1] - m <= pz + cover and z0 + b[3] + m >= pz - cover):
                out.append(code)
        return out

    def ranges(self, cells, selected, single):
        """cells: list of (start, count) by Morton code; selected: codes. -> (ranges, exact, raw)."""
        runs = []
        exact = 0
        for code in sorted(selected):
            start, count = cells[code][0], cells[code][1]
            if count == 0:
                continue
            exact += count
            if runs and runs[-1][1] == start:
                runs[-1][1] = start + count
            else:
                runs.append([start, start + count])
        raw = len(runs)
        if single and runs:
            runs = [[runs[0][0], runs[-1][1]]]
        while len(runs) > self.c["maxMergedRanges"]:
            best = 0
            for i in range(1, len(runs) - 1):
                if runs[i + 1][0] - runs[i][1] < runs[best + 1][0] - runs[best][1]:
                    best = i
            runs[best][1] = runs[best + 1][1]
            del runs[best + 1]
        return [tuple(r) for r in runs], exact, raw

    # Residency
    def lookahead_meters(self, speed_kmh, seconds):
        return speed_kmh * seconds * self.c["metresPerKilometre"] // self.c["secondsPerHour"]

    def position_mm(self, speed_kmh, frames):
        return speed_kmh * self.c["frameMilliseconds"] * frames * self.c["metresPerKilometre"] // self.c["secondsPerHour"]

    def nearest_sq(self, ch, px, pz):
        size = self.c["chunkSizeMeters"]
        x0, z0 = ch["column"] * size, ch["row"] * size
        dx = max(x0 - px, 0, px - (x0 + size))
        dz = max(z0 - pz, 0, pz - (z0 + size))
        return dx * dx + dz * dz

    def radii(self, device, state):
        body, detail = self.devices[device][0], self.devices[device][1]
        c = self.c
        if state == "sheddingActive":
            return body * c["sheddingBodyRadiusPermille"] // c["permilleBase"], detail * c["sheddingDetailRadiusPermille"] // c["permilleBase"]
        if state == "emergencyShedding":
            return body * c["emergencyBodyRadiusPermille"] // c["permilleBase"], detail * c["emergencyDetailRadiusPermille"] // c["permilleBase"]
        return body, detail

    def transition(self, device, state, total):
        mib = self.c["mebibyteBytes"]
        _, _, threshold, hard = self.devices[device]
        h = self.c["hysteresisMiB"]
        over, above_hard = total > threshold * mib, total > hard * mib
        release = total <= (threshold - h) * mib
        if state == "normal":
            return "emergencyShedding" if above_hard else ("sheddingActive" if over else "normal")
        if state == "sheddingActive":
            return "emergencyShedding" if above_hard else ("normal" if release else "sheddingActive")
        if release:
            return "normal"
        return "sheddingActive" if total <= (hard - h) * mib else "emergencyShedding"

    def admission(self, device, near):
        """The most the ledger may hold after a detail rebuild: the threshold for
        what is near the camera, the release level for a prefetch ahead."""
        _, _, threshold, _ = self.devices[device]
        return (threshold if near else threshold - self.c["hysteresisMiB"]) * self.c["mebibyteBytes"]

    def slice(self, costs, budget):
        """Take costs in order; the first is always taken; stop at the first that does not fit."""
        spent = taken = 0
        for cost in costs:
            if taken > 0 and spent + cost > budget:
                break
            spent += cost
            taken += 1
        return taken, spent

    def drop_cost(self, nbytes):
        return self.c["dropFixedCostUs"] + nbytes // self.c["dropBytesPerMicrosecond"]

    def rebuild_cost(self, vertices):
        return self.c["rebuildFixedCostUs"] + vertices // self.c["rebuildVerticesPerMicrosecond"]

    def spike(self, sc, frame):
        if sc["spikeMiB"] == 0:
            return 0
        phase = frame % sc["spikePeriodFrames"] if sc["spikePeriodFrames"] > 0 else frame
        return sc["spikeMiB"] if sc["spikeFromFrame"] <= phase < sc["spikeUntilFrame"] else 0

    def run(self, sc, lookahead=True):
        c = self.c
        device = sc["device"]
        mib = c["mebibyteBytes"]
        size = c["chunkSizeMeters"]
        half = size // 2
        lag = c["residencyHysteresisMeters"]
        chunks = [self.chunk(sc, sc["originColumn"] + i, sc["originRow"] + j)
                  for j in range(sc["rows"]) for i in range(sc["columns"])]
        n = len(chunks)
        hx, hz = sc["headingX"], sc["headingZ"]
        ahead = self.lookahead_meters(sc["speedKmh"], c["prefetchLookaheadSeconds"]) if lookahead else 0
        body, detail, progress, kept = [False] * n, [False] * n, [0] * n, [False] * n
        seg = 0
        state = "normal"
        st = dict(loads=0, transitions=0, shedding=0, drops=0, dropUsMax=0, dropDeferred=0, rebuilds=0,
                  rebuildUsMax=0, rebuildDeferred=0, misses=0)

        def base(frame):
            return (sc["fixedResidentMiB"] + self.spike(sc, frame)) * mib

        def where(frame):
            moved = self.position_mm(sc["speedKmh"], frame) // c["metresPerKilometre"]
            return sc["startX"] + hx * moved, sc["startZ"] + hz * moved

        def wants(k, px, pz, qx, qz, rb, rd):
            ch = chunks[k]
            dp = self.nearest_sq(ch, px, pz)
            dq = dp if state == "emergencyShedding" else self.nearest_sq(ch, qx, qz)
            lb = rb + (lag if body[k] else 0)
            ld = rd + (lag if detail[k] else 0)
            wb = dp < lb * lb or dq < lb * lb
            near = wb and dp < ld * ld
            wd = near or (wb and state == "normal" and dq < ld * ld)
            return wb, wd, dp, dq, near

        # Warm start: the first build loads every wanted body, then the wanted
        # detail, near first, as far as the admission allows.
        px, pz = where(0)
        qx, qz = px + hx * ahead, pz + hz * ahead
        rb, rd = self.radii(device, state)
        first = []
        for k, ch in enumerate(chunks):
            wb, wd, dp, dq, near = wants(k, px, pz, qx, qz, rb, rd)
            if wb:
                body[k] = True
                seg += ch["bodyBytes"] + ch["proxyBytes"]
            if wd:
                first.append(((0 if near else 1, min(dp, dq), ch["row"], ch["column"]), k, near))
        for _, k, near in sorted(first, key=lambda w: w[0]):
            if base(0) + seg + chunks[k]["detailBytes"] <= self.admission(device, near):
                detail[k] = True
                seg += chunks[k]["detailBytes"]
        peak = base(0) + seg
        for frame in range(sc["frames"]):
            px, pz = where(frame)
            qx, qz = px + hx * ahead, pz + hz * ahead
            new = self.transition(device, state, base(frame) + seg)
            if new != state:
                st["transitions"] += 1
            state = new
            if state != "normal":
                st["shedding"] += 1
            rb, rd = self.radii(device, state)
            info = []
            for k, ch in enumerate(chunks):
                wb, wd, dp, dq, near = wants(k, px, pz, qx, qz, rb, rd)
                if wb and not body[k]:
                    body[k] = True
                    seg += ch["bodyBytes"] + ch["proxyBytes"]
                    st["loads"] += 1
                info.append((wb, wd, dp, dq, near))
            drops = []
            for k, ch in enumerate(chunks):
                wb, wd, dp, dq, near = info[k]
                cx, cz = ch["column"] * size + half, ch["row"] * size + half
                seen = 1 if ((cx - px) * hx + (cz - pz) * hz >= 0 or dp < rd * rd) else 0
                if detail[k] and not wd:
                    drops.append(((0, seen, -dp, ch["row"], ch["column"]), k, False, ch["detailBytes"]))
                if body[k] and not wb:
                    drops.append(((1, seen, -dp, ch["row"], ch["column"]), k, True, ch["bodyBytes"] + ch["proxyBytes"]))
            drops.sort(key=lambda d: d[0])
            budget = c["emergencyDropSliceBudgetUs"] if state == "emergencyShedding" else c["dropSliceBudgetUs"]
            taken, spent = self.slice([self.drop_cost(d[3]) for d in drops], budget)
            if taken < len(drops):
                st["dropDeferred"] += 1
            for _, k, whole, nbytes in drops[:taken]:
                seg -= nbytes
                if whole:
                    body[k] = False
                else:
                    detail[k] = False
                    kept[k] = True
            st["drops"] += taken
            st["dropUsMax"] = max(st["dropUsMax"], spent)
            for k in range(n):
                if not info[k][1]:
                    progress[k] = 0
            if state != "emergencyShedding":
                wanted = sorted([((0 if info[k][4] else 1, min(info[k][2], info[k][3]), ch["row"], ch["column"]), k)
                                 for k, ch in enumerate(chunks) if info[k][1] and body[k] and not detail[k]],
                                key=lambda w: w[0])
                available = c["rebuildSliceBudgetUs"]
                done = 0
                for _, k in wanted:
                    if available == 0:
                        break
                    if base(frame) + seg + chunks[k]["detailBytes"] > self.admission(device, info[k][4]):
                        continue
                    remaining = self.rebuild_cost(chunks[k]["detailVertices"]) - progress[k]
                    if remaining > available:
                        progress[k] += available
                        available = 0
                        break
                    available -= remaining
                    progress[k] = 0
                    detail[k] = True
                    kept[k] = False
                    seg += chunks[k]["detailBytes"]
                    done += 1
                if done < len(wanted):
                    st["rebuildDeferred"] += 1
                st["rebuilds"] += done
                st["rebuildUsMax"] = max(st["rebuildUsMax"], c["rebuildSliceBudgetUs"] - available)
            for k in range(n):
                if body[k] and not detail[k] and info[k][2] < rd * rd:
                    st["misses"] += 1
            peak = max(peak, base(frame) + seg)
        last = max(sc["frames"] - 1, 0)
        px, pz = where(last)
        cover = self.cover(sc["shadowExtentMeters"])
        sh = dict(sel=0, nonempty=0, ranges=0, drawn=0, exact=0, base=0, bodyBase=0)
        for k, ch in enumerate(chunks):
            if not body[k] or not self.chunk_meets_region(ch, px, pz, cover):
                continue
            chosen = self.selected_cells(ch, px, pz, cover)
            rs, ex, _ = self.ranges([(s, m) for s, m, _ in ch["cells"]], chosen, sc["rangeMode"] == "singleDrawRange")
            sh["sel"] += len(chosen)
            sh["nonempty"] += sum(1 for _, m, _ in ch["cells"] if m > 0)
            sh["ranges"] += len(rs)
            sh["drawn"] += sum(e - s for s, e in rs)
            sh["exact"] += ex
            sh["base"] += ch["baselineIndices"]
            sh["bodyBase"] += ch["bodyIndices"]
        pm = c["permilleBase"]
        sh["savings"] = (sh["base"] - sh["drawn"]) * pm // sh["base"] if sh["base"] else 0
        sh["bodySavings"] = (sh["bodyBase"] - sh["drawn"]) * pm // sh["bodyBase"] if sh["bodyBase"] else 0
        first_digest = chunks[0]["digest"] if chunks else 0
        return dict(digest=first_digest, chunks=n, lots=sum(ch["lots"] for ch in chunks), state=state, peak=peak, total=base(last) + seg,
                    summary=sum(chunks[k]["summaryBytes"] for k in range(n) if kept[k]), shadow=sh, **st)

    def summary(self, sc):
        r = self.run(sc)
        without = self.run(sc, lookahead=False)["misses"]
        mib = self.c["mebibyteBytes"]
        sh = r["shadow"]
        return (f"device={sc['device']};chunks={r['chunks']};lots={r['lots']};firstChunk={r['digest']:016x};"
                f"shadow=cells:{sh['sel']}/{sh['nonempty']},ranges:{sh['ranges']},drawn:{sh['drawn']},exact:{sh['exact']},"
                f"baseline:{sh['base']},savings:{sh['savings']},bodyOnlySavings:{sh['bodySavings']};"
                f"peakMiB={r['peak'] // mib};finalMiB={r['total'] // mib};state={r['state']};transitions={r['transitions']};"
                f"sheddingFrames={r['shedding']};loads={r['loads']};drops={r['drops']};dropUsMax={r['dropUsMax']};"
                f"dropDeferred={r['dropDeferred']};rebuilds={r['rebuilds']};rebuildUsMax={r['rebuildUsMax']};"
                f"rebuildDeferred={r['rebuildDeferred']};detailMisses={r['misses']};missesWithoutLookahead={without};"
                f"summaryBytes={r['summary']}")


def mask_codes(lo, hi):
    value = lo | (hi << 32)
    return [code for code in range(64) if (value >> code) & 1]


def case_outcome(m, kind, x):
    c = m.c
    if kind == "mortonEncode":
        return f"code={m.morton_encode(x[0], x[1])}"
    if kind == "mortonDecode":
        col, row = m.morton_decode(x[0])
        return f"column={col};row={row}"
    if kind == "mortonBijection":
        side = c["subgridCellsPerSide"]
        codes = [m.morton_encode(col, row) for row in range(side) for col in range(side)]
        back = sum(1 for row in range(side) for col in range(side) if m.morton_decode(m.morton_encode(col, row)) == (col, row))
        rejected = int(m.morton_encode(side, 0) is None) + int(m.morton_encode(0, -1) is None) + int(m.morton_decode(c["subgridCellCount"]) is None)
        return f"cells={len(codes)};distinct={len(set(codes))};roundTrip={back};rejected={rejected}"
    if kind == "proxyBox":
        t1, i1, v1 = m.proxy_shape(False)
        t2, i2, v2 = m.proxy_shape(True)
        tri = x[0] * t1 + x[1] * t2
        idx = x[0] * i1 + x[1] * i2
        vtx = x[0] * v1 + x[1] * v2
        return f"triangles={tri};indices={idx};vertices={vtx};bytes={vtx * c['proxyVertexStrideBytes'] + idx * c['indexBytes']}"
    if kind == "rangeMerge":
        single, per = x[0] == 1, x[1]
        nonempty = set(mask_codes(x[4], x[5]))
        cells, start = [], 0
        for code in range(c["subgridCellCount"]):
            count = per if code in nonempty else 0
            cells.append((start, count))
            start += count
        rs, exact, raw = m.ranges(cells, mask_codes(x[2], x[3]), single)
        drawn = sum(e - s for s, e in rs)
        text = ",".join(f"{s}..{e}" for s, e in rs)
        return f"runs={raw};ranges={len(rs)};spans={text};drawn={drawn};exact={exact};waste={drawn - exact}"
    if kind == "extentClamp":
        return "extents=" + ",".join(str(m.clamp_extent(v)) for v in x) + ";cover=" + ",".join(str(m.cover(v)) for v in x)
    if kind == "residency":
        device, state = DEVICES[x[0]], STATES[x[1]]
        rb, rd = m.radii(device, state)
        lag = c["residencyHysteresisMeters"]
        out = []
        for i in range(2, len(x), 3):
            d, br, dr = x[i], x[i + 1] == 1, x[i + 2] == 1
            lb, ld = rb + (lag if br else 0), rd + (lag if dr else 0)
            wb = d < lb
            wd = wb and d < ld
            out.append(f"{d}:{'body+detail' if wd else ('body' if wb else 'none')}")
        return f"radii={rb}/{rd};" + ",".join(out)
    if kind == "ledger":
        device = DEVICES[x[0]]
        state, states, moves = "normal", [], 0
        for v in x[1:]:
            new = m.transition(device, state, v * c["mebibyteBytes"])
            moves += new != state
            state = new
            states.append(state)
        return "states=" + ",".join(states) + f";transitions={moves}"
    if kind == "dropSlice":
        taken, spent = m.slice(x[1:], x[0])
        return f"taken={taken};spentUs={spent};deferred={len(x) - 1 - taken}"
    if kind == "rebuildSlice":
        costs = [m.rebuild_cost(v) for v in x]
        progress = [0] * len(costs)
        done = [False] * len(costs)
        frames = []
        while not all(done):
            available = c["rebuildSliceBudgetUs"]
            for k in range(len(costs)):
                if done[k]:
                    continue
                if available == 0:
                    break
                remaining = costs[k] - progress[k]
                if remaining > available:
                    progress[k] += available
                    available = 0
                    break
                available -= remaining
                done[k] = True
            frames.append(c["rebuildSliceBudgetUs"] - available)
        return "costs=" + ",".join(map(str, costs)) + f";frames={len(frames)};spentUs=" + ",".join(map(str, frames))
    if kind == "lookahead":
        return ("lookahead=" + ",".join(str(m.lookahead_meters(v, c["prefetchLookaheadSeconds"])) for v in x)
                + ";millimetresPerFrame=" + ",".join(str(m.position_mm(v, 1)) for v in x))
    raise ValueError(kind)


# MARK: the audit

def strip_comments(code: str) -> str:
    code = re.sub(r'"(?:[^"\\\n]|\\.)*"', '""', code)
    return "\n".join(line.split("//", 1)[0] for line in code.splitlines())


def md_constants(md: str) -> dict[str, tuple[int, str]]:
    found = {}
    for m in re.finditer(r"^\| `(\w+)` \| ([\d,]+) \| (\w+) \| `(\w+)` \|", md, re.M):
        found[m.group(1)] = (int(m.group(2).replace(",", "")), m.group(4))
    return found


def md_devices(md: str) -> dict[str, tuple[int, ...]]:
    found = {}
    for m in re.finditer(r"^\| `(gb\w+)` \| ([\d,]+) \| ([\d,]+) \| ([\d,]+) \| ([\d,]+) \|", md, re.M):
        found[m.group(1)] = tuple(int(m.group(i).replace(",", "")) for i in range(2, 6))
    return found


def md_lines(md: str, prefix: str) -> dict[str, str]:
    found = {}
    for line in md.splitlines():
        m = re.fullmatch(rf"({prefix}\d\d) (.+)", line)
        if m:
            found[m.group(1)] = m.group(2)
    return found


# Summaries already computed, by (constants, devices, scenario): the selftest
# re-audits many times with the same inputs.
SUMMARIES: dict[tuple, str] = {}


def audit(spec: str, engine: str, tests: str, md: str, root: pathlib.Path = ROOT) -> tuple[list[str], str | None]:
    problems: list[str] = []
    if not md.startswith(HEADING + "\n"):
        problems.append("1576.md: the first line is not the decision's heading")
    for word in BOUNDARY_WORDS:
        if word not in md:
            problems.append(f"1576.md: the boundary with {word} is not written")

    # Constants.
    statics = parse_statics(spec)
    rows = parse_constants(spec)
    names = [r["name"] for r in rows]
    if len(set(names)) != len(names):
        problems.append("spec: a constant is listed twice")
    if set(names) != set(CONTRACT):
        problems.append(f"spec: the constants table names differ: {sorted(set(names) ^ set(CONTRACT))}")
    for r in rows:
        if r["ref"] != r["name"]:
            problems.append(f"spec: {r['name']} reads {r['ref']}")
        want = CONTRACT.get(r["name"])
        got = (statics.get(r["name"]), r["kind"])
        if want is not None and got != want:
            problems.append(f"spec: {r['name']} is {got}, the contract says {want}")
    for name, value in ALGORITHM.items():
        if statics.get(name) != value:
            problems.append(f"spec: {name} is {statics.get(name)}, expected {value}")
    c = {name: statics.get(name, CONTRACT[name][0]) for name in CONTRACT}
    c.update({name: statics.get(name, value) for name, value in ALGORITHM.items()})

    # Exact relations.
    if c["subgridCellMeters"] * c["subgridCellsPerSide"] != c["chunkSizeMeters"]:
        problems.append("spec: 64 m squares do not tile the 512 m chunk")
    if c["subgridCellsPerSide"] ** 2 != c["subgridCellCount"] or 1 << c["mortonBitsPerAxis"] != c["subgridCellsPerSide"]:
        problems.append("spec: the grid is not 8 x 8 in 3 bits a side")
    if c["singleBoxIndices"] != 3 * c["singleBoxTriangles"] or c["steppedBoxIndices"] != 2 * c["singleBoxIndices"]:
        problems.append("spec: the box indices do not follow from the triangles")
    cover = c["shadowCoverPermille"]
    if not ((cover - 1) ** 2 < 2 * c["permilleBase"] ** 2 <= cover ** 2):
        problems.append("spec: the cover is not the square root of 2 rounded up")

    # Devices.
    devices = parse_devices(spec)
    if [d for d, _ in devices] != DEVICES:
        problems.append(f"spec: the devices are {[d for d, _ in devices]}, expected {DEVICES}")
    device_values = dict(devices)
    for d in DEVICES:
        if device_values.get(d) != CONTRACT_DEVICES[d]:
            problems.append(f"spec: {d} is {device_values.get(d)}, the contract says {CONTRACT_DEVICES[d]}")
    for d, (body, detail, threshold, hard) in devices:
        if not (detail < body <= c["mapDetailRadiusMeters"] and threshold + c["hysteresisMiB"] < hard):
            problems.append(f"spec: {d}'s radii or limits are out of order")

    # Boundaries with existing code.
    bounds = parse_boundaries(spec)
    if bounds != CONTRACT_BOUNDARIES:
        problems.append("spec: the boundaries differ from the contract's")
    for symbol, (file, name, literal, _, _) in CONTRACT_BOUNDARIES.items():
        path = root / file
        if not path.is_file():
            problems.append(f"{file}: missing, so {symbol} cannot be checked")
            continue
        pattern = rf"public static let {name}(?:: \w+)? = {re.escape(literal)}\n"
        if not re.search(pattern, path.read_text(encoding="utf-8")):
            problems.append(f"{file}: {symbol} is no longer {literal}; decision 1576 must follow it")

    # Scenarios and cases, recomputed.
    model = Model(c, {**CONTRACT_DEVICES, **{d: v for d, v in devices if d in DEVICES}})
    scenarios = parse_scenarios(spec)
    if [s["id"] for s in scenarios] != [f"S{i:02d}" for i in range(1, 13)]:
        problems.append(f"spec: scenarios are {[s['id'] for s in scenarios]}, expected S01 to S12")
    if [s.get("slug") for s in scenarios] != SCENARIO_SLUGS:
        problems.append("spec: scenario slugs differ from the contract's twelve")
    lines = []
    for s in scenarios:
        missing = [f for f in SCENARIO_FIELDS if f not in s]
        if missing:
            problems.append(f"spec: {s['id']} lacks {missing}")
            continue
        if s["device"] not in DEVICES or s["rangeMode"] not in MODES:
            problems.append(f"spec: {s['id']} has an unknown device or range mode")
            continue
        key = (tuple(sorted(c.items())), tuple(sorted(model.devices.items())), tuple(sorted(s.items())))
        try:
            got = SUMMARIES[key] if key in SUMMARIES else SUMMARIES.setdefault(key, model.summary(s))
        except (ValueError, IndexError, KeyError, ZeroDivisionError) as error:
            got = f"error {error!r}"
        lines.append(f"{s['id']} {got}")
        if got != s["expected"]:
            problems.append(f"spec: {s['id']} got {got} expected {s['expected']}")
    cases = parse_cases(spec)
    if [k["id"] for k in cases] != [f"C{i:02d}" for i in range(1, 17)]:
        problems.append(f"spec: cases are {[k['id'] for k in cases]}, expected C01 to C16")
    if {k["kind"] for k in cases} != set(KINDS):
        problems.append("spec: a case kind has no case")
    for k in cases:
        try:
            got = case_outcome(model, k["kind"], k["inputs"])
        except (ValueError, IndexError, KeyError, TypeError, ZeroDivisionError) as error:
            got = f"error {error!r}"
        lines.append(f"{k['id']} {got}")
        if got != k["expected"]:
            problems.append(f"spec: {k['id']} got {got} expected {k['expected']}")
    digest = f"{model.fnv(chr(10).join(lines)):016x}"
    if digest != EXPECTED_DIGEST:
        problems.append(f"digest: computed {digest}, the audit expects {EXPECTED_DIGEST}")
    if parse_digest(spec) != EXPECTED_DIGEST:
        problems.append(f"spec: expectedDigest is {parse_digest(spec)}, expected {EXPECTED_DIGEST}")
    if f"\ndigest={EXPECTED_DIGEST}\n" not in md:
        problems.append("1576.md: the digest line differs")

    # The decision's tables agree with the Swift registry.
    if md_constants(md) != {r["name"]: (statics.get(r["name"]), r["kind"]) for r in rows}:
        problems.append("1576.md: the constants table differs from the Swift registry")
    if md_devices(md) != device_values:
        problems.append("1576.md: the device table differs from the Swift registry")
    if md_lines(md, "S") != {s["id"]: s["expected"] for s in scenarios}:
        problems.append("1576.md: the scenario lines differ from the Swift registry")
    if md_lines(md, "C") != {k["id"]: k["expected"] for k in cases}:
        problems.append("1576.md: the case lines differ from the Swift registry")

    # The Swift files.
    for fn in ENGINE_FUNCTIONS:
        if fn not in engine:
            problems.append(f"engine: {fn} is missing")
    code = strip_comments(engine)
    literals = sorted({m.group(0) for m in re.finditer(r"(?<![\w.])\d[\d_]*(?![\w.])", code)} - {"0", "1"})
    if literals:
        problems.append(f"engine: writes numbers of its own {literals}; read them from the registry")
    for label, text in (("spec", spec), ("engine", engine), ("tests", tests)):
        if chr(36) in text:
            problems.append(f"{label}: has a dollar sign")
        if FLOAT_TYPES.search(text):
            problems.append(f"{label}: names a floating-point type")
        for m in FORBIDDEN_IMPORTS.finditer(text):
            problems.append(f"{label}: imports {m.group(1)}")
    return problems, digest


def read_all() -> tuple[str, str, str, str]:
    return tuple(p.read_text(encoding="utf-8") if p.is_file() else "" for p in (SPEC, ENGINE, TESTS, DECISION))  # type: ignore[return-value]


# MARK: pending

def pending(spec: str) -> list[str]:
    statics = parse_statics(spec)
    lines = [f"{r['name']} = {statics.get(r['name'])} {r['unit']} (gameDefault)"
             for r in parse_constants(spec) if r["kind"] == "gameDefault"]
    for device, values in parse_devices(spec):
        for field, unit, value in zip(DEVICE_FIELDS, DEVICE_UNITS, values):
            lines.append(f"{device}.{field} = {value} {unit} (gameDefault)")
    return lines


# MARK: selftest

def tampers(spec: str, engine: str, tests: str, md: str):
    """(description, spec, engine, tests, md) with one thing broken each."""
    def sub(text: str, old: str, new: str) -> str:
        assert old in text, f"selftest anchor missing: {old!r}"
        return text.replace(old, new, 1)

    out = []

    def s(desc, old, new):
        out.append((desc, sub(spec, old, new), engine, tests, md))

    def e(desc, old, new):
        out.append((desc, spec, sub(engine, old, new), tests, md))

    def t(desc, old, new):
        out.append((desc, spec, engine, sub(tests, old, new), md))

    def m(desc, old, new):
        out.append((desc, spec, engine, tests, sub(md, old, new)))

    s("chunk cut to 64 m", "chunkSizeMeters = 512\n", "chunkSizeMeters = 64\n")
    s("grid 16 x 16", "subgridCellsPerSide = 8\n", "subgridCellsPerSide = 16\n")
    s("stepped box indices", "steppedBoxIndices = 72\n", "steppedBoxIndices = 60\n")
    s("proxy stride with normals", "proxyVertexStrideBytes = 12\n", "proxyVertexStrideBytes = 24\n")
    s("shadow extent floor moved", "shadowExtentMinMeters = 220\n", "shadowExtentMinMeters = 200\n")
    s("cover not sqrt 2", "shadowCoverPermille = 1_415\n", "shadowCoverPermille = 1_414\n")
    s("eight ranges", "maxMergedRanges = 4\n", "maxMergedRanges = 8\n")
    s("caster reach shortened", "casterReachPermille = 2_000\n", "casterReachPermille = 1_000\n")
    s("band narrowed", "hysteresisMiB = 32\n", "hysteresisMiB = 16\n")
    s("drop slice widened", "dropSliceBudgetUs = 4_000\n", "dropSliceBudgetUs = 5_000\n")
    s("emergency slice narrowed", "emergencyDropSliceBudgetUs = 6_000\n", "emergencyDropSliceBudgetUs = 4_500\n")
    s("rebuild slice widened", "rebuildSliceBudgetUs = 6_000\n", "rebuildSliceBudgetUs = 8_000\n")
    s("lookahead shortened", "prefetchLookaheadSeconds = 10\n", "prefetchLookaheadSeconds = 5\n")
    s("frame at 30 fps", "frameMilliseconds = 16\n", "frameMilliseconds = 33\n")
    s("shedding body radius", "sheddingBodyRadiusPermille = 750\n", "sheddingBodyRadiusPermille = 800\n")
    s("residency lag", "residencyHysteresisMeters = 64\n", "residencyHysteresisMeters = 32\n")
    s("splitmix shift", "splitMixShiftB: UInt64 = 27\n", "splitMixShiftB: UInt64 = 28\n")
    s("fnv prime", "fnvPrime: UInt64 = 0x0000_0100_0000_01B3\n", "fnvPrime: UInt64 = 0x0000_0100_0000_01B5\n")
    s("a gameDefault called exactMath", 'value: hysteresisMiB, unit: "MiB", kind: .gameDefault',
      'value: hysteresisMiB, unit: "MiB", kind: .exactMath')
    s("an exactMath called gameDefault", 'value: subgridCellMeters, unit: "m", kind: .exactMath',
      'value: subgridCellMeters, unit: "m", kind: .gameDefault')
    s("gb4 threshold raised", "thresholdMiB: 260,", "thresholdMiB: 280,")
    s("gb12Plus body radius past 2 km", "bodyRadiusMeters: 1_600,", "bodyRadiusMeters: 2_400,")
    s("gb6 detail radius", "detailRadiusMeters: 280,", "detailRadiusMeters: 300,")
    s("device order swapped", ".init(device: .gb6,", ".init(device: .gb8,")
    s("boundary literal moved", 'name: "cells", literal: "8", value: 8', 'name: "cells", literal: "16", value: 16')
    s("a scenario's speed", "speedKmh: 300, frames: 1_800", "speedKmh: 299, frames: 1_800")
    s("a scenario's seed", "seed: 0x15760005", "seed: 0x15760015")
    s("a scenario's mask", "emptyCellMask: 0xFFFFFF0000000000", "emptyCellMask: 0xFFFF000000000000")
    s("a scenario's range mode", "rangeMode: .singleDrawRange", "rangeMode: .mergedRanges")
    s("a scenario slug renamed", 'slug: "hualien-town-gb4-sparse"', 'slug: "hualien-town"')
    s("a case input moved", "inputs: [5, 3]", "inputs: [3, 5]")
    s("a case expectation edited", 'expected: "taken=2;spentUs=3000;deferred=1"', 'expected: "taken=3;spentUs=4500;deferred=0"')
    s("the digest edited", f'expectedDigest = "{EXPECTED_DIGEST}"', 'expectedDigest = "0000000000000000"')
    s("a float sneaks in", "public static let permilleBase = 1_000\n", "public static let permilleBase = 1_000\n    static let scale: Double = 1\n")
    s("another import", "import Foundation\n", "import Foundation\nimport Metal\n")
    e("engine writes its own budget", "let budget = state == .emergencyShedding ? R.emergencyDropSliceBudgetUs : R.dropSliceBudgetUs",
      "let budget = state == .emergencyShedding ? 6_000 : 4_000")
    e("engine loses the gate", "public static func transition(", "public static func gate(")
    e("engine imports SwiftUI", "import Foundation\n", "import Foundation\nimport SwiftUI\n")
    t("tests use a dollar closure", "func testTheRegistryHasNoProblems() {",
      "func testTheRegistryHasNoProblems() {\n        _ = [1].map { " + chr(36) + "0 }")
    m("heading changed", "（MAP3D-SHADOW-PROXY-64M-BUDGET-SPEC）", "（MAP3D-SHADOW-PROXY）")
    m("decision constants table edited", "| `hysteresisMiB` | 32 |", "| `hysteresisMiB` | 30 |")
    m("decision device table edited", "| `gb8` | 1,200 |", "| `gb8` | 1,300 |")
    m("decision scenario line edited", "\nS03 ", "\nS03 x")
    m("decision case line edited", "\nC12 ", "\nC12 x")
    m("decision digest edited", f"\ndigest={EXPECTED_DIGEST}\n", "\ndigest=ffffffffffffffff\n")
    m("decision boundary dropped", "Map3DFarBoxBatch", "Map3DBoxes")
    return out


def selftest() -> int:
    spec, engine, tests, md = read_all()
    clean, _ = audit(spec, engine, tests, md)
    if clean:
        print("selftest: the repository itself fails the audit:")
        for line in clean:
            print("  " + line)
        return 1
    missed = []
    cases = tampers(spec, engine, tests, md)
    for desc, s, e, t, m in cases:
        found, _ = audit(s, e, t, m)
        if not found:
            missed.append(desc)
    if len(cases) < 40:
        print(f"selftest: only {len(cases)} tampers; at least 40 are required")
        return 1
    if missed:
        print(f"selftest: {len(missed)} of {len(cases)} tampers not caught:")
        for desc in missed:
            print("  " + desc)
        return 1
    print(f"selftest OK: the clean files pass; {len(cases)} of {len(cases)} tampers caught")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="audit the contract (the default)")
    group.add_argument("--selftest", action="store_true", help="tamper with the files in memory and see every tamper caught")
    group.add_argument("--pending", action="store_true", help="list the gameDefault values not yet measured on a device")
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest()
    spec, engine, tests, md = read_all()
    if args.pending:
        lines = pending(spec)
        print(f"{len(lines)} gameDefault values wait for a measurement on a device:")
        for line in lines:
            print("  " + line)
        return 0
    problems, digest = audit(spec, engine, tests, md)
    if problems:
        print(f"{len(problems)} problem(s):")
        for line in problems:
            print("  " + line)
        return 1
    print(f"OK: {len(parse_scenarios(spec))} scenarios and {len(parse_cases(spec))} cases match verbatim; "
          f"{len(parse_constants(spec))} constants, {len(DEVICES)} devices and {len(CONTRACT_BOUNDARIES)} boundaries "
          f"agree with the decision and the code; digest={digest}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
