import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1224: Taiwan surveyed street levels (`taiwan_road_levels.dat`, `STRL` v2)
/// across the main island (MOI 20 m DTM), Kinmen (TM2 119°), and outlying islets
/// (Copernicus DEM / `taiwan_heights.dat` fallback).
final class TaiwanStreetLevelsTests: XCTestCase {
    func testTaiwanRoadLevelsLoadAndSampleIslandCities() throws {
        let data = RealWorldData.load(overseas: [], file: RealWorldDataLoadTests.file)
        XCTAssertEqual(data.issues, [])
        let heights = try XCTUnwrap(data.heights)
        let streetLevels = try XCTUnwrap(heights.streetLevels)

        let samples: [(name: String, lat: Double, lon: Double, expectedLevel: Float)] = [
            ("Taipei", 25.04659, 121.51703, 4.25),
            ("Maokong", 24.96803, 121.58799, 302.25),
            ("Taichung", 24.13731, 120.68623, 75.75),
            ("Kaohsiung", 22.63899, 120.30183, 5.75),
            ("Hualien", 23.99299, 121.60183, 13.00),
            ("Kinmen", 24.43603, 118.31799, 18.00),
            ("Penghu", 23.57099, 119.57903, 16.75),
        ]
        for sample in samples {
            let found = try XCTUnwrap(
                streetLevels.target(latitude: sample.lat, longitude: sample.lon),
                "\(sample.name) should resolve street level"
            )
            XCTAssertGreaterThan(found.weight, 0.7, sample.name)
            XCTAssertEqual(found.level, sample.expectedLevel, accuracy: 1.5, sample.name)
        }
    }
}
