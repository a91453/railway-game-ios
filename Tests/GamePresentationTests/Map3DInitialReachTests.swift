import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2608: where the camera builds ahead, the first scene is built
/// 2,560 m each way (2,048 on a device of little memory), not 6,000, and keeps
/// only its own chunks; the streaming window builds the rest once it shows.
final class Map3DInitialReachTests: XCTestCase {
    private typealias Key = Map3DStreaming.Key
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    private static let reaches = [(DeviceMemoryTier.ample, 2_560.0, 100), (.roomy, 2_560, 100), (.tight, 2_048, 64)]

    /// The whole island with lines at Taipei (12 km) and Zuoying, as the
    /// high-speed demo's ends, and a focus between two world units in the
    /// middle of Taipei's.
    private func island() throws -> (world: GameWorld, focus: (x: Double, y: Double)) {
        var world = HighSpeedDemo.newWorld(paying: GameWorld.startingBalance, eventSeed: 1)
        let taipei = try Map3DOpenHereTests.point(25.0478, 121.5170, in: world), zuoying = try Map3DOpenHereTests.point(22.6873, 120.3076, in: world)
        world = try Map3DOpenHereTests.line(round: taipei, metres: 12_000, in: world)
        let north = (x: taipei.x + 3_000 * Self.metre, y: taipei.y - 5_000 * Self.metre)
        world = try Map3DOpenHereTests.line(round: north, metres: 500, in: world)
        world = try Map3DOpenHereTests.line(round: zuoying, metres: 2_000, in: world)
        return (world, (x: taipei.x.rounded() + 0.4, y: taipei.y.rounded() - 0.3))
    }

    private func grid(_ frame: (region: WorldRegion, originX: Double, originY: Double), in world: GameWorld) -> Map3DStreaming {
        Map3DStreaming(originX: frame.originX, originY: frame.originY, map: WorldRegion(bounds: world.bounds))
    }

    func testTheReachesAreWholeChunksAndTheOldOneStays() {
        XCTAssertEqual(Map3DScene.reach, 6_000)
        for (tier, reach, _) in Self.reaches {
            XCTAssertEqual(Map3DScene.streamingInitialReach(for: tier), reach)
            XCTAssertEqual(reach.truncatingRemainder(dividingBy: Double(Map3DScene.chunkSize)), 0)
            XCTAssertGreaterThanOrEqual(reach, Double(Map3DScene.detailRadius), "the city in full is all in it")
            XCTAssertGreaterThan(reach, Map3DScene.margin)
        }
    }

    /// Exactly 100 chunks (64), all whole, and those the window counts as the
    /// scene's; without a reach the frame is as it was.
    func testTheFirstSceneIsAHundredWholeChunks() throws {
        let (world, focus) = try island()
        for (tier, reach, count) in Self.reaches {
            XCTAssertEqual(Map3DScene.initialReach(of: world, tier: tier), reach)
            let frame = Map3DScene.frame(world: world, focus: focus, reach: reach)
            XCTAssertEqual(frame.region, Map3DScene.region(world: world, focus: focus, reach: reach), "what the cache is told")
            XCTAssertEqual(frame.region.maxX - frame.region.minX, 2 * reach * Self.metre)
            XCTAssertEqual(frame.region.maxY - frame.region.minY, 2 * reach * Self.metre, "12 km of line and the margin: cut by the reach alone")
            let (kept, built) = Map3DScene.wholeScene(of: frame, in: world)
            XCTAssertEqual(kept.count, count)
            let whole = grid(frame, in: world).keys(within: frame.region)
            XCTAssertEqual(Set(kept.map { Key(column: $0.column, row: $0.row) }), whole)
            XCTAssertEqual(built.maxX - built.minX, 2 * (reach + Map3DScene.initialApron) * Self.metre)
        }
        let old = Map3DScene.frame(world: world, focus: focus), named = Map3DScene.frame(world: world, focus: focus, reach: nil)
        XCTAssertEqual(old.region, named.region)
        XCTAssertEqual(old.region.maxX - old.region.minX, 2 * Map3DScene.reach * Self.metre, accuracy: 1)
        XCTAssertEqual(old.region.minX, max(focus.x - Map3DScene.reach * Self.metre, 0), "not rounded")
    }

    /// The scene holds its focus, and one 1 km off, so it is used again and
    /// built on.
    func testTheSmallerSceneHoldsItsFocus() throws {
        let (world, focus) = try island()
        for (_, reach, _) in Self.reaches {
            let region = Map3DScene.region(world: world, focus: focus, reach: reach)
            XCTAssertTrue(Map3DScene.holds(focus, in: region, world: world))
            XCTAssertTrue(Map3DScene.holds((x: focus.x + 1_000 * Self.metre, y: focus.y - 1_000 * Self.metre), in: region, world: world))
            XCTAssertFalse(Map3DScene.holds((x: focus.x + 2_500 * Self.metre, y: focus.y), in: region, world: world))
        }
    }

    /// At the map's corner the scene stops where the map does, and the strip
    /// narrower than a chunk there is kept.
    func testTheMapsEdgeKeepsItsNarrowChunks() throws {
        let (world, _) = try island()
        let map = WorldRegion(bounds: world.bounds), focus = (x: map.maxX - 700 * Self.metre, y: map.minY + 700 * Self.metre)
        let frame = Map3DScene.frame(world: world, focus: focus, reach: 2_560)
        XCTAssertEqual(frame.region.maxX, map.maxX)
        XCTAssertEqual(frame.region.minY, map.minY)
        XCTAssertTrue(Map3DScene.holds(focus, in: frame.region, world: world))
        let (kept, built) = Map3DScene.wholeScene(of: frame, in: world), grid = grid(frame, in: world)
        for (x, y) in [(map.maxX - 1, focus.y), (focus.x, map.minY + 1), (map.maxX - 1, map.minY + 1)] {
            let key = grid.key(of: Map3DPoint(Float((x - frame.originX) / Self.metre), 0, Float((y - frame.originY) / Self.metre)))
            XCTAssertTrue(kept.contains(.init(column: key.column, row: key.row)), "\(key)")
        }
        XCTAssertLessThanOrEqual(kept.count, 100)
        XCTAssertTrue(built.maxX == map.maxX && built.minY == map.minY, "nothing is built off the map")
    }

    /// A made-up map builds nothing ahead: whole, as it was.
    func testAMadeUpMapIsBuiltWhole() {
        let world = GameWorld.newGame()
        XCTAssertNil(world.geoAnchor)
        for tier in DeviceMemoryTier.allCases { XCTAssertNil(Map3DScene.initialReach(of: world, tier: tier)) }
    }

    /// Opening in 3D starts as close as it did, or as the whole of the smaller
    /// scene in view (decision 645's rule): on a phone 874 points tall 4,608 m
    /// out, not 5,197. Straight down, it sees no chunk past the scene's.
    func testTheOpeningCameraIsAsClose() throws {
        let (world, _) = try island()
        let plan = Map3DPlayableSettings.openingPlan(for: world, camera: nil, station: nil, train: nil)
        for height in [375.0, 667, 874, 1_024, 1_366] {
            let before = Map3DHandoff.openingDistance(of: plan, sceneSpan: Float(2 * Map3DScene.reach), viewportHeight: height)
            for (_, reach, _) in Self.reaches {
                let now = Map3DHandoff.openingDistance(of: plan, sceneSpan: Float(2 * reach), viewportHeight: height)
                XCTAssertEqual(now, min(before, Float(2 * reach) * 0.9), "\(height) points, \(reach) m")
                let camera = Map3DCamera(target: .zero, distance: now, viewport: (Float(height * 0.75), Float(height))), side = Map3DScene.chunkSize
                XCTAssertEqual(camera.tilt, 0)
                let edge = Int(reach) / Int(side)
                for row in -12..<12 {
                    for column in -12..<12 where !(-edge..<edge).contains(row) || !(-edge..<edge).contains(column) {
                        let low = Map3DPoint(Float(column) * side, 0, Float(row) * side)
                        XCTAssertFalse(Map3DCamera.sees(minimum: low, maximum: low + Map3DPoint(side, 0, side), through: camera.viewProjection), "\(column), \(row)")
                    }
                }
            }
        }
    }

    /// The app builds and tells the cache the same reach.
    func testTheAppBuildsToTheReachItTellsTheCache() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DSceneStreaming.swift"), encoding: .utf8)
        XCTAssertTrue(text.contains("let reach = Map3DScene.initialReach(of: world, tier: memoryTier)"))
        XCTAssertEqual(text.components(separatedBy: "Map3DScene.region(world: world, focus: centre, reach: reach)").count, 3)
        XCTAssertFalse(text.contains("Map3DScene.region(world: world, focus: centre)"))
        XCTAssertTrue(text.contains("source.scene(focus: centre, reach: reach, isCancelled:"))
        XCTAssertTrue(text.contains("source.scene(focus: focus, reach: reach, isCancelled:"))
    }

    // MARK: - Built

    /// What a scene round Taichung Station, or on its real ground one at the
    /// foot of Nangang's hills, is built from, as the app does.
    private struct Place {
        let world: GameWorld, at: (x: Double, y: Double)
        let tiles: BaseMapTiles, footprints: FootprintTiles, heights: HeightGrid, landCover: LandCoverGrid, railways: RealRailways

        init(nangang: Bool = false) throws {
            func file(_ name: String) throws -> Data { try Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent(name), options: .alwaysMapped) }
            let place = nangang ? (latitude: 25.0380, longitude: 121.6070) : (latitude: 24.1372, longitude: 120.6869)
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: place.latitude, longitudeDegrees: place.longitude))
            if nangang {
                var start = GameWorld.newGame(anchor: anchor, land: [], water: [])
                try start.mapGround()
                at = try XCTUnwrap(RealWorldFrame(world: start)).worldPosition(latitude: place.latitude, longitude: place.longitude)
                world = start
            } else {
                let start = GameWorld.newGame(anchor: anchor)
                at = try XCTUnwrap(RealWorldFrame(world: start)).worldPosition(latitude: place.latitude, longitude: place.longitude)
                world = try Map3DOpenHereTests.line(round: at, metres: 4_000, in: start)
            }
            tiles = try BaseMapTiles(data: file("BaseMap/taiwan.pmtiles"))
            footprints = try FootprintTiles(data: file("BaseMap/taiwan_buildings.pmtiles"), cities: [])
            heights = try HeightGrid(data: file("RealWorld/taiwan_heights.dat"))
            landCover = try LandCoverGrid(data: file("RealWorld/taiwan_landcover.dat"))
            railways = try XCTUnwrap(Map3DRealTrainsTests.railways)
        }

        func scene(reach: Double) -> Map3DScene {
            Map3DScene(world: world, focus: at, reach: reach, baseMap: tiles, footprints: footprints, heights: heights, landCover: landCover, railways: railways)
        }
    }

    /// Built to two chunks each side: its chunks are its region's and no
    /// more, where one that keeps all has some past its edge; its roads are
    /// kept for the edits after it (decision 2489); its steps tell the
    /// cuttings' faces apart.
    func testTheSceneHasItsOwnChunksAndNoOthers() throws {
        let place = try Place(), reach = 1_024.0
        let scene = place.scene(reach: reach), frame = Map3DScene.frame(world: place.world, focus: place.at, reach: reach)
        func key(_ chunk: Map3DScene.Chunk) -> Key { Key(column: chunk.column, row: chunk.row) }
        let grid = grid(frame, in: place.world), own = grid.keys(within: scene.region)
        XCTAssertEqual(scene.region, frame.region)
        XCTAssertEqual(own.count, 16)
        XCTAssertEqual(Set(scene.chunks.map(key)), own)
        XCTAssertTrue(Map3DSceneRebuild.fits(scene, world: place.world, focus: place.at))
        XCTAssertFalse(scene.streetLifeRoadBatches.isEmpty)
        XCTAssertFalse(scene.streetLife.lanes.isEmpty)
        let steps = scene.steps.map(\.step)
        XCTAssertEqual(steps.filter { $0 == "own roads" }.count, 1, "\(steps)")
        XCTAssertEqual(steps.filter { $0 == "road cut faces" }.count, 1, "\(steps)")

        let all = Map3DScene(world: place.world, snapshot: nil, skyline: nil, frame: frame, baseMap: place.tiles, cityTiles: [], footprints: place.footprints,
                             heights: place.heights, landCover: place.landCover, lineBands: nil, railways: place.railways, temples: nil,
                             detail: Map3DPoint(0, 0, 0), studies: WorldRegion(bounds: place.world.bounds))
        XCTAssertFalse(all.chunks.allSatisfy { own.contains(key($0)) }, "what stands over the edge made chunks of its own")
        XCTAssertGreaterThanOrEqual(scene.streetLife.lanes.count, all.streetLife.lanes.count)
        XCTAssertGreaterThanOrEqual(scene.streetLifeRoadBatches.count, all.streetLifeRoadBatches.count)
    }

    /// The scene's outer chunks are, vertex for vertex, those the window
    /// would build there: so the chunk it builds next to one joins it with no
    /// strip of road cut short or laid twice.
    private func assertTheOuterChunksAreTheWindows(_ edge: [Key], nangang: Bool = false) throws {
        let place = try Place(nangang: nangang), scene = place.scene(reach: 1_024)
        let grid = grid(Map3DScene.frame(world: place.world, focus: place.at, reach: 1_024), in: place.world)
        let apart = Map3DScene.chunks(edge, of: grid, world: place.world, baseMap: place.tiles, footprints: place.footprints, heights: place.heights,
                                      landCover: place.landCover, railways: place.railways, trackCover: scene.trackCover, detail: Map3DPoint(0, 0, 0))
        XCTAssertEqual(apart.count, edge.count)
        for chunk in apart {
            let same = try XCTUnwrap(scene.chunks.first { $0.column == chunk.column && $0.row == chunk.row })
            XCTAssertEqual(Map3DSceneRebuildTests.differences(chunk, same), [], "\(chunk.column), \(chunk.row)")
            XCTAssertTrue(chunk.mesh.vertices == same.mesh.vertices && chunk.mesh.indices == same.mesh.indices, "\(chunk.column), \(chunk.row)")
        }
    }

    func testTheOuterChunksEastAndSouthAreTheWindows() throws {
        try assertTheOuterChunksAreTheWindows((-2...1).map { Key(column: 1, row: $0) } + (-2...0).map { Key(column: $0, row: 1) })
    }

    func testTheOuterChunksWestAndNorthAreTheWindows() throws {
        try assertTheOuterChunksAreTheWindows((-2...1).map { Key(column: -2, row: $0) } + (-1...1).map { Key(column: $0, row: -2) })
    }

    func testTheOuterChunksInTheHillsAreTheWindows() throws {
        try assertTheOuterChunksAreTheWindows((-2...1).map { Key(column: 1, row: $0) } + (-2...0).map { Key(column: $0, row: 1) }, nangang: true)
    }

    /// The buildings read once, for the roads' cuttings 250 m wider, hold
    /// those read for the region alone, in the same order, as far as any is
    /// laid: one whose middle lies in it.
    func testTheBuildingsReadWiderAreTheSameInTheRegion() throws {
        let place = try Place(), frame = try XCTUnwrap(RealWorldFrame(world: place.world)), region = Map3DScene.region(world: place.world, focus: place.at, reach: 512)
        let expand = Map3DRoadBed.reach * Self.metre
        let wide = WorldRegion(minX: region.minX - expand, minY: region.minY - expand, maxX: region.maxX + expand, maxY: region.maxY + expand)
        func laid(_ region: WorldRegion, in box: WorldRegion) -> [String] {
            Map3DFootprints(tiles: place.footprints, frame: frame, region: region).buildings.compactMap { building in
                guard let ring = building.rings.first, ring.count >= 3 else { return nil }
                let x = ring.reduce(0) { $0 + $1.x } / Double(ring.count), y = ring.reduce(0) { $0 + $1.y } / Double(ring.count)
                guard x >= box.minX, x <= box.maxX, y >= box.minY, y <= box.maxY else { return nil }
                return "\(building)"
            }
        }
        let alone = laid(region, in: region)
        XCTAssertGreaterThan(alone.count, 100)
        XCTAssertEqual(laid(wide, in: region), alone)
    }

    /// Chunks the fields' colours pass over are those it would leave as they
    /// are: round Taichung Station, and out on the plain by the sea.
    func testOnlyChunksWithNoFieldsArePassedOver() throws {
        let place = try Place(), frame = try XCTUnwrap(RealWorldFrame(world: place.world)), half = 768 * Self.metre
        var passed = 0, looked = 0
        for (latitude, longitude) in [(24.1372, 120.6869), (24.05, 120.52)] {
            let spot = frame.worldPosition(latitude: latitude, longitude: longitude), at = (x: spot.x.rounded(), y: spot.y.rounded())
            let region = WorldRegion(minX: at.x - half, minY: at.y - half, maxX: at.x + half, maxY: at.y + half)
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: place.world, heights: place.heights)
            builder.readLandCover(place.landCover, frame: frame)
            XCTAssertFalse(builder.state.land.landCover.isEmpty)
            builder.trackCover = Map3DTrackCover(place.world.railwaySnapshot(), builder: &builder)
            let map = Map3DBaseMap(tiles: place.tiles, frame: frame, region: region, originX: at.x, originY: at.y)
            builder.state.roadBed = builder.roadBed(of: map)
            builder.addGround(water: false)
            _ = builder.addBaseMap(map)
            for (key, mesh) in builder.meshes {
                guard !builder.mayHaveFields(mesh) else { looked += 1; continue }
                passed += 1
                var coloured = mesh
                Map3DFieldSeason.restyle(&coloured, region: .taiwan, halfMonth: .init(world: place.world), originX: at.x, originY: at.y, frame: frame,
                                         shouldSkip: { vertex, _, _ in builder.isNonFarmlandGrass(vertex) })
                XCTAssertEqual(coloured.vertices, mesh.vertices, "\(key)")
            }
        }
        print("[2608] fields: \(passed) chunks passed over, \(looked) looked at")
        XCTAssertGreaterThan(passed, 0)
        XCTAssertGreaterThan(looked, 0)
    }
}
