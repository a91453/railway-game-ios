import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1054 (GROUND-FIXED-LEVELS, the placement audit's O13): what
/// moves over the 3D map (a bus, an aircraft, a cable car, the camera)
/// reads the ground from the scene's kept grid (``Map3DGroundGrid``), and
/// past the scene's region the grid answers by the scene's own rule: the
/// levelled ground (decision 737) a block streamed in there draws, not the
/// world's raw one. Until this the two were up to 3.5 m apart on a hill.
final class Map3DGroundGridSeamTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder

    /// The most the grid's answer past its region may differ from what a
    /// region built there draws, in metres (the audit's acceptance).
    private static let most: Float = 0.05
    /// A scene's side here, in metres, and how far past its edge is read.
    private static let side = 2_048.0, beyond = 512.0, step = 16.0

    private static let taiwanHeights = Result { try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat")) }

    /// The grids of the region round (`latitude`, `longitude`) and of the
    /// four regions beside it, as scenes built apart keep them.
    private func grids(world: GameWorld, heights: HeightGrid, latitude: Double, longitude: Double) throws
        -> (own: Map3DGroundGrid, beside: [(grid: Map3DGroundGrid, region: WorldRegion)], region: WorldRegion) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: latitude, longitude: longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), side = Self.side * metre
        let snapshot = world.railwaySnapshot()
        func grid(_ dx: Double, _ dy: Double) -> (grid: Map3DGroundGrid, region: WorldRegion) {
            let region = WorldRegion(minX: at.x - side / 2 + dx * side, minY: at.y - side / 2 + dy * side,
                                     maxX: at.x + side / 2 + dx * side, maxY: at.y + side / 2 + dy * side)
            var builder = Builder(originX: at.x, originY: at.y, region: region, world: world, heights: heights)
            builder.levelGround(under: snapshot)
            return (builder.groundGrid(), region)
        }
        let own = grid(0, 0)
        return (own.grid, [grid(1, 0), grid(-1, 0), grid(0, 1), grid(0, -1)], own.region)
    }

    /// The largest step between the region's grid read past its edge and
    /// the grid of the region there, within ``beyond`` of the edge, and
    /// the largest between the corners the two keep in common.
    private func seam(world: GameWorld, heights: HeightGrid, latitude: Double, longitude: Double) throws
        -> (past: Float, shared: Float, samples: Int) {
        let (own, beside, region) = try grids(world: world, heights: heights, latitude: latitude, longitude: longitude)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let origin = frame.worldPosition(latitude: latitude, longitude: longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = Self.beyond * metre
        var past: Float = 0, shared: Float = 0, samples = 0
        for other in beside {
            // The other region's strip along the edge it shares.
            let minX = max(other.region.minX, region.minX - reach), maxX = min(other.region.maxX, region.maxX + reach)
            let minY = max(other.region.minY, region.minY - reach), maxY = min(other.region.maxY, region.maxY + reach)
            for y in stride(from: minY, through: maxY, by: Self.step * metre) {
                for x in stride(from: minX, through: maxX, by: Self.step * metre) {
                    let sx = Float((x - origin.x) / metre), sz = Float((y - origin.y) / metre)
                    past = max(past, abs(own.height(x: sx, z: sz, world: world) - other.grid.height(x: sx, z: sz, world: world)))
                    samples += 1
                }
            }
            for row in other.grid.firstRow..<(other.grid.firstRow + other.grid.rows) {
                for column in other.grid.firstColumn..<(other.grid.firstColumn + other.grid.columns) {
                    guard let a = own.corner(row: row, column: column), let b = other.grid.corner(row: row, column: column) else { continue }
                    shared = max(shared, abs(a - b))
                }
            }
        }
        return (past, shared, samples)
    }

    private func check(_ name: String, world: GameWorld, heights: HeightGrid, latitude: Double, longitude: Double,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        // On real ground, as the launcher starts a game (decision 124).
        var world = world
        if !world.ground.isMapped { try world.mapGround() }
        let found = try seam(world: world, heights: heights, latitude: latitude, longitude: longitude)
        print("GROUND-GRID-SEAM \(name): past the edge \(found.past) m over \(found.samples) points, shared corners \(found.shared) m")
        XCTAssertGreaterThan(found.samples, 10_000, file: file, line: line)
        XCTAssertLessThanOrEqual(found.past, Self.most, "\(name): the grid past its region and the region there", file: file, line: line)
        // Regions built apart keep the corners they share alike (decision 406).
        XCTAssertEqual(found.shared, 0, "\(name): the corners two regions share", file: file, line: line)
    }

    // The audit's five places (the private assets repository's
    // `docs/audits/all-objects-height-placement-2026-11-29/audit_report.tsv`).

    /// Taiwan: the Muzha hills (3.47 m in the audit).
    func testMuzhaHills() throws {
        try check("Muzha", world: GameWorld.newWholeTaiwanGame(balance: Money(1_000_000_000)), heights: try Self.taiwanHeights.get(),
                  latitude: 24.99604, longitude: 121.57035)
    }

    /// Hong Kong: the Mid-Levels' steep slope (3.40 m).
    func testHongKongMidLevels() throws {
        let ground = try HongKongMapTests.ground()
        try check("Hong Kong Mid-Levels", world: GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000)),
                  heights: try XCTUnwrap(ground.heights), latitude: 22.27106, longitude: 114.15469)
    }

    /// Japan: Nagasaki's hillsides (3.48 m) and the hills north of
    /// Kumamoto (2.07 m).
    func testNagasakiAndKumamoto() throws {
        let ground = try FukuokaRailwaysTests.ground()
        let world = GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000)), heights = try XCTUnwrap(ground.heights)
        try check("Nagasaki", world: world, heights: heights, latitude: 32.74755, longitude: 129.88402)
        try check("Kumamoto hills", world: world, heights: heights, latitude: 32.87497, longitude: 130.74772)
    }

    /// Finland: Ounasvaara by Rovaniemi (3.38 m).
    func testRovaniemiOunasvaara() throws {
        let ground = try RovaniemiRailwaysTests.ground()
        try check("Rovaniemi Ounasvaara", world: GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000)),
                  heights: try XCTUnwrap(ground.heights), latitude: 66.50801, longitude: 25.75769)
    }
}
