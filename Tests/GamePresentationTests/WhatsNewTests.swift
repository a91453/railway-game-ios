import Foundation
import GameCore
import GamePresentation
import XCTest

/// Decision 415: the "What's New" card shows once, the first time an
/// updated app opens, never on a new install, and its news is written in
/// both languages.
final class WhatsNewTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("WhatsNewTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    @MainActor private func launch() -> GameLauncher {
        GameLauncher(library: SaveLibrary(directory: directory), language: .english)
    }

    /// Writes the preferences an older app left: launched before, the card
    /// seen as `seen` (`nil`: an app from before the card).
    private func writePreferences(seen: String?) throws {
        var preferences = LauncherPreferences()
        preferences.hasLaunched = true
        preferences.whatsNewSeen = seen
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(preferences).write(to: directory.appendingPathComponent(GameLauncher.preferencesFileName))
    }

    /// A new install has nothing new: no card, then or later.
    @MainActor func testANewInstallDoesNotShowTheCard() {
        XCTAssertTrue(launch().isFirstLaunch)
        XCTAssertFalse(launch().showsWhatsNew)
        XCTAssertFalse(launch().showsWhatsNew)
    }

    /// An app updated from one without the card shows it once; closed, it
    /// stays closed in the next launches.
    @MainActor func testAnUpdateShowsTheCardOnce() throws {
        try writePreferences(seen: nil)
        let launcher = launch()
        XCTAssertFalse(launcher.isFirstLaunch)
        XCTAssertTrue(launcher.showsWhatsNew)
        XCTAssertTrue(launch().showsWhatsNew, "until it is closed")
        launcher.dismissWhatsNew()
        XCTAssertFalse(launcher.showsWhatsNew)
        XCTAssertFalse(launch().showsWhatsNew)
    }

    /// An app that saw an earlier build's news shows the newest; one that
    /// saw the newest does not.
    @MainActor func testANewerEntryShowsTheCardAgain() throws {
        try writePreferences(seen: "an earlier build")
        XCTAssertTrue(launch().showsWhatsNew)
        try writePreferences(seen: WhatsNew.edition)
        XCTAssertFalse(launch().showsWhatsNew)
    }

    /// Preferences written before the card, without its key, still read,
    /// with nothing seen.
    func testPreferencesFromBeforeTheCardStillRead() throws {
        var preferences = LauncherPreferences()
        preferences.tutorialCompleted = true
        preferences.whatsNewSeen = "an earlier build"
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences)) as? [String: Any])
        XCTAssertNotNil(object.removeValue(forKey: "whatsNewSeen"))
        let read = try JSONDecoder().decode(LauncherPreferences.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(read.whatsNewSeen)
        XCTAssertTrue(read.tutorialCompleted)
    }

    /// Every entry has an id of its own and news in both languages, each
    /// line a sentence or so; the newest is the edition.
    func testTheNewsIsInBothLanguages() {
        XCTAssertFalse(WhatsNew.entries.isEmpty)
        XCTAssertEqual(WhatsNew.edition, WhatsNew.entries.first?.id)
        XCTAssertEqual(Set(WhatsNew.entries.map(\.id)).count, WhatsNew.entries.count)
        for entry in WhatsNew.entries {
            XCTAssertFalse(entry.items.isEmpty, entry.id)
            for line in entry.items + entry.fixes {
                XCTAssertFalse(line.english.isEmpty)
                XCTAssertFalse(line.chinese.isEmpty)
                XCTAssertNotEqual(line.english, line.chinese)
                XCTAssertLessThanOrEqual(line.chinese.count, 60, line.chinese)
                XCTAssertEqual(line.text(in: .traditionalChinese), line.chinese)
                XCTAssertEqual(line.text(in: .english), line.english)
            }
        }
    }

    /// The next build's lines, a file each in `WhatsNewNext/new/` or
    /// `WhatsNewNext/fixed/` (its README), read like the released ones,
    /// and none is left there once a released entry has it (a merge can
    /// bring a moved file back).
    func testTheNextBuildsLinesAreReadyToRelease() throws {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/GamePresentation/WhatsNewNext", isDirectory: true)
        let manager = FileManager.default
        XCTAssertEqual(Set(try manager.contentsOfDirectory(atPath: folder.path)), ["README.md", "new", "fixed"],
                       "only README.md, new/ and fixed/ in WhatsNewNext")
        let released = Set(WhatsNew.entries.flatMap { ($0.items + $0.fixes).map(\.chinese) })
        let name = try Regex(#"^20[0-9]{2}-[01][0-9]-[0-3][0-9]-[a-z0-9]+(-[a-z0-9]+)*\.txt$"#)
        var all: [String] = []
        for kind in ["new", "fixed"] {
            let files = try manager.contentsOfDirectory(atPath: folder.appendingPathComponent(kind).path)
            for file in files where file != ".gitkeep" {
                XCTAssertNotNil(file.wholeMatch(of: name), "\(kind)/\(file): name it <YYYY-MM-DD>-<words>.txt")
                let text = try String(contentsOf: folder.appendingPathComponent(kind).appendingPathComponent(file), encoding: .utf8)
                let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
                guard lines.count == 3, lines[2].isEmpty, lines[0].hasPrefix("en: "), lines[1].hasPrefix("zh: ") else {
                    XCTFail("\(kind)/\(file): two lines, \"en: ...\" then \"zh: ...\", each ending in a newline")
                    continue
                }
                let english = lines[0].dropFirst(4), chinese = String(lines[1].dropFirst(4))
                XCTAssertFalse(english.trimmingCharacters(in: .whitespaces).isEmpty, file)
                XCTAssertFalse(chinese.trimmingCharacters(in: .whitespaces).isEmpty, file)
                XCTAssertNotEqual(String(english), chinese, file)
                XCTAssertLessThanOrEqual(chinese.count, 60, "\(file): \(chinese)")
                XCTAssertFalse(released.contains(chinese), "already released: \(kind)/\(file)")
                all.append(chinese)
            }
        }
        XCTAssertEqual(Set(all).count, all.count, "a line added twice")
    }

    /// Kanji Japanese writes in a newer form: one left in a Japanese
    /// sentence is Chinese.
    private static let chineseForms = Set("臺灣區權國學會經圖變轉實廣驛鐵寶觀樓澤濱舊發號氣體點樣壓對圓爐遲邊總縣單雙關數當黃戰條來與從將專")

    /// Every line waiting in `WhatsNewNext/` has its Japanese already
    /// (decision 2284), under its exact English: without it a player reading
    /// Japanese would see the whole card of the next build in English.
    func testTheNextBuildsLinesHaveJapanese() throws {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/GamePresentation/WhatsNewNext", isDirectory: true)
        for kind in ["new", "fixed"] {
            let files = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent(kind).path)
            for file in files where file.hasSuffix(".txt") {
                let text = try String(contentsOf: folder.appendingPathComponent(kind).appendingPathComponent(file), encoding: .utf8)
                for line in text.split(separator: "\n") where line.hasPrefix("en: ") {
                    let english = String(line.dropFirst(4))
                    guard TranslationTable.japanese.has(DisplayTextTemplate(stringLiteral: english)) else {
                        XCTFail("\(kind)/\(file) has no Japanese in Translations/Japanese_*.swift (WhatsNewNext/README.md): \(english)")
                        continue
                    }
                    let japanese = DisplayLanguage.japanese.text(english, "")
                    XCTAssertTrue(japanese.unicodeScalars.contains { (0x3041...0x30FA).contains($0.value) }, "\(file): \(japanese)")
                    XCTAssertEqual(japanese.filter(Self.chineseForms.contains), "", "\(file): \(japanese)")
                }
            }
        }
    }

    /// Every line of the builds from 149 on has its own Japanese in the
    /// table, under its exact English (decision 2615). Comparing the text
    /// with the English was not enough: a line without a translation fits a
    /// short open key ("{0} on {1}") and comes out as half-cut English.
    func testTheNewestEntryHasJapaneseTranslations() throws {
        let newest = try XCTUnwrap(WhatsNew.entries.first)
        let recent = WhatsNew.entries.filter { (Int($0.id.split(separator: "-").last ?? "") ?? 0) >= 149 }
        XCTAssertGreaterThanOrEqual(recent.count, 20)
        XCTAssertEqual(recent.first?.id, newest.id)
        for entry in recent {
            for line in entry.items + entry.fixes {
                guard TranslationTable.japanese.has(DisplayTextTemplate(stringLiteral: line.english)) else {
                    XCTFail("\(entry.id) has no Japanese in Translations/Japanese_*.swift: \(line.english)")
                    continue
                }
                let japanese = line.text(in: .japanese)
                XCTAssertEqual(japanese.filter(Self.chineseForms.contains), "", "\(entry.id): \(japanese)")
                // An older line may be place names alone, without kana.
                if entry.id == newest.id {
                    XCTAssertTrue(japanese.unicodeScalars.contains { (0x3041...0x30FA).contains($0.value) }, "\(entry.id): \(japanese)")
                }
            }
        }
    }

    /// Help's search finds the row by its name in either language and by
    /// the newest news.
    func testHelpsSearchFindsTheRow() {
        XCTAssertTrue(WhatsNew.shows(matching: ""))
        XCTAssertTrue(WhatsNew.shows(matching: "what's new"))
        XCTAssertTrue(WhatsNew.shows(matching: "這版新增"))
        XCTAssertTrue(WhatsNew.shows(matching: "更新"))
        if let line = WhatsNew.entries.first?.items.first {
            XCTAssertTrue(WhatsNew.shows(matching: String(line.chinese.prefix(2))))
        }
        XCTAssertFalse(WhatsNew.shows(matching: "zzzz"))
    }
}
