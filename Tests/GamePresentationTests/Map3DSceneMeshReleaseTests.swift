import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1863: a scene lets go of its chunks' meshes once the view has
/// them on the GPU (``Map3DScene/setMeshesAside()``,
/// ``Map3DScene/letGoOfMeshesOnTheGPU()``), and what is asked of the scene
/// afterwards is answered as before. A chunk built again from such a scene:
/// `Map3DSceneRebuildTests`.
final class Map3DSceneMeshReleaseTests: XCTestCase {
    private typealias Key = Map3DStreaming.Key
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let baseMap = root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")

    private static func tiles() throws -> BaseMapTiles {
        try BaseMapTiles(data: Data(contentsOf: baseMap.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
    }

    private static func footprints() throws -> FootprintTiles {
        try FootprintTiles(data: Data(contentsOf: baseMap.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
    }

    /// `scene` as the app keeps it once a view draws it.
    private func drawn(_ scene: Map3DScene) -> Map3DScene {
        var scene = scene
        scene.setMeshesAside()
        scene.letGoOfMeshesOnTheGPU()
        return scene
    }

    // MARK: - Letting go

    /// Set aside, the meshes are all there for the GPU, once, whichever
    /// copy of the scene is asked; let go in one copy, gone in all.
    func testTheMeshesWaitInOnePlaceAndGoInEveryCopy() throws {
        let whole = Map3DScene(world: GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 100_000_000, costs: testCosts)))
        XCTAssertFalse(whole.chunks.isEmpty)
        XCTAssertFalse(whole.hasMeshesAside)
        // A scene that keeps its meshes hands them over as they are, and
        // lets go of nothing.
        whole.letGoOfMeshesOnTheGPU()
        XCTAssertEqual(whole.chunksWithMeshes().map(\.mesh.vertices), whole.chunks.map(\.mesh.vertices))
        XCTAssertTrue(whole.chunksWithoutMeshes().isEmpty)

        var scene = whole
        scene.setMeshesAside()
        let copy = scene
        XCTAssertTrue(copy.hasMeshesAside)
        XCTAssertTrue(copy.chunks.allSatisfy(\.hasLetGo))
        XCTAssertTrue(copy.chunksWithoutMeshes().isEmpty)
        let waiting = copy.chunksWithMeshes()
        XCTAssertEqual(waiting.map { Key(column: $0.column, row: $0.row) }, whole.chunks.map { Key(column: $0.column, row: $0.row) })
        for (chunk, same) in zip(waiting, whole.chunks) { XCTAssertEqual(Map3DSceneRebuildTests.differences(chunk, same), []) }
        let one = Key(column: whole.chunks[0].column, row: whole.chunks[0].row)
        XCTAssertEqual(copy.chunksWithMeshes(at: [one]).count, 1)

        scene.letGoOfMeshesOnTheGPU()
        XCTAssertTrue(copy.chunksWithMeshes().isEmpty)
        XCTAssertEqual(copy.chunksWithoutMeshes(), Set(whole.chunks.map { Key(column: $0.column, row: $0.row) }))
        XCTAssertEqual(copy.chunksWithoutMeshes(at: [one]), [one])
        // What is read after stays: the count for the build log, the box,
        // the tops, the small things and the far boxes.
        XCTAssertEqual(copy.triangleCount, whole.triangleCount)
        for (chunk, same) in zip(copy.chunks, whole.chunks) {
            XCTAssertEqual(chunk.minimum, same.minimum)
            XCTAssertEqual(chunk.maximum, same.maximum)
            XCTAssertEqual(chunk.cityTops, same.cityTops)
            XCTAssertEqual(chunk.farBoxes, same.farBoxes)
            XCTAssertEqual(chunk.props.map(\.floats), same.props.map(\.floats))
            XCTAssertEqual(chunk.signs, same.signs)
            XCTAssertEqual(chunk.coarse, same.coarse)
        }
    }

    /// Which 8 m squares hold water, for a face over a chunk's edge and
    /// west and north of the scene's middle.
    func testTheWaterSquaresReachOverTheChunksEdges() {
        var water = Map3DScene.WaterSquares()
        let face = Map3DScene.DrawnWater.Outline(ax: -20, az: -4, bx: 530, bz: -4, cx: 530, cz: 3)
        XCTAssertFalse(water.touches(face))
        water.add(face)
        func at(_ x: Float, _ z: Float) -> Bool {
            water.touches(Map3DScene.DrawnWater.Outline(ax: x, az: z, bx: x + 1, bz: z, cx: x, cz: z + 1))
        }
        for x: Float in [-23, -9, 1, 255, 505, 513, 533] {
            XCTAssertTrue(at(x, -7), "\(x)")
            XCTAssertTrue(at(x, 1), "\(x)")
            XCTAssertFalse(at(x, -10), "\(x)")
            XCTAssertFalse(at(x, 9), "\(x)")
        }
        XCTAssertFalse(at(-26, 1))
        XCTAssertFalse(at(537, 1))
    }

    // MARK: - The ferries and the coach stops

    /// The real ferry from Gushan to Cijin, among the city's real
    /// buildings (one stands on the water drawn), is laid the same from
    /// the scene with its meshes and from the one that let go of them,
    /// and every place asked round its piers answers the same.
    func testTheFerriesAreLaidTheSameOnceTheMeshesAreGone() throws {
        let water = try WaterGrid(data: Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
        let world = ScreenshotScene.gushanFerry.make(in: .traditionalChinese, water: water)
        let route = try XCTUnwrap(world.ferryRoutes.first)
        let scene = Map3DScene(world: world, focus: (Double(route.piers[0].middle.x), Double(route.piers[0].middle.y)), baseMap: try Self.tiles(),
                               cityTiles: CityTileArea.areas(in: Self.baseMap.appendingPathComponent("city")), footprints: try Self.footprints())
        let after = drawn(scene)
        let laid = Map3DFerries(world: world, scene: scene), same = Map3DFerries(world: world, scene: after)
        XCTAssertFalse(laid.lines.isEmpty)
        XCTAssertEqual(laid.lines.map { "\($0.piers) \($0.bends)" }, same.lines.map { "\($0.piers) \($0.bends)" })
        var wet = 0, built = 0
        for pier in try XCTUnwrap(laid.lines.first).piers {
            let before = scene.drawnWater(round: pier.origin, radius: 200), now = after.drawnWater(round: pier.origin, radius: 200)
            for x in stride(from: pier.origin.x - 200, through: pier.origin.x + 200, by: 3) {
                for z in stride(from: pier.origin.z - 200, through: pier.origin.z + 200, by: 3) {
                    let isWater = before.isWater(x: x, z: z), isBuilt = before.isBuilt(x: x, z: z)
                    if isWater { wet += 1 }
                    if isBuilt { built += 1 }
                    if now.isWater(x: x, z: z) != isWater || now.isBuilt(x: x, z: z) != isBuilt { return XCTFail("(\(x), \(z)) answers otherwise") }
                }
            }
        }
        XCTAssertGreaterThan(wet, 1_000)
        XCTAssertGreaterThan(built, 100)
    }

    /// Taipei's coach stops among its real buildings stand where they
    /// stood, facing the same way.
    func testTheCoachStopsStandTheSameOnceTheMeshesAreGone() throws {
        var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.047882, longitudeDegrees: 121.517219)))
        world = CoachCatalog.withCoachStops(world, network: try CoachNetwork(data: RealWorldDataLoadTests.file("coach_network", "json")))
        let scene = Map3DScene(world: world, baseMap: try Self.tiles(), footprints: try Self.footprints())
        let before = Map3DCoaches(world: world, scene: scene, coaches: nil).stops
        let after = Map3DCoaches(world: world, scene: drawn(scene), coaches: nil).stops
        XCTAssertFalse(before.isEmpty)
        XCTAssertEqual(before.map { "\($0)" }, after.map { "\($0)" })
    }

    // MARK: - On a device of little memory

    /// The first scene on a 4 GB phone is not put on the GPU whole beside
    /// its meshes: it goes a few chunks at a time, the nearest to what the
    /// camera looks at first, only the queue holding what is left.
    func testTheFirstSceneOnAFourGigabytePhoneGoesAFewChunksAtATime() throws {
        XCTAssertFalse(Map3DWeeklyRebuild.uploadsAhead(chunks: 600, replacing: false, tier: .tight, pressure: .normal))
        XCTAssertTrue(Map3DWeeklyRebuild.uploadsAhead(chunks: 600, replacing: false, tier: .roomy, pressure: .normal))
        XCTAssertTrue(Map3DWeeklyRebuild.uploadsAhead(chunks: 600, replacing: false, tier: .ample, pressure: .normal))
        XCTAssertTrue(Map3DWeeklyRebuild.letsGoOfMeshes(tier: .tight, meshBytes: 0))
        XCTAssertTrue(Map3DWeeklyRebuild.letsGoOfMeshes(tier: .roomy, meshBytes: 0))

        let keys = [Key(column: 3, row: 0), Key(column: -1, row: -1), Key(column: 0, row: 0), Key(column: 1, row: 0)]
        XCTAssertEqual(Map3DWeeklyRebuild.nearestFirst(keys, to: Map3DPoint(200, 0, 100)), [2, 1, 3, 0])
        XCTAssertEqual(Map3DWeeklyRebuild.nearestFirst(keys, to: Map3DPoint(1_700, 0, 100)).first, 0)

        // As the view takes it: the queue has every chunk, the scene none.
        var scene = Map3DScene(world: GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 100_000_000, costs: testCosts)))
        let count = scene.chunks.count
        scene.setMeshesAside()
        var queue = scene.chunksWithMeshes()
        scene.letGoOfMeshesOnTheGPU()
        XCTAssertEqual(queue.count, count)
        XCTAssertTrue(scene.chunksWithMeshes().isEmpty)
        var placed = 0, batches = 0
        while !queue.isEmpty {
            let batch = Array(queue.prefix(Map3DWeeklyRebuild.stagedBatch))
            queue.removeFirst(batch.count)
            XCTAssertLessThanOrEqual(batch.count, Map3DWeeklyRebuild.stagedBatch)
            placed += batch.count
            batches += 1
        }
        XCTAssertEqual(placed, count)
        XCTAssertGreaterThan(batches, 1)
    }

    /// Decision 2454: an iPad of 8 GB keeps a small scene's meshes, so the
    /// 3D map opens again at once, but not a real city's (Kyushu's have 760
    /// to 1,370 MB), and what they weigh is counted as they are held.
    func testAnIPadOfEightGigabytesLetsGoOfARealCitysMeshes() {
        XCTAssertFalse(Map3DWeeklyRebuild.letsGoOfMeshes(tier: .ample, meshBytes: 0))
        XCTAssertFalse(Map3DWeeklyRebuild.letsGoOfMeshes(tier: .ample, meshBytes: Map3DWeeklyRebuild.mostMeshBytesKept))
        XCTAssertTrue(Map3DWeeklyRebuild.letsGoOfMeshes(tier: .ample, meshBytes: 764 << 20))

        let whole = Map3DScene(world: GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 100_000_000, costs: testCosts)))
        let ground = whole.chunks.reduce(0) { $0 + $1.mesh.vertices.count * MemoryLayout<Map3DVertex>.stride + $1.mesh.indices.count * 4 }
        XCTAssertGreaterThan(ground, 0)
        XCTAssertGreaterThanOrEqual(whole.meshBytes, ground)
        XCTAssertEqual(drawn(whole).meshBytes, 0)
    }

    /// The app's side (Metal is not built on Linux, so read as text): the
    /// meshes are set aside where a scene is built, let go where the view
    /// takes them, and a view that finds none has them built again.
    func testTheAppLetsGoWhereTheViewTakesThem() throws {
        func source(_ name: String) throws -> String {
            try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/Map3D/\(name)"), encoding: .utf8)
        }
        let streaming = try source("Map3DSceneStreaming.swift"), view = try source("Map3DMetalView.swift")
        XCTAssertEqual(streaming.components(separatedBy: "if letsGoOfMeshes { scene.setMeshesAside() }").count - 1, 2, "built whole and in part")
        XCTAssertTrue(streaming.contains("if taken != nil { scene.letGoOfMeshesOnTheGPU() }"))
        XCTAssertTrue(streaming.contains("if base == nil, buildingDone, isSpent { drop() }"))
        XCTAssertTrue(streaming.contains("window?.letGo(withoutMeshes)"))
        XCTAssertTrue(view.contains("if ready == nil, scene.hasMeshesAside {\n            showStaged(scene, keeping: kept)"))
        let staged = try XCTUnwrap(view.range(of: "func showStaged(")), queued = try XCTUnwrap(view.range(of: "stage(wanted)"))
        XCTAssertTrue(view[staged.upperBound..<queued.lowerBound].contains("scene.letGoOfMeshesOnTheGPU()"))
        // Nothing in the app reads a scene's meshes past the hand-over but
        // a scene that keeps them.
        XCTAssertEqual(view.components(separatedBy: "scene.chunks.filter").count - 1, 1)
        XCTAssertFalse(streaming.contains("scene.chunks.filter"))
        // Decision 2454: chunks queued have their buffers made off the main
        // thread, and what changed since the scene shown is worked out there.
        let queue = try XCTUnwrap(view.range(of: "private func stage(_ built")), sorted = try XCTUnwrap(view.range(of: "private func stageNearestFirst()"))
        XCTAssertTrue(view[queue.upperBound..<sorted.lowerBound].contains("await Task.detached(priority: .userInitiated)"))
        XCTAssertTrue(view[queue.upperBound..<sorted.lowerBound].contains("maker.make(consuming: &chunks)"))
        XCTAssertTrue(streaming.contains("Map3DSceneRebuild.streamedKeys(round: points, of: scene, in: world)"))
        // And one whole scene is built at a time.
        XCTAssertTrue(streaming.contains("if let superseded { _ = await superseded.value }"))
    }
}
