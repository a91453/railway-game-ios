import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1496: `fields/1` tiles as `tools/field-parcels/
/// build_field_tiles.py` writes them, read and written back by
/// `Map3DFieldParcelsCodec` byte for byte. The golden block below is the
/// tool's `--emit-swift-fixture` output, verbatim; the tool's
/// `test_field_tiles.py` fails when the two differ.
final class Map3DFieldParcelsCodecTests: XCTestCase {
    private func goldenData() throws -> Data {
        let hex = Map3DFieldParcelsGolden.hex.filter { !$0.isWhitespace }
        return try XCTUnwrap(Self.data(hex: hex))
    }

    private static func data(hex: String) -> Data? {
        let digits = Array(hex.utf8)
        guard digits.count.isMultiple(of: 2) else { return nil }
        var out: [UInt8] = []
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let byte = UInt8(String(decoding: digits[index...index + 1], as: UTF8.self), radix: 16) else { return nil }
            out.append(byte)
        }
        return Data(out)
    }

    private func decodeFailure(_ bytes: [UInt8], file: StaticString = #filePath, line: UInt = #line) -> Map3DFieldParcelsCodec.Failure? {
        do throws(Map3DFieldParcelsCodec.Failure) {
            _ = try Map3DFieldParcelsCodec.decodeTile(Data(bytes))
            XCTFail("decoded \(bytes)", file: file, line: line)
            return nil
        } catch {
            return error
        }
    }

    private func encodeFailure(_ parcels: [Map3DFieldParcel]) -> Map3DFieldParcelsCodec.Failure? {
        do throws(Map3DFieldParcelsCodec.Failure) {
            _ = try Map3DFieldParcelsCodec.encodeTile(parcels)
            return nil
        } catch {
            return error
        }
    }

    private static let square = [
        Map3DFieldParcelPoint(x: 0, y: 0), Map3DFieldParcelPoint(x: 0, y: 10),
        Map3DFieldParcelPoint(x: 10, y: 10), Map3DFieldParcelPoint(x: 10, y: 0),
    ]

    // MARK: The tool's golden tile

    func testGoldenTileDecodesToTheToolsParcels() throws {
        let data = try goldenData()
        XCTAssertEqual(data.count, 105)
        let parcels = try Map3DFieldParcelsCodec.decodeTile(data)
        XCTAssertEqual(parcels.count, 5)
        XCTAssertEqual(parcels, Map3DFieldParcelsGolden.parcels)
        XCTAssertEqual(parcels.map(\.colorSeed), [8, 6, 7, 9, 5])
        XCTAssertEqual(parcels.map(\.confidenceBand), [3, 2, 0, 2, 1])
        XCTAssertEqual(parcels.map(\.cropHint), [0, 0, 0, 0, 0])
        XCTAssertEqual(parcels.map(\.points.count), [4, 4, 6, 4, 8])
        // The first two paddies share an edge, the L borders both.
        XCTAssertEqual(parcels[0].points[2], parcels[1].points[1])
        XCTAssertEqual(parcels[0].points[3], parcels[1].points[0])
        XCTAssertEqual(parcels[2].points[0], parcels[0].points[1])
        // The fourth reaches past the tile's east edge.
        XCTAssertGreaterThan(parcels[3].points.map(\.x).max() ?? 0, Map3DFieldParcelsCodec.extent)
    }

    func testGoldenOutlinesAreCounterClockwiseOpenAndStartNorthmost() throws {
        for parcel in try Map3DFieldParcelsCodec.decodeTile(goldenData()) {
            let points = parcel.points
            XCTAssertTrue(Map3DFieldParcelsCodec.pointCounts.contains(points.count))
            XCTAssertNotEqual(points.first, points.last)
            XCTAssertEqual(Set(points).count, points.count)
            // Twice the area seen from above (y runs south): positive is
            // counter-clockwise, as the tool's `area`.
            var twice = 0
            for index in points.indices {
                let a = points[(index + points.count - 1) % points.count], b = points[index]
                twice += a.x * b.y - b.x * a.y
            }
            XCTAssertGreaterThan(-twice, 0)
            let north = points.min { ($0.y, $0.x) < ($1.y, $1.x) }
            XCTAssertEqual(points.first, north)
        }
    }

    func testGoldenTileRoundTripsByteForByte() throws {
        let data = try goldenData()
        let once = try Map3DFieldParcelsCodec.encodeTile(Map3DFieldParcelsGolden.parcels)
        let twice = try Map3DFieldParcelsCodec.encodeTile(Map3DFieldParcelsCodec.decodeTile(once))
        XCTAssertEqual(once, data)
        XCTAssertEqual(twice, data)
        XCTAssertEqual(once.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined(),
                       Map3DFieldParcelsGolden.hex.filter { !$0.isWhitespace })
    }

    func testGoldenTileSitsOnChanghuasPlain() throws {
        let corner = Map3DFieldParcelsCodec.worldMeters(tileX: Map3DFieldParcelsGolden.tileX, tileY: Map3DFieldParcelsGolden.tileY,
                                                        point: Map3DFieldParcelPoint(x: 0, y: 0))
        let radius = Map3DFieldParcelsCodec.earthRadius
        let longitude = corner.x / radius * 180 / .pi
        let latitude = (2 * atan(exp(corner.y / radius)) - .pi / 2) * 180 / .pi
        XCTAssertEqual(longitude, 120.4486, accuracy: 1e-4)
        XCTAssertEqual(latitude, 23.9511, accuracy: 1e-4)
    }

    // MARK: Seasons

    func testTwelveMonthsFollowTheTwoCropYear() {
        for seed in UInt8(0)...15 {
            let parcel = Map3DFieldParcel(colorSeed: seed, confidenceBand: 0, cropHint: 0, points: Self.square)
            let seasons = (1...12).map { parcel.season(month: $0) }
            XCTAssertEqual(seasons.filter { $0 == .planting }.count, 4)
            XCTAssertEqual(seasons.filter { $0 == .growing }.count, 3)
            XCTAssertEqual(seasons.filter { $0 == .ripening }.count, 3)
            XCTAssertEqual(seasons.filter { $0 == .fallow }.count, 2)
            for month in 1...12 {
                let index = parcel.seasonalPaletteIndex(month: month)
                XCTAssertTrue((0..<Map3DFieldParcel.paletteSize).contains(index))
                XCTAssertEqual(index, parcel.seasonalPaletteIndex(month: month))
                XCTAssertEqual(index / Map3DFieldParcel.shades, parcel.season(month: month).rawValue)
                XCTAssertEqual(index % Map3DFieldParcel.shades, Int(seed & 3))
                // Months outside 1–12 wrap round the year.
                XCTAssertEqual(parcel.seasonalPaletteIndex(month: month + 12), index)
                XCTAssertEqual(parcel.seasonalPaletteIndex(month: month - 24), index)
            }
        }
    }

    func testLateSeedsRunAMonthBehind() {
        let early = Map3DFieldParcel(colorSeed: 2, confidenceBand: 0, cropHint: 0, points: Self.square)
        let late = Map3DFieldParcel(colorSeed: 10, confidenceBand: 0, cropHint: 0, points: Self.square)
        XCTAssertEqual(early.season(month: 6), .ripening)
        XCTAssertEqual(late.season(month: 6), .growing)
        for month in 1...12 {
            XCTAssertEqual(late.season(month: month + 1), early.season(month: month))
        }
        XCTAssertEqual(early.season(month: 1), .fallow)
        XCTAssertEqual(early.season(month: 3), .planting)
        XCTAssertEqual(early.season(month: 10), .ripening)
        // A plain of every seed is never one colour.
        let golden = Map3DFieldParcelsGolden.parcels
        for month in 1...12 {
            XCTAssertGreaterThan(Set(golden.map { $0.seasonalPaletteIndex(month: month) }).count, 1)
        }
    }

    // MARK: Broken tiles

    func testBrokenTilesThrowTheirFailure() {
        XCTAssertEqual(decodeFailure([]), .truncatedData)
        XCTAssertEqual(decodeFailure([2, 0]), .unsupportedVersion(2))
        XCTAssertEqual(decodeFailure([0]), .unsupportedVersion(0))
        XCTAssertEqual(decodeFailure([1]), .truncatedData)
        XCTAssertEqual(decodeFailure([1, 0x81]), .truncatedData)
        XCTAssertEqual(decodeFailure([1] + [UInt8](repeating: 0xFF, count: 10) + [0]), .malformedVarint)
        // 4,097 parcels, or more than the bytes can hold.
        XCTAssertEqual(decodeFailure([1, 0x81, 0x20] + [UInt8](repeating: 0, count: 40_000)), .excessiveParcelCount(4097))
        XCTAssertEqual(decodeFailure([1, 2, 0, 3, 0, 0, 0, 0, 0, 0]), .excessiveParcelCount(2))
        // A band of 4, and a header past 12 bits.
        XCTAssertEqual(decodeFailure([1, 1, 0x40, 3, 0, 0, 0, 0, 0, 0]), .invalidHeader(0x40))
        XCTAssertEqual(decodeFailure([1, 1, 0x80, 0x20, 3, 0, 0, 0, 0, 0]), .invalidHeader(0x1000))
        XCTAssertEqual(decodeFailure([1, 1, 0, 2, 0, 0, 2, 2, 0, 0]), .invalidPointCount(2))
        XCTAssertEqual(decodeFailure([1, 1, 0, 65] + [UInt8](repeating: 0, count: 130)), .invalidPointCount(65))
        // zigzag 12,290 is +6,145; zigzag 4,097 is -2,049.
        XCTAssertEqual(decodeFailure([1, 1, 0, 3, 0x82, 0x60, 0, 0, 0, 0, 0]), .coordinateOutOfRange(x: 6145, y: 0))
        XCTAssertEqual(decodeFailure([1, 1, 0, 3, 0, 0x81, 0x20, 0, 0, 0, 0]), .coordinateOutOfRange(x: 0, y: -2049))
        // A header written in two bytes leaves the last point short.
        XCTAssertEqual(decodeFailure([1, 1, 0x80, 0, 3, 0, 0, 2, 0, 0]), .truncatedData)
        XCTAssertEqual(decodeFailure([1, 1, 0, 3, 0, 0, 2, 0, 0, 2, 7]), .trailingData(1))
        XCTAssertEqual(decodeFailure([1, 0, 0]), .trailingData(1))
        // The edges themselves are allowed: +6,144 is zigzag 12,288, -2,048 is 4,095.
        XCTAssertEqual(try Map3DFieldParcelsCodec.decodeTile(Data([1, 1, 0, 3, 0x80, 0x60, 0xFF, 0x1F, 0, 0, 0, 0])).first?.points,
                       Array(repeating: Map3DFieldParcelPoint(x: 6144, y: -2048), count: 3))
    }

    func testEveryCutAndEveryChangedByteOfTheGoldenTileIsSafe() throws {
        let bytes = [UInt8](try goldenData())
        for length in 0..<bytes.count {
            XCTAssertNotNil(decodeFailure(Array(bytes[0..<length])), "cut at \(length)")
        }
        for index in bytes.indices {
            for value: UInt8 in [0x00, 0x01, 0x7F, 0x80, 0xFF] where value != bytes[index] {
                var changed = bytes
                changed[index] = value
                // Either a failure or parcels that obey the format.
                if let parcels = try? Map3DFieldParcelsCodec.decodeTile(Data(changed)) {
                    for parcel in parcels {
                        XCTAssertTrue(Map3DFieldParcelsCodec.pointCounts.contains(parcel.points.count))
                        XCTAssertLessThanOrEqual(parcel.confidenceBand, 3)
                        XCTAssertTrue(parcel.points.allSatisfy {
                            Map3DFieldParcelsCodec.coordinates.contains($0.x) && Map3DFieldParcelsCodec.coordinates.contains($0.y)
                        })
                    }
                }
            }
        }
        // A slice of a larger buffer reads as its own bytes.
        let padded = Data([9, 9] + bytes)
        XCTAssertEqual(try Map3DFieldParcelsCodec.decodeTile(padded.dropFirst(2)), Map3DFieldParcelsGolden.parcels)
    }

    // MARK: Writing

    func testEncoderRefusesWhatTheDecoderRefuses() {
        let good = Map3DFieldParcel(colorSeed: 15, confidenceBand: 3, cropHint: 15, points: Self.square)
        XCTAssertNil(encodeFailure([good]))
        XCTAssertEqual(encodeFailure([Map3DFieldParcel(colorSeed: 16, confidenceBand: 0, cropHint: 0, points: Self.square)]),
                       .invalidHeader(0x1000))
        XCTAssertEqual(encodeFailure([Map3DFieldParcel(colorSeed: 0, confidenceBand: 4, cropHint: 0, points: Self.square)]),
                       .invalidHeader(0x40))
        XCTAssertEqual(encodeFailure([Map3DFieldParcel(colorSeed: 0, confidenceBand: 0, cropHint: 16, points: Self.square)]),
                       .invalidHeader(16))
        XCTAssertEqual(encodeFailure([Map3DFieldParcel(colorSeed: 0, confidenceBand: 0, cropHint: 0, points: Array(Self.square[0..<2]))]),
                       .invalidPointCount(2))
        let many = (0..<65).map { Map3DFieldParcelPoint(x: $0, y: $0 % 2) }
        XCTAssertEqual(encodeFailure([Map3DFieldParcel(colorSeed: 0, confidenceBand: 0, cropHint: 0, points: many)]),
                       .invalidPointCount(65))
        let far = Self.square + [Map3DFieldParcelPoint(x: -2049, y: 0)]
        XCTAssertEqual(encodeFailure([Map3DFieldParcel(colorSeed: 0, confidenceBand: 0, cropHint: 0, points: far)]),
                       .coordinateOutOfRange(x: -2049, y: 0))
        XCTAssertEqual(encodeFailure(Array(repeating: good, count: Map3DFieldParcelsCodec.maximumParcels + 1)),
                       .excessiveParcelCount(Map3DFieldParcelsCodec.maximumParcels + 1))
    }

    func testRoundTripsAtTheLimitsAreDeterministic() throws {
        XCTAssertEqual(try Map3DFieldParcelsCodec.encodeTile([]), Data([1, 0]))
        XCTAssertEqual(try Map3DFieldParcelsCodec.decodeTile(Data([1, 0])), [])
        let corners = [
            Map3DFieldParcelPoint(x: -2048, y: -2048), Map3DFieldParcelPoint(x: -2048, y: 6144),
            Map3DFieldParcelPoint(x: 6144, y: 6144), Map3DFieldParcelPoint(x: 6144, y: -2048),
        ]
        let sixtyFour = (0..<64).map { Map3DFieldParcelPoint(x: 2048 + $0 * 60, y: $0.isMultiple(of: 2) ? 0 : 4096) }
        var parcels = [
            Map3DFieldParcel(colorSeed: 0, confidenceBand: 0, cropHint: 0, points: corners),
            Map3DFieldParcel(colorSeed: 15, confidenceBand: 3, cropHint: 15, points: sixtyFour),
        ]
        parcels += (0..<200).map { index in
            Map3DFieldParcel(colorSeed: UInt8(index % 16), confidenceBand: UInt8(index % 4), cropHint: UInt8(index % 3),
                             points: Self.square.map { Map3DFieldParcelPoint(x: $0.x + index * 20, y: $0.y - index * 10) })
        }
        let once = try Map3DFieldParcelsCodec.encodeTile(parcels)
        XCTAssertEqual(try Map3DFieldParcelsCodec.encodeTile(parcels), once)
        XCTAssertEqual(try Map3DFieldParcelsCodec.decodeTile(once), parcels)
        XCTAssertEqual(try Map3DFieldParcelsCodec.encodeTile(Map3DFieldParcelsCodec.decodeTile(once)), once)
    }

    // MARK: Where a tile lies

    func testWorldMetersIsWebMercator() {
        let half = Double.pi * Map3DFieldParcelsCodec.earthRadius
        let tile = 2 * half / 65_536
        let origin = Map3DFieldParcelsCodec.worldMeters(tileX: 0, tileY: 0, point: Map3DFieldParcelPoint(x: 0, y: 0))
        XCTAssertEqual(origin.x, -half, accuracy: 1e-6)
        XCTAssertEqual(origin.y, half, accuracy: 1e-6)
        let middle = Map3DFieldParcelsCodec.worldMeters(tileX: 32_768, tileY: 32_768, point: Map3DFieldParcelPoint(x: 0, y: 0))
        XCTAssertEqual(middle.x, 0, accuracy: 1e-6)
        XCTAssertEqual(middle.y, 0, accuracy: 1e-6)
        XCTAssertEqual(tile, 611.4962, accuracy: 1e-4)
        let corner = Map3DFieldParcelsCodec.worldMeters(tileX: 32_768, tileY: 32_768, point: Map3DFieldParcelPoint(x: 4096, y: 4096))
        XCTAssertEqual(corner.x, tile, accuracy: 1e-6)
        XCTAssertEqual(corner.y, -tile, accuracy: 1e-6)
        // The next tile's corner is this one's far edge.
        let next = Map3DFieldParcelsCodec.worldMeters(tileX: 32_769, tileY: 32_767, point: Map3DFieldParcelPoint(x: 0, y: 4096))
        XCTAssertEqual(next.x, corner.x, accuracy: 1e-6)
        XCTAssertEqual(next.y, 0, accuracy: 1e-6)
        // Half a tile past the edge, the most a point may reach.
        let reach = Map3DFieldParcelsCodec.worldMeters(tileX: 32_768, tileY: 32_768, point: Map3DFieldParcelPoint(x: -2048, y: 6144))
        XCTAssertEqual(reach.x, -tile / 2, accuracy: 1e-6)
        XCTAssertEqual(reach.y, -tile * 1.5, accuracy: 1e-6)
    }
}

// BEGIN fields/1 golden (tools/field-parcels/build_field_tiles.py --emit-swift-fixture)
enum Map3DFieldParcelsGolden {
    static let tileX = 54695
    static let tileY = 28275
    static let sha256 = "1288c1b1fd7c43d3ead1325d0b1aa56d791e483e52518d7f3981d75e6268da2d"
    static let hex = """
        0105b01004ca04f00600dc0596090000db05a00c04000000dc0594090000db05
        800e06a912dc05009609aa120000cb0493090000c904a01204c22be215009409
        ba0b00009309900a08ad22b807eb0296019501ec029601ea02ec029601ea0295
        019601e9029501eb02
        """
    static let parcels: [Map3DFieldParcel] = [
        Map3DFieldParcel(colorSeed: 8, confidenceBand: 3, cropHint: 0, points: [
            .init(x: 293, y: 440), .init(x: 293, y: 806), .init(x: 880, y: 806), .init(x: 880, y: 440),
        ]),
        Map3DFieldParcel(colorSeed: 6, confidenceBand: 2, cropHint: 0, points: [
            .init(x: 880, y: 440), .init(x: 880, y: 806), .init(x: 1466, y: 806), .init(x: 1466, y: 440),
        ]),
        Map3DFieldParcel(colorSeed: 7, confidenceBand: 0, cropHint: 0, points: [
            .init(x: 293, y: 806), .init(x: 293, y: 1393), .init(x: 1466, y: 1393), .init(x: 1466, y: 1099),
            .init(x: 880, y: 1099), .init(x: 880, y: 806),
        ]),
        Map3DFieldParcel(colorSeed: 9, confidenceBand: 2, cropHint: 0, points: [
            .init(x: 3665, y: 2199), .init(x: 3665, y: 2785), .init(x: 4398, y: 2785), .init(x: 4398, y: 2199),
        ]),
        Map3DFieldParcel(colorSeed: 5, confidenceBand: 1, cropHint: 0, points: [
            .init(x: 2199, y: 2675), .init(x: 2017, y: 2750), .init(x: 1942, y: 2932), .init(x: 2017, y: 3113),
            .init(x: 2199, y: 3188), .init(x: 2380, y: 3113), .init(x: 2455, y: 2932), .init(x: 2380, y: 2750),
        ]),
    ]
}
// END fields/1 golden
