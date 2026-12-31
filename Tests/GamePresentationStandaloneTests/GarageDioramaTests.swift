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

    /// Decision 1783: MTR urban, Airport Express, Tung Chung and Disneyland
    /// Resort lines show their 1,432 mm gauge in the garage card while East
    /// Rail, Tuen Ma and South Island lines keep 1,435 mm standard gauge.
    func testHongKongMTRGarageGaugeLabelsDistinguish1432And1435Millimetres() throws {
        let gauge1432Keys = [
            Map3DMTRAirportLine.expressKey,
            Map3DMTRAirportLine.tungChungKey,
            Map3DMTRDisneylandLine.key,
            Map3DMTRUrbanLine.key,
        ]
        for key in gauge1432Keys {
            let entry = try XCTUnwrap(Map3DShowcase.entry(key), key)
            XCTAssertEqual(entry.gauge, 1.432, accuracy: 0.0001, key)
            XCTAssertEqual(GarageTrainStories.gaugeLabel(for: key, in: .english), "1,432 mm MTR gauge", key)
            XCTAssertEqual(GarageTrainStories.gaugeLabel(for: key, in: .traditionalChinese), "1,432 mm 港鐵軌距", key)
            XCTAssertEqual(GarageTrainStories.gaugeLabel(for: key, in: .japanese), "1,432 mm MTR軌間", key)
        }

        let gauge1435Keys = [
            Map3DMTREastRailLine.key,
            Map3DMTRTuenMaLine.key,
            Map3DMTRSouthIslandLine.key,
        ]
        for key in gauge1435Keys {
            let entry = try XCTUnwrap(Map3DShowcase.entry(key), key)
            XCTAssertEqual(entry.gauge, 1.435, accuracy: 0.0001, key)
            XCTAssertEqual(GarageTrainStories.gaugeLabel(for: key, in: .english), "1,435 mm standard gauge", key)
            XCTAssertEqual(GarageTrainStories.gaugeLabel(for: key, in: .traditionalChinese), "1,435 mm 標準軌", key)
            XCTAssertEqual(GarageTrainStories.gaugeLabel(for: key, in: .japanese), "1,435 mm 標準軌", key)
        }

        // Adjacent non-standard gauges remain untouched.
        XCTAssertEqual(try XCTUnwrap(Map3DShowcase.entry(Map3DHKPeakTram.key)).gauge, 1.52, accuracy: 0.0001)
        XCTAssertEqual(GarageTrainStories.gaugeLabel(for: Map3DKeio5000.key, in: .english), "1,372 mm Scotch gauge")

        // Showcase ground and modern viaduct diorama build cleanly for all four 1,432 mm sets.
        let rows = Map3DShowcase.layout(keys: gauge1432Keys)
        XCTAssertEqual(rows.count, gauge1432Keys.count)
        XCTAssertFalse(Map3DShowcase.ground(rows).mesh.isEmpty)
        XCTAssertFalse(GarageDiorama.ground(rows, theme: .modernViaduct).mesh.isEmpty)
    }
}
