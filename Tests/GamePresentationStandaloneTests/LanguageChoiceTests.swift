import GamePresentation
import XCTest

/// ARCHITECTURE decision 257: the start screen's language menu. iOS shows an
/// app's language row in Settings only when the device lists two or more
/// languages, so the game chooses its own: the choice is the app's
/// `AppleLanguages` override, read back from it, and used from the next launch.
final class LanguageChoiceTests: XCTestCase {
    func testEachChoiceWritesTheOverrideIOSReadsAtLaunch() {
        XCTAssertNil(LanguageChoice.system.appleLanguages)
        XCTAssertEqual(LanguageChoice.english.appleLanguages, ["en"])
        XCTAssertEqual(LanguageChoice.traditionalChinese.appleLanguages, ["zh-Hant"])
        XCTAssertEqual(LanguageChoice.japanese.appleLanguages, ["ja"])
    }

    func testTheChoiceIsReadBackFromTheAppsOverride() {
        XCTAssertEqual(LanguageChoice(appleLanguages: nil), .system)
        XCTAssertEqual(LanguageChoice(appleLanguages: []), .system)
        XCTAssertEqual(LanguageChoice(appleLanguages: ["en"]), .english)
        XCTAssertEqual(LanguageChoice(appleLanguages: ["en-TW"]), .english)
        XCTAssertEqual(LanguageChoice(appleLanguages: ["zh-Hant"]), .traditionalChinese)
        // What iOS Settings writes when the player picks Chinese there.
        XCTAssertEqual(LanguageChoice(appleLanguages: ["zh-Hant-TW"]), .traditionalChinese)
        // Decision 1034: Japanese, as iOS Settings writes it too.
        XCTAssertEqual(LanguageChoice(appleLanguages: ["ja"]), .japanese)
        XCTAssertEqual(LanguageChoice(appleLanguages: ["ja-JP"]), .japanese)
        for choice in LanguageChoice.allCases {
            XCTAssertEqual(LanguageChoice(appleLanguages: choice.appleLanguages), choice)
        }
    }

    func testTheMenuNamesEachLanguageInItself() {
        for language in DisplayLanguage.allCases {
            for device in DeviceFamily.allCases {
                XCTAssertEqual(LanguageChoice.english.title(in: language, on: device), "English")
                XCTAssertEqual(LanguageChoice.traditionalChinese.title(in: language, on: device), "繁體中文")
                XCTAssertEqual(LanguageChoice.japanese.title(in: language, on: device), "日本語")
            }
        }
        XCTAssertEqual(LanguageChoice.system.title(in: .english, on: .iPhone), "Same as iPhone")
        XCTAssertEqual(LanguageChoice.system.title(in: .traditionalChinese, on: .iPhone), "跟隨 iPhone")
        // Decision 643: an iPad's menu names the iPad.
        XCTAssertEqual(LanguageChoice.system.title(in: .english, on: .iPad), "Same as iPad")
        XCTAssertEqual(LanguageChoice.system.title(in: .traditionalChinese, on: .iPad), "跟隨 iPad")
        XCTAssertTrue(LanguageChoice.system.restartNote(in: .traditionalChinese, on: .iPad).contains("iPad"))
        XCTAssertFalse(LanguageChoice.system.restartNote(in: .english, on: .iPad).contains("iPhone"))
    }

    func testAChangeAsksForARestartOnlyWhenTheLanguageMayChange() {
        XCTAssertFalse(LanguageChoice.english.needsRestart(from: .english, showing: .english))
        XCTAssertTrue(LanguageChoice.traditionalChinese.needsRestart(from: .english, showing: .english))
        XCTAssertTrue(LanguageChoice.system.needsRestart(from: .english, showing: .english))
        XCTAssertFalse(LanguageChoice.system.needsRestart(from: .system, showing: .english))
        XCTAssertTrue(LanguageChoice.japanese.needsRestart(from: .english, showing: .english))
        XCTAssertFalse(LanguageChoice.japanese.needsRestart(from: .system, showing: .japanese))
        let note = LanguageChoice.traditionalChinese.restartNote(in: .english, on: .iPhone)
        XCTAssertFalse(note.isEmpty)
        XCTAssertNotEqual(note, LanguageChoice.traditionalChinese.restartNote(in: .traditionalChinese, on: .iPhone))
    }

    /// Decision 1423: the note is one language all through. How to reopen
    /// the game was written `in: .english` inside the English sentence, so
    /// Japanese read "次回起動時から…になります。Close it from the app
    /// switcher and open it again."
    func testTheRestartNoteIsInTheLanguageShownAllThrough() {
        XCTAssertEqual(
            LanguageChoice.english.restartNote(in: .japanese, on: .iPhone),
            "次回起動時からEnglishになります。Appスイッチャーで終了してから、もう一度開いてください。"
        )
        XCTAssertEqual(
            LanguageChoice.system.restartNote(in: .japanese, on: .iPad),
            "次回起動時からiPadの言語を使います。Appスイッチャーで終了してから、もう一度開いてください。"
        )
        XCTAssertEqual(
            LanguageChoice.traditionalChinese.restartNote(in: .japanese, on: .mac),
            "次回起動時から繁體中文になります。終了してから、もう一度開いてください。"
        )
        for choice in LanguageChoice.allCases {
            for device in DeviceFamily.allCases {
                let japanese = choice.restartNote(in: .japanese, on: device)
                for english in ["Close it", "Quit it", "open it again", "app switcher", "The game will"] {
                    XCTAssertFalse(japanese.contains(english), "\(choice) on \(device): \(japanese)")
                }
                XCTAssertTrue(japanese.hasSuffix(device.reopenNote(in: .japanese)), japanese)
                // English and Chinese read as they did.
                XCTAssertTrue(choice.restartNote(in: .english, on: device).hasSuffix(" " + device.reopenNote(in: .english)))
                XCTAssertTrue(choice.restartNote(in: .traditionalChinese, on: device).hasSuffix("。" + device.reopenNote(in: .traditionalChinese)))
            }
        }
        XCTAssertEqual(
            LanguageChoice.japanese.restartNote(in: .english, on: .iPhone),
            "The game will be in 日本語 the next time it opens. Close it from the app switcher and open it again."
        )
        XCTAssertEqual(LanguageChoice.system.restartNote(in: .traditionalChinese, on: .mac), "下次開啟遊戲時會跟隨 Mac 的語言。請結束遊戲，再重新開啟。")
    }
}
