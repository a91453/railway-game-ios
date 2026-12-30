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
    private static let tiles: Result<BaseMapTiles, Error> = Result {
        try BaseMapTiles(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
    }

    private static let taipei = GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)!

    // MARK: - The real map

    /// One of the base map's parks, as read: its outline and holes, and the
    /// box round what of it its tile holds.
    private struct Park {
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

    private static func parks(_ map: Map3DBaseMap) -> [Park] { map.areas.compactMap(Park.init) }

    private struct Foot: Hashable { let x: Float, z: Float }

    /// `points`, each once, that lie in one of `parks`, `depth` metres or
    /// more from its edge.
    private static func inside(_ points: some Sequence<Map3DPoint>, _ parks: [Park], depth: Float) -> [Map3DPoint] {
        let feet = Set(points.map { Foot(x: $0.x, z: $0.z) })
        return feet.map { Map3DPoint($0.x, 0, $0.z) }.filter { foot in parks.contains { $0.holds(foot, depth: depth) } }
    }

    /// A new game at `anchor`, its base map laid, and what that took from the
    /// city's lots.
    private static func laid(_ anchor: GeoAnchor) throws -> (builder: Builder, map: Map3DBaseMap, taken: Builder.TakenGround) {
        let world = GameWorld.newGame(anchor: anchor)
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        let map = Map3DBaseMap(tiles: try tiles.get(), frame: try XCTUnwrap(RealWorldFrame(world: world)), region: region, originX: originX, originY: originY)
        builder.state.roadside.streetFrontage = true
        let taken = builder.addBaseMap(map)
        return (builder, map, taken)
    }

    /// The game's own city laid on `builder`'s map, and the corners of its
    /// buildings (not of its open ground, which lies flat).
    private static func city(_ builder: Builder, _ taken: Builder.TakenGround) -> (builder: Builder, walls: [Map3DPoint]) {
        var builder = builder
        // Not the base map's own: the expressways on their piers over the
        // riverside parks.
        builder.nearMeshes = [:]
        builder.target = .near
        builder.addCity(CitySkyline(world: builder.world), clearOf: [], takenBy: taken.whole, besideRoads: taken.byRoads)
        return (builder, builder.nearMeshes.values.flatMap { $0.vertices.filter { abs($0.ny) < 0.5 }.map(\.position) })
    }

    /// Round Taipei Main Station a scene has nothing of the park kit's in a
    /// real park: nothing drawn close up only stands in one, where the kit's
    /// scenes were over ten thousand triangles; and its ground is as green
    /// as it was, its trees on it.
    func testNoSceneIsLaidInTheRealParks() throws {
        let world = GameWorld.newGame(anchor: Self.taipei)
        let scene = Map3DScene(world: world, baseMap: try Self.tiles.get())
        let (builder, map, _) = try Self.laid(Self.taipei)
        XCTAssertEqual(builder.originX, scene.originX)
        XCTAssertEqual(builder.originY, scene.originY)
        let parks = Self.parks(map)
        XCTAssertGreaterThan(parks.count, 50, "the parks round it")

        let close = Self.inside(scene.chunks.lazy.flatMap { $0.close.vertices }.map(\.position), parks, depth: 3)
        XCTAssertEqual(close.count, 0, "at \(close.prefix(3))")

        let green = Map3DPalette.cover(.park)
        var lawn: Float = 0
        for mesh in scene.chunks.map(\.mesh) {
            for start in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                guard mesh.vertices[Int(mesh.indices[start])].color == green else { continue }
                let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[start + $0])] }
                guard corners.allSatisfy({ $0.color == green && $0.ny > 0.5 }) else { continue }
                lawn += abs((corners[1].position - corners[0].position).cross(corners[2].position - corners[0].position).y) / 2
            }
        }
        XCTAssertGreaterThan(lawn, 500_000, "the parks' green ground, square metres")
        let trees = Self.inside(scene.chunks.lazy.flatMap(\.props).map { Map3DPoint($0.transform[12], 0, $0.transform[14]) }, parks, depth: 0)
        XCTAssertGreaterThan(trees.count, 100, "the trees and lamps along the parks' streets")
    }

    /// None of the game's own city stands in a park, though it leaves the
    /// lots at the parks' edges and round the small ones, which the kit's
    /// scenes held the cells of; without the parks' outlines, some do.
    func testTaipeisCityKeepsOffItsParks() throws { try keepsOff("Taipei", Self.taipei) }

    func testKaohsiungsCityKeepsOffItsParks() throws { try keepsOff("Kaohsiung", GeoAnchor(latitudeDegrees: 22.6394, longitudeDegrees: 120.3025)!) }

    private func keepsOff(_ name: String, _ anchor: GeoAnchor) throws {
        let (builder, map, taken) = try Self.laid(anchor)
        let parks = Self.parks(map)
        XCTAssertFalse(builder.state.baseMap.parkCells.isEmpty)
        var unaware = builder
        unaware.state.baseMap.parkCells = [:]
        // 2 m for what overhangs a house's outline: a canopy, a sign.
        let before = Self.city(unaware, taken), after = Self.city(builder, taken)
        let grown = Self.inside(before.walls, parks, depth: 2).count
        let standing = Self.inside(after.walls, parks, depth: 2)
        func houses(_ builder: Builder) -> [Builder.StreetHouse] { builder.state.roadside.frontage.houses.values.flatMap { $0 } }
        print("DECISION-2428 \(name): \(grown) wall corners in a park without the parks' outlines, \(standing.count) with; "
              + "\(houses(before.builder).count) houses, \(houses(after.builder).count) after")
        XCTAssertGreaterThan(grown, 100, "nothing to keep off, \(name)")
        XCTAssertEqual(standing.count, 0, "\(name): at \(standing.prefix(3))")
        XCTAssertFalse(houses(after.builder).contains { builder.reachesPark($0) }, name)
        XCTAssertGreaterThan(houses(after.builder).count, houses(before.builder).count * 9 / 10, "the streets keep theirs, \(name)")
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
