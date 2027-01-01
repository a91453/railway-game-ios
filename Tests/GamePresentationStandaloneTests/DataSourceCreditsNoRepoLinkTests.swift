import Foundation
@testable import GamePresentation
import XCTest

/// Decision 503: the data sources screen never leads a player to the game's
/// own GitHub project, in either language.
final class DataSourceCreditsNoRepoLinkTests: XCTestCase {
    private let languages: [DisplayLanguage] = [.english, .traditionalChinese]

    func testNoLinkOrTextPointsToTheGameRepository() {
        for language in languages {
            for section in DataSourceCredits.sections(in: language) {
                for credit in section.credits {
                    let texts = [section.title, credit.title, credit.detail, credit.notice]
                        + credit.links.flatMap { [$0.title, $0.url] }
                    for text in texts {
                        XCTAssertFalse(text.lowercased().contains("github.com/a91453"), "\(credit.id): \(text)")
                        XCTAssertFalse(text.contains("原始碼儲存庫"), "\(credit.id): \(text)")
                        XCTAssertFalse(text.lowercased().contains("source repository"), "\(credit.id): \(text)")
                        XCTAssertFalse(text.lowercased().contains("public repository"), "\(credit.id): \(text)")
                    }
                }
            }
        }
    }

    func testDerivedDataOfferNamesTheMailbox() {
        for language in languages {
            let odbl = DataSourceCredits.sections(in: language).flatMap(\.credits)
                .filter { $0.notice.contains("ODbL") && $0.notice.contains(language.text(DataSourceCredits.mailbox.english, DataSourceCredits.mailbox.chinese)) }
            XCTAssertGreaterThanOrEqual(odbl.count, 3, "OSM, Overture and the base map each offer the files")
        }
    }

    /// Decision 2553: the Meshy credit stays neutral across all three languages
    /// in the public repository, matching Android's wording verbatim.
    func testMeshyCreditUsesNeutralStudioWordingInAllLanguages() throws {
        let expected: [(DisplayLanguage, String)] = [
            (.english, "rebuilt in 3D by Meshy’s AI, simplified and recoloured by the game’s studio (changed)."),
            (.traditionalChinese, "經 Meshy AI 重建 3D、遊戲工作室減面與重新著色（已修改）。"),
            (.japanese, "Meshy のAIで3D化し、ゲームのスタジオが減面・再着色（改変あり）。"),
        ]
        for (language, phrase) in expected {
            let credit = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "meshy" })
            XCTAssertTrue(credit.notice.contains(phrase), "\(language): \(credit.notice)")
        }
    }
}
