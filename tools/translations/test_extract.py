"""Tests of extract.py's sentences kept in a value (decisions 1332, 1416).

    python3 -B -m unittest discover -s tools/translations
"""

import os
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
