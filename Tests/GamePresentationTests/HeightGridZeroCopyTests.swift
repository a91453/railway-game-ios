import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1690: ``HeightGrid`` reads its file in place, keeping the
/// bytes it was given (a mapped file stays mapped) rather than copying
/// them into arrays, and reads a `Data` slice, whose indices do not start
/// at 0, as it reads the whole.
final class HeightGridZeroCopyTests: XCTestCase {
    private static let rows: [[Int16]] = [[0, 0, 300, -7], [5, 5, 5, 200], [-30, 1_200, 1_200, 1_200]]

    private static func file(magic: String = "TWHG", version: Int = 1, rows: [[Int16]] = rows) -> Data {
        StreetLevelGridTests.file(magic: magic, version: version, north: 1, west: 0, cellDegrees: 0.5, rows: rows)
    }

    func testTheGridKeepsTheBytesItWasGivenRatherThanACopy() throws {
        let data = Self.file()
        let grid = try HeightGrid(data: data)
        let given = data.withUnsafeBytes { $0.baseAddress }
        let kept = grid.storage.withUnsafeBytes { $0.baseAddress }
        XCTAssertNotNil(given)
        XCTAssertEqual(kept, given, "the grid shares the file's bytes")
        XCTAssertEqual(grid.storage.count, data.count)
        XCTAssertEqual(grid.bodyStart, 4 + 2 + 2 + 8 * 3 + 4 * 2 + 4 * (Self.rows.count + 1))
        for (index, row) in Self.rows.enumerated() {
            XCTAssertEqual(grid.row(index), row)
        }
    }

    func testASliceWhoseIndicesDoNotStartAtZeroReadsAsTheWhole() throws {
        let whole = Self.file()
        let lead = Data(repeating: 0xEE, count: 37), tail = Data(repeating: 0xAB, count: 11)
        let padded = lead + whole + tail
        let slice = padded[lead.count..<(lead.count + whole.count)]
        XCTAssertEqual(slice.startIndex, 37, "the slice keeps its parent's indices")
        let fromSlice = try HeightGrid(data: slice)
        let fromWhole = try HeightGrid(data: whole)
        XCTAssertEqual(fromSlice.rows, fromWhole.rows)
        XCTAssertEqual(fromSlice.columns, fromWhole.columns)
        XCTAssertEqual(fromSlice.offsets, fromWhole.offsets)
        for index in Self.rows.indices {
            XCTAssertEqual(fromSlice.row(index), Self.rows[index])
        }
        for (latitude, longitude) in [(0.75, 1.25), (0.75, 1.5), (0.5, 1.5), (0.1, 0.3), (5.0, 5.0)] {
            XCTAssertEqual(fromSlice.height(latitude: latitude, longitude: longitude),
                           fromWhole.height(latitude: latitude, longitude: longitude))
        }
    }

    func testASliceCutShortOrRunningOnIsRefused() {
        let whole = Self.file()
        let padded = Data([1, 2, 3]) + whole + Data([9])
        XCTAssertThrowsError(try HeightGrid(data: padded[3..<(3 + whole.count - 1)]), "a row cut short")
        XCTAssertThrowsError(try HeightGrid(data: padded[3..<(3 + whole.count + 1)]), "a byte past the last row")
        XCTAssertThrowsError(try HeightGrid(data: padded[3..<20]), "shorter than its header")
        XCTAssertNoThrow(try HeightGrid(data: padded[3..<(3 + whole.count)]))
    }

    func testAMappedFileReadsAsTheSameBytesInMemory() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("heightgrid-zero-copy-\(UUID().uuidString).dat")
        try Self.file().write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let mapped = try Data(contentsOf: url, options: .alwaysMapped)
        let grid = try HeightGrid(data: mapped)
        for index in Self.rows.indices {
            XCTAssertEqual(grid.row(index), Self.rows[index])
        }
        XCTAssertEqual(grid.storage.withUnsafeBytes { $0.baseAddress }, mapped.withUnsafeBytes { $0.baseAddress })
    }

    func testARowThatDoesNotDecodeIsStillNil() throws {
        // A row of three heights on a grid of four columns.
        var short = Self.rows
        short[1] = [5, 5, 5]
        let data = StreetLevelGridTests.file(magic: "TWHG", version: 1, rows: [short[0], short[1]])
        let grid = try HeightGrid(data: (Data([0]) + data)[1...])
        XCTAssertEqual(grid.row(0), Self.rows[0])
        XCTAssertNil(grid.row(1))
    }

    func testStreetLevelsAndTheOtherGridsReadASliceToo() throws {
        let levels = StreetLevelGridTests.file(rows: [[StreetLevelGridTests.encodeV2(level: 12.5, quarters: 4), 0],
                                                      [0, StreetLevelGridTests.encodeV2(level: -3, quarters: 2)]])
        let padded = Data([7, 7]) + levels
        let fromSlice = try StreetLevelGrid(data: padded[2...])
        let fromWhole = try StreetLevelGrid(data: levels)
        XCTAssertEqual(fromSlice.grid.row(0), fromWhole.grid.row(0))
        XCTAssertEqual(fromSlice.grid.row(1), fromWhole.grid.row(1))
        XCTAssertEqual(fromSlice.format, .v2)
        let coverage = Self.file(magic: "TWCV")
        XCTAssertNoThrow(try CoverageGrid(data: (Data([1]) + coverage)[1...]))
    }
}
