import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 331: the park kit's scenes in a real-world map's parks, close up
/// only.
final class Map3DParksTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let tiles: Result<BaseMapTiles, Error> = Result {
        try BaseMapTiles(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
    }

    private let anchor = GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)!

    private func builder(_ world: GameWorld) -> Map3DScene.Builder {
        let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        return Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
    }

    private func triangles(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> Int {
        meshes.values.reduce(0) { $0 + $1.indices.count / 3 }
    }

    /// A park whose outline is `ring` (scene metres, x and z), on one tile
    /// as big as the scene.
    private func park(_ ring: [(Double, Double)]) -> Map3DBaseMap.Area {
        Map3DBaseMap.Area(cover: .park, rings: [ring.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }],
                          bounds: Map3DBaseMap.Bounds(minX: -5_000, minZ: -5_000, maxX: 5_000, maxZ: 5_000))
    }

    /// A square park `side` metres across round (`x`, `z`) from the scene's
    /// middle.
    private func square(_ builder: Map3DScene.Builder, x: Double, z: Double, side: Double) -> Map3DBaseMap.Area {
        let middle = builder.point(x: (builder.region.minX + builder.region.maxX) / 2, y: (builder.region.minY + builder.region.maxY) / 2, height: 0)
        let cx = Double(middle.x) + x, cz = Double(middle.z) + z, h = side / 2
        return park([(cx - h, cz - h), (cx + h, cz - h), (cx + h, cz + h), (cx - h, cz + h)])
    }

    /// Each scene is the park kit's, its ground the size it says.
    func testTheModels() throws {
        for (example, model) in Map3DScene.Builder.parkModels {
            XCTAssertEqual(model.triangles, Map3DParkKit.model(for: example).triangleCount, "\(example)")
            XCTAssertLessThan(model.triangles, Map3DScene.Builder.parkChunkTriangles, "\(example)")
            let bounds = try XCTUnwrap(model.mesh.bounds)
            XCTAssertEqual(bounds.min.x, -model.length / 2, accuracy: 0.5, "\(example)")
            XCTAssertEqual(bounds.max.x, model.length / 2, accuracy: 0.5, "\(example)")
            XCTAssertEqual(bounds.min.z, -model.width / 2, accuracy: 0.5, "\(example)")
            XCTAssertEqual(bounds.max.z, model.width / 2, accuracy: 0.5, "\(example)")
        }
        XCTAssertEqual(Set(Map3DScene.Builder.parkModels.keys), Set(Map3DParkKit.Example.allCases))
    }

    /// A big park gets its pond or its sports ground, a middling one its
    /// playground, a small one its pocket garden; one too small, none.
    func testAParkOfEachSize() throws {
        let world = GameWorld.newGame(anchor: anchor)
        var builder = builder(world)
        let models = Map3DScene.Builder.parkModels
        let map = Map3DBaseMap(areas: [square(builder, x: 0, z: 0, side: 200), square(builder, x: 600, z: 0, side: 90),
                                       square(builder, x: 0, z: 600, side: 40), square(builder, x: 600, z: 600, side: 16)])
        builder.addParks(map, clearOf: [])
        let close = triangles(builder.closeMeshes)
        let small = models[.playground]!.triangles + models[.pocketPark]!.triangles
        XCTAssertTrue([models[.gardenWalk]!.triangles + small, models[.sportsGround]!.triangles + small].contains(close), "\(close)")
        XCTAssertTrue(builder.nearMeshes.isEmpty)
        XCTAssertTrue(builder.farMeshes.isEmpty)
        XCTAssertTrue(builder.meshes.isEmpty, "nothing drawn at every distance")
        // Its ground over the park's green.
        let lowest = builder.closeMeshes.values.compactMap(\.bounds).map(\.min.y).min()
        XCTAssertEqual(try XCTUnwrap(lowest), Map3DScene.Builder.lift(of: .park), accuracy: 0.01)
    }

    /// Decision 1171: on ground that falls under it, a scene stands on the
    /// highest of it, a wall round it down under the lowest; where the
    /// ground falls over ``Map3DScene/Builder/parkFall``, the park has no
    /// scene there.
    func testOnTheHighestGroundUnderIt() throws {
        // Yangmingshan's slopes and Beitou's below them.
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: 25.1375, longitude: 121.5060, half: 600)
        let map = Map3DBaseMap(tiles: try Self.tiles.get(), frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        var flat = builder
        flat.addParks(map, clearOf: [])
        XCTAssertFalse(flat.closeMeshes.isEmpty)
        var walls = 0
        for mesh in flat.closeMeshes.values {
            let wall = mesh.vertices.filter { $0.color == Map3DPalette.concrete && $0.ny == 0 && abs($0.nx) + abs($0.nz) > 0.99 }
            walls += wall.count
            // Nothing of a scene is under the ground it stands on but its
            // wall.
            for vertex in mesh.vertices where !(vertex.color == Map3DPalette.concrete && vertex.ny == 0) {
                XCTAssertGreaterThan(vertex.y, flat.drawnGround(x: vertex.x, z: vertex.z) - 0.07, "\(vertex.position)")
            }
        }
        XCTAssertGreaterThan(walls, 0, "a scene on falling ground")
        // A footprint the ground falls over the limit under takes none.
        let steep = try XCTUnwrap(stride(from: Float(-500), through: 500, by: 20).lazy.flatMap { x in
            stride(from: Float(-500), through: 500, by: 20).map { z in
                Map3DScene.Builder.parkFootprint(Map3DScene.Builder.parkModels[.pocketPark]!, centre: Map3DPoint(x, 0, z), facing: Map3DPoint(1, 0, 0))
            }
        }.first { footprint in
            let ground = builder.parkGround(footprint)
            return ground.high - ground.low > Map3DScene.Builder.parkFall + 1
        })
        let ring = steep.map { (Double($0.x), Double($0.z)) }
        builder.addParks(Map3DBaseMap(areas: [park(ring)]), clearOf: [])
        XCTAssertTrue(builder.closeMeshes.isEmpty)
    }

    /// Not on a cell another thing holds, nor across the track.
    func testNotOnACellTakenNorTheTrack() throws {
        let world = GameWorld.newGame(anchor: anchor)
        var builder = builder(world)
        let map = Map3DBaseMap(areas: [square(builder, x: 0, z: 0, side: 60)])
        builder.addParks(map, clearOf: [])
        let mesh = try XCTUnwrap(builder.closeMeshes.values.first?.bounds)
        let corners = [Map3DPoint(mesh.min.x, 0, mesh.min.z), Map3DPoint(mesh.max.x, 0, mesh.max.z)]
        var taken = self.builder(world)
        taken.addParks(map, clearOf: taken.cells(under: corners))
        XCTAssertTrue(taken.closeMeshes.isEmpty)

        var track = self.builder(world)
        let middle = track.point(x: (track.region.minX + track.region.maxX) / 2, y: (track.region.minY + track.region.maxY) / 2, height: 0)
        track.state.track.trackLines = [(stride(from: Float(-200), through: 200, by: 2).map { middle + Map3DPoint($0, 0, 0) }, .surface)]
        track.addParks(map, clearOf: [])
        for bounds in track.closeMeshes.values.compactMap(\.bounds) {
            XCTAssertTrue(bounds.min.z > middle.z + 4 || bounds.max.z < middle.z - 4, "4 m from the track")
        }
    }

    /// An L-shaped park, its outline's middle outside it: the scene stands
    /// inside, in one of its arms.
    func testInsideItsOutline() throws {
        let world = GameWorld.newGame(anchor: anchor)
        var builder = builder(world)
        let middle = builder.point(x: (builder.region.minX + builder.region.maxX) / 2, y: (builder.region.minY + builder.region.maxY) / 2, height: 0)
        let x = Double(middle.x), z = Double(middle.z)
        let outline = [(x, z), (x + 120, z), (x + 120, z + 30), (x + 30, z + 30), (x + 30, z + 120), (x, z + 120)]
        builder.addParks(Map3DBaseMap(areas: [park(outline)]), clearOf: [])
        let bounds = try XCTUnwrap(builder.closeMeshes.values.first?.bounds)
        let polygon = [outline.map { Map3DPoint(Float($0.0), 0, Float($0.1)) }]
        for corner in [Map3DPoint(bounds.min.x, 0, bounds.min.z), Map3DPoint(bounds.max.x, 0, bounds.min.z),
                       Map3DPoint(bounds.max.x, 0, bounds.max.z), Map3DPoint(bounds.min.x, 0, bounds.max.z)] {
            XCTAssertTrue(Map3DScene.Builder.inside(corner, polygon), "\(corner)")
        }
    }

    /// Two parks nearer than the spacing (or one park's two tiles) get one
    /// scene; past the scene's triangles and a chunk's, none.
    func testTheSpacingAndTheCaps() throws {
        let world = GameWorld.newGame(anchor: anchor)
        var two = builder(world)
        two.addParks(Map3DBaseMap(areas: [square(two, x: 0, z: 0, side: 40), square(two, x: 80, z: 0, side: 40)]), clearOf: [])
        XCTAssertEqual(triangles(two.closeMeshes), Map3DScene.Builder.parkModels[.pocketPark]!.triangles)

        var many = builder(world)
        var areas: [Map3DBaseMap.Area] = []
        for north in stride(from: -2_400.0, through: 2_400, by: 160) {
            for east in stride(from: -2_400.0, through: 2_400, by: 160) { areas.append(square(many, x: east, z: north, side: 200)) }
        }
        many.addParks(Map3DBaseMap(areas: areas), clearOf: [])
        XCTAssertLessThanOrEqual(triangles(many.closeMeshes), Map3DScene.Builder.parkTriangles)
        XCTAssertGreaterThan(triangles(many.closeMeshes), Map3DScene.Builder.parkTriangles - 6_000)
        for mesh in many.closeMeshes.values { XCTAssertLessThanOrEqual(mesh.indices.count / 3, Map3DScene.Builder.parkChunkTriangles) }
    }

    /// Round Taipei Main Station, the base map's parks (228 Peace Park
    /// among them) get their scenes; a map not of the real world, none.
    func testTheSceneTakesThem() throws {
        let tiles = try Self.tiles.get()
        let world = GameWorld.newGame(anchor: anchor)
        var builder = builder(world)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        XCTAssertFalse(map.areas.filter { $0.cover == .park }.isEmpty)
        builder.addParks(map, clearOf: [])
        let placed = triangles(builder.closeMeshes)
        XCTAssertGreaterThan(placed, 10_000)
        XCTAssertLessThanOrEqual(placed, Map3DScene.Builder.parkTriangles)

        func close(_ scene: Map3DScene) -> Int { scene.chunks.reduce(0) { $0 + $1.close.triangleCount } }
        let real = Map3DScene(world: world, baseMap: tiles)
        XCTAssertGreaterThan(close(real), placed / 2)
    }

    /// Review D (#990): the cells a scene stands on go back to the scene, so
    /// no city lot is drawn over it, however little of a cell the park
    /// covers.
    func testTheCellsItStandsOnAreTaken() throws {
        let world = GameWorld.newGame(anchor: anchor)
        var builder = builder(world)
        let taken = builder.addParks(Map3DBaseMap(areas: [square(builder, x: 0, z: 0, side: 30)]), clearOf: [])
        let bounds = try XCTUnwrap(builder.closeMeshes.values.first?.bounds)
        let corners = [Map3DPoint(bounds.min.x, 0, bounds.min.z), Map3DPoint(bounds.max.x, 0, bounds.min.z),
                       Map3DPoint(bounds.max.x, 0, bounds.max.z), Map3DPoint(bounds.min.x, 0, bounds.max.z)]
        XCTAssertFalse(taken.isEmpty)
        XCTAssertTrue(builder.cells(under: corners).isSubset(of: taken), "\(taken)")
    }

    /// Review D (#990): a big park's pond or sports ground is chosen by where
    /// the park is on the map, not in the scene, whose middle moves with
    /// the camera: the same park keeps its scene.
    func testABigParkKeepsItsSceneWhereverTheCameraIs() throws {
        let world = GameWorld.newGame(anchor: anchor)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let start = Map3DScene.frame(world: world, focus: nil)
        for park in 0..<6 {
            // A 200 m square park, fixed on the map.
            let west = start.originX + Double(park * 433 - 1_300) * metre, north = start.originY + Double(park * 271 - 800) * metre
            var scenes = Set<Int>()
            for step in 0..<8 {
                let focus = (x: start.originX + Double(step * 37) * metre, y: start.originY - Double(step * 53) * metre)
                let (region, originX, originY) = Map3DScene.frame(world: world, focus: focus)
                var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
                let corners = [(0.0, 0.0), (200.0, 0.0), (200.0, 200.0), (0.0, 200.0)].map {
                    builder.point(x: west + $0.0 * metre, y: north + $0.1 * metre, height: 0)
                }
                let area = Map3DBaseMap.Area(cover: .park, rings: [corners.map { Map3DBaseMap.Point(x: Double($0.x), z: Double($0.z)) }],
                                             bounds: Map3DBaseMap.Bounds(minX: -5_000, minZ: -5_000, maxX: 5_000, maxZ: 5_000))
                builder.addParks(Map3DBaseMap(areas: [area]), clearOf: [])
                scenes.insert(triangles(builder.closeMeshes))
            }
            XCTAssertEqual(scenes.count, 1, "park \(park): \(scenes)")
        }
    }

    /// Decision 331's seventh later note: a nature reserve or national
    /// park gets no scene; a park gets none on the water its outline
    /// takes in, only on its dry part.
    func testNoSceneInAReserveNorOnWater() throws {
        let world = GameWorld.newGame(anchor: anchor)
        var reserve = builder(world)
        var area = square(reserve, x: 0, z: 0, side: 200)
        area.isReserve = true
        reserve.addParks(Map3DBaseMap(areas: [area]), clearOf: [])
        XCTAssertTrue(reserve.closeMeshes.isEmpty)

        var wet = builder(world)
        let park = square(wet, x: 0, z: 0, side: 200)
        let outline = park.rings[0]
        let low = outline.map(\.x).min()!, high = outline.map(\.x).max()!, top = outline.map(\.z).min()!, bottom = outline.map(\.z).max()!
        // A river over all but the park's last 50 m (west to east).
        let edge = high - 50
        let river = Map3DBaseMap.Area(cover: .water, rings: [[.init(x: low - 100, z: top - 100), .init(x: edge, z: top - 100),
                                                              .init(x: edge, z: bottom + 100), .init(x: low - 100, z: bottom + 100)]],
                                      bounds: park.bounds)
        wet.addParks(Map3DBaseMap(areas: [park, river]), clearOf: [])
        let bounds = try XCTUnwrap(wet.closeMeshes.values.compactMap(\.bounds).first)
        XCTAssertGreaterThan(Double(bounds.min.x), edge, "on the dry 50 m only")

        var flooded = builder(world)
        let sea = Map3DBaseMap.Area(cover: .water, rings: [[.init(x: low - 100, z: top - 100), .init(x: high + 100, z: top - 100),
                                                            .init(x: high + 100, z: bottom + 100), .init(x: low - 100, z: bottom + 100)]],
                                    bounds: park.bounds)
        flooded.addParks(Map3DBaseMap(areas: [park, sea]), clearOf: [])
        XCTAssertTrue(flooded.closeMeshes.isEmpty)
    }

    /// The owner's IMG_5676: by the Danjiang Bridge, the Tamsui River
    /// Mouth reserve (淡水河口保護區, a nature reserve over the river) had
    /// a sports ground on the water. Round the bridge now, no scene stands
    /// on water.
    func testNoSceneOnTheTamsuiMouth() throws {
        let tiles = try Self.tiles.get()
        let world = GameWorld.newGame(anchor: GeoAnchor(latitudeDegrees: 25.1745, longitudeDegrees: 121.4220)!)
        var builder = builder(world)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        XCTAssertTrue(map.areas.contains { $0.cover == .park && $0.isReserve }, "the river mouth's reserve")
        builder.addParks(map, clearOf: [])
        let water = map.areas.filter { $0.cover == .water }.map { area in
            (bounds: area.bounds, rings: area.rings.map { $0.map { Map3DPoint(Float($0.x), 0, Float($0.z)) } })
        }
        var looked = 0
        for mesh in builder.closeMeshes.values {
            for index in stride(from: 0, to: mesh.vertices.count, by: 20) {
                let point = Map3DPoint(mesh.vertices[index].x, 0, mesh.vertices[index].z)
                looked += 1
                XCTAssertFalse(water.contains { Map3DScene.Builder.within(point, $0.bounds) && Map3DScene.Builder.inside(point, $0.rings) }, "\(point)")
            }
        }
        XCTAssertGreaterThan(looked, 100, "Tamsui's and Bali's parks keep their scenes")
    }
}
