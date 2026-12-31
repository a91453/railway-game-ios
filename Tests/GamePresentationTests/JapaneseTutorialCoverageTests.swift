import Foundation
@testable import GameCore
@testable import GamePresentation
@testable import GameText
import XCTest

/// Decision 1332: every sentence of the tutorial, the lessons and the first
/// line's hints has a Japanese sentence of its own, found by its exact
/// words, not by a shorter key that happens to fit it; and the two fits
/// that read one sentence as another (the short clock's "Y{0} {1} {2}"
/// taking "Your …", a key with an interpolation at each end cutting across
/// a sentence break) are refused without turning away any key's own
/// sentence.
@MainActor
final class JapaneseTutorialCoverageTests: XCTestCase {
    private static let line = TestLine(tiles: 9, row: 1)
    private let table = TranslationTable.japanese

    /// The table's key for a finished English sentence: the track length
    /// is the one interpolation in these steps.
    private static func keyed(_ english: String) -> String {
        english.replacingOccurrences(of: "\(Tutorial.minimumTrackMetres)", with: "{0}")
    }

    private func assertOwnJapanese(_ english: String, _ japanese: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotEqual(japanese, english, "no Japanese for: \(english)", file: file, line: line)
        XCTAssertNotNil(table.entries[english] ?? table.entries[Self.keyed(english)],
                        "found only by a shorter key: \(english)", file: file, line: line)
    }

    private var tutorialSteps: [TutorialStep] {
        Tutorial.standardSteps + Lesson.all.flatMap(\.guide)
    }

    func testEveryTutorialAndLessonSentenceHasItsOwnJapanese() {
        for step in tutorialSteps {
            for version in [step, step.withoutDistanceNote()] {
                assertOwnJapanese(version.title(in: .english), version.title(in: .japanese))
                assertOwnJapanese(version.body(in: .english), version.body(in: .japanese))
            }
        }
    }

    func testTheTrackLengthStaysInTheJapanese() throws {
        let step = try XCTUnwrap(Tutorial.standardSteps.first { $0.body(in: .english).hasPrefix("Lay it across the town") })
        XCTAssertEqual(step.body(in: .english), "Lay it across the town, at least 160 m, so two stations fit.")
        XCTAssertEqual(step.body(in: .japanese), "駅を2つ置けるように、町を横切って160 m以上敷きましょう。")
    }

    func testTheDistanceNoteHasJapaneseWithAndWithout() throws {
        let step = try XCTUnwrap(Tutorial.standardSteps.first { $0.body(in: .english).hasPrefix("A line needs two stations.") })
        XCTAssertEqual(step.body(in: .japanese), "路線には駅が2つ必要です。駅どうしが離れているほど（最大2 km）、乗る人が増えます。")
        XCTAssertEqual(step.withoutDistanceNote().body(in: .japanese), "路線には駅が2つ必要です。")
    }

    private func world(stations: Int, track: Bool = true) throws -> GameWorld {
        var world = try makeWorld(width: 9_216, height: 4_096, balance: 1_000_000)
        if track { try Self.line.build(in: &world) }
        for (index, name) in ["Alpha", "Beta", "Gamma"].prefix(stations).enumerated() {
            try Self.line.buildStation(named: name, beside: 1 + 6 * index, at: 0, in: &world)
        }
        return world
    }

    /// Every hint of the first line, over every world, tool and panel the
    /// guide tells apart.
    private func firstLineHints() throws -> [FirstLineGuide.Hint] {
        let worlds = [try world(stations: 0, track: false), try world(stations: 0), try world(stations: 1), try world(stations: 2)]
        var hints: [FirstLineGuide.Hint] = []
        for world in worlds {
            for tool in [ConstructionTool.select, .network, .train] {
                for mode in [NetworkToolMode.build, .platform, .remove] {
                    for lines in [false, true] {
                        for picking in [false, true] {
                            let hint = FirstLineGuide.hint(world: world, tool: tool, networkMode: mode,
                                                           linesPanelShown: lines, picking: picking)
                            if !hints.contains(hint) { hints.append(hint) }
                        }
                    }
                }
            }
        }
        return hints
    }

    func testEveryFirstLineHintHasItsOwnJapanese() throws {
        let hints = try firstLineHints()
        XCTAssertEqual(hints.count, 12, "every branch of the guide")
        for hint in hints {
            assertOwnJapanese(hint.text(in: .english), hint.text(in: .japanese))
        }
    }

    /// The tutorial's, the lessons' and the guide's different sentences,
    /// the body joined with its distance note counted as one more: when
    /// a sentence is added or reworded, its Japanese comes with it.
    func testTheTutorialHas141SentencesAllInJapanese() throws {
        var english = Set<String>()
        for step in tutorialSteps {
            for version in [step, step.withoutDistanceNote()] {
                english.insert(Self.keyed(version.title(in: .english)))
                english.insert(Self.keyed(version.body(in: .english)))
            }
        }
        for hint in try firstLineHints() { english.insert(hint.text(in: .english)) }
        XCTAssertEqual(english.count, 141)
        XCTAssertEqual(english.filter { table.entries[$0] == nil }, [])
    }

    // MARK: - The short clock

    func testTheShortClockStillShowsInJapanese() {
        let day = GameTime(seconds: 491 * GameTime.secondsPerDay + 8 * 3_600 + 40 * 60)
        XCTAssertTrue(day.shortCalendarText(in: .japanese).hasPrefix("2年目 "), day.shortCalendarText(in: .japanese))
        XCTAssertEqual(table.translate("Y2 May 7 (Tue) 08:40"), "2年目 May 7 (Tue) 08:40")
    }

    func testTheShortClockDoesNotTakeASentenceBeginningWithY() {
        let clock = TranslationTable(source: "Y{0} {1} {2}\t{0}年目 {1} {2}\n")
        XCTAssertEqual(clock.translate("Y12 Jan 1 (Mon) 06:00"), "12年目 Jan 1 (Mon) 06:00")
        let sentence = "Your goal: a line that earns its first fares."
        XCTAssertNil(clock.patterns.match(sentence))
        XCTAssertEqual(clock.translate(sentence), sentence)
        XCTAssertEqual(clock.translate("Yes, the trains run on time."), "Yes, the trains run on time.")
    }

    // MARK: - Keys with an interpolation at each end

    func testAKeyOpenAtBothEndsDoesNotCutAcrossASentenceBreak() {
        let from = TranslationTable(source: "{0} from {1}\t{1}から{0}\n")
        XCTAssertEqual(from.translate("Trains from Hakata"), "HakataからTrains")
        let two = "Pick the track between two stations. Keep away from the trains"
        XCTAssertNil(from.patterns.match(two))
        XCTAssertEqual(from.translate(two), two)
    }

    /// No key with interpolations is refused on its own sentence: filled
    /// with sample words, each still fits itself. With a name where the
    /// clock's year stands, only the clock is refused.
    func testTheRefusalsTurnAwayNoKeyOnItsOwnSentence() {
        func refused(filling values: [String]) -> [String] {
            var refused: [String] = []
            for (key, sentence) in table.entries {
                guard let pattern = PatternIndex.pattern(key, sentence) else { continue }
                var english = ""
                for (n, words) in pattern.words.enumerated() {
                    english += words
                    if n < pattern.arguments.count { english += values[pattern.arguments[n] % values.count] }
                }
                guard let found = PatternIndex.fit(pattern, english) else { continue }
                if PatternIndex.refuses(pattern, found) { refused.append(key) }
            }
            return refused.sorted()
        }
        let keys = table.entries.keys.filter { $0.contains("{0}") }
        XCTAssertGreaterThan(keys.count, 1_400)
        let fare = Money(100_000).moneyText
        XCTAssertEqual(refused(filling: ["12", "Taipei", "3 km", "Kaohsiung", "08:40", fare]), [])
        XCTAssertEqual(refused(filling: ["Taipei", "12", "Kaohsiung", "3 km", "08:40", fare]), ["Y{0} {1} {2}"])
    }
}
