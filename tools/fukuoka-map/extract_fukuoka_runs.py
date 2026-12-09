#!/usr/bin/env python3
"""The runs of the Fukuoka City Subway lines, from `fksubway.json` and
`fksubway_times.json`, and (decision 975) of the Kyushu Shinkansen, from
`kyushushinkansen.json` and `kyushushinkansen_times.json`, as the pack's
`metro_runs.json` (decision 854).

    python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka

It is `tools/real-timetables/extract_metro_runs.py` run on the Fukuoka
files: the same checks and layout (where the trains stand overnight, the
positioning runs, each station's tracks), so a line is in the file only if
the game can lay and run it as it does a Taiwan metro. A line that does not
pass is left out and the tool prints why. As Hong Kong's (`extract_hk_runs.py`).
"""
import collections
import importlib.util
import json
import os
import statistics
import sys

SYSTEM = "fksubway"
# SHINKANSEN-SALE (decision 975): the Kyushu Shinkansen, a system of its own in the same pack.
SHINKANSEN = "kyushushinkansen"
# Decision 1028: JR Kyushu's conventional line, the Relay Kamome.
CONVENTIONAL = "jrkyushu"
# Decision 1029: JR West's Sanyo Shinkansen, Hakata to Kokura.
SANYO = "sanyoshinkansen"
# Decision 1041: the Kumamoto City Tram's Lines A and B, run to the
# operator's timetable.
TRAM = "kumamotocity"
# Decision 1102: the Nagasaki Electric Tramway's Routes 1, 3 and 5, run to
# a day laid out from the operator's first and last trams and headways.
NAGASAKI = "nagasakitram"
# Decision 1119: the Kagoshima City Tram's Routes 1 and 2, run to the
# operator's timetable.
KAGOSHIMA = "kagoshimatram"
# Decision 1272: the Kitakyushu Monorail's Kokura Line, run to a day laid
# out from the operator's first and last trains and headways (decision 1259).
MONORAIL = "kitakyushumonorail"


def main(folder):
    here = os.path.dirname(os.path.abspath(__file__))
    path = os.path.join(here, "..", "real-timetables", "extract_metro_runs.py")
    spec = importlib.util.spec_from_file_location("extract_metro_runs", path)
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    tool.LINES = []
    for system in (SYSTEM, SHINKANSEN, CONVENTIONAL, SANYO, TRAM, NAGASAKI, KAGOSHIMA, MONORAIL):
        # The Shinkansen's file is there once `build_kyushu_shinkansen.py
        # merge` has run.
        if not os.path.exists(os.path.join(folder, f"{system}.json")):
            continue
        with open(os.path.join(folder, f"{system}.json"), encoding="utf-8") as f:
            network = json.load(f)
        tool.LINES += [(system, line["id"], None, None) for line in network["lines"]]
        # Decision 1041: Line B shares Kengunmachi to Karashimacho with
        # Line A, so once A is the company's it is laid from Karashimacho,
        # where they part, its trips cut there (as Danhai's Blue Coast
        # Line is after the Green Mountain Line, decision 400).
        if system == TRAM:
            tool.LINES.append((TRAM, "B", "辛島町", "A"))
        # Decision 1102: Route 3 shares Akasako to Nagasaki-ekimae with
        # Route 1, so once 1 is the company's it is laid from
        # Nagasaki-ekimae; Route 5 shares Hotarujaya to Shiyakusho with
        # Route 3, so once 3 is, it is laid from Shiyakusho.
        if system == NAGASAKI:
            tool.LINES += [(NAGASAKI, "3", "長崎站前", "1"), (NAGASAKI, "5", "市役所", "3")]
        # Decision 1119: Route 2 shares Kagoshima-ekimae to Takamibaba
        # with Route 1, so once 1 is the company's it is laid from
        # Takamibaba to Korimoto, where it ends on Route 1 again.
        if system == KAGOSHIMA:
            tool.LINES.append((KAGOSHIMA, "2", "高見馬場", "1"))
    tool.METROS = {SYSTEM, SHINKANSEN, CONVENTIONAL, SANYO, MONORAIL}
    # Decision 712 (Hong Kong's, kept): a train standing overnight at a station between the
    # ends leaves before the morning's first train the same way reaches it.
    tool.OUT_BEFORE_FIRST = True
    # Decision 1041: Kumamoto's trams stand overnight in their two real
    # depots, Line A's at Ōe beside Kōtsūkyoku-mae (`RealLineDepotSite.oe`)
    # and Line B's past Kami-Kumamoto (`RealLineDepotSite.kamiKumamoto`):
    # each train comes from there before its first run and goes back after
    # its last (the operator's timetable leaves those runs out).
    # Decision 1102: Nagasaki's Route 1 stands overnight in the real
    # Urakami depot beside Urakami-shako (`RealLineDepotSite.urakami`),
    # Route 3, laid after Route 1 from Nagasaki-ekimae, in the real
    # Hotarujaya depot past its end (`RealLineDepotSite.hotarujaya`), and
    # Route 5, laid after Route 3 from Shiyakusho and so without either,
    # at its two ends.
    # Decision 1119: Kagoshima's Route 2 stands overnight in the real depot
    # (電車整備工場) beside Shinden (`RealLineDepotSite.kagoshimaKotsukyoku`);
    # Route 1, whose real trams come out of it by the Korimoto–Nakagori
    # link the game does not lay, in a yard past Taniyama, its end
    # (`RealLineDepotSite.taniyama`).
    # Decision 1272: the Kitakyushu Monorail's nine sets all stand overnight
    # in the Kikugaoka depot past Kikugaoka, its end, as the real ones do
    # (`RealLineDepotSite.kikugaoka`); none at Kokura.
    tool.STABLED_AT = {f"{TRAM}:A": "交通局前", f"{TRAM}:B": "上熊本", f"{NAGASAKI}:1": "浦上車庫",
                       f"{NAGASAKI}:3": "螢茶屋", f"{KAGOSHIMA}:1": "谷山", f"{KAGOSHIMA}:2": "神田（交通局前）",
                       f"{MONORAIL}:KM": "企救丘"}
    # KAGOSHIMA-REALISTIC (decision 1119's later note): Route 1's trams
    # that end at Kagoshima-ekimae and leave it, in the real timetable, as
    # Route 2 or out of service (8 to 11 a weekday from 08:00) go back to
    # Taniyama as soon as no later Route 1 run there needs them, not after
    # its last run of the day. Not Route 2's: the game takes its trams in
    # and out of its depot beside Shinden by empty runs of its own, not the
    # timetable's positioning runs (decision 479).
    # KAGOSHIMA-REALISTIC-2: Route 2, laid from Takamibaba once Route 1
    # is the company's, ends there, where its real trams run on to
    # Kagoshima-ekimae and, from the morning's peak on, go on as Route 1
    # or back to the depot beside Shinden out of service (the operator's
    # stop tables, assets-2 `duet-ultra-1129/results/
    # KAGOSHIMA-TRAM-DEPOT-RUNS-2026-12.md` §5–6): as many as 13 to 17
    # stood at its three tracks; and at Korimoto, its other end, those that
    # came in after the evening's peak stood till late at night, then went
    # empty to Takamibaba and on to the depot. They leave as soon as none
    # of the end's later runs needs them, Korimoto's straight for the
    # depot (the only one, §2), and the game keeps these runs
    # (`RealBranchLine.keepsRunsAwayFromItsEnds`).
    tool.BACK_EARLY = {
        f"{KAGOSHIMA}:1": ("鹿兒島站前",),
        f"{KAGOSHIMA}:2": ("高見馬場", ("郡元", "神田（交通局前）")),
    }
    # Decision 898: the Nanakuma Line is bought with a depot past
    # Hashimoto, its end (`RealLineDepotSite.hashimoto`), counts its trains
    # by the game's dwell, and has three minutes at Hashimoto to make a
    # delay good (`extract_branch_runs.RECOVERY`): 23 trains, not 20.
    # Decision 975: the Kyushu Shinkansen is bought with a depot past
    # Kumamoto (`RealLineDepotSite.kumamoto`), where its day starts and
    # ends, with five minutes there to make a delay good.
    # Decision 1082 (KYUSHU-SHINKANSEN-KAGOSHIMA): unified Hakata to
    # Kagoshima-Chuo line (`KS`), retiring the temporary Kumamoto yard and
    # split `KS2` line. Overnight sets stand in the real Kumamoto General
    # Rolling Stock Depot (`RealLineDepotSite.tomiai`) and Sendai Sidings
    # (`RealLineDepotSite.sendai`, stabling Kagoshima-Chuo's and Sendai's
    # trains). Mizuho and Sakura express runs pass skipped stations.
    tool.DEPOT_ENDS = dict(tool.DEPOT_ENDS, **{f"{SYSTEM}:N": ("橋本",),
                                                f"{SHINKANSEN}:KS": ("熊本", "川內", "鹿兒島中央")})
    # Decision 1120: the Sanyo Shinkansen's Hikari, Sakura and Nozomi pass
    # the stations they do not stop at.
    tool.PASSING_LINES = set(tool.PASSING_LINES) | {f"{SHINKANSEN}:KS", "sanyoshinkansen:SY", f"{CONVENTIONAL}:HH",
                                                    f"{CONVENTIONAL}:NP", f"{CONVENTIONAL}:NS"}
    tool.COUNT_GAME_DWELL = True
    # Decision 1157: the Nanakuma Line's times hold the game's dwell.
    tool.GAME_DWELL_IN_TIMES = {f"{SYSTEM}:N"}
    tool.RECOVERY = {"橋本": 180, "熊本": 300, "鹿兒島中央": 300}
    # Decision 975 / 995 / 1082: Hakata 2 own tracks (+4 Sanyo = 6 total via
    # realLoops), Kumamoto 4 (2面4線), Shin-Minamata 3 (2面3線), Kagoshima-Chuo 4 (2面4線).
    # Decision 1144: the Hohi Line is single track (`RealBranchLine.singleTrackUrban`),
    # its limited expresses passing Seta and Namino, where they meet; every
    # station has a loop as the real ones do (two tracks or more), but Aso,
    # whose loop has not been used to pass since 1982, and Shin-Suizenji, a
    # halt the timetable study could not find a loop at.
    with open(os.path.join(folder, f"{CONVENTIONAL}.json"), encoding="utf-8") as f:
        NIPPO_SOUTH_LOOPS = {s["name"]: 2 for line in json.load(f)["lines"] if line["id"] == "NS"
                             for s in line["stations"]}
    tool.TRACKS_AT_LEAST = {f"{SHINKANSEN}:KS": {"博多": 2, "熊本": 4, "新水俁": 3, "鹿兒島中央": 4},
                            # Decision 1164: Miyaji 3 (a side platform and an island,
                            # 2面3線), where the locals east of it stand between runs
                            # while the expresses meet there.
                            f"{CONVENTIONAL}:HH": {s: 3 if s == "宮地" else 2
                                                   for s in ("熊本", "肥後大津", "瀨田", "立野", "宮地", "波野",
                                                             "豐後荻", "豐後竹田", "緒方", "三重町", "大分")},
                            # Decision 1147: the Nippo Line south of Oita is single track
                            # too, every station of it with a loop (the timetable
                            # study's §B3), its limited expresses meeting there.
                            f"{CONVENTIONAL}:NS": NIPPO_SOUTH_LOOPS}
    out = os.path.join(folder, "metro_runs.json")
    tool.main(folder, out)
    # Decision 1067 (HAKOZAKI-THROUGH): the Hakozaki Line's through service
    # onto the Kuko Line from Meinohama to Kaizuka (15 stations), laid out
    # with the same headways as the real through trains (~10 min peak,
    # 15 min off-peak) staggered midway between Kuko Line trains so the
    # shared Meinohama–Nakasu-Kawabata stretch flows without bunching.
    append_hakozaki_through(folder, out, tool)
    # Decision 1255 (KUMAMOTO-TRAM-THROUGH): Line B run through onto Line A.
    append_kumamoto_b_through(folder, out, tool)
    # KS-OLD-SAVE-SOUTH (decision 1082's later note): the Kyushu
    # Shinkansen's runs as they were before decision 1082, for a game on
    # the map laid before decision 1070 (its south edge between
    # Shin-Minamata and Izumi), which holds the whole line only as far as
    # Shin-Minamata.
    append_runs_before_1082(out)
    # YAMAGUCHI-LINES (decision 1120): the Sanyo Shinkansen's runs as they
    # were before decision 1120, Hakata to Kokura, for a game on a map laid
    # before decision 1115, which does not hold Asa.
    append_runs_before_1082(out, os.path.join("sanyo-shinkansen", "runs_before_1120.json"))
    out_of_depot_in_service(out)
    with open(out, encoding="utf-8") as f:
        text = f.read()
    head, rest = text.split(',"lines":[', 1)
    head = json.dumps({
        "source": "Trips laid out from headways this project estimated and times between stations worked out from "
                  "the distance, via fksubway_times.json, kyushushinkansen_times.json, jrkyushu_times.json and sanyoshinkansen_times.json; not the operator's timetable",
        "licence": "this project's estimate; stations: National Land Numerical Information N02 (MLIT), CC BY 4.0",
    }, ensure_ascii=False, separators=(",", ":"))[:-1]
    text = head + ',"lines":[' + rest
    json.loads(text)
    with open(out, "w", encoding="utf-8") as f:
        f.write(text)
    refresh_pack_manifest(folder)


# Decision 1158 (KUMAMOTO-DEPOT-LATE-8): the positioning runs out of a
# depot beside the line that the game runs as they are timed, stop by stop,
# as runs of the line: by the line's game id, the stop they leave (the
# depot's), the stop on from it where the game starts them, the stops they
# end at and the second of the day they leave before. The game drops a
# line's positioning runs when its depot is beside the line and sends its
# own empty runs to each run's first stop (decision 479). Without block
# sections such an empty run takes its whole way at once: on Kumamoto's
# Route A, with a tram every five minutes on the street, the ones for the
# morning's runs from Kengunmachi, Kengun-koban-mae and Kuwamizu-kosaten, 3
# to 5 km east of the Oe depot, found it free only minutes after their
# runs were due (6 of the morning's runs out of the depot 6 to 20 minutes
# late, and Kengunmachi 27 minutes without a tram at 08:19). As a run the
# tram goes east a stop at a time behind the others and is at Kengunmachi
# when the timetable has it there. It starts at Miso-tenjin-mae, the stop
# the depot's track comes out towards (its junction is east of
# Kotsukyoku-mae, as Kagoshima's `STARTS_PAST`): started at
# Kotsukyoku-mae, where a tram out of the depot turns back on the street,
# the runs themselves left 6 to 20 minutes late.
OUT_OF_DEPOT_IN_SERVICE = {f"{TRAM}:A": ("交通局前", "味噌天神前", ("健軍町", "健軍交番前", "神水交差點"), 9 * 3600)}


def out_of_depot_in_service(out):
    """Decision 1158: turn `OUT_OF_DEPOT_IN_SERVICE`'s positioning runs in
    `metro_runs.json` into runs of their line from the stop the game
    starts them at, named `出庫` and a number, of the type of the line's
    other runs; each run keeps its own line of the file."""
    with open(out, encoding="utf-8") as f:
        lines = f.read().split("\n")
    wanted, kind, count = None, None, 0
    for n, text in enumerate(lines):
        if text.startswith('{"id":'):
            line = json.loads(text + "]}")
            wanted = None if "after" in line else OUT_OF_DEPOT_IN_SERVICE.get(line["id"])
            kind, count = None, 0
            continue
        if wanted is None or not text.startswith('{"train":'):
            continue
        comma = "," if text.endswith(",") else ""
        run = json.loads(text[:len(text) - len(comma)])
        if not run.get("positioning"):
            continue
        if kind is None:
            later = (json.loads(t.rstrip(",")) for t in lines[n:] if t.startswith('{"train":'))
            kind = next(r["type"] for r in later if not r.get("positioning"))
        first, start, ends, before = wanted
        calls = run["calls"]
        if calls[0][0] != first or calls[1][0] != start or calls[-1][0] not in ends or calls[0][2] >= before:
            continue
        count += 1
        # From `start`, leaving it when the positioning run did.
        calls = [[start, calls[1][2], calls[1][2]]] + calls[2:]
        run = dict(run, train=f"出庫{count}", type=kind, calls=calls)
        del run["positioning"]
        lines[n] = json.dumps(run, ensure_ascii=False, separators=(",", ":")) + comma
    text = "\n".join(lines)
    json.loads(text)
    with open(out, "w", encoding="utf-8") as f:
        f.write(text)


def refresh_pack_manifest(folder):
    """Update file sizes in `pack.json` without importing `osmium`."""
    path = os.path.join(folder, "pack.json")
    with open(path, encoding="utf-8") as f:
        manifest = json.load(f)
    for name, entry in manifest["files"].items():
        if "/" not in name:
            entry["bytes"] = os.path.getsize(os.path.join(folder, name))
    manifest["bytes"] = sum(entry["bytes"] for entry in manifest["files"].values())
    with open(path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")


def append_runs_before_1082(out, name=os.path.join("kyushu-shinkansen", "runs_before_1082.json")):
    """KS-OLD-SAVE-SOUTH: append `kyushu-shinkansen/runs_before_1082.json`'s
    lines (Hakata to Kumamoto, `to: 熊本`, and Kumamoto to Shin-Minamata,
    `KS2`), as they are, to `metro_runs.json`; decision 1120, another such
    file's (`name`, under this folder)."""
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, name), encoding="utf-8") as f:
        legacy = f.read()
    snippet = legacy.split(',"lines":[\n', 1)[1]
    assert snippet.endswith("\n]}\n")
    snippet = snippet[:-4]
    with open(out, encoding="utf-8") as f:
        text = f.read()
    assert text.endswith("\n]}\n")
    text = text[:-4] + ",\n" + snippet + "\n]}\n"
    json.loads(text)
    with open(out, "w", encoding="utf-8") as f:
        f.write(text)


# Decision 1255 (KUMAMOTO-TRAM-THROUGH): Line B's through runs onto Line A
# from Kami-Kumamoto to Kengunmachi (28 stops). The operator's B trips are
# halves of trams that run on as Line A (or back to Ōe): played as a line
# of their own they stand 5 to 10 trams at Kengunmachi's three tracks all
# day, and some 30 a week turn back at Shin-Suizenji-ekimae,
# Kōtsūkyoku-mae and Karashimachō on Line A's main tracks. The through
# line keeps the operator's own trips at the operator's own times, which
# lie between Line A's all the way (a tram of each, turn about, out of
# Kengunmachi), but only those a tram of Line B's own can run: the trips
# from end to end, and of those each one out of Kengunmachi with the one
# in before it that it turns from, `KUMAMOTO_B_TURN_LEAST` to
# `KUMAMOTO_B_TURN_MOST` on (3 to 12 minutes; most of the real trams turn
# in 7), so no more than two trams of Line B stand at Kengunmachi at once.
# A trip in that no trip out follows so (its real tram ran on as Line A),
# or one out with none in before it (its real tram came off Line A), is
# left out: of the 124 or 125 trips from end to end a day, 106 on a Sunday
# or a holiday, as many on a Saturday and 84 on a weekday, for eight trams.
# (A timetable every 15 minutes, as decision 1067's, was tried first: its
# trams left Kengunmachi in the same second as Line A's and came in between
# two of them, and under the realistic rules eight trams stood deadlocked
# round Kengunmachi at 10:14. With a turn of at least 6 minutes, 165 trips,
# a tram of Line B's stood idle at Kengunmachi long enough for the game to
# send it empty to its depot as one in the way, decisions 297 and 1125,
# and its trip out at 09:20 was not sent.)
KUMAMOTO_B_TURN_LEAST = 180
KUMAMOTO_B_TURN_MOST = 720


def kumamoto_b_through_trips(trips, count):
    """Decision 1255: of a day's `trips` of Line B (each `[stop, second,
    stop, second, …]`, Kengunmachi stop 0 and Kami-Kumamoto the last of
    `count`), those from end to end a tram of the line's own runs: each
    one out of Kengunmachi with the latest one in that it can turn from
    (`KUMAMOTO_B_TURN_LEAST` to `KUMAMOTO_B_TURN_MOST` before it), in
    order."""
    whole = [trip for trip in trips if sorted(trip[0::2]) == list(range(count))]
    east = sorted((trip for trip in whole if trip[0] == count - 1), key=lambda trip: trip[-1])
    west = sorted((trip for trip in whole if trip[0] == 0), key=lambda trip: trip[1])
    kept, n, came = [], 0, None
    for out in west:
        # The latest in by then: one in before it is left out (its real
        # tram had left as Line A's).
        while n < len(east) and east[n][-1] + KUMAMOTO_B_TURN_LEAST <= out[1]:
            came = east[n]
            n += 1
        if came is not None and out[1] - came[-1] <= KUMAMOTO_B_TURN_MOST:
            kept += [came, out]
        came = None
    return kept


def append_kumamoto_b_through(folder, out, tool):
    """Decision 1255: append `kumamotocity:B` with `through:
    kumamotocity:A` (Kami-Kumamoto–Karashimachō–Kengunmachi) to
    `metro_runs.json`."""
    with open(os.path.join(folder, f"{TRAM}.json"), encoding="utf-8") as f:
        network = json.load(f)
    b = next(l for l in network["lines"] if l["id"] == "B")
    stops = [s["name"] for s in b["stations"]]
    with open(os.path.join(folder, f"{TRAM}_times.json"), encoding="utf-8") as f:
        real = json.load(f)["lines"]["B"]
    timetable = dict(real, sets={name: kumamoto_b_through_trips(trips, len(stops)) for name, trips in real["sets"].items()})
    branch = tool.branch_tool()
    branch.OUT_BEFORE_FIRST = False
    # Its trams counted by the game's dwell, as the lines with a depot are
    # (decision 898): one is ready at Kami-Kumamoto that much later than
    # the timetable brings it in. Not at Kengunmachi, where each turns
    # for the trip out it is paired with above, as the real one does.
    branch.LATE_PER_CALL = max(0, tool.GAME_DWELL - tool.DWELL)
    branch.RECOVERY = {stops[0]: -branch.LATE_PER_CALL * (len(stops) - 2)}
    found, days = tool.trains(timetable, stops, "輕軌", passing=False)
    line, problem = tool.stabled(branch, found, days, stops, "上熊本")
    if problem:
        sys.exit(f"{TRAM}:B through {TRAM}:A: left out: {problem}")
    if any(run.get("positioning") for run in line["runs"]):
        sys.exit(f"{TRAM}:B through {TRAM}:A: a trip with no tram of its own at its end")
    real = [r for r in line["runs"] if not r.get("positioning")]
    line["tracks"] = tool.depot_tracks(branch, real, line["overnight"], stops, ("上熊本",))
    # As the whole line's (`kumamotocity:B`): two tracks a stop, three at
    # each end.
    for station in stops:
        line["tracks"][station] = tool.STABLED_END_TRACKS if station in (stops[0], stops[-1]) else 2
    print(f"{TRAM}:B through {TRAM}:A: {stops[0]}–{stops[-1]}, {len(real)} real trips, "
          f"{len(line['runs']) - len(real)} positioning runs, {sum(line['overnight'].values())} trainsets, "
          f"overnight {line['overnight']}, tracks {{{', '.join(f'{k} {v}' for k, v in line['tracks'].items() if v > 1)}}}")
    entry = {"id": f"{TRAM}:B", "network": "B", "through": f"{TRAM}:A", **line}
    head = json.dumps({k: v for k, v in entry.items() if k != "runs"}, ensure_ascii=False, separators=(",", ":"))
    body = ",\n".join(json.dumps(run, ensure_ascii=False, separators=(",", ":")) for run in entry["runs"])
    snippet = head[:-1] + ',"runs":[\n' + body + "\n]}"
    with open(out, encoding="utf-8") as f:
        text = f.read()
    assert text.endswith("\n]}\n")
    text = text[:-4] + ",\n" + snippet + "\n]}\n"
    json.loads(text)
    with open(out, "w", encoding="utf-8") as f:
        f.write(text)


def append_hakozaki_through(folder, out, tool):
    """Decision 1067: append `fksubway:H` with `through: fksubway:K`
    (Meinohama–Nakasu-Kawabata–Kaizuka) to `metro_runs.json`."""
    first_train, last_train = 5 * 3600 + 30 * 60, 24 * 3600 + 15 * 60
    peaks = [[7 * 3600, 9 * 3600 + 30 * 60], [17 * 3600, 19 * 3600 + 30 * 60]]
    dwell = 30

    with open(os.path.join(folder, f"{SYSTEM}.json"), encoding="utf-8") as f:
        network = json.load(f)
    k = next(l for l in network["lines"] if l["id"] == "K")
    h = next(l for l in network["lines"] if l["id"] == "H")
    k_join = next(i for i, s in enumerate(k["stations"]) if s["name"] == "中洲川端")
    stops = [s["name"] for s in k["stations"][:k_join]] + [s["name"] for s in h["stations"]]
    seg_runs = [seg["run"] + dwell for seg in k["segs"][:k_join] + h["segs"]]
    count = len(stops)

    def trip_at(order, leave):
        t, trip = leave, []
        for n, index in enumerate(order):
            if n:
                t += seg_runs[min(index, order[n - 1])]
            trip += [index, t]
        return trip

    # Real-world Hakozaki through service to Meinohama: staggered between
    # Kuko Line trains (200 s peak, 300 s off-peak) with a 1200 s headway
    # (6x Kuko peak, 4x Kuko off-peak). Offsets 120 s (eastbound from
    # Meinohama) and 154 s (westbound from Kaizuka) clear both Meinohama's
    # 7-track throat (>= 38 s from every Kuko arrival/departure) and the
    # Nakasu-Kawabata flat diamond (>= 37 s from eastbound Kuko departures;
    # the earlier 16 s westbound offset crossed within 1 s of a Kuko departure).
    peak_hw, offpeak_hw = 1200, 1200

    def leaves(offset):
        leave, times = first_train + offset, []
        while leave <= last_train:
            times.append(leave)
            peak = any(a <= leave < b for a, b in peaks)
            leave += peak_hw if peak else offpeak_hw
        return times

    trips = (
        [trip_at(list(range(count)), t) for t in leaves(120)]
        + [trip_at(list(range(count - 1, -1, -1)), t) for t in leaves(154)]
    )
    timetable = {"days": ["每日"] * 7, "holiday": "每日", "sets": {"每日": trips}}
    branch = tool.branch_tool()
    branch.OUT_BEFORE_FIRST = tool.OUT_BEFORE_FIRST
    found, days = tool.trains(timetable, stops, "捷運", passing=False)
    line, problem = branch.line_runs({"trains": found}, days, stops)
    if not problem:
        line, problem = tool.parked(branch, found, days, stops, line, "spare")
    if problem:
        sys.exit(f"fksubway:H through fksubway:K: left out: {problem}")
    real = sum(1 for r in line["runs"] if not r.get("positioning"))
    print(f"fksubway:H through fksubway:K: {stops[0]}–{stops[-1]}, {real} real trips, "
          f"{len(line['runs']) - real} positioning runs, {sum(line['overnight'].values())} trainsets, "
          f"overnight {line['overnight']}, tracks {{{', '.join(f'{k} {v}' for k, v in line['tracks'].items() if v > 1)}}}")
    entry = {"id": f"{SYSTEM}:H", "network": "H", "through": f"{SYSTEM}:K", **line}
    head = json.dumps({k: v for k, v in entry.items() if k != "runs"}, ensure_ascii=False, separators=(",", ":"))
    body = ",\n".join(json.dumps(run, ensure_ascii=False, separators=(",", ":")) for run in entry["runs"])
    snippet = head[:-1] + ',"runs":[\n' + body + "\n]}"
    with open(out, encoding="utf-8") as f:
        text = f.read()
    assert text.endswith("\n]}\n")
    text = text[:-4] + ",\n" + snippet + "\n]}\n"
    json.loads(text)
    with open(out, "w", encoding="utf-8") as f:
        f.write(text)


if __name__ == "__main__":
    main(*sys.argv[1:])
