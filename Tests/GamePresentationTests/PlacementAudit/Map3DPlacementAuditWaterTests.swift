import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1057 (WATER-LEVEL, the placement audit's O9): the water of a
/// real-world map lies level (``Map3DWaterLevels``): the sea at 0 m to its
/// shore, a lake at one height, a river no higher than its banks. Measured
/// at the audit's places (the private assets repository's
/// `docs/audits/all-objects-height-placement-2026-11-29/audit_report.tsv`),
/// on the ground a scene draws there.
final class Map3DPlacementAuditWaterTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder
    private typealias Key = Map3DScene.ChunkKey

    private static let taiwanHeights = Result { try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat")) }

    /// What the water round a place measures, in metres.
    private struct Found {
        /// The water cells read, and those of the place's own water (the
        /// largest joined side to side).
        var cells = 0, own = 0
        /// The highest and lowest corner of the place's own water as
        /// drawn, and as the world's own ground has them.
        var high = -Float.infinity, low = Float.infinity, rawHigh = -Float.infinity, rawLow = Float.infinity
        /// The most a corner of the place's own water stands over the
        /// world's own ground there (its bank).
        var overBank: Float = 0
        /// The most the water's height the grid answers
        /// (``Map3DGroundGrid/waterLevel(x:z:world:)``) and the level
        /// registered there (``Map3DGroundGrid/fixedLevel(x:z:)``) differ,
        /// and how many cells have no water level registered.
        var unlike: Float = 0, unregistered = 0
    }

    private struct Place {
        let world: GameWorld
        let heights: HeightGrid
        let grid: WaterGrid?
        let latitude: Double
        let longitude: Double
        var side = 2_048.0
    }

    /// A builder of the `side` metres round the place, moved (`dx`, `dy`)
    /// sides, its ground levelled.
    private func builder(_ place: Place, dx: Double = 0, dy: Double = 0, dry: Set<Key> = []) throws -> (Builder, WorldRegion, GameWorld) {
        // On real ground, as the launcher starts a game (decision 124).
        var world = place.world
        if !world.ground.isMapped { try world.mapGround() }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        let side = place.side * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: at.x - side / 2 + dx * side, minY: at.y - side / 2 + dy * side,
                                 maxX: at.x + side / 2 + dx * side, maxY: at.y + side / 2 + dy * side)
        var builder = Builder(originX: at.x, originY: at.y, region: region, world: world, heights: place.heights)
        builder.state.water.grid = place.grid
        builder.state.water.dry = dry
        builder.levelGround(under: world.railwaySnapshot())
        return (builder, region, world)
    }

    /// The water cells of `region`, and the largest water of them.
    private func water(of builder: Builder, in region: WorldRegion) throws -> (all: Set<Key>, own: Set<Key>) {
        let levels = try XCTUnwrap(builder.levelling?.waterLevels), source = try XCTUnwrap(builder.levelling?.waterSource)
        let cell = Double(Land.cellLength)
        let firstColumn = Int((region.minX / cell).rounded(.down)), lastColumn = Int((region.maxX / cell).rounded(.up)) - 1
        let firstRow = Int((region.minY / cell).rounded(.down)), lastRow = Int((region.maxY / cell).rounded(.up)) - 1
        var wet: Set<Key> = []
        for row in firstRow...lastRow {
            for column in firstColumn...lastColumn where levels.level(row: row, column: column, of: source) != nil {
                wet.insert(Key(column: column, row: row))
            }
        }
        var left = wet, own: Set<Key> = []
        while let start = left.first {
            var edge = [start], joined: Set<Key> = [start]
            while let cell = edge.popLast() {
                for (dr, dc) in [(0, -1), (-1, 0), (1, 0), (0, 1)] {
                    let beside = Key(column: cell.column + dc, row: cell.row + dr)
                    if wet.contains(beside), joined.insert(beside).inserted { edge.append(beside) }
                }
            }
            left.subtract(joined)
            if joined.count > own.count { own = joined }
        }
        return (wet, own)
    }

    private func measure(_ name: String, _ place: Place) throws -> Found {
        var (builder, region, world) = try builder(place)
        let grid = builder.groundGrid()
        let (wet, own) = try water(of: builder, in: region)
        let cell = Double(Land.cellLength), metre = Double(WorldCoordinate.unitsPerMetre)
        var found = Found()
        found.cells = wet.count
        found.own = own.count
        for key in wet {
            // The cell's middle, as a pier or a bridge asks.
            let x = Float(((Double(key.column) + 0.5) * cell - builder.originX) / metre), z = Float(((Double(key.row) + 0.5) * cell - builder.originY) / metre)
            let level = try XCTUnwrap(grid.waterLevel(x: x, z: z, world: world))
            if let fixed = grid.fixedLevel(x: x, z: z), fixed.kind == .water {
                found.unlike = max(found.unlike, abs(fixed.height - level))
            } else {
                found.unregistered += 1
            }
            guard own.contains(key) else { continue }
            for (row, column) in [(key.row, key.column), (key.row, key.column + 1), (key.row + 1, key.column), (key.row + 1, key.column + 1)] {
                let drawn = try XCTUnwrap(grid.corner(row: row, column: column)), raw = builder.steadyCorner(row: row, column: column)
                found.high = max(found.high, drawn)
                found.low = min(found.low, drawn)
                found.rawHigh = max(found.rawHigh, raw)
                found.rawLow = min(found.rawLow, raw)
                found.overBank = max(found.overBank, drawn - raw)
            }
        }
        print("WATER-LEVEL \(name): \(found.cells) water cells, \(found.own) of its largest water, at \(found.low)...\(found.high) m "
            + "(the world's own corners \(found.rawLow)...\(found.rawHigh) m), over its bank \(found.overBank) m")
        XCTAssertGreaterThan(found.own, 20, name)
        // What asks the water's height is answered alike either way.
        XCTAssertEqual(found.unlike, 0, name)
        XCTAssertEqual(found.unregistered, 0, name)
        return found
    }

    private static let taiwan = Result {
        (world: GameWorld.newWholeTaiwanGame(balance: Money(1_000_000_000)),
         heights: try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat")),
         water: try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json")))
    }

    private func taiwan(_ latitude: Double, _ longitude: Double, side: Double = 2_048) throws -> Place {
        let taiwan = try Self.taiwan.get()
        return Place(world: taiwan.world, heights: taiwan.heights, grid: taiwan.water, latitude: latitude, longitude: longitude, side: side)
    }

    private func overseas(_ ground: OverseasGround, _ latitude: Double, _ longitude: Double) throws -> Place {
        Place(world: GameWorld.newOverseasGame(ground, balance: Money(1_000_000_000)), heights: try XCTUnwrap(ground.heights),
              grid: try XCTUnwrap(ground.water), latitude: latitude, longitude: longitude)
    }

    /// The audit's acceptance: water no more than this over the sea, a
    /// lake's corners no further apart than ``lake``.
    private static let sea: Float = 0.3, lake: Float = 0.5

    // MARK: O9a: the sea lies at 0 m to its shore

    /// The audit read the sea 2.25 m up Tamsui's shore, 1.25 m up
    /// Gushan's and 3.67 m up Tsim Sha Tsui's: each corner a water cell
    /// shares with the land was the land's.
    func testTheSeaIsAtSeaLevelToItsShore() throws {
        for (name, place) in [("Tamsui", try taiwan(25.16972, 121.43898)), ("Gushan", try taiwan(22.61912, 120.26942)),
                              ("Tsim Sha Tsui", try overseas(try HongKongMapTests.ground(), 22.29429, 114.16849))] {
            let found = try measure(name, place)
            XCTAssertGreaterThan(found.rawHigh, 5, "\(name): the land's corners on its shore")
            XCTAssertLessThanOrEqual(found.high, Self.sea, name)
            XCTAssertGreaterThanOrEqual(found.low, 0, name)
        }
    }

    // MARK: O9b: a lake is one height

    /// Sun Moon Lake, 6 km round it: its corners were the hillsides' and
    /// the heights' faults (0 to 784 m); its surface is its shore's
    /// lowest ground, 746 m (the lake's full level is 748.5 m).
    func testSunMoonLakeIsOneHeight() throws {
        let found = try measure("Sun Moon Lake", try taiwan(23.86543, 120.93784, side: 6_144))
        XCTAssertGreaterThan(found.own, 1_500)
        XCTAssertGreaterThan(found.rawHigh - found.rawLow, 700)
        XCTAssertLessThanOrEqual(found.high - found.low, Self.lake)
        XCTAssertEqual(found.high, 746, accuracy: 3)
    }

    // MARK: O9c: a river is no higher than its banks

    /// No corner of a river stands over the world's own ground there, so
    /// none over the bank beside it: the Keelung at Dazhi, the Zhuoshui at
    /// Xiluo, the Kemijoki at Rovaniemi.
    func testARiverIsNoHigherThanItsBanks() throws {
        for (name, place) in [("Keelung River", try taiwan(25.08591, 121.53042)), ("Zhuoshui", try taiwan(23.81936, 120.43181)),
                              ("Kemijoki", try overseas(try RovaniemiRailwaysTests.ground(), 66.50464, 25.77427))] {
            let found = try measure(name, place)
            XCTAssertLessThanOrEqual(found.overBank, Self.sea, name)
            XCTAssertLessThan(found.high - found.low, found.rawHigh - found.rawLow, "\(name): more level than the ground")
        }
    }

    // MARK: The same water whoever asks

    /// A region built beside another works out the same water: the
    /// corners the two keep in common are alike, and the grid's answer
    /// past its region is what the region there draws (decision 1054's
    /// seam, here across the Tamsui's mouth and Sun Moon Lake).
    func testRegionsBuiltApartLayTheSameWater() throws {
        for (name, place) in [("Tamsui", try taiwan(25.16972, 121.43898)), ("Sun Moon Lake", try taiwan(23.86543, 120.93784))] {
            var (own, region, world) = try builder(place)
            let grid = own.groundGrid()
            let metre = Double(WorldCoordinate.unitsPerMetre), reach = 512 * metre
            var past: Float = 0, shared: Float = 0, samples = 0
            for (dx, dy) in [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)] {
                var (other, beside, _) = try builder(place, dx: dx, dy: dy)
                let otherGrid = other.groundGrid()
                for y in stride(from: max(beside.minY, region.minY - reach), through: min(beside.maxY, region.maxY + reach), by: 16 * metre) {
                    for x in stride(from: max(beside.minX, region.minX - reach), through: min(beside.maxX, region.maxX + reach), by: 16 * metre) {
                        let sx = Float((x - own.originX) / metre), sz = Float((y - own.originY) / metre)
                        past = max(past, abs(grid.height(x: sx, z: sz, world: world) - otherGrid.height(x: sx, z: sz, world: world)))
                        samples += 1
                    }
                }
                for row in otherGrid.firstRow..<(otherGrid.firstRow + otherGrid.rows) {
                    for column in otherGrid.firstColumn..<(otherGrid.firstColumn + otherGrid.columns) {
                        guard let a = grid.corner(row: row, column: column), let b = otherGrid.corner(row: row, column: column) else { continue }
                        shared = max(shared, abs(a - b))
                    }
                }
            }
            print("WATER-LEVEL seam \(name): past the edge \(past) m over \(samples) points, shared corners \(shared) m")
            XCTAssertGreaterThan(samples, 10_000, name)
            XCTAssertLessThanOrEqual(past, 0.05, name)
            XCTAssertEqual(shared, 0, name)
        }
    }

    /// A cell kept dry (a runway's) is land: no water level, and its
    /// corners the ground's, where no other water cell touches them.
    func testADryCellIsLand() throws {
        let place = try taiwan(22.61912, 120.26942)
        let (wetBuilder, region, world) = try builder(place)
        let (_, own) = try water(of: wetBuilder, in: region)
        // A cell of the harbour with water all round it, and those round it.
        let middle = try XCTUnwrap(own.first { key in
            (-2...2).allSatisfy { dr in (-2...2).allSatisfy { own.contains(Key(column: key.column + $0, row: key.row + dr)) } }
        })
        let dry = Set((-1...1).flatMap { dr in (-1...1).map { Key(column: middle.column + $0, row: middle.row + dr) } })
        var (dryBuilder, _, _) = try builder(place, dry: dry)
        let levels = try XCTUnwrap(dryBuilder.levelling?.waterLevels), source = try XCTUnwrap(dryBuilder.levelling?.waterSource)
        XCTAssertNil(levels.level(row: middle.row, column: middle.column, of: source))
        XCTAssertNotNil(levels.level(row: middle.row + 2, column: middle.column, of: source))
        XCTAssertNil(levels.corner(row: middle.row, column: middle.column, of: source))
        let grid = dryBuilder.groundGrid()
        let cell = Double(Land.cellLength), metre = Double(WorldCoordinate.unitsPerMetre)
        let x = Float(((Double(middle.column) + 0.5) * cell - dryBuilder.originX) / metre), z = Float(((Double(middle.row) + 0.5) * cell - dryBuilder.originY) / metre)
        XCTAssertNil(grid.waterLevel(x: x, z: z, world: world))
        XCTAssertNil(grid.fixedLevel(x: x, z: z))
    }

    /// The whole map's water is the world's own once it reads a block:
    /// without the file, a world that has read no land has no water, and
    /// its ground is as it was.
    func testWithoutTheWaterFileNothingIsWater() throws {
        var place = try taiwan(25.16972, 121.43898)
        place = Place(world: place.world, heights: place.heights, grid: nil, latitude: place.latitude, longitude: place.longitude)
        let (builder, region, _) = try builder(place)
        XCTAssertTrue(try water(of: builder, in: region).all.isEmpty)
        XCTAssertTrue(builder.state.levels.isEmpty)
    }
}
