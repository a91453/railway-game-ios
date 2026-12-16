#!/usr/bin/env python3
"""Taiwan's eastern and southern lines' data contract (decision 1357):
`taiwan_east_south_lines.json` agrees with itself and with the game as it
is, and each check finds what it is there to find: a station twice on a
line, a shared station that is two, a name missing in one language, a
stretch of track marked wrong, a name the game has another way.

Standard library only; nothing is fetched.

    python3 -I -m unittest discover -s tools/taiwan-map
"""
import copy
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import taiwan_contracts as tc  # noqa: E402


def line(contract, line_id):
    return next(entry for entry in contract["lines"] if entry["id"] == line_id)


def station(contract, line_id, name):
    return next(entry for entry in line(contract, line_id)["stations"] if entry["name"] == name)


def segment(contract, line_id, first):
    return next(entry for entry in line(contract, line_id)["segments"] if entry["from"] == first)


def pending_south_link(contract):
    """`contract` with the South-Link Line as decision 1357 recorded it
    before decision 1601 put it on sale: wave 4, no sale, its depot and
    timetable planned, the timetable bundled ahead of the sale (decision
    1402), and none of it in the game's lists."""
    south = line(contract, "南迴線")
    south["sale"], south["wave"] = None, 4
    contract["planned"]["depots"] = [{"name": "枋寮留置線", "at": "枋寮", "serves": ["南迴線"], "sidings": [4, 6], "wave": 4}]
    contract["planned"]["timetables"] = [{"line": "南迴線", "file": "tra-south-link-schedule.json", "wave": 4}]
    game = contract["game"]
    game["on_sale"].remove("南迴線")
    game["track_profiles"].remove("tra:南迴線")
    del game["depots"]["tra:南迴線"]
    game["timetables_bundled"] = ["tra-south-link-schedule.json"]
    return contract


def game_before_the_south_link(game):
    """`game` as it was before decision 1601: no runs of the South-Link
    Line, its timetable file already bundled."""
    game["branch_runs"] = [entry for entry in game["branch_runs"] if entry["network"] != "南迴線"]
    return game


class Contract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.real = tc.load_contract()

    def setUp(self):
        self.contract = copy.deepcopy(self.real)

    def assertFinds(self, problems, *words):
        """One of `problems` has every one of `words`."""
        self.assertTrue(any(all(word in problem for word in words) for problem in problems), f"{words} not in {problems}")


class TheContractItself(Contract):
    """The file against itself, the game not read."""

    CHECKS = (tc.check_shape, tc.check_stations, tc.check_shared, tc.check_segments, tc.check_sale,
              tc.check_pronunciation, tc.check_planned)

    def test_it_agrees_with_itself(self):
        for check in self.CHECKS:
            self.assertEqual(check(self.contract), [], check.__name__)

    def test_its_lines_and_their_stations(self):
        counts = {entry["id"]: len(entry["stations"]) for entry in self.contract["lines"]}
        self.assertEqual(counts, {"宜蘭線": 27, "北迴線": 13, "臺東線": 27, "南迴線": 12,
                                  "PINGXI": 7, "NEIWAN": 13, "JIJI": 7, "SHALUN": 3})
        every = {name for entry in self.contract["lines"] for name in tc.stations_of(entry)}
        self.assertEqual(len(every), 105)
        self.assertEqual({entry["id"]: entry["kind"] for entry in self.contract["lines"] if entry["kind"] == "branch"},
                         {"PINGXI": "branch", "NEIWAN": "branch", "JIJI": "branch", "SHALUN": "branch"})
        # The round-island way joins end to end: Badu, Su'aoxin, Hualien, Taitung, Fangliao.
        self.assertEqual(tc.stations_of(line(self.contract, "宜蘭線"))[-1], "八堵")
        self.assertEqual(tc.stations_of(line(self.contract, "北迴線"))[0::12], ["花蓮", "蘇澳新"])
        self.assertEqual(tc.stations_of(line(self.contract, "臺東線"))[0::26], ["臺東", "花蓮"])
        self.assertEqual(tc.stations_of(line(self.contract, "南迴線"))[0::11], ["枋寮", "臺東"])

    def test_a_station_is_on_a_line_once(self):
        stations = line(self.contract, "北迴線")["stations"]
        stations.insert(3, copy.deepcopy(stations[1]))
        problems = tc.check_stations(self.contract)
        self.assertFinds(problems, "北迴線", "北埔", "on the line twice")
        self.assertFinds(problems, "北迴線", "the code 7010 of another station")

    def test_a_code_is_one_station_on_a_line(self):
        station(self.contract, "PINGXI", "十分")["code"] = "7331"
        self.assertFinds(tc.check_stations(self.contract), "PINGXI", "十分", "the code 7331 of another station")
        station(self.contract, "PINGXI", "十分")["code"] = "733"
        self.assertFinds(tc.check_stations(self.contract), "十分", "not four digits")

    def test_kilometres_rise_along_the_line(self):
        station(self.contract, "臺東線", "玉里")["km"] = 61.3
        self.assertFinds(tc.check_stations(self.contract), "臺東線", "玉里", "not past the station before it")

    def test_every_station_has_its_three_names(self):
        for entry in self.real["lines"]:
            for key in ("zh", "en", "ja"):
                self.assertTrue(entry[key].strip(), (entry["id"], key))
            for each in entry["stations"]:
                for key in ("name", "en", "ja"):
                    self.assertTrue(each[key].strip(), (entry["id"], each["name"], key))
        station(self.contract, "南迴線", "瀧溪")["ja"] = " "
        self.assertFinds(tc.check_stations(self.contract), "南迴線", "瀧溪", "no ja name")
        del station(self.contract, "JIJI", "車埕")["en"]
        self.assertFinds(tc.check_stations(self.contract), "JIJI", "車埕", "no en name")
        station(self.contract, "SHALUN", "沙崙")["name"] = ""
        self.assertFinds(tc.check_stations(self.contract), "SHALUN", "has no name")
        line(self.contract, "北迴線")["ja"] = ""
        self.assertFinds(tc.check_shape(self.contract), "北迴線", "no ja name")

    def test_an_english_name_is_ascii_and_a_place_is_in_taiwan(self):
        station(self.contract, "宜蘭線", "礁溪")["en"] = "礁溪"
        self.assertFinds(tc.check_stations(self.contract), "礁溪", "not in ASCII")
        station(self.contract, "宜蘭線", "礁溪")["lat"] = 34.8
        self.assertFinds(tc.check_stations(self.contract), "礁溪", "outside Taiwan")

    def test_the_stations_two_lines_share(self):
        self.assertEqual(tc.shared(self.contract), {
            "蘇澳新": ["宜蘭線", "北迴線"], "花蓮": ["北迴線", "臺東線"],
            "臺東": ["臺東線", "南迴線"], "三貂嶺": ["宜蘭線", "PINGXI"]})

    def test_a_shared_station_is_one_station(self):
        for key, value in (("code", "7001"), ("en", "Hualian"), ("ja", "花蓮駅"), ("lat", 23.9927), ("passing_tracks", 3)):
            contract = copy.deepcopy(self.real)
            station(contract, "臺東線", "花蓮")[key] = value
            self.assertFinds(tc.check_shared(contract), "花蓮", key, "臺東線", "北迴線")

    def test_the_list_of_shared_stations_is_the_lines_own(self):
        self.contract["shared_stations"].pop(0)
        self.assertFinds(tc.check_shared(self.contract), "蘇澳新", "shared_stations does not list it")
        self.contract["shared_stations"].append({"name": "池上", "lines": ["臺東線", "南迴線"]})
        self.assertFinds(tc.check_shared(self.contract), "池上", "not on two lines")
        contract = copy.deepcopy(self.real)
        contract["shared_stations"][1]["lines"].reverse()
        self.assertFinds(tc.check_shared(contract), "花蓮", "the lines' own lists")

    def test_one_code_is_one_name(self):
        station(self.contract, "JIJI", "集集")["code"] = "6070"
        self.assertFinds(tc.check_shared(self.contract), "code 6070", "池上", "集集")

    def test_the_taitung_lines_eight_stretches(self):
        stretches = [(each["from"], each["to"], each["tracks"]) for each in line(self.contract, "臺東線")["segments"]]
        self.assertEqual(stretches, [
            ("臺東", "山里", 2), ("山里", "東里", 1), ("東里", "玉里", 2), ("玉里", "三民", 1),
            ("三民", "瑞穗", 2), ("瑞穗", "光復", 1), ("光復", "壽豐", 2), ("壽豐", "花蓮", 1)])
        self.assertEqual([each["no_passing"] for each in line(self.contract, "臺東線")["segments"] if each["tracks"] == 1],
                         [["瑞和"], [], ["大富"], ["平和"]])

    def test_the_south_link_lines_one_double_stretch_is_part_of_a_pair(self):
        stretches = line(self.contract, "南迴線")["segments"]
        self.assertEqual([(each["from"], each["to"], each["tracks"]) for each in stretches],
                         [("枋寮", "枋野", 1), ("枋野", "大武", 2), ("大武", "臺東", 1)])
        self.assertEqual(stretches[1]["partly"], {"double": ["中央號誌", "古莊號誌"], "parallel_fraction": 0.739})
        self.assertEqual(stretches[0]["no_passing"], ["內獅"])
        self.assertIs(station(self.contract, "南迴線", "枋野")["passenger"], False)

    def test_the_lines_that_are_one_or_two_tracks_all_their_way(self):
        tracks = {entry["id"]: [each["tracks"] for each in entry["segments"]] for entry in self.contract["lines"]}
        self.assertEqual(tracks["宜蘭線"], [2])
        self.assertEqual(tracks["北迴線"], [2])
        self.assertEqual(tracks["PINGXI"], [1])
        self.assertEqual(tracks["JIJI"], [1])
        self.assertEqual(tracks["SHALUN"], [2])
        self.assertEqual(tracks["NEIWAN"], [2, 1])
        self.assertEqual(segment(self.contract, "NEIWAN", "竹中")["passing"], ["竹東", "九讚頭"])

    def test_stretches_leave_no_gap_and_run_forward(self):
        segments = line(self.contract, "臺東線")["segments"]
        segments[2]["from"] = "富里"
        self.assertFinds(tc.check_segments(self.contract), "臺東線", "starts at 富里, not at 東里")
        contract = copy.deepcopy(self.real)
        segment(contract, "臺東線", "光復")["to"] = "瑞穗"
        self.assertFinds(tc.check_segments(contract), "臺東線", "backwards")
        contract = copy.deepcopy(self.real)
        line(contract, "南迴線")["segments"].pop()
        self.assertFinds(tc.check_segments(contract), "南迴線", "end at 大武, not at its last station 臺東")
        contract = copy.deepcopy(self.real)
        segment(contract, "北迴線", "花蓮")["to"] = "立霧"
        self.assertFinds(tc.check_segments(contract), "北迴線", "a station the line does not have")

    def test_a_stretch_is_as_long_as_it_can_be(self):
        segments = line(self.contract, "北迴線")["segments"]
        segments[0]["to"] = "和平"
        segments.append({"from": "和平", "to": "蘇澳新", "tracks": 2})
        self.assertFinds(tc.check_segments(self.contract), "北迴線", "two stretches of 2 tracks in a row at 和平")

    def test_tracks_are_one_or_two(self):
        segment(self.contract, "SHALUN", "中洲")["tracks"] = 4
        self.assertFinds(tc.check_segments(self.contract), "SHALUN", "not 1 or 2")

    def test_a_single_stretch_says_where_trains_pass(self):
        segment(self.contract, "臺東線", "山里")["no_passing"] = []
        self.assertFinds(tc.check_segments(self.contract), "臺東線 山里–東里", "single track", "瑞和")
        contract = copy.deepcopy(self.real)
        # A line for sale passes where its platform tracks are (decision 1363).
        line(contract, "臺東線")["sale"]["platform_tracks"]["瑞和"] = 2
        self.assertFinds(tc.check_segments(contract), "臺東線 山里–東里", "single track")
        contract = copy.deepcopy(self.real)
        segment(contract, "北迴線", "花蓮")["passing"] = []
        self.assertFinds(tc.check_segments(contract), "北迴線", "double track and lists passing stations")
        contract = copy.deepcopy(self.real)
        segment(contract, "南迴線", "枋寮")["partly"] = {"double": ["a", "b"], "parallel_fraction": 0.5}
        self.assertFinds(tc.check_segments(contract), "南迴線", "cannot be partly double")
        contract = copy.deepcopy(self.real)
        segment(contract, "南迴線", "枋野")["partly"]["parallel_fraction"] = 1.0
        self.assertFinds(tc.check_segments(contract), "南迴線 枋野–大武", "partly double but does not say")

    def test_a_sold_branch_lines_passing_stations_are_its_platform_tracks(self):
        self.assertEqual(segment(self.contract, "PINGXI", "三貂嶺")["passing"], ["十分"])
        self.assertEqual(segment(self.contract, "JIJI", "二水")["passing"], ["濁水"])
        line(self.contract, "PINGXI")["sale"]["platform_tracks"]["平溪"] = 2
        self.assertFinds(tc.check_segments(self.contract), "PINGXI", "single track", "平溪")

    def test_a_sale_is_of_the_lines_own_stations_and_tracks(self):
        self.assertEqual(tc.stretch(line(self.contract, "NEIWAN"), "竹中", "內灣")[0::8], ["竹中", "內灣"])
        line(self.contract, "NEIWAN")["sale"]["from"] = "新竹"
        problems = tc.check_sale(self.contract)
        self.assertFinds(problems, "NEIWAN", "platform_tracks are not exactly the stations sold")
        self.assertFinds(problems, "NEIWAN", "sold on one track", "[1, 2]")
        contract = copy.deepcopy(self.real)
        line(contract, "SHALUN")["sale"]["double_track"] = False
        self.assertFinds(tc.check_sale(contract), "SHALUN", "sold on one track", "[2]")
        # Decision 1363: the Taitung Line is sold on one and two tracks,
        # laid from its track profile.
        contract = copy.deepcopy(self.real)
        self.assertIs(line(contract, "臺東線")["sale"]["mixed"], True)
        line(contract, "臺東線")["sale"]["mixed"] = False
        self.assertFinds(tc.check_sale(contract), "臺東線", "sold on one track", "[1, 2]")
        contract = copy.deepcopy(self.real)
        contract["game"]["track_profiles"] = []
        self.assertFinds(tc.check_sale(contract), "臺東線", "mixed", "track_profiles")
        contract = copy.deepcopy(self.real)
        line(contract, "北迴線")["sale"]["mixed"] = True
        self.assertFinds(tc.check_sale(contract), "北迴線", "mixed", "[2]")
        contract = copy.deepcopy(self.real)
        line(contract, "JIJI")["sale"]["to"] = "日月潭"
        self.assertFinds(tc.check_sale(contract), "JIJI", "not two of its stations")

    def test_wave_0_is_a_line_for_sale(self):
        # Decision 1601: the South-Link Line, the last of the waves, is for sale.
        self.assertEqual({entry["id"]: entry["wave"] for entry in self.contract["lines"] if entry["wave"]}, {})
        line(self.contract, "南迴線")["wave"] = 4
        self.assertFinds(tc.check_shape(self.contract), "南迴線", "wave 4", "recorded")
        pending_south_link(self.contract)
        line(self.contract, "南迴線")["wave"] = 0
        self.assertFinds(tc.check_shape(self.contract), "南迴線", "wave 0")
        line(self.contract, "南迴線")["wave"] = 4
        line(self.contract, "JIJI")["sale"] = None
        self.assertFinds(tc.check_shape(self.contract), "JIJI", "wave 0")
        self.contract["lines"].append(copy.deepcopy(line(self.contract, "SHALUN")))
        self.assertFinds(tc.check_shape(self.contract), "SHALUN is listed 2 times")
        line(self.contract, "PINGXI")["kind"] = "tram"
        self.assertFinds(tc.check_shape(self.contract), "PINGXI", "kind")

    def test_readings_are_phonetic_and_of_the_contracts_stations(self):
        spoken = self.contract["pronunciation"]
        self.assertEqual(spoken["ja_policy"], "undecided")
        spoken["zh_watch"][0]["bopomofo"] = "long xi"
        self.assertFinds(tc.check_pronunciation(self.contract), "瀧溪", "not Bopomofo")
        spoken["zh_watch"].append({"name": "奮起湖", "bopomofo": "ㄈㄣˋ", "risk": ""})
        self.assertFinds(tc.check_pronunciation(self.contract), "zh_watch names 奮起湖")
        spoken["ja_candidates"][2]["onyomi"] = "池上"
        self.assertFinds(tc.check_pronunciation(self.contract), "池上", "not hiragana")
        spoken["ja_candidates"][3]["kunyomi"] = "ミズホ"
        self.assertFinds(tc.check_pronunciation(self.contract), "瑞穗", "not hiragana")
        spoken["ja_needs_reading"].append("鹿野")
        self.assertFinds(tc.check_pronunciation(self.contract), "鹿野 is in two of the Japanese reading lists")
        spoken["ja_policy"] = "romaji"
        self.assertFinds(tc.check_pronunciation(self.contract), "ja_policy")

    def test_what_later_waves_add(self):
        # Decision 1601: every wave's depots and timetables are in the
        # game; the South-Link Line's, as they were planned before it went
        # on sale, show what the checks refuse.
        self.assertEqual(self.contract["planned"], {"depots": [], "timetables": []})
        planned = pending_south_link(self.contract)["planned"]
        self.assertEqual(tc.check_planned(self.contract), [])
        self.assertEqual([depot["at"] for depot in planned["depots"]], ["枋寮"])
        self.assertEqual([entry["line"] for entry in planned["timetables"]], ["南迴線"])
        planned["depots"][0]["at"] = "池上站"
        self.assertFinds(tc.check_planned(self.contract), "枋寮留置線", "not a station of 南迴線")
        planned["depots"][0]["sidings"] = [6, 4]
        self.assertFinds(tc.check_planned(self.contract), "枋寮留置線", "not a least and a most")
        planned["depots"][0]["at"] = "枋寮"
        planned["depots"][0]["wave"] = 2
        self.assertFinds(tc.check_planned(self.contract), "枋寮留置線", "wave 2")
        planned["timetables"].append({"line": "臺東線", "file": "tra-taitung-schedule.json", "wave": 0})
        self.assertFinds(tc.check_planned(self.contract), "tra-taitung-schedule.json", "already for sale")
        planned["timetables"][0]["file"] = "south-link.json"
        self.assertFinds(tc.check_planned(self.contract), "south-link.json", "not named")


class TheContractAgainstTheGame(Contract):
    """The file against the bundled railway files and recordings."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.real_game = tc.load_game()

    def setUp(self):
        super().setUp()
        self.game = copy.deepcopy(self.real_game)

    def game_line(self, line_id):
        return next(entry for entry in self.game["tra"]["lines"] if entry["id"] == line_id)

    def test_it_agrees_with_the_game(self):
        self.assertEqual(tc.check_everything(self.contract, self.game), [])

    def test_a_station_order_that_is_not_the_games(self):
        stations = self.game_line("北迴線")["stations"]
        stations[4], stations[5] = stations[5], stations[4]
        self.assertFinds(tc.check_lines_in_game(self.contract, self.game), "北迴線's stations are", "tra.json has")
        self.game["tra"]["lines"] = [entry for entry in self.game["tra"]["lines"] if entry["id"] != "JIJI"]
        self.assertFinds(tc.check_lines_in_game(self.contract, self.game), "tra.json has no line JIJI")

    def test_a_kilometre_a_place_or_a_code_that_is_not_the_games(self):
        station(self.contract, "臺東線", "池上")["km"] = 42.5
        station(self.contract, "臺東線", "關山")["lat"] = 23.0457
        station(self.contract, "南迴線", "金崙")["code"] = "5211"
        station(self.contract, "北迴線", "和平")["passing_tracks"] = 2
        problems = tc.check_lines_in_game(self.contract, self.game)
        self.assertFinds(problems, "臺東線 池上", "42.5 km", "42.2")
        self.assertFinds(problems, "臺東線 關山", "the map has it at")
        self.assertFinds(problems, "南迴線 金崙", "code 5211", "5210")
        self.assertFinds(problems, "北迴線 和平", "passing_tracks 2", "3")

    def test_a_station_moved_in_the_game(self):
        for feature in self.game["map_stations"]:
            if feature["properties"]["name"] == "知本":
                feature["geometry"]["coordinates"] = [121.0615, 22.7105]
        self.assertFinds(tc.check_lines_in_game(self.contract, self.game), "南迴線 知本", "the map has it at 22.7105")

    def test_a_place_far_from_tra_json(self):
        self.game_line("JIJI")["stations"][4]["lat"] += 0.001
        self.assertFinds(tc.check_lines_in_game(self.contract, self.game), "JIJI 集集", "more than 50 m")

    def test_a_name_the_game_has_another_way(self):
        self.game["names"]["池上"]["en"] = "Chihshang"
        self.game["names"]["瑞穗"]["ja"] = "瑞穗"
        problems = tc.check_lines_in_game(self.contract, self.game)
        self.assertFinds(problems, "臺東線 池上", "Chishang", "Chihshang")
        self.assertFinds(problems, "臺東線 瑞穗", "瑞穂", "瑞穗")

    def test_the_station_the_game_has_no_names_of(self):
        # Decision 1360 named 新城 (太魯閣) and 枋野; 新馬 is left.
        self.assertEqual(self.contract["game"]["stations_without_names"], ["新馬"])
        for name in self.contract["game"]["stations_without_names"]:
            self.assertNotIn(name, self.game["names"])
        for name in ("新城 (太魯閣)", "枋野"):
            self.assertIn(name, self.game["names"])
        self.game["names"]["新馬"] = {"en": "Xinma", "ja": "新馬"}
        self.assertFinds(tc.check_lines_in_game(self.contract, self.game), "宜蘭線 新馬", "drop names_pending")
        del self.game["names"]["枋野"], self.game["names"]["大武"]
        self.assertFinds(tc.check_lines_in_game(self.contract, self.game), "南迴線 大武", "mark it names_pending")
        contract = copy.deepcopy(self.real)
        contract["game"]["stations_without_names"].remove("新馬")
        self.assertFinds(tc.check_lines_in_game(contract, self.real_game), "game.stations_without_names")

    def test_the_station_data_reads_xincheng_by_its_short_name(self):
        aliases = self.contract["station_data_aliases"]
        self.assertEqual(aliases, {"新城 (太魯閣)": "新城"})
        self.assertEqual(tc.by_station(self.game["info"], "新城 (太魯閣)", aliases)["id"], "7030")
        self.assertEqual(tc.by_station(self.game["info"], "臺東", aliases)["id"], "6000")
        self.assertEqual(tc.section_key("新城 (太魯閣)", "崇德", aliases), "崇德|新城")
        self.assertEqual(tc.section_key("山里", "台東", aliases), "山里|臺東")
        self.assertEqual(tc.normalized("新城　（太魯閣）"), "新城(太魯閣)")

    def test_tracks_that_are_not_the_games(self):
        self.game["sections"]["三民|玉里"]["tracks"] = 2
        self.game["sections"]["大武|枋野"]["parallelFrac"] = 0.9
        del self.game["sections"]["十分|大華"]
        self.game["sections"]["和仁|崇德"]["lengthM"] = 12000
        problems = tc.check_tracks_in_game(self.contract, self.game)
        self.assertFinds(problems, "臺東線 玉里–三民", "1 tracks", "has 2")
        self.assertFinds(problems, "南迴線 枋野–大武", "0.739", "0.9")
        self.assertFinds(problems, "PINGXI 大華–十分", "not in tra_track_sections.json")
        self.assertFinds(problems, "北迴線 崇德–和仁", "its track is 12000 m long")

    def test_every_pair_of_neighbours_has_its_tracks(self):
        pairs = sum(len(tc.pair_tracks(entry)) for entry in self.contract["lines"])
        self.assertEqual(pairs, 109 - 8)
        self.assertEqual(tc.pair_tracks(line(self.contract, "臺東線"))[("玉里", "三民")], 1)
        self.assertEqual(tc.pair_tracks(line(self.contract, "臺東線"))[("南平", "林榮新光")], 2)

    def test_the_lines_for_sale_have_the_games_runs(self):
        runs = {entry["network"]: entry for entry in self.game["branch_runs"]}
        self.assertEqual(runs["宜蘭線"]["stops"][0::26], ["八堵", "蘇澳"])
        self.assertEqual(runs["NEIWAN"]["stops"][0], "竹中")
        runs["JIJI"]["stops"].reverse()
        runs["PINGXI"]["tracks"]["十分"] = 3
        self.assertEqual(runs["北迴線"]["stops"][0::12], ["蘇澳新", "花蓮"])
        # Decision 1363: the Taitung Line, sold from Taitung to Hualien.
        self.assertEqual(runs["臺東線"]["stops"][0::26], ["臺東", "花蓮"])
        # Decision 1601: the South-Link Line, sold from Fangliao to Taitung.
        self.assertEqual(runs["南迴線"]["stops"][0::11], ["枋寮", "臺東"])
        # Its runs with the contract as it was before its sale.
        pending_south_link(self.contract)
        problems = tc.check_sale_in_game(self.contract, self.game)
        self.assertFinds(problems, "JIJI is recorded as sold along")
        self.assertFinds(problems, "PINGXI's platform_tracks")
        self.assertFinds(problems, "南迴線 has runs", "record it (wave 0)")
        self.game["branch_runs"] = [entry for entry in self.game["branch_runs"] if entry["network"] != "SHALUN"]
        self.assertFinds(tc.check_sale_in_game(self.contract, self.game), "SHALUN is recorded as for sale", "no runs")

    def test_a_timetable_bundled_before_its_line_is_for_sale(self):
        # Decision 1402: the South-Link timetable was in the game before
        # the line was for sale (decision 1601), as the game and the
        # contract were then.
        self.assertEqual(self.contract["game"]["timetables_bundled"], [])
        pending_south_link(self.contract)
        game_before_the_south_link(self.game)
        self.assertIn("tra-south-link-schedule.json", self.game["files"])
        self.assertIsNone(line(self.contract, "南迴線").get("sale"))
        self.assertEqual(tc.check_sale_in_game(self.contract, self.game), [])
        unlisted = copy.deepcopy(self.contract)
        unlisted["game"]["timetables_bundled"] = []
        self.assertFinds(tc.check_sale_in_game(unlisted, self.game),
                         "tra-south-link-schedule.json is planned but already in the game", "game.timetables_bundled")
        gone = copy.deepcopy(self.game)
        gone["files"].remove("tra-south-link-schedule.json")
        self.assertFinds(tc.check_sale_in_game(self.contract, gone),
                         "game.timetables_bundled lists tra-south-link-schedule.json, which is not in the game")
        self.contract["game"]["timetables_bundled"].append("tra-north-link-schedule.json")
        self.assertFinds(tc.check_sale_in_game(self.contract, self.game),
                         "tra-north-link-schedule.json, not a planned timetable")
        self.contract["game"]["timetables_bundled"] = ["tra-south-link-schedule.json"] * 2
        self.assertFinds(tc.check_sale_in_game(self.contract, self.game), "tra-south-link-schedule.json 2 times")

    def test_a_bundled_timetable_whose_line_goes_on_sale(self):
        # Selling the South-Link Line leaves its planned entry and bundled file behind until both are dropped.
        pending_south_link(self.contract)
        south = line(self.contract, "南迴線")
        south["sale"], south["wave"] = {"network": "南迴線", "from": "枋寮", "to": "臺東"}, 0
        self.assertFinds(tc.check_planned(self.contract), "tra-south-link-schedule.json", "already for sale")
        self.contract["planned"]["timetables"] = [
            entry for entry in self.contract["planned"]["timetables"] if entry["line"] != "南迴線"]
        self.assertFinds(tc.check_sale_in_game(self.contract, self.game),
                         "tra-south-link-schedule.json, not a planned timetable")

    def test_where_the_lines_meet_the_tras_others(self):
        meets = {(entry["name"], entry["line"]): entry["meets"] for entry in self.contract["junctions_outside"]}
        self.assertEqual(meets, {
            ("八堵", "宜蘭線"): ["縱貫線北段"], ("瑞芳", "宜蘭線"): ["SHENAO"], ("枋寮", "南迴線"): ["屏東線"],
            ("新竹", "NEIWAN"): ["縱貫線北段"], ("北新竹", "NEIWAN"): ["縱貫線北段"], ("竹中", "NEIWAN"): ["LIUJIA"],
            ("二水", "JIJI"): ["縱貫線南段"], ("中洲", "SHALUN"): ["縱貫線南段"]})
        self.game_line("屏東線")["stations"].pop()
        self.assertFinds(tc.check_neighbours_in_game(self.contract, self.game), "junctions_outside is not what tra.json gives")

    def test_one_name_is_one_place_on_the_tra(self):
        self.game_line("屏東線")["stations"][-1]["lat"] += 0.01
        self.assertFinds(tc.check_neighbours_in_game(self.contract, self.game), "枋寮", "two stations of one name")

    def test_another_railways_station_of_the_same_name(self):
        self.assertEqual(self.contract["homonyms"], {
            "新竹": ["thsr_sched"], "新莊": ["mrt"], "景美": ["mrt"], "沙崙": ["ntdlrt"], "頂埔": ["mrt", "sanying"]})
        self.game["map_stations"].append({"properties": {"sys": "krtc", "name": "三民"}, "geometry": {"coordinates": [120.3, 22.6]}})
        self.assertFinds(tc.check_neighbours_in_game(self.contract, self.game), "homonyms is not what the map gives", "三民")

    def test_every_station_has_its_recorded_name(self):
        self.assertEqual(self.contract["game"]["cab_audio_languages"], ["en-US", "zh-TW"])
        self.assertEqual(tc.shown("Zhongli_Yilan"), "Zhongli (Yilan)")
        self.assertEqual(tc.shown("Hualien"), "Hualien")
        self.game["cab"] = [entry for entry in self.game["cab"] if not (entry["stationKey"] == "瀧溪" and entry["language"] == "zh-TW")]
        for entry in self.game["cab"]:
            if entry["stationKey"] == "池上" and entry["language"] == "en-US":
                entry["writtenText"] = "Chihshang"
        problems = tc.check_cab_audio(self.contract, self.game)
        self.assertFinds(problems, "南迴線 瀧溪 has no zh-TW recording")
        self.assertFinds(problems, "臺東線 池上's English recording says 'Chihshang', not 'Chishang'")
        self.game["cab"].append({"stationKey": "花蓮", "language": "ja-JP", "writtenText": "花蓮"})
        self.assertFinds(tc.check_cab_audio(self.contract, self.game), "game.cab_audio_languages")

    def test_xinchengs_recording_says_its_name_another_way(self):
        self.assertEqual(station(self.contract, "北迴線", "新城 (太魯閣)")["audio_en"], "Xincheng, Taroko")
        del station(self.contract, "北迴線", "新城 (太魯閣)")["audio_en"]
        self.assertFinds(tc.check_cab_audio(self.contract, self.game), "新城 (太魯閣)", "'Xincheng, Taroko', not 'Xincheng (Taroko)'")


SWIFT_ACQUISITION = '''
    static let yilanNetwork = "宜蘭線"
    static let yilanLine = "tra:宜蘭線"

    static let japaneseNames: [String: String] = [
        "fksubway|K": "空港線",
        // Decision 1300: the Osaka Loop Line.
        "jrwest|O": "大阪環状線",
        "tra_sched|PINGXI": "平渓線",
    ]

    /// The lines on sale.
    static let names: [String: (english: String, chinese: String)] = [
        "PINGXI": ("Pingxi Line", "平溪線"),
        // The Yilan Line.
        yilanNetwork: ("Yilan Line", "宜蘭線"),
    ]

    static let doubleTrack: Set<String> = ["LIUJIA", yilanNetwork]
'''

SWIFT_PROFILES = '''
    static let nippoMainLine = RealLineTrackProfile(lines: ["jrkyushu:NP", "jrkyushu:NS"], segments: [
        TrackSegmentSpec(from: "小倉", to: "大分", tracks: 2),
    ])
    static let taitungLine = RealLineTrackProfile(lines: ["tra:臺東線"], segments: [
        TrackSegmentSpec(from: "臺東", to: "山里", tracks: 2),
    ])
    static let declared = [nippoMainLine, taitungLine]
'''

SWIFT_DEPOTS = '''
    static let hualien = RealLineDepotSite(
        line: "tra:北迴線", english: "Hualien Depot", chinese: "花蓮機務段",
        junction: (23.99, 121.60),
    )
    static let yilanDepot = RealLineDepotSite(
        line: RealBranchLine.yilanLine, english: "Yilan Yard", chinese: "宜蘭機務分段",
    )
    static let oe = RealLineDepotSite(
        line: "kumamotocity:A", english: "Oe", chinese: "大江",
    )
'''

SWIFT_SPOKEN = '''
    private static let traditionalChineseOverrides: [String: String] = [
        // Taiwan.
        "猴硐": "侯洞",
        "太麻里": "太麻李",
    ]

    private static let kansai: [(zh: String, ja: String, en: String, japanese: String, english: String)] = [
        ("姬島", "姫島", "Himejima", "ひめじま", "himejima"),
        ("深江", "深江", "Fukae", "深江", "fukae"),
    ]

    private static let japaneseOverrides: [String: String] = withKansai([
        "小倉": "こくら",
        "Misi": "ミシ",
    ], japanese: true)

    private static let englishOverrides: [String: String] = withKansai([
        "Misi": "mee-see",
    ], japanese: false)
'''

SWIFT_ALIASES = '''
    private static func stationKey(_ name: String) -> String {
        let key = RealRailways.normalized(name)
        switch key {
        case "新城(太魯閣)": return "新城"
        case "左營(舊城)": return "左營"
        default: return key
        }
    }
'''


class TheGamesSource(Contract):
    """What the tools read out of the game's Swift source."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.real_swift = tc.load_swift()

    def setUp(self):
        super().setUp()
        self.swift = copy.deepcopy(self.real_swift)

    def test_reading_the_lines_for_sale(self):
        self.assertEqual(tc.sale_names(SWIFT_ACQUISITION), {"PINGXI": ("Pingxi Line", "平溪線"), "宜蘭線": ("Yilan Line", "宜蘭線")})
        self.assertEqual(tc.double_track(SWIFT_ACQUISITION), ["LIUJIA", "宜蘭線"])
        self.assertEqual(tc.japanese_line_names(SWIFT_ACQUISITION), ["fksubway|K", "jrwest|O", "tra_sched|PINGXI"])
        self.assertEqual(tc.string_constants(SWIFT_ACQUISITION), {"yilanNetwork": "宜蘭線", "yilanLine": "tra:宜蘭線"})

    def test_reading_profiles_depots_readings_and_aliases(self):
        self.assertEqual(tc.track_profiles(SWIFT_PROFILES), ["jrkyushu:NP", "jrkyushu:NS", "tra:臺東線"])
        self.assertEqual(tc.depots(SWIFT_DEPOTS, tc.string_constants(SWIFT_ACQUISITION)),
                         {"tra:北迴線": ["hualien"], "tra:宜蘭線": ["yilanDepot"], "kumamotocity:A": ["oe"]})
        spoken = tc.spoken_overrides(SWIFT_SPOKEN)
        self.assertEqual(spoken["zh"], {"猴硐": "侯洞", "太麻里": "太麻李"})
        # A Kansai row's three names are each said its spoken form, but
        # the one that already is it.
        self.assertEqual(spoken["ja"], {"小倉": "こくら", "Misi": "ミシ", "姬島": "ひめじま", "姫島": "ひめじま",
                                        "Himejima": "ひめじま", "Fukae": "深江"})
        self.assertEqual(spoken["en"], {"Misi": "mee-see", "姬島": "himejima", "姫島": "himejima", "Himejima": "himejima",
                                        "深江": "fukae", "Fukae": "fukae"})
        self.assertEqual(tc.station_key_aliases(SWIFT_ALIASES), {"新城(太魯閣)": "新城", "左營(舊城)": "左營"})

    def test_source_that_changed_shape_is_an_error_not_an_empty_answer(self):
        for read, source in (
            (tc.sale_names, "static let names = [:]"),
            (tc.sale_names, SWIFT_ACQUISITION.replace('"PINGXI": ("Pingxi Line", "平溪線"),', '"PINGXI": line("Pingxi Line"),')),
            (tc.sale_names, SWIFT_ACQUISITION.replace("yilanNetwork: (", "yilan: (")),
            (tc.double_track, "static let doubleTrack = Set<String>()"),
            (tc.japanese_line_names, "static let japaneseNames: [String: String] = [:]"),
            (tc.track_profiles, "static let declared: [RealLineTrackProfile] = []"),
            (tc.track_profiles, "static let declared = [\n]"),
            (tc.spoken_overrides, SWIFT_SPOKEN.replace("traditionalChineseOverrides", "mandarinOverrides")),
            (tc.spoken_overrides, SWIFT_SPOKEN.replace("], japanese: true)", "])")),
            (tc.station_key_aliases, "func stationKey(_ name: String) -> String { name }"),
        ):
            with self.assertRaises(ValueError, msg=source[:60]):
                read(source)
        with self.assertRaises(ValueError):
            tc.depots("let none = 0", {})
        with self.assertRaises(ValueError):
            tc.depots(SWIFT_DEPOTS, {})

    def test_the_game_as_it_is(self):
        self.assertEqual(sorted(self.swift["names"]), ["JIJI", "LIUJIA", "NEIWAN", "PINGXI", "SHALUN", "SHENAO", "北迴線", "南迴線", "宜蘭線", "屏東線", "臺東線"])
        self.assertEqual(self.swift["double_track"], ["LIUJIA", "SHALUN", "北迴線", "宜蘭線"])
        self.assertEqual(self.swift["names"]["宜蘭線"], ("Yilan Line", "宜蘭線"))
        self.assertEqual(self.swift["names"]["北迴線"], ("North-Link Line", "北迴線"))
        self.assertEqual(self.swift["depots"]["tra:宜蘭線"], ["yilanBadu", "yilanDepot", "yilanSuaoxin"])
        self.assertEqual(self.swift["depots"]["tra:北迴線"], ["hualien"])
        self.assertEqual(self.swift["names"]["臺東線"], ("Taitung Line", "臺東線"))
        self.assertEqual(self.swift["depots"]["tra:臺東線"], ["taitung", "yuli"])
        # Decision 1601: the South-Link Line, its profile and the Fangliao sidings.
        self.assertEqual(self.swift["names"]["南迴線"], ("South-Link Line", "南迴線"))
        self.assertEqual(self.swift["depots"]["tra:南迴線"], ["fangliao"])
        self.assertEqual(self.swift["names"]["屏東線"], ("Pingtung Line", "屏東線"))
        self.assertIn("tra_sched|屏東線", self.swift["japanese_line_names"])
        self.assertEqual(self.swift["depots"]["tra:屏東線"], ["chaozhou"])
        self.assertEqual([each for each in self.swift["track_profiles"] if each.startswith("tra:")], ["tra:臺東線", "tra:南迴線", "tra:屏東線"])
        self.assertEqual(self.swift["aliases"]["新城(太魯閣)"], "新城")
        for check in (tc.check_sale_in_swift, tc.check_spoken_in_swift, tc.check_aliases_in_swift):
            self.assertEqual(check(self.contract, self.swift), [], check.__name__)

    def test_a_line_that_goes_on_sale_must_be_recorded(self):
        # The South-Link Line on sale in the game, the contract as it was
        # before (decision 1601).
        pending_south_link(self.contract)
        problems = tc.check_sale_in_swift(self.contract, self.swift)
        self.assertFinds(problems, "game.on_sale")
        self.assertFinds(problems, "南迴線 is for sale in the game", "move it to wave 0")
        del self.swift["names"]["JIJI"]
        self.assertFinds(tc.check_sale_in_swift(self.contract, self.swift), "JIJI is recorded as for sale", "does not sell it")

    def test_a_line_sold_under_another_name_or_on_other_tracks(self):
        self.swift["names"]["PINGXI"] = ("Pingsi Line", "平溪線")
        self.swift["double_track"] = ["LIUJIA", "NEIWAN", "SHALUN", "宜蘭線"]
        problems = tc.check_sale_in_swift(self.contract, self.swift)
        self.assertFinds(problems, "PINGXI is Pingxi Line / 平溪線", "Pingsi Line")
        self.assertFinds(problems, "game.double_track")
        self.assertFinds(problems, "NEIWAN's sale.double_track is False")

    def test_a_profile_a_japanese_name_or_a_depot_of_the_tras_must_be_recorded(self):
        # The South-Link Line's profile and depot in the game (decision
        # 1601), the contract without them.
        self.contract["game"]["track_profiles"].remove("tra:南迴線")
        del self.contract["game"]["depots"]["tra:南迴線"]
        self.swift["japanese_line_names"].append("tra_sched|宜蘭線")
        problems = tc.check_sale_in_swift(self.contract, self.swift)
        self.assertFinds(problems, "game.track_profiles", "tra:南迴線")
        self.assertFinds(problems, "game.japanese_line_names", "tra_sched|宜蘭線")
        self.assertFinds(problems, "game.depots", "fangliao")
        self.assertTrue(tc.is_tra("南迴線", self.contract))
        self.assertFalse(tc.is_tra("jrkyushu:NP", self.contract))

    def test_the_stations_the_announcer_says_another_way(self):
        self.assertEqual(self.contract["game"]["zh_spoken"], {"太麻里": "太麻李", "猴硐": "侯洞", "玉里": "玉李"})
        self.assertEqual(self.contract["game"]["ja_spoken"], {})
        self.swift["spoken"]["ja"]["池上"] = "ちじょう"
        self.swift["spoken"]["zh"]["瀧溪"] = "龍溪"
        # Another map's station of the same spelling would be said its way here too.
        self.swift["spoken"]["ja"]["大里"] = "おおさと"
        self.swift["spoken"]["en"]["Fuli"] = "foo-lee"
        problems = tc.check_spoken_in_swift(self.contract, self.swift)
        self.assertFinds(problems, "game.ja_spoken", "池上", "大里")
        self.assertFinds(problems, "game.zh_spoken", "瀧溪")
        self.assertFinds(problems, "game.en_spoken", "Fuli")

    def test_no_reading_of_another_map_catches_a_station_of_the_contract(self):
        names = {each[key] for entry in self.real["lines"] for each in entry["stations"] for key in ("name", "en", "ja")}
        caught = {language: sorted(set(table) & names) for language, table in self.real_swift["spoken"].items()}
        self.assertEqual(caught, {"zh": ["太麻里", "猴硐", "玉里"], "ja": [], "en": []})

    def test_the_data_names_are_the_sources(self):
        self.contract["station_data_aliases"]["新城 (太魯閣)"] = "新城站"
        self.assertFinds(tc.check_aliases_in_swift(self.contract, self.swift), "新城 (太魯閣)", "新城站")
        self.contract["station_data_aliases"] = {}
        self.assertFinds(tc.check_aliases_in_swift(self.contract, self.swift), "station_data_aliases does not say so")
        self.contract["station_data_aliases"] = {"新城 (太魯閣)": "新城", "左營(舊城)": "左營"}
        self.assertFinds(tc.check_aliases_in_swift(self.contract, self.swift), "左營(舊城), not a station of the contract")


class TheLedger(Contract):
    def test_it_lists_every_line_and_what_the_game_lacks(self):
        text = tc.ledger(self.contract)
        self.assertTrue(text.startswith("| 線 | "))
        self.assertEqual(text.count("\n| "), 8)
        for words in ("| 北迴線（花蓮–蘇澳新） | 13 | 79.6 km | 雙 79.6 km | 已開賣 `北迴線`（蘇澳新–花蓮，鋪雙線） | 0 |", "| 臺東線（臺東–花蓮） | 27 | 151.3 km | 雙 50.0 km、單 101.3 km |",
                      "已開賣 `NEIWAN`（竹中–內灣，鋪單線）", "已開賣 `宜蘭線`（八堵–蘇澳，鋪雙線）", "沒有英文、日文站名的站：新馬\n", "太麻里→太麻李",
                      "| 南迴線（枋寮–臺東） | 12 | 98.1 km | 雙 23.2 km、單 74.9 km | 已開賣 `南迴線`（枋寮–臺東，鋪單雙線混合） | 0 |",
                      "已先收進遊戲、路線未開賣的時刻表：沒有\n"):
            self.assertIn(words, text)

    def test_the_command(self):
        self.assertEqual(tc.main(["--what"]), 2)


if __name__ == "__main__":
    unittest.main()
