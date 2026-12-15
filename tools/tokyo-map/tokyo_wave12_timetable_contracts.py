#!/usr/bin/env python3
"""Check decision 1484's Tokyo Wave 1 + 2 timetable offline.

Reads tokyo_wave12_timetable_spec.json, decision 1425's
tokyo_wave12_spec.json, GameCore's border portals and the Swift twin
(Sources/GamePresentation/TokyoWave12TimetableSpec.swift); writes nothing.
"""
import argparse
import json
import math
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SPEC = HERE / "tokyo_wave12_timetable_spec.json"
WIRING = HERE / "tokyo_wave12_spec.json"
SWIFT = ROOT / "Sources" / "GamePresentation" / "TokyoWave12TimetableSpec.swift"
PORTALS = ROOT / "Sources" / "GameCore" / "World" / "MultiRegionContracts.swift"

DECISION = 1484
TASK = "TOKYO-WAVE12-TIMETABLE-OPERATIONS-SPEC"
PERIODS = ("peak", "offpeak", "lateNight")
KINDS = {"local", "express", "shuttle", "airportThrough"}
STOPS_EVERYWHERE = {"local", "shuttle"}
DIRECTIONS = ("clockwise", "counterClockwise")
LOOP_NAMES = {"clockwise": "外回り", "counterClockwise": "内回り"}
HOUR = 3600
MIN_TURNAROUND_S = 120
LONGEST_HEADWAY_MIN = 30
WALK_SECONDS = (30, 900)
# Decision 1478's TokyoWave12Haneda.
HANEDA = {"airportKey": "hnd", "line": "keikyu:KK-airport", "hub": "haneda", "terminals": ["KK16", "KK17"]}
OWED = ("timetable|officialStationSeconds", "shinkansen|portalRun")


def unique_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("duplicate JSON key")
    return result


def load(path):
    return json.loads(Path(path).read_text(encoding="utf-8"), object_pairs_hook=unique_object)


def is_int(x):
    return type(x) is int


def is_number(x):
    return type(x) in (int, float) and math.isfinite(x)


def whole_seconds(minutes):
    """Minutes as whole seconds, or None: 2.5 is 150, never 149.99…"""
    if not is_number(minutes):
        return None
    seconds = minutes * 60
    if seconds <= 0 or seconds > 86_400 or seconds != round(seconds):
        return None
    return int(round(seconds))


def required_consists(round_trip_s, headway_s, turnaround_s):
    """Trains in service at once: ceil((round trip + 2 × turnaround) / headway), integers only."""
    if not (is_int(round_trip_s) and is_int(headway_s) and is_int(turnaround_s)):
        return None
    if not (1 <= round_trip_s <= 86_400 and 1 <= headway_s <= 86_400 and 0 <= turnaround_s <= 86_400):
        return None
    cycle = round_trip_s + 2 * turnaround_s
    return -(-cycle // headway_s)


def dispatch(headway_s, offset_s):
    if not (is_int(headway_s) and headway_s > 0 and is_int(offset_s) and 0 <= offset_s < HOUR):
        return []
    return list(range(offset_s, HOUR, headway_s))


class Checker:
    def __init__(self, spec, wiring, swift_text=None, portals_text=None):
        self.spec = spec
        self.wiring = wiring
        self.swift_text = swift_text
        self.portals_text = portals_text
        self.problems = []
        self.wlines = {line["id"]: line for line in wiring["lines"]}
        self.stations = {row["code"]: row for row in wiring["stations"]}
        self.hubs = wiring["interchanges"]

    def bad(self, message):
        if message not in self.problems:
            self.problems.append(message)

    # Routes

    def station_list(self, line, a, b):
        main = line["stations"]
        branch = (line.get("branch") or {}).get("stations", [])
        return main if a in main and b in main else branch

    def route(self, pattern):
        """The stations a pattern runs past, or None."""
        if pattern.get("direction") is not None:
            order = self.spec["loop"].get(pattern["direction"] + "Order")
            return list(order[:-1]) if isinstance(order, list) and len(order) > 1 else None
        segments = pattern.get("segments")
        if not isinstance(segments, list) or not segments:
            return None
        codes, previous = [], None
        for seg in segments:
            line = self.wlines.get(seg.get("lineID"))
            if line is None:
                return None
            stations = self.station_list(line, seg.get("from"), seg.get("to"))
            if seg.get("from") not in stations or seg.get("to") not in stations:
                return None
            a, b = stations.index(seg["from"]), stations.index(seg["to"])
            if a > b:
                return None
            if previous is not None and (line.get("joins") != previous or a != 0):
                return None
            codes += stations[a:b + 1]
            previous = seg["to"]
        return codes

    def lines_at(self, hub):
        members = set(self.hubs.get(hub, {}).get("members", []))
        ids = [lid for lid, line in self.wlines.items()
               if members & set(line["stations"] + (line.get("branch") or {}).get("stations", []))]
        if any(h.get("hub") == hub for h in self.spec["shinkansen"]["hubs"]):
            ids.append(self.spec["shinkansen"]["system"])
        return ids

    def patterns(self):
        for line in self.spec["lines"]:
            for pattern in line["patterns"]:
                yield line, pattern

    @staticmethod
    def tph(pattern, period):
        service = pattern.get(period)
        if not service or not is_int(service.get("headwaySeconds")) or service["headwaySeconds"] <= 0:
            return 0
        return HOUR // service["headwaySeconds"]

    # Checks

    def header(self):
        s = self.spec
        if s.get("decision") != DECISION or s.get("version") != 1 or s.get("task") != TASK:
            self.bad("header")
        if not isinstance(s.get("basis"), str) or not s["basis"].strip():
            self.bad("header: basis")

    def lines(self):
        ids = [line["lineID"] for line in self.spec["lines"]]
        if ids != [line["id"] for line in self.wiring["lines"]]:
            self.bad("line inventory")
        for line in self.spec["lines"]:
            lid = line["lineID"]
            wiring = self.wlines.get(lid)
            if wiring is None:
                self.bad(f"{lid}: unknown line")
                continue
            if line["topology"] != wiring["topology"]:
                self.bad(f"{lid}: topology")
            minutes = line["headwayMinutes"]
            service = wiring["service"]
            if minutes.get("peak") != service["peakHeadwayMin"] or minutes.get("offpeak") != service["offpeakHeadwayMin"]:
                self.bad(f"{lid}: headway differs from decision 1425")
            late = minutes.get("lateNight")
            if not is_number(late) or not is_number(minutes.get("offpeak")) or not minutes["offpeak"] <= late <= LONGEST_HEADWAY_MIN:
                self.bad(f"{lid}: lateNight headway")
            for period in PERIODS:
                seconds = whole_seconds(minutes.get(period))
                if seconds is None or HOUR % seconds:
                    self.bad(f"{lid}|{period}: headway not a divisor of the hour")
            if not line["patterns"]:
                self.bad(f"{lid}: no pattern")

    def pattern_rows(self):
        seen = set()
        for line, p in self.patterns():
            pid, lid = p.get("id"), line["lineID"]
            is_loop = line["topology"] == "loop"
            if pid in seen or p.get("lineID") != lid or not str(pid).startswith(lid + "|") or not p.get("jaName"):
                self.bad(f"{pid}: pattern")
            seen.add(pid)
            if p.get("kind") not in KINDS or type(p.get("trunk")) is not bool:
                self.bad(f"{pid}: kind")
            if (p.get("direction") is not None) != is_loop or (is_loop and p.get("direction") not in DIRECTIONS):
                self.bad(f"{pid}: direction")
            if p.get("trunk") is False and p.get("kind") != "shuttle":
                self.bad(f"{pid}: only a shuttle runs outside the trunk")
            if not p.get("peak"):
                self.bad(f"{pid}: no peak service")
            run = p.get("planningRunMinutes")
            if not is_int(run) or run <= 0:
                self.bad(f"{pid}: planningRunMinutes")
                continue
            route = self.route(p)
            if route is None:
                self.bad(f"{pid}: route")
                continue
            self.stops(p, route)
            turn = p.get("minTurnaroundSeconds")
            if is_loop:
                if turn is not None:
                    self.bad(f"{pid}: the loop has no turnaround")
            elif not is_int(turn) or turn < MIN_TURNAROUND_S:
                self.bad(f"{pid}: turnaround under {MIN_TURNAROUND_S} s")
                continue
            round_trip = run * 60 if is_loop else 2 * run * 60
            for period in PERIODS:
                service = p.get(period)
                if service is None:
                    continue
                headway = service.get("headwaySeconds")
                if not is_int(headway) or headway <= 0 or HOUR % headway:
                    self.bad(f"{pid}|{period}: headway")
                    continue
                expected = required_consists(round_trip, headway, 0 if is_loop else turn)
                if service.get("activeConsists") != expected:
                    self.bad(f"{pid}|{period}: activeConsists {service.get('activeConsists')} != {expected}")

    def stops(self, p, route):
        pid, stops = p["id"], p.get("stops")
        if not isinstance(stops, list) or not stops or any(code not in route for code in stops):
            self.bad(f"{pid}: stops not on the route")
            return
        positions = [route.index(code) for code in stops]
        if any(a >= b for a, b in zip(positions, positions[1:])):
            self.bad(f"{pid}: stops out of order")
        if p.get("kind") in STOPS_EVERYWHERE:
            if stops != route:
                self.bad(f"{pid}: a local stops everywhere")
        elif len(stops) >= len(route) or stops[0] != route[0] or stops[-1] != route[-1]:
            self.bad(f"{pid}: express stops not a strict subset with both ends")
        inner = set(route[1:-1])
        overtake = p.get("overtakeAt", [])
        if len(set(overtake)) != len(overtake) or any(code not in inner for code in overtake):
            self.bad(f"{pid}: overtakeAt")

    def frequency(self):
        for line in self.spec["lines"]:
            trunk = [p for p in line["patterns"] if p.get("trunk") is True]
            if line["topology"] == "loop":
                streams = [[p for p in trunk if p.get("direction") == d] for d in DIRECTIONS]
            else:
                streams = [trunk]
            for period in PERIODS:
                headway = whole_seconds(line["headwayMinutes"].get(period))
                if headway is None or HOUR % headway:
                    continue
                for stream in streams:
                    if sum(self.tph(p, period) for p in stream) != HOUR // headway:
                        self.bad(f"{line['lineID']}|{period}: trunk trains an hour differ from the line's")

    def loop(self):
        loop = self.spec["loop"]
        loops = [lid for lid, line in self.wlines.items() if line["topology"] == "loop"]
        if loops != [loop.get("lineID")]:
            self.bad("loop: line")
            return
        codes = self.wlines[loops[0]]["stations"]
        ref = loop.get("referenceStation")
        if ref not in codes:
            self.bad("loop: referenceStation")
            return
        i = codes.index(ref)
        ccw = codes[i:] + codes[:i] + [ref]
        back = codes[::-1]
        j = back.index(ref)
        cw = back[j:] + back[:j] + [ref]
        if loop.get("counterClockwiseOrder") != ccw:
            self.bad("loop: counterClockwiseOrder is not closed round every station")
        if loop.get("clockwiseOrder") != cw:
            self.bad("loop: clockwiseOrder is not closed round every station")
        if loop.get("clockwiseJaName") != LOOP_NAMES["clockwise"] or loop.get("counterClockwiseJaName") != LOOP_NAMES["counterClockwise"]:
            self.bad("loop: jaName")
        patterns = next(line["patterns"] for line in self.spec["lines"] if line["lineID"] == loop["lineID"])
        ways = {}
        for d in DIRECTIONS:
            found = [p for p in patterns if p.get("direction") == d and p.get("trunk") is True]
            if len(found) != 1:
                self.bad(f"loop: {d} pattern")
                continue
            if found[0].get("planningRunMinutes") != loop.get("circuitMinutes"):
                self.bad(f"loop: {d} circuitMinutes")
            ways[d] = found[0]
        offsets = loop.get("counterClockwiseOffsetSeconds", {})
        if len(ways) == 2:
            for period in PERIODS:
                a = (ways["clockwise"].get(period) or {}).get("headwaySeconds")
                b = (ways["counterClockwise"].get(period) or {}).get("headwaySeconds")
                offset = offsets.get(period)
                if a is None or a != b or not is_int(a) or a % 2 or offset != a // 2:
                    self.bad(f"loop|{period}: offset is not half a headway")
                    continue
                if set(dispatch(a, 0)) & set(dispatch(a, offset)):
                    self.bad(f"loop|{period}: both ways leave together")
        depots = [node.get("code") for node in loop.get("depotNodes", [])]
        if len(set(depots)) != len(depots):
            self.bad("loop: depot twice")
        for node in loop.get("depotNodes", []):
            code = node.get("code")
            tracks = node.get("sidingTracks")
            if (code not in codes or self.stations[code]["ja"] != node.get("jaName") or node.get("role") not in ("depot", "stabling")
                    or not (tracks is None or (is_int(tracks) and tracks > 0))):
                self.bad(f"loop: depot {code}")
        if [n.get("code") for n in loop.get("depotNodes", []) if n.get("role") == "depot"] != [ref]:
            self.bad("loop: the depot is the reference station")

    def airport(self):
        a = self.spec["airport"]
        line = self.wlines.get(a.get("lineID"))
        if a.get("lineID") != HANEDA["line"] or line is None:
            self.bad("airport: line")
            return
        if a.get("airportKey") != HANEDA["airportKey"]:
            self.bad("airport: airportKey")
        if a.get("hub") != HANEDA["hub"] or HANEDA["terminals"][-1] not in self.hubs.get(a.get("hub"), {}).get("members", []):
            self.bad("airport: hub")
        if a.get("junction") != line.get("joins"):
            self.bad("airport: junction")
        if a.get("terminals") != HANEDA["terminals"] or line["stations"][-2:] != a.get("terminals"):
            self.bad("airport: terminals")
        patterns = next(l["patterns"] for l in self.spec["lines"] if l["lineID"] == a["lineID"])
        through = [p["id"] for p in patterns if p.get("kind") == "airportThrough"]
        if not a.get("throughPatterns") or a.get("throughPatterns") != through:
            self.bad("airport: throughPatterns")
        nodes = self.wiring["throughNodes"]
        for pid in a.get("throughPatterns", []):
            p = next((p for p in patterns if p["id"] == pid), None)
            route = self.route(p) if p else None
            if route is None:
                self.bad(f"airport: {pid}")
                continue
            enters = route[0] in nodes and nodes[route[0]]["hub"] == a.get("throughFromHub")
            calls = all(t in p["stops"] for t in a["terminals"])
            if not enters or not calls or a.get("junction") not in route:
                self.bad(f"airport: {pid} does not come through onto both terminals")
        ids = set()
        for window in a.get("peakWindows", []):
            wid = window.get("id")
            start, end, need = window.get("fromMinute"), window.get("toMinute"), window.get("minTrainsPerHour")
            trains = sum(self.tph(p, window.get("period")) for p in patterns if HANEDA["terminals"][-1] in p["stops"])
            if (wid in ids or window.get("period") not in PERIODS or window.get("direction") not in ("toAirport", "fromAirport")
                    or not all(is_int(x) for x in (start, end, need)) or not 0 <= start < end <= 1440 or need <= 0 or trains < need):
                self.bad(f"airport: window {wid}")
            ids.add(wid)
        if {w.get("direction") for w in a.get("peakWindows", [])} != {"toAirport", "fromAirport"}:
            self.bad("airport: peakWindows both ways")

    def portal(self):
        """The portal as GameCore declares it: (from, to, systems), or None."""
        text = self.portals_text
        if text is None:
            return None
        cases = dict(re.findall(r'case (\w+) = "([^"]+)"', text))
        name = self.spec["shinkansen"].get("portal")
        match = re.search(r'portal\("' + re.escape(str(name)) + r'", \.(\w+), \.(\w+),[^\[]*\[([^\]]*)\]', text)
        if not match:
            return None
        systems = re.findall(r'"([^"]+)"', match.group(3))
        return cases.get(match.group(1), match.group(1)), cases.get(match.group(2), match.group(2)), systems

    def shinkansen(self):
        s = self.spec["shinkansen"]
        found = self.portal()
        if self.portals_text is not None:
            if found is None:
                self.bad(f"shinkansen: portal {s.get('portal')} not in GameCore")
            else:
                ends, systems = set(found[:2]), found[2]
                if ends != {s.get("region"), s.get("westboundRegion")} or s.get("system") not in systems or s.get("region") != "jp-tokyo":
                    self.bad(f"shinkansen: portal {s.get('portal')} does not join jp-tokyo westward")
        hubs = s.get("hubs", [])
        if not hubs or s.get("westboundCalls") != [h.get("hub") for h in hubs]:
            self.bad("shinkansen: westboundCalls")
        clean = s.get("cleaningTurnaroundSeconds")
        if not is_int(clean) or clean < MIN_TURNAROUND_S or not is_int(s.get("tokyoToShinagawaMinutes")) or s["tokyoToShinagawaMinutes"] <= 0:
            self.bad("shinkansen: cleaningTurnaroundSeconds")
            clean = MIN_TURNAROUND_S
        for index, h in enumerate(hubs):
            role = "terminal" if index == 0 else "through"
            dwell = h.get("minDwellSeconds")
            dwell_ok = dwell is None if role == "terminal" else is_int(dwell) and dwell > 0
            turn = h.get("minTurnaroundSeconds")
            if (h.get("role") != role or not dwell_ok or not is_int(turn) or turn < clean
                    or self.hubs.get(h.get("hub"), {}).get("ja") != h.get("jaName")):
                self.bad(f"shinkansen: hub {h.get('hub')}")
        heads = s.get("portalHeadwaySeconds", {})
        values = [heads.get(p) for p in PERIODS]
        if not all(is_int(v) and v > 0 and HOUR % v == 0 for v in values) or not values[0] <= values[1] <= values[2]:
            self.bad("shinkansen: portalHeadwaySeconds")

    def transfers(self):
        pairs = set()
        for walk in self.spec["transfers"]:
            hub, lines, seconds = walk.get("hub"), walk.get("lines"), walk.get("seconds")
            name = f"{hub}|{'~'.join(map(str, lines or []))}"
            if not isinstance(lines, list) or len(lines) != 2 or lines[0] == lines[1]:
                self.bad(f"transfer {name}")
                continue
            key = (hub, frozenset(lines))
            here = self.lines_at(hub)
            if key in pairs or not is_int(seconds) or not WALK_SECONDS[0] <= seconds <= WALK_SECONDS[1] or any(l not in here for l in lines):
                self.bad(f"transfer {name}")
            pairs.add(key)
        for h in self.spec["shinkansen"]["hubs"]:
            here = self.lines_at(h["hub"])
            for i, a in enumerate(here):
                for b in here[i + 1:]:
                    if (h["hub"], frozenset((a, b))) not in pairs:
                        self.bad(f"transfer {h['hub']}|{a}~{b} missing")

    def pending(self):
        fields = set()
        for item in self.spec["pendingItems"]:
            key = f"{item.get('scope')}|{item.get('field')}"
            if key in fields or not all(isinstance(item.get(k), str) and item[k].strip() for k in ("scope", "field", "resolveWhen")):
                self.bad(f"pending {key}")
            fields.add(key)
        owed = list(OWED)
        if any(n.get("sidingTracks") is None for n in self.spec["loop"].get("depotNodes", [])):
            owed.append(f"{self.spec['loop']['lineID']}|depotTracks")
        walked = {w.get("hub") for w in self.spec["transfers"]}
        if any(len(self.lines_at(hub)) > 1 and hub not in walked for hub in self.hubs):
            owed.append("transfers|otherHubs")
        for key in owed:
            if key not in fields:
                self.bad(f"pending {key} missing")

    def swift(self):
        """The Swift twin's literals, field by field."""
        text = self.swift_text
        if text is None:
            return
        ids = list(re.finditer(r'\bid: "([^"|]+\|[^"]+)"', text))
        expected = [p["id"] for _, p in self.patterns()]
        if [m.group(1) for m in ids] != expected:
            self.bad("swift: pattern ids")
            return
        end_of_patterns = text.find("static let loop")
        for index, (m, (_, p)) in enumerate(zip(ids, self.patterns())):
            end = ids[index + 1].start() if index + 1 < len(ids) else end_of_patterns
            chunk = text[m.start():end]
            stops = re.search(r"stops: \[([^\]]*)\]", chunk)
            overtake = re.search(r"overtakeAt: \[([^\]]*)\]", chunk)
            run = re.search(r"planningRunMinutes: (\d+), minTurnaroundSeconds: (\d+|nil)", chunk)
            kind = re.search(r"kind: \.(\w+), direction: (?:\.(\w+)|nil),\s*trunk: (true|false)", chunk)
            services = {k: None if not a else {"headwaySeconds": int(a), "activeConsists": int(b)} for k, a, b in re.findall(
                r"(peak|offpeak|lateNight): (?:\.init\(headwaySeconds: (\d+), activeConsists: (\d+)\)|nil)", chunk)}
            got = {
                "stops": re.findall(r'"([^"]+)"', stops.group(1)) if stops else None,
                "overtakeAt": re.findall(r'"([^"]+)"', overtake.group(1)) if overtake else None,
                "planningRunMinutes": int(run.group(1)) if run else None,
                "minTurnaroundSeconds": (None if run.group(2) == "nil" else int(run.group(2))) if run else "missing",
                "kind": kind.group(1) if kind else None,
                "direction": kind.group(2) if kind else "missing",
                "trunk": (kind.group(3) == "true") if kind else None,
            }
            want = {k: p.get(k) for k in got}
            if got != want or any(services.get(k, "missing") != p.get(k) for k in PERIODS):
                self.bad(f"swift: {p['id']} differs from the JSON")
        for line in self.spec["lines"]:
            h = line["headwayMinutes"]
            literal = (f'lineID: "{line["lineID"]}", topology: "{line["topology"]}",\n'
                       f'            headwayMinutes: .init(peak: {float(h["peak"]):.1f}, offpeak: {float(h["offpeak"]):.1f}, '
                       f'lateNight: {float(h["lateNight"]):.1f}),')
            if literal not in text:
                self.bad(f"swift: {line['lineID']} headways differ from the JSON")
        walks = [{"hub": h, "lines": [a, b], "seconds": int(s)} for h, a, b, s in re.findall(
            r'\.init\(hub: "([^"]+)", lines: \["([^"]+)", "([^"]+)"\], seconds: (\d+)\)', text)]
        if walks != self.spec["transfers"]:
            self.bad("swift: transfers differ from the JSON")
        pending = [{"scope": a, "field": b, "resolveWhen": c} for a, b, c in re.findall(
            r'\.init\(scope: "([^"]+)", field: "([^"]+)", resolveWhen: "([^"]+)"\)', text)]
        if pending != self.spec["pendingItems"]:
            self.bad("swift: pending differs from the JSON")
        loop, s, a = self.spec["loop"], self.spec["shinkansen"], self.spec["airport"]
        o = loop["counterClockwiseOffsetSeconds"]
        ph = s["portalHeadwaySeconds"]
        literals = [
            f'lineID: "{loop["lineID"]}", referenceStation: "{loop["referenceStation"]}", circuitMinutes: {loop["circuitMinutes"]},',
            f'counterClockwiseOffsetSeconds: .init(peak: {o["peak"]}, offpeak: {o["offpeak"]}, lateNight: {o["lateNight"]}),',
            f'system: "{s["system"]}", portal: "{s["portal"]}",',
            f'tokyoToShinagawaMinutes: {s["tokyoToShinagawaMinutes"]}, cleaningTurnaroundSeconds: {s["cleaningTurnaroundSeconds"]},',
            f'portalHeadwaySeconds: .init(peak: {ph["peak"]}, offpeak: {ph["offpeak"]}, lateNight: {ph["lateNight"]})',
            f'airportKey: "{a["airportKey"]}", hub: "{a["hub"]}", lineID: "{a["lineID"]}", junction: "{a["junction"]}",',
            f'static let decision = {self.spec["decision"]}',
            f'static let task = "{self.spec["task"]}"',
        ]
        for h in s["hubs"]:
            dwell = "nil" if h["minDwellSeconds"] is None else h["minDwellSeconds"]
            literals.append(f'.init(hub: "{h["hub"]}", jaName: "{h["jaName"]}", role: .{h["role"]}, '
                            f'minTurnaroundSeconds: {h["minTurnaroundSeconds"]}, minDwellSeconds: {dwell}),')
        for n in loop["depotNodes"]:
            tracks = "nil" if n["sidingTracks"] is None else n["sidingTracks"]
            literals.append(f'.init(code: "{n["code"]}", jaName: "{n["jaName"]}", role: "{n["role"]}", sidingTracks: {tracks}),')
        for w in a["peakWindows"]:
            literals.append(f'.init(id: "{w["id"]}", direction: .{w["direction"]}, period: .{w["period"]}, fromMinute: {w["fromMinute"]}, '
                            f'toMinute: {w["toMinute"]}, minTrainsPerHour: {w["minTrainsPerHour"]}),')
        for literal in literals:
            if literal not in text:
                self.bad(f"swift: missing {literal}")

    def run(self):
        steps = (self.header, self.lines, self.pattern_rows, self.frequency, self.loop, self.airport, self.shinkansen,
                 self.transfers, self.pending, self.swift)
        for step in steps:
            try:
                step()
            except (KeyError, TypeError, ValueError, AttributeError, IndexError, StopIteration) as exc:
                self.bad(f"{step.__name__}: malformed ({type(exc).__name__}: {exc})")
        return self.problems


def check_everything(spec=None, wiring=None, swift_text=None, portals_text=None, read_sources=True):
    """Every problem, as text; empty when the timetable holds."""
    try:
        spec = load(SPEC) if spec is None else spec
        wiring = load(WIRING) if wiring is None else wiring
        if read_sources:
            swift_text = SWIFT.read_text(encoding="utf-8") if swift_text is None else swift_text
            portals_text = PORTALS.read_text(encoding="utf-8") if portals_text is None else portals_text
    except (ValueError, OSError) as exc:
        return [f"unreadable: {exc}"]
    return Checker(spec, wiring, swift_text, portals_text).run()


def summary(spec):
    rows = []
    for line in spec["lines"]:
        for p in line["patterns"]:
            cells = []
            for period in PERIODS:
                service = p.get(period)
                cells.append("—" if service is None else f"{service['headwaySeconds']}s×{service['activeConsists']}")
            rows.append(f"{p['id']:<34} {p['jaName']:<10} {len(p['stops']):>3} stops  " + "  ".join(cells))
    return rows


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="check everything (the default)")
    group.add_argument("--summary", action="store_true", help="one row a pattern: headway × trains in service")
    group.add_argument("--pending", action="store_true", help="print the pending list as JSON")
    args = parser.parse_args(argv)
    problems = check_everything()
    if problems:
        print(*problems, file=sys.stderr, sep="\n")
        return 1
    spec = load(SPEC)
    if args.pending:
        print(json.dumps(spec["pendingItems"], ensure_ascii=False, indent=2))
        return 0
    if args.summary:
        print(*summary(spec), sep="\n")
    patterns = sum(len(line["patterns"]) for line in spec["lines"])
    print(f"{len(spec['lines'])} lines, {patterns} patterns, {len(spec['transfers'])} walks, "
          f"{len(spec['pendingItems'])} pending: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
