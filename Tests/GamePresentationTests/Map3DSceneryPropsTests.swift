import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 458: the Kenney conifers, bush clumps and tank, their files in
/// the app and their stand-ins in the pack, and where the scene puts them;
/// decision 467: the Meshy post boxes and stop pole.
final class Map3DSceneryPropsTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static let tiles: Result<BaseMapTiles, Error> = Result {
        try BaseMapTiles(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"), options: .alwaysMapped))
    }

    /// Each scenery prop is in `Map3DModelPack.standard` as a decoded
    /// palette-indexed Swift mesh (decision 1084), at its exact size,
    /// triangle count and tinting (leaves tinted; tank, coal bunker, post
    /// boxes and studio bus stop pole opaque).
    func testTheDecodedSceneryMeshesAreInThePack() throws {
        let pack = Map3DModelPack.standard
        let triangles: [Map3DSceneryProp: Int] = [.pineTall: 136, .pine: 88, .pineYoung: 64, .bushes: 120, .bushesLarge: 180, .tank: 332,
                                                     .postBoxes: 352, .busStopPole: 248, .coalBunker: 600]
        for prop in Map3DSceneryProp.allCases {
            let index = try XCTUnwrap(pack.index(of: prop.modelName), prop.rawValue)
            let model = pack.models[index]
            XCTAssertEqual(model.name, prop.modelName)
            XCTAssertEqual(model.vertices.count, (triangles[prop] ?? 0) * 3, prop.rawValue)
            let size = prop.size
            XCTAssertEqual(model.maximum.x - model.minimum.x, size.length, accuracy: 0.001, prop.rawValue)
            XCTAssertEqual(model.maximum.y - model.minimum.y, size.width, accuracy: 0.001, prop.rawValue)
            XCTAssertEqual(model.minimum.z, 0, prop.rawValue)
            XCTAssertEqual(model.maximum.z, size.height, accuracy: 0.001, prop.rawValue)
            let low = model.vertices.map(\.position.z).min() ?? -1, high = model.vertices.map(\.position.z).max() ?? -1
            XCTAssertEqual(low, 0, accuracy: 0.01, prop.rawValue)
            XCTAssertEqual(high, size.height, accuracy: 0.01, prop.rawValue)
            XCTAssertEqual(model.vertices.map(\.position.x).max() ?? 0, size.length / 2, accuracy: 0.01, prop.rawValue)
            XCTAssertEqual(Map3DScene.Builder.sceneryModels[prop], index)
            let tinted = model.vertices.filter { $0.color >> 24 == 0 }.count
            if prop == .tank || prop == .coalBunker || Map3DSceneryProp.streetFurniture.contains(prop) {
                XCTAssertEqual(tinted, 0, prop.rawValue)
            } else {
                // Leaves, and a trunk or nothing else.
                XCTAssertGreaterThan(tinted, model.vertices.count / 2, prop.rawValue)
            }
        }
    }

    /// Decision 2429: in the middle of Taiwan few conifers low down, a growing
    /// share higher up (``Map3DBiomeTreesTests`` has the other latitudes).
    func testConifersGrowHigherUp() {
        XCTAssertEqual(Map3DScene.Builder.coniferShare(atHeight: 0), 0.05, accuracy: 0.0001)
        XCTAssertEqual(Map3DScene.Builder.coniferShare(atHeight: 1160), 0.30, accuracy: 0.0001)
        XCTAssertEqual(Map3DScene.Builder.coniferShare(atHeight: 2610), 0.78, accuracy: 0.0001)
        XCTAssertEqual(Map3DScene.Builder.coniferShare(atHeight: 1000), Map3DBiomeTrees.coniferShare(latitude: 24, elevation: 1000))
    }

    /// The saving quality leaves the bush clumps, post boxes and stop poles
    /// out with the small street furniture; the conifers and tanks stay.
    func testSavingLeavesTheBushesOut() throws {
        let pack = Map3DModelPack.standard
        let left = Map3DProp.modelsLeftOut(.saving)
        for prop in Map3DSceneryProp.allCases {
            let index = try XCTUnwrap(pack.index(of: prop.modelName))
            XCTAssertEqual(left.contains(index), (Map3DSceneryProp.bushClumps + Map3DSceneryProp.streetFurniture).contains(prop), prop.rawValue)
        }
    }

    private static func instances(_ chunk: Map3DScene.Chunk, of props: [Map3DSceneryProp]) -> Int {
        let indices = Set(props.compactMap { Map3DScene.Builder.sceneryModels[$0] })
        return chunk.props.filter { indices.contains($0.model) }.count
    }

    private static func instances(_ scene: Map3DScene, of props: [Map3DSceneryProp]) -> [Map3DInstance] {
        let indices = Set(props.compactMap { Map3DScene.Builder.sceneryModels[$0] })
        return scene.chunks.flatMap(\.props).filter { indices.contains($0.model) }
    }

    /// In the mountains (Alishan, about 2,200 m) the base map's woods hold
    /// conifers, all of them above 400 m; round Taipei Main Station (a few
    /// metres up) there are few (decision 2429: some 7% of a wood's spots,
    /// none before). The same every time.
    func testAMountainSceneHasConifersAndTheCityHasFew() throws {
        let tiles = try Self.tiles.get()
        let mountain = try XCTUnwrap(GeoAnchor(latitudeDegrees: 23.5106, longitudeDegrees: 120.8045))
        let heights = try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
        func world(_ anchor: GeoAnchor) throws -> GameWorld {
            var world = GameWorld.newGame(anchor: anchor)
            try world.mapGround()
            return world
        }
        let high = Map3DScene(world: try world(mountain), baseMap: tiles, heights: heights)
        let conifers = Self.instances(high, of: Map3DSceneryProp.conifers)
        XCTAssertGreaterThan(conifers.count, 50)
        // About 220 at most on a 512 m chunk (decision 458).
        XCTAssertLessThanOrEqual(high.chunks.map { Self.instances($0, of: Map3DSceneryProp.conifers) }.max() ?? 0, 230)
        XCTAssertTrue(conifers.allSatisfy { $0.transform[13] > 400 })
        XCTAssertEqual(Self.instances(Map3DScene(world: try world(mountain), baseMap: tiles, heights: heights), of: Map3DSceneryProp.conifers).map(\.transform),
                       conifers.map(\.transform))

        let taipei = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170))
        let city = Map3DScene(world: try world(taipei), baseMap: tiles, heights: heights)
        let few = Self.instances(city, of: Map3DSceneryProp.conifers).count
        print("DECISION-2429 conifers: Alishan \(conifers.count), Taipei \(few)")
        XCTAssertLessThan(few * 20, conifers.count)
        // A blank map has none of them.
        XCTAssertTrue(Self.instances(Map3DScene(world: GameWorld.newGame()), of: Map3DSceneryProp.conifers + Map3DSceneryProp.bushClumps).isEmpty)
    }

    /// The workshops' and sawtooth halls' yards (a 40 m lot) have one or
    /// two tanks beside the hall, within the yard and clear of the hall
    /// and the office; the warehouses, brick plants and small lots none,
    /// and nothing from afar.
    func testFactoryYardsHaveTanksBesideTheHall() throws {
        let world = GameWorld.newGame()
        let tank = try XCTUnwrap(Map3DScene.Builder.sceneryModels[.tank])
        var yards = 0
        for side: Float in [40, 24] {
            for column in Int32(0)..<32 {
                var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
                builder.target = .near
                builder.addFactory(base: .zero, side: side, seed: (column, 7))
                let tanks = builder.props.values.flatMap { $0 }.filter { $0.model == tank }
                guard !tanks.isEmpty else { continue }
                XCTAssertEqual(side, 40, "lot \(column)")
                XCTAssertLessThanOrEqual(tanks.count, 2)
                yards += 1
                let lot = side - 4
                let buildings = (builder.meshes.values.flatMap(\.vertices) + builder.nearMeshes.values.flatMap(\.vertices)).filter { $0.y > 0.5 }
                for placed in tanks {
                    let box = try XCTUnwrap(placed.bounds(in: .standard))
                    XCTAssertTrue(box.min.x >= -lot / 2 - 0.01 && box.max.x <= lot / 2 + 0.01 && box.min.z >= -lot / 2 - 0.01 && box.max.z <= lot / 2 + 0.01,
                                  "lot \(column): \(box)")
                    XCTAssertFalse(buildings.contains { $0.x > box.min.x + 0.2 && $0.x < box.max.x - 0.2 && $0.z > box.min.z + 0.2 && $0.z < box.max.z - 0.2 },
                                   "lot \(column): a building stands in the tank")
                }
                var far = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
                far.target = .far
                far.addFactory(base: .zero, side: side, seed: (column, 7))
                XCTAssertTrue(far.props.values.flatMap { $0 }.allSatisfy { $0.model != tank })
            }
        }
        XCTAssertGreaterThan(yards, 4)
    }

    /// Decision 767: an old brick plant's yard with room for it (a 34 m or
    /// 40 m lot) has the coal bunker beside the hall, within the yard and clear
    /// of the hall, and no office there, near or far; the other factories
    /// and small lots none, and the bunker only close up.
    /// Decision 767: on a real-world map, few industrial cells try for a
    /// coal bunker, and no two within two cells of each other.
    func testRealYardCoalBunkersStandApart() {
        var picked: [Map3DScene.ChunkKey] = []
        for row in -60..<60 {
            for column in -60..<60 {
                let cell = Map3DScene.ChunkKey(column: column, row: row)
                if Map3DScene.Builder.realCoalBunkerCell(cell) { picked.append(cell) }
            }
        }
        let share = Double(picked.count) / 14_400
        XCTAssertTrue(share > 0.01 && share < 0.05, "share \(share)")
        for (index, a) in picked.enumerated() {
            for b in picked[(index + 1)...] {
                XCTAssertTrue(abs(a.column - b.column) > 2 || abs(a.row - b.row) > 2, "\(a) and \(b)")
            }
        }
    }

    func testOldBrickPlantsHaveTheCoalBunker() throws {
        let world = GameWorld.newGame()
        let bunker = try XCTUnwrap(Map3DScene.Builder.sceneryModels[.coalBunker])
        var yards = 0
        for side: Float in [40, 34, 28] {
            for column in Int32(0)..<48 {
                var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
                builder.target = .near
                builder.addFactory(base: .zero, side: side, seed: (column, 7))
                let placed = builder.props.values.flatMap { $0 }.filter { $0.model == bunker }
                guard let one = placed.first else { continue }
                XCTAssertGreaterThanOrEqual(side, 34, "lot \(column)")
                XCTAssertEqual(placed.count, 1)
                XCTAssertEqual(Int(map3DRandom(column, 7, salt: 1) * 4), 3, "lot \(column): only the old brick plants")
                yards += 1
                // Within the yard's paving (the lot and a metre round it).
                let yard = (side - 4) / 2 + 1
                let box = try XCTUnwrap(one.bounds(in: .standard))
                XCTAssertTrue(box.min.x >= -yard - 0.01 && box.max.x <= yard + 0.01 && box.min.z >= -yard - 0.01 && box.max.z <= yard + 0.01,
                              "lot \(column): \(box)")
                for mesh in [builder.meshes.values.flatMap(\.vertices) + builder.nearMeshes.values.flatMap(\.vertices)] {
                    XCTAssertFalse(mesh.filter { $0.y > 0.5 }.contains { $0.x > box.min.x + 0.2 && $0.x < box.max.x - 0.2 && $0.z > box.min.z + 0.2 && $0.z < box.max.z - 0.2 },
                                   "lot \(column): a building stands in the bunker")
                }
                var far = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
                far.target = .far
                far.addFactory(base: .zero, side: side, seed: (column, 7))
                XCTAssertTrue(far.props.values.flatMap { $0 }.allSatisfy { $0.model != bunker })
                XCTAssertFalse(far.meshes.values.flatMap(\.vertices).filter { $0.y > 0.5 }.contains {
                    $0.x > box.min.x + 0.2 && $0.x < box.max.x - 0.2 && $0.z > box.min.z + 0.2 && $0.z < box.max.z - 0.2
                }, "lot \(column): the far office stands where the bunker is")
            }
        }
        XCTAssertGreaterThan(yards, 2)
    }

    /// The demo's station buildings have bush clumps on their plazas, the
    /// same every time.
    func testTheDemosStationPlazasHaveBushes() {
        let scene = Map3DScene(world: DemoWorld.make(in: .english))
        let bushes = Self.instances(scene, of: Map3DSceneryProp.bushClumps)
        XCTAssertFalse(bushes.isEmpty)
        XCTAssertEqual(Self.instances(Map3DScene(world: DemoWorld.make(in: .english)), of: Map3DSceneryProp.bushClumps).map(\.transform),
                       bushes.map(\.transform))
    }
}
