#!/usr/bin/env python3
"""What Taiwan's eastern and southern lines must agree on (decision 1357,
TAIWAN-EAST-SOUTH-DATA-PREP): `taiwan_east_south_lines.json`, the data
contract of the Yilan, North-Link, Taitung and South-Link Lines and the
Pingxi, Neiwan, Jiji and Shalun branch lines, checked against itself and
against the game as it is: the bundled railway files
(`RailwayGameApp/Resources/RealRailways/`), the recorded station names
(`Sources/GamePresentation/Resources/CabStations/taiwan/`) and what the
Swift source says is for sale, double track, named in Japanese or spoken
another way.

The contract records the game's state in its `game` section. When the
game changes (a line goes on sale, a station gets its English name), the
check that reads it turns red until that section says so too: the
contract and the game never drift apart unseen.

Standard library only, and nothing is fetched: every check reads files of
this repository. Each `check_...` returns the problems it found, one
sentence each; none means the files agree.

    python3 -I tools/taiwan-map/taiwan_contracts.py            # every check; exit 1 on a problem
    python3 -I tools/taiwan-map/taiwan_contracts.py --ledger   # the contract beside the game, as a table
"""
import json
import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
CONTRACT = os.path.join(HERE, "taiwan_east_south_lines.json")
RAILWAYS = os.path.join(REPO, "RailwayGameApp", "Resources", "RealRailways")
PRESENTATION = os.path.join(REPO, "Sources", "GamePresentation")
CAB_MANIFEST = os.path.join(PRESENTATION, "Resources", "CabStations", "taiwan", "manifest.json")

# The site's system of the TRA's stations and lines.
SYSTEM = "tra_sched"
KINDS = {"trunk", "branch"}
JA_POLICIES = {"undecided", "onyomi", "kunyomi"}
# Taiwan's main island, with room: every station of the contract lies in it.
BOX = (21.8, 25.4, 120.0, 122.1)
# How far a station's place in `tra.json` may lie from the map's own
# (`track_stations.geojson`, on the track since decision 151), in metres:
# the farthest of the contract's is Zhiben's, 41.4 m.
PLACE_TOLERANCE_M = 50.0
# How far the distance between two neighbours along the line (`tra.json`'s
# `d`) may be from the measured length of the track between them
# (`tra_track_sections.json`'s `lengthM`), in kilometres: the farthest of
# the contract's is Fangye to Dawu's, 0.14 km.
LENGTH_TOLERANCE_KM = 0.2
# A station where two trains pass has this many tracks a train can stop on.
PASSING_TRACKS = 2

BOPOMOFO = re.compile(r"^[ㄅ-ㄯˊˇˋ˙ ]+$")
HIRAGANA = re.compile(r"^[ぁ-ゖー]+$")
CODE = re.compile(r"^\d{4}$")


def load_contract(path=CONTRACT):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def normalized(name):
    """A name as the game compares station names
    (`RealRailways.normalized`, then `RealStationData.stationKey`): 臺 read
    as 台, without spaces, in lower case, brackets of either width alike."""
    name = "".join(ch for ch in name.replace("臺", "台") if not ch.isspace()).lower()
    return name.replace("（", "(").replace("）", ")")


# MARK: - The contract against itself

def line_ids(contract):
    return [line["id"] for line in contract["lines"]]


def stations_of(line):
    return [station["name"] for station in line["stations"]]


def stretch(line, first, last):
    """The line's stations from `first` to `last`, both included, in the
    line's order whichever of the two comes first."""
    names = stations_of(line)
    a, b = names.index(first), names.index(last)
    return names[min(a, b):max(a, b) + 1]


def stopping_tracks(line, station):
    """Tracks a train can stop on at `station`: the sold line's own count
    where it is for sale, the trunk line's passing tracks otherwise;
    `None` where neither is known."""
    sale = line.get("sale")
    if sale and station["name"] in sale["platform_tracks"]:
        return sale["platform_tracks"][station["name"]]
    return station.get("passing_tracks")


def check_shape(contract):
    problems = []
    ids = line_ids(contract)
    for line_id in sorted(set(ids)):
        if ids.count(line_id) > 1:
            problems.append(f"line {line_id} is listed {ids.count(line_id)} times")
    for line in contract["lines"]:
        where = f"line {line.get('id')}"
        if line.get("kind") not in KINDS:
            problems.append(f"{where} has kind {line.get('kind')!r}, not one of {sorted(KINDS)}")
        for key in ("zh", "en", "ja"):
            if not str(line.get(key) or "").strip():
                problems.append(f"{where} has no {key} name")
        if not isinstance(line.get("wave"), int) or line["wave"] < 0:
            problems.append(f"{where} has wave {line.get('wave')!r}, not a count from 0")
        elif (line["wave"] == 0) != (line.get("sale") is not None):
            problems.append(f"{where} is wave {line['wave']} but its sale is {'recorded' if line.get('sale') else 'not recorded'}: wave 0 is a line already for sale")
        if len(line.get("stations", [])) < 2:
            problems.append(f"{where} has fewer than two stations")
    return problems


def check_stations(contract):
    """Each line's stations: no name or code twice, kilometres rising,
    a place in Taiwan, and a name in each of the three languages."""
    problems = []
    for line in contract["lines"]:
        names, codes, last_km = set(), set(), None
        for order, station in enumerate(line["stations"], start=1):
            name = station.get("name", "")
            where = f"{line['id']} station {order} ({name})"
            if not name.strip() or name != name.strip():
                problems.append(f"{where} has no name, or one with space around it")
            if name in names:
                problems.append(f"{where} is on the line twice")
            names.add(name)
            code = station.get("code", "")
            if not CODE.match(code):
                problems.append(f"{where} has code {code!r}, not four digits")
            if code in codes:
                problems.append(f"{where} has the code {code} of another station of the line")
            codes.add(code)
            for key in ("en", "ja"):
                text = station.get(key)
                if not isinstance(text, str) or not text.strip() or text != text.strip():
                    problems.append(f"{where} has no {key} name, or one with space around it")
            if isinstance(station.get("en"), str) and not station["en"].isascii():
                problems.append(f"{where} has an English name that is not in ASCII: {station['en']}")
            km = station.get("km")
            if not isinstance(km, (int, float)) or km < 0:
                problems.append(f"{where} has km {km!r}")
            elif last_km is not None and km <= last_km:
                problems.append(f"{where} is at {km} km, not past the station before it ({last_km} km)")
            if isinstance(km, (int, float)):
                last_km = km
            lat, lon = station.get("lat"), station.get("lon")
            if not (isinstance(lat, float) and isinstance(lon, float) and BOX[0] <= lat <= BOX[1] and BOX[2] <= lon <= BOX[3]):
                problems.append(f"{where} is at {lat}, {lon}, outside Taiwan")
            tracks = station.get("passing_tracks")
            if tracks is not None and (not isinstance(tracks, int) or tracks < 1):
                problems.append(f"{where} has passing_tracks {tracks!r}")
    return problems


SHARED_FIELDS = ("code", "lat", "lon", "en", "ja", "passing_tracks", "names_pending", "passenger", "audio_en")


def shared(contract):
    """The stations on more than one line of the contract: {name: [line
    ids, in the contract's order]}."""
    found = {}
    for line in contract["lines"]:
        for name in stations_of(line):
            found.setdefault(name, []).append(line["id"])
    return {name: lines for name, lines in found.items() if len(lines) > 1}


def check_shared(contract):
    """A station two lines share is one station: the same code, place and
    names on both, and listed in `shared_stations`; one code is one name."""
    problems = []
    listed = {entry["name"]: entry["lines"] for entry in contract["shared_stations"]}
    found = shared(contract)
    for name in sorted(set(listed) | set(found)):
        if name not in found:
            problems.append(f"shared_stations lists {name}, which is not on two lines")
        elif name not in listed:
            problems.append(f"{name} is on {', '.join(found[name])} but shared_stations does not list it")
        elif listed[name] != found[name]:
            problems.append(f"shared_stations gives {name} the lines {listed[name]}, the lines' own lists {found[name]}")
    by_name, by_code = {}, {}
    for line in contract["lines"]:
        for station in line["stations"]:
            first = by_name.setdefault(station["name"], (line["id"], station))
            for key in SHARED_FIELDS:
                if first[1].get(key) != station.get(key):
                    problems.append(
                        f"{station['name']} has {key} {station.get(key)!r} on {line['id']} and {first[1].get(key)!r} on {first[0]}")
            other = by_code.setdefault(station.get("code"), station["name"])
            if other != station["name"]:
                problems.append(f"code {station.get('code')} is {other} and {station['name']}")
    return problems


def check_segments(contract):
    """Each line's stretches of one or two tracks: from its first station
    to its last with no gap, each as long as it can be, and a single
    stretch says which of its stations two trains pass at."""
    problems = []
    for line in contract["lines"]:
        names = stations_of(line)
        by_name = {station["name"]: station for station in line["stations"]}
        segments = line.get("segments", [])
        if not segments:
            problems.append(f"{line['id']} has no segments")
            continue
        at = names[0]
        for segment in segments:
            where = f"{line['id']} {segment.get('from')}–{segment.get('to')}"
            if segment.get("from") not in by_name or segment.get("to") not in by_name:
                problems.append(f"{where} names a station the line does not have")
                break
            if segment["from"] != at:
                problems.append(f"{where} starts at {segment['from']}, not at {at} where the stretch before it ends")
            if names.index(segment["to"]) <= names.index(segment["from"]):
                problems.append(f"{where} runs backwards along the line")
                break
            at = segment["to"]
            if segment.get("tracks") not in (1, 2):
                problems.append(f"{where} has {segment.get('tracks')!r} tracks, not 1 or 2")
                continue
            inner = names[names.index(segment["from"]) + 1:names.index(segment["to"])]
            if segment["tracks"] == 1:
                passing = [n for n in inner if (stopping_tracks(line, by_name[n]) or 0) >= PASSING_TRACKS]
                rest = [n for n in inner if n not in passing]
                if segment.get("passing") != passing or segment.get("no_passing") != rest:
                    problems.append(
                        f"{where} is single track: its stations where two trains pass are {passing} and the others {rest}, "
                        f"not {segment.get('passing')} and {segment.get('no_passing')}")
                if "partly" in segment:
                    problems.append(f"{where} is single track and cannot be partly double")
            else:
                if "passing" in segment or "no_passing" in segment:
                    problems.append(f"{where} is double track and lists passing stations")
                partly = segment.get("partly")
                if partly is not None:
                    fraction = partly.get("parallel_fraction")
                    if not (isinstance(fraction, float) and 0 < fraction < 1) or len(partly.get("double", [])) != 2:
                        problems.append(f"{where} is partly double but does not say between which two places and how much of it")
        if at != names[-1]:
            problems.append(f"{line['id']}'s segments end at {at}, not at its last station {names[-1]}")
        for before, after in zip(segments, segments[1:]):
            if before.get("tracks") == after.get("tracks"):
                problems.append(f"{line['id']} has two stretches of {before.get('tracks')} tracks in a row at {before.get('to')}: one stretch")
    return problems


def pair_tracks(line):
    """{(station, next station): tracks} for each two neighbours of the
    line, from its segments."""
    names = stations_of(line)
    out = {}
    for segment in line["segments"]:
        if segment.get("from") in names and segment.get("to") in names:
            a, b = names.index(segment["from"]), names.index(segment["to"])
            for index in range(a, b):
                out[(names[index], names[index + 1])] = segment.get("tracks")
    return out


def check_sale(contract):
    """A line recorded as for sale: the stretch sold is the line's own,
    each of its stations has a platform track count, and it is laid on
    two tracks only where every stretch of it has two."""
    problems = []
    for line in contract["lines"]:
        sale = line.get("sale")
        if sale is None:
            continue
        names = stations_of(line)
        if sale.get("from") not in names or sale.get("to") not in names or sale.get("from") == sale.get("to"):
            problems.append(f"{line['id']} is sold from {sale.get('from')} to {sale.get('to')}, not two of its stations")
            continue
        sold = stretch(line, sale["from"], sale["to"])
        if sorted(sale.get("platform_tracks", {})) != sorted(sold):
            problems.append(f"{line['id']}'s platform_tracks are not exactly the stations sold ({sale['from']} to {sale['to']})")
        tracks = {count for pair, count in pair_tracks(line).items() if pair[0] in sold and pair[1] in sold}
        if sale.get("mixed"):
            # Decision 1363: laid from its track profile, two tracks where
            # the stretch has two and one where it has one.
            if sale.get("double_track") or tracks != {1, 2}:
                problems.append(
                    f"{line['id']} is recorded as sold on one and two tracks (mixed) "
                    f"but its stretches between {sale['from']} and {sale['to']} have {sorted(tracks)} tracks")
            if f"tra:{line['id']}" not in contract["game"]["track_profiles"]:
                problems.append(f"{line['id']} is recorded as sold on one and two tracks (mixed) but game.track_profiles does not have tra:{line['id']}")
            continue
        expected = {2} if sale.get("double_track") else {1}
        if tracks != expected:
            problems.append(
                f"{line['id']} is recorded as sold on {'two tracks' if sale.get('double_track') else 'one track'} "
                f"but its stretches between {sale['from']} and {sale['to']} have {sorted(tracks)} tracks")
    return problems


def check_pronunciation(contract):
    """The reading notes name stations of the contract, in phonetic
    letters only, and no station is in two of the Japanese lists."""
    problems = []
    every = {name for line in contract["lines"] for name in stations_of(line)}
    spoken = contract["pronunciation"]
    seen = set()
    for entry in spoken["zh_watch"]:
        if entry["name"] not in every:
            problems.append(f"zh_watch names {entry['name']}, not a station of the contract")
        if entry["name"] in seen:
            problems.append(f"zh_watch lists {entry['name']} twice")
        seen.add(entry["name"])
        if not BOPOMOFO.match(entry.get("bopomofo") or ""):
            problems.append(f"zh_watch gives {entry['name']} the reading {entry.get('bopomofo')!r}, not Bopomofo")
    if spoken.get("ja_policy") not in JA_POLICIES:
        problems.append(f"ja_policy is {spoken.get('ja_policy')!r}, not one of {sorted(JA_POLICIES)}")
    seen = set()
    for entry in spoken["ja_candidates"]:
        if entry["name"] not in every:
            problems.append(f"ja_candidates names {entry['name']}, not a station of the contract")
        if entry["name"] in seen:
            problems.append(f"ja_candidates lists {entry['name']} twice")
        seen.add(entry["name"])
        if not HIRAGANA.match(entry.get("onyomi") or ""):
            problems.append(f"ja_candidates gives {entry['name']} the reading {entry.get('onyomi')!r}, not hiragana")
        if entry.get("kunyomi") is not None and not HIRAGANA.match(entry["kunyomi"]):
            problems.append(f"ja_candidates gives {entry['name']} the reading {entry['kunyomi']!r}, not hiragana")
    for name in spoken["ja_needs_reading"]:
        if name not in every:
            problems.append(f"ja_needs_reading names {name}, not a station of the contract")
        if name in seen:
            problems.append(f"{name} is in two of the Japanese reading lists")
        seen.add(name)
    return problems


def check_planned(contract):
    """What later waves add: each depot stands at a station of every line
    it serves, each timetable file is one line's, and none comes before
    the wave of its line."""
    problems = []
    lines = {line["id"]: line for line in contract["lines"]}
    for depot in contract["planned"]["depots"]:
        where = f"planned depot {depot.get('name')}"
        waves = []
        for line_id in depot.get("serves", []):
            if line_id not in lines:
                problems.append(f"{where} serves {line_id}, not a line of the contract")
            elif depot.get("at") not in stations_of(lines[line_id]):
                problems.append(f"{where} is at {depot.get('at')}, not a station of {line_id}")
            else:
                waves.append(lines[line_id]["wave"])
        if not depot.get("serves"):
            problems.append(f"{where} serves no line")
        sidings = depot.get("sidings", [])
        if len(sidings) != 2 or not all(isinstance(n, int) and n > 0 for n in sidings) or sidings[0] > sidings[1]:
            problems.append(f"{where} has sidings {sidings!r}, not a least and a most")
        if waves and depot.get("wave") not in waves:
            problems.append(f"{where} is wave {depot.get('wave')}, not the wave of a line it serves ({sorted(set(waves))})")
    files = set()
    for entry in contract["planned"]["timetables"]:
        line = lines.get(entry.get("line"))
        if line is None:
            problems.append(f"planned timetable {entry.get('file')} is of {entry.get('line')}, not a line of the contract")
        elif line.get("sale") is not None or line["wave"] != entry.get("wave"):
            problems.append(f"planned timetable {entry.get('file')} is of {line['id']}, already for sale or of another wave")
        if entry.get("file") in files or not re.match(r"^tra-[a-z-]+-schedule\.json$", entry.get("file") or ""):
            problems.append(f"planned timetable {entry.get('file')!r} is listed twice or not named tra-<line>-schedule.json")
        files.add(entry.get("file"))
    return problems


# MARK: - The game's files

def load_game(railways=RAILWAYS, manifest=CAB_MANIFEST):
    """The bundled files the contract is checked against."""
    def read(name):
        with open(os.path.join(railways, name), encoding="utf-8") as f:
            return json.load(f)

    with open(manifest, encoding="utf-8") as f:
        cab = json.load(f)
    return {
        "tra": read("tra.json"),
        "names": read("station_names.json")["systems"][SYSTEM],
        "info": read("tra_station_info.json"),
        "sections": read("tra_track_sections.json")["pairs"],
        "overtake": read("tra_overtake_tracks.json")["stations"],
        "branch_runs": read("tra_branch_runs.json")["lines"],
        "map_stations": read("track_stations.geojson")["features"],
        "cab": cab["entries"],
        "files": sorted(os.listdir(railways)),
    }


def data_key(name, aliases):
    """The name the station data files have a station by: the contract's
    alias of it (新城 (太魯閣) is 新城 there), else its own."""
    return aliases.get(name, name)


def by_station(table, name, aliases):
    """`table`'s entry for the station, whichever of 臺 and 台 it is
    written with there."""
    key = data_key(name, aliases)
    for spelling in (key, key.replace("臺", "台"), key.replace("台", "臺")):
        if spelling in table:
            return table[spelling]
    return None


def section_key(first, second, aliases):
    """`tra_track_sections.json`'s key of two neighbours: their names as
    the timetable writes them (臺), sorted, joined by |."""
    return "|".join(sorted(data_key(name, aliases).replace("台", "臺") for name in (first, second)))


def metres(lat1, lon1, lat2, lon2):
    return math.hypot((lat1 - lat2) * 111_320, (lon1 - lon2) * 111_320 * math.cos(math.radians(lat1)))


def check_lines_in_game(contract, game):
    """Station order, kilometres, places, codes, names and passing tracks
    are the game's own."""
    problems = []
    aliases = contract["station_data_aliases"]
    tra = {line["id"]: line for line in game["tra"]["lines"]}
    places = {}
    for feature in game["map_stations"]:
        properties = feature["properties"]
        if properties.get("sys") == SYSTEM:
            places[(properties["lineId"], properties["name"])] = feature["geometry"]["coordinates"]
    unnamed = []
    for line in contract["lines"]:
        theirs = tra.get(line["id"])
        if theirs is None:
            problems.append(f"tra.json has no line {line['id']}")
            continue
        order = [station["name"] for station in theirs["stations"]]
        if order != stations_of(line):
            problems.append(f"{line['id']}'s stations are {stations_of(line)}; tra.json has {order}")
            continue
        for station, real in zip(line["stations"], theirs["stations"]):
            name = station["name"]
            where = f"{line['id']} {name}"
            if round(real["d"], 2) != station["km"]:
                problems.append(f"{where} is at {station['km']} km; tra.json has {round(real['d'], 2)}")
            place = places.get((line["id"], name))
            if place is None:
                problems.append(f"{where} is not on the map (track_stations.geojson)")
            elif [station["lon"], station["lat"]] != place:
                problems.append(f"{where} is at {station['lat']}, {station['lon']}; the map has it at {place[1]}, {place[0]}")
            elif metres(station["lat"], station["lon"], real["lat"], real["lon"]) > PLACE_TOLERANCE_M:
                problems.append(f"{where} is more than {PLACE_TOLERANCE_M:g} m from its place in tra.json")
            info = by_station(game["info"], name, aliases)
            if info is None or info.get("id") != station["code"]:
                problems.append(f"{where} has code {station['code']}; tra_station_info.json has {info and info.get('id')}")
            named = game["names"].get(name)
            if station.get("names_pending"):
                unnamed.append(name)
                if named is not None:
                    problems.append(f"{where} is recorded as having no names in the game, but station_names.json has {named}: drop names_pending")
            elif named is None:
                problems.append(f"{where} has no names in station_names.json: mark it names_pending")
            elif (named.get("en"), named.get("ja")) != (station["en"], station["ja"]):
                problems.append(f"{where} is {station['en']} / {station['ja']}; station_names.json has {named.get('en')} / {named.get('ja')}")
            overtake = by_station(game["overtake"], name, aliases) or {}
            counts = [len(tracks) for tracks in overtake.get("dirs", {}).values()]
            if (max(counts) if counts else None) != station.get("passing_tracks"):
                problems.append(f"{where} has passing_tracks {station.get('passing_tracks')}; tra_overtake_tracks.json gives {max(counts) if counts else None}")
    recorded = contract["game"]["stations_without_names"]
    if sorted(set(unnamed)) != sorted(recorded):
        problems.append(f"game.stations_without_names is {sorted(recorded)}; the stations marked names_pending are {sorted(set(unnamed))}")
    return problems


def check_tracks_in_game(contract, game):
    """Every two neighbours have the tracks the game's measured sections
    give them, and lie as far apart along the line as the track is long."""
    problems = []
    aliases = contract["station_data_aliases"]
    for line in contract["lines"]:
        by_name = {station["name"]: station for station in line["stations"]}
        partly = {}
        for segment in line["segments"]:
            if "partly" in segment:
                partly[(segment["from"], segment["to"])] = segment["partly"]
        for (first, second), tracks in pair_tracks(line).items():
            section = game["sections"].get(section_key(first, second, aliases))
            where = f"{line['id']} {first}–{second}"
            if section is None:
                problems.append(f"{where} is not in tra_track_sections.json")
                continue
            if section["tracks"] != tracks:
                problems.append(f"{where} has {tracks} tracks; tra_track_sections.json has {section['tracks']}")
            along = by_name[second]["km"] - by_name[first]["km"]
            if abs(along - section["lengthM"] / 1000) > LENGTH_TOLERANCE_KM:
                problems.append(f"{where} is {along:.2f} km along the line but its track is {section['lengthM']} m long")
            note = partly.get((first, second))
            if note is not None and note.get("parallel_fraction") != section.get("parallelFrac"):
                problems.append(
                    f"{where} is recorded as double for {note.get('parallel_fraction')} of its way; "
                    f"tra_track_sections.json has {section.get('parallelFrac')}")
        for first, second in partly:
            if (first, second) not in pair_tracks(line):
                problems.append(f"{line['id']} {first}–{second} is partly double but not two neighbours: say it of one pair")
    return problems


def check_sale_in_game(contract, game):
    """A line recorded as for sale has runs in the game, between the
    stations and on the platform tracks recorded; one that is not has
    none. A timetable file planned for a line not yet for sale is in the
    game exactly when `game.timetables_bundled` says so (decision 1402:
    the South-Link Line's was bundled before the line goes on sale), and
    that list names only planned timetables, so a line put on sale drops
    its file from both."""
    problems = []
    runs = {line["network"]: line for line in game["branch_runs"]}
    for line in contract["lines"]:
        sale = line.get("sale")
        theirs = runs.get(line["id"])
        if sale is None:
            if theirs is not None:
                problems.append(f"{line['id']} has runs in tra_branch_runs.json but no sale in the contract: record it (wave 0)")
            continue
        if theirs is None:
            problems.append(f"{line['id']} is recorded as for sale but tra_branch_runs.json has no runs of it")
            continue
        sold = stretch(line, sale["from"], sale["to"])
        if stations_of(line).index(sale["from"]) > stations_of(line).index(sale["to"]):
            sold.reverse()
        if theirs["stops"] != sold:
            problems.append(f"{line['id']} is recorded as sold along {sold}; tra_branch_runs.json has {theirs['stops']}")
        if theirs.get("tracks") != sale.get("platform_tracks"):
            problems.append(f"{line['id']}'s platform_tracks are not tra_branch_runs.json's tracks")
    bundled = contract["game"]["timetables_bundled"]
    planned = [entry["file"] for entry in contract["planned"]["timetables"]]
    for file in planned:
        if file in game["files"] and file not in bundled:
            problems.append(
                f"{file} is planned but already in the game: record the line's sale and drop it from planned, "
                "or list it in game.timetables_bundled while the line is not for sale")
        elif file not in game["files"] and file in bundled:
            problems.append(f"game.timetables_bundled lists {file}, which is not in the game")
    for file in bundled:
        if bundled.count(file) > 1:
            problems.append(f"game.timetables_bundled lists {file} {bundled.count(file)} times")
        if file not in planned:
            problems.append(f"game.timetables_bundled lists {file}, not a planned timetable: a line for sale drops it from both")
    return problems


def check_neighbours_in_game(contract, game):
    """Where the contract's lines meet the TRA's other lines, and which of
    its stations another railway has a station of the same name as."""
    problems = []
    mine = set(line_ids(contract))
    every = {name for line in contract["lines"] for name in stations_of(line)}
    places = {}
    for line in game["tra"]["lines"]:
        for station in line["stations"]:
            places.setdefault(station["name"], {})[line["id"]] = (station["lat"], station["lon"])
    found = []
    for line in contract["lines"]:
        for name in stations_of(line):
            others = [other for other in places.get(name, {}) if other not in mine]
            if others:
                found.append({"name": name, "line": line["id"], "meets": others})
            here = places.get(name, {}).get(line["id"])
            for other, there in places.get(name, {}).items():
                if here is not None and there != here:
                    problems.append(f"{name} is at {here} on {line['id']} and at {there} on {other} in tra.json: two stations of one name")
    if found != contract["junctions_outside"]:
        problems.append(f"junctions_outside is not what tra.json gives: {json.dumps(found, ensure_ascii=False)}")
    homonyms = {}
    for feature in game["map_stations"]:
        properties = feature["properties"]
        if properties.get("sys") != SYSTEM and properties.get("name") in every:
            homonyms.setdefault(properties["name"], set()).add(properties["sys"])
    homonyms = {name: sorted(systems) for name, systems in sorted(homonyms.items())}
    if homonyms != contract["homonyms"]:
        problems.append(f"homonyms is not what the map gives: {json.dumps(homonyms, ensure_ascii=False)}")
    return problems


def shown(english):
    """An English name as the game shows it (`RealRailways.Station.shown`):
    two names the data tells apart by a suffix (中里 "Zhongli_Yilan")
    show it in brackets, "Zhongli (Yilan)"."""
    if "_" not in english:
        return english
    name, suffix = english.split("_", 1)
    return f"{name} ({suffix.replace('_', ' ')})"


def check_cab_audio(contract, game):
    """Every station has its recorded name in each language the game has
    recordings in, and the English one says the English name as the game
    shows it (or the station's `audio_en`, where it is said another way)."""
    problems = []
    languages = sorted({entry["language"] for entry in game["cab"]})
    if languages != contract["game"]["cab_audio_languages"]:
        problems.append(f"game.cab_audio_languages is {contract['game']['cab_audio_languages']}; the recordings are in {languages}")
    spoken = {(entry["stationKey"], entry["language"]): entry["writtenText"] for entry in game["cab"]}
    for line in contract["lines"]:
        for station in line["stations"]:
            name = station["name"]
            for language in languages:
                if (name, language) not in spoken:
                    problems.append(f"{line['id']} {name} has no {language} recording")
            english = spoken.get((name, "en-US"))
            expected = station.get("audio_en", shown(station["en"]))
            if english is not None and english != expected:
                problems.append(f"{line['id']} {name}'s English recording says {english!r}, not {expected!r}")
            mandarin = spoken.get((name, "zh-TW"))
            if mandarin is not None and mandarin != name:
                problems.append(f"{line['id']} {name}'s Mandarin recording says {mandarin!r}")
    return problems


# MARK: - The game's Swift source

def read_swift(name, folder=PRESENTATION):
    with open(os.path.join(folder, name), encoding="utf-8") as f:
        return f.read()


def string_constants(swift):
    """`static let name = "value"` of a source: {name: value}."""
    return dict(re.findall(r"^\s*(?:public |private |fileprivate )?static let (\w+) = \"([^\"\n]*)\"\s*$", swift, re.M))


def block(swift, opening, closing, what):
    """The text between the line `opening` matches and the next line that
    is exactly `closing`; a source without it changed shape."""
    match = re.search(opening + r"\n(.*?)\n" + closing + r"[ \t]*$", swift, re.S | re.M)
    if not match:
        raise ValueError(f"{what} is not declared as it was")
    return match.group(1)


def resolved(expression, constants):
    """A string literal's value, or the constant an expression names
    (`yilanNetwork`, `RealBranchLine.yilanLine`)."""
    expression = expression.strip()
    literal = re.fullmatch(r"\"([^\"]*)\"", expression)
    if literal:
        return literal.group(1)
    name = expression.rsplit(".", 1)[-1]
    if name not in constants:
        raise ValueError(f"{expression} is not a string or a constant this tool can follow")
    return constants[name]


def sale_names(swift):
    """`RealBranchLine.names`: {network: (English, Chinese)}."""
    constants = string_constants(swift)
    body = block(swift, r"    static let names: \[String: \(english: String, chinese: String\)\] = \[", r"    \]", "RealBranchLine.names")
    out = {}
    for row in body.splitlines():
        row = row.strip()
        if not row or row.startswith("//"):
            continue
        entry = re.fullmatch(r"(\"[^\"]*\"|\w+): \(\"([^\"]*)\", \"([^\"]*)\"\),?", row)
        if not entry:
            raise ValueError(f"RealBranchLine.names has a row this tool cannot read: {row}")
        out[resolved(entry.group(1), constants)] = (entry.group(2), entry.group(3))
    if not out:
        raise ValueError("RealBranchLine.names is empty")
    return out


def double_track(swift):
    """`RealBranchLine.doubleTrack`'s networks, sorted."""
    constants = string_constants(swift)
    match = re.search(r"static let doubleTrack: Set<String> = \[([^\]\n]*)\]", swift)
    if not match:
        raise ValueError("RealBranchLine.doubleTrack is not declared as it was")
    return sorted(resolved(item, constants) for item in match.group(1).split(",") if item.strip())


def japanese_line_names(swift):
    """`RealBranchLine.japaneseNames`' keys: `system|line`."""
    body = block(swift, r"    static let japaneseNames: \[String: String\] = \[", r"    \]", "RealBranchLine.japaneseNames")
    keys = re.findall(r"^\s*\"([^\"|]+\|[^\"]+)\":", body, re.M)
    if not keys:
        raise ValueError("RealBranchLine.japaneseNames is empty")
    return keys


def track_profiles(swift):
    """The line ids `RealLineTrackProfile`'s declared profiles name."""
    if "static let declared = [" not in swift:
        raise ValueError("RealLineTrackProfile.declared is not declared as it was")
    out = []
    for lines in re.findall(r"RealLineTrackProfile\(lines: \[([^\]\n]*)\], segments:", swift):
        out += re.findall(r"\"([^\"]+)\"", lines)
    if not out:
        raise ValueError("RealLineTrackProfile declares no profile")
    return out


def depots(swift, constants):
    """`RealLineDepotSite`s by the line they are of: {line id: [names]}."""
    out = {}
    for name, line in re.findall(r"static let (\w+) = RealLineDepotSite\(\s*line: ([^,\n]+),", swift):
        out.setdefault(resolved(line, constants), []).append(name)
    if not out:
        raise ValueError("RealLineDepot declares no depot")
    return out


def spoken_overrides(swift):
    """`CabAnnouncerPronunciation`'s tables: {"zh" | "ja" | "en": {name:
    spoken form}}, the Kansai stations' rows spread over the Japanese and
    English tables as `withKansai` spreads them."""
    def rows(body):
        return dict(re.findall(r"^\s*\"([^\"]+)\": \"([^\"]*)\",", body, re.M))

    head = r"    private static let %s: \[String: String\] = %s\["
    out = {
        "zh": rows(block(swift, head % ("traditionalChineseOverrides", ""), r"    \]", "traditionalChineseOverrides")),
        "ja": rows(block(swift, head % ("japaneseOverrides", r"withKansai\("), r"    \], japanese: true\)", "japaneseOverrides")),
        "en": rows(block(swift, head % ("englishOverrides", r"withKansai\("), r"    \], japanese: false\)", "englishOverrides")),
    }
    kansai = block(swift, r"    private static let kansai: \[\(zh: String, ja: String, en: String, japanese: String, english: String\)\] = \[", r"    \]", "kansai")
    for zh, ja, en, japanese, english in re.findall(r"^\s*\(\"([^\"]*)\", \"([^\"]*)\", \"([^\"]*)\", \"([^\"]*)\", \"([^\"]*)\"\),", kansai, re.M):
        for key in (zh, ja, en):
            if key != japanese:
                out["ja"][key] = japanese
            if key != english:
                out["en"][key] = english
    if not out["zh"] or not out["ja"]:
        raise ValueError("CabAnnouncerPronunciation's tables are empty")
    return out


def station_key_aliases(swift):
    """`RealStationData.stationKey`'s aliases: {normalized name: the name
    the data files have}."""
    body = block(swift, r"    private static func stationKey\(_ name: String\) -> String \{", r"    \}", "RealStationData.stationKey")
    return dict(re.findall(r"case \"([^\"]+)\": return \"([^\"]+)\"", body))


def load_swift(folder=PRESENTATION):
    """What the game's source says of the contract's lines."""
    acquisition = read_swift("RealLineAcquisition.swift", folder)
    return {
        "names": sale_names(acquisition),
        "double_track": double_track(acquisition),
        "japanese_line_names": japanese_line_names(acquisition),
        "track_profiles": track_profiles(read_swift("RealLineTrackProfile.swift", folder)),
        "depots": depots(read_swift("RealLineDepot.swift", folder), string_constants(acquisition)),
        "spoken": spoken_overrides(read_swift("CabAnnouncerPronunciation.swift", folder)),
        "aliases": station_key_aliases(read_swift("RealStationData.swift", folder)),
    }


def is_tra(line_id, contract):
    """Whether a line id of the source is one of the TRA's: `tra:PINGXI`,
    `tra_sched|PINGXI`, or a contract line's bare id."""
    return line_id.startswith(("tra:", f"{SYSTEM}|", f"{SYSTEM}:")) or line_id in line_ids(contract)


def check_sale_in_swift(contract, swift):
    """The lines for sale, those laid double, their names, and the track
    profiles, Japanese line names and depots the TRA's lines have are
    what the contract's `game` section records."""
    problems = []
    game = contract["game"]
    if sorted(swift["names"]) != sorted(game["on_sale"]):
        problems.append(f"game.on_sale is {sorted(game['on_sale'])}; RealBranchLine.names sells {sorted(swift['names'])}")
    if swift["double_track"] != sorted(game["double_track"]):
        problems.append(f"game.double_track is {sorted(game['double_track'])}; RealBranchLine.doubleTrack is {swift['double_track']}")
    for line in contract["lines"]:
        sale, sold = line.get("sale"), swift["names"].get(line["id"])
        if sale is None and sold is not None:
            problems.append(f"{line['id']} is for sale in the game ({sold[0]}) but the contract records no sale: record it and move it to wave 0")
        elif sale is not None and sold is None:
            problems.append(f"{line['id']} is recorded as for sale but RealBranchLine.names does not sell it")
        elif sale is not None:
            if sold != (line["en"], line["zh"]):
                problems.append(f"{line['id']} is {line['en']} / {line['zh']}; the game sells it as {sold[0]} / {sold[1]}")
            if sale.get("double_track") != (line["id"] in swift["double_track"]):
                problems.append(f"{line['id']}'s sale.double_track is {sale.get('double_track')}; RealBranchLine.doubleTrack says otherwise")
    profiles = sorted(line_id for line_id in swift["track_profiles"] if is_tra(line_id, contract))
    if profiles != sorted(game["track_profiles"]):
        problems.append(f"game.track_profiles is {game['track_profiles']}; RealLineTrackProfile declares {profiles} of the TRA's")
    japanese = sorted(key for key in swift["japanese_line_names"] if is_tra(key, contract))
    if japanese != sorted(game["japanese_line_names"]):
        problems.append(f"game.japanese_line_names is {game['japanese_line_names']}; RealBranchLine.japaneseNames has {japanese} of the TRA's")
    yards = {line_id: names for line_id, names in swift["depots"].items() if is_tra(line_id, contract)}
    if yards != game["depots"]:
        problems.append(f"game.depots is {json.dumps(game['depots'], ensure_ascii=False)}; RealLineDepot has {json.dumps(yards, ensure_ascii=False)}")
    return problems


def check_spoken_in_swift(contract, swift):
    """The contract's stations the announcer says another way than they
    are written, in each language, are those the `game` section records:
    a new table row of another map's station of the same spelling (or a
    Taiwan one added) shows here."""
    problems = []
    names = {"zh": set(), "ja": set(), "en": set()}
    for line in contract["lines"]:
        for station in line["stations"]:
            names["zh"].add(station["name"])
            # A save may bear any of the three display names.
            names["ja"] |= {station["name"], station["ja"]}
            names["en"] |= {station["name"], station["en"]}
    for language in ("zh", "ja", "en"):
        found = {name: spoken for name, spoken in sorted(swift["spoken"][language].items()) if name in names[language]}
        recorded = contract["game"][f"{language}_spoken"]
        if found != recorded:
            problems.append(
                f"game.{language}_spoken is {json.dumps(recorded, ensure_ascii=False)}; "
                f"CabAnnouncerPronunciation says {json.dumps(found, ensure_ascii=False)}")
    return problems


def check_aliases_in_swift(contract, swift):
    """The names the station data files have a station by are the ones
    `RealStationData` reads them by."""
    problems = []
    recorded = contract["station_data_aliases"]
    every = {name for line in contract["lines"] for name in stations_of(line)}
    for name, key in recorded.items():
        if name not in every:
            problems.append(f"station_data_aliases names {name}, not a station of the contract")
        if swift["aliases"].get(normalized(name)) != key:
            problems.append(f"station_data_aliases reads {name} as {key}; RealStationData.stationKey gives {swift['aliases'].get(normalized(name))}")
    for name in sorted(every):
        if normalized(name) in swift["aliases"] and name not in recorded:
            problems.append(f"RealStationData.stationKey reads {name} as {swift['aliases'][normalized(name)]}; station_data_aliases does not say so")
    return problems


# MARK: - Every check, and the ledger

def check_everything(contract=None, game=None, swift=None):
    contract = load_contract() if contract is None else contract
    problems = []
    for check in (check_shape, check_stations, check_shared, check_segments, check_sale, check_pronunciation, check_planned):
        problems += check(contract)
    if problems:
        # The checks against the game read what these have just refused.
        return problems
    game = load_game() if game is None else game
    swift = load_swift() if swift is None else swift
    for check in (check_lines_in_game, check_tracks_in_game, check_sale_in_game, check_neighbours_in_game, check_cab_audio):
        problems += check(contract, game)
    for check in (check_sale_in_swift, check_spoken_in_swift, check_aliases_in_swift):
        problems += check(contract, swift)
    return problems


def ledger(contract):
    """The contract beside the game, a Markdown table of the lines and a
    list of what the game does not have yet."""
    rows = ["| 線 | 站數 | 里程 | 股道 | 遊戲現況 | 分波 |", "|---|---:|---:|---|---|---:|"]
    for line in contract["lines"]:
        stations = line["stations"]
        single = sum(stations_km(line, s) for s in line["segments"] if s["tracks"] == 1)
        double = sum(stations_km(line, s) for s in line["segments"] if s["tracks"] == 2)
        tracks = "、".join(part for part in (f"雙 {double:.1f} km" if double else "", f"單 {single:.1f} km" if single else "") if part)
        sale = line.get("sale")
        if sale:
            laid = "單雙線混合" if sale.get("mixed") else "雙線" if sale["double_track"] else "單線"
            state = f"已開賣 `{sale['network']}`（{sale['from']}–{sale['to']}，鋪{laid}）"
        else:
            state = "未開賣（站、線形、股道資料已在遊戲裡）"
        rows.append(f"| {line['zh']}（{stations[0]['name']}–{stations[-1]['name']}） | {len(stations)} | {stations[-1]['km'] - stations[0]['km']:.1f} km | {tracks} | {state} | {line['wave']} |")
    game = contract["game"]
    notes = [
        f"- 沒有英文、日文站名的站：{'、'.join(game['stations_without_names'])}",
        f"- 台鐵線的混合單雙線宣告（`RealLineTrackProfile`）：{'、'.join(game['track_profiles']) or '沒有'}",
        f"- 台鐵線的日文線名（`RealBranchLine.japaneseNames`）：{'、'.join(game['japanese_line_names']) or '沒有（日文介面顯示英文線名）'}",
        f"- 台鐵線的車庫：{'；'.join(f'{line} {len(names)} 座' for line, names in game['depots'].items()) or '沒有'}",
        f"- 已先收進遊戲、路線未開賣的時刻表：{'、'.join(game['timetables_bundled']) or '沒有'}",
        f"- 預錄站名語音：{'、'.join(game['cab_audio_languages'])}（合約的站全部都有）",
        f"- 播報改讀（國語）：{'、'.join(f'{k}→{v}' for k, v in game['zh_spoken'].items()) or '沒有'}；日語：{'、'.join(f'{k}→{v}' for k, v in game['ja_spoken'].items()) or '沒有'}",
    ]
    return "\n".join(rows + [""] + notes)


def stations_km(line, segment):
    by_name = {station["name"]: station["km"] for station in line["stations"]}
    return by_name[segment["to"]] - by_name[segment["from"]]


def main(arguments):
    contract = load_contract()
    if arguments == ["--ledger"]:
        print(ledger(contract))
        return 0
    if arguments:
        print(__doc__)
        return 2
    problems = check_everything(contract)
    for problem in problems:
        print(problem)
    stations = {name for line in contract["lines"] for name in stations_of(line)}
    print(f"{len(contract['lines'])} lines, {len(stations)} stations: " + ("they agree with the game" if not problems else f"{len(problems)} problems"))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
