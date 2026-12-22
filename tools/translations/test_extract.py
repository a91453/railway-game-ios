"""Tests of extract.py: sentences kept in a value (decisions 1332, 1416, 1749)
and sentences joined with `+`, which it refuses (decision 1830).

    python3 -B -m unittest discover -s tools/translations
"""

import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import extract  # noqa: E402
import table  # noqa: E402

SAMPLE = '''
static let lesson = Challenge(
    id: "lesson.1",
    titles: ("The First Line", "第一條線"),
    stories: (
        "Two towns, " +
            "no railway yet.",
        "兩座小鎮，還沒有鐵路。"
    ),
    rules: { _, _ in nil }
)
let titles: (english: String, chinese: String)
static let weekly = Challenge(
    titles: ("Weekly Challenge · \\(base.title(in: .english)) · \\(range)", "每週挑戰"),
    stories: (story.english, story.chinese)
)
static let story = ChallengeStory(challengeID: "x", beats: [
    StoryBeat("x.1", .day(2), .chou, "Start with a line.", "先鋪一條線。", carries: .welcome),
    StoryBeat(
        "x.2", .riders(percent: 25), .stationMaster,
        "More people ride.",
        "坐火車的人變多了。"
    ),
    StoryBeat(id, moment, speaker, english, chinese),
])
HelpEntry("a", .building, question: ("How?", "怎麼做？"), answer: ("Like \\(n) this.", "這樣。"))
'''


class KeptSentencesTests(unittest.TestCase):
    def rows(self, rel):
        with tempfile.NamedTemporaryFile("w", suffix=".swift", delete=False, encoding="utf-8") as f:
            f.write(SAMPLE)
        try:
            return extract.more_kept_sentences(f.name, rel)
        finally:
            os.unlink(f.name)

    def test_cards_and_beats_are_read_in_any_file(self):
        keys = [r["key"] for r in self.rows("Sources/GamePresentation/Any.swift")]
        self.assertEqual(keys, [
            "The First Line", "Two towns, no railway yet.", "Weekly Challenge · {0} · {1}",
            "Start with a line.", "More people ride.",
        ])

    def test_the_help_guide_is_read_only_in_its_file(self):
        keys = [r["key"] for r in self.rows(extract.HELP_FILES[0])]
        self.assertIn("How?", keys)
        self.assertIn("Like {0} this.", keys)
        self.assertNotIn("How?", [r["key"] for r in self.rows("Sources/GamePresentation/Any.swift")])

    def test_a_card_keeps_its_chinese_and_interpolations(self):
        weekly = next(r for r in self.rows("x.swift") if r["key"].startswith("Weekly"))
        self.assertEqual(weekly["args"], ["base.title(in: .english)", "range"])
        self.assertEqual(weekly["chinese"], "每週挑戰")


SHOWCASE_SAMPLE = '''
static let registration = Map3DTrainRegistration(
    showcase: [Map3DShowcase.Entry(key, "JR Kyushu 885 series", "JR 九州 885 系", .japan, cars: 6, fixed: true)]
)
enum Unit {
    case a, b
    var names: (String, String) {
        switch self {
        case .a: ("Tram A type", "電車 A 形")
        case .b: ("Tram B type", "電車 B 形")
        }
    }
}
let rows = Unit.allCases.map {
    Map3DShowcase.Entry($0.key, $0.names.0, $0.names.1, .japan, cars: 1)
}
let other = Entry(tileID: 1, offset: 2)
static let freight = Map3DTrainRegistration(
    sets: [Map3DTrainSet.freightEmpty(), .freightEmpty(far: true)],
    showcase: [
        .init(emptyKey, "Empty freight, R200 diesel", "空車貨物列車（R200 柴電機車）", .taiwanRailway, cars: 8),
    ],
    length: 11.5...14.3)
'''


class ShowcaseNamesTests(unittest.TestCase):
    def rows(self, rel, source=SHOWCASE_SAMPLE):
        with tempfile.NamedTemporaryFile("w", suffix=".swift", delete=False, encoding="utf-8") as f:
            f.write(source)
        try:
            return extract.showcase_names(f.name, rel)
        finally:
            os.unlink(f.name)

    def test_entries_and_unit_names_are_read(self):
        rows = self.rows("Sources/GamePresentation/Map3DAny.swift")
        self.assertEqual([r["key"] for r in rows], ["JR Kyushu 885 series", "Empty freight, R200 diesel", "Tram A type", "Tram B type"])
        self.assertEqual(rows[0]["chinese"], "JR 九州 885 系")

    def test_plain_entry_is_read_only_in_the_showcase_file(self):
        source = 'static let catalog: [Entry] = [Entry("emu700", "EMU700 local", "EMU700 區間車", .taiwanRailway, cars: 8)]'
        self.assertEqual([r["key"] for r in self.rows(extract.SHOWCASE_FILE, source)], ["EMU700 local"])
        self.assertEqual(self.rows("Sources/GamePresentation/Other.swift", source), [])


def joined(source, rel="Sources/GamePresentation/Any.swift"):
    with tempfile.NamedTemporaryFile("w", suffix=".swift", encoding="utf-8") as f:
        f.write(source)
        f.flush()
        return extract.joined_calls(f.name, rel)


class JoinedSentencesTests(unittest.TestCase):
    """Decision 1830: a sentence joined with `+` has no key, so its Japanese
    would be missing without anyone being told."""

    JOINED = [
        r'language.text("Every \(n) min, " + "from \(first).", "每 \(n) 分，從\(first)出發。")',
        r'language.text("Every \(n) h" + (rest == 0 ? "" : " \(rest) min"), "每 \(n) 小時")',
        r'language.text(", " + names, "，" + names)',
        r'language.text(names + ", all by one person.", "都是一個人錄的。")',
        r'language.text(("Every " + n), "每")',
        r'language.text(n == 1 ? "One " + name : "Many", "很多")',
        r'language.text("Every day", "每" + "天")',
        'language.text(\n    "Every "\n        // why\n        + "day",\n    "每天"\n)',
    ]
    WHOLE = [
        r'language.text("Every \(n + 1) min", "每 \(n + 1) 分")',
        r'language.text("Every \(a + "x") min", "每分")',
        r'language.text("A + B", "甲 + 乙")',
        r'language.text("One", "一") + language.text(" more", "個")',
        r'language.text(body + " " + note.english, chineseBody + note.chinese)',
        r'language.text(n == 1 ? "1 train" : "\(n) trains", "\(n) 列")',
        r'language.text(names.map { $0 + "x" }.joined(separator: ", "), "名")',
        r'report.text(in: language, note: "a" + "b")',
        r'view.text("a" + "b")',
    ]

    def test_joined_sentences_are_refused(self):
        for source in self.JOINED:
            with self.subTest(source):
                rows, refused = joined("\n\n" + source)
                self.assertEqual(rows, [])
                self.assertEqual([line for line, _ in refused], [3])

    def test_whole_sentences_are_not(self):
        for source in self.WHOLE:
            with self.subTest(source):
                self.assertEqual(joined(source), ([], []))

    def test_the_command_fails_and_names_the_file_and_line(self):
        """The tool itself, run on a source tree with one joined sentence."""
        with tempfile.TemporaryDirectory() as root:
            tools = os.path.join(root, "tools", "translations")
            sources = os.path.join(root, "Sources", "GamePresentation")
            os.makedirs(tools)
            os.makedirs(sources)
            for name in ("extract.py", "table.py"):
                shutil.copy(os.path.join(HERE, name), tools)
            with open(os.path.join(sources, "Bad.swift"), "w", encoding="utf-8") as f:
                f.write("\n" + self.JOINED[0] + "\n")
            out = os.path.join(root, "strings.json")
            for arguments in (["--coverage", "ja"], [out]):
                run = subprocess.run([sys.executable, "-I", os.path.join(tools, "extract.py"), *arguments],
                                     capture_output=True, text=True)
                self.assertEqual(run.returncode, 1, run.stdout + run.stderr)
                self.assertIn("Sources/GamePresentation/Bad.swift:2: error:", run.stderr)
            self.assertFalse(os.path.exists(out))

    def test_a_joined_sentence_from_data_is_still_listed(self):
        """Each of JOINED_FROM_DATA is in the sources, once, and only its
        own file and words pass."""
        self.assertTrue(extract.JOINED_FROM_DATA)
        listed = [(r["file"], r["key"]) for r in extract.all_calls()]
        for exempt in extract.JOINED_FROM_DATA:
            self.assertEqual(listed.count(exempt), 1, exempt)
        source = 'language.text(names + ", all by Wu.", "都是吳燦政錄音。")'
        rows, refused = joined(source, next(iter(extract.JOINED_FROM_DATA))[0])
        self.assertEqual((rows, len(refused)), ([], 1))


class CoverageTests(unittest.TestCase):
    """The game's own: every sentence kept in a value has Japanese."""

    def test_explicit_templates_keep_adjacent_arguments(self):
        source = r'language.text("Built \(name)\(extra)." as DisplayTextTemplate, "完成。")'
        with tempfile.NamedTemporaryFile("w", suffix=".swift", encoding="utf-8") as f:
            f.write(source)
            f.flush()
            row, = extract.calls(f.name)
        self.assertEqual(row["key"], "Built {0}{1}.")
        self.assertEqual(row["args"], ["name", "extra"])

    def test_every_card_beat_and_help_sentence_has_japanese(self):
        have = table.read(table.path_of(extract.ROOT, "ja"))
        found = extract.unique(extract.all_calls())
        kept = [r for r in found if r["file"] in extract.HELP_FILES
                or r["file"].endswith(("Story.swift", "Stories.swift", "Challenge.swift", "Lessons.swift", "Scenarios.swift"))]
        self.assertGreaterEqual(len(kept), 200)
        missing = [r["key"][:60] for r in found if r["key"] not in have]
        self.assertEqual(missing, [])


if __name__ == "__main__":
    unittest.main()
