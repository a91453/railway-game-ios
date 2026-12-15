#!/usr/bin/env python3
"""Decision 1523: the App Store 1.0 tutorial contract, checked in Python.

Reads `Sources/GamePresentation/AppStoreTutorialOnboardingSpec.swift`, the
engine beside it and `docs/decisions/1523.md`, and holds them to the same
rules as `AppStoreTutorialOnboardingEngine.problems()`, with its own copy of
the engine on whole numbers: the eight steps and their five-minute budget,
the rescue (grant, rewind, return home, the 20/45/90 s idle ladder), the
card length and one-card gate, the reading pace and card height, the twelve
scenarios and the sixteen reference cases, compared character for
character, and the cases' FNV-1a 64 digest.

  --check     check everything (exit 1 on any problem)
  --selftest  tamper with copies of the sources and prove each is caught
  --pending   list the game defaults not yet tuned in a player test
  --cases     print each reference case and scenario as Python computes it

Python standard library only.
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = "Sources/GamePresentation/AppStoreTutorialOnboardingSpec.swift"
ENGINE = "Sources/GamePresentation/AppStoreTutorialOnboardingEngine.swift"
TESTS = "Tests/GamePresentationTests/AppStoreTutorialOnboardingTests.swift"
DOC = "docs/decisions/1523.md"
SELF = "tools/ui-checks/tutorial_onboarding_pacing_audit.py"

HEADING = "### 1523. App Store 1.0 新手教學狀態機、防卡關自動復原與三語提示節奏契約（APPSTORE-TUTORIAL-ONBOARDING-PACING-SPEC）"

# Split so this file does not match itself.
FORBIDDEN_WORDS = [
    "@" + "claude", "/" + "Users/", "chien" + "linyeh", "railway-assets-" + "private",
    "railway-reference-" + "private", "duet-" + "ultra", "SwiftRail" + "Mac", "up" + "date/",
    "reference_" + "snapshot", "rail-" + "reference", "site_archive_" + "clean",
]

STEP_IDS = [
    "step01CameraPanZoom", "step02BuildFirstStation", "step03LayFirstTrack", "step04PlaceDepot",
    "step05BuyFirstTrain", "step06AssignRouteAndDepart", "step07WatchFirstFareIncome",
    "step08OpenTimetableAndRealMap",
]
ASSETS = ["station", "track", "depot", "train", "route"]
LANGUAGES = ["zhHant", "ja", "en"]
PRIORITY = {"step": 1, "hint": 2, "rescue": 3}
OWNERS = STEP_IDS + ["rescueGrant", "rescueRewind", "rescueReturnHome", "rescueOffer"]

# Snippets the engine must keep: the Python copy below follows them.
ENGINE_SNIPPETS = [
    "(a + b - 1) / b",
    "text.unicodeScalars.count",
    "var hash: UInt64 = 0xcbf2_9ce4_8422_2325",
    "hash = hash &* 0x0000_0100_0000_01b3",
    "costYuan * Registry.rescueGrantPermille / 1_000",
    "if idleSec >= Registry.idleOfferSec { return .offerAutoCompleteOrSkip }",
    "if idleSec >= Registry.idleDemoSec { return .interactiveDemo }",
    "if idleSec >= Registry.idleArrowSec { return .highlightArrow }",
    "if input.idleSec >= Registry.idleArrowSec { return .showReturnHomePulse }",
    "if cost > 0 && input.balanceYuan < cost {",
    "if count > limit { return .rejectOverLength(language, units: count, limit: limit) }",
    "if kind.priority > visible.priority {",
    "Registry.screenWidthPt - 2 * Registry.cardSideMarginPt - 2 * Registry.cardPaddingPt",
    "Registry.screenHeightPt - Registry.topReservedPt - Registry.toolbarPt - Registry.minFreeMapPt",
    "let dwell = max(Registry.minDwellSec, ceilDiv(count, readPerSec(language)))",
    "let collapse = dwell + Registry.collapseGraceSec",
    "let fits = height <= maxCardHeightPt && collapse < Registry.idleArrowSec",
]
PRIORITY_SNIPPETS = ["case .step: return 1", "case .hint: return 2", "case .rescue: return 3"]


# ---------------------------------------------------------------- parsing


def read_sources(root=ROOT):
    return {name: (root / name).read_text(encoding="utf-8") for name in (SPEC, ENGINE, TESTS, DOC)}


def parse(spec):
    """The registry's rows from the Swift source."""
    consts = {m.group(1): int(m.group(2).replace("_", ""))
              for m in re.finditer(r"public static let (\w+) = (-?[\d_]+)\n", spec)}
    steps = []
    step_re = re.compile(
        r"Spec\.Step\(id: \.(\w+), order: (\d+), prerequisite: (nil|\.\w+), requiredEvent: \.(\w+), "
        r"requiresAssets: \[([^\]]*)\], producesAsset: (nil|\.\w+), costYuan: ([\d_]+), budgetSec: (\d+)\)")
    for m in step_re.finditer(spec):
        steps.append({
            "id": m.group(1), "order": int(m.group(2)),
            "prerequisite": None if m.group(3) == "nil" else m.group(3)[1:],
            "event": m.group(4),
            "requires": [a.strip()[1:] for a in m.group(5).split(",") if a.strip()],
            "produces": None if m.group(6) == "nil" else m.group(6)[1:],
            "cost": int(m.group(7).replace("_", "")), "budget": int(m.group(8)),
        })
    tunables = [{"id": m.group(1), "ref": m.group(2), "unit": m.group(3), "certainty": m.group(4)}
                for m in re.finditer(r'Spec\.Tunable\(id: "(\w+)", value: (\w+), unit: "([^"]*)", certainty: \.(\w+), note: "[^"]*"\)', spec)]
    formulas = [{"id": m.group(1), "certainty": m.group(2)}
                for m in re.finditer(r'Spec\.Formula\(id: "(\w+)", expression: "[^"]*", certainty: \.(\w+)\)', spec)]
    cards = [{"owner": m.group(1), "language": m.group(2), "text": m.group(3)}
             for m in re.finditer(r'Spec\.Card\(owner: \.(\w+), language: \.(\w+), text: "([^"]*)"\)', spec)]
    scenarios = []
    for m in re.finditer(r'Spec\.Scenario\(id: "(\w+)", device: \.(\w+), title: "([^"]*)", actions: \[(.*)\], expected: "([^"]*)"\),\n', spec):
        scenarios.append({"id": m.group(1), "device": m.group(2), "title": m.group(3),
                          "actions": re.findall(r'"([^"]*)"', m.group(4)), "expected": m.group(5)})
    cases = [{"id": m.group(1), "input": m.group(2), "expected": m.group(3)}
             for m in re.finditer(r'Spec\.StandardCase\(id: "(\w+)", input: "([^"]*)", expected: "([^"]*)"\)', spec)]
    digest = re.search(r"standardCasesDigest: UInt64 = 0x([0-9a-fA-F_]+)", spec)
    enum = re.search(r"public enum StepID: String, CaseIterable, Codable, Sendable \{(.*?)\n    \}", spec, re.S)
    return {
        "consts": consts, "steps": steps, "tunables": tunables, "formulas": formulas, "cards": cards,
        "scenarios": scenarios, "cases": cases,
        "digest": int(digest.group(1).replace("_", ""), 16) if digest else None,
        "step_enum": re.findall(r"case (\w+)", enum.group(1)) if enum else [],
    }


# ---------------------------------------------------------------- engine


class Engine:
    """The Python copy of AppStoreTutorialOnboardingEngine."""

    def __init__(self, reg):
        self.reg = reg
        self.c = reg["consts"]
        self.steps = {s["id"]: s for s in reg["steps"]}
        self.order = [s["id"] for s in reg["steps"]]

    # arithmetic
    @staticmethod
    def ceil_div(a, b):
        return (a + b - 1) // b

    @staticmethod
    def units(text):
        return len(text)

    @staticmethod
    def fnv1a64(text):
        value = 0xCBF29CE484222325
        for byte in text.encode("utf-8"):
            value ^= byte
            value = (value * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
        return value

    def digest(self, cases):
        return self.fnv1a64("\n".join(c["expected"] for c in cases))

    def step(self, sid):
        return self.steps.get(sid) or self.reg["steps"][0]

    def next_step(self, sid):
        index = STEP_IDS.index(sid)
        return STEP_IDS[index + 1] if index + 1 < len(STEP_IDS) else None

    # rescue
    def grant_target(self, cost):
        return cost * self.c["rescueGrantPermille"] // 1000

    def on_map(self, x, y):
        c = self.c
        return c["mapMinX"] <= x <= c["mapMaxX"] and c["mapMinY"] <= y <= c["mapMaxY"]

    def idle_tier(self, idle):
        c = self.c
        if idle >= c["idleOfferSec"]:
            return "hint:offerAutoCompleteOrSkip"
        if idle >= c["idleDemoSec"]:
            return "hint:demo"
        if idle >= c["idleArrowSec"]:
            return "hint:arrow"
        return "none"

    def rewind_target(self, sid, assets):
        missing = [a for a in self.step(sid)["requires"] if a not in assets]
        for s in self.reg["steps"]:
            if s["produces"] is not None and s["produces"] in missing:
                return s["id"]
        return None

    def evaluate(self, sid, balance, assets, x, y, idle, granted):
        target = self.rewind_target(sid, assets)
        if target is not None:
            return ("rewind", target), "rewind:" + target
        cost = self.step(sid)["cost"]
        if cost > 0 and balance < cost:
            if granted:
                return ("offer",), "hint:offerAutoCompleteOrSkip"
            new = self.grant_target(cost)
            return ("grant", new), "grant:%d->%d" % (new - balance, new)
        if not self.on_map(x, y):
            if idle >= self.c["idleOfferSec"]:
                return ("offer",), "hint:offerAutoCompleteOrSkip"
            if idle >= self.c["idleArrowSec"]:
                return ("pulse",), "pulse:returnHome"
            return ("none",), "none"
        code = self.idle_tier(idle)
        return (("offer",) if code.endswith("offerAutoCompleteOrSkip") else ("none",) if code == "none" else ("hint",)), code

    # cards
    def hard_limit(self, lang):
        return self.c[lang + "HardLimit"]

    def soft_limit(self, lang):
        return self.c[lang + "SoftLimit"]

    def decide_callout(self, lang, kind, text, visible):
        count = self.units(text)
        limit = self.hard_limit(lang)
        if count == 0:
            return False, "reject:empty"
        if count > limit:
            return False, "reject:overLength:%s:%d/%d" % (lang, count, limit)
        if visible is None:
            return True, "show:%s:%d/%d" % (lang, count, limit)
        if PRIORITY[kind] > PRIORITY[visible]:
            return True, "replace:%s:%s:%d/%d" % (visible, lang, count, limit)
        return False, "reject:concurrent:" + visible

    def text_width(self):
        c = self.c
        return c["screenWidthPt"] - 2 * c["cardSideMarginPt"] - 2 * c["cardPaddingPt"]

    def max_card_height(self):
        c = self.c
        return c["screenHeightPt"] - c["topReservedPt"] - c["toolbarPt"] - c["minFreeMapPt"]

    def pacing(self, lang, text):
        c = self.c
        count = self.units(text)
        glyph = c["latinGlyphPt"] if lang == "en" else c["cjkGlyphPt"]
        lines = self.ceil_div(count, self.text_width() // glyph)
        height = 2 * c["cardPaddingPt"] + c["titleLinePt"] + c["buttonRowPt"] + lines * c["lineHeightPt"]
        dwell = max(c["minDwellSec"], self.ceil_div(count, c[lang + "ReadPerSec"]))
        collapse = dwell + c["collapseGraceSec"]
        fits = height <= self.max_card_height() and collapse < c["idleArrowSec"]
        return fits, "units=%d lines=%d height=%dpt dwell=%ds collapse=%ds %s" % (
            count, lines, height, dwell, collapse, "fits" if fits else "overflows")

    # state machine
    def fresh_world(self):
        return {"balance": self.c["startingBalanceYuan"], "assets": [], "x": self.c["homeX"], "y": self.c["homeY"], "rev": 0}

    def initial(self):
        return {"mode": "notStarted", "step": None, "career": self.fresh_world(), "sandbox": None, "resume": None,
                "sandboxWrites": 0, "granted": [], "grants": 0, "rewinds": 0, "idle": 0, "elapsed": 0,
                "visible": None, "pulse": False, "offer": False, "last": "none"}

    @staticmethod
    def world(state):
        return state["sandbox"] if state["sandbox"] is not None else state["career"]

    def persist(self, state):
        self.world(state)["rev"] += 1
        if state["sandbox"] is not None:
            state["sandboxWrites"] += 1

    def advance(self, state, sid, pay):
        done = self.step(sid)
        world = self.world(state)
        if pay:
            world["balance"] -= done["cost"]
        made = done["produces"]
        if made is not None and made not in world["assets"]:
            world["assets"] = [a for a in ASSETS if a == made or a in world["assets"]]
        state["idle"] = 0
        state["offer"] = False
        state["pulse"] = False
        self.persist(state)
        nxt = self.next_step(sid)
        while nxt is not None and self.step(nxt)["produces"] is not None and self.step(nxt)["produces"] in world["assets"]:
            nxt = self.next_step(nxt)
        if nxt is None:
            state["step"] = None
            if state["sandbox"] is not None:
                state["sandbox"] = None
                state["mode"] = state["resume"] or "completed"
                state["resume"] = None
                return "sandbox:closed:completed"
            state["mode"] = "completed"
            return "completed"
        state["step"] = nxt
        return "advanced:" + nxt

    def rescue(self, state):
        if state["mode"] != "active" or state["step"] is None:
            return "none"
        sid = state["step"]
        world = self.world(state)
        verdict, code = self.evaluate(sid, world["balance"], world["assets"], world["x"], world["y"],
                                      state["idle"], sid in state["granted"])
        if verdict[0] == "rewind":
            state["step"] = verdict[1]
            state["rewinds"] += 1
            state["idle"] = 0
            state["offer"] = False
            state["pulse"] = False
        elif verdict[0] == "grant":
            world["balance"] = verdict[1]
            state["granted"].append(sid)
            state["grants"] += 1
        elif verdict[0] == "pulse":
            state["pulse"] = True
        elif verdict[0] == "offer":
            state["offer"] = True
        return code

    @staticmethod
    def to_int(text, minimum=None):
        if not re.fullmatch(r"[+-]?\d+", text):
            return None
        value = int(text)
        if minimum is not None and value < minimum:
            return None
        return value

    def parse_action(self, token):
        name, _, arg = token.partition(":")
        has_arg = ":" in token
        if not has_arg and name in ("start", "replay", "skip", "tapHome", "autoComplete", "dismiss"):
            return (name,)
        if not has_arg:
            return None
        if name in ("wait", "spend"):
            value = self.to_int(arg, 0)
            return None if value is None else (name, value)
        if name == "delete":
            return ("delete", arg) if arg in ASSETS else None
        if name == "do":
            pieces = arg.split("@")
            if len(pieces) != 2 or pieces[0] not in [s["event"] for s in self.reg["steps"]]:
                return None
            value = self.to_int(pieces[1], 0)
            return None if value is None else ("do", pieces[0], value)
        if name == "pan":
            pieces = arg.split(",")
            if len(pieces) != 2:
                return None
            x, y = self.to_int(pieces[0]), self.to_int(pieces[1])
            return None if x is None or y is None else ("pan", x, y)
        if name == "card":
            pieces = arg.split(":", 2)
            if len(pieces) != 3 or pieces[0] not in LANGUAGES or pieces[1] not in PRIORITY:
                return None
            return ("card", pieces[0], pieces[1], pieces[2])
        return None

    def apply(self, action, state):
        kind = action[0]
        active = state["mode"] == "active" and state["step"] is not None
        world = self.world(state)
        if kind == "start":
            if state["mode"] != "notStarted":
                state["last"] = "ignored:start"
                return
            state.update(mode="active", step=STEP_IDS[0], idle=0, elapsed=0)
            result = "started"
        elif kind == "replay":
            if state["mode"] not in ("completed", "skipped") or state["sandbox"] is not None:
                state["last"] = "ignored:replay"
                return
            state.update(resume=state["mode"], sandbox=self.fresh_world(), mode="active", step=STEP_IDS[0],
                         granted=[], grants=0, rewinds=0, idle=0, elapsed=0, visible=None, pulse=False, offer=False)
            result = "replay:sandbox"
        elif kind == "skip":
            if not active:
                state["last"] = "ignored:skip"
                return
            current = state["step"]
            state.update(step=None, visible=None, pulse=False, offer=False)
            if state["sandbox"] is not None:
                state.update(sandbox=None, mode=state["resume"] or "skipped", resume=None, last="sandbox:closed:skipped")
            else:
                state.update(mode="skipped", last="skipped:" + current)
            return
        elif kind == "wait":
            if not active:
                state["last"] = "ignored:wait"
                return
            state["idle"] += action[1]
            state["elapsed"] += action[1]
            result = "none"
        elif kind == "do":
            event, seconds = action[1], action[2]
            if not active:
                state["last"] = "ignored:" + event
                return
            state["idle"] += seconds
            state["elapsed"] += seconds
            wanted = self.step(state["step"])
            if event != wanted["event"]:
                result = "ignored:" + event
            elif wanted["cost"] > world["balance"]:
                state["idle"] = 0
                result = "blocked:funds:%d" % wanted["cost"]
            else:
                result = self.advance(state, state["step"], True)
        elif kind == "spend":
            paid = min(action[1], world["balance"])
            world["balance"] -= paid
            state["idle"] = 0
            result = "spent:%d" % paid
        elif kind == "delete":
            if action[1] not in world["assets"]:
                state["last"] = "ignored:delete"
                return
            world["assets"] = [a for a in world["assets"] if a != action[1]]
            state["idle"] = 0
            result = "deleted:" + action[1]
        elif kind == "pan":
            world["x"], world["y"] = action[1], action[2]
            state["idle"] = 0
            if self.on_map(action[1], action[2]):
                state["pulse"] = False
            result = "pan:%d,%d" % (action[1], action[2])
        elif kind == "tapHome":
            if not state["pulse"]:
                state["last"] = "ignored:tapHome"
                return
            world["x"], world["y"] = self.c["homeX"], self.c["homeY"]
            state["pulse"] = False
            state["idle"] = 0
            result = "recentered:%d,%d" % (self.c["homeX"], self.c["homeY"])
        elif kind == "autoComplete":
            if not active or not state["offer"]:
                state["last"] = "ignored:autoComplete"
                return
            finished = state["step"]
            self.advance(state, finished, False)
            result = "autoCompleted:" + finished
        elif kind == "card":
            shown, code = self.decide_callout(action[1], action[2], action[3], state["visible"])
            if shown:
                state["visible"] = action[2]
            state["last"] = code
            return
        elif kind == "dismiss":
            state["visible"] = None
            state["last"] = "dismissed"
            return
        else:
            raise ValueError(kind)
        verdict = self.rescue(state)
        state["last"] = result if verdict == "none" else verdict

    def run(self, tokens):
        state = self.initial()
        for token in tokens:
            action = self.parse_action(token)
            if action is None:
                return None
            self.apply(action, state)
        return state

    def outcome(self, state):
        world = self.world(state)
        return "mode=%s step=%s slot=%s balance=%d career=%d/r%d sandboxWrites=%d grants=%d rewinds=%d elapsed=%d last=%s" % (
            state["mode"], state["step"] or "-", "career" if state["sandbox"] is None else "sandbox",
            world["balance"], state["career"]["balance"], state["career"]["rev"], state["sandboxWrites"],
            state["grants"], state["rewinds"], state["elapsed"], state["last"])

    # reference cases
    def run_case(self, line):
        head, text = line, None
        at = line.find(" text=")
        if at >= 0:
            head, text = line[:at], line[at + len(" text="):]
        words = [w for w in head.split(" ") if w]
        if not words:
            return "error:empty"
        kind = words[0]
        fields = {}
        for word in words[1:]:
            if "=" not in word:
                return "error:field:" + word
            key, _, value = word.partition("=")
            fields[key] = value
        if kind == "budget":
            total = sum(s["budget"] for s in self.reg["steps"])
            limit = self.c["tutorialBudgetLimitSec"]
            return "steps=%d total=%d limit=%d %s" % (len(self.reg["steps"]), total, limit, "within" if total <= limit else "over")
        if kind == "rescue":
            sid = fields.get("step")
            if sid not in STEP_IDS:
                return "error:step"
            balance = self.c["startingBalanceYuan"]
            assets = list(self.step(sid)["requires"])
            x, y, idle, granted = self.c["homeX"], self.c["homeY"], 0, False
            if "balance" in fields:
                balance = self.to_int(fields["balance"])
                if balance is None:
                    return "error:balance"
            if "assets" in fields:
                value = fields["assets"]
                if value == "-":
                    assets = []
                else:
                    assets = [a for a in value.split(",") if a]
                    if any(a not in ASSETS for a in assets):
                        return "error:asset"
            if "idle" in fields:
                idle = self.to_int(fields["idle"])
                if idle is None:
                    return "error:idle"
            if "cam" in fields:
                pieces = [p for p in fields["cam"].split(",") if p]
                if len(pieces) != 2 or self.to_int(pieces[0]) is None or self.to_int(pieces[1]) is None:
                    return "error:cam"
                x, y = int(pieces[0]), int(pieces[1])
            if "granted" in fields:
                if fields["granted"] not in ("0", "1"):
                    return "error:granted"
                granted = fields["granted"] == "1"
            return self.evaluate(sid, balance, assets, x, y, idle, granted)[1]
        if kind == "callout":
            lang = fields.get("lang")
            if lang not in LANGUAGES:
                return "error:lang"
            ckind = fields.get("kind")
            if ckind not in PRIORITY:
                return "error:kind"
            visible = fields.get("visible")
            if visible == "-":
                visible = None
            elif visible is not None and visible not in PRIORITY:
                return "error:visible"
            return self.decide_callout(lang, ckind, text or "", visible)[1]
        if kind == "dwell":
            lang = fields.get("lang")
            if lang not in LANGUAGES:
                return "error:lang"
            return self.pacing(lang, text or "")[1]
        return "error:kind:" + kind


# ---------------------------------------------------------------- checks


def pending_items(reg):
    consts = reg["consts"]
    items = ["%s = %d %s" % (t["id"], consts.get(t["ref"], 0), t["unit"]) for t in reg["tunables"] if t["certainty"] == "gameDefault"]
    items += ["budget.%s = %d s" % (s["id"], s["budget"]) for s in reg["steps"]]
    items += ["cost.%s = %d yuan" % (s["id"], s["cost"]) for s in reg["steps"] if s["cost"] > 0]
    return items


def doc_pending(doc):
    match = re.search(r"<!-- pending:start -->\n(.*?)<!-- pending:end -->", doc, re.S)
    if not match:
        return None
    return re.findall(r"^- `([^`]*)`$", match.group(1), re.M)


def privacy_problems(sources):
    found = []
    for name, text in sources.items():
        for word in FORBIDDEN_WORDS:
            if word in text:
                found.append("%s: private word %r" % (name, word))
    return found


def problems(sources):
    spec, engine_src, doc = sources[SPEC], sources[ENGINE], sources[DOC]
    reg = parse(spec)
    eng = Engine(reg)
    c = reg["consts"]
    found = []

    # Steps.
    steps = reg["steps"]
    if reg["step_enum"] != STEP_IDS:
        found.append("StepID enum is not the eight steps in order")
    if [s["id"] for s in steps] != STEP_IDS:
        found.append("steps: not the eight steps in order (%d parsed)" % len(steps))
        return found
    produced, previous = [], None
    for index, s in enumerate(steps):
        if s["order"] != index + 1:
            found.append("%s: order %d, want %d" % (s["id"], s["order"], index + 1))
        if s["prerequisite"] != previous:
            found.append("%s: prerequisite is not the step before" % s["id"])
        if s["budget"] <= 0:
            found.append("%s: budget must be positive" % s["id"])
        if s["requires"] != produced:
            found.append("%s: requires %s, want %s" % (s["id"], s["requires"], produced))
        if s["produces"] is not None:
            if s["produces"] in produced:
                found.append("%s: builds %s twice" % (s["id"], s["produces"]))
            produced = produced + [s["produces"]]
        previous = s["id"]
    if len({s["event"] for s in steps}) != len(steps):
        found.append("steps: two steps finish on one event")
    total = sum(s["budget"] for s in steps)
    if total > c.get("tutorialBudgetLimitSec", 0):
        found.append("steps: budget %d s over %d s" % (total, c.get("tutorialBudgetLimitSec", 0)))
    if sum(s["cost"] for s in steps) > c.get("startingBalanceYuan", 0):
        found.append("steps: cost over the starting balance")

    # Tunables and formulas.
    for t in reg["tunables"]:
        if t["id"] != t["ref"]:
            found.append("tunable %s: value is %s" % (t["id"], t["ref"]))
        if t["ref"] not in c:
            found.append("tunable %s: no constant" % t["id"])
    if {t["id"] for t in reg["tunables"]} != set(c):
        found.append("tunables and constants differ: %s" % sorted(set(c) ^ {t["id"] for t in reg["tunables"]}))
    for t in reg["tunables"]:
        want = "deviceSpec" if t["id"] in ("screenWidthPt", "screenHeightPt") else "gameDefault"
        if t["certainty"] != want:
            found.append("tunable %s: certainty %s, want %s" % (t["id"], t["certainty"], want))
    if not reg["formulas"] or any(f["certainty"] != "exactMath" for f in reg["formulas"]):
        found.append("formulas: every formula is exactMath")
    if not (c["idleArrowSec"] < c["idleDemoSec"] < c["idleOfferSec"]):
        found.append("idle: tiers not increasing")
    if c["rescueGrantPermille"] <= 1000:
        found.append("grant: target not above the cost")
    if c["maxConcurrentCallouts"] != 1:
        found.append("callouts: more than one at once")
    if not eng.on_map(c["homeX"], c["homeY"]):
        found.append("map: home off the map")
    for lang in LANGUAGES:
        if eng.soft_limit(lang) > eng.hard_limit(lang):
            found.append("%s: soft limit above hard limit" % lang)
        if not eng.pacing(lang, "a" * eng.hard_limit(lang))[0]:
            found.append("%s: a card at the hard limit does not fit" % lang)

    # Cards.
    seen = set()
    for card in reg["cards"]:
        key = "%s.%s" % (card["owner"], card["language"])
        if key in seen:
            found.append("card %s: twice" % key)
        seen.add(key)
        count = eng.units(card["text"])
        if count == 0:
            found.append("card %s: empty" % key)
        if count > eng.soft_limit(card["language"]):
            found.append("card %s: %d over soft limit %d" % (key, count, eng.soft_limit(card["language"])))
        if not eng.pacing(card["language"], card["text"])[0]:
            found.append("card %s: does not fit" % key)
    for owner in OWNERS:
        for lang in LANGUAGES:
            if "%s.%s" % (owner, lang) not in seen:
                found.append("card %s.%s: missing" % (owner, lang))

    # Scenarios.
    if len(reg["scenarios"]) != 12:
        found.append("scenarios: %d, want 12" % len(reg["scenarios"]))
    if len({s["id"] for s in reg["scenarios"]}) != len(reg["scenarios"]):
        found.append("scenarios: duplicate id")
    for sc in reg["scenarios"]:
        state = eng.run(sc["actions"])
        if state is None:
            found.append("%s: a token does not parse" % sc["id"])
            continue
        got = eng.outcome(state)
        if got != sc["expected"]:
            found.append("%s: got %s, want %s" % (sc["id"], got, sc["expected"]))

    # Reference cases.
    cases = reg["cases"]
    if len(cases) != 16:
        found.append("cases: %d, want 16" % len(cases))
    if len({x["id"] for x in cases}) != len(cases):
        found.append("cases: duplicate id")
    for item in cases:
        got = eng.run_case(item["input"])
        if got != item["expected"]:
            found.append("%s: got %s, want %s" % (item["id"], got, item["expected"]))
    if reg["digest"] != eng.digest(cases):
        found.append("cases: digest 0x%016x in Swift, Python computes 0x%016x" % (reg["digest"] or 0, eng.digest(cases)))
    codes = {re.split(r"[:=]", x["expected"])[0] for x in cases}
    for want in ("none", "grant", "rewind", "pulse", "hint", "show", "reject", "units", "steps"):
        if want not in codes:
            found.append("cases: no case of %s" % want)

    # Engine.
    for snippet in ENGINE_SNIPPETS:
        if snippet not in engine_src:
            found.append("engine: changed %r" % snippet)
    for snippet in PRIORITY_SNIPPETS:
        if snippet not in spec:
            found.append("spec: callout priority changed %r" % snippet)

    # Decision.
    if not doc.startswith(HEADING + "\n"):
        found.append("decision: first line is not the 1523 heading")
    if "舊版功能與外部專案查核" not in doc:
        found.append("decision: no 舊版功能與外部專案查核 section")
    listed = doc_pending(doc)
    if listed is None:
        found.append("decision: no pending list")
    elif listed != pending_items(reg):
        want = pending_items(reg)
        first = next((i for i in range(min(len(listed), len(want))) if listed[i] != want[i]), min(len(listed), len(want)))
        found.append("decision: pending list differs from the registry at item %d (%d listed, %d in the registry)" % (first + 1, len(listed), len(want)))
    for f in reg["formulas"]:
        if "`%s`" % f["id"] not in doc:
            found.append("decision: formula %s not listed" % f["id"])
    if "`exactMath`" not in doc or "`gameDefault`" not in doc:
        found.append("decision: exactMath and gameDefault not named")

    found += privacy_problems(sources)
    return found


# ---------------------------------------------------------------- selftest


def tamper(sources, name, old, new, count=1):
    """A copy of the sources with `old` replaced (`count` -1: everywhere)."""
    if old not in sources[name]:
        raise AssertionError("selftest: %r not in %s" % (old, name))
    changed = dict(sources)
    changed[name] = sources[name].replace(old, new, count)
    return changed


def selftest(sources):
    base = problems(sources)
    if base:
        print("selftest: the sources must be clean first:")
        for p in base:
            print("  - " + p)
        return 1
    zh36 = "先點建造再選車站，把第一座車站放在發光的圓圈裡，接著往右拉出一段鐵軌吧。"
    mutations = [
        ("step budget pushes total over 300 s", SPEC, "costYuan: 0, budgetSec: 20)", "costYuan: 0, budgetSec: 40)"),
        ("step budget changes the total", SPEC, "costYuan: 0, budgetSec: 30)", "costYuan: 0, budgetSec: 25)"),
        ("step cost changed", SPEC, "costYuan: 30_000", "costYuan: 31_000"),
        ("step order wrong", SPEC, "order: 3,", "order: 4,"),
        ("prerequisite wrong", SPEC, "prerequisite: .step03LayFirstTrack", "prerequisite: .step02BuildFirstStation"),
        ("required asset dropped", SPEC, "requiresAssets: [.station, .track, .depot], producesAsset: .train", "requiresAssets: [.station, .track], producesAsset: .train"),
        ("asset built twice", SPEC, "producesAsset: .route", "producesAsset: .train"),
        ("two steps on one event", SPEC, "requiredEvent: .fareCollected", "requiredEvent: .trainDeparted"),
        ("StepID enum reordered", SPEC, "        case step01CameraPanZoom\n        case step02BuildFirstStation", "        case step02BuildFirstStation\n        case step01CameraPanZoom"),
        ("arrow at 21 s", SPEC, "idleArrowSec = 20\n", "idleArrowSec = 21\n"),
        ("demo at 46 s", SPEC, "idleDemoSec = 45\n", "idleDemoSec = 46\n"),
        ("offer at 91 s", SPEC, "idleOfferSec = 90\n", "idleOfferSec = 91\n"),
        ("grant 1.4x", SPEC, "rescueGrantPermille = 1_500\n", "rescueGrantPermille = 1_400\n"),
        ("starting balance changed", SPEC, "startingBalanceYuan = 150_000\n", "startingBalanceYuan = 160_000\n"),
        ("zh hard limit 37", SPEC, "zhHantHardLimit = 36\n", "zhHantHardLimit = 37\n"),
        ("ja hard limit 41", SPEC, "jaHardLimit = 42\n", "jaHardLimit = 41\n"),
        ("en hard limit 121", SPEC, "enHardLimit = 120\n", "enHardLimit = 121\n"),
        ("soft limit above hard", SPEC, "jaSoftLimit = 36\n", "jaSoftLimit = 50\n"),
        ("two callouts at once", SPEC, "maxConcurrentCallouts = 1\n", "maxConcurrentCallouts = 2\n"),
        ("English reading pace", SPEC, "enReadPerSec = 15\n", "enReadPerSec = 14\n"),
        ("collapse after the arrow", SPEC, "collapseGraceSec = 6\n", "collapseGraceSec = 12\n"),
        ("free map band too deep", SPEC, "minFreeMapPt = 300\n", "minFreeMapPt = 400\n"),
        ("map wider", SPEC, "mapMaxX = 4_000\n", "mapMaxX = 6_000\n"),
        ("home off the map", SPEC, "homeY = 900\n", "homeY = 9_000\n"),
        ("card over its soft limit", SPEC, 'text: "點這裡回到起點車站。"', 'text: "%s"' % zh36),
        ("card missing", SPEC, '        Spec.Card(owner: .rescueOffer, language: .ja, text: "困ったら、この手順をおまかせするかチュートリアルをスキップできます。"),\n', ""),
        ("card twice", SPEC, "Spec.Card(owner: .rescueGrant, language: .en,", "Spec.Card(owner: .rescueGrant, language: .ja,"),
        ("scenario expected altered", SPEC, "elapsed=290 last=completed", "elapsed=289 last=completed"),
        ("scenario token broken", SPEC, '"wait:19", "wait:1", "wait:25"', '"wait:19", "wait:x", "wait:25"'),
        ("scenario career save written in the sandbox", SPEC, "career=40000/r8 sandboxWrites=6", "career=40000/r9 sandboxWrites=6"),
        ("scenario id duplicated", SPEC, 'id: "S12"', 'id: "S11"'),
        ("case expected altered", SPEC, 'expected: "grant:26000->36000"', 'expected: "grant:26000->36001"'),
        ("case input altered", SPEC, '"rescue step=step01CameraPanZoom idle=45"', '"rescue step=step01CameraPanZoom idle=44"'),
        ("case id duplicated", SPEC, 'id: "C16"', 'id: "C15"'),
        ("digest altered", SPEC, "standardCasesDigest: UInt64 = 0x", "standardCasesDigest: UInt64 = 0x1"),
        ("callout priority swapped", SPEC, "case .hint: return 2", "case .hint: return 4"),
        ("formula not exact", SPEC, 'certainty: .exactMath),\n    ]', 'certainty: .gameDefault),\n    ]'),
        ("tunable certainty changed", SPEC, 'unit: "s", certainty: .gameDefault, note: "interactive demonstration"', 'unit: "s", certainty: .exactMath, note: "interactive demonstration"'),
        ("engine grant divisor", ENGINE, "rescueGrantPermille / 1_000", "rescueGrantPermille / 1_001"),
        ("engine FNV prime", ENGINE, "0x0000_0100_0000_01b3", "0x0000_0100_0000_01b5"),
        ("engine counts graphemes", ENGINE, "text.unicodeScalars.count", "text.count"),
        ("engine pulse threshold", ENGINE, "if input.idleSec >= Registry.idleArrowSec { return .showReturnHomePulse }", "if input.idleSec > Registry.idleArrowSec { return .showReturnHomePulse }"),
        ("engine fit rule", ENGINE, "collapse < Registry.idleArrowSec", "collapse <= Registry.idleArrowSec"),
        ("decision heading", DOC, "### 1523. ", "### 1524. "),
        ("decision pending item missing", DOC, "- `idleArrowSec = 20 s`\n", ""),
        ("decision lost its audit section", DOC, "舊版功能與外部專案查核", "舊版功能查核"),
        ("decision formula missing", DOC, "`casesDigest`", "`digest`", -1),
        ("private word in the tests", TESTS, "import XCTest", "import XCTest // " + FORBIDDEN_WORDS[1] + "x"),
    ]
    failed = 0
    for title, name, old, new, *count in mutations:
        found = problems(tamper(sources, name, old, new, *count))
        if not found:
            failed += 1
            print("FAIL  %s: not caught" % title)
        else:
            print("ok    %s: %s" % (title, found[0]))
    # Engine unit checks.
    eng = Engine(parse(sources[SPEC]))
    unit_checks = [
        ("ceil_div", eng.ceil_div(120, 15) == 8 and eng.ceil_div(121, 15) == 9 and eng.ceil_div(0, 7) == 0),
        ("fnv1a64 of empty", eng.fnv1a64("") == 0xCBF29CE484222325),
        ("fnv1a64 of 'a'", eng.fnv1a64("a") == 0xAF63DC4C8601EC8C),
        ("idle ladder 19/20/44/45/89/90", [eng.idle_tier(s) for s in (19, 20, 44, 45, 89, 90)] == ["none", "hint:arrow", "hint:arrow", "hint:demo", "hint:demo", "hint:offerAutoCompleteOrSkip"]),
        ("ja 42 shown, 43 refused", eng.run_case("callout lang=ja kind=step visible=- text=" + "駅" * 42) == "show:ja:42/42" and eng.run_case("callout lang=ja kind=step visible=- text=" + "駅" * 43) == "reject:overLength:ja:43/42"),
        ("rescue replaces a step card", eng.decide_callout("en", "rescue", "Go", "step") == (True, "replace:step:en:2/120")),
        ("private word found", privacy_problems({"x": "a " + FORBIDDEN_WORDS[0]}) != []),
        ("bad token refused", eng.run(["start", "wait:-1"]) is None and eng.run(["start:"]) is None),
    ]
    for title, ok in unit_checks:
        if not ok:
            failed += 1
        print("%s  %s" % ("ok   " if ok else "FAIL ", title))
    total = len(mutations) + len(unit_checks)
    print("%d of %d selftests passed (%d tamper tests)" % (total - failed, total, len(mutations)))
    return 1 if failed else 0


# ---------------------------------------------------------------- main


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--pending", action="store_true")
    parser.add_argument("--cases", action="store_true")
    parser.add_argument("--root", default=str(ROOT))
    args = parser.parse_args(argv)
    sources = read_sources(Path(args.root))
    sources[SELF] = (Path(args.root) / SELF).read_text(encoding="utf-8")
    status = 0
    if args.cases:
        reg = parse(sources[SPEC])
        eng = Engine(reg)
        for item in reg["cases"]:
            print("%s  %s" % (item["id"], eng.run_case(item["input"])))
        for sc in reg["scenarios"]:
            state = eng.run(sc["actions"])
            print("%s  %s" % (sc["id"], eng.outcome(state) if state else "error:token"))
        print("digest 0x%016x" % eng.digest([{"expected": eng.run_case(x["input"])} for x in reg["cases"]]))
    if args.pending:
        items = pending_items(parse(sources[SPEC]))
        for item in items:
            print("- `%s`" % item)
        print("%d pending game defaults" % len(items))
    if args.check:
        found = problems(sources)
        if found:
            print("%d problems:" % len(found))
            for p in found:
                print("  - " + p)
            status = 1
        else:
            reg = parse(sources[SPEC])
            print("OK: 8 steps (%d s of %d s), %d cards, %d scenarios, %d reference cases, digest 0x%016x, %d pending" % (
                sum(s["budget"] for s in reg["steps"]), reg["consts"]["tutorialBudgetLimitSec"], len(reg["cards"]),
                len(reg["scenarios"]), len(reg["cases"]), reg["digest"], len(pending_items(reg))))
    if args.selftest:
        status = selftest(sources) or status
    if not (args.check or args.selftest or args.pending or args.cases):
        parser.print_help()
    return status


if __name__ == "__main__":
    sys.exit(main())
