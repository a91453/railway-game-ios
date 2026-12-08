import Foundation
import GameCore
import XCTest

@testable import GamePresentation

/// Decision 1176: the surveyed street levels of Hong Kong's pack
/// (``StreetLevelGrid``) and how a road's bed takes them
/// (``Map3DStreetLevels``).
final class StreetLevelGridTests: XCTestCase {
    /// Writes a street-level grid buffer in `HeightGrid`'s binary form.
    static func file(
        magic: String = "STRL",
        version: Int = 2,
        north: Double = 24.0,
        west: Double = 121.0,
        cellDegrees: Double = 0.25,
        rows heights: [[Int16]]
    ) -> Data {
        var bytes = Array(magic.utf8)
        func little(_ value: UInt64, _ size: Int) {
            bytes += (0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * UInt64($0))) }
        }
        func varint(_ value: Int, into out: inout [UInt8]) {
            var value = value
            while value >= 0x80 {
                out.append(UInt8(value & 0x7F) | 0x80)
                value >>= 7
            }
            out.append(UInt8(value))
        }
        var body: [UInt8] = [], offsets = [0]
        for row in heights {
            var previous = 0, index = 0
            while index < row.count {
                let current = Int(row[index])
                let difference = current - previous
                if difference == 0 {
                    var end = index
                    while end < row.count, Int(row[end]) == previous { end += 1 }
                    body.append(0)
                    varint(end - index, into: &body)
                    index = end
                } else {
                    varint((difference << 1) ^ (difference >> 63), into: &body)
                    previous = current
                    index += 1
                }
            }
            offsets.append(body.count)
        }
        little(UInt64(version), 2)
        little(0, 2)
        little(north.bitPattern, 8)
        little(west.bitPattern, 8)
        little(cellDegrees.bitPattern, 8)
        little(UInt64(heights.count), 4)
        little(UInt64(heights.first?.count ?? 0), 4)
        for offset in offsets { little(UInt64(offset), 4) }
        return Data(bytes + body)
    }

    static func encodeV1(level: Float, quarters: Int) -> Int16 {
        let decimetres = Int((level * 10).rounded())
        let pattern = UInt16(1 + (decimetres + 2000) * 4 + (quarters - 1))
        return Int16(bitPattern: pattern)
    }

    static func encodeV2(level: Float, quarters: Int) -> Int16 {
        let step = Int(((level + 100) * 4).rounded())
        let pattern = UInt16(1 + step * 4 + (quarters - 1))
        return Int16(bitPattern: pattern)
    }

    func testACellHoldsALevelAndAWeight() {
        XCTAssertNil(StreetLevelGrid.cell(0))
        // 12.3 m at the whole weight; 0 m at a quarter; 950 m (past 15 bits).
        XCTAssertEqual(StreetLevelGrid.cell(Int16(1 + (123 + 2000) * 4 + 3))?.level, 12.3)
        XCTAssertEqual(StreetLevelGrid.cell(Int16(1 + (123 + 2000) * 4 + 3))?.weight, 1)
        XCTAssertEqual(StreetLevelGrid.cell(Int16(1 + 2000 * 4))?.weight, 0.25)
        let high = StreetLevelGrid.cell(Int16(bitPattern: UInt16(1 + (9500 + 2000) * 4 + 1)))
        XCTAssertEqual(high?.level, 950)
        XCTAssertEqual(high?.weight, 0.5)
    }

    /// Decision 1218 (`STRL` v2): 0.25 m steps from -100 m up to +3,995.5 m
    /// cover all of Taiwan's mountain highways within `UInt16` (`1...65532`).
    func testV2CellEncodingAndBounds() throws {
        XCTAssertNil(StreetLevelGrid.cell(0, format: .v2))
        XCTAssertNil(StreetLevelGrid.cell(Int16(bitPattern: 65_533), format: .v2))
        XCTAssertNil(StreetLevelGrid.cell(Int16(bitPattern: UInt16.max), format: .v2))
        let cases: [(Float, Int, Float)] = [
            (-100.0, 1, 0.25),
            (0.0, 2, 0.5),
            (1438.25, 3, 0.75),
            (2200.0, 4, 1.0),
            (3275.0, 2, 0.5),
            (3995.5, 4, 1.0),
        ]
        for (level, quarters, weight) in cases {
            let decoded = try XCTUnwrap(StreetLevelGrid.cell(Self.encodeV2(level: level, quarters: quarters), format: .v2))
            XCTAssertEqual(decoded.level, level, accuracy: 0.001, "level \(level)")
            XCTAssertEqual(decoded.weight, weight, accuracy: 0.001, "weight \(weight)")
        }
    }

    /// Both `HKRL` v1 and `STRL` v2 round-trip through `StreetLevelGrid`,
    /// while mismatched magic/version pairs and truncated files are rejected.
    func testV1AndV2BuffersRoundTripAndRejectWrongFormatOrVersion() throws {
        // v1 (`HKRL`, version 1)
        let v1Data = Self.file(
            magic: "HKRL",
            version: 1,
            north: 23.0,
            west: 114.0,
            cellDegrees: 0.25,
            rows: [
                [Self.encodeV1(level: 12.3, quarters: 4), Self.encodeV1(level: 1438.2, quarters: 2)],
                [Self.encodeV1(level: 0.0, quarters: 1), Self.encodeV1(level: 950.0, quarters: 3)],
            ]
        )
        let v1Grid = try StreetLevelGrid(data: v1Data)
        // Middle of cell (0, 0) at (22.875, 114.125): fx=0, fy=0 -> exact cell (0, 0).
        let v1Target = try XCTUnwrap(v1Grid.target(latitude: 22.875, longitude: 114.125))
        XCTAssertEqual(v1Target.level, 12.3, accuracy: 0.01)
        XCTAssertEqual(v1Target.weight, 1.0, accuracy: 0.001)

        // v2 (`STRL`, version 2) covering -100 m through +3,995.5 m (Taiwan high mountain highways).
        let v2Data = Self.file(
            magic: "STRL",
            version: 2,
            north: 24.0,
            west: 121.0,
            cellDegrees: 0.25,
            rows: [
                [Self.encodeV2(level: -100.0, quarters: 1), Self.encodeV2(level: 1438.25, quarters: 3), Self.encodeV2(level: 2200.0, quarters: 4), 0],
                [Self.encodeV2(level: 3275.0, quarters: 2), Self.encodeV2(level: 3995.5, quarters: 4), 0, 0],
                [Self.encodeV2(level: 0.0, quarters: 1), Self.encodeV2(level: 0.0, quarters: 4), 0, 0],
            ]
        )
        let v2Grid = try StreetLevelGrid(data: v2Data)
        // Exact cell (0, 0) middle -> -100.0 m, weight 0.25.
        let low = try XCTUnwrap(v2Grid.target(latitude: 23.875, longitude: 121.125))
        XCTAssertEqual(low.level, -100.0, accuracy: 0.001)
        XCTAssertEqual(low.weight, 0.25, accuracy: 0.001)
        // Exact cell (0, 1) middle -> 1438.25 m, weight 0.75.
        let mid = try XCTUnwrap(v2Grid.target(latitude: 23.875, longitude: 121.375))
        XCTAssertEqual(mid.level, 1438.25, accuracy: 0.001)
        XCTAssertEqual(mid.weight, 0.75, accuracy: 0.001)
        // Exact cell (1, 0) middle -> 3275.0 m (Wuling), weight 0.5.
        let wuling = try XCTUnwrap(v2Grid.target(latitude: 23.625, longitude: 121.125))
        XCTAssertEqual(wuling.level, 3275.0, accuracy: 0.001)
        XCTAssertEqual(wuling.weight, 0.5, accuracy: 0.001)
        // Exact cell (1, 1) middle -> 3995.5 m, weight 1.0.
        let peak = try XCTUnwrap(v2Grid.target(latitude: 23.625, longitude: 121.375))
        XCTAssertEqual(peak.level, 3995.5, accuracy: 0.001)
        XCTAssertEqual(peak.weight, 1.0, accuracy: 0.001)
        // Exact cell (0, 2) middle (23.875, 121.625) -> 2200.0 m (Alishan), weight 1.0.
        let alishan = try XCTUnwrap(v2Grid.target(latitude: 23.875, longitude: 121.625))
        XCTAssertEqual(alishan.level, 2200.0, accuracy: 0.001)
        XCTAssertEqual(alishan.weight, 1.0, accuracy: 0.001)
        // Halfway between (0, 0) (-100 m, w=0.25) and (0, 1) (1438.25 m, w=0.75) -> 669.125 m, w=0.5.
        let blended = try XCTUnwrap(v2Grid.target(latitude: 23.875, longitude: 121.25))
        XCTAssertEqual(blended.level, 669.125, accuracy: 0.01)
        XCTAssertEqual(blended.weight, 0.5, accuracy: 0.001)
        // Halfway from (0, 2) (2200 m, w=1.0) towards empty (0, 3) -> 2200 m, weight fades to 0.5.
        let faded = try XCTUnwrap(v2Grid.target(latitude: 23.875, longitude: 121.75))
        XCTAssertEqual(faded.level, 2200.0, accuracy: 0.001)
        XCTAssertEqual(faded.weight, 0.5, accuracy: 0.001)
        // Empty 2x2 block at (1, 2)-(2, 3) -> nil.
        XCTAssertNil(v2Grid.target(latitude: 23.5, longitude: 121.75))

        // Reject wrong version / magic / truncated buffer.
        XCTAssertThrowsError(try StreetLevelGrid(data: Self.file(magic: "HKRL", version: 2, rows: [[1, 1], [1, 1]])))
        XCTAssertThrowsError(try StreetLevelGrid(data: Self.file(magic: "STRL", version: 1, rows: [[1, 1], [1, 1]])))
        XCTAssertThrowsError(try StreetLevelGrid(data: Self.file(magic: "STRL", version: 3, rows: [[1, 1], [1, 1]])))
        XCTAssertThrowsError(try StreetLevelGrid(data: Self.file(magic: "TWHG", version: 1, rows: [[1, 1], [1, 1]])))
        XCTAssertThrowsError(try StreetLevelGrid(data: Data(v2Data.prefix(20))))
        XCTAssertThrowsError(try StreetLevelGrid(data: Data(v2Data.dropLast())))
    }

    /// The pack's file reads, has levels along Caine Road in the
    /// Mid-Levels (some 90 m up, by the survey) and none in the harbour.
    func testHongKongsPackHasItsStreetsLevels() throws {
        let ground = try HongKongMapTests.ground()
        let grid = try XCTUnwrap(ground.heights?.streetLevels)
        var found: [Float] = []
        for step in 0..<40 {
            if let target = grid.target(latitude: 22.2805, longitude: 114.1505 + Double(step) * 0.00005) { found.append(target.level) }
        }
        XCTAssertGreaterThan(found.count, 10)
        XCTAssertTrue(found.allSatisfy { (60...140).contains($0) }, "\(found)")
        XCTAssertNil(grid.target(latitude: 22.2900, longitude: 114.1700))
    }

    /// Decision 1221: Rovaniemi's `road_levels.dat` (`STRL` v2) reads, holds
    /// surveyed levels along town streets, and leaves open river water empty.
    func testRovaniemiPackHasItsStreetsLevels() throws {
        let ground = try RovaniemiRailwaysTests.ground()
        let grid = try XCTUnwrap(ground.heights?.streetLevels)
        var found: [Float] = []
        for step in 0..<30 {
            if let target = grid.target(latitude: 66.5015, longitude: 25.7260 + Double(step) * 0.0003) {
                found.append(target.level)
            }
        }
        XCTAssertGreaterThan(found.count, 5)
        XCTAssertTrue(found.allSatisfy { (70...120).contains($0) }, "\(found)")
        XCTAssertNil(grid.target(latitude: 66.5000, longitude: 25.7450))
    }

    /// A bed is lifted towards the level, by its weight, and never lowered.
    func testABedIsLiftedNeverLowered() throws {
        let ground = try HongKongMapTests.ground()
        let grid = try XCTUnwrap(ground.heights?.streetLevels)
        let world = GameWorld.newOverseasGame(ground, balance: Money(1_000_000))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let levels = Map3DStreetLevels(grid: grid, frame: frame, originX: 0, originY: 0)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var lifted = 0
        for step in 0..<40 {
            let longitude = 114.1505 + Double(step) * 0.00005
            guard let target = grid.target(latitude: 22.2805, longitude: longitude) else { continue }
            let at = frame.worldPosition(latitude: 22.2805, longitude: longitude)
            let x = at.x / metre, z = at.y / metre
            XCTAssertEqual(levels.lifted(target.level + 2, x: x, z: z), target.level + 2)
            let low = levels.lifted(target.level - 2, x: x, z: z)
            XCTAssertEqual(low, target.level - 2 + 2 * target.weight, accuracy: 0.05)
            XCTAssertLessThanOrEqual(levels.lifted(target.level - 50, x: x, z: z), target.level - 50 + Map3DStreetLevels.most)
            lifted += 1
        }
        XCTAssertGreaterThan(lifted, 10)
    }

    func testCombinedAlignedAndUnalignedBorderQueries() throws {
        let cell = 0.25
        let north = 24.0
        let west = 121.0
        // Aligned north & south parts share the horizontal border at lat = 23.5.
        // The bottom-right cell of `northPart` and top-right cell of `southPart` are 0
        // so we can verify both aligned seam blending and unaligned fallback.
        let northPart = try StreetLevelGrid(data: Self.file(
            north: north,
            west: west,
            cellDegrees: cell,
            rows: [
                [Self.encodeV2(level: 10.0, quarters: 4), Self.encodeV2(level: 10.0, quarters: 4), 0, 0],
                [Self.encodeV2(level: 10.0, quarters: 4), Self.encodeV2(level: 10.0, quarters: 4), 0, 0],
            ]
        ))
        let southPart = try StreetLevelGrid(data: Self.file(
            north: north - 2 * cell,
            west: west,
            cellDegrees: cell,
            rows: [
                [Self.encodeV2(level: 20.0, quarters: 4), Self.encodeV2(level: 20.0, quarters: 4), 0, 0],
                [Self.encodeV2(level: 20.0, quarters: 4), Self.encodeV2(level: 20.0, quarters: 4), 0, 0],
            ]
        ))
        // Two unaligned grids (shifted by half a cell) covering both the aligned border and
        // the empty eastern columns (121.5..122.0), with different weights.
        let unalignedLow = try StreetLevelGrid(data: Self.file(
            north: north - 0.125,
            west: west + 0.125,
            cellDegrees: cell,
            rows: [
                [Self.encodeV2(level: 50.0, quarters: 1), Self.encodeV2(level: 60.0, quarters: 1), Self.encodeV2(level: 70.0, quarters: 1), Self.encodeV2(level: 70.0, quarters: 1)],
                [Self.encodeV2(level: 50.0, quarters: 1), Self.encodeV2(level: 60.0, quarters: 1), Self.encodeV2(level: 70.0, quarters: 1), Self.encodeV2(level: 70.0, quarters: 1)],
                [Self.encodeV2(level: 50.0, quarters: 1), Self.encodeV2(level: 60.0, quarters: 1), Self.encodeV2(level: 70.0, quarters: 1), Self.encodeV2(level: 70.0, quarters: 1)],
            ]
        ))
        let unalignedHigh = try StreetLevelGrid(data: Self.file(
            north: north - 0.125,
            west: west + 0.125,
            cellDegrees: cell,
            rows: [
                [Self.encodeV2(level: 80.0, quarters: 3), Self.encodeV2(level: 80.0, quarters: 3), Self.encodeV2(level: 90.0, quarters: 3), Self.encodeV2(level: 90.0, quarters: 3)],
                [Self.encodeV2(level: 80.0, quarters: 3), Self.encodeV2(level: 80.0, quarters: 3), Self.encodeV2(level: 90.0, quarters: 3), Self.encodeV2(level: 90.0, quarters: 3)],
                [Self.encodeV2(level: 80.0, quarters: 3), Self.encodeV2(level: 80.0, quarters: 3), Self.encodeV2(level: 90.0, quarters: 3), Self.encodeV2(level: 90.0, quarters: 3)],
            ]
        ))

        let combined = try XCTUnwrap(StreetLevelGrid.combined([northPart, unalignedLow, southPart, unalignedHigh]))

        // Along the aligned border (lat = 23.5, lon = 121.25), the bilinear blend across
        // `northPart` (10 m) and `southPart` (20 m) wins over overlapping unaligned grids.
        let seam = try XCTUnwrap(combined.target(latitude: 23.5, longitude: 121.25))
        XCTAssertEqual(seam.level, 15.0, accuracy: 0.01)
        XCTAssertEqual(seam.weight, 1.0, accuracy: 0.001)

        // At the eastern edge of `northPart`+`southPart` (lon = 121.5), only the western
        // two aligned cells are populated (share = 0.5 > 0.001), so aligned coverage still wins
        // with level 15.0 and weight faded to 0.5.
        let partialAligned = try XCTUnwrap(combined.target(latitude: 23.5, longitude: 121.5))
        XCTAssertEqual(partialAligned.level, 15.0, accuracy: 0.01)
        XCTAssertEqual(partialAligned.weight, 0.5, accuracy: 0.001)

        // Further east (lat = 23.5, lon = 121.75), aligned cells are all empty (share = 0),
        // so `unalignedBest` picks the higher-weight unaligned candidate (`unalignedHigh`, w = 0.75).
        let unalignedFallback = try XCTUnwrap(combined.target(latitude: 23.5, longitude: 121.75))
        XCTAssertEqual(unalignedFallback.level, 90.0, accuracy: 0.01)
        XCTAssertEqual(unalignedFallback.weight, 0.75, accuracy: 0.001)
    }

    func testCombinedMultiPartChainingAndSingleFastPath() throws {
        XCTAssertNil(StreetLevelGrid.combined([]))

        let cell = 0.25
        let west = 121.0
        let a = try StreetLevelGrid(data: Self.file(
            north: 24.0,
            west: west,
            cellDegrees: cell,
            rows: [
                [Self.encodeV2(level: 10.0, quarters: 4), Self.encodeV2(level: 10.0, quarters: 4)],
                [Self.encodeV2(level: 10.0, quarters: 4), Self.encodeV2(level: 10.0, quarters: 4)],
            ]
        ))
        let b = try StreetLevelGrid(data: Self.file(
            north: 23.5,
            west: west,
            cellDegrees: cell,
            rows: [
                [Self.encodeV2(level: 20.0, quarters: 4), Self.encodeV2(level: 20.0, quarters: 4)],
                [Self.encodeV2(level: 20.0, quarters: 4), Self.encodeV2(level: 20.0, quarters: 4)],
            ]
        ))
        let c = try StreetLevelGrid(data: Self.file(
            north: 23.0,
            west: west,
            cellDegrees: cell,
            rows: [
                [Self.encodeV2(level: 30.0, quarters: 4), Self.encodeV2(level: 30.0, quarters: 4)],
                [Self.encodeV2(level: 30.0, quarters: 4), Self.encodeV2(level: 30.0, quarters: 4)],
            ]
        ))
        // Shifted south grid aligned with `d` (unaligned with `a`/`b`/`c`).
        let uNorth = try StreetLevelGrid(data: Self.file(
            north: 22.625,
            west: west + 0.125,
            cellDegrees: cell,
            rows: [
                [Self.encodeV2(level: 40.0, quarters: 4), Self.encodeV2(level: 40.0, quarters: 4)],
                [Self.encodeV2(level: 40.0, quarters: 4), Self.encodeV2(level: 40.0, quarters: 4)],
            ]
        ))
        let uSouth = try StreetLevelGrid(data: Self.file(
            north: 22.125,
            west: west + 0.125,
            cellDegrees: cell,
            rows: [
                [Self.encodeV2(level: 60.0, quarters: 4), Self.encodeV2(level: 60.0, quarters: 4)],
                [Self.encodeV2(level: 60.0, quarters: 4), Self.encodeV2(level: 60.0, quarters: 4)],
            ]
        ))

        let single = try XCTUnwrap(StreetLevelGrid.combined([a]))
        XCTAssertTrue(single === a)

        let ab = try XCTUnwrap(StreetLevelGrid.combined([a, b]))
        let abc = try XCTUnwrap(StreetLevelGrid.combined([ab, c]))

        // `a|b` seam at lat = 23.5 and `b|c` seam at lat = 23.0 both interpolate smoothly.
        let seamAB = try XCTUnwrap(abc.target(latitude: 23.5, longitude: 121.25))
        XCTAssertEqual(seamAB.level, 15.0, accuracy: 0.01)
        XCTAssertEqual(seamAB.weight, 1.0, accuracy: 0.001)

        let seamBC = try XCTUnwrap(abc.target(latitude: 23.0, longitude: 121.25))
        XCTAssertEqual(seamBC.level, 25.0, accuracy: 0.01)
        XCTAssertEqual(seamBC.weight, 1.0, accuracy: 0.001)

        // When chaining `combined([uSouth, au])`, `uNorth` (which was unaligned inside `au`)
        // is flattened and re-classified against `uSouth` so the `uNorth|uSouth` seam at
        // lat = 22.125 blends to 50.0 m with full weight 1.0.
        let au = try XCTUnwrap(StreetLevelGrid.combined([a, uNorth]))
        let rebased = try XCTUnwrap(StreetLevelGrid.combined([uSouth, au]))
        let rebasedSeam = try XCTUnwrap(rebased.target(latitude: 22.125, longitude: 121.375))
        XCTAssertEqual(rebasedSeam.level, 50.0, accuracy: 0.01)
        XCTAssertEqual(rebasedSeam.weight, 1.0, accuracy: 0.001)
        // `a` (unaligned relative to `uSouth`) still resolves in its own region.
        let aFallback = try XCTUnwrap(rebased.target(latitude: 23.75, longitude: 121.25))
        XCTAssertEqual(aFallback.level, 10.0, accuracy: 0.01)
        XCTAssertEqual(aFallback.weight, 1.0, accuracy: 0.001)
    }
}
