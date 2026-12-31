@testable import GamePresentation
import XCTest

final class FieldEdgeDeduplicatorTests: XCTestCase {
    private typealias Plan = FieldEdgeDeduplicator
    private typealias Point = Map3DBaseMap.Point
    private typealias Area = Map3DBaseMap.Area
    private typealias Bounds = Map3DBaseMap.Bounds

    private func area(_ points: [Point], bounds: Bounds = .init(minX: -2048, minZ: -2048, maxX: 2048, maxZ: 2048)) -> Area {
        Area(cover: .farmland, rings: [points], bounds: bounds)
    }

    private func rectangle(_ x: Double, _ z: Double, _ endX: Double, _ endZ: Double) -> Area {
        area([Point(x: x, z: z), Point(x: endX, z: z), Point(x: endX, z: endZ), Point(x: x, z: endZ)])
    }

    private func plan(_ areas: [Area], chunks: Set<Plan.Chunk>? = nil) -> Plan {
        Plan(areas: areas, detail: .parcels, cameraGeneration: 7, chunks: chunks)
    }

    private func build(_ plan: Plan, from start: Int = 0, bytes: Int = .max) -> Plan.Result {
        plan.build(from: start, memoryBudgetBytes: bytes, currentCameraGeneration: { 7 }, timeExpired: { false })
    }

    func testAdjacentRectanglesHaveSevenUndirectedEdgesAndSevenQuads() throws {
        let fields = plan([rectangle(0, 0, 10, 10), rectangle(10, 0, 20, 10)])
        XCTAssertEqual(fields.edges.map { [$0.a.x, $0.a.z, $0.b.x, $0.b.z] }, [
            [0, 0, 0, 1000], [0, 0, 1000, 0], [0, 1000, 1000, 1000],
            [1000, 0, 1000, 1000], [1000, 0, 2000, 0], [1000, 1000, 2000, 1000], [2000, 0, 2000, 1000],
        ])
        let result = build(fields)
        XCTAssertEqual(result.stopReason, .completed)
        XCTAssertEqual(result.preparedChunkCount, 1)
        XCTAssertEqual(result.attemptCount, 1)
        let mesh = try XCTUnwrap(result.batches.first?.mesh)
        XCTAssertEqual(mesh.vertices.count, 28)
        XCTAssertEqual(mesh.triangleCount, 14)
        XCTAssertTrue(mesh.vertices.allSatisfy {
            $0.ny > 0 && $0.y > Map3DScene.Builder.lift(of: .farmland) && $0.y < Map3DScene.Builder.lift(of: .grass)
        })
        XCTAssertEqual(result.estimatedMemoryBytes, mesh.vertices.count * MemoryLayout<Map3DVertex>.stride
                       + mesh.indices.count * MemoryLayout<UInt32>.stride)
    }

    func testReversingRepeatingAndReorderingRingsPreservesGeometryAfterSnapping() {
        let a = rectangle(1, 1, 10, 8), b = rectangle(10, 1, 19, 8)
        let expected = plan([a, b])
        var ring = Array(rectangle(10.004, 1, 19, 8).rings[0].reversed())
        ring.append(ring[0])
        let changed = plan([area(ring), a, area(Array(a.rings[0].reversed()))])
        XCTAssertEqual(changed.edges, expected.edges)
        XCTAssertEqual(build(changed).batches.first?.mesh.vertices, build(expected).batches.first?.mesh.vertices)
    }

    func testPartialCollinearOverlapKeepsBothTailsAndLeavesGapsOpen() {
        let fields = plan([rectangle(0, 0, 10, 20), rectangle(10, 5, 20, 15), rectangle(10, 25, 20, 30)])
        let vertical = fields.edges.filter { $0.a.x == 1000 && $0.b.x == 1000 }
        XCTAssertEqual(vertical.map { [$0.a.z, $0.b.z] }, [[0, 500], [500, 1500], [1500, 2000], [2500, 3000]])

        let left = area([Point(x: 0, z: 15), Point(x: 10, z: 5), Point(x: 0, z: 0)])
        let right = area([Point(x: 15, z: 0), Point(x: 5, z: 10), Point(x: 15, z: 15)])
        let diagonal = plan([right, left]).edges.filter { $0.a.x + $0.a.z == 1500 && $0.b.x + $0.b.z == 1500 }
        XCTAssertEqual(diagonal.map { [$0.a.x, $0.b.x] }, [[0, 500], [500, 1000], [1000, 1500]])
    }

    func testDiagonalThroughChunkCornerIsCutOnce() {
        let field = area([.init(x: -10, z: 10), .init(x: 10, z: -10), .init(x: 10, z: 10)])
        let diagonal = plan([field]).edges.filter { $0.a.x != $0.b.x && $0.a.z != $0.b.z }
        XCTAssertEqual(diagonal.map(\.owner), [.init(column: 0, row: -1), .init(column: -1, row: 0)])
        XCTAssertEqual(diagonal.map { [$0.a.x, $0.a.z, $0.b.x, $0.b.z] },
                       [[0, 0, 1000, -1000], [-1000, 1000, 0, 0]])
    }

    func testIndependentChunkBuildsOwnSharedSeamOnlyOnce() {
        let side = Double(Map3DScene.chunkSize)
        let left = rectangle(side - 10, 1, side, 12), right = rectangle(side, 1, side + 10, 12)
        let west = Plan.Chunk(column: 0, row: 0), east = Plan.Chunk(column: 1, row: 0)
        let a = plan([left], chunks: [west]), b = plan([right], chunks: [east])
        XCTAssertEqual(a.edges.count, 3)
        XCTAssertEqual(b.edges.count, 4)
        XCTAssertEqual(a.edges + b.edges, plan([right, left]).edges)
        XCTAssertEqual(build(plan([left, right])).batches.map(\.chunk), [west, east])

        let crossing = plan([rectangle(-10, -side, 10, -side + 5)])
        let seam = crossing.edges.filter { $0.a.z == -Int64(side * 100) && $0.a.z == $0.b.z }
        XCTAssertEqual(seam.map(\.owner), [.init(column: -1, row: -1), .init(column: 0, row: -1)])
        XCTAssertEqual(seam.map { [$0.a.x, $0.b.x] }, [[-1000, 0], [0, 1000]])
    }

    func testClippingBufferedTilesDoesNotCreateAnEdgeAlongTheCut() {
        let ring = rectangle(1, 1, 21, 11).rings[0]
        let west = area(ring, bounds: Bounds(minX: 0, minZ: 0, maxX: 12, maxZ: 20))
        let east = area(ring, bounds: Bounds(minX: 12, minZ: 0, maxX: 24, maxZ: 20))
        let edges = plan([west, east]).edges
        XCTAssertEqual(edges.count, 6)
        XCTAssertFalse(edges.contains { $0.a.x == 1200 && $0.b.x == 1200 })
    }

    func testRoundedTileIntersectionDoesNotChangeTheOriginalLine() {
        let tile = Bounds(minX: 0, minZ: 0, maxX: 17, maxZ: 20)
        let first = area([.init(x: 0, z: 0), .init(x: 30, z: 10), .init(x: 0, z: 20)], bounds: tile)
        let second = area([.init(x: 18, z: 6), .init(x: 6, z: 2), .init(x: 18, z: 0)], bounds: tile)
        // Both sides meet the tile at (17, 5 2/3). Recomputing the slope
        // from the rounded endpoint (17, 5.67) would draw the overlap twice.
        let edges = plan([first, second]).edges
        let cut = edges.filter { $0.b.x == 1700 && $0.b.z == 567 }
        XCTAssertEqual(cut.map { [$0.a.x, $0.a.z] }, [[600, 200]])
        XCTAssertTrue(edges.contains { $0.a.x == 0 && $0.a.z == 0 && $0.b.x == 600 && $0.b.z == 200 })

        let onSeam = area(rectangle(512.004, 1, 520, 8).rings[0],
                          bounds: Bounds(minX: 512.003, minZ: 0, maxX: 530, maxZ: 10))
        XCTAssertEqual(plan([onSeam]).edges.count, 4)
    }

    func testMemoryBudgetCountsRefusedChunkAndResumesAtFirstUnbuiltEdge() throws {
        let fields = plan([rectangle(550, 1, 570, 21), rectangle(1, 1, 21, 21)])
        let full = build(fields)
        let bytes = 4 * MemoryLayout<Map3DVertex>.stride + 6 * MemoryLayout<UInt32>.stride
        let blocked = build(fields, bytes: bytes - 1)
        XCTAssertEqual(blocked.stopReason, .memoryBudget)
        XCTAssertEqual(blocked.attemptCount, 1)
        XCTAssertEqual(blocked.preparedChunkCount, 0)
        XCTAssertEqual(blocked.estimatedMemoryBytes, 0)
        XCTAssertTrue(blocked.batches.isEmpty)
        XCTAssertEqual(blocked.nextEdgeIndex, 0)

        let first = build(fields, bytes: 4 * bytes)
        XCTAssertEqual(first.stopReason, .memoryBudget)
        XCTAssertEqual(first.attemptCount, 2)
        XCTAssertEqual(first.preparedChunkCount, 1)
        XCTAssertEqual(first.estimatedMemoryBytes, 4 * bytes)
        let second = build(fields, from: try XCTUnwrap(first.nextEdgeIndex), bytes: 4 * bytes)
        XCTAssertEqual(second.stopReason, .completed)
        XCTAssertNil(second.nextEdgeIndex)
        XCTAssertEqual(second.attemptCount, 1)
        XCTAssertEqual(second.preparedChunkCount, 1)
        XCTAssertEqual(first.estimatedMemoryBytes + second.estimatedMemoryBytes, full.estimatedMemoryBytes)
        let resumed = first.batches + second.batches
        XCTAssertEqual(resumed.map(\.chunk), full.batches.map(\.chunk))
        XCTAssertEqual(resumed.map(\.mesh.vertices), full.batches.map(\.mesh.vertices))
        XCTAssertEqual(resumed.map(\.mesh.indices), full.batches.map(\.mesh.indices))
    }

    func testTimeBudgetCanPauseWithinOneChunkWithoutRebuildingItsPrefix() throws {
        let fields = plan([rectangle(1, 1, 21, 21)])
        let paused = fields.build(memoryBudgetBytes: .max, currentCameraGeneration: { 7 }, timeExpired: { true })
        XCTAssertEqual(paused.stopReason, .timeBudget)
        XCTAssertEqual(paused.nextEdgeIndex, 0)
        XCTAssertEqual(paused.attemptCount, 0)
        XCTAssertTrue(paused.batches.isEmpty)
        var remaining = 2
        let partial = fields.build(memoryBudgetBytes: .max, currentCameraGeneration: { 7 }, timeExpired: {
            defer { remaining -= 1 }
            return remaining == 0
        })
        XCTAssertEqual(partial.stopReason, .timeBudget)
        XCTAssertEqual(partial.nextEdgeIndex, 2)
        XCTAssertEqual(partial.preparedChunkCount, 0)
        XCTAssertEqual(partial.attemptCount, 1)
        XCTAssertEqual(partial.batches.first?.isComplete, false)
        let rest = build(fields, from: try XCTUnwrap(partial.nextEdgeIndex))
        XCTAssertEqual(rest.preparedChunkCount, 1)
        var mesh = try XCTUnwrap(partial.batches.first?.mesh)
        mesh.append(try XCTUnwrap(rest.batches.first?.mesh))
        let expected = try XCTUnwrap(build(fields).batches.first?.mesh)
        XCTAssertEqual(mesh.vertices, expected.vertices)
        XCTAssertEqual(mesh.indices, expected.indices)
    }

    func testStaleCameraDiscardsEvenFinishedChunksAndCannotResume() {
        let fields = plan([rectangle(1, 1, 21, 21), rectangle(550, 1, 570, 21)])
        for limit in [0, 5, fields.edges.count] {
            var polls = 0
            let stale = fields.build(memoryBudgetBytes: .max, currentCameraGeneration: {
                defer { polls += 1 }
                return polls < limit ? 7 : 8
            }, timeExpired: { false })
            XCTAssertEqual(stale.stopReason, .staleCameraGeneration)
            XCTAssertEqual(stale.cameraGeneration, 7)
            XCTAssertEqual(stale.attemptCount, limit == 0 ? 0 : 2)
            XCTAssertEqual(stale.preparedChunkCount, 0)
            XCTAssertTrue(stale.batches.isEmpty)
            XCTAssertEqual(stale.estimatedMemoryBytes, 0)
            XCTAssertNil(stale.nextEdgeIndex)
        }
    }

    func testLandCoverAndInvalidRingsDoNotInventParcels() {
        let farm = rectangle(-1000, -1000, 1000, 1000)
        let coarse = Plan(areas: [farm], detail: .landCover, cameraGeneration: 7)
        XCTAssertTrue(coarse.edges.isEmpty)
        let result = build(coarse, bytes: 0)
        XCTAssertEqual(result.stopReason, .completed)
        XCTAssertEqual(result.attemptCount, 0)
        XCTAssertTrue(result.batches.isEmpty)
        let grass = Area(cover: .grass, rings: farm.rings, bounds: farm.bounds)
        let broken = area([.init(x: 1, z: 1), .init(x: .nan, z: 1), .init(x: 3, z: 3), .init(x: 3, z: 1)])
        XCTAssertTrue(plan([grass, broken, rectangle(1, 1, 1.001, 3), area([])]).edges.isEmpty)
    }

    func testClearanceChecksWholeStripAndRespectsGroundHeight() {
        let fields = plan([rectangle(1, 1, 21, 21)])
        let track = Map3DTrackClearance.Grid(tracks: [([Map3DPoint(11, 0, -5), Map3DPoint(11, 0, 5)], false)])
        func raised(_ height: Float) -> Plan.Result {
            fields.build(memoryBudgetBytes: .max, currentCameraGeneration: { 7 }, timeExpired: { false },
                         clearance: track, ground: { _, _ in height })
        }
        let low = raised(0)
        XCTAssertEqual(low.batches.first?.mesh.triangleCount, 6)
        XCTAssertEqual(low.estimatedMemoryBytes, 3 * Plan.bytesPerEdge)
        XCTAssertEqual(raised(10).batches.first?.mesh.triangleCount, 8)
    }
}
