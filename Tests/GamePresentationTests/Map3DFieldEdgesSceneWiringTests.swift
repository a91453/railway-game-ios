@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1356 (FIELD-EDGES-3D-WIRING): decision 1320's shared field
/// edges (``FieldEdgeDeduplicator``) laid into the 3D scene's chunks by
/// ``Map3DFieldEdges``: nothing at all without a request or with land
/// cover alone, each edge once in the chunk that owns it, never across
/// level track, and nothing when the budget or the camera says no.
@MainActor
final class Map3DFieldEdgesSceneWiringTests: XCTestCase {
    private typealias Plan = FieldEdgeDeduplicator
    private typealias Point = Map3DBaseMap.Point
    private typealias Key = Map3DStreaming.Key
    private typealias Ledger = Map3DFrameLedger

    private static let cell = Double(Land.cellLength)
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    private static let side = Double(Map3DScene.chunkSize)
    private static let world = GameWorld.newGame()
    private static let west = Key(column: 0, row: 0), east = Key(column: 1, row: 0)

    /// A town's 64 m corner, the scene's origin, so chunk (0, 0) starts there.
    private static let origin: (x: Double, y: Double) = {
        let town = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)[0]
        return ((Double(town.x) / cell).rounded(.down) * cell, (Double(town.y) / cell).rounded(.down) * cell)
    }()

    /// Chunks (0, 0) and (1, 0) side by side.
    private static let region = WorldRegion(minX: origin.x, minY: origin.y,
                                            maxX: origin.x + 2 * side * metre, maxY: origin.y + side * metre)

    private static func scene(_ request: Map3DFieldEdges.Request? = nil) -> Map3DScene {
        Map3DScene(world: world, snapshot: nil, skyline: nil, frame: (region, origin.x, origin.y), baseMap: nil, cityTiles: [],
                   heights: nil, lineBands: nil, railways: nil, temples: nil, fieldEdges: request)
    }

    /// The scene as every caller builds it today.
    private static let baseline = scene()

    private static func field(_ x: Double, _ z: Double, _ endX: Double, _ endZ: Double) -> Map3DBaseMap.Area {
        Map3DBaseMap.Area(cover: .farmland, rings: [[Point(x: x, z: z), Point(x: endX, z: z), Point(x: endX, z: endZ), Point(x: x, z: endZ)]],
                          bounds: .init(minX: -4096, minZ: -4096, maxX: 4096, maxZ: 4096))
    }

    /// Two fields either side of the seam at x = 512 m: seven edges, the
    /// shared one the east chunk's.
    private static let pair = [field(side - 10, 100, side, 110), field(side, 100, side + 10, 110)]

    private static func plan(_ areas: [Map3DBaseMap.Area] = Map3DFieldEdgesSceneWiringTests.pair, detail: Plan.Detail = .parcels) -> Plan {
        Plan(areas: areas, detail: detail, cameraGeneration: 7)
    }

    private static func request(_ plan: Plan = Map3DFieldEdgesSceneWiringTests.plan(), start: Int = 0, share: Map3DSceneBudget.Share = .whole,
                                budget: Int = Map3DSceneBudget.bytes(memory: .roomy), reserved: Int = 0,
                                generation: @escaping () -> Int = { 7 },
                                timeExpired: @escaping () -> Bool = { false }) -> Map3DFieldEdges.Request {
        Map3DFieldEdges.Request(plan: plan, start: start, share: share, budgetBytes: budget, reservedBytes: reserved,
                                currentCameraGeneration: generation, timeExpired: timeExpired)
    }

    private static func key(_ chunk: Map3DScene.Chunk) -> Key { Key(column: chunk.column, row: chunk.row) }

    /// The scene's whole and its frame from fixed cameras are the
    /// baseline's (decision 1338's ledger).
    private func assertSame(_ scene: Map3DScene, as baseline: Map3DScene = Map3DFieldEdgesSceneWiringTests.baseline, name: String = "fields",
                            cameras: [Map3DCamera] = [Map3DCamera(target: Map3DPoint(512, 0, 256), distance: 700, heading: 0.6, viewport: (402, 874)),
                                                      Map3DCamera(target: Map3DPoint(507, 0, 105), distance: 160, heading: 2.2, viewport: (402, 874))],
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Ledger.Totals.differences(Ledger.Totals(baseline), Ledger.Totals(scene), scene: name), [], file: file, line: line)
        for camera in cameras {
            let before = Ledger(scene: name, camera: "fixed", of: baseline, camera: camera, models: Map3DModelPack.standard)
            let after = Ledger(scene: name, camera: "fixed", of: scene, camera: camera, models: Map3DModelPack.standard)
            XCTAssertFalse(before.visible.isEmpty, "chunks in view", file: file, line: line)
            XCTAssertEqual(Ledger.differences(before, after), [], file: file, line: line)
        }
        for (chunk, was) in zip(scene.chunks, baseline.chunks) {
            XCTAssertEqual(chunk.baseIndexCount, was.baseIndexCount, file: file, line: line)
            XCTAssertEqual(chunk.baseSteps, was.baseSteps, file: file, line: line)
        }
        XCTAssertEqual(scene.layers, baseline.layers, file: file, line: line)
        XCTAssertEqual(scene.steps.map { $0.step }, baseline.steps.map { $0.step }, file: file, line: line)
    }

    /// Each chunk's triangles over the baseline's, where any: only its
    /// ground grows, and nothing else of it changes.
    private func added(_ scene: Map3DScene, file: StaticString = #filePath, line: UInt = #line) -> [Key: Int] {
        XCTAssertEqual(scene.chunks.map(Self.key), Self.baseline.chunks.map(Self.key), file: file, line: line)
        var added: [Key: Int] = [:]
        for (chunk, was) in zip(scene.chunks, Self.baseline.chunks) {
            let triangles = chunk.mesh.triangleCount - was.mesh.triangleCount
            XCTAssertEqual(chunk.baseIndexCount - was.baseIndexCount, 3 * triangles, file: file, line: line)
            XCTAssertEqual(chunk.mesh.indices.count - chunk.baseIndexCount, was.mesh.indices.count - was.baseIndexCount,
                           file: file, line: line)
            for (mesh, before) in [(chunk.far, was.far), (chunk.close, was.close), (chunk.shadows, was.shadows), (chunk.facade, was.facade)] {
                XCTAssertEqual(mesh.vertices, before.vertices, file: file, line: line)
                XCTAssertEqual(mesh.indices, before.indices, file: file, line: line)
            }
            if triangles != 0 { added[Self.key(chunk)] = triangles }
        }
        return added
    }

    // MARK: - Nothing changes unless asked

    func testWithoutARequestOrWithLandCoverAloneTheSceneIsTheSame() {
        let plain = Self.scene()
        XCTAssertNil(plain.fieldEdges)
        assertSame(plain)
        // Land cover alone, farmland everywhere: no edge, so no step.
        let farmland = [Self.field(-1_000, -1_000, 2_000, 1_000)] + Self.pair
        let coarse = Self.scene(Self.request(Self.plan(farmland, detail: .landCover)))
        let result = coarse.fieldEdges
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.stopReason, .completed)
        XCTAssertEqual(result?.attemptCount, 0)
        XCTAssertEqual(result?.estimatedMemoryBytes, 0)
        XCTAssertNil(result?.nextEdgeIndex)
        XCTAssertTrue(result?.batches.isEmpty ?? false)
        assertSame(coarse)
    }

    func testARealMapsSceneWithLandCoverAloneIsTheSame() throws {
        let built = try Map3DQuadZeroDiffHarnessTests.taichungBuilt.get()
        let baseline = try Map3DQuadZeroDiffHarnessTests.taichungScene.get()
        let world = built.world
        let farmland = Self.field(-Map3DQuadZeroDiffHarnessTests.half, -Map3DQuadZeroDiffHarnessTests.half,
                                  Map3DQuadZeroDiffHarnessTests.half, Map3DQuadZeroDiffHarnessTests.half)
        let scene = Map3DScene(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), frame: built.frame,
                               baseMap: built.tiles, cityTiles: built.city, footprints: built.footprints, heights: built.heights,
                               landCover: built.landCover, lineBands: Map3DLineBands(world: world, palette: .standard),
                               railways: built.railways, temples: built.temples, noBuild: built.noBuild, water: built.water,
                               fieldEdges: Self.request(Self.plan([farmland], detail: .landCover)))
        XCTAssertEqual(scene.fieldEdges?.stopReason, .completed)
        assertSame(scene, as: baseline, name: "taiwan-taichung", cameras: Map3DQuadZeroDiffHarnessTests.cameras.map { $0.camera })
    }

    // MARK: - Each shared edge once, in its own chunk

    func testTwoNeighbouringFieldsLaySevenEdgesInTheChunksThatOwnThem() throws {
        let scene = Self.scene(Self.request())
        let result = try XCTUnwrap(scene.fieldEdges)
        XCTAssertEqual(result.stopReason, .completed)
        XCTAssertEqual(result.batches.map(\.chunk), [Self.west, Self.east])
        XCTAssertEqual(result.batches.map { $0.mesh.vertices.count / 4 }, [3, 4])
        XCTAssertEqual(result.preparedChunkCount, 2)
        XCTAssertEqual(result.estimatedMemoryBytes, 7 * Plan.bytesPerEdge)
        XCTAssertNil(result.nextEdgeIndex)
        XCTAssertEqual(added(scene), [Self.west: 6, Self.east: 8])
        XCTAssertEqual(scene.layers.last, Map3DScene.LayerTriangles(layer: "field edges", base: 14))
        // On the drawn ground, between the farmland and the grass.
        let low = Map3DScene.Builder.lift(of: .farmland), high = Map3DScene.Builder.lift(of: .grass)
        for vertex in result.batches.flatMap(\.mesh.vertices) {
            let ground = scene.drawnGround.height(x: vertex.x, z: vertex.z, world: Self.world)
            XCTAssertGreaterThan(vertex.y - ground, low - 0.001)
            XCTAssertLessThan(vertex.y - ground, high + 0.001)
        }
        // Only the nearest level draws them; every other level as before.
        for (chunk, was) in zip(scene.chunks, Self.baseline.chunks) where [Self.west, Self.east].contains(Self.key(chunk)) {
            XCTAssertEqual(chunk.baseIndexCount(at: 0), chunk.baseIndexCount)
            for level in 1..<Map3DFarDetail.ranks {
                XCTAssertEqual(chunk.baseIndexCount(at: level), was.baseIndexCount(at: level), "level \(level)")
            }
        }
    }

    func testAStreamedBlockLaysOnlyTheEdgesOfTheChunksItKeeps() throws {
        let streaming = Map3DStreaming(originX: Self.origin.x, originY: Self.origin.y, map: WorldRegion(bounds: Self.world.bounds))
        let keys: [Key] = [Self.east]
        let alone = Map3DScene.chunks(keys, of: streaming, world: Self.world)
        let plan = Self.plan()
        for (given, attempts) in [(plan.restricted(to: [Self.east]), 1), (plan, 2)] {
            let (chunks, result) = Map3DScene.chunks(keys, of: streaming, world: Self.world, fieldEdges: Self.request(given))
            XCTAssertEqual(chunks.map(Self.key), alone.map(Self.key))
            XCTAssertEqual(chunks.map { $0.mesh.triangleCount - (alone.first?.mesh.triangleCount ?? 0) }, [8])
            let done = try XCTUnwrap(result)
            XCTAssertEqual(done.batches.map(\.chunk), [Self.east])
            XCTAssertEqual(done.attemptCount, attempts)
            XCTAssertEqual(done.estimatedMemoryBytes, 4 * Plan.bytesPerEdge)
        }
        XCTAssertEqual(plan.restricted(to: [Self.east]).edges, plan.edges.filter { $0.owner == Self.east })
        XCTAssertNil(Map3DScene.chunks(keys, of: streaming, world: Self.world, fieldEdges: nil).fieldEdges)
    }

    // MARK: - Never across level track

    private static let lineWorld = Result { try newGameLine(through: Array(Land.townCentres(seed: 1, in: GameWorld.newGameBounds).prefix(2))) }

    func testARibbonAcrossLevelTrackIsLeftOutAndTheRestClearIt() throws {
        let world = try Self.lineWorld.get()
        let snapshot = world.railwaySnapshot()
        // The middle of a stretch of surface track laid on the ground.
        let middles = snapshot.edges.filter { $0.edge.structure == .surface && $0.geometry.points.count >= 2 }.map { alignment in
            let points = alignment.geometry.points, a = points[points.count / 2 - 1], b = points[points.count / 2]
            return WorldCoordinate(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, z: (a.z + b.z) / 2)
        }
        let at = try XCTUnwrap(middles.first { point in
            world.groundHeight(at: PlanPoint(x: point.x, y: point.y)).map { abs(Double(point.z - $0)) <= 0.25 * Self.metre } ?? false
        })
        // One chunk, the track through its middle.
        let origin = ((Double(at.x) / Self.cell).rounded(.down) * Self.cell - 4 * Self.cell,
                      (Double(at.y) / Self.cell).rounded(.down) * Self.cell - 4 * Self.cell)
        let region = WorldRegion(minX: origin.0, minY: origin.1, maxX: origin.0 + 8 * Self.cell, maxY: origin.1 + 8 * Self.cell)
        func scene(_ request: Map3DFieldEdges.Request?) -> Map3DScene {
            Map3DScene(world: world, snapshot: snapshot, skyline: nil, frame: (region, origin.0, origin.1), baseMap: nil, cityTiles: [],
                       heights: nil, lineBands: nil, railways: nil, temples: nil, fieldEdges: request)
        }
        let centre = (x: (Double(at.x) - origin.0) / Self.metre, z: (Double(at.y) - origin.1) / Self.metre)
        let square = Self.plan([Self.field(centre.x - 20, centre.z - 20, centre.x + 20, centre.z + 20)])
        XCTAssertEqual(Set(square.edges.map(\.owner)), [Self.west])
        let plain = scene(nil), fields = scene(Self.request(square))
        let result = try XCTUnwrap(fields.fieldEdges)
        XCTAssertEqual(result.stopReason, .completed)
        XCTAssertEqual(result.attemptCount, 1)
        let kept = result.batches.reduce(0) { $0 + $1.mesh.vertices.count / 4 }
        XCTAssertLessThan(kept, square.edges.count, "the track crosses the square")
        XCTAssertEqual(result.estimatedMemoryBytes, kept * Plan.bytesPerEdge)
        let grown = zip(fields.chunks, plain.chunks).reduce(0) { $0 + $1.0.mesh.triangleCount - $1.1.mesh.triangleCount }
        XCTAssertEqual(grown, 2 * kept)
        // Those kept clear the track, as the scene lays it, by the gauge.
        let grid = Map3DTrackClearance.Grid(tracks: snapshot.edges.map { alignment in
            (points: alignment.geometry.points.map { fields.point($0) + Map3DPoint(0, Map3DScene.railLift, 0) },
             isTunnel: alignment.edge.structure == .tunnel)
        })
        for batch in result.batches {
            let vertices = batch.mesh.vertices.map { Map3DPoint($0.x, $0.y, $0.z) }
            for first in stride(from: 0, to: vertices.count, by: 4) {
                let quad = Array(vertices[first..<first + 4])
                XCTAssertFalse(grid.intrudesPolygon(quad, yMin: quad.map(\.y).min()!, yMax: quad.map(\.y).max()!,
                                                    radius: Map3DTrackClearance.buildingRadius, belowRail: Map3DFieldEdges.belowRail))
            }
        }
        // Without the scene's height for the rails' top, the ground under
        // them would not count as their level.
        XCTAssertGreaterThan(Map3DFieldEdges.belowRail, Map3DScene.railLift)
    }

    // MARK: - The budget first

    func testGroundOnlyOrNoBytesLeftSkipsTheEdgesAndBuildsTheRest() throws {
        let start = 2
        for request in [Self.request(start: start, share: .ground), Self.request(start: start, share: .nothing),
                        Self.request(start: start, budget: 0), Self.request(start: start, budget: 1 << 20, reserved: 1 << 20),
                        Self.request(start: start, budget: 1 << 30, reserved: (1 << 30) - Plan.bytesPerEdge + 1)] {
            let scene = Self.scene(request)
            let result = try XCTUnwrap(scene.fieldEdges)
            XCTAssertEqual(result.stopReason, .memoryBudget)
            XCTAssertEqual(result.attemptCount, 0)
            XCTAssertEqual(result.estimatedMemoryBytes, 0)
            XCTAssertTrue(result.batches.isEmpty)
            XCTAssertEqual(result.nextEdgeIndex, start, "resumes where it was asked to start")
            assertSame(scene)
        }
    }

    func testTheBytesLeftAreTheBudgetLessWhatIsHeld() {
        let request = Self.request(budget: 1_000, reserved: 300)
        XCTAssertEqual(request.remainingBytes(after: 600), 100)
        XCTAssertEqual(request.remainingBytes(after: 800), 0)
        XCTAssertEqual(Self.request(budget: .max, reserved: -5).remainingBytes(after: 0), .max)
        XCTAssertEqual(Self.request(budget: .min, reserved: 1).remainingBytes(after: 0), 0)
        XCTAssertEqual(Self.request(budget: 10, reserved: 0).remainingBytes(after: .max), 0)
    }

    func testTimeRunningOutKeepsWhatIsDoneAndResumes() throws {
        let stopped = Self.scene(Self.request(timeExpired: { true }))
        XCTAssertEqual(stopped.fieldEdges?.stopReason, .timeBudget)
        XCTAssertEqual(stopped.fieldEdges?.nextEdgeIndex, 0)
        assertSame(stopped)

        var polls = 0
        let first = Self.scene(Self.request(timeExpired: {
            defer { polls += 1 }
            return polls >= 3
        }))
        let paused = try XCTUnwrap(first.fieldEdges)
        XCTAssertEqual(paused.stopReason, .timeBudget)
        XCTAssertEqual(paused.preparedChunkCount, 1)
        XCTAssertEqual(paused.nextEdgeIndex, 3)
        XCTAssertEqual(added(first), [Self.west: 6])
        let second = Self.scene(Self.request(start: try XCTUnwrap(paused.nextEdgeIndex)))
        XCTAssertEqual(second.fieldEdges?.stopReason, .completed)
        XCTAssertEqual(added(second), [Self.east: 8])
    }

    func testAStaleCameraKeepsNothingAndSpendsNothing() {
        // Polled once before, once a ribbon and once after the plan's
        // seven, and once more before anything is laid (the tenth).
        for limit in [0, 1, 4, 9] {
            var polls = 0
            let scene = Self.scene(Self.request(generation: {
                defer { polls += 1 }
                return polls < limit ? 7 : 8
            }))
            XCTAssertEqual(polls, limit + 1, "stops at the first stale poll")
            let result = scene.fieldEdges
            XCTAssertEqual(result?.stopReason, .staleCameraGeneration)
            XCTAssertEqual(result?.cameraGeneration, 7)
            XCTAssertEqual(result?.estimatedMemoryBytes, 0)
            XCTAssertTrue(result?.batches.isEmpty ?? false)
            XCTAssertNil(result?.nextEdgeIndex)
            assertSame(scene)
        }
    }
}
