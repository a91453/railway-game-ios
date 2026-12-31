#!/usr/bin/env python3
"""Turn the light rails' and metros' real timetables the app bundles into
the runs of the lines a player can buy (decision 400, 10j-2 and 10j-3), as
`extract_branch_runs.py` does for the TRA branch lines.

    python3 -I tools/real-timetables/extract_metro_runs.py \\
        RailwayGameApp/Resources/RealRailways \\
        RailwayGameApp/Resources/RealRailways/metro_runs.json

The input is the app's own `<system>.json` (each line's stations in order)
and `<system>_times.json` (each line's timetable sets, from the Ministry of
Transportation and Communications' TDX, fetched by the reference website on
2026-07-16): one second of the day for each station a trip calls at, to the
minute, the time it leaves; the last call's is when it arrives. The game's
run arrives 25 s before it leaves (`DWELL`), the dwell the site lists for
the Kaohsiung light rail's stations, the only light rail it lists one for.

A trip's days are the weekdays whose set (`days`, Sunday first) holds it;
the sets for public holidays and for particular dates (Danhai's fireworks
days) are not used, as the branch lines use their timetable's first week.
The same trip in two sets is one run of both sets' days. A trip that skips
a station of the line between its ends (four of Danhai's holiday trips)
passes it at the time between its neighbours', as a branch line's train
passes a station it does not stop at.

From there each line is checked and laid out as a branch line is
(`extract_branch_runs.line_runs`): where the trains stand at midnight
(`overnight`), positioning runs where a day ends with them elsewhere, and
each station's `tracks`. A line that does not pass is left out, and says
why.

`LINES` lists the lines. A line that shares its first stations with
another (Danhai's Blue Coast Line runs Hongshulin to Binhai Shalun on the
Green Mountain Line's track) is listed twice more, from the station where
they part (`after`): what it lays when the other is already bought, its
trips cut there as a branch line's are at its junction. The Green Mountain
Line is not (decision 493): after the Blue Coast Line it is bought whole,
with its own runs.

The metros (`METROS`) are read the same way, their trains named 捷運.
A metro's evening brings trains in faster than it sends them out, so a
train no later run of the day needs leaves for where it stands overnight
as soon as it is in and turned round (`balanced`'s `prompt="spare"`),
not after the day's last train out. Only the Xinbeitou and Xiaobitan
Branch Lines and the Sanying Line pass: every other metro line's ends
stand more trains at once than the game lays tracks (the tool prints
each one's count). The Sanying Line's trains standing overnight at
stations between come in from beyond them after the day's last train
there (`extract_branch_runs.facing`); before, they stood across the
night's last runs and the line stood still from the second day.

Danhai's Green Mountain Line is bought with its real depot past Kanding
(decision 489, `DEPOT_ENDS`): its trains stand there overnight and while
the line does not need them, so its ends are not held to the tracks the
game lays for the trains standing overnight. Its `tracks` count only the
trains the line needs at a station within the look ahead the game's depot
uses (`depot_tracks`), and an end may have up to `DEPOT_END_TRACKS`, its
loops three deep either side. The Wenhu Line is bought with its two, at
Muzha and Neihu (decision 535, PR W); its ends would hold 16 trains each
within the look ahead, so they are laid with the five a metro's end may
have (`END_TRACKS`) and the game sends the rest into the depots.

Decision 535 (continued, KLRT): the Kaohsiung Circular Light Rail is a
ring (`RINGS`, its `<system>.json` line `loop: true`). Its trips go one
way round, inner (the stations' order, Lizihnei to Kaisyuan Rueitian)
or outer, nearly all a whole lap from Lizihnei back to it, the first of
the morning from a station on the way to Lizihnei. `ring_line` reads
them with their way (`way`, the game's `LineRun.way`) and no gaps to
fill, and checks what the game needs: every trip calls at each station
it passes, and a train coming round to Lizihnei takes the next trip
the same way from there leaving at least `DWELL` later, while one
leaving from a station on the way, or with none ready, comes out of the
light rail depot beside the line between Light Rail Depot Station and
Lizihnei (`RealLineDepotSite.klrt`); after its last trip each goes back
there. So every trainset stands in the depot overnight: `overnight`
counts them at Lizihnei, which the game reads as the depot's, and each
station has its two platform tracks, one each way.

The Ankeng LRT (decision 535, continued) stood two of its trains
overnight at stations between, Shuangcheng having too few tracks. Each
came in from beyond its station, facing the end its first run of the
morning leaves for (`extract_branch_runs.beyond`): one from Shuangcheng
ran out to Shisizhang first. Come straight from Shuangcheng, it stood on
the second track, where the game lays no way over to the first, and the
morning's trains toward Shisizhang stood behind it from 06:12. It is now
bought with the real Ankeng depot past Shuangcheng (decision 535,
continued, ANKENGDEPOT; `DEPOT_ENDS`): its six trains standing there
overnight are in the depot, one stands at Shisizhang, and none at a
station between.
"""
import collections
import importlib.util
import json
import os
import sys

DWELL = 25
# The tracks the game lays at an end station of a light rail bought: the
# line's own and two loops either side, one beyond the other
# (`RealLineLayout.lightRail`).
END_TRACKS = 5
# Decision 489: the lines bought with a real depot past an end station
# (`RealLineDepotSite` in Sources/GamePresentation/RealLineDepot.swift),
# by their game id: that end station.
# Decision 535 (PR W): the Wenhu Line runs on into a depot past each end,
# the Muzha depot past Taipei Zoo and the Neihu depot past Taipei Nangang
# Exhibition Center. Decision 535 (continued, ANKENGDEPOT): the Ankeng LRT
# runs on into the Ankeng depot past Shuangcheng. Decision 1607: the
# Taichung Metro Green Line runs on into the Beitun depot past Beitun Main.
# Decision 1617: the Kaohsiung Metro Orange Line runs on into the Daliao
# depot past Daliao. Decision 1640: the Red and Circular lines have
# depots beside the line that take the trains of the named ends.
DEPOT_ENDS = {
    "ntdlrt:V": ("崁頂",), "trtc:BR": ("動物園", "南港展覽館"), "ntalrt:K": ("雙城",), "tmrt:TG": ("北屯總站",),
    "krtc:KO": ("大寮",),
    "krtc:KR": ("小港", "岡山車站"),
    "trtc:Y": ("大坪林",),
}
# Decision 556: the lines bought with real depots beside the line between
# its ends (`RealLineDepotSite` with no `beyond`), by their game id: the
# Taoyuan Airport MRT's Luzhu depot between Shanbi and Kengkou and its
# Qingpu depot between Hengshan and Linghang. The trains its timetable
# leaves overnight at stations between its ends stand in them; each
# station is counted, as a line's with a depot past its end, only from
# `LOOKAHEAD` before a train's next run there, and is laid with no more
# tracks than the game lays (`END_TRACKS` at an end, `BETWEEN_TRACKS`
# between): what the timetable would stand there beyond that waits or
# is not run in the game (the decision measures how many).
MID_DEPOTS = {"tymc:A"}
# Decision 1041: the lines whose every train stands overnight at one
# station, in the real depot beside it (between the ends, as a line's of
# `MID_DEPOTS`) or past it (an end, as `DEPOT_ENDS`'), by their game id:
# that station. Their timetables (the operator's, which leaves out the
# runs to and from the depot) start trains at stations near the depot:
# each is brought from it before its first run of the day and taken back
# after its last (`stabled`), as few trains as the day can be run with.
# Set by `tools/fukuoka-map/extract_fukuoka_runs.py` for Kumamoto's trams;
# Decision 1607 adds the Taichung Metro Green Line, stabling all trainsets
# at Beitun Depot past 北屯總站; decision 1617 the Kaohsiung Metro Orange
# Line, every trainset at the Daliao Depot past 大寮.
STABLED_AT = {"tmrt:TG": "北屯總站", "krtc:KO": "大寮", "trtc:Y": "大坪林"}
# The tracks such a line's end station is laid with: its own and a loop
# either side, as a street tram's terminus has room for (Kumamoto's have
# two). The depot takes in the trains it has no room for; deeper loops
# reached past the next stop, 250 to 300 m off, and into the second
# track's ramp out of the end.
STABLED_END_TRACKS = 3
# KAGOSHIMA-REALISTIC (decision 1119's later note): the lines of
# `STABLED_AT` whose ends gather trains the day has no further run there
# for (the real ones go on as another route, or out of service), by their
# game id and those ends (each applied where the line, as bought, ends):
# each such train leaves as soon as it is in and turned round and none of
# the end's later runs needs it, not after the day's last run
# (`sent_back_early`). An end may be given as `(end, to)`: its trains
# then go to `to` (the line's depot) rather than where its positioning
# runs went. Set by `tools/fukuoka-map/extract_fukuoka_runs.py` for
# Kagoshima's Routes 1 and 2. Decision 1607 returns excess Taichung Metro
# Green Line trains at THSR Taichung Station straight to Beitun Main Depot;
# decision 1617 the Kaohsiung Metro Orange Line's at Hamasen straight to
# the Daliao Depot (Hamasen then needs two tracks, not three).
BACK_EARLY = {"tmrt:TG": (("高鐵臺中站", "北屯總站"),), "krtc:KO": (("哈瑪星", "大寮"),)}
# Decision 898: the game's least dwell at a station (`ServiceDwell.minimum`),
# in seconds, and whether a line bought with a depot counts its trains by
# it. A timetable's call is `DWELL` long, so the game's train comes in
# `GAME_DWELL - DWELL` later at each station between a run's ends, and is
# ready for its next run that much later (`extract_branch_runs.LATE_PER_CALL`):
# Fukuoka's Nanakuma Line, a train every 3 min 15 s over 16 stations
# between, then needs 22 trains, not 20, and with 20 some 127 of its runs
# a day ran late. Only a line with a depot: the trains it adds stand there,
# where an end has no track for them. Set by
# `tools/fukuoka-map/extract_fukuoka_runs.py`; off for Taiwan's and Hong
# Kong's lines, whose files stay as they are.
GAME_DWELL = 36
COUNT_GAME_DWELL = False
# Decision 1157: the lines, by their game id, whose timetable already gives
# each station the game's dwell (`build_fukuoka_rail.GAME_CALL`), so their
# trains are not counted that much later again.
GAME_DWELL_IN_TIMES = set()
# Decision 898: `extract_branch_runs.RECOVERY`, for those lines too.
RECOVERY = {}
# Decision 1427: the lines, by their game id, that count their trains by
# the game's dwell (and `RECOVERY`) though the tool lays them no depot
# (`parked`). The Hanshin Main Line's 31 calls between its ends, 11 s
# longer each in the game, brought each train in 341 s after its
# timetable's 3 min 20 s turn: 16 trains on paper, 18 in the game, and 82
# runs a day late. Set by `tools/kansai-map/extract_kansai_runs.py`; empty
# for every other region, whose files stay as they are.
GAME_DWELL_LINES = set()
# Decision 1427: `RECOVERY` for one line, by its game id, in place of the
# one every line counting the game's dwell shares.
LINE_RECOVERY = {}
# Decision 1427: the lines laid here as `parked` that the game buys with a
# depot beside the line (`RealLineDepot.swift`), by their game id: the
# game runs none of their positioning runs (decision 479), its depot
# takes in the trains an end has no further run for, so their ends'
# tracks are counted as `depot_tracks` counts them, without those runs.
# The Hanshin Main Line's evening runs out to the stations between waited
# at each end for the last train through, six trains at once on five
# tracks, which the game never stands.
DEPOT_BESIDE = set()
# Decision 605: the lines whose trips pass the stations they skip, as the
# Taoyuan Airport MRT's express trains pass every station but Taipei Main,
# New Taipei Industrial Park, Chang Gung Memorial Hospital and the two
# airport terminals (a few on to Linghang or Huanbei). Each such run lists
# the stations it passes (`passes`). Any other line's skipped stations
# (four of Danhai's holiday trips) are calls at the time between, as before.
PASSING_LINES = {"tymc:A"}
# Decision 603: the lines the game lays as a single track, as the real
# ones are, with one track at each end, by their game id: the Xiaobitan
# Branch Line (OSM: one track the whole way, one platform track at
# Xiaobitan). One train shuttles it, turned round at each end in as little
# as the timetable gives (97 s at Xiaobitan in the weekday peaks), so it
# is played with `SINGLE_TURNAROUND`, the timetable's one minute, rather
# than the branch lines' three; a line that would then still need more
# than one train, or more than one track at a station, is not laid single.
SINGLE_TRACK = {"trtc:G_XBT"}
SINGLE_TURNAROUND = 60
BETWEEN_TRACKS = 3
# The tracks such a line's end station may have: its own and loops three
# deep either side.
DEPOT_END_TRACKS = 7
# Decision 535 (continued, KLRT): the rings, by their game id.
RINGS = {"krtc:C"}
# Decision 1300: the stop immediately past a ring's depot wye going inner
# (+1 along `stops`), where inner laps start and end (and the stop before
# it, where outer laps start and end). Default is `stops[0]` (`krtc:C`'s
# Lizihnei, with Light Rail Depot station before it).
RING_HOME = {}
# Decision 1303: per-line cap on overnight trains at either end station
# (e.g. a branch terminus shared with another service on 2 tracks), moving
# any excess to intermediate stations beside it via `parked`.
MAX_END_OVERNIGHT = {}
# How long a train waits at a station for its next run before the game
# sends it to the depot instead (`GameWorld.runDepotLookahead`).
LOOKAHEAD = 2 * 3600

# (system, line id in `<system>.json`, the station it is bought from when
# the line named by `after` is already the company's, `after`).
LINES = [
    ("ntdlrt", "V", None, None),
    ("ntdlrt", "VB", None, None),
    # Not the Green Mountain Line from Binhai Shalun after the Blue Coast
    # Line: it would stand eleven trains at once there. The game buys it
    # whole instead, laid beside the Blue Coast Line to Binhai Shalun
    # (decision 493), with the runs listed for it alone.
    ("ntdlrt", "VB", "濱海沙崙", "V"),
    ("ntalrt", "K", None, None),
    # Decision 400, 10j-3: the metros. Each is tried; those whose ends
    # stand more trains at once than the game lays tracks are left out
    # and say so.
    ("trtc", "R", None, None),
    ("trtc", "R_XBT", None, None),
    ("trtc", "G", None, None),
    ("trtc", "G_XBT", None, None),
    ("trtc", "O_XINZHUANG", None, None),
    ("trtc", "O_LUZHOU", None, None),
    ("trtc", "BL", None, None),
    ("trtc", "Y", None, None),
    # Decision 535 (PR W): the Wenhu Line, with its two depots.
    ("trtc", "BR", None, None),
    ("tymc", "A", None, None),
    ("krtc", "KR", None, None),
    ("krtc", "KO", None, None),
    # Decision 535 (continued, KLRT): the Circular Light Rail, a ring.
    ("krtc", "C", None, None),
    ("tmrt", "TG", None, None),
    # Decision 400 (10j-3): the Sanying Line, its trains standing overnight
    # at stations between brought in after the last train there.
    ("sanying", "LB", None, None),
    # Decision 1149 (ZIGZAG-REVERSE): the Alishan Forest Railway's main
    # line from Chiayi to Alishan, made of two of `afr.json`'s lines
    # (`COMPOSED`), its trains from `afr-schedule.json` (`AFR_SCHEDULE`).
    ("afr", "AFR_ALISHAN", None, None),
]
# Decision 1149: a line made of others of `<system>.json`, each from the
# station the one before ends at: the Alishan Forest Railway's main line
# (Chiayi to Shenmu) and its Shenmu Line on to Alishan, the way the
# Alishan-bound trains (5 and 8) run.
COMPOSED = {"AFR_ALISHAN": ("AFR_MAIN", "AFR_SHENMU")}
# Decision 1149: the systems whose trains are read from the reference
# website's whole timetable (`<file>`: each train's stops with their
# arrival and departure and whether it stops), not a TDX `_times` file.
# The Alishan Forest Railway's: TDX's and the forestry agency's, as the
# website's `afr_schedule_dense.json` gathered them (its `source_notes`).
AFR_SCHEDULE = {"afr": "afr-schedule.json"}
# Decision 1149: the stations where a line's trains reverse (a zigzag
# switchback, the Alishan main line's three), called at even by a train
# the timetable has passing them: the game turns a train round only where
# it calls (decision 63). Each such stop is `REVERSE_STOP` seconds either
# side of the second the timetable passes it.
REVERSING_AT = {"afr:AFR_ALISHAN": ("第一分道", "第二分道", "神木")}
REVERSE_STOP = 30
# The metros' systems: their trains a day has no more runs for leave for
# where they stand overnight as soon as they are in (`balanced`'s
# `prompt="spare"`), not after the last train out, as their evening
# brings trains in faster than it sends them out.
METROS = {"trtc", "tymc", "krtc", "tmrt", "sanying"}


# Decision 2416: the trains a line has and where they stand overnight, by
# station, where its timetable's own count is not what it is bought with
# (the Hanwa Line's and the Haruka's on shared track, a train more each
# than their runs need at the least, `tools/kansai-map/extract_kansai_runs.py`).
OVERNIGHT_AT = {}


def composed_names(network, line_id):
    """The stations of `line_id` in `network` (`<system>.json`), or of the
    lines `COMPOSED` makes it of, joined where each begins."""
    lines = {l["id"]: l for l in network["lines"]}
    names = []
    for part in COMPOSED.get(line_id, (line_id,)):
        stations = [s["name"] for s in lines[part]["stations"]]
        if names:
            if stations[0] != names[-1]:
                raise SystemExit(f"{line_id}: {part} does not begin where the line before ends")
            stations = stations[1:]
        names += stations
    return names


def scheduled_trains(path, names, reversing):
    """Decision 1149: the trains of a whole timetable (`AFR_SCHEDULE`) that
    run on the line of stations `names` and call at two or more of them,
    each cut to its stops on the line, every weekday's. A station in
    `reversing` a train passes becomes a call (`REVERSE_STOP`)."""
    timetable = json.load(open(path, encoding="utf-8"))
    out, days = [], {}
    for train in timetable["trains"]:
        stops = [dict(s) for s in train["stops"] if s["name"] in names]
        if sum(1 for s in stops if s["stop"]) < 2:
            continue
        for stop in stops[1:-1]:
            if not stop["stop"] and stop["name"] in reversing:
                stop["stop"] = True
                stop["arrSec"] -= REVERSE_STOP
                stop["depSec"] += REVERSE_STOP
        days[len(out)] = set(range(7))
        out.append({"train": train["train"], "typeName": train["typeName"], "stops": stops})
    return out, days


def branch_tool():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "extract_branch_runs.py")
    spec = importlib.util.spec_from_file_location("extract_branch_runs", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def trains(timetable, names, kind="輕軌", passing=False):
    """The trips of every weekday's set as the branch tool reads TRA's
    trains: each call's arrival and departure, and the weekdays it runs.
    With `passing` (decision 605, `PASSING_LINES`) a station an express
    trip skips (kind `2` in the set's `kinds`, 直達車) is one it passes
    (`"stop": False`, arriving and leaving at the second it passes), not a
    call; a stopping trip's gap (two of the weekday's) is still called at.
    A trip with `stands` (decision 2416: by set, the trip's number, a
    station's index and seconds) stands that long at that station, not
    `DWELL`: aside for a faster train."""
    by_calls = collections.OrderedDict()
    for set_name in dict.fromkeys(timetable["days"]):
        days = {day for day, name in enumerate(timetable["days"]) if name == set_name}
        kinds = timetable.get("kinds", {}).get(set_name, "") if passing else ""
        stands = {(number, index): seconds for number, index, seconds in timetable.get("stands", {}).get(set_name, ())}
        for number, trip in enumerate(timetable["sets"][set_name]):
            express = kinds[number:number + 1] == "2"
            calls = [(trip[i], trip[i + 1]) for i in range(0, len(trip), 2)]
            step = 1 if calls[-1][0] > calls[0][0] else -1
            filled = []
            for (a, at), (b, bt) in zip(calls, calls[1:]):
                filled.append((a, at))
                gap = list(range(a + step, b, step))
                for k, index in enumerate(gap, 1):
                    filled.append((index, at + (bt - at) * k // (len(gap) + 1), express))
            filled.append(calls[-1])
            filled = [(c[0], c[1], len(c) == 3 and c[2], stands.get((number, c[0]), DWELL)) for c in filled]
            key = tuple(filled)
            if key in by_calls:
                by_calls[key] |= days
            else:
                by_calls[key] = set(days)
    out, days = [], {}
    for number, (calls, running) in enumerate(by_calls.items()):
        stops = []
        for position, (index, second, passes, dwell) in enumerate(calls):
            last = position == len(calls) - 1
            first = position == 0
            arrives = second if last or first or passes else second - dwell
            stops.append({"name": names[index], "arrSec": arrives, "depSec": second, "stop": not passes})
        out.append({"train": str(number + 1), "typeName": kind, "stops": stops})
        days[number] = running
    return out, days


def ring_line(timetable, names, home_name=None, train_type="輕軌"):
    """Decision 535 (continued, KLRT): a ring's runs, each with its way
    round (`inner` along the stations' order), where its trains stand at
    midnight and each station's tracks; or why it does not fit. A trip
    must call at every station it passes, one step round at a time, and
    go no further than once round."""
    n = len(names)
    by_calls = collections.OrderedDict()
    for set_name in dict.fromkeys(timetable["days"]):
        days = {day for day, name in enumerate(timetable["days"]) if name == set_name}
        for trip in timetable["sets"][set_name]:
            calls = tuple((trip[i], trip[i + 1]) for i in range(0, len(trip), 2))
            by_calls.setdefault(calls, set()).update(days)
    runs = []
    home_idx = names.index(home_name) if home_name else 0
    home = names[home_idx]
    for number, (calls, running) in enumerate(by_calls.items()):
        if len(calls) < 2 or len(calls) > n + 1:
            return None, f"trip {number + 1} calls at {len(calls)} stations"
        step = (calls[1][0] - calls[0][0]) % n
        if step not in (1, n - 1) or any((b - a) % n != step for (a, _), (b, _) in zip(calls, calls[1:])):
            return None, f"trip {number + 1} does not call at every station it passes"
        if any(bt < at for (_, at), (_, bt) in zip(calls, calls[1:])):
            return None, f"trip {number + 1}'s times go back"
        out = []
        for position, (index, second) in enumerate(calls):
            ends = position in (0, len(calls) - 1)
            out.append([names[index], second if ends else second - DWELL, second])
        runs.append({
            "train": str(number + 1), "type": train_type, "way": "inner" if step == 1 else "outer",
            "calls": out, "days": sorted(running),
        })
    # The game sends a ring's trains out of its depot only to Lizihnei,
    # beside it: a train sent to a station round the ring stands there
    # facing whichever way it came and blocks the track for the trip the
    # other way (decision 535, continued, KLRT). So a trip starting round
    # the ring (the morning's first, at 06:30 at fourteen stations at once)
    # starts at Lizihnei instead, as far before as the same way's first
    # lap of those days takes to reach its first station, calling at each
    # station on the way: the trains the real line runs out empty run in
    # service. Its own calls are kept as they were.
    extended = 0
    for run in runs:
        if run["calls"][0][0] == home:
            continue
        laps = [r for r in runs if r["way"] == run["way"] and len(r["calls"]) == n + 1 and r["calls"][0][0] == home
                and set(r["days"]) & set(run["days"])]
        if not laps:
            return None, f"trip {run['train']} starts round the ring with no lap of its days to time the way out from Lizihnei"
        lap = min(laps, key=lambda r: r["calls"][0][2])
        k = [c[0] for c in lap["calls"]].index(run["calls"][0][0])
        leaves = run["calls"][0][2]
        shift = leaves - lap["calls"][k][2]
        before = [[name, arrival + shift, departure + shift] for name, arrival, departure in lap["calls"][:k]]
        before[0][1] = before[0][2]
        first = run["calls"][0]
        run["calls"] = before + [[first[0], lap["calls"][k][1] + shift, first[2]]] + run["calls"][1:]
        extended += 1
    if extended:
        print(f"  {extended} trips starting round the ring start at {home} instead", file=sys.stderr)
    # The trainsets each weekday needs: a trip leaving Lizihnei takes the
    # train that came round to it the same way, at least DWELL before;
    # any other comes out of the depot.
    most = 0
    for day in range(7):
        today = sorted((r for r in runs if day in r["days"]), key=lambda r: (r["calls"][0][2], int(r["train"])))
        waiting = collections.defaultdict(list)
        out_of_depot = 0
        for run in today:
            origin, leaves = run["calls"][0][0], run["calls"][0][2]
            ready = [t for t in waiting[run["way"]] if t + DWELL <= leaves] if origin == home else []
            if ready:
                waiting[run["way"]].remove(min(ready))
            else:
                out_of_depot += 1
            if run["calls"][-1][0] == home:
                waiting[run["way"]].append(run["calls"][-1][1])
        most = max(most, out_of_depot)
    # The game picks a train for a trip at a station as it comes, not by
    # the way it faces, so a station where trips start both ways round
    # sends trains round the wrong way (a whole lap to the trip's second
    # stop) as soon as one runs late. Inner trips start and end at
    # Lizihnei; outer trips start and end at the next stop that way, the
    # Light Rail Depot station, where the depot's track joins the ring
    # too: each leaves without its call at Lizihnei and runs on past it to
    # that station, as long after as its own first leg took. At Lizihnei
    # an outer train then goes straight on, leaving as it arrives rather
    # than at the real departure the next train round makes.
    depot_stop = names[(home_idx - 1) % n]
    turned = 0
    for run in runs:
        if run["way"] != "outer":
            continue
        calls = run["calls"]
        if calls[0][0] == home and calls[1][0] == depot_stop:
            leg = calls[1][1] - calls[0][2]
            calls = [[depot_stop, calls[1][2], calls[1][2]]] + calls[2:]
        else:
            leg = next(r["calls"][1][1] - r["calls"][0][2] for r in runs if r["way"] == "outer" and r["calls"][0][0] == home)
        if calls[-1][0] == home:
            arrives = calls[-1][1]
            calls[-1] = [home, arrives, arrives + DWELL]
            calls.append([depot_stop, arrives + DWELL + leg, arrives + DWELL + leg])
        run["calls"] = calls
        turned += 1
    if turned:
        print(f"  {turned} outer trips start and end at {depot_stop}", file=sys.stderr)
    return {"stops": names, "loop": True, "overnight": {home: most}, "tracks": {s: 2 for s in names}, "runs": runs}, None


def parked(tool, found, days, stops, line, prompt=True, max_end={}, depot=False, at=None):
    """`line` with the trains an end station has no track for overnight
    standing instead at the stations next to it, one at each, a
    positioning run bringing each to the end for its first run and taking
    it back after the day's last (Danhai's Kanding stables nine of the
    Green Mountain Line's thirteen at its depot); or why no such layout
    fits. With `at` (decision 2416, `OVERNIGHT_AT`) they stand there."""
    ends = (stops[0], stops[-1])
    start = collections.Counter(at or line["overnight"])
    if at is None and all(start[end] <= min(END_TRACKS, max_end.get(end, END_TRACKS)) for end in ends):
        if all(line["tracks"][end] <= END_TRACKS for end in ends):
            return line, None
        return None, f"an end station needs {max(line['tracks'][e] for e in ends)} tracks"
    for end in () if at else ends:
        inner = stops[1:-1] if end == stops[0] else stops[-2:0:-1]
        limit = min(END_TRACKS - 1, max_end.get(end, END_TRACKS - 1))
        while start[end] > limit:
            free = next((s for s in inner if start[s] == 0), None)
            if free is None:
                return None, f"{end}: {start[end]} trains overnight and no station beside it free"
            start[end] -= 1
            start[free] += 1
    line, problem = tool.line_runs({"trains": found}, days, stops, start=start, prompt=prompt)
    if problem:
        return None, problem
    if depot:
        # Decision 1427 (`DEPOT_BESIDE`): the ends as the game stands
        # trains there, its depot holding those the stations between do
        # overnight; at least the trains an end holds overnight.
        real = [r for r in line["runs"] if not r.get("positioning")]
        counted = depot_tracks(tool, real, line["overnight"], stops, tuple(s for s in line["overnight"] if s not in ends))
        for end in ends:
            line["tracks"][end] = max(counted[end], line["overnight"].get(end, 0))
        # Decision 2416: and where runs begin between the ends, off the depot.
        for name in {r["calls"][0][0] for r in real if at} - set(ends):
            line["tracks"][name] = min(line["tracks"][name], max(2, counted[name]))
    worst = {s: n for s, n in line["tracks"].items() if n > (END_TRACKS if s in ends else 3)}
    if worst:
        return None, f"stations need more tracks than the game lays: {worst}"
    return line, None


def stabled(tool, found, days, stops, station, most=60):
    """Decision 1041: the line's runs with every train standing overnight
    at `station` (``STABLED_AT``), as few as run its days, each brought
    to its first run of the day and back after its last by positioning
    runs; or why none fits."""
    problem = f"no day runs with {most} trains at {station}"
    for count in range(1, most + 1):
        line, problem = tool.line_runs({"trains": found}, days, stops, start={station: count}, prompt=True)
        if not problem:
            return line, None
    return None, problem


def sent_back_early(tool, runs, end, to=None):
    """KAGOSHIMA-REALISTIC: `runs` with the positioning runs that take the
    trains `end` gathers away from it each day moved earlier: each sets off
    the moment a train is in and turned round there (`ready_after`) that
    none of the day's later runs from `end` needs, the earliest such first,
    for where the earliest of them went. Played as `play` does, one train
    serves any run, so the count of trains standing at `end` decides: one
    leaves at the first arrival from which the count, one less, stays at
    zero or more for the rest of the day. Route 1's 8 to 11 such trams
    stood at Kagoshima-ekimae's three tracks from 08:00 to 22:40, and
    under the realistic rules the trams coming in queued behind them each
    evening.

    KAGOSHIMA-REALISTIC-2: with `to`, each goes there (the depot) rather
    than where those runs went; the caller then drops the empty runs that
    took it on from there to `to` and now find no train."""
    def leaving_end(run):
        return run.get("positioning") and run["calls"][0][0] == end

    kept = [r for r in runs if not leaving_end(r)]
    moved = {}
    for day in range(7):
        going = sorted((r["calls"][0][2], r["calls"][-1][0]) for r in runs if leaving_end(r) and day in r["days"])
        if not going:
            continue
        events = []
        for run in tool.day_of(kept, day):
            if run["calls"][-1][0] == end:
                events.append((tool.ready_after(run), 0, 1))
            if run["calls"][0][0] == end:
                events.append((run["calls"][0][2], 1, -1))
        events.sort()
        standing, levels = 0, []
        for _, _, change in events:
            standing += change
            levels.append(standing)
        leaving = []
        for index, (when, _, change) in enumerate(events):
            if len(leaving) == len(going):
                break
            if change > 0 and min(levels[index:]) >= 1:
                levels[index:] = [level - 1 for level in levels[index:]]
                leaving.append(when)
        if len(leaving) != len(going):
            return None, f"weekday {day}: {len(going)} trains to take from {end}, {len(leaving)} free"
        for when, (_, destination) in zip(leaving, going):
            calls = tool.stretch(kept, end, to or destination, when)
            key = json.dumps(calls)
            if key not in moved:
                moved[key] = {"train": "回送", "type": "回送", "calls": calls, "days": [], "positioning": True}
            moved[key]["days"].append(day)
    return kept + sorted(moved.values(), key=lambda r: r["calls"][0][2]), None


def depot_tracks(tool, found, start, stops, depots):
    """Decision 489: the most trainsets standing at each station at once
    on any weekday of a line bought with a depot beside its end station
    in `depots`, played from `start` as `tool.tracks` does but with the
    trains standing at those ends overnight in their depots, and each train counted at
    a station only from `LOOKAHEAD` before its next run there (till then
    the game keeps it in the depot); one with no further run there that
    day goes to the depot at once. The positioning runs taking the other
    end's trains back there for the night are kept, as the game keeps
    them."""
    most = collections.Counter()
    for day in range(7):
        idle = collections.defaultdict(list)
        for station, count in start.items():
            if station not in depots:
                idle[station] += [(0, 0)] * count
        spans = collections.defaultdict(list)
        for run in tool.day_of(found, day):
            origin, leaves = run["calls"][0][0], run["calls"][0][2]
            # Each as (when it can turn round from, when it came in): with
            # decision 898's later arrivals a train is ready later than it
            # came in, and stands on its track from when it came.
            ready = [t for t in idle[origin] if t[0] + tool.TURNAROUND <= leaves or t[0] == 0]
            if ready:
                taken = min(ready)
                idle[origin].remove(taken)
                came = taken[1]
            else:
                came = leaves  # out of the depot, as it leaves
            spans[origin].append((max(came, leaves - LOOKAHEAD), leaves))
            for name, arrival, departure in run["calls"][1:-1]:
                spans[name].append((arrival, departure))
            idle[run["calls"][-1][0]].append((tool.ready_after(run) - tool.TURNAROUND, run["calls"][-1][1]))
        for station, times in spans.items():
            standing = peak = 0
            for _, leaving in sorted([(a, 0) for a, _ in times] + [(b, 1) for _, b in times]):
                standing += -1 if leaving else 1
                peak = max(peak, standing)
            most[station] = max(most[station], peak)
    return {s: max(1, most[s]) for s in stops}


# Decision 975: the least tracks a line's station is laid with, by the
# line's game id and the station's name, where the timetable stands fewer
# trains there at once than its trains need (set by
# `tools/fukuoka-map/extract_fukuoka_runs.py` for the Kyushu Shinkansen).
TRACKS_AT_LEAST = {}

# Decision 712: `extract_branch_runs.OUT_BEFORE_FIRST`, set by
# `tools/hk-map/extract_hk_runs.py` for the MTR's lines.
OUT_BEFORE_FIRST = False


def circular_pull_outs(runs):
    """Decision 1640: as in decision 1158, work the morning starts a
    stop at a time. Without blocks an empty train needs the whole route
    clear at once. With blocks the next wave needs trains at Shisizhang
    while those from the far end are still standing at Dapinglin.
    Leave the published trips and the night moves alone.
    """
    count = 0
    for run in runs:
        calls = run["calls"]
        if not run.get("positioning") or calls[0][0] != "大坪林" or calls[0][1] >= 7 * 3600:
            continue
        if calls[-1][0] in ("幸福", "新埔民生", "板橋", "橋和"):
            # The depot joins the line before Shisizhang.
            calls.pop(0)
            calls[0][1] = calls[0][2]
        elif calls[-1][0] != "十四張":
            continue
        count += 1
        del run["positioning"]
        run.update(train=f"出庫{count}", type="捷運")
    return count


def main(folder, out):
    tool = branch_tool()
    tool.OUT_BEFORE_FIRST = OUT_BEFORE_FIRST
    result = {
        "source": "The light rails' station timetables, Ministry of Transportation and Communications TDX "
                  "(fetched 2026-07-16), via the app's <system>_times.json",
        "licence": "Open Government Data License, version 1",
        "lines": [],
    }
    for system, line_id, after_station, after in LINES:
        network = json.load(open(os.path.join(folder, f"{system}.json"), encoding="utf-8"))
        names = composed_names(network, line_id)
        metro = system in METROS
        game_id = f"{system}:{line_id}"
        if system in AFR_SCHEDULE:
            found, days = scheduled_trains(os.path.join(folder, AFR_SCHEDULE[system]), names, REVERSING_AT.get(game_id, ()))
            timetable = None
        else:
            timetable = json.load(open(os.path.join(folder, f"{system}_times.json"), encoding="utf-8"))["lines"][line_id]
        if game_id in RINGS:
            home_name = RING_HOME.get(game_id)
            line, problem = ring_line(timetable, names, home_name=home_name, train_type="捷運" if metro else "輕軌")
            if problem:
                print(f"{game_id}: left out: {problem}")
                continue
            ways = collections.Counter(r["way"] for r in line["runs"])
            home_label = home_name or names[0]
            print(f"{game_id}: a ring of {len(names)} stations from {home_label}, {len(line['runs'])} trips "
                  f"({ways['inner']} inner, {ways['outer']} outer), {line['overnight'][home_label]} trainsets, all in the depot overnight")
            result["lines"].append({"id": game_id, "network": line_id, **line})
            continue
        if timetable is not None:
            found, days = trains(timetable, names, "捷運" if metro else "輕軌", passing=f"{system}:{line_id}" in PASSING_LINES)
        passed = {t["train"]: [s["name"] for s in t["stops"] if not s["stop"]] for t in found}
        stops = names[names.index(after_station):] if after_station else names
        label = game_id + (f" after {system}:{after}" if after else "")
        single = game_id in SINGLE_TRACK
        turnaround = tool.TURNAROUND
        if single:
            tool.TURNAROUND = SINGLE_TURNAROUND
        depots = DEPOT_ENDS.get(game_id)
        # Decision 898: a line with a depot counts its trains by the game's
        # dwell, and with time to make a delay good.
        if (COUNT_GAME_DWELL and (depots or game_id in MID_DEPOTS or game_id in STABLED_AT)) or game_id in GAME_DWELL_LINES:
            tool.LATE_PER_CALL = 0 if game_id in GAME_DWELL_IN_TIMES else max(0, GAME_DWELL - DWELL)
            tool.RECOVERY = LINE_RECOVERY.get(game_id, RECOVERY)
        stable = STABLED_AT.get(game_id)
        if stable:
            # Decision 1041: every train comes from the one station it
            # stands at overnight, so none leaves early for a station
            # between (decision 712's `OUT_BEFORE_FIRST`, kept for the
            # other lines).
            tool.OUT_BEFORE_FIRST = False
            line, problem = stabled(tool, found, days, stops, stable)
            tool.OUT_BEFORE_FIRST = OUT_BEFORE_FIRST
            for end in BACK_EARLY.get(game_id, ()):
                end, to = end if isinstance(end, tuple) else (end, None)
                if problem or end not in (stops[0], stops[-1]):
                    continue
                line["runs"], problem = sent_back_early(tool, line["runs"], end, to)
                for day in range(7):
                    if problem:
                        break
                    idle, stuck = tool.play(line["runs"], day, collections.Counter(line["overnight"]))
                    while to and stuck and stuck["train"] == "回送" and stuck["calls"][-1][0] == to:
                        # The train it took on to `to` went there straight.
                        stuck["days"] = [d for d in stuck["days"] if d != day]
                        if not stuck["days"]:
                            line["runs"].remove(stuck)
                        idle, stuck = tool.play(line["runs"], day, collections.Counter(line["overnight"]))
                    if stuck:
                        problem = f"weekday {day}: no train for {stuck['train']} once taken back early"
                    elif collections.Counter({s: len(t) for s, t in idle.items() if t}) != collections.Counter(line["overnight"]):
                        problem = f"weekday {day}: the trains do not end where they start once taken back early"
        else:
            line, problem = tool.line_runs({"trains": found}, days, stops)
        tool.TURNAROUND = turnaround
        if single and not problem:
            if sum(line["overnight"].values()) != 1 or any(n != 1 for n in line["tracks"].values()):
                problem = f"a single track needs one train and one track a station: {line['overnight']}, {line['tracks']}"
        elif depots and not problem:
            line["tracks"] = depot_tracks(tool, line["runs"], line["overnight"], stops, depots)
            ends = (stops[0], stops[-1])
            # Decision 535 (PR W): an end with a depot beyond it is laid
            # with no more tracks than the game lays there (a metro's
            # `END_TRACKS`, its platforms longer than a light rail's); the
            # game sends the trains it cannot hold into the depot
            # (decisions 221 and 297).
            most = END_TRACKS if metro else DEPOT_END_TRACKS
            for end in ends:
                if end in depots:
                    line["tracks"][end] = min(line["tracks"][end], most)
            at_least = TRACKS_AT_LEAST.get(game_id, {})
            worst = {s: n for s, n in line["tracks"].items() if n > max(most if s in ends else 3, at_least.get(s, 0))}
            if worst:
                problem = f"stations need more tracks than the game lays, with the depot: {worst}"
        elif stable and not problem:
            ends = (stops[0], stops[-1])
            # Counted without the positioning runs, which the game does
            # not run: bought with the depot, its own empty runs take the
            # trains in and out (decision 479), so a train with no further
            # run at a station goes in at once rather than waiting there
            # for a run to the depot.
            real = [r for r in line["runs"] if not r.get("positioning")]
            line["tracks"] = depot_tracks(tool, real, line["overnight"], stops, (stable,))
            capped = {}
            for station, count in line["tracks"].items():
                most = STABLED_END_TRACKS if station in ends else BETWEEN_TRACKS
                # A station between the ends with the depot beside it has
                # only the line's two tracks: the trains the timetable
                # stands there wait in the depot, and a loop there would
                # take the line its wye needs (Kōtsūkyoku-mae's).
                if station == stable and station not in ends:
                    most = 2
                if count > most:
                    capped[station] = count
                    line["tracks"][station] = most
            if capped:
                print(f"{label}: laid with fewer tracks than the timetable would stand at once: {capped}")
        elif game_id in MID_DEPOTS and not problem:
            ends = (stops[0], stops[-1])
            between = tuple(s for s in line["overnight"] if s not in ends)
            line["tracks"] = depot_tracks(tool, line["runs"], line["overnight"], stops, between)
            capped = {}
            for station, count in line["tracks"].items():
                most = END_TRACKS if station in ends else BETWEEN_TRACKS
                if count > most:
                    capped[station] = count
                    line["tracks"][station] = most
            too_many = {s: n for s in ends for n in [line["overnight"].get(s, 0)] if n > END_TRACKS}
            if too_many:
                problem = f"an end stands more trains overnight than its tracks: {too_many}"
            elif capped:
                print(f"{label}: laid with fewer tracks than the timetable would stand at once: {capped}")
        elif not problem:
            line, problem = parked(tool, found, days, stops, line, "spare" if metro else True, max_end=MAX_END_OVERNIGHT.get(game_id, {}),
                                   depot=game_id in DEPOT_BESIDE, at=OVERNIGHT_AT.get(game_id))
        tool.LATE_PER_CALL, tool.RECOVERY = 0, {}
        if problem:
            print(f"{label}: left out: {problem}")
            continue
        # Decision 975: a station laid with more tracks than the timetable
        # stands trains at once (`TRACKS_AT_LEAST`).
        for station, count in TRACKS_AT_LEAST.get(game_id, {}).items():
            line["tracks"][station] = max(line["tracks"][station], count)
        # A shuttle of two or more trains between two ends of one track
        # each (Hong Kong's Disneyland Resort and LOHAS Park lines): a
        # train leaving one end takes its way up to the other end's
        # platform, where the other train stands until it leaves for the
        # first end's, so the two wait for each other for ever. Each end
        # has a second track, as the real termini do.
        ends = (stops[0], stops[-1])
        if not single and sum(line["overnight"].values()) > 1 and all(line["tracks"][end] == 1 for end in ends):
            for end in ends:
                line["tracks"][end] = 2
        # The same for a shuttle of two stops whose ends stand as many
        # trains overnight as they have tracks (Hong Kong's East Rail Line
        # to Lok Ma Chau, two trains at each end of two tracks each): the
        # first trains leaving the two ends at once each wait for a
        # platform at the other end, which the other end's trains fill.
        # Each end has one track more (Chien, 2026-11-14: 列車停在上水不動).
        elif not single and len(stops) == 2 and all(0 < line["tracks"][end] <= line["overnight"].get(end, 0) < END_TRACKS for end in ends):
            for end in ends:
                line["tracks"][end] = line["overnight"][end] + 1
        # Decision 605: the stations each run passes, by its train.
        for run in line["runs"]:
            names_passed = [c[0] for c in run["calls"] if c[0] in passed.get(run["train"], ())] if not run.get("positioning") else []
            if names_passed:
                run["passes"] = names_passed
        real = sum(1 for r in line["runs"] if not r.get("positioning"))
        worked = circular_pull_outs(line["runs"]) if game_id == "trtc:Y" else 0
        extra = f"{worked} scheduled pull-outs, " if worked else ""
        print(f"{label}: {stops[0]}–{stops[-1]}, {real} real trips, {extra}{len(line['runs']) - real - worked} positioning runs, "
              f"{sum(line['overnight'].values())} trainsets, overnight {line['overnight']}, "
              f"tracks {{{', '.join(f'{k} {v}' for k, v in line['tracks'].items() if v > 1)}}}")
        entry = {"id": game_id, "network": line_id}
        if after:
            entry["after"] = f"{system}:{after}"
        result["lines"].append({**entry, **line})
    # One run a line, as the branch lines' file.
    parts = []
    for line in result["lines"]:
        head = json.dumps({k: v for k, v in line.items() if k != "runs"}, ensure_ascii=False, separators=(",", ":"))
        body = ",\n".join(json.dumps(run, ensure_ascii=False, separators=(",", ":")) for run in line["runs"])
        parts.append(head[:-1] + ',"runs":[\n' + body + "\n]}")
    head = json.dumps({k: v for k, v in result.items() if k != "lines"}, ensure_ascii=False, separators=(",", ":"))
    text = head[:-1] + ',"lines":[\n' + ",\n".join(parts) + "\n]}\n"
    json.loads(text)
    open(out, "w", encoding="utf-8").write(text)
    print(f"{out}: {len(text.encode())} bytes")


if __name__ == "__main__":
    main(*sys.argv[1:])
