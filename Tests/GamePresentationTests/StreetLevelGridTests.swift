import Foundation
import GameCore
import XCTest

@testable import GamePresentation

/// Decision 1176: the surveyed street levels of Hong Kong's pack
/// (``StreetLevelGrid``) and how a road's bed takes them
/// (``Map3DStreetLevels``).
final class StreetLevelGridTests: XCTestCase {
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
}
