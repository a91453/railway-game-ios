#!/usr/bin/env python3
"""The Kansai map pack's railway files (decision 1262), from `staged/`
(decision 1257): the systems' lines side by side in one folder, each
line's day of trips, the runs the game buys a line with, and the pack's
`pack.json`.

    python3 -I tools/kansai-map/extract_kansai_runs.py RailwayGameApp/Resources/MapPacks/kansai
    python3 -I tools/kansai-map/extract_kansai_runs.py --quad-daytime

The second command only builds the standalone JR-A candidate beside this
script. It accepts no pack path and never invokes the metro extractor.

It is `tools/fukuoka-map/extract_fukuoka_runs.py` for Kansai, with the
steps Kyushu's lines take one tool each for (`build_kyushu_shinkansen.py
merge`, each line's `times`) in one place, because `staged/` already holds
every system in the pack's format:

1. **The lines side by side** (`merge`): `<system>.json` as staged, and the
   systems' `track_lines.geojson`, `track_stations.geojson`,
   `station_names.json` and `rail_structures.json` joined, in
   `kansai_lines.json`'s order.
2. **Each line's day** (`write_times`): `<system>_times.json`, laid out
   from `SERVICE` below. No operator publishes an open
   timetable, so every trip is this project's, from the headways and stops
   `kansai_lines.json` records with their grades; each file says so.
3. **The runs** (`runs`): `metro_runs.json`, by
   `tools/real-timetables/extract_metro_runs.py` with Kansai's lines, as
   Fukuoka's: where the trains stand overnight, the positioning runs, each
   station's tracks. A line that does not pass is left out and the tool
   prints why.
4. **The manifest** (`write_manifest`): `pack.json`, its first fields from
   `staged/pack_header.json`, then every file the folder (and its parts'
   folders beside it) holds with its size and where it comes from. The
   ground's files are listed when `build_kansai_ground.py` has made them.

The pack uses estimated all-stop trips. ON_SALE determines which lines
receive runs. For a trial pack, --held also includes any held lines.
"""
import importlib.util
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kansai_contracts as kc  # noqa: E402

STAGED = os.path.join(HERE, "staged")
DECISION = 1262
MLIT = "National Land Numerical Information (railway data N02, 2025), MLIT"
OSM, OURS = "OpenStreetMap", "this project"
GSI_RAIL = "GSI optimal vector tiles"

# Weekday peaks, as Fukuoka's (`build_fukuoka_rail.PEAKS`).
PEAKS = [[7 * 3600, 9 * 3600 + 30 * 60], [17 * 3600, 19 * 3600 + 30 * 60]]

# Decision 1693: what a station takes longer in the game than in `staged/`.
# A call there is `extract_metro_runs.DWELL` (25 s) long and the game's
# train stands `extract_metro_runs.GAME_DWELL` (36 s, `ServiceDwell.minimum`):
# `GAME_CALL`, as `build_fukuoka_rail.GAME_CALL` (decision 1157).
GAME_CALL = 11
# And what the game's train takes longer from one station to the next than
# the staged run and the five seconds a staged dwell (30 s) is longer than
# a call, by `<system>:<line>`: measured over a day of the line bought
# alone (`DEPOT_RETURN_TRIPS=legs`, `DepotReturnReportTests`), the legs'
# mean rounded up. The Hanshin Main Line's 32 legs took 9 to 12 s longer
# each (358 s in all: the game's six-car train gathers speed slower than
# `kansai_lines.json`'s 0.85 m/s² estimate); the Osaka Loop Line's 19 took
# the staged times to within a second each (89 s against 95), so it has
# none.
# Decision 1711, the same way on Kansai's own map (`DEPOT_RETURN_MAP=kansai`),
# the slower way's median of each leg: JR Kyoto–Kobe's 32 legs want 10 to
# 20 s more each with the call (386 s in all, a mean of 12.1: 13), the
# Keihan Main Line's 41 from 2 s fewer to 18 more (616 s, 15.0: 16), the
# Nankai Main Line's 40 from 2 s fewer to 21 more (656 s, 16.4: 17).
# Decision 1723, the same way with the lines they are sold with, measured
# and not taken (`SERVICE`'s note): the Hanshin Namba Line's 10 legs want
# 15 to 27 s more each (176 s, 17.6: 18), the Kintetsu Namba and Nara
# Line's 23 from 12 s fewer to 18 more (317 s, 13.8: 14).
GAME_RUN = {"hanshin:HS": 6, "jrwest:A": 2, "keihan:KH": 5, "nankai:NK": 6}

# Each line's day, by `<system>:<line>`. Every number is this project's
# estimate unless its note names `kansai_lines.json`'s grade.
#
# - `first`, `last`: the first and last trains from each end, seconds of
#   the day. `kansai_lines.json` has no operator's first or last train for
#   any of the five from the ends the game lays (its `gaps`), so: the
#   Shinkansen 6:00 to 23:30 (trains may not run from midnight to 6:00),
#   the others 5:00 to 24:00.
# - `peak`, `offpeak`: seconds between trains.
# - `kinds`: for a line whose trains do not all run its whole way, each
#   kind's name, the stations it runs between and how many of them an
#   hour; a slot of the line's headway goes to the kind furthest behind
#   its share.
# - `game` (decision 1693): the seconds a station takes longer in the game
#   than `staged/` gives it, added to every time between two stations, so
#   the line's times are the ones the game's own train keeps: `GAME_CALL`
#   for its longer call, and what its train takes longer to run from one
#   station to the next (measured, `GAME_RUN`'s note). A line without it
#   keeps the staged times.
# - `lap` (decision 1693, a ring's): the seconds of a lap, its times
#   between stations lengthened evenly to make it (`ring_hops`). What is
#   left of the headway times the sets a way round (the Osaka Loop Line's
#   nine by five minutes, 2,700 s) is how long a train come round stands
#   where it began before its next lap.
# - `early` (decision 1693): until which second of the day the trains
#   leave further apart, and how far; `first` to there by that, then by
#   `peak` and `offpeak`.
# - `back` (decision 1693): how many seconds after the trains from the
#   line's first station those toward it leave its last. Where both ends
#   send a train off at the same second, a train come in has until the
#   next one leaves less the time the line takes, the same at both ends,
#   and the game turns a train round in two minutes at the least (its
#   call, the whole minute it is sent on a run at, its call again).
# - `skip` (decision 1723): seconds of the day at which the line's first
#   station sends no train, though the headway has one. The trains toward
#   it are not thinned.
SERVICE = {
    # Eight an hour all day (`kansai_lines.json`: an estimate, no source
    # counts the hour west of Shin-Osaka).
    # Decision 1723: the trains toward Shin-Kobe leave Shin-Osaka seven
    # and a half minutes after those from it (`back`), and Shin-Kobe's
    # first two trains of the day, 06:00 and 06:07:30, are not run
    # (`skip`): its first is the 06:15. Bought with the Tokaido
    # Shinkansen, the hourly through train takes this line's :15 from
    # Shin-Kobe and :30 from Shin-Osaka (`ShinkansenThroughRuns`): with
    # both ends' trains off together those two were one set's runs one
    # after the other, the set stood eleven minutes at Shin-Kobe each hour
    # with nothing to run, was sent 30 km empty to Shin-Osaka's sidings to
    # clear the platform and back again, and Shin-Osaka was a train short
    # all day (every other run five to fifteen minutes late, 123 of 246).
    # What decides the day is its dawn. The line's sidings are at
    # Shin-Osaka, so each train Shin-Kobe sends before the first one from
    # Shin-Osaka is there (06:19) is a set brought 30 km. With `back`
    # alone (the first form of decision 1723) none was late bought with
    # the Tokaido, but bought after it on its own Shin-Osaka deadlocked
    # seven minutes from 06:18 every morning: the 06:00 from Shin-Kobe
    # held the 06:07:30 at Shin-Osaka's platform, and the 06:07:30 from
    # Shin-Kobe was sent up the other track into that platform. Without
    # the 06:07:30 from Shin-Kobe alone that order runs, but the line on
    # its own has three runs late at dawn and bought with the Tokaido one.
    # Without both, Shin-Osaka's 06:07:30 and 06:15 are away before any
    # train comes in: no order deadlocks and none of the line's runs is
    # late (decision 1723 §1's table of the settings measured). One set
    # stands at Shin-Kobe overnight and three at Shin-Osaka (two and two
    # before; two empty runs after the last trains bring them over), both
    # keep their three tracks (`TRACKS_AT_LEAST`), and the day has 280
    # runs: Shin-Kobe's 06:15 to 23:30, Shin-Osaka's 06:07:30 to 23:37:30.
    "sanyoshinkansen:SYK": {"first": 6 * 3600, "last": 23 * 3600 + 30 * 60, "peak": 450, "offpeak": 450,
                            "back": 450, "skip": [6 * 3600, 6 * 3600 + 450]},
    # 11 an hour all day, the count at midday (grade single): every 327 s.
    # The Hikari and Kodama, four an hour, run to Maibara; the Nozomi,
    # the other seven, turn at Kyoto. Not the peak's 17 an hour (every
    # 212 s): turning them needs Kyoto's real four tracks, and the game
    # lays a station between a line's ends three until the line has a
    # table of its real stations' tracks (decision 1262's next steps).
    "tokaidoshinkansen:TK": {"first": 6 * 3600, "last": 23 * 3600 + 30 * 60, "peak": 327, "offpeak": 327,
                             "kinds": [{"name": "Nozomi", "between": ("新大阪", "京都"), "share": None},
                                       {"name": "Hikari, Kodama", "between": ("新大阪", "米原"), "share": 900}]},
    # The Local's eight an hour by day (grade single); its own peak is a
    # gap, so the day's stands all day.
    # Decision 1711: its times hold the game's station. With the staged
    # times every trip came in some twenty minutes late and from 08:00
    # every run left five to thirty minutes late; with these none does,
    # and the line takes 26 sets (24).
    "jrwest:A": {"first": 5 * 3600, "last": 24 * 3600, "peak": 450, "offpeak": 450,
                 "game": GAME_CALL + GAME_RUN["jrwest:A"]},
    # 16 an hour in the morning and 12 by day, counted at Osaka on the
    # operator's station timetable (grade official). Decision 1300: laps
    # start and end at Osakajokoen (inner) and Morinomiya (outer), either
    # side of Morinomiya Depot's wye.
    # Decision 1693: 12 an hour in the peaks too, and 8 until six. A ring's
    # peak takes more sets round it, and the game does not take them in
    # again after it: a train come round is sent out on any lap due within
    # five minutes (`LineRun.earliestDispatch`), and with a lap every five
    # minutes that is always, so the morning's twelve sets a way stayed on
    # the ring behind one another all day, a quarter of an hour behind
    # their times by noon (344 of 498 laps came in over five minutes late).
    # Laps ending short for the depot (Tamatsukuri, Kyobashi) took them in,
    # but only at the right second: the game sends trains off on the whole
    # minute, both ways' trains go in over one track, and the inner way's
    # cross the outer way's line to reach it (measured: no lap late with
    # the two ways 60 or 75 s apart, 11 of 498 with 67). So one headway
    # from six, nine sets a way all day. Before six the trains come out of
    # the depot one after another over one platform a way, six or seven
    # minutes each, so the first laps are seven and a half minutes apart.
    # A lap is 2,550 s: the game's own 2,460 (`ring_hops`) and a second or
    # so to spare at each station; the train then stands two and a half
    # minutes where it began, long enough to be sent on its lap in time and
    # to be counted there for it when it runs a minute or two late (with a
    # minute, the game took a tenth set a way out of the depot for a late
    # one, and all day each lap waited three minutes for the platform).
    "jrwest:O": {"first": 5 * 3600, "last": 24 * 3600, "peak": 300, "offpeak": 300, "home": "大阪城公園",
                 "early": (6 * 3600, 450), "game": GAME_CALL, "lap": 2550},
    # Decision 1303: JR Hanwa Line (4 tph Rapid + 4 tph Local all day across
    # Tennoji–Wakayama, matching JR Kyoto–Kobe's 450 s spacing; peak short
    # workings to Otori/Hineno later).
    "jrwest:R": {"first": 5 * 3600, "last": 23 * 3600 + 45 * 60, "peak": 450, "offpeak": 450},
    # Decision 1303: JR Kansai Airport Line (15-min Kanku Rapid & shuttle).
    "jrwest:S": {"first": 5 * 3600 + 30 * 60, "last": 23 * 3600 + 30 * 60, "peak": 900, "offpeak": 900},
    # Decision 1303: Limited Express Haruka (30-min official daytime headway).
    # Decision 1746: its trains leave Kyoto at :11 and :41 and Kansai
    # Airport at :23 and :53 (`back`), not both at :15 and :45. Past Hineno
    # it runs on the Kansai Airport Line's track to that line's two
    # platforms, whose own train comes in at :10, :25, :40 and :55 and
    # leaves five minutes later. Leaving the airport with that train, a
    # Haruka stood 27 minutes at the other platform and left it three
    # minutes before the next was due in: bought with the Hanwa and Kansai
    # Airport lines, 30 of a day's 34 trains from Kyoto waited at Hineno
    # for the platform and came in 8 or 14 minutes late (the checkup counts
    # departures, so it showed none). Now one comes in at :16 and :46,
    # six minutes after the airport line's train and a minute after it has
    # left, stands six and a half minutes and leaves eight minutes after
    # that train and seven before the next; none waits at Hineno but the
    # day's last (below), and of the day's 69 that one comes in late
    # (decision 1746 §1's table).
    # `game`: its times hold the game's train, which takes 152 s longer
    # over the five legs to the airport than `staged/` (128 s the other
    # way; a staged call's 60 s already holds the game's), so its calls
    # between are on time too and a round trip is 150 minutes, five sets
    # (six). `skip`: no train from Kyoto at 05:11, so its first is the
    # 05:41 (05:45) and the airport's the 05:23; the last are the 22:11
    # and 22:23 (both 22:15). With the same first train both ways three
    # sets begin the day on Kyoto's side and three end it there, and the
    # stations between take a set from beyond them (`facing`): one ran
    # empty from Kyoto to the airport after midnight to come back to
    # Osaka, found both platforms taken and stood on the line till
    # morning, and the first empty run from Hineno was not sent. Begun
    # this way three sets start on the airport's side (the airport,
    # Hineno and Tennoji) and two on Kyoto's (Kyoto and Shin-Osaka), and
    # each night's three empty runs end at a station between.
    # Left as it is: the last train from Kyoto (22:11, due in 23:16)
    # comes in a quarter of an hour late. The set that stands at the
    # airport overnight is in from 22:46 at one platform, the airport
    # line's train comes and goes at the other, and the last Haruka waits
    # at Hineno until that line's last train has left. With no set at the
    # airport overnight (`MAX_END_OVERNIGHT`) three empty runs come in
    # before the first trains instead and the morning deadlocked there
    # (seven minutes, three runs not sent; measured, not taken).
    "jrwest:HRK": {"first": 5 * 3600 + 11 * 60, "last": 22 * 3600 + 11 * 60, "peak": 1800, "offpeak": 1800,
                   "back": 720, "game": 30, "skip": [5 * 3600 + 11 * 60]},
    # Every 4 min 30 s in the morning and 8 min by day (grade single), the
    # whole line's; the short workings between Shin-Osaka and Tennoji,
    # which halve it, are left for later.
    "osakametro:M": {"first": 5 * 3600, "last": 24 * 3600, "peak": 270, "offpeak": 480},
    # The Local's three and the Semi-Express's six an hour by day (grade
    # single), each run as a train calling everywhere; the peak's is a gap.
    "hankyu:HK": {"first": 5 * 3600, "last": 24 * 3600, "peak": 400, "offpeak": 400},
    # Estimated locals. Both Hanshin lines run eight trains per peak
    # hour, Kintetsu ten. By day all three run every ten minutes.
    # Decision 1693: the Main Line's trains toward Osaka-Umeda leave
    # Motomachi five minutes after those from it. The line takes 3,944 s,
    # so with both ends' trains off together one come in found the peak's
    # next train 106 s away, sooner than the game turns a train round: it
    # left a few seconds late each time, and one two or three minutes late
    # (behind a train out of the depot that a stopping train had held) was
    # as late on its way back, 3.2 minutes more than the peak's 7.5 at
    # Motomachi 08:25 where `main` had 2.5. Five minutes apart, a train
    # has 256 s at Osaka-Umeda and 406 s at Motomachi in the peaks (and
    # 556 s at both by day), one more train on the line in the peaks, 19
    # of its 20: 2.5 minutes again (measured with 225, 255 and 300 s, and
    # half the headway of the hour; 300 s had the fewest runs late under
    # the simple rules).
    "hanshin:HS": {"first": 5 * 3600, "last": 24 * 3600, "peak": 450, "offpeak": 600,
                   "game": GAME_CALL + GAME_RUN["hanshin:HS"], "back": 300},
    # Decision 1723: the Namba Line and the Kintetsu line keep the staged
    # times. With the game's station in the Namba Line's (18 s more) its
    # trains from Osaka-Namba no longer reach Amagasaki 46 s behind a Main
    # Line train on the track the two share from Daimotsu, and under the
    # simple rules 2 of its runs left late where 43 had; but it takes
    # eight sets, four of them at Osaka-Namba overnight with the Kintetsu
    # line's four on the station's eight tracks, and the last trains in
    # found no platform (deadlocked from 00:22 until the morning). Seven
    # sets (its trains toward Amagasaki 90 s after those from it) put
    # them 134 s ahead of a Main Line train and 66 runs left late. With
    # 14 s more the Kintetsu line's trains came in on time, and under the
    # simple rules 82 of its 270 runs then left thirteen minutes late in
    # the peaks (26 before): the trains Saidaiji Depot sends Osaka-Namba,
    # 27 km away, are what it waits for (decision 1723's next steps).
    "hanshin:HSN": {"first": 5 * 3600, "last": 24 * 3600, "peak": 450, "offpeak": 600},
    "kintetsu:A": {"first": 5 * 3600, "last": 24 * 3600, "peak": 360, "offpeak": 600},
    # Estimated all-stop equivalents. Nakanoshima combines the two
    # 24-minute local patterns. Both airport services call at all three stops.
    # Decision 1711: the Keihan and Nankai Main Lines' times hold the
    # game's station (32 and 28 sets, 28 and 24 before); their runs left
    # five to eleven minutes late from the second half of each peak.
    "keihan:KH": {"first": 5 * 3600, "last": 24 * 3600, "peak": 360, "offpeak": 450,
                  "game": GAME_CALL + GAME_RUN["keihan:KH"]},
    "keihan:KHN": {"first": 5 * 3600, "last": 24 * 3600, "peak": 450, "offpeak": 720},
    "nankai:NK": {"first": 5 * 3600, "last": 24 * 3600, "peak": 450, "offpeak": 600,
                  "game": GAME_CALL + GAME_RUN["nankai:NK"]},
    "nankai:NKA": {"first": 5 * 3600 + 30 * 60, "last": 23 * 3600 + 30 * 60, "peak": 600, "offpeak": 600},
}

# The lines `metro_runs.json` holds, in `kansai_lines.json`'s order: the
# ones on sale.
RUN_LINES = kc.ON_SALE
# In the pack, with runs only when asked (`--held`), and in
# `tools/kansai-map/held_runs.json` always (`HELD_RUNS`), each with why it is not
# sold yet. Decision 1301: both Shinkansen are now on sale together with
# Shin-Osaka through running and Torikai Depot / Shin-Osaka Sidings, so no
# line of Kansai's first pack is held back.
HELD_BACK = {}
# Where the held lines' runs are written: beside this tool, not in the
# pack, so the game sells none of them.
HELD_RUNS = os.path.join(HERE, "held_runs.json")
ORDER = ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:A", "jrwest:O", "osakametro:M", "hankyu:HK",
         "jrwest:R", "jrwest:S", "jrwest:HRK", "hanshin:HS", "hanshin:HSN", "kintetsu:A",
         "keihan:KH", "keihan:KHN", "nankai:NK", "nankai:NKA"]
LEFT_OUT = {}
# The least tracks a station is laid with, for `extract_metro_runs.py`:
# none asks for more than its timetable stands there (Kyoto's Shinkansen
# station has four in reality and three here, `SERVICE`'s note).
# Decision 1303: Haruka shares Kansai Airport's 2-track JR island with
# jrwest:S (which already leaves 1 overnight set on Track 3/4), so cap
# Haruka's Kansai Airport overnight count at 1 and stage 2 sets at Tennoji/Hineno.
# Decision 1385: Haruka's Kyoto end is its real bay (track 30) and one
# track beside it, not four: one set stands there overnight, and the
# others at the stations between (Shin-Osaka and Osaka too).
MAX_END_OVERNIGHT = {"jrwest:HRK": {"關西機場": 1, "京都": 1}}
# Decision 1427: the lines whose trains are counted by the game's dwell
# (`extract_metro_runs.GAME_DWELL_LINES`): 36 s at each call, not the
# timetable's 25. The Hanshin Main Line's trains turn at Osaka-Umeda and
# Motomachi 3 min 20 s after coming in; 31 calls 11 s longer each leave
# them no turn at all, so its 16 trains ran 82 runs a day late. The game
# buys it with the Amagasaki Depot beside the line, so it is also
# `extract_metro_runs.DEPOT_BESIDE`; the trains not standing at an end
# overnight stand there, one a siding (`RealLineDepot.swift`). The other
# lines' files stay as they are.
GAME_DWELL_LINES = {"hanshin:HS"}
# And the time each end gives a train to make a delay good
# (`extract_metro_runs.LINE_RECOVERY`): with none, 18 trains turned in
# 2 min at each end, and in the peaks every Motomachi departure left 6 to
# 7 min late; five minutes at each end take 20, twelve of them in the
# depot.
# Decision 1693: Motomachi's are 220 s. With the trains toward Osaka-Umeda
# five minutes after the others (`SERVICE`'s `back`), a train stands 406 s
# at Motomachi in the peaks: a turnaround (180 s) and 220 s fit, and the
# line still takes 20 trains. Five minutes would count a 21st the day does
# not need (measured with 19, 20 and 21: the same day under the realistic
# rules, 16, 14 and 12 runs late under the simple ones).
LINE_RECOVERY = {"hanshin:HS": {"大阪梅田": 300, "元町": 220}}
# Decision 1723: both ends of the Sanyo Shinkansen keep their three
# tracks. With the trains toward Shin-Kobe a headway after the others
# and Shin-Kobe's first two not run (`SERVICE`'s `back` and `skip`) the
# timetable stands the sets otherwise than it did, and the tool would lay
# the ends by that: both stay as they were laid, so the line's track is
# `main`'s. (Two tracks at Shin-Osaka is not what deadlocked it bought
# after the Tokaido: it did with two and with three, decision 1723 §1.)
# Decision 1746: the Haruka's stations between keep the two tracks each
# they were laid with. Its new times stand no two trains at once at
# Shin-Osaka, Osaka or Tennoji, which counted alone would lay them one
# track: a change of timetable, not of the line a player has bought.
TRACKS_AT_LEAST = {"sanyoshinkansen:SYK": {"新神戶": 3, "新大阪": 3},
                   "jrwest:HRK": {"新大阪": 2, "大阪": 2, "天王寺": 2}}

TIMES_NOTE = ("No open timetable ({operator} publishes no GTFS and its timetable pages may not be reused): each day's "
              "trips are laid out from headways, first and last trains this project estimated "
              "(tools/kansai-map/kansai_lines.json records each number's source and grade) and the time between "
              "stations worked out from the distance; every trip calls at every station of its way; not the "
              "operator's timetable.")


def read(folder, name):
    with open(os.path.join(folder, name), encoding="utf-8") as f:
        return json.load(f)


def write(folder, name, value):
    with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
        json.dump(value, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")


def sections():
    """`kansai_lines.json`'s sections in order, each with its line."""
    return [(line, section) for line in kc.load("kansai_lines.json")["lines"] for section in line["sections"]]


def systems():
    """The pack's systems: its own first (`kansai_packs.json`'s `system`),
    then the others in `kansai_lines.json`'s order."""
    own = kc.load("kansai_packs.json")["system"]
    found = [own]
    for _, section in sections():
        if section["system"] not in found:
            found.append(section["system"])
    return found


# MARK: - 1. The lines side by side

def merge(pack):
    """The staged systems' files in `pack`: each `<system>.json` as it is,
    and the four files every system shares, joined in
    `kansai_lines.json`'s order."""
    os.makedirs(pack, exist_ok=True)
    order = []
    for _, section in sections():
        if section["system"] not in order:
            order.append(section["system"])
    lines, stations, names, routes, structures = [], [], {}, {}, []
    # One credit for the joined files: the staged ones' own, and after it
    # the sentence `snap_kansai_to_gsi.py` adds to the lines it moved.
    credits = {system: read(os.path.join(STAGED, system), "track_lines.geojson") for system in order}
    source = credits[order[0]]["source"].split(" Centerlines calibrated to ")[0]
    osm = dict(credits[order[0]]["osm"])
    snapshots = {}
    for system, credit in credits.items():
        if not credit["source"].startswith(source):
            sys.exit(f"{system}: inconsistent staged credits")
        info = credit["osm"]
        if any(info[k] != osm[k] for k in ("credit", "license", "method")):
            sys.exit(f"{system}: inconsistent OpenStreetMap credits")
        snapshots[system] = {k: info[k] for k in ("extract", "newestTrackEdit")}
    if any(snapshot != snapshots[order[0]] for snapshot in snapshots.values()):
        del osm["extract"], osm["newestTrackEdit"]
        osm["bySystem"] = snapshots
    # A system can contain both calibrated and unchanged lines.
    moved = {e["lineKey"] for e in kc.load("kansai_sources.json").get("gsi", {}).get("lines", []) if e["applied"]}
    on_gsi = [f["properties"]["name"] for credit in credits.values() for f in credit["features"]
              if f["properties"]["lineKey"] in moved]
    if on_gsi:
        source += " Centerlines calibrated to 国土地理院最適化ベクトルタイル (国土地理院コンテンツ利用規約): " + ", ".join(on_gsi) + "."
    for system in order:
        folder = os.path.join(STAGED, system)
        write(pack, f"{system}.json", read(folder, f"{system}.json"))
        tracks = credits[system]
        lines += [dict(f, properties=dict(f["properties"], sortKey=len(lines) + n)) for n, f in enumerate(tracks["features"])]
        stations += read(folder, "track_stations.geojson")["features"]
        named = read(folder, "station_names.json")
        names.update(named["systems"])
        routes.update(named["routes"])
        structures += read(folder, "rail_structures.json")["structures"]
    write(pack, "track_lines.geojson", {"type": "FeatureCollection", "source": source, "osm": osm, "features": lines})
    write(pack, "track_stations.geojson", {"type": "FeatureCollection", "source": source, "osm": osm, "features": stations})
    write(pack, "station_names.json", {"source": source, "systems": names, "routes": routes})
    write(pack, "rail_structures.json", {
        "_readme": "Where the lines of track_lines.geojson are on viaducts and bridges (bridge) or in tunnels (tunnel), "
                   "one OpenStreetMap way each; the rest is on the ground. Made by tools/kansai-map/build_kansai_lines.py; "
                   "see track_lines.geojson for the lines calibrated to 国土地理院最適化ベクトルタイル "
                   "(tools/kansai-map/snap_kansai_to_gsi.py, 国土地理院コンテンツ利用規約).",
        "source": {"openStreetMap": osm},
        "structures": structures,
    })
    return order


# MARK: - 2. Each line's day

def leaves(service):
    """The seconds of the day a train leaves at, from `first` to `last`,
    `peak` apart in the peaks and `offpeak` otherwise
    (`build_fukuoka_rail.trips`' `leaves`), and `early`'s seconds apart
    until its second of the day (decision 1693)."""
    at, times = service["first"], []
    until, early = service.get("early", (0, 0))
    while at <= service["last"]:
        times.append(at)
        at += early if at < until else service["peak"] if any(a <= at < b for a, b in PEAKS) else service["offpeak"]
    return times


def kinds_of(service, times):
    """Which kind of `service` each of `times` is, by its index: a kind
    with a `share` (seconds between its trains) takes the first slot that
    long after its last, the kind without one the rest."""
    kinds = service.get("kinds")
    if not kinds:
        return [None] * len(times)
    timed = [k for k in kinds if k["share"]]
    rest = next(k for k in kinds if not k["share"])
    last = {k["name"]: None for k in timed}
    out = []
    for at in times:
        due = next((k for k in timed if last[k["name"]] is None or at - last[k["name"]] >= k["share"]), None)
        if due:
            last[due["name"]] = at
        out.append(due or rest)
    return out


def day_trips(line, service):
    """The day's trips both ways: each a list of station index and the
    second of the day it leaves (the last, arrives). From one station to
    the next is the staged run and the next station's dwell. A kind's
    trains run between its two stations only; the trains toward the
    line's first station are timed where every kind is on the line (the
    last station all of them call at), so two kinds never leave it
    together, and `back` seconds after the trains from it (decision
    1693)."""
    stations = [s["name"] for s in line["stations"]]
    hop = [seg["run"] + dwell + service.get("game", 0) for seg, dwell in zip(line["segs"], line["dwellSec"][1:])]
    times = leaves(service)
    kinds = kinds_of(service, times)
    ranges = [(stations.index(k["between"][0]), stations.index(k["between"][1])) if k else (0, len(stations) - 1) for k in kinds]
    # Where every train toward the first station is on the line.
    shared = min(b for _, b in ranges)

    def trip(order, at):
        out = []
        for n, index in enumerate(order):
            if n:
                at += hop[min(index, order[n - 1])]
            out += [index, at]
        return out

    out = []
    for at, (a, b) in zip(times, ranges):
        if at not in service.get("skip", ()):
            out.append(trip(list(range(a, b + 1)), at))
    back = service.get("back", 0)
    for at, (a, b) in zip(times, ranges):
        out.append(trip(list(range(b, a - 1, -1)), at - sum(hop[shared:b]) + back))
    return out


def ring_hops(line, service, lap=None):
    """A ring's seconds from each station to the next (the staged run, the
    next station's dwell and the game's longer station, `SERVICE`'s
    `game`); with `lap`, lengthened evenly to make a lap that long, the
    seconds left over one each on the first of them. A lap shorter than
    the ring's own is refused."""
    count = len(line["stations"])
    hop = [seg["run"] + dwell + service.get("game", 0)
           for seg, dwell in zip(line["segs"], line["dwellSec"][1:] + line["dwellSec"][:1])]
    if len(hop) != count:
        sys.exit(f"{line['id']}: a ring of {count} stations has {len(hop)} runs between them")
    if lap is None:
        return hop
    more = lap - sum(hop)
    if more < 0:
        sys.exit(f"{line['id']}: a lap takes {sum(hop)} s, more than the {lap} s asked for")
    return [seconds + more // count + (1 if n < more % count else 0) for n, seconds in enumerate(hop)]


def ring_trips(line, service):
    """A ring's day: a lap each way from its home station (first station
    by default) at each of the day's times, calling at every station and
    ending where it began, as long as `lap` where the line has one
    (decision 1693)."""
    stations = [s["name"] for s in line["stations"]]
    count = len(stations)
    start = stations.index(service["home"]) if "home" in service else 0
    hop = ring_hops(line, service, service.get("lap"))
    out = []
    for way in (1, -1):
        for at in leaves(service):
            trip, index = [start, at], start
            for _ in range(count):
                at += hop[index if way == 1 else (index - 1) % count]
                index = (index + way) % count
                trip += [index, at]
            out.append(trip)
    return out


def write_times(pack):
    """`<system>_times.json` for each system of `pack`."""
    operators = {section["system"]: section["operator"] for _, section in sections()}
    counts = {}
    for system in systems():
        network = read(pack, f"{system}.json")
        lines = {}
        for line in network["lines"]:
            key = f"{system}:{line['id']}"
            trips = ring_trips(line, SERVICE[key]) if line.get("loop") else day_trips(line, SERVICE[key])
            lines[line["id"]] = {"days": ["每日"] * 7, "holiday": "每日", "sets": {"每日": trips}}
            counts[key] = len(trips)
        write(pack, f"{system}_times.json", {
            "system": system.upper(), "estimated": True,
            "source_notes": TIMES_NOTE.format(operator=operators[system]),
            "lines": lines,
        })
    return counts


# MARK: - 3. The runs

def runs(pack, lines=RUN_LINES, out=None):
    """`metro_runs.json`, by `extract_metro_runs.py` with Kansai's lines
    (`extract_fukuoka_runs.py`'s settings where they are not Kyushu's
    own); written to `out` where one is given (`HELD_RUNS`, the lines held
    back), read from the pack all the same."""
    path = os.path.join(HERE, "..", "real-timetables", "extract_metro_runs.py")
    spec = importlib.util.spec_from_file_location("extract_metro_runs", path)
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    tool.LINES = [tuple(key.split(":")) + (None, None) for key in lines]
    tool.METROS = set(systems())
    tool.RINGS = set(tool.RINGS) | {"jrwest:O"}
    tool.RING_HOME = dict(tool.RING_HOME, **{key: svc["home"] for key, svc in SERVICE.items() if "home" in svc})
    # Decision 712 (Hong Kong's, kept by Fukuoka): a train standing
    # overnight at a station between the ends leaves before the morning's
    # first train the same way reaches it.
    tool.OUT_BEFORE_FIRST = True
    tool.MAX_END_OVERNIGHT = dict(getattr(tool, "MAX_END_OVERNIGHT", {}), **MAX_END_OVERNIGHT)
    tool.TRACKS_AT_LEAST = dict(tool.TRACKS_AT_LEAST, **TRACKS_AT_LEAST)
    tool.GAME_DWELL_LINES = set(GAME_DWELL_LINES)
    # Decision 1693: the lines whose times hold the game's station already.
    tool.GAME_DWELL_IN_TIMES = {key for key, svc in SERVICE.items() if svc.get("game")}
    tool.LINE_RECOVERY = dict(LINE_RECOVERY)
    tool.DEPOT_BESIDE = set(GAME_DWELL_LINES)
    name = os.path.basename(out) if out else "metro_runs.json"
    if out is None:
        for key, why in LEFT_OUT.items():
            print(f"{key}: left out: {why}")
        for key, why in HELD_BACK.items():
            if key not in lines:
                print(f"{key}: held back: {why}")
        out = os.path.join(pack, "metro_runs.json")
    tool.main(pack, out)
    with open(out, encoding="utf-8") as f:
        text = f.read()
    head, rest = text.split(',"lines":[', 1)
    head = json.dumps({
        "source": "Trips laid out from headways this project estimated and times between stations worked out from "
                  "the distance, via " + ", ".join(f"{s}_times.json" for s in systems()) + "; not the operators' "
                  "timetables",
        "licence": "this project's estimate; stations: National Land Numerical Information N02 (MLIT), CC BY 4.0",
    }, ensure_ascii=False, separators=(",", ":"))[:-1]
    text = head + ',"lines":[' + rest
    found = [line["id"] for line in json.loads(text)["lines"]]
    with open(out, "w", encoding="utf-8") as f:
        f.write(text)
    if found != lines:
        sys.exit(f"{name} holds {found}, not {lines}")
    return found


# MARK: - 4. The manifest

LICENCES = {
    OSM: "© OpenStreetMap contributors, ODbL 1.0",
    MLIT: "「国土数値情報（鉄道データ）」（国土交通省）https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html を加工して作成, CC BY 4.0",
    GSI_RAIL: "出典：国土地理院最適化ベクトルタイル (国土地理院コンテンツ利用規約, compatible with CC BY 4.0)",
}
# The ground's licences, listed once its files are in the pack
# (`build_kansai_ground.py`); the words are Kyushu's `pack.json`'s.
GROUND_LICENCES = {
    "e-Stat (Statistics Bureau of Japan)": "「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成 "
                                           "(e-Stat terms of use, Government of Japan Standard Terms of Use 2.0, compatible with CC BY 4.0)",
    "GSI elevation tiles": "国土地理院の標高タイルを加工して作成 (国土地理院コンテンツ利用規約, compatible with CC BY 4.0)",
}
PLACE_NAME_LICENCES = {
    "Ministry of Internal Affairs and Communications": "National Local Government Codes (000925835.xlsx), Ministry of Internal Affairs and Communications, PDL 1.0",
    "Japan Post": "Postal code romanizations and kana readings (utf_ken_all.zip, KEN_ALL_ROME.zip), Japan Post (copyright waived)",
    "Wikidata": "Wikidata municipality labels (P429), CC0 1.0",
}
RAIL_SOURCES = {
    "track_lines.geojson": {"geometry": OSM, "centre lines (calibrated lines only)": GSI_RAIL, "id, name, color": OURS},
    "track_stations.geojson": {"geometry (N02's station, on the line's track)": MLIT,
                               "code (the operator's numbering; the Shinkansen's is this project's)": OURS,
                               "name (Chinese)": OURS, "color": OURS},
    "station_names.json": {"ja (N02's station name)": MLIT, "en (checked against OpenStreetMap's name:en)": OURS, "routes": OURS},
    "rail_structures.json": {"structures": OSM, "bridges OpenStreetMap does not mark on the calibrated lines": GSI_RAIL},
    "metro_runs.json": {"runs (each system's _times.json's trips)": OURS, "overnight, tracks, positioning runs": OURS},
}
SYSTEM_SOURCES = {
    "stations": MLIT,
    "shape": OSM,
    "centre lines (calibrated lines only)": GSI_RAIL,
    "segs.run, dwellSec (estimated from distance and the line's top speed)": OURS,
}
TIMES_SOURCES = {"sets (laid out from estimated headways)": OURS}
# The ground's files (`kansai_packs.json`'s `sharedFiles` and `partFiles`
# that are not the railways'), as Kyushu's `pack.json` words them.
GROUND_SOURCES = {
    "heights.dat": {"heights (the mean of the model's pixels in each 1.875 arc-second cell)": "GSI elevation tiles"},
    "terrain.pmtiles": {"heights (heights.dat, Terrarium-encoded)": "GSI elevation tiles"},
    "water.json": {"water (the sea, rivers and ponds)": OSM, "steep (slopes over 30 %)": "GSI elevation tiles"},
    "population.json": {"runs (residents, 2020 Population Census, 500 m grid, spread over 7.5 arc-second cells)": "e-Stat (Statistics Bureau of Japan)",
                        "jobs (workers, 2021 Economic Census for Business Activity, 500 m grid, by industry)": "e-Stat (Statistics Bureau of Japan)"},
    "place_names.json": {
        "municipality and ward boundaries and locality centroids (2020 Population Census small-area boundaries, dissolved by code)": "e-Stat (Statistics Bureau of Japan)",
        "municipal codes and official kana readings": "Ministry of Internal Affairs and Communications",
        "locality romanizations and kana readings": "Japan Post",
        "multilingual municipality labels (P429)": "Wikidata",
        "dissolve, Hepburn conversion, Traditional Chinese conversion and simplification": OURS,
    },
    "cab_stations.bin": {"offline pre-synthesized station name audio (open-weight MIT/Apache 2.0 and author-owned synthetic voice)": OURS},
    "cab_stations_index.json": {"offline pre-synthesized station name audio (open-weight MIT/Apache 2.0 and author-owned synthetic voice)": OURS},
    "no_build.json": {"the airports, military land, cemeteries, golf courses, railway land and the airports' buildings "
                      "(tools/no-build-land/build_no_build.py)": OSM},
    "airfields.json": {"runways, taxiways, aprons, stands, control tower (tools/airfields/build_airfields.py)": OSM},
    "basemap.pmtiles": {"roads, water, land cover, parks, boundaries, place names (build_kansai_ground.py basemap)": OSM,
                        "the coast closed along the extract's edge": OURS},
    "buildings.pmtiles": {"outlines, uses, tagged storeys and heights (build_kansai_ground.py buildings)": OSM,
                          "storeys not tagged (from the tagged buildings and population.json)": OURS},
    "road_levels.dat": {"elevations along each street (GSI 1 m / 5 m / 10 m elevation tiles)": "GSI elevation tiles",
                        "which roads are drawn": OSM, "the smoothing, the 0.00008 degree cells and the fade": OURS},
}


def sources_of(name, prefecture=None):
    """Where the pack's file `name` comes from (`pack.json`'s `sources`);
    a part's file (`prefecture` its prefecture) says which tiles it holds."""
    base = os.path.basename(name)
    if base in RAIL_SOURCES:
        return RAIL_SOURCES[base]
    if base in GROUND_SOURCES:
        found = dict(GROUND_SOURCES[base])
        if prefecture and base != "road_levels.dat":
            found[f"the tiles whose middle {prefecture} holds, or is nearest (tools/fukuoka-map/split_prefectures.py)"] = OSM
        return found
    if base.endswith("_times.json"):
        return TIMES_SOURCES
    if base.endswith(".json") and base[:-5] in systems():
        if not any(entry["applied"] and entry["lineKey"].startswith(base[:-5] + "|")
                   for entry in kc.load("kansai_sources.json").get("gsi", {}).get("lines", [])):
            return {k: v for k, v in SYSTEM_SOURCES.items() if v != GSI_RAIL}
        return SYSTEM_SOURCES
    sys.exit(f"{name}: no source is written for it")


def write_manifest(pack):
    """`pack.json`: `staged/pack_header.json`'s fields, then what the
    folder and its parts' folders hold."""
    packs = kc.load("kansai_packs.json")
    header = dict(read(STAGED, "pack_header.json"), decision=DECISION)
    files = {}
    for name in sorted(os.listdir(pack)):
        if name != "pack.json" and not name.startswith("."):
            files[name] = {"bytes": os.path.getsize(os.path.join(pack, name)), "sources": sources_of(name)}
    # The base pack's share of the files cut by prefecture.
    for name in packs["partFiles"]:
        if name in files:
            files[name]["sources"] = sources_of(name, packs["base"]["prefecture"])
    for part in packs["parts"]:
        folder = os.path.join(os.path.dirname(os.path.abspath(pack)), part["folder"])
        if not os.path.isdir(folder):
            continue
        for name in sorted(os.listdir(folder)):
            if not name.startswith("."):
                files[f"{part['folder']}/{name}"] = {"bytes": os.path.getsize(os.path.join(folder, name)),
                                                    "sources": sources_of(name, part["prefecture"])}
    ground = any(os.path.basename(name) in GROUND_SOURCES for name in files)
    licences = dict(LICENCES)
    if ground:
        licences.update(GROUND_LICENCES)
    if "place_names.json" in files:
        licences.update(PLACE_NAME_LICENCES)
    manifest = {
        "id": header["id"], "system": header["system"], "decision": header["decision"],
        "english": header["english"], "chinese": header["chinese"],
        "_readme": "Kansai railway and ground data, including estimated timetables. Made by tools/kansai-map.",
        "bytes": sum(entry["bytes"] for entry in files.values()),
        "extent": header["extent"], "starts": header["starts"],
        "licences": licences,
        "files": files,
        "parts": header["parts"],
        "borderPortals": header["borderPortals"], "connectedRegionIDs": header["connectedRegionIDs"],
    }
    with open(os.path.join(pack, "pack.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")
    return manifest


def main(pack, *flags):
    if pack == "--quad-daytime" and not flags:
        from quad_daytime_diagram import CANDIDATE, build_diagram, serialize

        quad = kc.load("quad_jrwest_a.json")
        problems = kc.validate_quad_jrwest_a(quad)
        if problems:
            sys.exit("\n".join(problems))
        diagram = build_diagram(quad)
        problems = kc.validate_quad_daytime_diagram(diagram, quad)
        if problems:
            sys.exit("\n".join(problems))
        CANDIDATE.write_text(serialize(diagram), encoding="utf-8")
        print(f"{CANDIDATE.name}: {len(diagram['runs'])} trial paths")
        return
    if set(flags) - {"--held"}:
        sys.exit(__doc__)
    held = "--held" in flags
    merge(pack)
    counts = write_times(pack)
    for key, count in counts.items():
        print(f"{key}: {count} trips a day")
    runs(pack, [key for key in ORDER if key in RUN_LINES or (held and key in HELD_BACK)])
    runs(pack, [key for key in ORDER if key in HELD_BACK], out=HELD_RUNS)
    manifest = write_manifest(pack)
    print(f"{os.path.join(pack, 'pack.json')}: {len(manifest['files'])} files, {manifest['bytes']} bytes")
    problems = kc.check_pack(pack)
    if held:
        print("With the lines held back: a pack to try purchases on, not the one to commit.")
        problems = [problem for problem in problems if not problem.startswith("metro_runs.json: on sale")]
    if problems:
        sys.exit("\n".join(problems))


if __name__ == "__main__":
    main(*sys.argv[1:])
