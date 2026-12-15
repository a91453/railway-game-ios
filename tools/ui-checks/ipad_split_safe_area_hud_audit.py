#!/usr/bin/env python3
"""Audit of decision 1528 (IPAD-SPLIT-SAFE-AREA-HUD-SPEC).

Reads Sources/GamePresentation/IPadSplitSafeAreaHudSpec.swift,
Sources/GamePresentation/IPadSplitSafeAreaHudEngine.swift and
docs/decisions/1528.md, checks the constants, devices, window matrix,
panels, scenarios and cases against the decision's tables, lays out every
window with every order of open panels and checks each layout (inside the
safe area, no overlap, gaps of at least panelGapPt, touch targets of at
least 44 x 44 pt, at least 520 permille of map), and recomputes the sixteen
standard cases with the engine's integer formulas, comparing each output
string exactly with the registry and the decision.

  --check     run every check (the default)
  --selftest  tamper with in-memory copies in 40 or more ways; each must be caught
  --pending   list every value still marked gameDefault

Python standard library only.
"""

import argparse
import itertools
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PATHS = {
    "spec": "Sources/GamePresentation/IPadSplitSafeAreaHudSpec.swift",
    "engine": "Sources/GamePresentation/IPadSplitSafeAreaHudEngine.swift",
    "decision": "docs/decisions/1528.md",
    "tests": "Tests/GamePresentationTests/IPadSplitSafeAreaHudTests.swift",
    "tool": "tools/ui-checks/ipad_split_safe_area_hud_audit.py",
}
HEADING = (
    "### 1528. iPad 分割視窗（Slide Over／1/3／1/2／2/3／全螢幕橫直屏）安全區、"
    "HUD 面板避讓與觸控目標契約（IPAD-SPLIT-SAFE-AREA-HUD-SPEC）"
)
FORMULA_VERSION = "ipad-split-safe-area-hud-v1"
SOURCES = {"exactMath", "publicSpec", "gameDefault"}
PANELS = ["topStatusBar", "bottomToolDock", "trainInspectorDrawer", "timetableBoardSheet", "minimapAndCameraControls"]
DRAWERS = ["trainInspectorDrawer", "timetableBoardSheet"]
MINIMAP = "minimapAndCameraControls"
CONFIGURATIONS = ["fullScreenLandscape", "fullScreenPortrait", "splitTwoThirds", "splitOneHalf",
                  "splitOneThirdOrSlideOver"]
EXPECTED_DEVICES = {"ipadMini": (744, 1133), "ipadAir11": (820, 1180), "ipadPro13": (1032, 1376)}
EXPECTED_CONSTANTS = {
    "minTouchTargetPt": ("pt", "exactMath"), "maxOverlapAreaPt2": ("pt2", "exactMath"),
    "permilleDenominator": ("permille", "exactMath"), "statusBarInsetPt": ("pt", "gameDefault"),
    "topHandleClearancePt": ("pt", "gameDefault"), "bottomHomeInsetPt": ("pt", "gameDefault"),
    "panelGapPt": ("pt", "gameDefault"), "compactMaxWidthPt": ("pt", "gameDefault"),
    "regularMinWidthPt": ("pt", "gameDefault"), "minClearMapPermille": ("permille", "gameDefault"),
    "fullScreenDualTargetPermille": ("permille", "gameDefault"), "topBarHeightPt": ("pt", "gameDefault"),
    "topBarMaxWidthPt": ("pt", "gameDefault"), "dockHeightPt": ("pt", "gameDefault"),
    "dockButtonPt": ("pt", "gameDefault"), "inspectorWidthPt": ("pt", "gameDefault"),
    "timetableWidthPt": ("pt", "gameDefault"), "sidePanelMaxHeightPt": ("pt", "gameDefault"),
    "sidePanelPeekHeightPt": ("pt", "gameDefault"), "minimapSizePt": ("pt", "gameDefault"), "compactSheetHeightPermille": ("permille", "gameDefault"),
    "compactSheetPeekPt": ("pt", "gameDefault"),
}
# Words no file of this decision may hold, kept hex-encoded so this file
# does not hold them either.
FORBIDDEN_HEX = [
    "40636c61756465", "2f55736572732f", "636869656e6c696e796568",
    "7261696c7761792d6173736574732d70726976617465", "7261696c7761792d7265666572656e63652d70726976617465",
    "647565742d756c747261", "53776966745261696c4d6163", "7570646174652f",
    "7265666572656e63655f736e617073686f74", "7261696c2d7265666572656e6365", "736974655f617263686976655f636c65616e",
]
FORBIDDEN = [bytes.fromhex(word).decode("utf-8") for word in FORBIDDEN_HEX]
BANNED_SWIFT = [
    re.compile(r"^\s*import\s+(SwiftUI|UIKit|AppKit|Metal|SpriteKit|SceneKit|GameCore|CoreGraphics)\b", re.M),
    re.compile(r"\b(Double|Float|CGFloat|CGRect|CGSize|Float32|Float64|Decimal)\b"),
    re.compile(r"\bDate\(\)|\.random|Random"),
]


class Enum(str):
    """A Swift `.case` value."""


class SwiftLiteralError(Exception):
    pass


class LiteralParser:
    """Parses the literal subset the registry uses: integers, strings,
    booleans, nil, `.case`, arrays and labelled constructor calls."""

    def __init__(self, text, pos):
        self.text = text
        self.pos = pos

    def skip(self):
        while self.pos < len(self.text):
            if self.text[self.pos].isspace():
                self.pos += 1
            elif self.text.startswith("//", self.pos):
                end = self.text.find("\n", self.pos)
                self.pos = len(self.text) if end < 0 else end
            else:
                return

    def peek(self):
        self.skip()
        if self.pos >= len(self.text):
            raise SwiftLiteralError("unexpected end")
        return self.text[self.pos]

    def expect(self, char):
        if self.peek() != char:
            raise SwiftLiteralError(f"expected {char!r} at {self.pos}, found {self.text[self.pos:self.pos + 20]!r}")
        self.pos += 1

    def value(self):
        char = self.peek()
        if char == '"':
            return self.string()
        if char == "[":
            return self.array()
        if char == ".":
            self.pos += 1
            return Enum(self.identifier())
        if char == "-" or char.isdigit():
            match = re.compile(r"-?\d[\d_]*").match(self.text, self.pos)
            self.pos = match.end()
            return int(match.group(0).replace("_", ""))
        name = self.identifier()
        if name == "true":
            return True
        if name == "false":
            return False
        if name == "nil":
            return None
        return self.call(name)

    def identifier(self):
        match = re.compile(r"[A-Za-z_][A-Za-z0-9_]*").match(self.text, self.pos)
        if not match:
            raise SwiftLiteralError(f"identifier expected at {self.pos}")
        self.pos = match.end()
        return match.group(0)

    def string(self):
        self.pos += 1
        out = []
        while self.text[self.pos] != '"':
            if self.text[self.pos] == "\\":
                self.pos += 1
            out.append(self.text[self.pos])
            self.pos += 1
        self.pos += 1
        return "".join(out)

    def array(self):
        self.expect("[")
        items = []
        while self.peek() != "]":
            items.append(self.value())
            if self.peek() == ",":
                self.pos += 1
        self.pos += 1
        return items

    def call(self, name):
        self.expect("(")
        fields = {"__type__": name}
        while self.peek() != ")":
            label = self.identifier()
            self.expect(":")
            if label in fields:
                raise SwiftLiteralError(f"duplicate label {label} in {name}")
            fields[label] = self.value()
            if self.peek() == ",":
                self.pos += 1
        self.pos += 1
        return fields


def static_array(text, name, element):
    match = re.search(rf"static let {name}: \[{element}\] = (\[)", text)
    if not match:
        raise SwiftLiteralError(f"static let {name}: [{element}] not found")
    return LiteralParser(text, match.start(1)).value()


def parse_registry(spec):
    reg = {
        "constants": static_array(spec, "constants", "IPadHudConstant"),
        "devices": static_array(spec, "devices", "IPadDeviceSpec"),
        "windows": static_array(spec, "windows", "IPadWindowEntry"),
        "panels": static_array(spec, "panels", "HudPanelSpec"),
        "dock": static_array(spec, "dockButtons", "HudDockButton"),
        "scenarios": static_array(spec, "scenarios", "IPadHudScenarioEntry"),
        "cases": static_array(spec, "standardCases", "IPadHudStandardCase"),
    }
    reg["const"] = {c["name"]: c["value"] for c in reg["constants"]}
    reg["window"] = {w["id"]: w for w in reg["windows"]}
    reg["scenario"] = {s["id"]: s for s in reg["scenarios"]}
    return reg


# ---------------------------------------------------------------- geometry
# A rectangle is a tuple (x, y, w, h) of whole points.


def rect_str(r):
    return f"[{r[0]},{r[1]},{r[2]},{r[3]}]"


def area(r):
    return r[2] * r[3] if r[2] > 0 and r[3] > 0 else 0


def intersection(a, b):
    left, top = max(a[0], b[0]), max(a[1], b[1])
    right, bottom = min(a[0] + a[2], b[0] + b[2]), min(a[1] + a[3], b[1] + b[3])
    if right <= left or bottom <= top:
        return None
    return (left, top, right - left, bottom - top)


def intersection_area(a, b):
    inter = intersection(a, b)
    return area(inter) if inter else 0


def contains(outer, inner):
    return (inner[0] >= outer[0] and inner[1] >= outer[1]
            and inner[0] + inner[2] <= outer[0] + outer[2] and inner[1] + inner[3] <= outer[1] + outer[3])


def gap(a, b):
    dx = max(b[0] - (a[0] + a[2]), a[0] - (b[0] + b[2]))
    dy = max(b[1] - (a[1] + a[3]), a[1] - (b[1] + b[3]))
    return max(dx, dy)


def union_area(rects, clip):
    pieces = [p for p in (intersection(r, clip) for r in rects) if p]
    if not pieces:
        return 0
    xs = sorted({v for p in pieces for v in (p[0], p[0] + p[2])})
    ys = sorted({v for p in pieces for v in (p[1], p[1] + p[3])})
    total = 0
    for i in range(len(xs) - 1):
        for j in range(len(ys) - 1):
            cell = (xs[i], ys[j], xs[i + 1] - xs[i], ys[j + 1] - ys[j])
            if any(contains(p, cell) for p in pieces):
                total += area(cell)
    return total


def largest_clear_rect(rects, safe):
    pieces = [p for p in (intersection(r, safe) for r in rects) if p]
    xs = sorted({safe[0], safe[0] + safe[2]} | {v for p in pieces for v in (p[0], p[0] + p[2])})
    ys = sorted({safe[1], safe[1] + safe[3]} | {v for p in pieces for v in (p[1], p[1] + p[3])})
    best, best_area = (safe[0], safe[1], 0, 0), 0
    for a in range(len(ys)):
        for b in range(a + 1, len(ys)):
            for c in range(len(xs)):
                for d in range(c + 1, len(xs)):
                    cand = (xs[c], ys[a], xs[d] - xs[c], ys[b] - ys[a])
                    if area(cand) > best_area and all(intersection_area(cand, p) == 0 for p in pieces):
                        best, best_area = cand, area(cand)
    return best


# ---------------------------------------------------------------- engine


def size_class(reg, width):
    if width >= reg["const"]["regularMinWidthPt"]:
        return "regular"
    if width <= reg["const"]["compactMaxWidthPt"]:
        return "compact"
    return "transitional"


def safe_rect(reg, win):
    c = reg["const"]
    top = c["statusBarInsetPt"] if win["topChrome"] == "statusBar" else c["topHandleClearancePt"]
    bottom = c["bottomHomeInsetPt"] if win["reachesHomeIndicator"] else 0
    return (0, top, win["widthPt"], win["heightPt"] - top - bottom)


def dock_width(reg, count, button):
    g = reg["const"]["panelGapPt"]
    return count * button + (count - 1) * g + 2 * g


def dock_plan(reg, safe, compact_rules):
    """(visible action buttons, overflow button shown, button width)."""
    c = reg["const"]
    g, button = c["panelGapPt"], c["dockButtonPt"]
    total = len(reg["dock"])
    primaries = sum(1 for b in reg["dock"] if b["isPrimary"])
    room = safe[2] - 2 * g
    if compact_rules:
        return (primaries, total > primaries, button)
    if dock_width(reg, total, button) <= room:
        return (total, False, button)
    visible = primaries
    while visible + 1 < total and dock_width(reg, visible + 2, button) <= room:
        visible += 1
    return (visible, True, button)


def place(reg, safe, compact_rules, shown, sheet, dock):
    """Panels in canonical order and the touch targets, as (id, rect)."""
    c = reg["const"]
    g = c["panelGapPt"]
    sx, sy, sw, sh = safe
    touch = c["minTouchTargetPt"]
    top_w = min(sw - 2 * g, c["topBarMaxWidthPt"])
    top = (sx + (sw - top_w) // 2, sy + g, top_w, c["topBarHeightPt"])
    visible, overflow, button = dock
    count = visible + (1 if overflow else 0)
    dock_w = dock_width(reg, count, button)
    dock_rect = (sx + (sw - dock_w) // 2, sy + sh - g - c["dockHeightPt"], dock_w, c["dockHeightPt"])
    upper = top[1] + top[3] + g
    lower = dock_rect[1] - g
    rects = {"topStatusBar": top, "bottomToolDock": dock_rect}
    if compact_rules:
        for panel in DRAWERS:
            if panel in shown:
                height = sh * c["compactSheetHeightPermille"] // c["permilleDenominator"] if sheet == "full" \
                    else c["compactSheetPeekPt"]
                rects[panel] = (sx + g, lower - height, sw - 2 * g, height)
    else:
        cap = c["sidePanelMaxHeightPt"] if sheet == "full" else c["sidePanelPeekHeightPt"]
        height = min(lower - upper, cap)
        if "trainInspectorDrawer" in shown:
            rects["trainInspectorDrawer"] = (sx + g, upper, c["inspectorWidthPt"], height)
        if "timetableBoardSheet" in shown:
            rects["timetableBoardSheet"] = (sx + sw - g - c["timetableWidthPt"], upper, c["timetableWidthPt"], height)
        if MINIMAP in shown:
            right = rects["timetableBoardSheet"][0] - g if "timetableBoardSheet" in shown else sx + sw - g
            size = c["minimapSizePt"]
            rects[MINIMAP] = (right - size, lower - size, size, size)
    panels = [(p, rects[p]) for p in PANELS if p in rects]
    targets = [("speedButton", (top[0] + top[2] - touch, top[1], touch, top[3]))]
    for i in range(count):
        targets.append((f"dock{i}", (dock_rect[0] + g + i * (button + g), dock_rect[1] + g, button,
                                     dock_rect[3] - 2 * g)))
    for p in DRAWERS + [MINIMAP]:
        if p in rects:
            r = rects[p]
            targets.append((f"{p}.button", (r[0] + r[2] - touch, r[1], touch, touch)))
    return panels, targets


def validate(reg, safe, panels, targets):
    c = reg["const"]
    outside = [p for p, r in panels if not contains(safe, r)]
    overlaps, gaps = [], []
    for (pa, ra), (pb, rb) in itertools.combinations(panels, 2):
        shared = intersection_area(ra, rb)
        if shared > c["maxOverlapAreaPt2"]:
            overlaps.append(f"{pa}/{pb}={shared}")
        elif shared == 0 and gap(ra, rb) < c["panelGapPt"]:
            gaps.append(f"{pa}/{pb}={gap(ra, rb)}")
    sides = [min(r[2], r[3]) for _, r in targets]
    small = [s for s in sides if s < c["minTouchTargetPt"]]
    net = area(safe) - union_area([r for _, r in panels], safe)
    permille = net * c["permilleDenominator"] // area(safe)
    return {"outside": outside, "overlap": overlaps, "gap": gaps, "small": len(small),
            "minTouch": min(sides), "map": permille}


def clean(reg, v):
    return not (v["outside"] or v["overlap"] or v["gap"] or v["small"]) and v["map"] >= reg["const"]["minClearMapPermille"]


def failure_string(reg, v):
    floor = reg["const"]["minClearMapPermille"]
    return (f"outside={','.join(v['outside']) or 'none'} overlap={';'.join(v['overlap']) or 'none'} "
            f"gap={';'.join(v['gap']) or 'none'} smallTouch={v['small']} minTouch={v['minTouch']} "
            f"map={v['map']}{'<' if v['map'] < floor else '>='}{floor}")


def arrange(reg, win, open_order):
    """The guarded arrangement: (result dict)."""
    cls = size_class(reg, win["widthPt"])
    compact_rules = cls != "regular"
    safe = safe_rect(reg, win)
    shown = list(open_order)
    collapsed = []
    if compact_rules:
        if MINIMAP in shown:
            shown.remove(MINIMAP)
            collapsed.append((MINIMAP, "compactAuto"))
        drawers = [p for p in shown if p in DRAWERS]
        for p in drawers[:-1]:
            shown.remove(p)
            collapsed.append((p, "compactExclusive"))
    sheet = "full" if any(p in DRAWERS for p in shown) else "none"
    dock = dock_plan(reg, safe, compact_rules)
    while True:
        panels, targets = place(reg, safe, compact_rules, shown, sheet, dock)
        v = validate(reg, safe, panels, targets)
        if clean(reg, v):
            break
        trigger = "overlap" if (v["outside"] or v["overlap"] or v["gap"] or v["small"]) else "mapRatio"
        drawers = [p for p in shown if p in DRAWERS]
        if MINIMAP in shown:
            shown.remove(MINIMAP)
            collapsed.append((MINIMAP, f"{trigger}L1"))
        elif len(drawers) >= 2:
            shown.remove(drawers[0])
            collapsed.append((drawers[0], f"{trigger}L2"))
        elif sheet == "full" and drawers:
            sheet = "peek"
        elif drawers:
            shown.remove(drawers[0])
            collapsed.append((drawers[0], f"{trigger}L3"))
            sheet = "none"
        else:
            break
    return {"class": cls, "safe": safe, "shown": shown, "collapsed": collapsed, "sheet": sheet, "dock": dock,
            "panels": panels, "targets": targets, "validation": v}


def arrangement_string(reg, res):
    v = res["validation"]
    if not clean(reg, v):
        return "INVALID " + failure_string(reg, v)
    panels = dict(res["panels"])
    shown = "+".join(p for p in PANELS[2:] if p in res["shown"]) or "none"
    collapsed = ",".join(f"{p}:{why}" for p, why in res["collapsed"]) or "none"
    visible, overflow, _ = res["dock"]
    core = largest_clear_rect(list(panels.values()), res["safe"])
    return (f"{res['class']} shown={shown} collapsed={collapsed} drawer={res['sheet']} "
            f"dock={visible}/{len(reg['dock'])}{'+more' if overflow else ''} touch={v['minTouch']} "
            f"map={v['map']} core={rect_str(core)}")


def naive_audit(reg, win, open_order):
    """A layout with no safe area, no size class and no guard, every dock
    button squeezed into the row, put through the same validator."""
    c = reg["const"]
    g = c["panelGapPt"]
    bounds = (0, 0, win["widthPt"], win["heightPt"])
    total = len(reg["dock"])
    room = bounds[2] - 2 * g
    button = min(c["dockButtonPt"], (room - 2 * g - (total - 1) * g) // total)
    panels, targets = place(reg, bounds, False, list(open_order), "full", (total, False, button))
    v = validate(reg, safe_rect(reg, win), panels, targets)
    return ("PASS " if clean(reg, v) else "FAIL ") + failure_string(reg, v)


def case_output(reg, case):
    sc = reg["scenario"].get(case["scenario"])
    if sc is None:
        return f"unknownScenario({case['scenario']})"
    win = reg["window"].get(sc["window"])
    if win is None:
        return f"unknownWindow({sc['window']})"
    order = list(reversed(sc["openOrder"])) if case["reverseOpenOrder"] else list(sc["openOrder"])
    if case["mode"] == "naiveAudit":
        return naive_audit(reg, win, order)
    return arrangement_string(reg, arrange(reg, win, order))


def all_open_orders():
    orders = []
    for size in range(4):
        for combo in itertools.permutations(DRAWERS + [MINIMAP], size):
            orders.append(list(combo))
    return orders


# ----------------------------------------------------------------- check


def number(text):
    return int(text.replace("_", "").replace(",", ""))


def parse_decision(md):
    out = {"constants": {}, "devices": {}, "windows": [], "panels": [], "scenarios": {}, "cases": {},
           "pending": [], "pendingWindows": None}
    for line in md.splitlines():
        m = re.match(r"^\| `(\w+)` \| (-?[\d_,]+) \| (pt2|pt|permille) \| (\w+) \|", line)
        if m:
            out["constants"][m.group(1)] = (number(m.group(2)), m.group(3), m.group(4))
            continue
        m = re.match(r"^\| `(ipad\w+)` \| ([^|]+?) \| (\d+) × (\d+) \| (\w+) \|", line)
        if m:
            out["devices"][m.group(1)] = (m.group(2).strip(), int(m.group(3)), int(m.group(4)), m.group(5))
            continue
        m = re.match(r"^\| `([\w-]+)` \| (ipad\w+) \| (landscape|portrait) \| (\w+) \| (\d+) × (\d+) \| "
                     r"(statusBar|windowHandle) \| (是|否) \| (是|否) \| (\w+) \|", line)
        if m:
            out["windows"].append((m.group(1), m.group(2), m.group(3), m.group(4), int(m.group(5)), int(m.group(6)),
                                   m.group(7), m.group(8) == "是", m.group(9) == "是", m.group(10)))
            continue
        m = re.match(r"^\| `(topStatusBar|bottomToolDock|trainInspectorDrawer|timetableBoardSheet|"
                     r"minimapAndCameraControls)` \| ([^|]+?) \| (是|否) \| (\d) \|", line)
        if m:
            out["panels"].append((m.group(1), m.group(2).strip(), m.group(3) == "是", int(m.group(4))))
            continue
        m = re.match(r"^\| (S\d\d) \| ([^|]+?) \| `([\w-]+)` \| ([\w, ]+) \|", line)
        if m:
            out["scenarios"][m.group(1)] = (m.group(2).strip(), m.group(3),
                                            [p.strip() for p in m.group(4).split(",")])
            continue
        m = re.match(r"^\| (C\d\d) \| (S\d\d) \| (arrange|naiveAudit) \| (是|否) \| `([^`]*)` \|", line)
        if m:
            if m.group(1) in out["cases"]:
                out["cases"][m.group(1) + "#dup"] = None
            out["cases"][m.group(1)] = (m.group(2), m.group(3), m.group(4) == "是", m.group(5))
            continue
        m = re.match(r"^- pending: `([\w.-]+)`", line)
        if m:
            out["pending"].append(m.group(1))
            continue
        m = re.match(r"^- pending-windows: (\d+)", line)
        if m:
            out["pendingWindows"] = int(m.group(1))
    return out


def pending_items(reg):
    return [c["name"] for c in reg["constants"] if c["source"] == "gameDefault"]


def pending_windows(reg):
    return sum(1 for w in reg["windows"] if w["source"] == "gameDefault")


def check_registry(reg, errors):
    c = reg["const"]
    names = [k["name"] for k in reg["constants"]]
    if len(names) != len(set(names)):
        errors.append("duplicate constant name")
    for name, (unit, source) in EXPECTED_CONSTANTS.items():
        found = [k for k in reg["constants"] if k["name"] == name]
        if not found:
            errors.append(f"constant {name} missing")
        elif (found[0]["unit"], found[0]["source"]) != (unit, source):
            errors.append(f"constant {name} is {found[0]['unit']}/{found[0]['source']}, want {unit}/{source}")
    if set(names) - set(EXPECTED_CONSTANTS):
        errors.append(f"unexpected constants {sorted(set(names) - set(EXPECTED_CONSTANTS))}")
    for k in reg["constants"]:
        if k["source"] not in SOURCES:
            errors.append(f"constant {k['name']} has unknown source")
        if k["value"] < 0:
            errors.append(f"constant {k['name']} is negative")
    if (c.get("minTouchTargetPt"), c.get("maxOverlapAreaPt2"), c.get("permilleDenominator")) != (44, 0, 1000):
        errors.append("exact constants changed (minTouchTargetPt 44, maxOverlapAreaPt2 0, permilleDenominator 1000)")
    if c.get("topHandleClearancePt", 0) < 24:
        errors.append("topHandleClearancePt must be at least 24 pt")
    if c.get("bottomHomeInsetPt") != 20:
        errors.append("bottomHomeInsetPt must be 20 pt")
    if c.get("panelGapPt", 0) < 8:
        errors.append("panelGapPt must be at least 8 pt")
    if c.get("compactMaxWidthPt") != 440 or c.get("regularMinWidthPt") != 504:
        errors.append("size-class bounds must be compact <= 440 pt and regular >= 504 pt")
    if c.get("minClearMapPermille") != 520:
        errors.append("minClearMapPermille must be 520")
    if c.get("fullScreenDualTargetPermille") != 650:
        errors.append("fullScreenDualTargetPermille must be 650")
    if c.get("topBarHeightPt", 0) < c.get("minTouchTargetPt", 44):
        errors.append("top bar lower than a touch target")
    if c.get("dockHeightPt", 0) - 2 * c.get("panelGapPt", 0) < c.get("minTouchTargetPt", 44):
        errors.append("dock buttons lower than a touch target")
    if c.get("dockButtonPt", 0) < c.get("minTouchTargetPt", 44):
        errors.append("dock buttons narrower than a touch target")

    devices = {d["device"]: (d["portraitWidthPt"], d["portraitHeightPt"]) for d in reg["devices"]}
    if devices != EXPECTED_DEVICES:
        errors.append(f"devices are {devices}")
    for d in reg["devices"]:
        if d["source"] != "publicSpec":
            errors.append(f"device {d['device']} size must be publicSpec")

    ids = [w["id"] for w in reg["windows"]]
    if len(ids) != len(set(ids)):
        errors.append("duplicate window id")
    screens = set()
    for w in reg["windows"]:
        size = devices.get(w["device"])
        if size is None:
            errors.append(f"window {w['id']} names unknown device")
            continue
        long_side, short_side = max(size), min(size)
        screen_w = long_side if w["orientation"] == "landscape" else short_side
        screen_h = short_side if w["orientation"] == "landscape" else long_side
        if w["configuration"] not in CONFIGURATIONS:
            errors.append(f"window {w['id']} unknown configuration")
        if w["configuration"].startswith("fullScreen"):
            want = "fullScreenLandscape" if w["orientation"] == "landscape" else "fullScreenPortrait"
            if w["configuration"] != want or (w["widthPt"], w["heightPt"]) != (screen_w, screen_h):
                errors.append(f"window {w['id']} is not its screen")
            if w["source"] != "publicSpec" or w["topChrome"] != "statusBar":
                errors.append(f"window {w['id']} full screen must be publicSpec with the status bar")
            screens.add((w["device"], w["orientation"]))
        else:
            if w["source"] != "gameDefault":
                errors.append(f"window {w['id']} split width must be gameDefault")
            if not w["isStageManager"] and w["heightPt"] != screen_h:
                errors.append(f"window {w['id']} split height is not the screen's")
            if w["widthPt"] > screen_w or w["heightPt"] > screen_h:
                errors.append(f"window {w['id']} larger than its screen")
        if w["isStageManager"] and (w["topChrome"] != "windowHandle" or w["reachesHomeIndicator"]):
            errors.append(f"window {w['id']} Stage Manager window must have a handle and float")
        if w["configuration"] == "splitOneThirdOrSlideOver" and not 320 <= w["widthPt"] <= 375:
            errors.append(f"window {w['id']} one-third or Slide Over width outside 320..375")
        if w["configuration"] in ("splitTwoThirds", "fullScreenLandscape", "fullScreenPortrait") \
                and w["widthPt"] < c.get("regularMinWidthPt", 504):
            errors.append(f"window {w['id']} must be regular")
        if w["configuration"] == "splitOneThirdOrSlideOver" and w["widthPt"] > c.get("compactMaxWidthPt", 440):
            errors.append(f"window {w['id']} must be compact")
    if len(screens) != 6:
        errors.append(f"full-screen windows cover {len(screens)} of the 6 screens")
    if {w["configuration"] for w in reg["windows"]} != set(CONFIGURATIONS):
        errors.append("the window matrix lacks a configuration")
    if not any(w["topChrome"] == "windowHandle" and not w["isStageManager"] for w in reg["windows"]):
        errors.append("no Slide Over window")
    if not any(w["isStageManager"] for w in reg["windows"]):
        errors.append("no Stage Manager window")
    if not any(w["widthPt"] == 320 for w in reg["windows"]):
        errors.append("no 320 pt window")

    if [p["panel"] for p in reg["panels"]] != PANELS:
        errors.append("panels are not the five HUD groups in order")
    for p in reg["panels"]:
        pinned = p["panel"] in PANELS[:2]
        want_level = 0 if pinned else (1 if p["panel"] == MINIMAP else 2)
        if p["isPinned"] != pinned or p["collapseLevel"] != want_level:
            errors.append(f"panel {p['panel']} pin or collapse level differs")
    dock_ids = [b["id"] for b in reg["dock"]]
    if len(dock_ids) != len(set(dock_ids)):
        errors.append("duplicate dock button")
    if [b["id"] for b in reg["dock"] if b["isPrimary"]] != ["build", "buyTrain", "cancel"]:
        errors.append("primary dock buttons are not build, buyTrain, cancel")
    if not any(not b["isPrimary"] for b in reg["dock"]):
        errors.append("no secondary dock button to fold into the overflow menu")

    sids = [s["id"] for s in reg["scenarios"]]
    if sids != [f"S{i:02d}" for i in range(1, 13)]:
        errors.append("scenarios are not S01..S12")
    for s in reg["scenarios"]:
        if s["window"] not in reg["window"]:
            errors.append(f"scenario {s['id']} names unknown window")
        if len(s["openOrder"]) != len(set(s["openOrder"])) or any(p not in PANELS[2:] for p in s["openOrder"]):
            errors.append(f"scenario {s['id']} open order invalid")
    cids = [k["id"] for k in reg["cases"]]
    if cids != [f"C{i:02d}" for i in range(1, 17)]:
        errors.append("standard cases are not C01..C16")
    for k in reg["cases"]:
        if k["scenario"] not in reg["scenario"]:
            errors.append(f"case {k['id']} names unknown scenario")
    covered = {reg["scenario"][k["scenario"]]["id"] for k in reg["cases"]
               if k["mode"] == "arrange" and k["scenario"] in reg["scenario"]}
    if covered != set(sids):
        errors.append("not every scenario has an arrange case")
    for needle in ("compactAuto", "compactExclusive", "L1", "L2", "drawer=peek", "+more", "regular", "compact",
                   "transitional", "FAIL"):
        if not any(needle in k["expected"] for k in reg["cases"]):
            errors.append(f"no standard case shows {needle}")


def check_matrix(reg, errors):
    """Every window, every order of open panels: the guarded layout is clean."""
    floor = reg["const"]["minClearMapPermille"]
    for win in reg["windows"]:
        for order in all_open_orders():
            res = arrange(reg, win, order)
            v = res["validation"]
            if not clean(reg, v):
                errors.append(f"matrix {win['id']} {order}: {failure_string(reg, v)}")
                return
            if res["class"] != "regular":
                drawers = [p for p in res["shown"] if p in DRAWERS]
                if MINIMAP in res["shown"] or len(drawers) > 1:
                    errors.append(f"matrix {win['id']} {order}: compact window shows two panels")
                    return
            opened = [p for p in order if p in DRAWERS]
            if opened and opened[-1] not in res["shown"]:
                errors.append(f"matrix {win['id']} {order}: the panel just opened was dropped")
                return
            if v["map"] < floor:
                errors.append(f"matrix {win['id']} map below floor")
                return
    pro = reg["window"].get("pro-full-l")
    if pro:
        res = arrange(reg, pro, ["trainInspectorDrawer", "timetableBoardSheet"])
        if len(res["shown"]) != 2 or res["validation"]["map"] < reg["const"]["fullScreenDualTargetPermille"]:
            errors.append("iPad Pro 13 landscape full screen cannot keep both panels at 650 permille")


def check_decision(reg, md, errors):
    lines = md.splitlines()
    if not lines or lines[0] != HEADING:
        errors.append("decision heading differs")
    doc = parse_decision(md)
    want = {k["name"]: (k["value"], k["unit"], k["source"]) for k in reg["constants"]}
    if doc["constants"] != want:
        errors.append("decision constant table differs from the registry")
    want = {d["device"]: (d["name"], d["portraitWidthPt"], d["portraitHeightPt"], d["source"]) for d in reg["devices"]}
    if doc["devices"] != want:
        errors.append("decision device table differs from the registry")
    want = [(w["id"], w["device"], w["orientation"], w["configuration"], w["widthPt"], w["heightPt"], w["topChrome"],
             w["reachesHomeIndicator"], w["isStageManager"], w["source"]) for w in reg["windows"]]
    if doc["windows"] != want:
        errors.append("decision window table differs from the registry")
    want = [(p["panel"], p["title"], p["isPinned"], p["collapseLevel"]) for p in reg["panels"]]
    if doc["panels"] != want:
        errors.append("decision panel table differs from the registry")
    want = {s["id"]: (s["title"], s["window"], list(s["openOrder"])) for s in reg["scenarios"]}
    if doc["scenarios"] != want:
        errors.append("decision scenario table differs from the registry")
    want = {k["id"]: (k["scenario"], k["mode"], k["reverseOpenOrder"], k["expected"]) for k in reg["cases"]}
    if doc["cases"] != want:
        errors.append("decision case table differs from the registry")
    if sorted(doc["pending"]) != sorted(pending_items(reg)) or len(doc["pending"]) != len(set(doc["pending"])):
        errors.append("decision pending list differs from the gameDefault values")
    if doc["pendingWindows"] != pending_windows(reg):
        errors.append(f"decision pending-windows line differs: want {pending_windows(reg)}")
    for word in ("exactMath", "publicSpec", "gameDefault", "舊版功能與外部專案查核", "1513",
                 "clearMapRatioPermille", "topHandleClearance", "bottomHomeInset"):
        if word not in md:
            errors.append(f"decision does not mention {word}")


def check_engine(engine, errors):
    if f'static let formulaVersion = "{FORMULA_VERSION}"' not in engine:
        errors.append("engine formulaVersion differs")
    for needle in ("net * denominator / safe.area",
                   "if width >= regularMin",
                   "if width <= compactMax",
                   "safe.h * sheetPermille / denominator",
                   "if shared > maxOverlap {",
                   "count * button + (count - 1) * gap + 2 * gap",
                   "\"compactAuto\"",
                   "\"compactExclusive\""):
        if needle not in engine:
            errors.append(f"engine formula missing: {needle}")


def check_texts(texts, matrix=True):
    errors = []
    for key, text in texts.items():
        for word in FORBIDDEN:
            if word in text:
                errors.append(f"{PATHS[key]} holds a forbidden word")
        if key in ("spec", "engine", "tests"):
            for pattern in BANNED_SWIFT:
                if pattern.search(text):
                    errors.append(f"{PATHS[key]} matches banned pattern {pattern.pattern}")
            imports = re.findall(r"^\s*(?:@testable\s+)?import\s+(\w+)", text, re.M)
            allowed = {"Foundation"} | ({"XCTest", "GamePresentation"} if key == "tests" else set())
            if set(imports) - allowed:
                errors.append(f"{PATHS[key]} imports {sorted(set(imports) - allowed)}")
    try:
        reg = parse_registry(texts["spec"])
    except (SwiftLiteralError, KeyError, IndexError, TypeError) as exc:
        return errors + [f"registry does not parse: {exc}"]
    try:
        check_registry(reg, errors)
        check_decision(reg, texts["decision"], errors)
        check_engine(texts["engine"], errors)
        for case in reg["cases"]:
            actual = case_output(reg, case)
            if actual != case["expected"]:
                errors.append(f"{case['id']}: recomputed {actual!r} != registry {case['expected']!r}")
        if matrix and not errors:
            check_matrix(reg, errors)
    except (KeyError, IndexError, TypeError, ValueError, ZeroDivisionError) as exc:
        errors.append(f"registry is malformed: {exc!r}")
    tests = texts.get("tests", "")
    if "class IPadSplitSafeAreaHudTests" not in tests:
        errors.append("test class missing")
    for case in reg["cases"]:
        if f'"{case["id"]}": "{case["expected"]}"' not in tests:
            errors.append(f"tests do not pin {case['id']} to the registry output")
    return errors


def load_texts():
    return {key: (ROOT / rel).read_text(encoding="utf-8") for key, rel in PATHS.items()}


TAMPERS = [
    ("touch target 44→40", "spec", 'name: "minTouchTargetPt", value: 44', 'name: "minTouchTargetPt", value: 40'),
    ("overlap allowance 0→1", "spec", 'name: "maxOverlapAreaPt2", value: 0', 'name: "maxOverlapAreaPt2", value: 1'),
    ("permille denominator", "spec", 'name: "permilleDenominator", value: 1000', 'name: "permilleDenominator", value: 100'),
    ("status bar 24→20", "spec", 'name: "statusBarInsetPt", value: 24', 'name: "statusBarInsetPt", value: 20'),
    ("handle clearance 32→20", "spec", 'name: "topHandleClearancePt", value: 32', 'name: "topHandleClearancePt", value: 20'),
    ("home inset 20→0", "spec", 'name: "bottomHomeInsetPt", value: 20', 'name: "bottomHomeInsetPt", value: 0'),
    ("panel gap 8→6", "spec", 'name: "panelGapPt", value: 8', 'name: "panelGapPt", value: 6'),
    ("compact bound 440→460", "spec", 'name: "compactMaxWidthPt", value: 440', 'name: "compactMaxWidthPt", value: 460'),
    ("regular bound 504→520", "spec", 'name: "regularMinWidthPt", value: 504', 'name: "regularMinWidthPt", value: 520'),
    ("map floor 520→500", "spec", 'name: "minClearMapPermille", value: 520', 'name: "minClearMapPermille", value: 500'),
    ("dual target 650→600", "spec", 'name: "fullScreenDualTargetPermille", value: 650', 'name: "fullScreenDualTargetPermille", value: 600'),
    ("top bar 44→40", "spec", 'name: "topBarHeightPt", value: 44', 'name: "topBarHeightPt", value: 40'),
    ("dock button 52→40", "spec", 'name: "dockButtonPt", value: 52', 'name: "dockButtonPt", value: 40'),
    ("inspector 320→360", "spec", 'name: "inspectorWidthPt", value: 320', 'name: "inspectorWidthPt", value: 360'),
    ("timetable 340→300", "spec", 'name: "timetableWidthPt", value: 340', 'name: "timetableWidthPt", value: 300'),
    ("side panel height 600→700", "spec", 'name: "sidePanelMaxHeightPt", value: 600', 'name: "sidePanelMaxHeightPt", value: 700'),
    ("minimap 160→200", "spec", 'name: "minimapSizePt", value: 160', 'name: "minimapSizePt", value: 200'),
    ("sheet 400→450‰", "spec", 'name: "compactSheetHeightPermille", value: 400', 'name: "compactSheetHeightPermille", value: 450'),
    ("sheet peek 160→120", "spec", 'name: "compactSheetPeekPt", value: 160', 'name: "compactSheetPeekPt", value: 120'),
    ("touch relabelled", "spec", 'value: 44, unit: "pt", source: .exactMath', 'value: 44, unit: "pt", source: .gameDefault'),
    ("floor relabelled exact", "spec", 'value: 520, unit: "permille", source: .gameDefault', 'value: 520, unit: "permille", source: .exactMath'),
    ("mini height", "spec", "portraitWidthPt: 744, portraitHeightPt: 1133", "portraitWidthPt: 744, portraitHeightPt: 1024"),
    ("pro relabelled", "spec", 'portraitHeightPt: 1376, source: .publicSpec', 'portraitHeightPt: 1376, source: .gameDefault'),
    ("air half portrait widened", "spec", 'configuration: .splitOneHalf, widthPt: 405', 'configuration: .splitOneHalf, widthPt: 505'),
    ("slide over 320→300", "spec", 'id: "mini-so-l", device: .ipadMini, orientation: .landscape, configuration: .splitOneThirdOrSlideOver, widthPt: 320', 'id: "mini-so-l", device: .ipadMini, orientation: .landscape, configuration: .splitOneThirdOrSlideOver, widthPt: 300'),
    ("full screen resized", "spec", 'configuration: .fullScreenLandscape, widthPt: 1180', 'configuration: .fullScreenLandscape, widthPt: 1170'),
    ("stage manager loses handle", "spec", 'heightPt: 720, topChrome: .windowHandle', 'heightPt: 720, topChrome: .statusBar'),
    ("window removed", "spec", '        IPadWindowEntry(id: "pro-full-p", device: .ipadPro13, orientation: .portrait, configuration: .fullScreenPortrait, widthPt: 1032, heightPt: 1376, topChrome: .statusBar, reachesHomeIndicator: true, isStageManager: false, source: .publicSpec),\n', ""),
    ("minimap unpinned level", "spec", "isPinned: false, collapseLevel: 1", "isPinned: false, collapseLevel: 2"),
    ("dock pinned off", "spec", 'title: "建造／買車／取消工具列", isPinned: true', 'title: "建造／買車／取消工具列", isPinned: false'),
    ("cancel made secondary", "spec", 'title: "取消", isPrimary: true', 'title: "取消", isPrimary: false'),
    ("scenario window swapped", "spec", 'window: "air-12-p"', 'window: "air-12-l"'),
    ("scenario order", "spec", 'window: "mini-13-l", openOrder: [.timetableBoardSheet, .trainInspectorDrawer]', 'window: "mini-13-l", openOrder: [.trainInspectorDrawer, .timetableBoardSheet]'),
    ("case reversed off", "spec", 'mode: .arrange, reverseOpenOrder: true', 'mode: .arrange, reverseOpenOrder: false'),
    ("case mode swapped", "spec", 'id: "C15", scenario: "S05", mode: .naiveAudit', 'id: "C15", scenario: "S05", mode: .arrange'),
    ("case id duplicated", "spec", 'id: "C16"', 'id: "C15"'),
    ("case expected map", "spec", "map=", "map=1"),
    ("float in spec", "spec", "static let decision = 1528", "static let decision = 1528\n    static let scale: Double = 1"),
    ("engine imports SwiftUI", "engine", "import Foundation", "import Foundation\nimport SwiftUI"),
    ("engine formula version", "engine", FORMULA_VERSION, "ipad-split-safe-area-hud-v2"),
    ("engine map formula", "engine", "net * denominator / safe.area", "net * denominator / (safe.area + 1)"),
    ("engine overlap rule", "engine", "shared > maxOverlap", "shared > maxOverlap + 64"),
    ("decision heading", "decision", "（IPAD-SPLIT-SAFE-AREA-HUD-SPEC）", "（IPAD-HUD-SPEC）"),
    ("decision constant row", "decision", "| `panelGapPt` | 8 |", "| `panelGapPt` | 12 |"),
    ("decision window row", "decision", "| `air-12-p` | ipadAir11 | portrait | splitOneHalf | 405 × 1180 |", "| `air-12-p` | ipadAir11 | portrait | splitOneHalf | 410 × 1180 |"),
    ("decision case row", "decision", "| C08 | S08 |", "| C08 | S07 |"),
    ("decision pending dropped", "decision", "- pending: `minClearMapPermille`\n", ""),
    ("decision pending windows", "decision", "- pending-windows: ", "- pending-windows: 1"),
    ("decision forbidden word", "decision", "## 舊版功能與外部專案查核", "## 舊版功能與外部專案查核 " + FORBIDDEN[7]),
    ("tests forbidden path", "tests", "import XCTest", "import XCTest\n// " + FORBIDDEN[1]),
    ("tests pinned output", "tests", '"C01": "', '"C01": "x'),
]


def selftest():
    base = load_texts()
    baseline = check_texts(base)
    if baseline:
        print("selftest: the unmodified files already fail:")
        for e in baseline:
            print("  -", e)
        return 1
    failures = 0
    for label, key, old, new in TAMPERS:
        if old not in base[key]:
            print(f"selftest: tamper '{label}' does not apply (text not found)")
            failures += 1
            continue
        texts = dict(base)
        texts[key] = base[key].replace(old, new, 1)
        errors = check_texts(texts)
        if not errors:
            print(f"selftest: tamper '{label}' was NOT caught")
            failures += 1
        else:
            print(f"  caught: {label} — {errors[0]}")
    print(f"selftest: {len(TAMPERS) - failures}/{len(TAMPERS)} tampers caught")
    return 0 if failures == 0 and len(TAMPERS) >= 38 else 1


def pending():
    reg = parse_registry(load_texts()["spec"])
    print("gameDefault values of decision 1528 (to be tuned on devices):")
    for k in reg["constants"]:
        if k["source"] == "gameDefault":
            print(f"  constant {k['name']} = {k['value']} {k['unit']}")
    for w in reg["windows"]:
        if w["source"] == "gameDefault":
            print(f"  window {w['id']} {w['configuration']} {w['widthPt']}x{w['heightPt']} pt")
    print(f"total: {len(pending_items(reg))} constants, {pending_windows(reg)} windows")
    return 0


def check():
    texts = load_texts()
    errors = check_texts(texts)
    if errors:
        for e in errors:
            print("FAIL", e)
        return 1
    reg = parse_registry(texts["spec"])
    for case in reg["cases"]:
        print(f"  {case['id']} {case['scenario']} {case_output(reg, case)}")
    print(f"check: OK ({len(reg['windows'])} windows x {len(all_open_orders())} open orders laid out clean, "
          f"{len(reg['scenarios'])} scenarios, {len(reg['cases'])} cases match)")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true")
    group.add_argument("--selftest", action="store_true")
    group.add_argument("--pending", action="store_true")
    group.add_argument("--print-cases", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if args.pending:
        return pending()
    if args.print_cases:
        reg = parse_registry((ROOT / PATHS["spec"]).read_text(encoding="utf-8"))
        for case in reg["cases"]:
            print(f"{case['id']}\t{case_output(reg, case)}")
        errors = []
        check_matrix(reg, errors)
        print("matrix:", errors or "clean")
        return 0
    return check()


if __name__ == "__main__":
    sys.exit(main())
