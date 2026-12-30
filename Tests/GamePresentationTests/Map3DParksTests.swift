import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2428: a real-world map's parks are the base map's own green
/// ground and trees, with none of the park kit's scenes laid on them at a
/// spot picked (decision 331's, taken out), and none of the game's own houses
/// in the room they leave; the park a player builds stands as it did.
final class Map3DParksTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    nonisolated(unsafe) private static var cachedTiles: BaseMapTiles?

    private static let taipei = GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)!
    private static let kaohsiung = GeoAnchor(latitudeDegrees: 22.6394, longitudeDegrees: 120.3025)!

    private static func baseMapTiles() throws -> BaseMapTiles {
        if let cachedTiles { return cachedTiles }
        let loaded = try BaseMapTiles(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
        cachedTiles = loaded
        return loaded
    }

    // MARK: - The real map

    /// One of the base map's parks, as read: its outline and holes, and the
    /// box round what of it its tile holds.
    private struct Park: Sendable {
        let rings: [[Map3DPoint]]
        let x: ClosedRange<Float>, z: ClosedRange<Float>

        init?(_ area: Map3DBaseMap.Area) {
            guard area.cover == .park, !area.isReserve, let outer = area.rings.first, outer.count >= 3 else { return nil }
            let west = max(area.bounds.minX, outer.map(\.x).min()!), east = min(area.bounds.maxX, outer.map(\.x).max()!)
            let north = max(area.bounds.minZ, outer.map(\.z).min()!), south = min(area.bounds.maxZ, outer.map(\.z).max()!)
            guard west < east, north < south else { return nil }
            rings = area.rings.map { $0.map { Map3DPoint(Float($0.x), 0, Float($0.z)) } }
            (x, z) = (Float(west)...Float(east), Float(north)...Float(south))
        }

        /// Whether `point` lies in it, `depth` metres or more from its edge.
        func holds(_ point: Map3DPoint, depth: Float) -> Bool {
            guard x.contains(point.x), z.contains(point.z) else { return false }
            let foot = Map3DPoint(point.x, 0, point.z)
            return Builder.inside(foot, rings) && rings.allSatisfy { ring in
                zip(ring, ring.dropFirst() + ring.prefix(1)).allSatisfy { Builder.distance(foot, $0, $1) >= depth }
            }
        }
    }

    /// Decision 2469: 128 m spatial index over parks' AABBs; `Park.holds` checks
    /// the park's AABB first, so testing only the parks overlapping `point`'s
    /// cell produces the exact same match set.
    private struct ParkGrid: Sendable {
        private struct Cell: Hashable { let x: Int, z: Int }
        private static let step: Float = 128
        private let cells: [Cell: [Park]]

        init(_ parks: [Park]) {
            var cells: [Cell: [Park]] = [:]
            for park in parks {
                let minX = Int(floor(park.x.lowerBound / Self.step)), maxX = Int(floor(park.x.upperBound / Self.step))
                let minZ = Int(floor(park.z.lowerBound / Self.step)), maxZ = Int(floor(park.z.upperBound / Self.step))
                for x in minX...maxX {
                    for z in minZ...maxZ { cells[Cell(x: x, z: z), default: []].append(park) }
                }
            }
            self.cells = cells
        }

        func holds(_ point: Map3DPoint, depth: Float) -> Bool {
            let cell = Cell(x: Int(floor(point.x / Self.step)), z: Int(floor(point.z / Self.step)))
            return cells[cell]?.contains { $0.holds(point, depth: depth) } == true
        }
    }

    private static func parks(_ map: Map3DBaseMap) -> [Park] { map.areas.compactMap(Park.init) }

    private struct Foot: Hashable { let x: Float, z: Float }

    /// `points`, each once, that lie in one of `parks`, `depth` metres or
    /// more from its edge.
    private static func inside(_ points: some Sequence<Map3DPoint>, _ grid: ParkGrid, depth: Float) -> [Map3DPoint] {
        let feet = Set(points.map { Foot(x: $0.x, z: $0.z) })
        return feet.map { Map3DPoint($0.x, 0, $0.z) }.filter { grid.holds($0, depth: depth) }
    }

    /// A new game at `anchor`, its base map laid, and what that took from the
    /// city's lots.
    private static func laid(_ anchor: GeoAnchor, tiles: BaseMapTiles) throws -> (builder: Builder, map: Map3DBaseMap, taken: Builder.TakenGround) {
        let world = GameWorld.newGame(anchor: anchor)
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        let map = Map3DBaseMap(tiles: tiles, frame: try XCTUnwrap(RealWorldFrame(world: world)), region: region, originX: originX, originY: originY)
        builder.state.roadside.streetFrontage = true
        let taken = builder.addBaseMap(map)
        return (builder, map, taken)
    }

    /// The game's own city laid on `builder`'s map, and the corners of its
    /// buildings (not of its open ground, which lies flat).
    private static func city(_ builder: Builder, _ taken: Builder.TakenGround) -> (builder: Builder, walls: [Map3DPoint]) {
        var builder = builder
        builder.shared = Map3DSharedBuild()
        // Not the base map's own: the expressways on their piers over the
        // riverside parks.
        builder.nearMeshes = [:]
        builder.target = .near
        builder.addCity(CitySkyline(world: builder.world), clearOf: [], takenBy: taken.whole, besideRoads: taken.byRoads)
        return (builder, builder.nearMeshes.values.flatMap { $0.vertices.filter { abs($0.ny) < 0.5 }.map(\.position) })
    }

    // MARK: - Read-only shared real-map builds (decision 2469)

    private struct ValueBox<Value>: @unchecked Sendable { let value: Value }

    private struct TaipeiLaidInfo: Sendable {
        let originX: Double, originY: Double
        let parkCount: Int
        let grid: ParkGrid
    }

    private struct KeepsOffReport: Sendable {
        let hasParkCells: Bool
        let grown: Int
        let standing: [Map3DPoint]
        let anyReachesPark: Bool
        let beforeHouses: Int, afterHouses: Int
    }

    private final class Pending<Value: Sendable>: @unchecked Sendable {
        private let state = NSCondition()
        private var value: Value?, failure: (any Error)?, ended = false, unwanted = false

        init(_ work: @escaping @Sendable (_ isCancelled: @escaping @Sendable () -> Bool) throws -> Value) {
            let thread = Thread { [self] in
                do {
                    let made = try work { [self] in state.withLock { unwanted } }
                    state.withLock { value = made; ended = true; state.broadcast() }
                } catch {
                    state.withLock { failure = error; ended = true; state.broadcast() }
                }
            }
            thread.stackSize = 16 << 20
            thread.start()
        }

        func take() throws -> Value {
            try state.withLock {
                while !ended { state.wait() }
                if let failure { throw failure }
                defer { value = nil }
                return value!
            }
        }

        func cancel() { state.withLock { unwanted = true } }

        func waitAndClear() {
            state.withLock {
                unwanted = true
                while !ended { state.wait() }
                value = nil
                failure = nil
            }
        }
    }

    /// Decision 2469: runs the three real-map tests' independent heavy work
    /// across four bounded 16 MiB stack threads, sharing Taipei's `laid()`
    /// result read-only between `testNoSceneIsLaidInTheRealParks` and
    /// `testTaipeisCityKeepsOffItsParks`.
    private final class LaidHandoff: @unchecked Sendable {
        typealias Payload = (info: TaipeiLaidInfo, unaware: ValueBox<Builder>, taken: ValueBox<Builder.TakenGround>)
        private let condition = NSCondition()
        private var result: Result<Payload, Error>?

        func fulfill(_ value: Result<Payload, Error>) {
            condition.withLock {
                result = value
                condition.broadcast()
            }
        }

        func get() throws -> Payload {
            try condition.withLock {
                while result == nil { condition.wait() }
                return try result!.get()
            }
        }

        func clear() { condition.withLock { result = nil } }
    }

    private final class RealCache: @unchecked Sendable {
        private let taipeiLaid = LaidHandoff()
        let taipeiScene: Pending<Map3DScene>
        let taipeiAfter: Pending<(hasParkCells: Bool, standing: [Map3DPoint], anyReachesPark: Bool, afterHouses: Int)>
        let taipeiBefore: Pending<(grown: Int, beforeHouses: Int)>
        let kaohsiung: Pending<KeepsOffReport>

        init(tiles: BaseMapTiles) {
            let handoff = taipeiLaid
            taipeiScene = Pending { isCancelled in
                try Map3DScene(world: GameWorld.newGame(anchor: Map3DParksTests.taipei), baseMap: tiles, isCancelled: isCancelled)
            }
            // Thread 2: lays Taipei's base map once, publishes it for both
            // Thread 3 and `testNoSceneIsLaidInTheRealParks`, then runs
            // Taipei's "with park outlines" city pass.
            taipeiAfter = Pending { isCancelled in
                let laid: (builder: Builder, map: Map3DBaseMap, taken: Builder.TakenGround)
                do {
                    laid = try Map3DParksTests.laid(Map3DParksTests.taipei, tiles: tiles)
                } catch {
                    handoff.fulfill(.failure(error))
                    throw error
                }
                let parks = Map3DParksTests.parks(laid.map), grid = ParkGrid(parks)
                let info = TaipeiLaidInfo(originX: laid.builder.originX, originY: laid.builder.originY, parkCount: parks.count, grid: grid)
                var unaware = laid.builder
                unaware.shared = Map3DSharedBuild()
                unaware.state.baseMap.parkCells = [:]
                handoff.fulfill(.success((info, ValueBox(value: unaware), ValueBox(value: laid.taken))))
                if isCancelled() { throw Map3DSceneCancelled() }
                let after = Map3DParksTests.city(laid.builder, laid.taken)
                let standing = Map3DParksTests.inside(after.walls, grid, depth: 2)
                let afterHouses = after.builder.state.roadside.frontage.houses.values.flatMap { $0 }
                return (!laid.builder.state.baseMap.parkCells.isEmpty, standing,
                        afterHouses.contains { laid.builder.reachesPark($0) }, afterHouses.count)
            }
            // Thread 3: waits for Taipei's shared `laid()` then runs the
            // "without park outlines" city pass concurrently with Thread 2.
            taipeiBefore = Pending { isCancelled in
                let snapshot = try handoff.get()
                if isCancelled() { throw Map3DSceneCancelled() }
                let before = Map3DParksTests.city(snapshot.unaware.value, snapshot.taken.value)
                let grown = Map3DParksTests.inside(before.walls, snapshot.info.grid, depth: 2).count
                let beforeHouses = before.builder.state.roadside.frontage.houses.values.reduce(0) { $0 + $1.count }
                return (grown, beforeHouses)
            }
            // Thread 4: Kaohsiung's `laid()` + both city passes.
            kaohsiung = Pending { isCancelled in
                let (builder, map, taken) = try Map3DParksTests.laid(Map3DParksTests.kaohsiung, tiles: tiles)
                if isCancelled() { throw Map3DSceneCancelled() }
                let grid = ParkGrid(Map3DParksTests.parks(map))
                var unaware = builder
                unaware.state.baseMap.parkCells = [:]
                let before = Map3DParksTests.city(unaware, taken)
                if isCancelled() { throw Map3DSceneCancelled() }
                let after = Map3DParksTests.city(builder, taken)
                let grown = Map3DParksTests.inside(before.walls, grid, depth: 2).count
                let standing = Map3DParksTests.inside(after.walls, grid, depth: 2)
                let beforeHouses = before.builder.state.roadside.frontage.houses.values.reduce(0) { $0 + $1.count }
                let afterHouses = after.builder.state.roadside.frontage.houses.values.flatMap { $0 }
                return KeepsOffReport(hasParkCells: !builder.state.baseMap.parkCells.isEmpty, grown: grown, standing: standing,
                                      anyReachesPark: afterHouses.contains { builder.reachesPark($0) },
                                      beforeHouses: beforeHouses, afterHouses: afterHouses.count)
            }
        }

        func taipeiInfo() throws -> TaipeiLaidInfo { try taipeiLaid.get().info }

        func taipeiReport() throws -> KeepsOffReport {
            let after = try taipeiAfter.take(), before = try taipeiBefore.take()
            return KeepsOffReport(hasParkCells: after.hasParkCells, grown: before.grown, standing: after.standing,
                                  anyReachesPark: after.anyReachesPark, beforeHouses: before.beforeHouses, afterHouses: after.afterHouses)
        }

        func cancelAndWait() {
            taipeiScene.cancel(); taipeiAfter.cancel(); taipeiBefore.cancel(); kaohsiung.cancel()
            taipeiScene.waitAndClear(); taipeiAfter.waitAndClear(); taipeiBefore.waitAndClear(); kaohsiung.waitAndClear()
            taipeiLaid.clear()
        }
    }

    nonisolated(unsafe) private static var realCache: RealCache?

    private static func sharedReal() throws -> RealCache {
        if let realCache { return realCache }
        let made = RealCache(tiles: try baseMapTiles())
        realCache = made
        return made
    }

    override class func tearDown() {
        realCache?.cancelAndWait()
        realCache = nil
        cachedTiles = nil
        MainActor.assumeIsolated { GameSession.letWaitingRunsAheadEnd() }
        super.tearDown()
    }

    /// Round Taipei Main Station a scene has nothing of the park kit's in a
    /// real park: nothing drawn close up only stands in one, where the kit's
    /// scenes were over ten thousand triangles; and its ground is as green
    /// as it was, its trees on it.
    func testNoSceneIsLaidInTheRealParks() throws {
        let cache = try Self.sharedReal()
        let info = try cache.taipeiInfo()
        let scene = try cache.taipeiScene.take()
        XCTAssertEqual(info.originX, scene.originX)
        XCTAssertEqual(info.originY, scene.originY)
        XCTAssertGreaterThan(info.parkCount, 50, "the parks round it")

        let close = Self.inside(scene.chunks.lazy.flatMap { $0.close.vertices }.map(\.position), info.grid, depth: 3)
        XCTAssertEqual(close.count, 0, "at \(close.prefix(3))")

        let green = Map3DPalette.cover(.park)
        var lawn: Float = 0
        for chunk in scene.chunks {
            let vertices = chunk.mesh.vertices, indices = chunk.mesh.indices
            for start in stride(from: 0, to: indices.count - 2, by: 3) {
                let v0 = vertices[Int(indices[start])]
                guard v0.color == green, v0.ny > 0.5 else { continue }
                let v1 = vertices[Int(indices[start + 1])], v2 = vertices[Int(indices[start + 2])]
                guard v1.color == green, v1.ny > 0.5, v2.color == green, v2.ny > 0.5 else { continue }
                lawn += abs((v1.position - v0.position).cross(v2.position - v0.position).y) / 2
            }
        }
        XCTAssertGreaterThan(lawn, 500_000, "the parks' green ground, square metres")
        let trees = Self.inside(scene.chunks.lazy.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }, info.grid, depth: 0)
        XCTAssertGreaterThan(trees.count, 100, "the trees and lamps along the parks' streets")
    }

    /// None of the game's own city stands in a park, though it leaves the
    /// lots at the parks' edges and round the small ones, which the kit's
    /// scenes held the cells of; without the parks' outlines, some do.
    func testTaipeisCityKeepsOffItsParks() throws { assertKeepsOff("Taipei", try Self.sharedReal().taipeiReport()) }

    func testKaohsiungsCityKeepsOffItsParks() throws { assertKeepsOff("Kaohsiung", try Self.sharedReal().kaohsiung.take()) }

    private func assertKeepsOff(_ name: String, _ report: KeepsOffReport) {
        XCTAssertTrue(report.hasParkCells)
        print("DECISION-2428 \(name): \(report.grown) wall corners in a park without the parks' outlines, \(report.standing.count) with; "
              + "\(report.beforeHouses) houses, \(report.afterHouses) after")
        XCTAssertGreaterThan(report.grown, 100, "nothing to keep off, \(name)")
        XCTAssertEqual(report.standing.count, 0, "\(name): at \(report.standing.prefix(3))")
        XCTAssertFalse(report.anyReachesPark, name)
        XCTAssertGreaterThan(report.afterHouses, report.beforeHouses * 9 / 10, "the streets keep theirs, \(name)")
    }

    // MARK: - A made-up park

    /// A blank map with a lane and a 64 m cell north of it, and a park (or a
    /// nature reserve) over `ring`, metres from the cell's north-west corner.
    private func street(_ ring: [(x: Double, z: Double)], reserve: Bool = false)
        -> (builder: Builder, cell: Map3DScene.ChunkKey, taken: Set<Map3DScene.ChunkKey>, west: Float, north: Float) {
        let world = GameWorld.newGame()
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        let cell = Map3DScene.ChunkKey(column: Int(world.bounds.width / 2 / Land.cellLength), row: Int(world.bounds.height / 2 / Land.cellLength))
        let west = builder.gridLine(cell.column, origin: 0), north = builder.gridLine(cell.row, origin: 0)
        builder.state.baseMap.roadLines = [([Map3DPoint(-40, 0, 32), Map3DPoint(110, 0, 32)].map { $0 + Map3DPoint(Float(west), 0, Float(north)) }, 2.5)]
        builder.state.baseMap.roadKinds = [(.minor, false)]
        builder.state.roadside.streetFrontage = true
        builder.prepareFrontage()
        var area = Map3DBaseMap.Area(cover: .park, rings: [ring.map { Map3DBaseMap.Point(x: west + $0.x, z: north + $0.z) }],
                                     bounds: Map3DBaseMap.Bounds(minX: west - 5_000, minZ: north - 5_000, maxX: west + 5_000, maxZ: north + 5_000))
        area.isReserve = reserve
        var taken = Set<Map3DScene.ChunkKey>()
        builder.addArea(area, taking: &taken)
        return (builder, cell, taken, Float(west), Float(north))
    }

    private func lay(_ builder: Builder, _ cell: Map3DScene.ChunkKey) -> [Builder.StreetHouse] {
        var builder = builder
        return builder.layFrontage(cell, density: 1, shops: false, blocked: []).houses.map(\.house)
    }

    /// A pocket park over an eighth of its cell does not take the cell's lot:
    /// the houses along the lane leave the park alone, and stand on the rest.
    func testHousesLeaveASmallParkAndKeepTheRestOfTheStreet() {
        let ring = [(x: 20.0, z: 6.0), (44, 6), (44, 28), (20, 28)]
        let (builder, cell, taken, west, north) = street(ring)
        XCTAssertFalse(taken.contains(cell), "the case: the park takes the whole cell")
        var unaware = builder
        unaware.state.baseMap.parkCells = [:]
        let park = Builder.StreetHouse(middle: Map3DPoint(west + 32, 0, north + 17), front: Map3DPoint(0, 0, 1), along: Map3DPoint(1, 0, 0), width: 24, depth: 22)
        let before = lay(unaware, cell), after = lay(builder, cell)
        XCTAssertGreaterThan(before.filter { $0.overlaps(park) }.count, 1, "the case: no house in it")
        XCTAssertEqual(after.filter { $0.overlaps(park) }.count, 0)
        XCTAssertGreaterThan(after.count, 3, "the rest of the street")
        // A nature reserve or a national park has villages in it.
        XCTAssertEqual(lay(street(ring, reserve: true).builder, cell).count, before.count)
    }

    /// A strip of park narrower than a house, none of whose corners it holds,
    /// is a park too: for a house, a corner building and a tower; beside it
    /// all three may stand.
    func testAParkNarrowerThanTheBuilding() {
        let (builder, _, _, west, north) = street([(x: 30.0, z: 2.0), (32, 2), (32, 60), (30, 60)])
        func house(_ x: Float) -> Builder.StreetHouse {
            Builder.StreetHouse(middle: Map3DPoint(west + x, 0, north + 20), front: Map3DPoint(0, 0, 1), along: Map3DPoint(1, 0, 0), width: 10, depth: 12)
        }
        XCTAssertTrue(builder.reachesPark(house(28)))
        XCTAssertFalse(builder.reachesPark(house(24)))
        XCTAssertFalse(builder.reachesPark(house(38)))
        XCTAssertTrue(builder.reachesPark(squareRound: Map3DPoint(west + 38, 0, north + 20), side: 20))
        XCTAssertFalse(builder.reachesPark(squareRound: Map3DPoint(west + 48, 0, north + 20), side: 20))
        func corner(_ x: Float) -> Map3DFlatironBuildings.Placement {
            Map3DFlatironBuildings.Placement(centre: Map3DPoint(west + x, 0, north + 20), apexDirection: Map3DPoint(1, 0, 0), variant: .lowShop)
        }
        XCTAssertTrue(builder.reachesPark(corner(31)))
        XCTAssertFalse(builder.reachesPark(corner(62)))
    }

    // MARK: - The player's own

    /// A park the player builds stands with its lawn and its look's model
    /// (a pocket garden, a playground, a pond garden), in a real park too.
    func testAPlayersParkStandsAsBefore() throws {
        XCTAssertEqual(Builder.placedParkModels.count, PlacedBuildingKind.park.looks)
        for (look, model) in Builder.placedParkModels.enumerated() {
            let (bare, _, _, west, north) = street([(x: 0.0, z: 0.0), (64, 0), (64, 64), (0, 64)])
            var builder = bare
            let metre = Double(WorldCoordinate.unitsPerMetre)
            let centre = PlanPoint(x: Int64((Double(west) + 32) * metre), y: Int64((Double(north) + 32) * metre))
            let base = Map3DPoint(west + 32, 0, north + 32), side: Float = 22
            XCTAssertTrue(builder.addPlacedKitBuilding(PlacedBuilding(id: PlacedBuildingID(rawValue: 1), kind: .park, centre: centre, look: look),
                                                       base: base, side: side))
            XCTAssertEqual(builder.closeMeshes.values.reduce(0) { $0 + $1.indices.count }, model.indices.count, "look \(look)")
            XCTAssertGreaterThan(model.indices.count / 3, 500, "look \(look)")
            func triangles(_ builder: Builder) -> Int { builder.meshes.values.reduce(0) { $0 + $1.indices.count / 3 } }
            XCTAssertGreaterThan(triangles(builder), triangles(bare), "its lawn, at every distance")
        }
    }
}
