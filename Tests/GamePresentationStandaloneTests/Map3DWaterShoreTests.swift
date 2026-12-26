import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2259: how near the shore each vertex of the water says it is
/// (its `u`), on the 64 m grid's water and on the base map's.
final class Map3DWaterShoreTests: XCTestCase {
    private typealias P = Map3DBaseMap.Point
    private typealias Optics = Map3DWaterAtmosphereOptical

    private func water(_ builder: Map3DScene.Builder) -> [Map3DVertex] {
        builder.meshes.values.flatMap(\.vertices).filter(\.isWater)
    }

    private func builder(_ world: GameWorld, region: WorldRegion? = nil) -> Map3DScene.Builder {
        Map3DScene.Builder(originX: 0, originY: 0, region: region ?? WorldRegion(bounds: world.bounds), world: world)
    }

    /// A map 64 cells (4 km) a side.
    private func small() throws -> GameWorld {
        try makeWorld(width: 64 * Int64(Land.cellLength), height: 64 * Int64(Land.cellLength))
    }

    // MARK: - The 64 m grid

    /// The sea over the map's northern rows: 1 on its coast, 0.45 a cell
    /// out, nothing from three; and no shore along the map's own edges.
    func testTheSeaOnTheGrid() throws {
        var world = try small()
        try world.setWater((0..<12).flatMap { row in (0..<64).map { CellPosition(row: row, column: $0) } })
        var builder = builder(world)
        builder.addGround()
        let vertices = water(builder)
        XCTAssertEqual(vertices.count, 12 * 64 * 4)
        for vertex in vertices {
            switch (12 * 64 - vertex.z) / 64 {
            case 0: XCTAssertEqual(vertex.u, 1)
            case 1: XCTAssertEqual(vertex.u, 0.45, accuracy: 0.005)
            case 2: XCTAssertEqual(vertex.u, 0.1, accuracy: 0.02)
            default: XCTAssertEqual(vertex.u, 0)
            }
        }
        // The land carries nothing.
        XCTAssertTrue(builder.meshes.values.flatMap(\.vertices).filter { !$0.isWater }.allSatisfy { $0.layer != Map3DVertex.water })
    }

    /// A river one cell wide has no deep middle: shallow, with no foam. Two
    /// cells wide it has.
    func testARiverOnTheGrid() throws {
        var world = try small()
        try world.setWater((0..<64).flatMap { row in [10, 20, 21].map { CellPosition(row: row, column: $0) } })
        var builder = builder(world)
        builder.addGround()
        let vertices = water(builder)
        let narrow = vertices.filter { $0.x <= 11 * 64 }, wide = vertices.filter { $0.x >= 20 * 64 }
        XCTAssertTrue(!narrow.isEmpty && narrow.allSatisfy { $0.u == Optics.channelProximity })
        XCTAssertEqual(Set(wide.filter { $0.x != 21 * 64 }.map(\.u)), [1])
        XCTAssertTrue(wide.filter { $0.x == 21 * 64 }.allSatisfy { $0.u < Optics.foamFrom })
    }

    // MARK: - The base map

    private let tile = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 2_000, maxZ: 2_000)

    /// A tile's clipping cut its water 40 m past its sides.
    private func sea(coast: Double) -> [P] { [P(x: -40, z: -40), P(x: 2_040, z: -40), P(x: 2_040, z: coast), P(x: -40, z: coast)] }

    private func laid(_ areas: [Map3DBaseMap.Area], waterways: [Map3DBaseMap.Waterway] = [], region: WorldRegion? = nil) -> [Map3DVertex] {
        var builder = builder(GameWorld.newGame(), region: region)
        _ = builder.addBaseMap(Map3DBaseMap(areas: areas, waterways: waterways))
        return water(builder)
    }

    func testTheBaseMapsSea() {
        let vertices = laid([Map3DBaseMap.Area(cover: .water, rings: [sea(coast: 1_000)], bounds: tile, isSea: true)])
        XCTAssertFalse(vertices.isEmpty)
        for vertex in vertices {
            // Its tile's sides, where it ends too, are no shore.
            XCTAssertEqual(vertex.u, Optics.shoreProximity(distance: 1_000 - vertex.z), accuracy: 1e-4, "\(vertex.x), \(vertex.z)")
        }
        XCTAssertTrue(vertices.contains { $0.u == 1 })
        XCTAssertTrue(vertices.contains { $0.z == 0 && $0.u == 0 })
    }

    /// An island's shore counts; where a harbour opens to the sea does not.
    func testIslandsAndWatersThatMeet() {
        let island = [P(x: 900, z: 400), P(x: 1_100, z: 400), P(x: 1_100, z: 600), P(x: 900, z: 600)]
        let harbour = [P(x: 400, z: 1_000), P(x: 700, z: 1_000), P(x: 700, z: 1_400), P(x: 400, z: 1_400)]
        let vertices = laid([Map3DBaseMap.Area(cover: .water, rings: [sea(coast: 1_000), island], bounds: tile, isSea: true),
                             Map3DBaseMap.Area(cover: .water, rings: [harbour], bounds: tile, isDock: true)])
        func at(_ x: Float, _ z: Float) -> [Float] { vertices.filter { abs($0.x - x) < 1 && abs($0.z - z) < 1 }.map(\.u) }
        XCTAssertTrue(at(900, 400).contains(1))
        XCTAssertTrue(at(700, 1_400).contains(1))
        // The harbour's mouth, 300 m wide, on the grid's line at x = 576.
        let mouth = at(576, 1_000)
        XCTAssertFalse(mouth.isEmpty)
        XCTAssertTrue(mouth.allSatisfy { $0 < Optics.foamFrom }, "\(mouth)")
    }

    /// A stream's area and a waterway's line never reach the foam's part.
    func testNarrowWatersHaveNoFoam() {
        let river = [P(x: -40, z: 300), P(x: 2_040, z: 330), P(x: 2_040, z: 370), P(x: -40, z: 340)]
        let vertices = laid([Map3DBaseMap.Area(cover: .water, rings: [river], bounds: tile)],
                            waterways: [Map3DBaseMap.Waterway(kind: .river, points: [P(x: 100, z: 900), P(x: 1_500, z: 1_100)], bounds: tile)])
        XCTAssertTrue(vertices.contains { $0.z > 800 } && vertices.contains { $0.z < 400 })
        for vertex in vertices {
            XCTAssertLessThan(vertex.u, Optics.foamFrom)
            XCTAssertGreaterThan(vertex.u, 0.4)
        }
    }

    /// A line lies just under the area drawn over it, not in its plane.
    func testALineLiesUnderItsArea() {
        XCTAssertGreaterThan(Map3DScene.Builder.waterwaySink, 0.005)
        XCTAssertLessThan(Map3DScene.Builder.waterwaySink, 0.035 / 2)
        let river = [P(x: -40, z: 300), P(x: 2_040, z: 300), P(x: 2_040, z: 500), P(x: -40, z: 500)]
        let area = Map3DBaseMap.Area(cover: .water, rings: [river], bounds: tile)
        let line = Map3DBaseMap.Waterway(kind: .river, points: [P(x: 100, z: 400), P(x: 1_500, z: 400)], bounds: tile)
        let heights = Set(laid([area], waterways: [line]).map { ($0.y * 1_000).rounded() })
        XCTAssertEqual(heights.count, 2)
        XCTAssertEqual((heights.max() ?? 0) - (heights.min() ?? 0), 8)
    }

    /// Part of the map built apart gives the same shores as the whole.
    func testARegionBuiltApartAgrees() {
        let coast = (0...40).map { P(x: 2_040 - Double($0) * 52, z: 1_000 + 60 * sin(Double($0) * 0.7)) }
        func area(_ bounds: Map3DBaseMap.Bounds) -> Map3DBaseMap.Area {
            Map3DBaseMap.Area(cover: .water, rings: [[P(x: -40, z: -40), P(x: 2_040, z: -40)] + coast], bounds: bounds, isSea: true)
        }
        struct Spot: Hashable { let x: Float, z: Float }
        func proximities(_ region: WorldRegion?, _ bounds: Map3DBaseMap.Bounds) -> [Spot: Float] {
            var builder = builder(GameWorld.newGame(), region: region)
            var map = Map3DBaseMap(areas: [area(bounds)])
            map.waterOutlines = [Map3DBaseMap.WaterOutline(rings: area(tile).rings, tile: tile)]
            _ = builder.addBaseMap(map)
            return Dictionary(water(builder).map { (Spot(x: $0.x, z: $0.z), $0.u) }, uniquingKeysWith: { first, second in
                XCTAssertEqual(first, second, "one point, one shore")
                return first
            })
        }
        let whole = proximities(nil, tile), unit = Double(WorldCoordinate.unitsPerMetre)
        let part = proximities(WorldRegion(minX: 512 * unit, minY: 512 * unit, maxX: 1_024 * unit, maxY: 1_024 * unit),
                               Map3DBaseMap.Bounds(minX: 512, minZ: 512, maxX: 1_024, maxZ: 1_024))
        let shared = part.keys.filter { whole[$0] != nil }
        XCTAssertGreaterThan(shared.count, 80)
        for spot in shared { XCTAssertEqual(part[spot] ?? -1, whole[spot] ?? -2, accuracy: 1e-5, "\(spot)") }
    }

    // MARK: - Water nobody marks

    func testAPondOfItsOwnStaysAsItWas() {
        var mesh = Map3DMesh()
        mesh.addQuad(Map3DPoint(0, 0, 0), Map3DPoint(0, 0, 9), Map3DPoint(9, 0, 9), Map3DPoint(9, 0, 0), color: Map3DPalette.water)
        mesh.makeWater(from: 0)
        XCTAssertTrue(mesh.vertices.allSatisfy { $0.isWater && $0.u == 0 && $0.v == 0 })
        // The showcases' water, which has no shore to be near.
        let harbour = Map3DCollectionShowcase.ground(Map3DCollectionShowcase.layout(.ferries))
        XCTAssertTrue(!harbour.mesh.vertices.isEmpty && harbour.mesh.vertices.allSatisfy { $0.isWater && $0.u == 0 })
    }

    /// Frozen over, it carries no shore.
    func testIceHasNoShore() {
        var mesh = Map3DMesh()
        mesh.addQuad(Map3DPoint(0, 0, 0), Map3DPoint(0, 0, 9), Map3DPoint(9, 0, 9), Map3DPoint(9, 0, 0), color: Map3DPalette.water)
        mesh.makeWater(from: 0) { _, _ in 1 }
        XCTAssertTrue(mesh.vertices.allSatisfy { $0.u == 1 })
        Map3DSnowGround.cover(&mesh)
        XCTAssertTrue(mesh.vertices.allSatisfy { $0.layer == Map3DVertex.ice && $0.u == 0 })
    }

    // MARK: - The real map

    /// The Tamsui's mouth from the app's own base map: a coast, open sea
    /// with nothing on it, and no shore along the tiles' own sides.
    func testTheTamsuisMouth() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tiles = try BaseMapTiles(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.176, longitudeDegrees: 121.415)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        // 3 km a side in the middle of the map.
        let half = 1_500 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: frame.middleX - half, minY: frame.middleY - half, maxX: frame.middleX + half, maxY: frame.middleY + half)
        var builder = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)
        var map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: frame.middleX, originY: frame.middleY)
        XCTAssertFalse(map.waterOutlines.isEmpty)
        // The water alone.
        map.areas.removeAll { $0.cover != .water }
        (map.roads, map.bridges, map.groundRoads, map.tunnelEnds) = ([], [], [], [])
        _ = builder.addBaseMap(map)
        let vertices = water(builder)
        let shore = vertices.filter { $0.u > 0.5 }.count, open = vertices.filter { $0.u == 0 }.count
        XCTAssertGreaterThan(shore, 500)
        XCTAssertGreaterThan(open, 500)
        XCTAssertTrue(vertices.allSatisfy { $0.u >= 0 && $0.u <= 1 })
        // Where the tiles end, the sea runs on.
        for side in Set(map.waterOutlines.flatMap { [$0.tile.minX, $0.tile.maxX] }) where abs(side) < 1_500 {
            let along = vertices.filter { abs(Double($0.x) - side) < 0.01 }
            guard along.count > 20 else { continue }
            XCTAssertLessThan(Double(along.filter { $0.u == 1 }.count), Double(along.count) * 0.2, "x = \(side)")
        }
    }
}
