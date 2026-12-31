import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1797: the data sources page leads with an independent-simulation
/// and non-affiliation disclaimer in all three languages, aligned with Android
/// and App Review guidelines 4.1(c) / 5.2.1.
final class DataSourceCreditsIndependentDisclaimerTests: XCTestCase {
    func testIndependentDisclaimerIsFirstInEveryLanguageAndDoesNotFallBack() throws {
        let englishSections = DataSourceCredits.sections(in: .english)
        let englishSection = try XCTUnwrap(englishSections.first)
        let englishCredit = try XCTUnwrap(englishSection.credits.first)
        XCTAssertEqual(englishSection.id, "independent")
        XCTAssertEqual(englishCredit.id, "independent")

        // Verify English legal scope keywords stay present (decisions 1797, 2170).
        let englishCombined = "\(englishSection.title) \(englishCredit.title) \(englishCredit.detail) \(englishCredit.notice)".lowercased()
        XCTAssertTrue(englishCombined.contains("independent"))
        XCTAssertTrue(englishCombined.contains("not affiliated"))
        XCTAssertTrue(englishCombined.contains("endorsed"))
        XCTAssertTrue(englishCombined.contains("commercial venue"))
        XCTAssertTrue(englishCombined.contains("landmark"))
        XCTAssertTrue(englishCombined.contains("rights holders"))

        // Operator, airline, and platform marks that must never appear in the
        // umbrella disclaimer. Short ASCII acronyms use word-boundary checks so
        // ordinary words like "transit" or "transport" are not false positives.
        let forbiddenAcronyms = ["TRA", "THSR", "MTR", "JR", "iOS"]
        let forbiddenNames = [
            "台鐵", "臺鐵", "台鉄",
            "高鐵", "台灣高鐵", "台湾新幹線",
            "Taipei Metro", "台北捷運", "台北MRT",
            "New Taipei Metro", "新北捷運", "新北MRT",
            "Taoyuan Airport MRT", "桃園機捷", "桃園空港MRT",
            "Taichung Metro", "台中捷運", "台中MRT",
            "Kaohsiung Metro", "高雄捷運", "高雄MRT",
            "港鐵", "香港MTR",
            "JR九州", "JR西日本", "阪急", "阪神", "近鐵", "近鉄", "西鐵", "西鉄", "大阪メトロ",
            "Apple", "Google", "App Store", "Google Play", "Android",
        ]

        for language in DisplayLanguage.allCases {
            let allSections = DataSourceCredits.sections(in: language)
            let baseSections = DataSourceCredits.sections(in: language, overseas: [])
            let section = try XCTUnwrap(allSections.first, "\(language)")
            let baseSection = try XCTUnwrap(baseSections.first, "\(language)")
            XCTAssertEqual(section.id, "independent", "\(language)")
            XCTAssertEqual(baseSection.id, "independent", "\(language)")
            XCTAssertEqual(section, baseSection, "\(language)")

            let credit = try XCTUnwrap(section.credits.first, "\(language)")
            XCTAssertEqual(credit.id, "independent", "\(language)")
            XCTAssertTrue(credit.links.isEmpty, "\(language)")

            let fields = [section.title, credit.title, credit.detail, credit.notice]
            for field in fields {
                XCTAssertFalse(field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(language)")
            }

            if language != .english {
                XCTAssertNotEqual(section.title, englishSection.title, "\(language) section title must not fall back to English")
                XCTAssertNotEqual(credit.title, englishCredit.title, "\(language) title must not fall back to English")
                XCTAssertNotEqual(credit.detail, englishCredit.detail, "\(language) detail must not fall back to English")
                XCTAssertNotEqual(credit.notice, englishCredit.notice, "\(language) notice must not fall back to English")
            }

            let joined = fields.joined(separator: "\n")
            for acronym in forbiddenAcronyms {
                XCTAssertNil(
                    joined.range(of: "\\b\(NSRegularExpression.escapedPattern(for: acronym))\\b", options: .regularExpression),
                    "Disclaimer in \(language) must not name '\(acronym)': \(joined)"
                )
            }
            for name in forbiddenNames {
                XCTAssertFalse(
                    joined.localizedCaseInsensitiveContains(name),
                    "Disclaimer in \(language) must not name '\(name)': \(joined)"
                )
            }
        }
    }
}
