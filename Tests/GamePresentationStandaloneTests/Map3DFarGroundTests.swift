import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2348: the ground of the 3D map drawn simple from afar.
final class Map3DFarGroundTests: XCTestCase {
    // MARK: The distance

    /// The ground is simple only from past where the camera can lean, going
    /// out and coming back; the level 2.4 km is in would not do.
    func testNoCameraNearerThan2400MetresDrawsTheGroundSimple() {
        let swap = Map3DFarDetail.groundSwapLevel
        XCTAssertEqual(Map3DCamera.leanGoneFrom, 2_400)
        XCTAssertEqual(swap, 3)
        XCTAssertEqual(Map3DFarDetail.level(distance: 2_450), 2)
        XCTAssertEqual(Map3DFarDetail.level(distance: 2_380, was: 2), 2, "level 2 is held nearer than 2,400 m")
        // Decision 2526: level 2 is drawn from 2 km on, all but its ground as level 3.
        XCTAssertEqual(Map3DFarDetail.level(distance: 2_001), 2)
        XCTAssertEqual(Map3DFarDetail.least, swap)
        var level = 0, out: Float?, back: Float?
        for distance in stride(from: Float(1_000), through: Map3DCamera.farthest, by: 1) {
            level = Map3DFarDetail.level(distance: distance, was: level)
            if level >= swap, out == nil { out = distance }
        }
        for distance in stride(from: Map3DCamera.farthest, through: 1_000, by: -1) {
            level = Map3DFarDetail.level(distance: distance, was: level)
            if level < swap, back == nil { back = distance }
            if distance < Map3DCamera.leanGoneFrom { XCTAssertLessThan(level, swap, "\(distance) m") }
        }
        XCTAssertEqual(out ?? 0, 2_560, accuracy: 2)
        XCTAssertEqual(back ?? 0, 2_414, accuracy: 2)
    }

    /// A camera close behind a train sees chunks as far off as the levels
    /// that swap; their ground stays as it is.
    func testACameraNearerKeepsTheGroundOfTheChunksFarOff() {
        var counts = Map3DFarDetail.Counts(base: 300, far: 30, boxes: 2, boxTriangles: 20, shadows: 12)
        counts.groundSkip = 240
        counts.farGround = 60
        XCTAssertEqual(counts.baseRange, 240..<300)
        XCTAssertEqual(counts.baseTriangles, 40)
        XCTAssertEqual(Map3DFarDetail.drawn(counts, distance: 2_400), counts)
        let near = Map3DFarDetail.drawn(counts, distance: 2_399)
        XCTAssertEqual(near, Map3DFarDetail.Counts(base: 300, far: 30, boxes: 2, boxTriangles: 20, shadows: 12))
        XCTAssertEqual(near.baseRange, 0..<300)
        XCTAssertEqual(near.baseTriangles, 100)
    }

    // MARK: The mesh

    /// Two chunks by two (and the edge of the next) round a place with steep streets and terraces,
    /// one of flat harbour islands and one of Kowloon's.
    private static let places: [(name: String, map: OverseasMap, latitude: Double, longitude: Double)] = [
        ("京都 清水寺", .kansai, 34.9949, 135.7850), ("大阪港", .kansai, 34.650, 135.435), ("香港 西九龍", .hongKong, 22.3050, 114.1650),
    ]
    private static let scenes = places.map { place in
        Result { try Overseas(place.map).scene(latitude: place.latitude, longitude: place.longitude, wide: Double(Map3DScene.chunkSize), tall: Double(Map3DScene.chunkSize)) }
    }

    /// The chunks the scene holds whole.
    private static func whole(_ scene: Map3DScene) -> [Map3DScene.Chunk] {
        scene.chunks.filter { (-1...0).contains($0.column) && (-1...0).contains($0.row) }
    }

    func testNearerLevelsDrawWhatTheyDidAndFartherOnesTheSimpleGround() throws {
        for (place, built) in zip(Self.places, Self.scenes) {
            for chunk in try built.get().chunks {
                let name = "\(place.name) \(chunk.column),\(chunk.row)"
                let ground = chunk.mesh.indices.prefix(chunk.groundIndexCount).map { chunk.mesh.vertices[Int($0)] }
                XCTAssertTrue(ground.allSatisfy { $0.layer == Map3DVertex.plain }, "\(name): only ground is left out")
                XCTAssertEqual(chunk.farGround.isEmpty, chunk.groundIndexCount == 0, name)
                for level in 0..<Map3DFarDetail.ranks {
                    let counts = chunk.farLevels[level], base = chunk.baseIndexCount(at: level)
                    let shared = Map3DLandmarkRuns(chunk.landmarks).farTriangles
                    let rest = counts.far / 3 + counts.boxTriangles + counts.canopyTriangles + counts.shadows / 3 + shared
                    XCTAssertEqual(counts.base, base, name)
                    XCTAssertEqual(chunk.farFrame(at: level).triangles, counts.baseTriangles + rest, name)
                    XCTAssertEqual(Map3DFarDetail.drawn(counts, distance: 2_399).baseTriangles, base / 3, name)
                    if level < Map3DFarDetail.groundSwapLevel || chunk.farGround.isEmpty {
                        XCTAssertEqual(counts.baseRange, 0..<base, name)
                        XCTAssertEqual(counts.farGround, 0, name)
                    } else {
                        // The ground is drawn at every level, before the rest.
                        XCTAssertLessThanOrEqual(chunk.groundIndexCount, base, name)
                        XCTAssertEqual(counts.baseRange, chunk.groundIndexCount..<base, name)
                        XCTAssertEqual(counts.farGround, chunk.farGround.indices.count, name)
                    }
                }
                let both = chunk.meshWithFarGround
                XCTAssertEqual(Array(both.indices.prefix(chunk.mesh.indices.count)), chunk.mesh.indices, name)
                XCTAssertEqual(both.indices.dropFirst(chunk.mesh.indices.count).map { both.vertices[Int($0)] },
                               chunk.farGround.indices.map { chunk.farGround.vertices[Int($0)] }, name)
            }
            XCTAssertEqual(Self.whole(try built.get()).filter { !$0.farGround.isEmpty }.count, 4, place.name)
        }
    }

    /// A chunk's simple ground is its 64 m squares and a strip under its
    /// edge, and it meets the chunk beside it at the same points in the same
    /// colours, bit for bit.
    func testNeighboursMeetWithoutASeam() throws {
        for (place, built) in zip(Self.places, Self.scenes) {
            let chunks = Self.whole(try built.get())
            var edges: [SIMD2<Float>: [(Map3DVertex, chunk: Int)]] = [:]
            for (index, chunk) in chunks.enumerated() {
                let mesh = chunk.farGround, top = mesh.vertices.prefix(81)
                XCTAssertEqual(mesh.triangleCount, 192, place.name)
                XCTAssertEqual(mesh.vertices.count, 81 + 2 * 32, place.name)
                let xs = Set(top.map(\.x)), zs = Set(top.map(\.z))
                XCTAssertEqual([xs.count, zs.count], [9, 9], place.name)
                for vertex in top where [xs.min(), xs.max()].contains(vertex.x) || [zs.min(), zs.max()].contains(vertex.z) {
                    edges[SIMD2(vertex.x, vertex.z), default: []].append((vertex, index))
                }
                // The strip: 8 m under the edge and 8 m to each side of it.
                let sorted = Set(top.map { SIMD2($0.x, $0.z) })
                for vertex in mesh.vertices.dropFirst(81) {
                    let near = top.filter { abs($0.x - vertex.x) <= 8.01 && abs($0.z - vertex.z) <= 8.01 }
                    XCTAssertEqual(near.count, 1, place.name)
                    XCTAssertEqual((near.first?.y ?? 0) - vertex.y, Map3DScene.Builder.farGroundSkirt, accuracy: 0.001, place.name)
                    XCTAssertFalse(sorted.contains(SIMD2(vertex.x, vertex.z)), place.name)
                }
                for triangle in stride(from: 0, to: 3 * 128, by: 3) {
                    let (a, b, c) = (mesh.vertices[Int(mesh.indices[triangle])], mesh.vertices[Int(mesh.indices[triangle + 1])],
                                     mesh.vertices[Int(mesh.indices[triangle + 2])])
                    XCTAssertGreaterThan((b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z), 0, "\(place.name): faces up")
                }
            }
            let shared = edges.values.filter { $0.count > 1 }
            XCTAssertEqual(shared.count, 33, "\(place.name): two lines of 17 points, crossing")
            for meeting in shared {
                XCTAssertTrue(meeting.allSatisfy { $0.0 == meeting[0].0 }, "\(place.name) at \(meeting[0].0.x), \(meeting[0].0.z)")
            }
        }
    }

    /// It covers nothing that was in view: whatever lies on the ground or in
    /// a cut through it (a road's bed, a terrace, a stair, a trench) is over
    /// the simple ground, unless the ground as cut hid it already.
    func testItLiesUnderEverythingOnTheGround() throws {
        for (place, built) in zip(Self.places, Self.scenes) {
            var checked = 0
            for chunk in Self.whole(try built.get()) {
                let ground = Triangles(chunk.mesh, 0..<chunk.groundIndexCount), simple = Triangles(chunk.farGround, 0..<3 * 128)
                for index in stride(from: chunk.groundIndexCount, to: chunk.baseIndexCount, by: 3) {
                    let corners = (0..<3).map { chunk.mesh.vertices[Int(chunk.mesh.indices[index + $0])] }
                    guard corners[0].ny > 0.7 else { continue }
                    let x = (corners[0].x + corners[1].x + corners[2].x) / 3, y = (corners[0].y + corners[1].y + corners[2].y) / 3
                    let z = (corners[0].z + corners[1].z + corners[2].z) / 3
                    guard let under = simple.height(x: x, z: z) else { continue }
                    checked += 1
                    if y < under, !(ground.height(x: x, z: z).map { $0 > y } ?? false) {
                        XCTFail("\(place.name): something at (\(x), \(y), \(z)) is \(under - y) m under the simple ground")
                    }
                }
            }
            XCTAssertGreaterThan(checked, 3_000, place.name)
        }
    }

    /// Where no road or track cuts the ground, and on a made-up map, whose
    /// ground is as simple already, the ground is drawn as it was.
    func testGroundThatIsSimpleAlreadyIsLeftAsItIs() throws {
        let made = try Map3DScene(world: makeWorld())
        XCTAssertFalse(made.chunks.isEmpty)
        XCTAssertTrue(made.chunks.allSatisfy { $0.farGround.isEmpty && $0.groundIndexCount == 0 })
        for built in Self.scenes {
            for chunk in try built.get().chunks where chunk.farGround.isEmpty {
                XCTAssertEqual(chunk.farLevels.map(\.groundSkip).max(), 0)
            }
        }
    }

    // MARK: The report

    /// The triangles of seven cities abroad from the end of each level,
    /// before and after: a report, as three of the frames are still over the
    /// far view's budget (`docs/decisions/2348.md`). `MAP3D_FRAME_REPORT=1`,
    /// optimised (`-Xswiftc -O`).
    func testCitiesAbroadReport() throws {
        guard ProcessInfo.processInfo.environment["MAP3D_FRAME_REPORT"] != nil else { throw XCTSkip("Set MAP3D_FRAME_REPORT=1.") }
        for (name, map, latitude, longitude) in [
            ("香港", OverseasMap.hongKong, 22.3193, 114.1694), ("京都", .kansai, 34.9858, 135.7588), ("大阪", .kansai, 34.7025, 135.4959),
            ("福岡", .fukuoka, 33.5906, 130.3989), ("熊本", .fukuoka, 32.8031, 130.7079), ("神戶", .kansai, 34.6946, 135.1956),
            ("羅瓦涅米", .rovaniemi, 66.4977, 25.7143),
        ] {
            let farthest = Map3DCamera(target: .zero, distance: Map3DCamera.farthest, viewport: (874, 402))
            let scene = try Overseas(map).scene(latitude: latitude, longitude: longitude,
                                                wide: Double(farthest.metresPerPoint * 874 / 2 + Map3DScene.chunkSize),
                                                tall: Double(farthest.metresPerPoint * 402 / 2 + Map3DScene.chunkSize))
            print("\(name)：距離、改前、改後（地面道路軌道、建物、盒子、地影、樹）、繪製次數")
            for level in 0...Map3DFarDetail.level(distance: Map3DCamera.farthest) {
                let end = Map3DFarDetail.end(of: level) * Map3DFarDetail.margin * 0.999_9
                let camera = Map3DCamera(target: .zero, distance: min(end, Map3DCamera.farthest), viewport: (874, 402)), matrix = camera.viewProjection
                var before = 0, parts = [0, 0, 0, 0, 0], draws = (before: 0, after: 0)
                for chunk in scene.chunks where Map3DCamera.sees(minimum: chunk.minimum, maximum: chunk.maximum, through: matrix) {
                    let counts = chunk.farLevels[level], frame = chunk.farFrame(at: level)
                    before += frame.triangles - counts.baseTriangles + counts.base / 3
                    parts[0] += counts.baseTriangles
                    parts[1] += counts.far / 3 + Map3DLandmarkRuns(chunk.landmarks).farTriangles
                    parts[2] += counts.boxTriangles
                    parts[3] += counts.shadows / 3
                    parts[4] += counts.canopyTriangles
                    draws.before += frame.drawCalls - (counts.farGround > 0 && !counts.baseRange.isEmpty ? 1 : 0)
                    draws.after += frame.drawCalls
                }
                let after = parts.reduce(0, +)
                print("  \(Int(camera.distance)) m：\(before) → \(after)\(after > Map3DFarDetail.budget ? "（超過）" : "") \(parts)，\(draws.before) → \(draws.after)")
            }
        }
    }

    // MARK: -

    /// Some of a mesh's triangles, by the 16 m squares they touch.
    private struct Triangles {
        private var corners: [(Map3DPoint, Map3DPoint, Map3DPoint)] = []
        private var cells: [SIMD2<Int32>: [Int]] = [:]
        private static let cell: Float = 16

        init(_ mesh: Map3DMesh, _ indices: Range<Int>) {
            for index in stride(from: indices.lowerBound, to: indices.upperBound, by: 3) {
                let p = (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])].position }
                let xs = p.map { Int32(($0.x / Self.cell).rounded(.down)) }, zs = p.map { Int32(($0.z / Self.cell).rounded(.down)) }
                for x in xs.min()!...xs.max()! {
                    for z in zs.min()!...zs.max()! { cells[SIMD2(x, z), default: []].append(corners.count) }
                }
                corners.append((p[0], p[1], p[2]))
            }
        }

        /// The highest of them over (`x`, `z`).
        func height(x: Float, z: Float) -> Float? {
            let key = SIMD2(Int32((x / Self.cell).rounded(.down)), Int32((z / Self.cell).rounded(.down)))
            return (cells[key] ?? []).compactMap { index -> Float? in
                let (a, b, c) = corners[index]
                let area = (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
                guard abs(area) > 1e-6 else { return nil }
                let u = ((x - a.x) * (c.z - a.z) - (c.x - a.x) * (z - a.z)) / area, v = ((b.x - a.x) * (z - a.z) - (x - a.x) * (b.z - a.z)) / area
                guard u >= -0.001, v >= -0.001, u + v <= 1.001 else { return nil }
                return a.y + u * (b.y - a.y) + v * (c.y - a.y)
            }.max()
        }
    }

    /// A map abroad as the app builds its scene: a new game on its real
    /// ground, with its own base map, buildings and railways.
    private struct Overseas {
        let map: OverseasMap, world: GameWorld, ground: OverseasGround, railways: RealRailways?
        let baseMap: BaseMapTiles, footprints: FootprintTiles, noBuild: RealNoBuildLand?

        private static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("RailwayGameApp/Resources")

        private static func pack(_ map: OverseasMap) -> MapPack {
            MapPack(root: resources.appendingPathComponent("MapPacks").appendingPathComponent(map.packFolder))
        }

        private static func file(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path), options: .alwaysMapped) }

        init(_ map: OverseasMap) throws {
            self.map = map
            let pack = Self.pack(map)
            ground = try OverseasGround(city: map, pack: pack)
            var world = GameWorld.newOverseasGame(ground)
            try world.mapGround()
            self.world = world
            railways = RealRailways.load(overseas: [map], pack: { Self.pack($0) }) { name, ext in try Self.file("RealRailways/\(name).\(ext)") }.railways
            baseMap = try BaseMapTiles(data: Self.file("BaseMap/taiwan.pmtiles"), cities: ground.baseMaps)
            footprints = try FootprintTiles(data: Self.file("BaseMap/taiwan_buildings.pmtiles"),
                                            cities: pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) })
            var land = try? RealNoBuildLand(data: Self.file("RealWorld/taiwan_no_build.json"))
            land?.airfields = try RealAirfields(data: Self.file("BaseMap/taiwan_airfields.json"))
            noBuild = land
        }

        /// The scene `wide` and `tall` metres each way of a place, simplified.
        func scene(latitude: Double, longitude: Double, wide: Double, tall: Double) throws -> Map3DScene {
            let metre = Double(WorldCoordinate.unitsPerMetre)
            let at = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: latitude, longitude: longitude)
            let x = at.x.rounded(), y = at.y.rounded()
            let region = WorldRegion(minX: x - wide * metre, minY: y - tall * metre, maxX: x + wide * metre, maxY: y + tall * metre)
            return Map3DScene(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), frame: (region, x, y), baseMap: baseMap,
                              cityTiles: [], footprints: footprints, heights: ground.heights, landCover: ground.landCover,
                              lineBands: Map3DLineBands(world: world, palette: .standard), railways: railways, temples: nil, noBuild: noBuild,
                              water: ground.water, detail: Map3DPoint(1e7, 0, 1e7))
        }
    }
}
