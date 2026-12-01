import Foundation
import GameCore
import XCTest
@testable import GamePresentation

/// Regression tests for the 0.6.0 (156) THSR 700T tail-car drift bug:
/// - Gliding at high speed on a slope left the tail car past `Map3DTrains.Heights`'s
///   tick-end body reach, clamping its elevation to stale track ahead.
/// - `Map3DTrains.Heights.height(of:x:y:)` snapped to the nearest discrete vertex
///   instead of interpolating linearly along segments.
/// - `TrainTrackReach.behind` (40 m) was too short for a 12-car 700T in saves
///   without real car lengths (`carPitch == 16 m`), forcing the tail car to extend
///   in a straight line off curves.
final class Map3DTHSR700TTailAlignmentTests: XCTestCase {
    private static let units = Double(WorldCoordinate.unitsPerMetre)
    private var pack: Map3DModelPack { .standard }

    /// Builds a 2,000 m straight sloped edge from x = 0 (z = 0) to x = 2,000 m (z = 30 m),
    /// returning the world, the edge ID, and a 12-car THSR 700T train.
    private func makeSlopedHighSpeedWorld(realCarLengths: Bool = true) throws -> (GameWorld, TrackEdgeID, TrainID) {
        var world = try makeWorld(width: 160_000, height: 32_768, balance: 100_000_000)
        world.setRealCarLengths(realCarLengths)
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 6_400, y: 16_384, z: 0))
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 6_400 + 2_000 * WorldCoordinate.unitsPerMetre, y: 16_384, z: 30 * WorldCoordinate.unitsPerMetre))
        let edge = try world.buildTrackEdge(from: start, to: end, structure: .elevated, gauge: .shinkansen)
        // Even TrainID (rawValue 2) ensures Map3DTrainSet.variant stays on the 700T ("highSpeed").
        _ = try world.purchaseTrain(named: "Placeholder", as: .highSpeed)
        let train = try world.purchaseTrain(named: "THSR 700T", as: .highSpeed).id
        try world.setTrainCars(train, to: Map3DTHSR700T.cars)
        return (world, edge, train)
    }

    func testTwelveCar700TOnSlopedStraightTrackKeepsTailAlignedWhileGliding() throws {
        var (world, edge, train) = try makeSlopedHighSpeedWorld(realCarLengths: true)
        let u = WorldCoordinate.unitsPerMetre
        // Place the train at 700 m (its tick-end position) so heights.bodies[train] ends
        // around 400 m, then build a 300 m high-speed glide run (400 m -> 700 m).
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 700 * u))
        let motion1 = TrainMotion(world: world, time: 1)
        let run1 = try XCTUnwrap(motion1.runs.first { $0.train == train })
        let heights = Map3DTrains.Heights(world: world)
        let scene = Map3DScene(world: world)

        // Construct a gliding TrainMotion where the train covers 400 m -> 700 m (lag = 300 m)
        // along the sloped edge so at progress = 0 the tail car sits at x = 100 m, well behind
        // heights.bodies[train] (which only extends back to ~380 m).
        let startCoord = WorldCoordinate(x: 6_400, y: 16_384, z: 0)
        let endCoord = WorldCoordinate(x: 6_400 + 2_000 * u, y: 16_384, z: 30 * u)
        let headNow = WorldCoordinate(x: 6_400 + 700 * u, y: 16_384, z: Int64((700.0 * 30.0 / 2_000.0) * Self.units))
        let glidingTrail = TrainMotion.Trail([TrainMotion.Point(headNow), TrainMotion.Point(startCoord)])
        let aheadTrail = TrainMotion.Trail([TrainMotion.Point(headNow), TrainMotion.Point(endCoord)])
        let glidingRun = TrainMotion.Run(
            train: train, look: run1.look, isHighSpeed: true, livery: run1.livery,
            trail: glidingTrail, lag: 300 * Self.units, length: run1.length, carPitch: run1.carPitch,
            heading: TrainMotion.Point(x: 1, y: 0), aheadTrail: aheadTrail, bodyEnd: glidingTrail.length
        )
        let glidingMotion = motion1.replacing(runs: [glidingRun])

        let expectedGrade: Float = 30.0 / 2_000.0
        let trackZ = scene.point(worldX: 6_400, worldY: 16_384, height: 0).z
        let trackStartX = scene.point(worldX: 6_400, worldY: 16_384, height: 0).x

        for progress in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let eye = scene.point(worldX: 6_400 + (400 + 300 * progress) * Self.units, worldY: 16_384, height: 10 * Self.units) + Map3DPoint(0, 60, 0)
            let frame = Map3DTrains.frame(glidingMotion, progress: progress, heights: heights, in: scene, models: pack, eye: eye)
            XCTAssertEqual(frame.instances.count, 12, "progress \(progress): all 12 cars rendered")
            XCTAssertEqual(pack.models[frame.instances[0].model].name, "set-highSpeed-head")
            XCTAssertEqual(pack.models[frame.instances[11].model].name, "set-highSpeed-tail")

            for (index, instance) in frame.instances.enumerated() {
                let t = instance.transform
                let fx = t[0], fy = t[1], fz = t[2]
                let fLen = (fx * fx + fy * fy + fz * fz).squareRoot()
                let horiz = (fx * fx + fz * fz).squareRoot()
                XCTAssertGreaterThan(fLen, 0.9, "car \(index) at progress \(progress)")
                XCTAssertEqual(fy / horiz, expectedGrade, accuracy: 0.001, "car \(index) pitch at progress \(progress)")
                XCTAssertEqual(fz / fLen, 0, accuracy: 0.001, "car \(index) lateral yaw at progress \(progress)")

                let ox = t[12], oy = t[13], oz = t[14]
                XCTAssertEqual(oz, trackZ, accuracy: 0.05, "car \(index) lateral offset at progress \(progress)")
                let alongMetres = ox - trackStartX
                let expectedY = alongMetres * expectedGrade + Map3DScene.railLift
                XCTAssertEqual(oy, expectedY, accuracy: 0.05, "car \(index) elevation at progress \(progress)")
            }
        }
    }

    func testTwelveCar700TOnDownhillSlopeKeepsTailPitchMatched() throws {
        var (world, edge, train) = try makeSlopedHighSpeedWorld(realCarLengths: true)
        let u = WorldCoordinate.unitsPerMetre
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .backward), offset: 1_200 * u))
        let motion = TrainMotion(world: world, time: 0)
        let heights = Map3DTrains.Heights(world: world)
        let scene = Map3DScene(world: world)
        let eye = scene.point(worldX: 6_400 + 800 * Self.units, worldY: 16_384, height: 12 * Self.units) + Map3DPoint(0, 60, 0)
        let frame = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: eye)

        XCTAssertEqual(frame.instances.count, 12)
        XCTAssertEqual(pack.models[frame.instances[0].model].name, "set-highSpeed-head")
        XCTAssertEqual(pack.models[frame.instances[11].model].name, "set-highSpeed-tail")
        let expectedGrade: Float = -30.0 / 2_000.0
        for (index, instance) in frame.instances.enumerated() {
            let t = instance.transform
            let horiz = (t[0] * t[0] + t[2] * t[2]).squareRoot()
            XCTAssertEqual(t[1] / horiz, expectedGrade, accuracy: 0.001, "downhill car \(index) pitch")
        }
    }

    func testHeightsLookupInterpolatesLinearlyAlongSlopedSegments() throws {
        var (world, edge, train) = try makeSlopedHighSpeedWorld(realCarLengths: true)
        let u = WorldCoordinate.unitsPerMetre
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 1_000 * u))
        let heights = Map3DTrains.Heights(world: world)

        // Probe intermediate points along the sloped body (between 750 m and 1,000 m):
        // heights must vary smoothly rather than snapping to discrete vertices.
        for metres in [750.0, 812.5, 875.0, 937.5, 1_000.0] {
            let x = 6_400.0 + metres * Self.units
            let expectedZ = (metres / 2_000.0) * 30.0 * Self.units
            XCTAssertEqual(heights.height(of: train, x: x, y: 16_384), expectedZ, accuracy: 2.0, "interpolated z at \(metres) m")
        }
    }

    func testTwelveCar700TOnCurveStaysOnTrackWithoutRealCarLengths() throws {
        var world = try makeWorld(width: 128_000, height: 128_000, balance: 100_000_000)
        world.setRealCarLengths(false)
        let u = WorldCoordinate.unitsPerMetre
        // Tangent-continuous quarter-circle curve e1 (radius 80 m, north -> east) joined
        // smoothly at n1 to straight eastward edge e2 (300 m).
        let r: Int64 = 80 * u
        let k: Int64 = r * 5523 / 10_000
        let p0 = WorldCoordinate(x: 10_000, y: 20_000 + r)
        let p1 = WorldCoordinate(x: 10_000 + r, y: 20_000)
        let p2 = WorldCoordinate(x: 10_000 + r + 300 * u, y: 20_000)
        let n0 = try world.buildTrackNode(at: p0)
        let n1 = try world.buildTrackNode(at: p1)
        let n2 = try world.buildTrackNode(at: p2)
        let e1 = try world.buildTrackEdge(
            from: n0, to: n1,
            curve: .cubic(PlanPoint(x: p0.x, y: p0.y - k), PlanPoint(x: p1.x - k, y: p1.y)),
            gauge: .shinkansen
        )
        let e2 = try world.buildTrackEdge(from: n1, to: n2, gauge: .shinkansen)

        _ = try world.purchaseTrain(named: "Placeholder", as: .highSpeed)
        let train = try world.purchaseTrain(named: "Legacy 700T", as: .highSpeed).id
        try world.setTrainCars(train, to: Map3DTHSR700T.cars)
        // Head 180 m into e2 so train.length (176 m) fits on e2, while the drawn 12-car 700T
        // (240 m, lead 10 m -> 230 m behind head) reaches ~50 m back onto curved e1 past n1.
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: e2, direction: .forward), offset: 180 * u))

        let placed = try XCTUnwrap(world.train(id: train))
        XCTAssertGreaterThanOrEqual(TrainTrackReach.behind(for: placed), 64 * u, "behind reach must cover legacy 12-car overhang")

        let motion = TrainMotion(world: world, time: 0)
        let run = try XCTUnwrap(motion.runs.first { $0.train == train })
        let heights = Map3DTrains.Heights(world: world)
        let laid = Map3DTrains.cars(of: run, progress: 1, heights: heights, models: pack)
        XCTAssertEqual(laid.cars.count, 12)
        // The tail car's back end (~50 m onto e1) must lie on curved e1 (curving south to
        // y ~ 20_000 + 15.1*u), not projected straight back along e2 (y == 20_000).
        let tailBack = try XCTUnwrap(laid.cars.last?.last)
        let e1Geometry = try XCTUnwrap(world.trackGeometry(of: e1))
        let e1Trail = TrainMotion.Trail(e1Geometry.points.map(TrainMotion.Point.init))
        let located = try XCTUnwrap(e1Trail.locate(tailBack))
        XCTAssertLessThan(located.error, Self.units, "tail car back end stays on curved e1 track")
        XCTAssertGreaterThan(tailBack.y, 20_000 + 12 * Self.units, "tail car curves south along e1")
        XCTAssertLessThan(tailBack.x, Double(p1.x) - 40 * Self.units, "tail car follows e1 westward")
    }
}
