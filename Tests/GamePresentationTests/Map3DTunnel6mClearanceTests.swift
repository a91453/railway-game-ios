import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1753: two tunnels or underground stations stacked 6 m apart
/// (decision 1709) are drawn with the stacked profile, the lower roof
/// 5.1 m over its rails and the upper floor 0.8 m under its own, so
/// nothing of one reaches into the other; 8 m apart and alone they keep
/// the standard profile (roof 6 m over, floor 1.2 m under).
@MainActor
final class Map3DTunnel6mClearanceTests: XCTestCase {
    typealias Builder = Map3DScene.Builder
    typealias Stations = Map3DUndergroundStations

    /// The tallest train drawn, with its pantograph (the 787's), and the
    /// envelope a portal keeps clear: the lowered roof stays over both.
    private static let trainEnvelope: Float = max(4.85, Builder.portalTrackClearanceAbove)

    private func emptyWorld() throws -> GameWorld {
        try GameWorld(bounds: WorldBounds(width: 81_920, height: 32_768),
                      economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
    }

    /// A level tunnel along x from `from` to `to` at plan `y`, `z` units
    /// under the ground.
    @discardableResult
    private func tunnel(_ world: inout GameWorld, y: Int64, z: Int64, from: Int64 = 12_288, to: Int64 = 61_440) throws -> TrackEdgeID {
        let a = try world.buildTrackNode(at: WorldCoordinate(x: from, y: y, z: z))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: to, y: y, z: z))
        return try world.buildTrackEdge(from: a, to: b, structure: .tunnel)
    }

    /// A station of one side platform on `edge` (a tunnel from x = 480 m).
    private func station(_ world: inout GameWorld, _ name: String, on edge: TrackEdgeID, y: Int64) throws {
        let station = try world.buildStation(named: name, at: PlanPoint(x: 40_000, y: y))
        try world.addTrackPlatform(station.id, on: edge, from: 40 * 64, to: 260 * 64)
    }

    /// The rails' height in the scene of a track `z` units down.
    private func rails(_ z: Int64) -> Float {
        Float(z) / Float(WorldCoordinate.unitsPerMetre) + Map3DScene.railLift
    }

    /// Every vertex of the scene between plan `y0` and `y1` and from
    /// x = `x0` to `x1` (world units).
    private func vertices(_ scene: Map3DScene, x: ClosedRange<Double>, y: ClosedRange<Double>) -> [Map3DVertex] {
        let low = scene.point(worldX: x.lowerBound, worldY: y.lowerBound, height: 0)
        let high = scene.point(worldX: x.upperBound, worldY: y.upperBound, height: 0)
        return scene.chunks.flatMap(\.mesh.vertices).filter {
            $0.x >= low.x && $0.x <= high.x && $0.z >= low.z && $0.z <= high.z
        }
    }

    private func linings(_ vertices: [Map3DVertex]) -> [Float] {
        vertices.filter { $0.color == Map3DPalette.tunnelLining }.map(\.y)
    }

    /// Nothing of either level in the gap between the lower's roof and
    /// the upper's floor where the two overlap seen from above
    /// (`overlap`); the roof and floor drawn at the stacked profile
    /// (`vertices`, which reach their corners).
    private func assertNoOverlap(_ vertices: [Map3DVertex], overlap: [Map3DVertex]? = nil, lower: Float, upper: Float,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let ceiling = lower + Builder.stackedCrown, floor = upper - Builder.stackedFloor
        XCTAssertLessThan(ceiling, floor, "the lower roof under the upper floor", file: file, line: line)
        XCTAssertFalse((overlap ?? vertices).isEmpty, file: file, line: line)
        let inGap = (overlap ?? vertices).filter { $0.y > ceiling + 0.001 && $0.y < floor - 0.001 }
        XCTAssertTrue(inGap.isEmpty, "between the levels: \(inGap.prefix(4).map { ($0.x, $0.y, $0.z, $0.color) })", file: file, line: line)
        XCTAssertTrue(linings(vertices).contains { abs($0 - ceiling) < 0.01 }, "the lower roof is drawn", file: file, line: line)
        XCTAssertTrue(linings(vertices).contains { abs($0 - floor) < 0.01 }, "the upper floor is drawn", file: file, line: line)
        let shared = linings(overlap ?? vertices)
        XCTAssertFalse(shared.contains { abs($0 - (lower + Builder.boreCrown)) < 0.01 }, "no standard lower roof", file: file, line: line)
        XCTAssertFalse(shared.contains { abs($0 - (upper - Builder.boreFloor)) < 0.01 }, "no standard upper floor", file: file, line: line)
    }

    func testTheStackedProfileFitsSixMetresAndTheTrains() {
        XCTAssertLessThan(Builder.stackedFloor + Builder.stackedCrown, 6, "the stacked profile fits between rails 6 m apart")
        XCTAssertGreaterThanOrEqual(6 - Builder.stackedFloor - Builder.stackedCrown, 0.05, "with a clean gap, no shared faces")
        XCTAssertGreaterThan(Builder.stackedCrown, Self.trainEnvelope, "the lowered roof over the tallest train")
        XCTAssertGreaterThan(Builder.stackedCrown - Builder.platformHeight, Map3DTrains.carHeight, "and over a car at the platform")
        let wires = Map3DScene.Builder.LowBridge(from: 0, to: 0, room: Builder.stackedCrown)
        XCTAssertGreaterThanOrEqual(wires.contact, Builder.lowestContact, "the wires still over a pantograph")
        XCTAssertLessThan(wires.messenger, Builder.stackedCrown, "and under the roof")
        XCTAssertGreaterThan(Builder.boreFloor + Builder.boreCrown, 6, "the standard profile would not fit")
        XCTAssertLessThan(Builder.boreFloor + Builder.boreCrown, Builder.closeStack)
        XCTAssertTrue(Builder.isStacked(rise: 6))
        XCTAssertTrue(Builder.isStacked(rise: -6))
        XCTAssertFalse(Builder.isStacked(rise: 8), "8 m apart is not close")
        XCTAssertFalse(Builder.isStacked(rise: 0.5), "at one level is not stacked")
    }

    /// Tunnel over tunnel, 6 m apart and 2 m apart in plan.
    func testTunnelOverTunnelAtSixMetresDoesNotOverlap() throws {
        var world = try emptyWorld()
        try tunnel(&world, y: 16_384, z: -1_664)
        try tunnel(&world, y: 16_512, z: -1_280)
        let scene = Map3DScene(world: world)
        let lower = rails(-1_664), upper = rails(-1_280)
        let band = vertices(scene, x: 20_000...55_000, y: 16_320...16_576)
        assertNoOverlap(band, lower: lower, upper: upper)
        XCTAssertTrue(linings(band).contains { abs($0 - (lower - Builder.boreFloor)) < 0.01 }, "the lower floor as before")
        XCTAssertTrue(linings(band).contains { abs($0 - (upper + Builder.boreCrown)) < 0.01 }, "the upper roof as before")
        // Every lining at one of the four levels.
        let levels = [lower - Builder.boreFloor, lower + Builder.stackedCrown, upper - Builder.stackedFloor, upper + Builder.boreCrown]
        let stray = linings(band).filter { y in !levels.contains { abs($0 - y) < 0.01 } }
        XCTAssertTrue(stray.isEmpty, "linings off the four levels: \(stray.prefix(4))")
    }

    /// Station over station, at 13 m and 19 m down.
    func testStationOverStationAtSixMetresDoesNotOverlap() throws {
        var world = try emptyWorld()
        let lowerEdge = try tunnel(&world, y: 16_384, z: -1_216, from: 30_720)
        let upperEdge = try tunnel(&world, y: 16_512, z: -832, from: 30_720)
        try station(&world, "Lower", on: lowerEdge, y: 16_200)
        try station(&world, "Upper", on: upperEdge, y: 16_700)
        let scene = Map3DScene(world: world)
        let stations = Stations(world.railwaySnapshot(), point: scene.point, cover: scene.trackCover)
        XCTAssertEqual(stations.boxes.count, 2)
        let lower = rails(-1_216), upper = rails(-832)
        let lowerBox = try XCTUnwrap(stations.boxes.first { abs($0.path[0].y - lower) < 0.5 })
        let upperBox = try XCTUnwrap(stations.boxes.first { abs($0.path[0].y - upper) < 0.5 })
        XCTAssertEqual(lowerBox.stacked, Stations.Stacking(above: true, below: false))
        XCTAssertEqual(upperBox.stacked, Stations.Stacking(above: false, below: true))
        assertNoOverlap(vertices(scene, x: 30_000...50_000, y: 15_900...16_900),
                        overlap: vertices(scene, x: 30_000...50_000, y: 16_320...16_576), lower: lower, upper: upper)
    }

    /// A tunnel 6 m under a station, and a tunnel 6 m over one. The
    /// longer tunnel runs on, standard, past the shorter track's end
    /// (x = 480 m), so the shared part is looked at from 500 m.
    func testTunnelAndStationStackedAtSixMetresDoNotOverlap() throws {
        var world = try emptyWorld()
        try tunnel(&world, y: 16_384, z: -1_216)
        let upperEdge = try tunnel(&world, y: 16_512, z: -832, from: 30_720)
        try station(&world, "Upper", on: upperEdge, y: 16_700)
        let scene = Map3DScene(world: world)
        let stations = Stations(world.railwaySnapshot(), point: scene.point, cover: scene.trackCover)
        XCTAssertEqual(stations.boxes.map(\.stacked), [Stations.Stacking(above: false, below: true)])
        assertNoOverlap(vertices(scene, x: 30_000...50_000, y: 15_900...16_900),
                        overlap: vertices(scene, x: 32_000...50_000, y: 16_320...16_576), lower: rails(-1_216), upper: rails(-832))

        var over = try emptyWorld()
        let lowerEdge = try tunnel(&over, y: 16_384, z: -1_216, from: 30_720)
        try tunnel(&over, y: 16_512, z: -832)
        try station(&over, "Lower", on: lowerEdge, y: 16_200)
        let overScene = Map3DScene(world: over)
        let overStations = Stations(over.railwaySnapshot(), point: overScene.point, cover: overScene.trackCover)
        XCTAssertEqual(overStations.boxes.map(\.stacked), [Stations.Stacking(above: true, below: false)])
        assertNoOverlap(vertices(overScene, x: 30_000...50_000, y: 15_900...16_900),
                        overlap: vertices(overScene, x: 32_000...50_000, y: 16_320...16_576), lower: rails(-1_216), upper: rails(-832))
    }

    /// 8 m apart, tunnels and stations keep the standard profile.
    func testEightMetresApartKeepsTheStandardProfile() throws {
        var world = try emptyWorld()
        try tunnel(&world, y: 16_384, z: -1_792)
        try tunnel(&world, y: 16_512, z: -1_280)
        let scene = Map3DScene(world: world)
        let lower = rails(-1_792), upper = rails(-1_280)
        let band = linings(vertices(scene, x: 20_000...55_000, y: 16_320...16_576))
        for level in [lower - Builder.boreFloor, lower + Builder.boreCrown, upper - Builder.boreFloor, upper + Builder.boreCrown] {
            XCTAssertTrue(band.contains { abs($0 - level) < 0.01 }, "a lining at \(level)")
        }
        XCTAssertFalse(band.contains { abs($0 - (lower + Builder.stackedCrown)) < 0.01 })
        XCTAssertFalse(band.contains { abs($0 - (upper - Builder.stackedFloor)) < 0.01 })

        var stacked = try emptyWorld()
        let lowerEdge = try tunnel(&stacked, y: 16_384, z: -1_344, from: 30_720)
        let upperEdge = try tunnel(&stacked, y: 16_512, z: -832, from: 30_720)
        try station(&stacked, "Lower", on: lowerEdge, y: 16_200)
        try station(&stacked, "Upper", on: upperEdge, y: 16_700)
        let stackedScene = Map3DScene(world: stacked)
        let stations = Stations(stacked.railwaySnapshot(), point: stackedScene.point, cover: stackedScene.trackCover)
        XCTAssertEqual(stations.boxes.count, 2)
        XCTAssertTrue(stations.boxes.allSatisfy { $0.stacked == Stations.Stacking() }, "8 m apart, neither is stacked")
        let boxes = linings(vertices(stackedScene, x: 30_000...50_000, y: 15_900...16_900))
        XCTAssertTrue(boxes.contains { abs($0 - (rails(-1_344) + Stations.ceiling)) < 0.01 }, "the lower ceiling as before")
        XCTAssertTrue(boxes.contains { abs($0 - (rails(-832) - Stations.floor)) < 0.01 }, "the upper floor as before")
    }

    /// A tunnel alone keeps the standard bore.
    func testALoneTunnelKeepsTheStandardBore() throws {
        var world = try emptyWorld()
        try tunnel(&world, y: 16_384, z: -1_280)
        let scene = Map3DScene(world: world)
        let rail = rails(-1_280)
        let band = linings(vertices(scene, x: 20_000...55_000, y: 16_320...16_448))
        XCTAssertTrue(band.contains { abs($0 - (rail + Builder.boreCrown)) < 0.01 })
        XCTAssertTrue(band.contains { abs($0 - (rail - Builder.boreFloor)) < 0.01 })
        XCTAssertTrue(band.allSatisfy { abs($0 - (rail + Builder.boreCrown)) < 0.01 || abs($0 - (rail - Builder.boreFloor)) < 0.01 })
    }
}
