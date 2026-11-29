import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1054 (GROUND-FIXED-LEVELS): the shared height layer's fixed
/// levels (``Map3DFixedLevels``): a stretch of ground whose height a rule
/// sets, which the drawn ground then takes.
final class Map3DSurfacesLevelsTests: XCTestCase {
    private typealias Levels = Map3DFixedLevels
    private typealias Level = Map3DFixedLevels.Level
    private typealias Mark = Map3DFixedLevels.Level.Mark
    private typealias Key = Map3DScene.ChunkKey
    private typealias Builder = Map3DScene.Builder

    private static let cell = Double(Land.cellLength)

    /// The cells of rows and columns `rows` × `columns`.
    private func cells(rows: ClosedRange<Int>, columns: ClosedRange<Int>) -> Set<Key> {
        Set(rows.flatMap { row in columns.map { Key(column: $0, row: row) } })
    }

    /// The world point of corner (`row`, `column`), `height` metres up.
    private func mark(row: Double, column: Double, _ height: Float) -> Mark {
        Mark(x: column * Self.cell, y: row * Self.cell, height: height)
    }

    // MARK: A level's rule

    /// A lake is one height wherever it is asked.
    func testAFlatLevelIsOneHeight() {
        let lake = Level.flat(.water, cells: cells(rows: 4...6, columns: 4...6), height: 748.5)
        XCTAssertEqual(lake.height(x: 0, y: 0), 748.5)
        XCTAssertEqual(lake.height(x: 5 * Self.cell, y: -900 * Self.cell), 748.5)
    }

    /// A runway is a plane between its two ends: straight along its
    /// centre line, level across it, and no further up or down past
    /// either end.
    func testASlopingLevelRunsBetweenItsEndsAndIsLevelAcross() {
        let runway = Level.sloping(.ground, cells: [], from: mark(row: 10, column: 10, 20), to: mark(row: 10, column: 50, 30))
        let c = Self.cell
        XCTAssertEqual(runway.height(x: 10 * c, y: 10 * c), 20)
        XCTAssertEqual(runway.height(x: 50 * c, y: 10 * c), 30)
        XCTAssertEqual(runway.height(x: 30 * c, y: 10 * c), 25, accuracy: 1e-4)
        // Across the line: the same as on it.
        XCTAssertEqual(runway.height(x: 30 * c, y: 13 * c), 25, accuracy: 1e-4)
        XCTAssertEqual(runway.height(x: 20 * c, y: 7 * c), 22.5, accuracy: 1e-4)
        // Past the ends: the ends'.
        XCTAssertEqual(runway.height(x: 2 * c, y: 12 * c), 20)
        XCTAssertEqual(runway.height(x: 70 * c, y: 9 * c), 30)
        // A line the other way round the compass is the same plane.
        let diagonal = Level.sloping(.ground, cells: [], from: mark(row: 0, column: 0, 0), to: mark(row: 40, column: 40, 8))
        XCTAssertEqual(diagonal.height(x: 20 * c, y: 20 * c), 4, accuracy: 1e-4)
        XCTAssertEqual(diagonal.height(x: 30 * c, y: 10 * c), 4, accuracy: 1e-4)
    }

    /// A river falls along its course, mark by mark, and is level across.
    func testALevelAlongALineTakesTheNearestStretchsHeight() throws {
        let river = try XCTUnwrap(Level.along(.water, cells: [], line: [
            mark(row: 0, column: 0, 12), mark(row: 0, column: 10, 10), mark(row: 10, column: 10, 4),
        ]))
        let c = Self.cell
        XCTAssertEqual(river.height(x: 5 * c, y: 0), 11, accuracy: 1e-4)
        XCTAssertEqual(river.height(x: 5 * c, y: -2 * c), 11, accuracy: 1e-4)
        XCTAssertEqual(river.height(x: 10 * c, y: 5 * c), 7, accuracy: 1e-4)
        XCTAssertEqual(river.height(x: 12 * c, y: 5 * c), 7, accuracy: 1e-4)
        XCTAssertEqual(river.height(x: 10 * c, y: 30 * c), 4)
        XCTAssertNil(Level.along(.water, cells: [], line: []))
        // Two marks at one place do not divide by nothing.
        let still = try XCTUnwrap(Level.along(.water, cells: [], line: [mark(row: 1, column: 1, 3), mark(row: 1, column: 1, 3)]))
        XCTAssertEqual(still.height(x: 0, y: 0), 3)
    }

    // MARK: The levels registered

    /// All four corners of a level's cells are fixed at its rule's
    /// height there, and no other corner is.
    func testACellsFourCornersAreFixed() {
        var levels = Levels()
        XCTAssertTrue(levels.isEmpty)
        XCTAssertNil(levels.corner(row: 5, column: 5))
        levels.add(.sloping(.ground, cells: cells(rows: 5...5, columns: 5...8), from: mark(row: 5.5, column: 5, 10), to: mark(row: 5.5, column: 9, 18)))
        XCTAssertFalse(levels.isEmpty)
        for column in 5...9 {
            for row in 5...6 {
                XCTAssertEqual(try XCTUnwrap(levels.height(row: row, column: column)), 10 + 2 * Float(column - 5), accuracy: 1e-4)
                XCTAssertEqual(levels.corner(row: row, column: column)?.kind, .ground)
            }
        }
        for (row, column) in [(4, 5), (7, 5), (5, 4), (5, 10), (6, 10)] { XCTAssertNil(levels.corner(row: row, column: column)) }
        XCTAssertNotNil(levels.level(row: 5, column: 8))
        XCTAssertNil(levels.level(row: 5, column: 9))
        XCTAssertNil(levels.level(row: 6, column: 5))
    }

    /// Where the water and the ground meet, the corner and the cell are
    /// the water's, whichever was registered first.
    func testWaterStandsBeforeGround() {
        let sea = Level.flat(.water, cells: cells(rows: 0...9, columns: 0...4), height: 0)
        let apron = Level.flat(.ground, cells: cells(rows: 0...9, columns: 4...9), height: 6)
        for order in [[sea, apron], [apron, sea]] {
            var levels = Levels()
            for level in order { levels.add(level) }
            // The corners of the sea's cells, the shared ones too.
            XCTAssertEqual(levels.corner(row: 3, column: 5), Levels.Corner(height: 0, kind: .water))
            XCTAssertEqual(levels.corner(row: 3, column: 4), Levels.Corner(height: 0, kind: .water))
            // The apron's own.
            XCTAssertEqual(levels.corner(row: 3, column: 6), Levels.Corner(height: 6, kind: .ground))
            // A cell both claim is the water's.
            XCTAssertEqual(levels.level(row: 3, column: 4)?.kind, .water)
            XCTAssertEqual(levels.level(row: 3, column: 5)?.kind, .ground)
            // By its own rule, whatever its corners are fixed at.
            XCTAssertEqual(levels.level(x: 5.01 * Self.cell, y: 3.5 * Self.cell), Levels.Corner(height: 6, kind: .ground))
            XCTAssertEqual(levels.level(x: 4.99 * Self.cell, y: 3.5 * Self.cell), Levels.Corner(height: 0, kind: .water))
            XCTAssertNil(levels.level(x: 10.5 * Self.cell, y: 3.5 * Self.cell))
        }
    }

    /// Of two levels of a kind, the one registered first keeps the
    /// corners and the cells they share: a runway before its taxiway.
    func testTheFirstOfAKindKeepsWhatTwoShare() {
        var levels = Levels()
        levels.add(.flat(.ground, cells: cells(rows: 5...5, columns: 0...9), height: 30))
        levels.add(.flat(.ground, cells: cells(rows: 5...9, columns: 4...4), height: 28))
        XCTAssertEqual(levels.height(row: 6, column: 4), 30)
        XCTAssertEqual(levels.height(row: 6, column: 5), 30)
        XCTAssertEqual(levels.height(row: 7, column: 4), 28)
        XCTAssertEqual(levels.level(row: 5, column: 4)?.line.first?.height, 30)
        XCTAssertEqual(levels.level(row: 6, column: 4)?.line.first?.height, 28)
        XCTAssertEqual(levels.levels.count, 2)
    }

    // MARK: On the levelled ground

    /// A levelled ground over a 60 × 60 world of corners at `height`.
    private func levelled(_ height: @escaping @Sendable (Int, Int) -> Float, held: Set<Key> = [],
                          wet: @escaping @Sendable (Int, Int) -> Bool = { _, _ in false }) -> Map3DLevelledGround {
        Map3DLevelledGround(held: held, rows: 10...50, columns: 10...50, lastRow: 60, lastColumn: 60, raw: height, water: wet)
    }

    /// A fixed corner is its level's: not levelled, and not the world's
    /// either where the track or the water would hold it.
    func testAFixedCornerIsItsLevels() {
        let bumps: @Sendable (Int, Int) -> Float = { row, column in (row + column) % 2 == 0 ? 11 : 9 }
        var ground = levelled(bumps, held: [Key(column: 30, row: 30)], wet: { row, column in row == 31 && column == 31 })
        ground.fixed.add(.flat(.ground, cells: cells(rows: 29...31, columns: 29...31), height: 14.25))
        for row in 29...32 {
            for column in 29...32 {
                XCTAssertEqual(ground.corner(row: row, column: column, own: bumps(row, column)), 14.25)
            }
        }
        // Past the level: levelled, and held, as before.
        XCTAssertNotEqual(ground.corner(row: 40, column: 40, own: bumps(40, 40)), 14.25)
    }

    /// The ground round a fixed level is levelled towards it: the mean a
    /// corner takes reads the level where the level is, not the world's
    /// ground the level replaced.
    func testTheGroundRoundALevelLeansToIt() {
        let flat: @Sendable (Int, Int) -> Float = { _, _ in 50 }
        var ground = levelled(flat)
        let before = ground.corner(row: 30, column: 33, own: 50)
        XCTAssertEqual(before, 50)
        // A runway cut 40 m into the plateau, in columns 20...31.
        ground.fixed.add(.flat(.ground, cells: cells(rows: 20...40, columns: 20...31), height: 10))
        XCTAssertEqual(ground.corner(row: 30, column: 32, own: 50), 10)
        let beside = ground.corner(row: 30, column: 33, own: 50)
        // What was worked out before the level was registered is forgotten.
        XCTAssertLessThan(beside, before)
        // At most the levelling's reach from the world's.
        XCTAssertEqual(beside, 50 - Map3DLevelledGround.reach)
        let further = ground.corner(row: 30, column: 35, own: 50)
        XCTAssertGreaterThan(further, beside)
        XCTAssertLessThan(further, 50)
        XCTAssertEqual(ground.corner(row: 30, column: 36, own: 50), 50)
    }

    /// A water level's corners are left out of the land's mean, as the
    /// world's own water is: a bank keeps its height over a lake.
    func testAWaterLevelIsLeftOutOfTheMean() {
        let bank: @Sendable (Int, Int) -> Float = { _, column in column < 30 ? 3 : 8 }
        var ground = levelled(bank)
        XCTAssertLessThan(ground.corner(row: 30, column: 31, own: 8), 8)
        ground.fixed.add(.flat(.water, cells: cells(rows: 10...50, columns: 10...29), height: 1))
        XCTAssertEqual(ground.corner(row: 30, column: 30, own: 8), 1)
        XCTAssertEqual(ground.corner(row: 30, column: 31, own: 8), 8, accuracy: 1e-4)
    }

    /// With no level registered the levelled ground is what it was.
    func testWithNoLevelNothingMoves() {
        let rough: @Sendable (Int, Int) -> Float = { row, column in Float((row * 7919 + column * 104_729) % 13) * 0.5 }
        let plain = levelled(rough)
        var emptied = levelled(rough)
        emptied.fixed = Levels()
        for row in 14...46 {
            for column in 14...46 {
                let own = rough(row, column)
                XCTAssertEqual(plain.corner(row: row, column: column, own: own), emptied.corner(row: row, column: column, own: own))
                XCTAssertEqual(plain.corner(row: row, column: column, own: own),
                               Map3DFixedLevels.settled(row: row, column: column, own: own, levels: Levels(), levelling: plain))
            }
        }
        XCTAssertEqual(Map3DFixedLevels.settled(row: 3, column: 4, own: 7, levels: Levels(), levelling: nil), 7)
    }

    // MARK: In a scene

    private static let heights: Result<HeightGrid, Error> = Result { try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat")) }

    /// A builder over the Muzha hills (the audit's steepest Taiwan
    /// seam), its region 2 km a side, moved `dx` regions east.
    private func muzha(dx: Double = 0) throws -> (builder: Builder, world: GameWorld) {
        let world = GameWorld.newWholeTaiwanGame(balance: Money(1_000_000_000))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: 24.99604, longitude: 121.57035)
        let side = 2_048 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: at.x - side / 2 + dx * side, minY: at.y - side / 2, maxX: at.x + side / 2 + dx * side, maxY: at.y + side / 2)
        var builder = Builder(originX: at.x, originY: at.y, region: region, world: world, heights: try Self.heights.get())
        builder.levelGround(under: world.railwaySnapshot())
        return (builder, world)
    }

    /// A runway's plane over the cells round the region's east edge,
    /// half in the region and half past it.
    private func runway(across region: WorldRegion) -> Level {
        let cell = Self.cell
        let column = Int((region.maxX / cell).rounded(.down)), row = Int(((region.minY + region.maxY) / 2 / cell).rounded(.down))
        return .sloping(.ground, cells: cells(rows: (row - 1)...(row + 1), columns: (column - 6)...(column + 6)),
                        from: mark(row: Double(row) + 0.5, column: Double(column - 6), 120), to: mark(row: Double(row) + 0.5, column: Double(column + 7), 133))
    }

    /// On a real-world map: the ground drawn over a level's cells is the
    /// level's plane, the corners, between them, and by every way the
    /// builder is asked for the ground.
    func testTheDrawnGroundTakesALevelOnARealMap() throws {
        var (builder, _) = try muzha()
        let level = runway(across: builder.region)
        let cell = Self.cell, metre = Builder.metre
        let key = try XCTUnwrap(level.cells.min())
        let before = builder.groundCorner(row: key.row, column: key.column)
        builder.fix([level])
        XCTAssertNotEqual(builder.groundCorner(row: key.row, column: key.column), before, "the corners worked out before are forgotten")
        var most: Float = 0
        for key in level.cells {
            // Each corner, and points within the cell.
            for (fx, fy) in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0), (0.5, 0.5), (0.25, 0.8), (0.9, 0.1)] {
                let x = (Double(key.column) + fx) * cell, y = (Double(key.row) + fy) * cell
                let plane = level.height(x: x, y: y)
                let sx = Float((x - builder.originX) / metre), sz = Float((y - builder.originY) / metre)
                for found in [builder.drawnGround(x: sx, z: sz), builder.ground(x: x, y: y), builder.steadyGround(x: sx, z: sz)] {
                    most = max(most, abs(found - plane))
                }
            }
        }
        XCTAssertLessThan(most, 0.01)
        // By its own rule, for what is laid on it.
        let x = (Double(key.column) + 0.5) * cell, y = (Double(key.row) + 0.5) * cell
        let middle = Map3DBaseMap.Point(x: (x - builder.originX) / metre, z: (y - builder.originY) / metre)
        let found = try XCTUnwrap(builder.fixedLevel(at: middle))
        XCTAssertEqual(found.kind, .ground)
        XCTAssertEqual(found.height, level.height(x: x, y: y), accuracy: 1e-3)
        XCTAssertNil(builder.fixedLevel(at: Map3DBaseMap.Point(x: middle.x, z: middle.z + 5 * cell / metre)))
    }

    /// The kept grid (``Map3DGroundGrid``) answers with the level inside
    /// the region and past it, and where two regions built apart both
    /// hold the level, the grid of one read in the other's region agrees
    /// with the other's own.
    func testTheKeptGridTakesALevelPastItsRegionToo() throws {
        var (west, world) = try muzha()
        var (east, _) = try muzha(dx: 1)
        let level = runway(across: west.region)
        west.fix([level])
        east.fix([level])
        let cell = Self.cell, metre = Builder.metre
        let own = west.groundGrid(), other = east.groundGrid()
        XCTAssertFalse(own.levels.isEmpty)
        var onPlane: Float = 0, apart: Float = 0, pastEdge = 0
        for key in level.cells {
            for (fx, fy) in [(0.0, 0.0), (0.5, 0.5), (0.3, 0.9)] {
                let x = (Double(key.column) + fx) * cell, y = (Double(key.row) + fy) * cell
                let sx = Float((x - west.originX) / metre), sz = Float((y - west.originY) / metre)
                onPlane = max(onPlane, abs(own.height(x: sx, z: sz, world: world) - level.height(x: x, y: y)))
                if x > west.region.maxX + cell { pastEdge += 1 }
            }
        }
        XCTAssertLessThan(onPlane, 0.01)
        XCTAssertGreaterThan(pastEdge, 20, "the level reaches past the region")
        // The ground round the level too, 512 m either side of the edge.
        for y in stride(from: west.region.minY, through: west.region.maxY, by: 16 * metre) {
            for x in stride(from: west.region.maxX, through: west.region.maxX + 512 * metre, by: 16 * metre) {
                let sx = Float((x - west.originX) / metre), sz = Float((y - west.originY) / metre)
                apart = max(apart, abs(own.height(x: sx, z: sz, world: world) - other.height(x: sx, z: sz, world: world)))
            }
        }
        XCTAssertLessThanOrEqual(apart, 0.05)
        // By its own rule, for what moves.
        let key = try XCTUnwrap(level.cells.max())
        let x = (Double(key.column) + 0.5) * cell, y = (Double(key.row) + 0.5) * cell
        let found = try XCTUnwrap(own.fixedLevel(x: Float((x - west.originX) / metre), z: Float((y - west.originY) / metre)))
        XCTAssertEqual(found.kind, .ground)
        XCTAssertEqual(found.height, level.height(x: x, y: y), accuracy: 1e-3)
    }

    /// On a map not of the real world nothing is levelled, and a level
    /// still fixes the ground.
    func testALevelFixesTheGroundOnAMapNotOfTheRealWorld() {
        let world = GameWorld.newGame()
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        builder.levelGround(under: world.railwaySnapshot())
        XCTAssertNil(builder.levelling)
        let cell = Self.cell, metre = Builder.metre
        let column = Int(((region.minX + region.maxX) / 2 / cell).rounded(.down)), row = Int(((region.minY + region.maxY) / 2 / cell).rounded(.down))
        let own = builder.groundCorner(row: row, column: column)
        builder.fix([.flat(.water, cells: cells(rows: row...(row + 1), columns: column...(column + 1)), height: own + 7.5)])
        XCTAssertEqual(builder.groundCorner(row: row, column: column), own + 7.5)
        XCTAssertEqual(builder.groundCorner(row: row + 2, column: column + 2), own + 7.5)
        let x = (Double(column) + 1) * cell, y = (Double(row) + 1) * cell
        let sx = Float((x - originX) / metre), sz = Float((y - originY) / metre)
        XCTAssertEqual(builder.ground(x: x, y: y), own + 7.5, accuracy: 1e-3)
        XCTAssertEqual(builder.drawnGround(x: sx, z: sz), own + 7.5, accuracy: 1e-3)
        XCTAssertEqual(builder.steadyGround(x: sx, z: sz), own + 7.5, accuracy: 1e-3)
        XCTAssertEqual(builder.groundGrid().height(x: sx, z: sz, world: world), own + 7.5, accuracy: 1e-3)
        XCTAssertEqual(builder.groundGrid().fixedLevel(x: sx - 1, z: sz - 1)?.kind, .water)
    }
}
