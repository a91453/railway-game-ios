#!/usr/bin/env python3
"""Decision 1506: audit of the Map3D building vertex pages and mask budget.

Reads, as text and without building anything,

- `Sources/GamePresentation/Map3DVertexPageMaskBudgetSpec.swift`
  (constants, vertex layouts, device memory tiers, the 12 scenarios and the
  16 reference cases),
- `Sources/GamePresentation/Map3DVertexPageMaskBudgetEngine.swift`
  (only Foundation, no floating point, no hard-coded budget numbers),
- `docs/decisions/1506.md` (the constants table, the tier table, the page
  length table, the 16 canonical lines and the pending list),

and recomputes the 16 reference cases with the same integer formulas, line
by line and character by character.

Python 3 standard library only:
    python3 -I tools/map3d-preview/vertex_page_mask_budget_audit.py --check
    python3 -I tools/map3d-preview/vertex_page_mask_budget_audit.py --selftest
    python3 -I tools/map3d-preview/vertex_page_mask_budget_audit.py --pending
    python3 -I tools/map3d-preview/vertex_page_mask_budget_audit.py --summary
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
SPEC = "Sources/GamePresentation/Map3DVertexPageMaskBudgetSpec.swift"
ENGINE = "Sources/GamePresentation/Map3DVertexPageMaskBudgetEngine.swift"
TESTS = "Tests/GamePresentationTests/Map3DVertexPageMaskBudgetTests.swift"
DOC = "docs/decisions/1506.md"
FILES = (SPEC, ENGINE, TESTS, DOC)

HEADING = (
    "### 1506. Map3D 建築頂點 512 頁量化壓縮、自適應索引與 R/RG/RGBA 遮罩貼圖 VRAM 預算契約"
    "（MAP3D-BUILDING-VERTEX-PAGE-AND-MASK-BUDGET-SPEC）"
)

# Words that never appear in these files. Written in pieces so this file
# does not contain them either.
FORBIDDEN = (
    "@" + "claude",
    "/Us" + "ers/",
    "chien" + "linyeh",
    "railway-assets-" + "private",
    "duet-" + "ultra",
    "SwiftRail" + "Mac",
    "upd" + "ate/",
)

SOURCES = ("exactMath", "metalSpec", "gameDefault")

# The decision's pinned values: a change here is a change of the decision.
PINNED = {
    "pageVertexCapacity": (512, "gameDefault"),
    "comparisonPageCapacitySmall": (256, "gameDefault"),
    "comparisonPageCapacityLarge": (1024, "gameDefault"),
    "recentWindow": (6, "gameDefault"),
    "uint16VertexLimit": (65_535, "metalSpec"),
    "uint32VertexLimit": (4_294_967_295, "metalSpec"),
    "uint16IndexBytes": (2, "exactMath"),
    "uint32IndexBytes": (4, "exactMath"),
    "vertexStrideAlignment": (4, "metalSpec"),
    "allocationAlignmentBytes": (4096, "gameDefault"),
    "r8BytesPerTexel": (1, "metalSpec"),
    "rg8BytesPerTexel": (2, "metalSpec"),
    "rgba8BytesPerTexel": (4, "metalSpec"),
    "maskEdgeSmall": (256, "gameDefault"),
    "maskEdgeMedium": (512, "gameDefault"),
    "maskEdgeLarge": (1024, "gameDefault"),
    "maskMinimumEdgeAfterHalving": (256, "gameDefault"),
    "residentRingTrimNumerator": (3, "gameDefault"),
    "residentRingTrimDenominator": (4, "gameDefault"),
    "mebibyte": (1_048_576, "exactMath"),
}
LAYOUTS = {
    "legacyFloat32": (12, 12, 16, 8),
    "packedQuantized8": (12, 4, 4, 4),
}
TIERS = ("ram4GB", "ram6GB", "ram8GB", "ram12GBPlus")
TIER_RAM = {"ram4GB": 4, "ram6GB": 6, "ram8GB": 8, "ram12GBPlus": 12}
DRAW_MODES = ("perPageUInt16", "mergedAdaptive", "mergedForcedUInt16")
CHANNELS = ("water", "farmland", "coast", "roadOcclusion")
FORMAT_SLOTS = {"none": 0, "r8Unorm": 1, "rg8Unorm": 2, "rgba8Unorm": 4}
ACTIONS = ("dropMaskMipmaps", "halveMaskResolution", "switchToPerPageUInt16", "trimResidentRing")
REGION_MINIMUM = {"taiwan": 3, "japanKansai": 2, "japanKanto": 2, "japanChubu": 1, "hongKong": 1}
OTHER_DECISIONS = ("1451", "1482", "1493", "1496", "1498", "1500")
FLOAT_TYPES = re.compile(r"\b(Double|Float|Float16|Float32|Float64|Float80|CGFloat|Decimal)\b")
ENGINE_MAGIC = re.compile(r"(?<![\w.])(512|65_?535|65_?536|4_?096|1_?048_?576|256|1_?024)(?![\w.])")
ENGINE_SYMBOLS = (
    "func evaluateBuilding(", "func evaluateMask(", "func evaluateGate(", "func referenceLines(",
    "func packedPageCount(", "func indexWidth(", "struct Map3DVertexPagePacker",
    "throw .sRGBMaskRejected", "throw .orientationRejected(", "throw .indexOverflow(vertexCount: vertexCount, limit: Registry.uint16VertexLimit)",
    "throw .indexOverflow(vertexCount: vertexCount, limit: Registry.uint32VertexLimit)",
)


# MARK: - Parsing


def number(text: str) -> int:
    return int(text.replace("_", "").replace(",", ""))


def parse_spec(text: str) -> dict:
    spec: dict = {}
    spec["imports"] = re.findall(r"^\s*import\s+(\w+)", text, re.M)
    spec["constants"] = [
        (m[0], number(m[1]), m[2])
        for m in re.findall(r'(?<!\w)constant\("(\w+)", ([\d_]+), \.(\w+), "', text)
    ]
    spec["lets"] = {m[0]: number(m[1]) for m in re.findall(r"^\s*static let (\w+) = ([\d_]+)\s*$", text, re.M)}
    spec["layouts"] = [
        (m[0], int(m[1]), int(m[2]), int(m[3]), int(m[4]), m[5])
        for m in re.findall(r"(?<!\w)layout\(\.(\w+), position: (\d+), normal: (\d+), color: (\d+), uv: (\d+), \.(\w+)\)", text)
    ]
    spec["tiers"] = [
        (m[0], m[1], int(m[2]), int(m[3]), int(m[4]), m[5])
        for m in re.findall(r'(?<!\w)tier\(\.(\w+), "([^"]+)", ram: (\d+), softMiB: (\d+), hardMiB: (\d+), \.(\w+)\)', text)
    ]
    spec["scenarios"] = []
    for m in re.finditer(
        r'(?<!\w)scenario\("([\w-]+)", "([^"]+)", \.(\w+), tiles: ([\d_]+), quads: ([\d_]+), loose: ([\d_]+), '
        r'uv: (true|false), draw: \.(\w+), edge: (\d+), mip: (true|false), channels: \[(.*?)\]\)',
        text,
    ):
        spec["scenarios"].append({
            "id": m[1], "name": m[2], "region": m[3], "tiles": number(m[4]),
            "quads": number(m[5]), "loose": number(m[6]), "uv": m[7] == "true", "draw": m[8],
            "edge": int(m[9]), "mip": m[10] == "true", "channels": parse_channels(m[11]),
        })
    spec["vertexCases"] = [
        {"id": m[0], "quads": number(m[1]), "loose": number(m[2]), "uv": m[3] == "true", "draw": m[4], "expected": m[5]}
        for m in re.findall(
            r'(?<!\w)vertexCase\("([\w-]+)", quads: ([\d_]+), loose: ([\d_]+), uv: (true|false), draw: \.(\w+), expected: "([^"]*)"\)',
            text,
        )
    ]
    spec["maskCases"] = [
        {"id": m[0], "edge": int(m[1]), "mip": m[2] == "true", "channels": parse_channels(m[3]), "expected": m[4]}
        for m in re.findall(
            r'(?<!\w)maskCase\("([\w-]+)", edge: (\d+), mip: (true|false), channels: \[(.*?)\], expected: "([^"]*)"\)',
            text,
        )
    ]
    spec["budgetCases"] = [
        {"id": m[0], "scenario": m[1], "tier": m[2], "expected": m[3]}
        for m in re.findall(r'(?<!\w)budgetCase\("([\w-]+)", scenario: "([\w-]+)", tier: \.(\w+), expected: "([^"]*)"\)', text)
    ]
    return spec


def parse_channels(text: str) -> list:
    return [(m[0], number(m[1])) for m in re.findall(r"cover\(\.(\w+), ([\d_]+)\)", text)]


def section(doc: str, prefix: str) -> str:
    lines = doc.splitlines()
    out: list = []
    inside = False
    for line in lines:
        if line.startswith("## "):
            inside = line.startswith(prefix)
            continue
        if inside:
            out.append(line)
    return "\n".join(out)


def parse_doc(doc: str) -> dict:
    parsed: dict = {"first": doc.splitlines()[0] if doc else ""}
    parsed["constants"] = [
        (m[0], number(m[1]), m[2])
        for m in re.findall(r"^\| `(\w+)` \| ([\d_,]+) \| (exactMath|metalSpec|gameDefault) \|", doc, re.M)
    ]
    parsed["tiers"] = [
        (m[0], int(m[1]), int(m[2]), int(m[3]), m[4])
        for m in re.findall(r"^\| `(ram\w+)` \| (\d+)\+? GB \| (\d+) MiB \| (\d+) MiB \| (\w+) \|", doc, re.M)
    ]
    parsed["pageLengths"] = [
        (int(m[0]), int(m[1]))
        for m in re.findall(r"^\| 頁長 (\d+) \| (\d+) \|", doc, re.M)
    ]
    block = re.search(r"```text\n(.*?)```", doc, re.S)
    parsed["lines"] = block[1].strip("\n").splitlines() if block else []
    parsed["pending"] = section(doc, "## 8.")
    return parsed


# MARK: - The integer formulas (the Swift engine's, independently)


def ceil_div(a: int, b: int) -> int:
    return (a + b - 1) // b


def align_up(size: int, alignment: int) -> int:
    return 0 if size == 0 else ceil_div(size, alignment) * alignment


def page_count(vertices: int, capacity: int) -> int:
    return ceil_div(vertices, capacity)


def packed_page_count(quads: int, loose: int, capacity: int) -> int:
    per_page = capacity // 4
    pages = quads // per_page
    rest = quads % per_page
    used = 0
    if rest:
        pages += 1
        used = 4 * rest
    if loose:
        if used:
            take = min((capacity - used) // 3, loose)
            loose -= take
        if loose:
            pages += ceil_div(loose, capacity // 3)
    return pages


class Model:
    def __init__(self, spec: dict):
        self.c = {cid: value for cid, value, _ in spec["constants"]}
        self.layouts = {row[0]: row for row in spec["layouts"]}
        self.tiers = {row[0]: row for row in spec["tiers"]}
        self.scenarios = {row["id"]: row for row in spec["scenarios"]}

    def stride(self, layout: str, uv: bool) -> int:
        _, pos, normal, color, tex, _ = self.layouts[layout]
        return pos + normal + color + (tex if uv else 0)

    def building(self, quads: int, loose: int, uv: bool, draw: str) -> dict:
        c = self.c
        vertices = 4 * quads + 3 * loose
        indices = 6 * quads + 3 * loose
        pages = packed_page_count(quads, loose, c["pageVertexCapacity"])
        if draw == "perPageUInt16":
            width, draws = "uint16", pages
        else:
            if vertices > c["uint32VertexLimit"]:
                raise ValueError("indexOverflow")
            if vertices <= c["uint16VertexLimit"]:
                width = "uint16"
            elif draw == "mergedForcedUInt16":
                raise ValueError("indexOverflow")
            else:
                width = "uint32"
            draws = 1 if vertices else 0
        index_bytes_each = c["uint16IndexBytes"] if width == "uint16" else c["uint32IndexBytes"]
        vertex_bytes = vertices * self.stride("packedQuantized8", uv)
        index_bytes = indices * index_bytes_each
        aligned = align_up(vertex_bytes, c["allocationAlignmentBytes"]) + align_up(index_bytes, c["allocationAlignmentBytes"])
        legacy = vertices * self.stride("legacyFloat32", uv) + indices * c["uint32IndexBytes"]
        saved = legacy - vertex_bytes - index_bytes
        permille = saved * 1000 // legacy if legacy else 0
        return {
            "vertices": vertices, "pages": pages, "index": width, "draws": draws,
            "vertexBytes": vertex_bytes, "indexBytes": index_bytes, "alignedBytes": aligned,
            "legacyBytes": legacy, "savedPermille": permille,
        }

    def mask(self, edge: int, mip: bool, channels: list) -> dict:
        c = self.c
        active = sum(1 for _, covered in channels if covered > 0)
        empty = len(channels) - active
        fmt = format_for(active)
        declared_fmt = format_for(len(channels))
        texels = mip_texels(edge, mip)
        raw = texels * bytes_per_texel(c, fmt)
        aligned = align_up(raw, c["allocationAlignmentBytes"])
        declared = align_up(texels * bytes_per_texel(c, declared_fmt), c["allocationAlignmentBytes"])
        levels = 0 if fmt == "none" else (edge.bit_length() if mip else 1)
        return {
            "format": fmt, "mipLevels": levels, "rawBytes": raw, "alignedBytes": aligned,
            "emptyDropped": empty, "wastedSlots": FORMAT_SLOTS[fmt] - active, "savedBytes": declared - aligned,
            "active": active,
        }

    def tile_bytes(self, state: dict) -> int:
        building = self.building(state["quads"], state["loose"], state["uv"], state["draw"])
        mask = self.mask(state["edge"], state["mip"], state["channels"])
        return building["alignedBytes"] + mask["alignedBytes"]

    def status(self, total: int, tier: str) -> str:
        _, _, _, soft, hard, _ = self.tiers[tier]
        mib = self.c["mebibyte"]
        if total <= soft * mib:
            return "withinBudget"
        if total <= hard * mib:
            return "pressureWarning"
        return "exceeded"

    def gate(self, scenario_id: str, tier: str) -> dict:
        state = dict(self.scenarios[scenario_id])
        state["channels"] = list(state["channels"])
        c = self.c
        total = state["tiles"] * self.tile_bytes(state)
        status = self.status(total, tier)
        soft = self.tiers[tier][3] * c["mebibyte"]
        actions: list = []
        projected = total
        if status != "withinBudget":
            for action in ACTIONS:
                if projected <= soft:
                    break
                mask = self.mask(state["edge"], state["mip"], state["channels"])
                if action == "dropMaskMipmaps":
                    if not (state["mip"] and mask["format"] != "none"):
                        continue
                    state["mip"] = False
                elif action == "halveMaskResolution":
                    if not (mask["format"] != "none" and state["edge"] > c["maskMinimumEdgeAfterHalving"]):
                        continue
                    state["edge"] //= 2
                    state["channels"] = [(name, ceil_div(covered, 4)) for name, covered in state["channels"]]
                elif action == "switchToPerPageUInt16":
                    building = self.building(state["quads"], state["loose"], state["uv"], state["draw"])
                    if not (state["draw"] == "mergedAdaptive" and building["index"] == "uint32"):
                        continue
                    state["draw"] = "perPageUInt16"
                elif action == "trimResidentRing":
                    if state["tiles"] <= 1:
                        continue
                    state["tiles"] = max(1, state["tiles"] * c["residentRingTrimNumerator"] // c["residentRingTrimDenominator"])
                actions.append(action)
                projected = state["tiles"] * self.tile_bytes(state)
        return {
            "total": total, "status": status, "actions": actions,
            "projected": projected, "projectedStatus": self.status(projected, tier),
        }


def format_for(active: int) -> str:
    return {0: "none", 1: "r8Unorm", 2: "rg8Unorm"}.get(active, "rgba8Unorm")


def bytes_per_texel(c: dict, fmt: str) -> int:
    return {"none": 0, "r8Unorm": c["r8BytesPerTexel"], "rg8Unorm": c["rg8BytesPerTexel"], "rgba8Unorm": c["rgba8BytesPerTexel"]}[fmt]


def mip_texels(edge: int, mip: bool) -> int:
    total = 0
    size = edge
    while True:
        total += size * size
        if not mip or size == 1:
            return total
        size //= 2


def vertex_line(case: dict, model: Model) -> str:
    r = model.building(case["quads"], case["loose"], case["uv"], case["draw"])
    return (
        f"{case['id']} vertices={r['vertices']} pages={r['pages']} index={r['index']} draws={r['draws']} "
        f"vertexBytes={r['vertexBytes']} indexBytes={r['indexBytes']} alignedBytes={r['alignedBytes']} "
        f"legacyBytes={r['legacyBytes']} savedPermille={r['savedPermille']}"
    )


def mask_line(case: dict, model: Model) -> str:
    r = model.mask(case["edge"], case["mip"], case["channels"])
    return (
        f"{case['id']} format={r['format']} mipLevels={r['mipLevels']} rawBytes={r['rawBytes']} "
        f"alignedBytes={r['alignedBytes']} emptyDropped={r['emptyDropped']} wastedSlots={r['wastedSlots']} "
        f"savedBytes={r['savedBytes']}"
    )


def budget_line(case: dict, model: Model) -> str:
    r = model.gate(case["scenario"], case["tier"])
    actions = ",".join(r["actions"]) or "none"
    return (
        f"{case['id']} total={r['total']} status={r['status']} actions={actions} "
        f"projected={r['projected']} projectedStatus={r['projectedStatus']}"
    )


def body(case: dict) -> str:
    return case["expected"]


# MARK: - The check


def read_texts(root: Path) -> dict:
    texts = {}
    for name in FILES + (Path(__file__).resolve().relative_to(root).as_posix(),):
        path = root / name
        texts[name] = path.read_text(encoding="utf-8") if path.exists() else None
    return texts


def check(texts: dict) -> list:
    problems: list = []
    for name in FILES:
        if texts.get(name) is None:
            problems.append(f"{name} 不存在")
    if problems:
        return problems
    for name, text in texts.items():
        if text is None:
            continue
        for word in FORBIDDEN:
            if word in text:
                problems.append(f"{name} 有禁止詞 {word!r}")

    spec_text, engine_text, doc_text = texts[SPEC], texts[ENGINE], texts[DOC]
    for name, text in ((SPEC, spec_text), (ENGINE, engine_text)):
        imports = re.findall(r"^\s*import\s+(\w+)", text, re.M)
        if imports != ["Foundation"]:
            problems.append(f"{name} 只能 import Foundation，現在是 {imports}")
        code = strip_comments(text)
        for m in FLOAT_TYPES.finditer(code):
            problems.append(f"{name} 用了浮點型別 {m[1]}")
    engine_code = strip_comments(engine_text)
    for m in ENGINE_MAGIC.finditer(engine_code):
        problems.append(f"{ENGINE} 寫死了預算數字 {m[1]}；改讀 Map3DVertexPageMaskBudgetRegistry")
    for symbol in ENGINE_SYMBOLS:
        if symbol not in engine_text:
            problems.append(f"{ENGINE} 少了 {symbol}")
    if "Map3DVertexPageMaskBudgetRegistry" not in texts[TESTS]:
        problems.append(f"{TESTS} 沒有測 Map3DVertexPageMaskBudgetRegistry")

    spec = parse_spec(spec_text)
    problems += check_constants(spec)
    problems += check_layouts(spec)
    problems += check_tiers(spec)
    problems += check_scenarios(spec)
    if problems:
        return problems
    model = Model(spec)
    lines = problems_and_lines(spec, model, problems)
    problems += check_doc(doc_text, spec, model, lines)
    return problems


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    return re.sub(r"//[^\n]*", "", text)


def check_constants(spec: dict) -> list:
    problems = []
    ids = [cid for cid, _, _ in spec["constants"]]
    for cid in sorted({i for i in ids if ids.count(i) > 1}):
        problems.append(f"常數 {cid} 重複")
    table = {cid: (value, source) for cid, value, source in spec["constants"]}
    for cid, (value, source) in table.items():
        if source not in SOURCES:
            problems.append(f"常數 {cid} 的來源級別 {source} 不是 {SOURCES}")
        if cid not in spec["lets"]:
            problems.append(f"常數 {cid} 沒有 static let")
        elif spec["lets"][cid] != value:
            problems.append(f"常數 {cid}：表上 {value}，static let 是 {spec['lets'][cid]}")
    for cid, pinned in PINNED.items():
        if cid not in table:
            problems.append(f"少了常數 {cid}")
        elif table[cid] != pinned:
            problems.append(f"常數 {cid} 應該是 {pinned}，現在是 {table[cid]}")
    if table.get("pageVertexCapacity", (0,))[0] % 4:
        problems.append("頁容量要是 4 的倍數，四邊形才不會跨頁")
    return problems


def check_layouts(spec: dict) -> list:
    problems = []
    found = {row[0]: row for row in spec["layouts"]}
    if len(spec["layouts"]) != len(LAYOUTS) or set(found) != set(LAYOUTS):
        problems.append(f"頂點格式應該正好是 {sorted(LAYOUTS)}，現在是 {[r[0] for r in spec['layouts']]}")
    for name, expected in LAYOUTS.items():
        row = found.get(name)
        if row is None:
            continue
        if row[1:5] != expected:
            problems.append(f"頂點格式 {name} 應該是 {expected}，現在是 {row[1:5]}")
        if row[5] != "exactMath":
            problems.append(f"頂點格式 {name} 的來源應該是 exactMath")
        for uv in (False, True):
            stride = sum(row[1:4]) + (row[4] if uv else 0)
            if stride % 4:
                problems.append(f"頂點格式 {name} 的步幅 {stride} 不是 4 的倍數")
    return problems


def check_tiers(spec: dict) -> list:
    problems = []
    ids = tuple(row[0] for row in spec["tiers"])
    if ids != TIERS:
        problems.append(f"記憶體檔位應該依序是 {TIERS}，現在是 {ids}")
        return problems
    previous = (0, 0)
    for tid, _, ram, soft, hard, source in spec["tiers"]:
        if ram != TIER_RAM[tid]:
            problems.append(f"檔位 {tid} 的 RAM 應該是 {TIER_RAM[tid]} GB")
        if not 0 < soft < hard:
            problems.append(f"檔位 {tid} 的軟上限 {soft} 要小於硬上限 {hard}")
        if soft <= previous[0] or hard <= previous[1]:
            problems.append(f"檔位 {tid} 的上限沒有比前一檔大")
        if source != "gameDefault":
            problems.append(f"檔位 {tid} 還沒實機量過，來源應該是 gameDefault")
        previous = (soft, hard)
    return problems


def check_scenarios(spec: dict) -> list:
    problems = []
    rows = spec["scenarios"]
    if len(rows) != 12:
        problems.append(f"代表性街廓應該是 12 組，現在是 {len(rows)}")
    ids = [row["id"] for row in rows]
    for sid in sorted({i for i in ids if ids.count(i) > 1}):
        problems.append(f"街廓 {sid} 重複")
    regions: dict = {}
    for row in rows:
        regions[row["region"]] = regions.get(row["region"], 0) + 1
        if row["draw"] not in DRAW_MODES or row["draw"] == "mergedForcedUInt16":
            problems.append(f"街廓 {row['id']} 的繪製模式 {row['draw']} 不能用在預算情境")
        if row["edge"] not in (256, 512, 1024):
            problems.append(f"街廓 {row['id']} 的遮罩邊長 {row['edge']} 不是 256/512/1024")
        if row["tiles"] < 1:
            problems.append(f"街廓 {row['id']} 的常駐圖磚數要至少 1")
        names = [name for name, _ in row["channels"]]
        if len(set(names)) != len(names) or any(name not in CHANNELS for name in names):
            problems.append(f"街廓 {row['id']} 的遮罩通道重複或不認得：{names}")
        for name, covered in row["channels"]:
            if covered > row["edge"] * row["edge"]:
                problems.append(f"街廓 {row['id']} 的 {name} 覆蓋 {covered} 超過圖磚的 texel 數")
    for region, minimum in REGION_MINIMUM.items():
        if regions.get(region, 0) < minimum:
            problems.append(f"地區 {region} 要至少 {minimum} 組街廓")
    if not any(r["quads"] == 0 and r["loose"] == 0 and all(c == 0 for _, c in r["channels"]) for r in rows):
        problems.append("少了全空圖磚（沒有建物、遮罩全空）")
    if not any(r["draw"] == "mergedAdaptive" and 4 * r["quads"] + 3 * r["loose"] > 65_535 for r in rows):
        problems.append("少了頂點數超過 65_535、合併繪製必須切 32-bit 索引的圖磚")
    return problems


def problems_and_lines(spec: dict, model: Model, problems: list) -> list:
    counts = (len(spec["vertexCases"]), len(spec["maskCases"]), len(spec["budgetCases"]))
    if counts != (6, 6, 4):
        problems.append(f"參考個案應該是 6/6/4 共 16 個，現在是 {counts}")
    ids = [c["id"] for key in ("vertexCases", "maskCases", "budgetCases") for c in spec[key]]
    for cid in sorted({i for i in ids if ids.count(i) > 1}):
        problems.append(f"參考個案 {cid} 重複")
    lines = []
    for case in spec["vertexCases"]:
        lines.append(recompute(case, model, vertex_line, problems))
    for case in spec["maskCases"]:
        lines.append(recompute(case, model, mask_line, problems))
    for case in spec["budgetCases"]:
        if case["scenario"] not in model.scenarios or case["tier"] not in model.tiers:
            problems.append(f"參考個案 {case['id']} 指向不存在的街廓或檔位")
            continue
        lines.append(recompute(case, model, budget_line, problems))
    return [line for line in lines if line]


def recompute(case: dict, model: Model, render, problems: list) -> str:
    try:
        line = render(case, model)
    except (ValueError, KeyError) as error:
        problems.append(f"參考個案 {case['id']} 算不出來：{error}")
        return ""
    expected = f"{case['id']} {case['expected']}"
    if line != expected:
        problems.append(f"參考個案 {case['id']}：Swift 寫 {expected!r}，重算是 {line!r}")
    return line


def check_doc(doc: str, spec: dict, model: Model, lines: list) -> list:
    problems = []
    parsed = parse_doc(doc)
    if parsed["first"] != HEADING:
        problems.append(f"{DOC} 第一行應該是決策標題")
    for number_ in OTHER_DECISIONS:
        if f"決策 {number_}" not in doc and f"{number_}.md" not in doc:
            problems.append(f"{DOC} 沒有交代和決策 {number_} 的邊界")
    swift_constants = sorted(spec["constants"])
    if sorted(parsed["constants"]) != swift_constants:
        problems.append(f"{DOC} 的常數表和 Swift 不一致：文件 {sorted(parsed['constants'])}，Swift {swift_constants}")
    swift_tiers = [(t[0], t[2], t[3], t[4], t[5]) for t in spec["tiers"]]
    if parsed["tiers"] != swift_tiers:
        problems.append(f"{DOC} 的檔位表和 Swift 不一致：文件 {parsed['tiers']}，Swift {swift_tiers}")
    xinyi = model.scenarios.get("taipei-xinyi-highrise")
    if xinyi is None:
        problems.append("少了街廓 taipei-xinyi-highrise（頁長對比表用它）")
    else:
        expected = [
            (cap, packed_page_count(xinyi["quads"], xinyi["loose"], cap))
            for cap in (model.c["comparisonPageCapacitySmall"], model.c["pageVertexCapacity"], model.c["comparisonPageCapacityLarge"])
        ]
        if parsed["pageLengths"] != expected:
            problems.append(f"{DOC} 的頁長對比表應該是 {expected}，現在是 {parsed['pageLengths']}")
    if parsed["lines"] != lines:
        problems.append(f"{DOC} 的 16 行逐字核對和重算不一致：文件 {parsed['lines']}，重算 {lines}")
    for cid, _, source in spec["constants"]:
        if source == "gameDefault" and f"`{cid}`" not in parsed["pending"]:
            problems.append(f"{DOC} 的未決清單（§8）沒有遊戲預設 {cid}")
    for tid in TIERS:
        if f"`{tid}`" not in parsed["pending"]:
            problems.append(f"{DOC} 的未決清單（§8）沒有檔位 {tid}")
    return problems


# MARK: - Output


def pending(texts: dict) -> list:
    spec = parse_spec(texts[SPEC])
    rows = []
    for cid, value, source in spec["constants"]:
        if source == "gameDefault":
            rows.append(f"常數 {cid} = {value}（gameDefault，待實機量測）")
    for tid, name, ram, soft, hard, source in spec["tiers"]:
        rows.append(f"檔位 {tid}（{name}）軟上限 {soft} MiB／硬上限 {hard} MiB（{source}，待實機量測）")
    for row in spec["scenarios"]:
        rows.append(f"街廓 {row['id']}（{row['name']}）的建物量、常駐圖磚數與遮罩覆蓋（gameDefault 估計，待真資料）")
    for line in parse_doc(texts[DOC])["pending"].splitlines():
        if re.match(r"^- \*\*P\d+", line):
            rows.append("文件 " + line[2:])
    return rows


def summary(texts: dict) -> list:
    spec = parse_spec(texts[SPEC])
    model = Model(spec)
    out = []
    for row in spec["scenarios"]:
        building = model.building(row["quads"], row["loose"], row["uv"], row["draw"])
        mask = model.mask(row["edge"], row["mip"], row["channels"])
        statuses = " ".join(f"{tid}={model.gate(row['id'], tid)['status']}" for tid in TIERS)
        out.append(
            f"{row['id']}: vertices={building['vertices']} pages={building['pages']} index={building['index']} "
            f"mask={mask['format']} tiles={row['tiles']} {statuses}"
        )
    problems: list = []
    out += problems_and_lines(spec, model, problems)
    return out + [f"PROBLEM {p}" for p in problems]


# MARK: - Self-test


def selftest() -> int:
    failures = 0

    def expect(name: str, condition: bool) -> None:
        nonlocal failures
        if not condition:
            failures += 1
            print(f"FAIL {name}")

    # The formulas on their own.
    expect("511 頂點一頁", page_count(511, 512) == 1)
    expect("512 頂點一頁", page_count(512, 512) == 1)
    expect("513 頂點兩頁", page_count(513, 512) == 2)
    expect("127 四邊形 + 1 三角形一頁", packed_page_count(127, 1, 512) == 1)
    expect("128 四邊形一頁", packed_page_count(128, 0, 512) == 1)
    expect("126 四邊形 + 3 三角形兩頁", packed_page_count(126, 3, 512) == 2)
    expect("4 KiB 對齊", align_up(1, 4096) == 4096 and align_up(4096, 4096) == 4096 and align_up(0, 4096) == 0)
    expect("1024 mip 鏈 texel", mip_texels(1024, True) == 1_398_101)
    expect("1024 無 mip", mip_texels(1024, False) == 1_048_576)

    texts = read_texts(ROOT)
    base = check(texts)
    expect("目前的檔案通過", base == [])
    for problem in base:
        print(f"  {problem}")

    tampers = [
        ("頁容量 512→511", SPEC, 'constant("pageVertexCapacity", 512,', 'constant("pageVertexCapacity", 511,'),
        ("頁容量 static let 不一致", SPEC, "static let pageVertexCapacity = 512", "static let pageVertexCapacity = 1024"),
        ("去重窗 6→7", SPEC, 'constant("recentWindow", 6,', 'constant("recentWindow", 7,'),
        ("UInt16 上限 65_535→65_536", SPEC, 'constant("uint16VertexLimit", 65_535,', 'constant("uint16VertexLimit", 65_536,'),
        ("UInt16 上限的來源改成 gameDefault", SPEC, 'constant("uint16VertexLimit", 65_535, .metalSpec,', 'constant("uint16VertexLimit", 65_535, .gameDefault,'),
        ("4 KiB 對齊改成 exactMath", SPEC, 'constant("allocationAlignmentBytes", 4096, .gameDefault,', 'constant("allocationAlignmentBytes", 4096, .exactMath,'),
        ("4 KiB 改 16 KiB", SPEC, 'constant("allocationAlignmentBytes", 4096,', 'constant("allocationAlignmentBytes", 16384,'),
        ("RG8 每 texel 3 B", SPEC, 'constant("rg8BytesPerTexel", 2,', 'constant("rg8BytesPerTexel", 3,'),
        ("常數重複", SPEC, 'constant("recentWindow", 6,', 'constant("pageVertexCapacity", 512, .gameDefault, "x"),\n        constant("recentWindow", 6,'),
        ("舊格式色彩 16→12", SPEC, "layout(.legacyFloat32, position: 12, normal: 12, color: 16,", "layout(.legacyFloat32, position: 12, normal: 12, color: 12,"),
        ("量化法線 4→3（破壞 4 B 對齊）", SPEC, "layout(.packedQuantized8, position: 12, normal: 4,", "layout(.packedQuantized8, position: 12, normal: 3,"),
        ("量化 UV 4→8", SPEC, "color: 4, uv: 4, .exactMath)", "color: 4, uv: 8, .exactMath)"),
        ("檔位軟上限大於硬上限", SPEC, 'tier(.ram4GB, "4 GB 機種", ram: 4, softMiB: 96, hardMiB: 128,', 'tier(.ram4GB, "4 GB 機種", ram: 4, softMiB: 160, hardMiB: 128,'),
        ("檔位標成 metalSpec", SPEC, 'softMiB: 384, hardMiB: 512, .gameDefault)', 'softMiB: 384, hardMiB: 512, .metalSpec)'),
        ("少一個檔位", SPEC, 'tier(.ram6GB,', 'xtier(.ram6GB,'),
        ("少一組街廓", SPEC, 'scenario("nagoya-sakae",', 'xscenario("nagoya-sakae",'),
        ("街廓 id 重複", SPEC, 'scenario("osaka-namba",', 'scenario("osaka-umeda",'),
        ("遮罩邊長 2000", SPEC, "edge: 512, mip: true, channels: [cover(.water", "edge: 2000, mip: true, channels: [cover(.water"),
        ("全空圖磚有了水體", SPEC, 'channels: [cover(.water, 0), cover(.coast, 0)])', 'channels: [cover(.water, 9), cover(.coast, 0)])'),
        ("超大圖磚改成逐頁繪製", SPEC, 'tiles: 36, quads: 24_000, loose: 2_000, uv: true, draw: .mergedAdaptive', 'tiles: 36, quads: 24_000, loose: 2_000, uv: true, draw: .perPageUInt16'),
        ("頂點個案期望值 +1", SPEC, 'expected: "vertices=511 pages=1', 'expected: "vertices=512 pages=1'),
        ("513 頂點寫成一頁", SPEC, 'expected: "vertices=513 pages=2', 'expected: "vertices=513 pages=1'),
        ("65_536 寫成 uint16", SPEC, 'expected: "vertices=65536 pages=128 index=uint32', 'expected: "vertices=65536 pages=128 index=uint16'),
        ("遮罩個案 1 MiB 寫錯", SPEC, "format=r8Unorm mipLevels=1 rawBytes=1048576", "format=r8Unorm mipLevels=1 rawBytes=1048577"),
        ("空遮罩寫成 r8", SPEC, 'expected: "format=none', 'expected: "format=r8Unorm'),
        ("預算個案狀態寫錯", SPEC, "status=exceeded actions=dropMaskMipmaps", "status=pressureWarning actions=dropMaskMipmaps"),
        ("少一個參考個案", SPEC, 'maskCase("mk-05', 'xmaskCase("mk-05'),
        ("預算個案指向不存在的街廓", SPEC, 'scenario: "taipei-daan-midrise", tier:', 'scenario: "taipei-daan-nowhere", tier:'),
        ("Spec import Metal", SPEC, "import Foundation", "import Foundation\nimport Metal"),
        ("Spec 用 Double", SPEC, "enum Map3DVertexPageMaskBudgetRegistry {", "enum Map3DVertexPageMaskBudgetRegistry {\n    static let ratio: Double = 0"),
        ("Engine 用 Float", ENGINE, "enum Map3DVertexPageMaskBudgetEngine {", "enum Map3DVertexPageMaskBudgetEngine {\n    static let scale: Float = 1"),
        ("Engine 寫死 512", ENGINE, "enum Map3DVertexPageMaskBudgetEngine {", "enum Map3DVertexPageMaskBudgetEngine {\n    static let capacity = 512"),
        ("Engine 寫死 65_535", ENGINE, "enum Map3DVertexPageMaskBudgetEngine {", "enum Map3DVertexPageMaskBudgetEngine {\n    static let limit = 65_535"),
        ("Engine 拿掉 sRGB 拒絕", ENGINE, "throw .sRGBMaskRejected", "throw .invalidMaskEdge(0)"),
        ("Engine 拿掉 16-bit 溢位防線", ENGINE, "throw .indexOverflow(vertexCount: vertexCount, limit: Registry.uint16VertexLimit)", "return .uint16"),
        ("Engine import UIKit", ENGINE, "import Foundation", "import Foundation\nimport UIKit"),
        ("文件標題改了", DOC, "### 1506. Map3D", "### 1507. Map3D"),
        ("文件常數表值不一致", DOC, "| `recentWindow` | 6 |", "| `recentWindow` | 8 |"),
        ("文件檔位表不一致", DOC, "| `ram8GB` | 8 GB | 256 MiB |", "| `ram8GB` | 8 GB | 255 MiB |"),
        ("文件逐字行改一字", DOC, "mk-01-r8-1024 format=r8Unorm", "mk-01-r8-1024 format=r8unorm"),
        ("文件頁長表不一致", DOC, "| 頁長 512 |", "| 頁長 513 |"),
        ("文件未決清單少了遊戲預設", DOC, "`maskMinimumEdgeAfterHalving`", "maskMinimumEdgeAfterHalving"),
        ("文件沒提決策 1493", DOC, "決策 1493", "決策 X493"),
        ("文件出現私人路徑", DOC, "## 1.", "/Us" + "ers/x\n\n## 1."),
        ("測試檔出現禁止詞", TESTS, "import XCTest", "import XCTest\n// " + "@" + "claude"),
        ("測試檔不見", TESTS, None, None),
    ]
    caught = 0
    for name, path, old, new in tampers:
        mutated = dict(texts)
        if old is None:
            mutated[path] = None
        else:
            if mutated[path] is None or old not in mutated[path]:
                expect(f"竄改「{name}」找不到原文 {old!r}", False)
                continue
            mutated[path] = mutated[path].replace(old, new, 1)
        if check(mutated):
            caught += 1
        else:
            expect(f"竄改「{name}」沒被攔下", False)
    expect(f"竄改測試至少 30 種（現在 {len(tampers)}）", len(tampers) >= 30)
    print(f"selftest: {caught}/{len(tampers)} 種竄改被攔下，失敗 {failures} 項")
    return 1 if failures else 0


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description="Decision 1506 audit")
    parser.add_argument("--check", action="store_true", help="檢查 Swift、文件與 16 個個案；有差異就以 1 結束")
    parser.add_argument("--selftest", action="store_true", help="公式單元測試與竄改測試")
    parser.add_argument("--pending", action="store_true", help="列出還沒實機量測的遊戲預設（未決清單）")
    parser.add_argument("--summary", action="store_true", help="印出 12 組街廓在 4 個檔位的結果與 16 行逐字核對")
    args = parser.parse_args(argv)
    if not (args.check or args.selftest or args.pending or args.summary):
        args.check = True
    status = 0
    texts = read_texts(ROOT)
    if args.check:
        problems = check(texts)
        for problem in problems:
            print(f"差異：{problem}")
        print(f"check: 差異 {len(problems)} 項")
        status |= 1 if problems else 0
    if args.summary:
        print("\n".join(summary(texts)))
    if args.pending:
        rows = pending(texts)
        print("\n".join(rows))
        print(f"pending: {len(rows)} 項")
    if args.selftest:
        status |= selftest()
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
