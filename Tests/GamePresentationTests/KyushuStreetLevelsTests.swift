import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1223: multi-part Kyushu surveyed street levels (`<part>/road_levels.dat`,
/// `STRL` v2) and seam-free bilinear blending across cropped prefecture parts.
final class KyushuStreetLevelsTests: XCTestCase {
    func testCombinedAdjacentPartsInterpolateAcrossSeamWithoutWeightDrop() throws {
        let cell = 0.00008
        let topNorth = 33.5000
        let west = 130.4000
        let bottomNorth = topNorth - 3 * cell
        // STRL v2 cell pattern: 1 + step * 4 + 3 (weight = 1.0), step = round((z + 100) * 4)
        let top = try StreetLevelGrid(data: Self.makeSTRLv2(north: topNorth, west: west, cell: cell, rows: 3, columns: 2, elevations: [
            [10.0, 10.0],
            [10.0, 10.0],
            [10.0, 10.0],
        ]))
        let bottom = try StreetLevelGrid(data: Self.makeSTRLv2(north: bottomNorth, west: west, cell: cell, rows: 3, columns: 2, elevations: [
            [14.0, 14.0],
            [14.0, 14.0],
            [14.0, 14.0],
        ]))
        let combined = try XCTUnwrap(StreetLevelGrid.combined([top, bottom]))
        let single = try XCTUnwrap(StreetLevelGrid.combined([top]))
        // Seam between row 2 (of `top`) and row 0 (of `bottom`): lat = topNorth - 3.0 * cell.
        let seamLat = topNorth - 3.0 * cell
        let midLon = west + 1.0 * cell
        let seamSample = try XCTUnwrap(combined.target(latitude: seamLat, longitude: midLon))
        XCTAssertEqual(seamSample.level, 12.0, accuracy: 0.02)
        XCTAssertEqual(seamSample.weight, 1.0, accuracy: 0.001)

        let upperSample = try XCTUnwrap(combined.target(latitude: topNorth - 1.5 * cell, longitude: midLon))
        let singleSample = try XCTUnwrap(single.target(latitude: topNorth - 1.5 * cell, longitude: midLon))
        XCTAssertEqual(upperSample.level, singleSample.level, accuracy: 0.001)
        XCTAssertEqual(upperSample.weight, singleSample.weight, accuracy: 0.001)
    }

    func testFukuokaEightPartRoadLevelsLoadAndSampleEveryPrefecture() throws {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka))
        let urls = pack.files(named: "road_levels.dat")
        XCTAssertEqual(urls.count, 8, "Fukuoka and all 7 prefecture parts ship road_levels.dat")
        XCTAssertTrue(MapPack.isWhole(pack.root), "manifest bytes match every <part>/road_levels.dat")

        let ground = try FukuokaRailwaysTests.ground()
        let heights = try XCTUnwrap(ground.heights)
        let streetLevels = try XCTUnwrap(heights.streetLevels)

        let samples: [(name: String, lat: Double, lon: Double, expectedLevel: Float)] = [
            ("Fukuoka", 33.58972, 130.42137, 3.25),
            ("Saga", 33.26428, 130.29737, 3.75),
            ("Nagasaki", 32.75228, 129.87201, 3.00),
            ("Kumamoto", 32.80004, 130.71001, 13.75),
            ("Kagoshima", 31.58396, 130.54297, 5.50),
            ("Miyazaki", 31.91612, 131.43169, 6.25),
            ("Oita", 33.23244, 131.60593, 5.50),
            ("Yamaguchi", 33.95068, 130.92225, 2.50),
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

    private static func makeSTRLv2(
        north: Double,
        west: Double,
        cell: Double,
        rows: Int,
        columns: Int,
        elevations: [[Float]]
    ) -> Data {
        func appendVarint(_ v: Int, to out: inout Data) {
            var x = UInt(bitPattern: v)
            while x >= 0x80 {
                out.append(UInt8((x & 0x7F) | 0x80))
                x >>= 7
            }
            out.append(UInt8(x))
        }
        var offsets: [UInt32] = [0]
        var body = Data()
        for r in 0..<rows {
            var prev = 0
            for c in 0..<columns {
                let step = Int(((elevations[r][c] + 100.0) * 4.0).rounded())
                let raw = 1 + step * 4 + 3
                let signed = raw >= 32768 ? raw - 65536 : raw
                let delta = signed - prev
                if delta == 0 {
                    appendVarint(0, to: &body)
                    appendVarint(1, to: &body)
                } else {
                    let zig = delta > 0 ? (delta << 1) : ((-delta << 1) - 1)
                    appendVarint(zig, to: &body)
                    prev = signed
                }
            }
            offsets.append(UInt32(body.count))
        }
        var data = Data("STRL".utf8)
        func appendLE<T>(_ value: T) {
            var copy = value
            withUnsafeBytes(of: &copy) { data.append(contentsOf: $0) }
        }
        appendLE(UInt16(2).littleEndian)
        appendLE(UInt16(0).littleEndian)
        appendLE(north)
        appendLE(west)
        appendLE(cell)
        appendLE(UInt32(rows).littleEndian)
        appendLE(UInt32(columns).littleEndian)
        for off in offsets { appendLE(off.littleEndian) }
        data.append(body)
        return data
    }
}
