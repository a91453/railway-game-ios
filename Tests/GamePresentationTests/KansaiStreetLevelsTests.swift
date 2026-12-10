import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1280 (KANSAI-ROAD-LEVELS): multi-part Kansai surveyed street levels
/// (`<part>/road_levels.dat`, `STRL` v2) across Osaka and all five prefecture
/// packs (`kansai`, `kansai-kyoto`, `kansai-hyogo`, `kansai-nara`,
/// `kansai-shiga`, `kansai-wakayama`).
final class KansaiStreetLevelsTests: XCTestCase {
    func testKansaiSixPartRoadLevelsLoadAndSampleEveryPrefecture() throws {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai))
        let urls = pack.files(named: "road_levels.dat")
        XCTAssertEqual(urls.count, 6, "Osaka base and all 5 prefecture parts ship road_levels.dat")
        XCTAssertTrue(MapPack.isWhole(pack.root), "manifest bytes match every <part>/road_levels.dat")

        let ground = try KansaiRailwaysTests.ground()
        let heights = try XCTUnwrap(ground.heights)
        let streetLevels = try XCTUnwrap(heights.streetLevels)

        // Urban street checkpoints sampled from each of the six Kansai packs:
        // Osaka (Namba Midosuji), Kyoto (Karasuma-dori / Kyoto Station),
        // Hyogo (Kobe Sannomiya Flower Road), Nara (Sanjo-dori / JR Nara),
        // Shiga (Otsu Chuo-odori), Wakayama (Keyaki-odori / JR Wakayama).
        let samples: [(name: String, lat: Double, lon: Double, expectedLevel: Float)] = [
            ("Osaka (Namba)", 34.66690, 135.50030, 3.00),
            ("Kyoto (Karasuma)", 34.98756, 135.75908, 28.00),
            ("Hyogo (Kobe Sannomiya)", 34.69332, 135.19572, 9.25),
            ("Nara (Sanjo-dori)", 34.68120, 135.82200, 68.00),
            ("Shiga (Otsu)", 35.00460, 135.86500, 99.50),
            ("Wakayama (Keyaki-odori)", 34.23230, 135.18950, 3.25),
        ]
        for sample in samples {
            let found = try XCTUnwrap(
                streetLevels.target(latitude: sample.lat, longitude: sample.lon),
                "\(sample.name) should resolve street level"
            )
            XCTAssertGreaterThan(found.weight, 0.7, sample.name)
            XCTAssertEqual(found.level, sample.expectedLevel, accuracy: 1.5, sample.name)
            let terrain = Float(heights.height(latitude: sample.lat, longitude: sample.lon))
            XCTAssertEqual(found.level, terrain, accuracy: 6.0, "\(sample.name) tracks ground DEM")
        }
    }
}
