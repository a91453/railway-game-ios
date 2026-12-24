import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1261: the appearance the player chooses in the settings and the
/// new game's options.
final class AppearancePreferenceTests: XCTestCase {
    private func defaults() throws -> UserDefaults {
        let name = "AppearancePreferenceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// The raw values are the app's `AlongAppearance` cases and the stored
    /// value: renaming one forgets every player's choice.
    func testTheStoredValuesStayTheSame() {
        XCTAssertEqual(AppearancePreference.allCases.map(\.rawValue), ["system", "daylightTransit", "slateCockpit"])
        XCTAssertEqual(AppearancePreference.key, "alongAppearance")
    }

    func testADeviceThatNeverChoseFollowsItsOwnLook() throws {
        let defaults = try defaults()
        XCTAssertEqual(AppearancePreference.saved(in: defaults), .system)
        XCTAssertNil(AppearancePreference.standard.isDark)
        defaults.set("not a look", forKey: AppearancePreference.key)
        XCTAssertEqual(AppearancePreference.saved(in: defaults), .system)
        defaults.set("slateCockpit", forKey: AppearancePreference.key)
        XCTAssertEqual(AppearancePreference.saved(in: defaults), .slateCockpit)
    }

    func testTheCardsShowBothLooksThenTheDevicesOwn() {
        XCTAssertEqual(AppearancePreference.shownOrder, [.daylightTransit, .slateCockpit, .system])
        XCTAssertEqual(Set(AppearancePreference.shownOrder), Set(AppearancePreference.allCases))
        XCTAssertEqual(AppearancePreference.daylightTransit.isDark, false)
        XCTAssertEqual(AppearancePreference.slateCockpit.isDark, true)
        XCTAssertEqual(AppearancePreference.slateCockpit.identifier(on: "settings"), "settings.appearance.slateCockpit")
    }

    func testEveryLanguageNamesEachLook() {
        XCTAssertEqual(AppearancePreference.daylightTransit.title(in: .traditionalChinese), "日光路線圖")
        XCTAssertEqual(AppearancePreference.slateCockpit.title(in: .traditionalChinese), "夜間行控")
        XCTAssertEqual(AppearancePreference.system.title(in: .traditionalChinese), "跟隨系統")
        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            let titles = AppearancePreference.allCases.map { $0.title(in: language) }
            XCTAssertEqual(Set(titles).count, 3, "\(language)")
            for look in AppearancePreference.allCases {
                XCTAssertFalse(look.detail(in: language).isEmpty)
            }
        }
        // Japanese has its own words, not the English fallback.
        for look in AppearancePreference.allCases {
            XCTAssertNotEqual(look.title(in: .japanese), look.title(in: .english))
            XCTAssertNotEqual(look.detail(in: .japanese), look.detail(in: .english))
        }
        XCTAssertNotEqual(AppearancePreference.footer(in: .japanese), AppearancePreference.footer(in: .english))
    }
}
