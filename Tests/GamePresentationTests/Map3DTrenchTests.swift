import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 375 (the owner's iPhone 17 Pro, 84.1, the high-speed demo at
/// 10× from the cab): the ground, the base map's land and its roads lay
/// over track that runs below the drawn ground (a cutting, and surface
/// track a little under the 64 m triangles), so the cab saw a road and a
/// white plane running into the hills instead of the rails. The track's
/// trench is cut out of them now, its slopes drawn down to the bed.
final class Map3DTrenchTests: XCTestCase {
    /// A world 1,024 m square whose ground stands 20 m high: track from
    /// 64 m to 960 m along y = 512 m, falling from the ground to 8 m under
    /// it at 448 m, level to 576 m and back up (a cutting between).
    private func cuttingWorld() throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        let nodes = try [(64, 20), (448, 12), (576, 12), (960, 20)].map { x, z in
            try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: Self.lineY, z: Int64(z) * 64))
        }
        for (a, b) in zip(nodes, nodes.dropFirst()) { try world.buildTrackEdge(from: a, to: b, structure: .automatic) }
        XCTAssertTrue(world.network.edges.contains { $0.sectionSpans.contains { $0.kind == .cutting } })
        return world
    }

    private static let lineY: Int64 = 32_768

    private func cuttingBuilder(at place: (Double, Double)?) throws -> Map3DScene.Builder {
        var world = try cuttingWorld()
        if let (latitude, longitude) = place {
            world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        }
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(world.railwaySnapshot(), builder: &builder)
        return builder
    }

    /// Decision 1429: compare the very same cutting, with and without an
    /// urban anchor. A road or bore built with the old initializer stays sloped.
    func testOnlyUrbanRailCuttingsLoseTheGrassSlopes() throws {
        let plain = Map3DTrenches.Section(rail: Map3DPoint(0, 0, 0), across: Map3DPoint(0, 0, 1), floor: (3, 3), rim: (6, 6))
        XCTAssertEqual(plain.profile, .sloped)
        // Decision 2422: Taichung's high-speed station, Shin-Tosu and Moji
        // lie outside the circles; Taichung and Fukuoka Airport within.
        let sloped: [(Double, Double)?] = [nil, (24.1121, 120.6158), (66.4980, 25.7053), (33.3705, 130.4909), (33.9046, 130.9330),
                                          (34.8913, 135.6792), (22.46, 114.25)]
        for place in sloped {
            let cut = try cuttingBuilder(at: place).trackCover.trenches
            let deep = try XCTUnwrap(cut.runs.joined().first { abs($0.rail.x - 512) < 64 })
            XCTAssertEqual(deep.profile, .sloped)
            XCTAssertEqual(deep.rim.minus, 2.9 + 20 - deep.floorHeight, accuracy: 0.001)
            XCTAssertEqual(deep.rim.plus, 10.7, accuracy: 0.001)
            XCTAssertNotNil(cut.piece(at: .init(x: 512, z: 520)))
        }
        for place in [(22.30, 114.17), (34.70, 135.50), (34.99, 135.76), (34.69, 135.19), (24.1372, 120.6869), (33.5973, 130.4481)] {
            let cut = try cuttingBuilder(at: place).trackCover.trenches
            let deep = try XCTUnwrap(cut.runs.joined().first { abs($0.rail.x - 512) < 64 })
            XCTAssertEqual(deep.profile, .walled)
            XCTAssertEqual(deep.floor.minus, 2.9, accuracy: 0.001)
            XCTAssertEqual(deep.rim.minus, 3.3, accuracy: 0.001)
            XCTAssertEqual(deep.rim.plus, 3.3, accuracy: 0.001)
            XCTAssertNotNil(cut.piece(at: .init(x: 512, z: 515.2)))
            XCTAssertNil(cut.piece(at: .init(x: 512, z: 515.4)))
        }
    }

    /// Decision 2422: the eleven circles, to the last digit (the values a
    /// port to another platform has to hold too).
    func testUrbanCoresHoldTheirPlacesAndRadii() {
        let held: [(streets: Map3DStreetRegion, places: [(Double, Double, Float)])] = [
            (.hongKong, [(22.3037, 114.1650, 8_000)]),
            (.japan, [(34.7027, 135.4970, 8_000), (34.9858, 135.7587, 8_000), (34.6946, 135.1953, 8_000),
                      (33.5895973, 130.4203736, 8_000), (33.8869182, 130.8832203, 3_000)]),
            (.taiwan, [(25.0478, 121.5170, 7_000), (25.0143, 121.4637, 2_500), (25.0550, 121.6346, 800),
                       (24.13732601, 120.68671829, 4_000), (22.639446, 120.302565, 7_000)]),
            (.finland, []),
        ]
        for (streets, places) in held {
            let now = Map3DTrackCover.urbanPlaces(streets)
            XCTAssertEqual(now.count, places.count, "\(streets)")
            for (a, b) in zip(now, places) { XCTAssertTrue(a == b, "\(streets): \(a), not \(b)") }
        }
    }

    /// Whether the middle of the cutting is walled with the map's middle at
    /// `place`.
    private func isWalled(at place: (Double, Double)) throws -> Bool {
        let cut = try cuttingBuilder(at: place).trackCover.trenches
        return try XCTUnwrap(cut.runs.joined().first { abs($0.rail.x - 512) < 64 }).profile == .walled
    }

    /// Decision 2422: the tunnel mouths west of Banqiao, outside Taipei's
    /// own circle, and the two between Nangang and Xizhi.
    func testTheWesternAndEasternTaipeiPortalsAreWalled() throws {
        for place in [(25.00382, 121.45269), (25.05449, 121.63313), (25.05542, 121.63597)] {
            XCTAssertTrue(try isWalled(at: place), "\(place)")
        }
    }

    /// Decision 2422: the Sanyo Shinkansen's first tunnel mouth in the hills
    /// east of Hakata, some 8.7 km out, keeps its banks.
    func testMountainPortalsStayGrass() throws {
        XCTAssertFalse(try isWalled(at: (33.649407, 130.481784)))
    }

    /// Decision 2422: a tram's track in the street grows no walls in a city
    /// (Kaohsiung's circular light rail), where a railway beside it does.
    func testStreetTracksGrowNoWalls() throws {
        var builder = try cuttingBuilder(at: (22.639446, 120.302565))
        let line = [Map3DPoint(480, 20, 512), Map3DPoint(544, 20, 512)]
        for embedded in [false, true] {
            let cut = Map3DTrackCover.trenches([(line, [0...1], (false, false), [(false, false), (false, false)], embedded)], builder: &builder)
            XCTAssertTrue(cut.runs[0].allSatisfy { $0.profile == (embedded ? .sloped : .walled) }, "embedded: \(embedded)")
        }
    }

    /// Decision 2422: what a wall leaves of a street along the cutting that
    /// a bank took: 0.4 m of coping out from the floor in place of the
    /// whole depth, on both sides.
    func testWalledCutsTakeLessStreet() throws {
        for depth: Float in [2, 4, 7.8] {
            func taken(at place: (Double, Double)?) throws -> Double {
                var builder = try cuttingBuilder(at: place)
                let rail = 20 - depth + Map3DTrenches.floorDrop + Map3DScene.Builder.bedDrop
                let line = [Map3DPoint(480, rail, 512), Map3DPoint(544, rail, 512)]
                builder.trackCover.trenches = Map3DTrackCover.trenches(
                    [(line, [0...1], (false, false), [(false, false), (false, false)], false)], builder: &builder)
                // 40 m of street, wider than the widest cut.
                let street: [Map3DBaseMap.Point] = [.init(x: 492, z: 498), .init(x: 532, z: 498), .init(x: 532, z: 526), .init(x: 492, z: 526)]
                let left = try XCTUnwrap(builder.outsideTrenches(street)).reduce(0) { $0 + abs(Map3DScene.Builder.area($1)) }
                return (abs(Map3DScene.Builder.area(street)) - left) / 40
            }
            let bank = try taken(at: nil), wall = try taken(at: (25.0478, 121.5170))
            XCTAssertLessThan(wall, bank)
            XCTAssertEqual(wall, 6.6, accuracy: 6.6 * 0.05, "\(depth) m deep")
            let given = 2 * Double(depth - Map3DTrenches.wallThickness)
            XCTAssertEqual(bank - wall, given, accuracy: given * 0.05, "\(depth) m deep")
        }
    }

    /// The edge of a circle falls within this one level stretch: Hong Kong's,
    /// 8 km, and (decision 2422) the smallest, 800 m between Nangang and
    /// Xizhi. The cut follows each sample, even with the same map anchor.
    func testOneCuttingCanLeaveTheCity() throws {
        for place in [(22.3037, 114.2427), (25.0550, 121.6425)] { try leavesTheCity(at: place) }
    }

    private func leavesTheCity(at place: (Double, Double)) throws {
        var builder = try cuttingBuilder(at: place)
        let cut = builder.trackCover.trenches
        let run = try XCTUnwrap(cut.runs.first { sections in
            sections.first?.profile == .walled && sections.last?.profile == .sloped
        })
        let index = try XCTUnwrap(run.firstIndex { $0.profile == .sloped })
        let a = run[index - 1], b = run[index]
        XCTAssertLessThan(a.rim.plus, b.rim.plus)
        builder.addTrenches()
        let vertices = builder.meshes.values.flatMap(\.vertices)
        // The concrete meets the grass at the same rim, with no step.
        let rim = b.edge(1, b.rim.plus)
        let seam = vertices.filter { abs($0.x - rim.x) < 0.001 && abs($0.z - rim.z) < 0.001 && abs($0.y - 20) < 0.001 }
        XCTAssertTrue(seam.contains { $0.color == Map3DElevatedLook.roadBridge.colour })
        XCTAssertTrue(seam.contains { $0.color == Map3DPalette.embankment })
    }

    func testConcreteFacesStandOverBothFeetWithCopingOutToTheGround() throws {
        var builder = try cuttingBuilder(at: (22.30, 114.17))
        builder.addGround()
        builder.addTrenches()
        let meshes = Array(builder.meshes.values)
        let look = Map3DElevatedLook.roadBridge
        let walls = meshes.flatMap(\.vertices).filter {
            $0.color == look.colour && $0.layer == look.paint.layer && abs($0.x - 512) < 50 && abs($0.ny) < 0.001
        }
        for side: Float in [-1, 1] {
            let face = walls.filter { $0.nz * side < -0.999 }
            XCTAssertEqual(try XCTUnwrap(face.map(\.y).min()), 12.2, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(face.map(\.y).max()), 20, accuracy: 0.001)
            XCTAssertTrue(face.allSatisfy { abs($0.z - (512 + side * 2.9)) < 0.001 })
            let cap = Self.heights(over: 510, 512 + side * 3.1, in: meshes, colours: [look.colour])
            XCTAssertTrue(cap.contains { abs($0 - 20) < 0.001 })
            XCTAssertTrue(Self.heights(over: 510, 512 + side * 2, in: meshes, colours: [Map3DPalette.ground]).isEmpty)
            XCTAssertFalse(Self.heights(over: 510, 512 + side * 4, in: meshes, colours: [Map3DPalette.ground]).isEmpty)
        }
    }

    func testWallsStayOutsidePlatformsAndSharedFloors() throws {
        var builder = try cuttingBuilder(at: (34.70, 135.50))
        let line = [Map3DPoint(480, 13, 512), Map3DPoint(544, 13, 512)]
        for gap: Float in [15, 15.1] {
            let other = line.map { $0 + Map3DPoint(0, 0, gap) }
            let cut = Map3DTrackCover.trenches([
                (line, [0...1], (false, false), [(true, false), (true, false)], false),
                (other, [0...1], (false, false), [(false, false), (false, false)], false),
            ], builder: &builder)
            let first = cut.runs[0][0], second = cut.runs[1][0]
            XCTAssertEqual(first.profile, .walled)
            XCTAssertEqual(first.floor.minus, 5.4, accuracy: 0.001)
            XCTAssertEqual(first.rim.minus, 5.8, accuracy: 0.001)
            XCTAssertEqual(first.shared.plus, gap == 15)
            XCTAssertEqual(second.shared.minus, gap == 15)
            XCTAssertEqual(first.floor.plus, gap == 15 ? 7.5 : 2.9, accuracy: 0.001)
            guard gap == 15 else { continue }
            XCTAssertEqual(first.rim.plus, 8, accuracy: 0.001)
            XCTAssertNotNil(cut.piece(at: .init(x: 512, z: 519.5)))
            builder.trackCover.trenches = cut
            builder.addTrenches()
            let concrete = builder.meshes.values.flatMap(\.vertices).filter { $0.color == Map3DElevatedLook.roadBridge.colour }
            XCTAssertTrue(concrete.contains { abs($0.z - 506.6) < 0.001 })
            XCTAssertFalse(concrete.contains { $0.z > 512 && $0.z < 527 })
        }
    }

    func testRoadStillBridgesAtSixAndAHalfMetresOverTheBed() throws {
        var builder = try cuttingBuilder(at: (22.30, 114.17))
        for depth: Float in [6.49, 6.5, 6.51] {
            let rail = 20 - depth + Map3DScene.Builder.bedDrop
            let line = [Map3DPoint(480, rail, 512), Map3DPoint(544, rail, 512)]
            let cut = Map3DTrackCover.trenches([(line, [0...1], (false, false), [(false, false), (false, false)], false)], builder: &builder)
            XCTAssertEqual(cut.runs[0][0].profile, .walled)
            builder.trackCover.trenches = cut
            let point = Map3DBaseMap.Point(x: 512, z: 512)
            XCTAssertEqual(builder.bridgesTrench(at: point, along: (0, 1)), depth >= 6.5)
            XCTAssertFalse(builder.bridgesTrench(at: point, along: (1, 0)))
        }
    }

    func testWalledChunksBuiltApartMatchTheWholeScene() throws {
        var world = try cuttingWorld()
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: 34.66, longitudeDegrees: 135.53)))
        let scene = Map3DScene(world: world)
        let grid = Map3DStreaming(scene: scene, map: WorldRegion(bounds: world.bounds))
        for column in [-1, 0] {
            let key = Map3DStreaming.Key(column: column, row: 0)
            let whole = try XCTUnwrap(scene.chunks.first { $0.column == column && $0.row == 0 })
            // The finished scene restyles colours but keeps the concrete layer.
            XCTAssertTrue(whole.mesh.vertices.contains {
                $0.layer == Map3DElevatedLook.roadBridge.paint.layer && abs($0.nz) > 0.999 && abs(abs($0.z) - 2.9) < 0.001
            })
            let apart = try XCTUnwrap(Map3DScene.chunks([key], of: grid, world: world).first)
            XCTAssertEqual(apart.mesh.indices, whole.mesh.indices)
            let identical = apart.mesh.vertices.withUnsafeBytes { bytes in
                whole.mesh.vertices.withUnsafeBytes { bytes.elementsEqual($0) }
            }
            XCTAssertTrue(identical, "vertex bytes in \(key)")
            XCTAssertEqual(apart.baseIndexCount, whole.baseIndexCount)
        }
    }

    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The rails' height at `x` metres along the cutting world's track.
    private func railHeight(atMetre x: Float) -> Float {
        let z: Float = x <= 448 ? 20 - 8 * (x - 64) / 384 : x <= 576 ? 12 : 12 + 8 * (x - 576) / 384
        return z + Map3DScene.railLift
    }

    /// The colours of the ground and of what lies on it: the land, its
    /// cover, the roads and their paint.
    static let groundColours: Set<UInt32> = {
        var colours: Set<UInt32> = [Map3DPalette.ground, Map3DPalette.water, Map3DPalette.sidewalk, Map3DPalette.centreLine]
        for cover in Map3DBaseMap.Cover.allCases { colours.insert(Map3DPalette.cover(cover)) }
        for road in Map3DBaseMap.RoadKind.allCases { colours.insert(Map3DPalette.road(road)) }
        return colours
    }()

    /// Every triangle of `meshes` that `colours` paints and that lies over
    /// scene point (`x`, `z`), with its height there.
    static func heights(over x: Float, _ z: Float, in meshes: [Map3DMesh], colours: Set<UInt32>) -> [Float] {
        heights(over: x, z, in: meshes.flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { index in (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] } }
        }, colours: colours)
    }

    /// The same, of `triangles` given by their corners.
    static func heights(over x: Float, _ z: Float, in triangles: [[Map3DVertex]], colours: Set<UInt32>) -> [Float] {
        var found: [Float] = []
        for triangle in triangles {
            let a = triangle[0], b = triangle[1], c = triangle[2]
            guard colours.contains(a.color) else { continue }
            let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
            guard abs(d) > 1e-6 else { continue }
            let l1 = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
            let l2 = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
            let l3 = 1 - l1 - l2
            guard l1 >= -1e-4, l2 >= -1e-4, l3 >= -1e-4 else { continue }
            found.append(l1 * a.y + l2 * b.y + l3 * c.y)
        }
        return found
    }

    /// The owner's report: no ground over the bed of track below the
    /// ground, where the cab looks.
    func testNoGroundLiesOverTheTrackInACutting() throws {
        let world = try cuttingWorld()
        let scene = Map3DScene(world: world)
        let meshes = scene.chunks.map(\.mesh)
        let lineZ = scene.point(worldX: 0, worldY: Double(Self.lineY), height: 0).z
        var covered: [(Float, Float)] = []
        for metre in stride(from: Float(100), through: 920, by: 8) {
            let x = scene.point(worldX: Double(metre) * 64, worldY: 0, height: 0).x
            let bed = railHeight(atMetre: metre) - Map3DScene.Builder.bedDrop
            for across: Float in [-1.5, 0, 1.5] {
                if let over = Self.heights(over: x, lineZ + across, in: meshes, colours: Self.groundColours).first(where: { $0 > bed + 0.05 }) {
                    covered.append((metre, over))
                }
            }
        }
        XCTAssertTrue(covered.isEmpty, "\(covered.count) points of ground over the bed, first \(covered.prefix(3))")
        // The trench's slopes, from its floor up to the ground on both
        // sides, at the deepest: 7.8 m deep, so 2.9 + 7.8 m out.
        let x = scene.point(worldX: 512 * 64, worldY: 0, height: 0).x
        let banks = scene.chunks.flatMap(\.mesh.vertices).filter { $0.color == Map3DPalette.embankment && abs($0.x - x) < 24 }
        for side: Float in [-1, 1] {
            XCTAssertTrue(banks.contains { abs($0.z - (lineZ + side * 10.7)) < 0.6 && abs($0.y - 20) < 0.05 }, "its rim, side \(side)")
        }
        // The cab follows the rails, not the ground over them.
        let rail = Map3DPoint(x, railHeight(atMetre: 512), lineZ)
        let ground = try XCTUnwrap(scene.trackCover.ground(at: rail))
        XCTAssertLessThanOrEqual(ground.height, rail.y - Map3DScene.Builder.bedDrop + 0.01)
        XCTAssertFalse(ground.inTunnel)
    }

    /// A road along the track gives way to the trench; one across it,
    /// clear of a train, stays as a bridge over it.
    func testARoadGivesWayToTheTrenchOrBridgesIt() throws {
        let world = try cuttingWorld()
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)
        let along = Map3DBaseMap.Road(kind: .primary, isRamp: false, points: [.init(x: 80, z: 512), .init(x: 940, z: 512)], bounds: bounds)
        let across = Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: [.init(x: 512, z: 400), .init(x: 512, z: 624)], bounds: bounds)
        var taken = Set<Map3DScene.ChunkKey>()
        builder.addRoads([along, across], taking: &taken)
        _ = builder.addTrack(snapshot)
        let meshes = Array(builder.meshes.values) + Array(builder.nearMeshes.values)
        var covered: [(Float, Float)] = []
        for metre in stride(from: Float(100), through: 920, by: 8) where abs(metre - 512) > 12 {
            let bed = railHeight(atMetre: metre) - Map3DScene.Builder.bedDrop
            for offset: Float in [-1.5, 0, 1.5] {
                if let over = Self.heights(over: metre, 512 + offset, in: meshes, colours: Self.groundColours).first(where: { $0 > bed + 0.05 }) {
                    covered.append((metre, over))
                }
            }
        }
        XCTAssertTrue(covered.isEmpty, "\(covered.count) points of road or ground over the bed, first \(covered.prefix(3))")
        // The road across, over the 7.5 m deep trench at the ground's
        // height: a bridge the train runs under.
        let bridge = Self.heights(over: 512, 512, in: meshes, colours: [Map3DPalette.road(.secondary)])
        XCTAssertTrue(bridge.contains { abs($0 - 20 - Map3DScene.Builder.lift(of: .secondary)) < 0.01 }, "\(bridge)")
        // No traffic along the road where it gave way: its lanes keep to
        // the ground on either side.
        let lanes = builder.streetLife.lanes.flatMap(\.path.points)
        XCTAssertFalse(lanes.contains { $0.x > 120 && $0.x < 900 && abs($0.x - 512) > 8 && abs($0.z - 512) < 1 },
                       "a lane over the trench")
        XCTAssertTrue(lanes.contains { abs($0.x - 512) < 1 && abs($0.z - 512) < 1 && $0.y > 19 }, "the bridge's traffic")
    }
}

/// Decision 375 on the real map, beside the memory test that opens the
/// same demo (a minute or two of a CI job), so it is opened once.
extension Map3DSceneMemoryTests {
    /// The owner's view: the high-speed demo with the app's base map and
    /// heights, round its deepest cutting with the most track in it (some
    /// 17 m, south of Changhua; before decision 2354 one south of Miaoli):
    /// along every trench there, nothing of the ground, the land or the
    /// roads over the bed but a road bridging it, clear of a train. Before
    /// decision 375 the ground lay over nearly all of it.
    func testTheHighSpeedDemosCuttingIsOpen() throws {
        let world = try HighSpeedDemoTests.opened.get()
        let tiles = try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"),
                                                options: .alwaysMapped))
        let snapshot = world.railwaySnapshot()
        let origin = (x: 139_131 * Map3DScene.Builder.metre, y: 156_686 * Map3DScene.Builder.metre)
        let grid = Map3DStreaming(originX: origin.x, originY: origin.y, map: WorldRegion(bounds: world.bounds))
        var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y, region: WorldRegion(minX: origin.x, minY: origin.y,
                                         maxX: origin.x + 1, maxY: origin.y + 1), world: world, heights: HighSpeedDemoTests.heights)
        let cover = Map3DTrackCover(snapshot, builder: &builder)
        let keys = (-1...0).flatMap { row in (-1...0).map { Map3DStreaming.Key(column: $0, row: row) } }
        let chunks = Map3DScene.chunks(keys, of: grid, world: world, snapshot: snapshot, baseMap: tiles, heights: HighSpeedDemoTests.heights,
                                       trackCover: cover)
        let meshes = chunks.map(\.mesh)
        let roads = Set(Map3DBaseMap.RoadKind.allCases.map { Map3DPalette.road($0) }).union([Map3DPalette.sidewalk, Map3DPalette.centreLine])
        let size = Map3DScene.chunkSize
        // Only the triangles near the track, 8 m squares of them.
        var near: [Map3DScene.ChunkKey: [[Map3DVertex]]] = [:]
        let keyOf = { (x: Float, z: Float) in Map3DScene.ChunkKey(column: Int((x / 8).rounded(.down)), row: Int((z / 8).rounded(.down))) }
        for mesh in meshes {
            var index = 0
            while index + 2 < mesh.indices.count {
                defer { index += 3 }
                let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] }
                guard Map3DTrenchTests.groundColours.contains(corners[0].color) else { continue }
                let low = keyOf(corners.map(\.x).min()!, corners.map(\.z).min()!), high = keyOf(corners.map(\.x).max()!, corners.map(\.z).max()!)
                guard high.column - low.column < 64, high.row - low.row < 64 else { continue }
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        near[Map3DScene.ChunkKey(column: column, row: row), default: []].append(corners)
                    }
                }
            }
        }
        var sections = 0, bridged = 0
        var covered: [(Float, Float, Float)] = []
        for (r, run) in cover.trenches.runs.enumerated() {
            // A portal's own line: the ground over the tunnel's mouth.
            let ends = cover.trenches.portalEnds[r]
            for (i, section) in run.enumerated() where section.rail.x > -size && section.rail.x < size && section.rail.z > -size && section.rail.z < size
                && !(i == 0 && ends.first) && !(i == run.count - 1 && ends.last) {
                sections += 1
                let bed = section.rail.y - Map3DScene.Builder.bedDrop
                for offset: Float in [-1.5, 0, 1.5] {
                    let p = section.rail + section.across * offset
                    for colours in [Map3DTrenchTests.groundColours.subtracting(roads), roads] {
                        for height in Map3DTrenchTests.heights(over: p.x, p.z, in: near[keyOf(p.x, p.z)] ?? [], colours: colours) where height > bed + 0.05 {
                            if colours == roads, height >= bed + Map3DTrenches.bridgeDepth { bridged += 1 } else { covered.append((p.x, p.z, height - bed)) }
                        }
                    }
                }
            }
        }
        // Decision 943: on the Ministry of the Interior's ground, which has
        // no trees on the hills, the cutting is shallower and shorter in
        // these four chunks: 53 sections before, 46 now. Decision 1045's
        // taut profile (planned above the sea) keeps the line nearer level
        // and cuts less deep into the hill: 30. Decision 2354: the line as
        // bought has none there, and 79 at the place south of Changhua.
        XCTAssertGreaterThan(sections, 70, "the cutting is round here")
        XCTAssertTrue(covered.isEmpty, "\(covered.count) points over the bed of \(sections * 3), first \(covered.prefix(3))")
        print("Map3DSceneMemoryTests: \(sections) sections, \(bridged) points under a road's bridge, \(chunks.count) chunks")
    }
}
