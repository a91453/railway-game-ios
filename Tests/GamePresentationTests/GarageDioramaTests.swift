@testable import GamePresentation
import XCTest

/// Decision 1087 (`REF-GARAGE-DIORAMA`): verifies all six procedural garage
/// dioramas, automatic per-region matching, showcase content integration and
/// trilingual train story cards.
final class GarageDioramaTests: XCTestCase {
    func testEveryDioramaThemeProducesValidNonEmptyMeshAndTracks() {
        let rows = Map3DShowcase.layout(keys: ["emu3000", "puyuma"])
        XCTAssertEqual(GarageDiorama.Theme.allCases.count, 6)

        for theme in GarageDiorama.Theme.allCases {
            let chunk = GarageDiorama.ground(rows, theme: theme)
            XCTAssertFalse(chunk.mesh.isEmpty, "\(theme) mesh should not be empty")
            XCTAssertGreaterThan(chunk.mesh.triangleCount, 60, "\(theme) should have rich miniature scenery geometry")
            XCTAssertEqual(chunk.baseIndexCount, chunk.mesh.indices.count, "\(theme) baseIndexCount mismatch")
            XCTAssertTrue(chunk.mesh.indices.allSatisfy { Int($0) < chunk.mesh.vertices.count }, "\(theme) has out-of-bounds index")
            XCTAssertLessThan(chunk.minimum.x, rows[0].tailX, "\(theme) ground must cover train tail")
            XCTAssertGreaterThan(chunk.maximum.x, 0, "\(theme) ground must cover train head")
            XCTAssertLessThan(chunk.minimum.z, 0, "\(theme) ground must extend behind tracks")
            XCTAssertGreaterThan(chunk.maximum.z, rows.last!.z, "\(theme) ground must extend past last track")

            // Trilingual titles and subtitles must be non-empty.
            for language in DisplayLanguage.allCases {
                XCTAssertFalse(theme.name(in: language).trimmingCharacters(in: .whitespaces).isEmpty, "\(theme) name \(language)")
                XCTAssertFalse(theme.subtitle(in: language).trimmingCharacters(in: .whitespaces).isEmpty, "\(theme) subtitle \(language)")
            }
        }
    }

    func testAutoMatchingCoversAllFourRegionsAndSpecialLines() {
        // Taiwan coastal / mainline
        XCTAssertEqual(GarageDiorama.recommended(forKey: "emu3000"), .duoliangCoast)
        XCTAssertEqual(GarageDiorama.recommended(forKey: "puyuma"), .duoliangCoast)
        XCTAssertEqual(GarageDiorama.recommended(forKey: "taroko"), .duoliangCoast)
        XCTAssertEqual(GarageDiorama.recommended(forKey: "HAIFENG"), .duoliangCoast)

        // Taiwan mountain forest & steam
        XCTAssertEqual(GarageDiorama.recommended(forKey: "ALISHAN"), .alishanForest)
        XCTAssertEqual(GarageDiorama.recommended(forKey: "SUMMER"), .alishanForest)
        XCTAssertEqual(GarageDiorama.recommended(forKey: "STEAM"), .alishanForest)

        // Taiwan branch lines & nostalgic slow trains
        XCTAssertEqual(GarageDiorama.recommended(forKey: "dieselRailcar"), .shifenOldStreet)
        XCTAssertEqual(GarageDiorama.recommended(forKey: "dieselExpress"), .shifenOldStreet)
        XCTAssertEqual(GarageDiorama.recommended(forKey: "BLUE"), .shifenOldStreet)

        // Taiwan high-speed / metro / light rail & Hong Kong
        XCTAssertEqual(GarageDiorama.recommended(forKey: "highSpeed"), .modernViaduct)
        XCTAssertEqual(GarageDiorama.recommended(forKey: "metroC341"), .modernViaduct)
        XCTAssertEqual(GarageDiorama.recommended(forKey: Map3DMTRAirportLine.expressKey), .modernViaduct)
        XCTAssertEqual(GarageDiorama.recommended(forKey: Map3DMTREastRailLine.key), .modernViaduct)

        // Japan
        XCTAssertEqual(GarageDiorama.recommended(forKey: Map3DN700S.key), .japanShinkansen)
        XCTAssertEqual(GarageDiorama.recommended(forKey: Map3DKyushu800.key), .japanShinkansen)
        XCTAssertEqual(GarageDiorama.recommended(forKey: Map3DKeikyuNew1000.key), .japanShinkansen)

        // Finland
        XCTAssertEqual(GarageDiorama.recommended(forKey: Map3DFinlandSr2.key), .nordicSnow)
        XCTAssertEqual(GarageDiorama.recommended(forKey: Map3DFinlandSleeper.key), .nordicSnow)
        XCTAssertEqual(GarageDiorama.recommended(forKey: Map3DFinlandSleeper.sr3Key), .nordicSnow)

        // Choice resolution
        XCTAssertEqual(GarageDiorama.Choice.auto.resolved(for: [Map3DFinlandSr2.key]), .nordicSnow)
        XCTAssertEqual(GarageDiorama.Choice.theme(.duoliangCoast).resolved(for: [Map3DFinlandSr2.key]), .duoliangCoast)
    }

    func testShowcaseContentDioramaIntegratesWithGroundFrameAndCamera() {
        let rows = Map3DShowcase.layout(keys: ["ALISHAN"])
        let content = Map3DShowcaseContent.diorama(rows, .alishanForest)
        let chunk = content.ground()
        let frame = content.frame()
        let camera = content.camera(.closeUp, viewport: (width: 390, height: 844))

        XCTAssertFalse(chunk.mesh.isEmpty)
        XCTAssertEqual(frame.instances.count, rows[0].cars.count)
        XCTAssertGreaterThan(camera.distance, 0)
    }

    func testTrilingualTrainStoriesCoverAllCatalogTrainsAndAvoidForbiddenTerms() {
        let forbidden = ["舊版", "earlier version", "old version", "旧版"]
        // Ensure curated stories cover Taiwan, Japan, Hong Kong and Finland.
        let curatedKeys = Set(GarageTrainStories.curated.keys)
        XCTAssertTrue(curatedKeys.contains("emu3000"))
        XCTAssertTrue(curatedKeys.contains("ALISHAN"))
        XCTAssertTrue(curatedKeys.contains(Map3DN700S.key))
        XCTAssertTrue(curatedKeys.contains(Map3DMTRAirportLine.expressKey))
        XCTAssertTrue(curatedKeys.contains(Map3DFinlandSleeper.key))

        // Every train in the entire garage catalog gets a complete trilingual card.
        for entry in Map3DShowcase.catalog {
            let story = GarageTrainStories.story(for: entry.key)
            XCTAssertFalse(story.highlights.isEmpty, "\(entry.key) missing highlights")
            for language in DisplayLanguage.allCases {
                let texts = [
                    story.tagline.text(in: language),
                    story.summary.text(in: language),
                    story.route.text(in: language),
                    story.era.text(in: language),
                    GarageTrainStories.gaugeLabel(for: entry.key, in: language)
                ] + story.highlights.map { $0.text(in: language) }

                for text in texts {
                    XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(entry.key) empty text for \(language)")
                    let lowered = text.lowercased()
                    for banned in forbidden {
                        XCTAssertFalse(lowered.contains(banned), "\(entry.key) contains forbidden wording '\(banned)': \(text)")
                    }
                }
            }
        }
    }
}
