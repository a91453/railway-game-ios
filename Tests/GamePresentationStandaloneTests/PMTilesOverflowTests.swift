import Foundation
@testable import GamePresentation
import XCTest

final class PMTilesOverflowTests: XCTestCase {
    private func archive(_ directory: [UInt8]) throws -> PMTilesArchive {
        var data = Data(repeating: 0, count: 127)
        data.replaceSubrange(0..<7, with: "PMTiles".utf8)
        data[7] = 3
        data[8] = 127
        data[16] = UInt8(directory.count)
        data[56] = 127
        data[97] = 1
        data[98] = 1
        data.append(contentsOf: directory)
        return try PMTilesArchive(data: data)
    }

    func testMalformedDirectoryArithmetic() throws {
        let prefix = [UInt8](repeating: 0xff, count: 9)
        let maximum = prefix + [1] // UInt64.max
        let signedMaximum = [UInt8](repeating: 0xff, count: 8) + [0x7f]
        let directories: [[UInt8]] = [
            maximum,
            [1] + prefix + [2, 1, 1, 1], // tenth byte exceeds 64 bits
            [2] + maximum + [1, 1, 1, 1, 1, 1, 0], // cumulative tile ID
            [1, 0] + maximum + [1, 1],
            [1, 0, 1] + maximum + [1],
            [1, 0, 1, 1] + maximum,
            [2, 0, 1, 1, 1, 2, 1] + signedMaximum + [0], // implicit offset
            [1, 0, 1, 1, 0] // no previous offset
        ]
        for directory in directories {
            let tiles = try archive(directory)
            XCTAssertThrowsError(try tiles.entries(offset: 127, length: directory.count), "\(directory)") {
                XCTAssertEqual($0 as? PMTilesArchive.Failure, .malformed)
            }
        }
    }

    func testTileRangeOverflow() throws {
        let maximum = [UInt8](repeating: 0xff, count: 8) + [0x7f]
        for directory in [[1, 0, 1, 1] + maximum, [1, 0, 1] + maximum + [1]] {
            let tiles = try archive(directory)
            XCTAssertThrowsError(try tiles.tile(zoom: 0, x: 0, y: 0)) {
                XCTAssertEqual($0 as? PMTilesArchive.Failure, .malformed)
            }
        }
    }
}
