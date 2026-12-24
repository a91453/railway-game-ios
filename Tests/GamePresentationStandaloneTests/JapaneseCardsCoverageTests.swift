import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1416: what a Japanese player reads first beside the tutorial
/// (decision 1332) — the lessons' and the challenges' cards (`Challenge`),
/// the help guide (`HelpGuide`, `HelpEntry`) and the challenges' stories
/// (`ChallengeStory`, `StoryBeat`) — has Japanese of its own, and the short
/// labels one English word shared across screens (`MapQuickLayer`,
/// `Punctuality`, `RankMeasure`, `RailDiscoveryOwnershipFilter`,
/// `LinesListControls`, `LanguageChoice`, `headwayText`,
/// `NewTrainArrival`) read as each screen means them.
@MainActor
final class JapaneseCardsCoverageTests: XCTestCase {
    private let table = TranslationTable.japanese

    private func assertOwnJapanese(_ english: String, _ japanese: String, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotEqual(japanese, english, "no Japanese for \(what): \(english)", file: file, line: line)
        XCTAssertTrue(japanese.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) },
                      "\(what) is not Japanese: \(japanese)", file: file, line: line)
    }

    private var challenges: [Challenge] {
        Lesson.all.map(\.challenge) + Challenge.sandbox + [Challenge.pingxi, Challenge.liuMingchuan]
            + BranchLineChallenge.all.map(\.challenge)
    }

    func testEveryChallengeCardHasJapanese() {
        XCTAssertEqual(challenges.count, 17)
        for challenge in challenges {
            assertOwnJapanese(challenge.title(in: .english), challenge.title(in: .japanese), "\(challenge.id)'s title")
            assertOwnJapanese(challenge.story(in: .english), challenge.story(in: .japanese), "\(challenge.id)'s story")
        }
        XCTAssertEqual(Lesson.all[0].challenge.title(in: .japanese), "最初の路線")
        XCTAssertEqual(Lesson.all[7].challenge.title(in: .japanese), "貨物", "lesson 8 is not the freight revenue row")
    }

    /// The weekly card wraps its base challenge's English; the words
    /// around it are Japanese.
    func testTheWeeklyCardIsJapaneseAroundItsBase() {
        let week = WeeklyChallenge(containing: Date(timeIntervalSince1970: 1_790_000_000)).challenge
        XCTAssertTrue(week.title(in: .japanese).hasPrefix("週間チャレンジ · "), week.title(in: .japanese))
        XCTAssertTrue(week.story(in: .japanese).hasPrefix("今週は全員が同じ地図で遊びます。"), week.story(in: .japanese))
        XCTAssertTrue(week.story(in: .japanese).hasSuffix("かかった日数が少ないほど高評価です。"), week.story(in: .japanese))
    }

    func testEveryHelpEntryHasJapanese() {
        XCTAssertGreaterThanOrEqual(HelpGuide.entries.count, 40)
        for entry in HelpGuide.entries {
            assertOwnJapanese(entry.question(in: .english), entry.question(in: .japanese), "\(entry.id)'s question")
            assertOwnJapanese(entry.answer(in: .english), entry.answer(in: .japanese), "\(entry.id)'s answer")
        }
        let difficulty = HelpGuide.entries.first { $0.id == "difficulty" }
        let easy = NewGameOptions.Difficulty.easy.startingBalance.wholeText
        XCTAssertTrue(difficulty?.answer(in: .japanese).hasPrefix("「やさしい」は\(easy)から始まり") == true,
                      difficulty?.answer(in: .japanese) ?? "no entry")
    }

    func testEveryStoryBeatHasJapanese() {
        var beats = 0
        for story in ChallengeStory.all {
            for beat in story.beats {
                beats += 1
                assertOwnJapanese(beat.text(in: .english), beat.text(in: .japanese), beat.id)
            }
        }
        XCTAssertEqual(beats, 96)
    }

    // MARK: - Labels one English word shared

    func testTheSharedLabelsReadAsTheirScreensMeanThem() {
        XCTAssertEqual(MapQuickLayer.waitingCounts.title(in: .japanese), "待ち")
        XCTAssertEqual(MapQuickLayer.faresAndStamps.title(in: .japanese), "運賃")
        XCTAssertEqual(Punctuality.onTime.text(in: .japanese), "定刻")
        XCTAssertEqual(RankMeasure.punctuality.title(in: .japanese), "定時率")
        XCTAssertEqual(RankMeasure.network.title(in: .japanese), "線路延長")
        XCTAssertEqual(RailDiscoveryOwnershipFilter.owned.title(in: .japanese), "運行中")
        XCTAssertEqual(LinesListControls.sortTitle(nil, short: false, in: .japanese), "並べ替え：作成順")
        // English and Chinese keep their words.
        XCTAssertEqual(RankMeasure.punctuality.title(in: .traditionalChinese), "準點率")
        XCTAssertEqual(RailDiscoveryOwnershipFilter.owned.title(in: .traditionalChinese), "營運中")
    }

    func testTheHeadwayIsJapaneseAndTheOthersUnchanged() {
        XCTAssertEqual(headwayText(minutes: 5, in: .japanese), "5分間隔")
        XCTAssertEqual(headwayText(minutes: 60, in: .japanese), "1時間間隔")
        XCTAssertEqual(headwayText(minutes: 90, in: .japanese), "1時間30分間隔")
        XCTAssertEqual(headwayText(minutes: 5, in: .english), "Every 5 min")
        XCTAssertEqual(headwayText(minutes: 60, in: .english), "Every 1 h")
        XCTAssertEqual(headwayText(minutes: 90, in: .english), "Every 1 h 30 min")
        XCTAssertEqual(headwayText(minutes: 5, in: .traditionalChinese), "每 5 分鐘一班")
        XCTAssertEqual(headwayText(minutes: 60, in: .traditionalChinese), "每 1 小時一班")
        XCTAssertEqual(headwayText(minutes: 90, in: .traditionalChinese), "每 1 小時 30 分鐘一班")
    }

    func testTheReopenNoteIsInTheShownLanguage() {
        XCTAssertEqual(LanguageChoice.japanese.restartNote(in: .japanese, on: .iPhone),
                       "次回起動時から日本語になります。Appスイッチャーで終了してから、もう一度開いてください。")
        XCTAssertEqual(LanguageChoice.system.restartNote(in: .japanese, on: .mac),
                       "次回起動時からMacの言語を使います。終了してから、もう一度開いてください。")
        XCTAssertEqual(LanguageChoice.english.restartNote(in: .english, on: .iPhone),
                       "The game will be in English the next time it opens. Close it from the app switcher and open it again.")
    }

    func testTheNewTrainsLandingIsJapanese() throws {
        let emu3000 = try XCTUnwrap(NewTrainArrivals.catalog["emu3000"])
        XCTAssertEqual(emu3000.story(in: .japanese), "最初の1編成は2021年7月30日に花蓮港で陸揚げされました。")
        let puyuma = try XCTUnwrap(NewTrainArrivals.catalog["puyuma"])
        XCTAssertEqual(puyuma.story(in: .japanese), "最初の1編成は2012年10月に基隆港で陸揚げされました。")
        XCTAssertEqual(puyuma.story(in: .english), "The first one came ashore at Keelung Port in October 2012.")
    }
}
