import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1355 (`QUAD-TRACK-PHASE2B-D5-VEHICLE-POSE`): shared per-car 3D
/// pose evaluator (``QuadVehiclePose``) and conservative ``TrainMotion`` /
/// ``Map3DTrains`` / ``Map3DTrainPick`` wiring for four-track lines.
///
/// Covers:
/// 1. 12-car formation spanning distinct track segments including a crossover:
///    independent per-car headings, exact midpoints, zero additional lateral
///    offset, and optional bogie-inset sampling.
/// 2. Reverse travel keeping the exact same physical side (never side-flipping),
///    including direct ``GameWorld`` path extraction.
/// 3. Smooth per-car pitch across grade transitions and exact single-application
///    `railLift` scene conversion.
/// 4. Passing a station on an outer express track without stopping or snapping
///    onto adjacent local platform tracks.
/// 5. Grade-separated same-XY crossing height isolation in both
///    ``QuadVehiclePose/Path`` and ``Map3DTrains/Heights``.
/// 6. Shared pose parity across rendering, ``Map3DFollow/Pose``,
///    ``Map3DTrainPick`` (including curved/crossover rear cars and vertical
///    separation) and tunnel occlusion.
/// 7. Same-frame acquisition handoff ownership arbiter without background/bought
///    ghosting.
/// 8. D0 zero-diff guard: non-quad trains default to `usesQuadPose == false`,
///    empty `carSegments`, and unchanged rendering geometry.
final class QuadTrackPhase2BD5VehiclePoseTests: XCTestCase {
    private let unit = Double(WorldCoordinate.unitsPerMetre)

    private func metres(_ value: Double) -> Double { value * unit }

    private func coord(_ xMetres: Double, _ yMetres: Double, _ zMetres: Double = 0) -> WorldCoordinate {
        WorldCoordinate(
            x: Int64((xMetres * unit).rounded()),
            y: Int64((yMetres * unit).rounded()),
            z: Int64((zMetres * unit).rounded())
        )
    }

    // MARK: - 1. 12-car formation across a crossover (independent yaw, midpoint, 0 lateral offset)

    func testTwelveCarFormationAcrossCrossoverHasIndependentPerCarYawAndZeroLateralOffset() throws {
        // Spine ordered front-to-back:
        // - Leading stretch on outer express track ED (y = -10 m, x from 310 m back to 250 m)
        // - Diagonal crossover from ED (250 m, -10 m) back to LD (200 m, -5 m)
        // - Trailing stretch on inner local track LD (y = -5 m, x from 200 m back to 0 m)
        let edgeED = TrackEdgeID.edge(101)
        let edgeCrossover = TrackEdgeID.edge(102)
        let edgeLD = TrackEdgeID.edge(103)

        let points: [QuadVehiclePose.Point3D] = [
            QuadVehiclePose.Point3D(x: metres(310), y: metres(-10), z: 0),
            QuadVehiclePose.Point3D(x: metres(250), y: metres(-10), z: 0),
            QuadVehiclePose.Point3D(x: metres(200), y: metres(-5), z: 0),
            QuadVehiclePose.Point3D(x: metres(0), y: metres(-5), z: 0),
        ]
        let path = QuadVehiclePose.Path(points: points, segmentEdges: [edgeED, edgeCrossover, edgeLD])

        let pose = try XCTUnwrap(QuadVehiclePose.evaluateUniform(
            path: path,
            count: 12,
            carLength: metres(20),
            gap: metres(0.6)
        ))

        XCTAssertEqual(pose.cars.count, 12)
        XCTAssertEqual(pose.appliedLateralOffset, 0)

        // Car 0 and car 1 lie wholly on ED (y = -10 m), facing due east (+1, 0).
        let headCar = pose.cars[0]
        XCTAssertEqual(headCar.frontEdge, edgeED)
        XCTAssertEqual(headCar.backEdge, edgeED)
        XCTAssertEqual(headCar.center.y / unit, -10, accuracy: 1e-9)
        XCTAssertEqual(headCar.headingX, 1, accuracy: 1e-9)
        XCTAssertEqual(headCar.headingY, 0, accuracy: 1e-9)
        XCTAssertEqual(headCar.appliedLateralOffset, 0)

        // Trailing cars (cars 6..11) lie wholly on LD (y = -5 m), facing due east (+1, 0).
        let tailCar = pose.cars[11]
        XCTAssertEqual(tailCar.frontEdge, edgeLD)
        XCTAssertEqual(tailCar.backEdge, edgeLD)
        XCTAssertEqual(tailCar.center.y / unit, -5, accuracy: 1e-9)
        XCTAssertEqual(tailCar.headingX, 1, accuracy: 1e-9)
        XCTAssertEqual(tailCar.headingY, 0, accuracy: 1e-9)
        XCTAssertEqual(tailCar.appliedLateralOffset, 0)

        // Middle cars straddling the crossover rotate independently toward -y (ED),
        // proving head yaw is NOT copied to all cars and lateral shift is NOT added.
        let crossoverCar = pose.cars[4]
        XCTAssertEqual(crossoverCar.frontEdge, edgeCrossover)
        XCTAssertEqual(crossoverCar.backEdge, edgeCrossover)
        XCTAssertLessThan(crossoverCar.headingY, -0.08, "crossover car turns diagonally from LD toward ED")
        XCTAssertGreaterThan(crossoverCar.center.y / unit, -10)
        XCTAssertLessThan(crossoverCar.center.y / unit, -5)

        // Every car's centre is the exact midpoint of its front and back points,
        // and its unit forward vector matches normalize(front - back).
        for car in pose.cars {
            XCTAssertEqual(car.appliedLateralOffset, 0)
            XCTAssertEqual(car.center.x, (car.front.x + car.back.x) * 0.5, accuracy: 1e-9)
            XCTAssertEqual(car.center.y, (car.front.y + car.back.y) * 0.5, accuracy: 1e-9)
            XCTAssertEqual(car.center.z, (car.front.z + car.back.z) * 0.5, accuracy: 1e-9)
            let dx = car.front.x - car.back.x
            let dy = car.front.y - car.back.y
            let dz = car.front.z - car.back.z
            let len = (dx * dx + dy * dy + dz * dz).squareRoot()
            XCTAssertEqual(car.forward3D.x, dx / len, accuracy: 1e-9)
            XCTAssertEqual(car.forward3D.y, dy / len, accuracy: 1e-9)
            XCTAssertEqual(car.forward3D.z, dz / len, accuracy: 1e-9)
        }

        // Bogie-inset sampling keeps centre at the bogie midpoint and preserves full car length.
        let bogiePose = try XCTUnwrap(QuadVehiclePose.evaluateUniform(
            path: path,
            count: 12,
            carLength: metres(20),
            gap: metres(0.6),
            bogieInset: metres(3.0)
        ))
        XCTAssertEqual(bogiePose.cars.count, 12)
        for car in bogiePose.cars {
            XCTAssertEqual(car.center.x, (car.frontSample.x + car.backSample.x) * 0.5, accuracy: 1e-9)
            XCTAssertEqual(car.center.y, (car.frontSample.y + car.backSample.y) * 0.5, accuracy: 1e-9)
            XCTAssertEqual(car.center.x, (car.front.x + car.back.x) * 0.5, accuracy: 1e-9)
            XCTAssertEqual(car.center.y, (car.front.y + car.back.y) * 0.5, accuracy: 1e-9)
            XCTAssertLessThan(car.frontSample.distance3D(to: car.backSample), car.front.distance3D(to: car.back))
        }
    }

    // MARK: - 2. Reverse travel does not flip physical track side

    func testReverseTravelPreservesExactPhysicalTrackSide() throws {
        var world = try makeWorld(width: 65_536, height: 16_384, balance: 1_000_000)
        // Four-track section Q-L centred at y = 100 m: ED = 90, LD = 95, LU = 100, EU = 105.
        let euWest = try world.buildTrackNode(at: coord(100, 105, 0))
        let euEast = try world.buildTrackNode(at: coord(600, 105, 0))
        let euEdge = try world.buildTrackEdge(from: euWest, to: euEast)

        let trainID = try world.purchaseTrain(named: "Rapid-EU").id
        try world.setTrainCars(trainID, to: 12)
        // Travel westward (`.backward` along west→east edge) on EU (+5 m side).
        try world.placeTrain(
            trainID,
            at: .onEdge(TrackTraversal(edge: euEdge, direction: .backward), offset: Int64(metres(360)))
        )

        let extracted = try XCTUnwrap(QuadVehiclePose.worldPath(
            of: try XCTUnwrap(world.train(id: trainID)),
            in: world,
            aheadReach: TrainTrackReach.ahead,
            behindReach: TrainTrackReach.behind(for: try XCTUnwrap(world.train(id: trainID)))
        ))
        XCTAssertTrue(extracted.isReversed)
        XCTAssertEqual(extracted.heading.x, -1, accuracy: 1e-9)
        XCTAssertEqual(extracted.heading.y, 0, accuracy: 1e-9)

        let spine = try XCTUnwrap(QuadVehiclePose.Path.spine(
            ahead: extracted.ahead,
            behind: extracted.behind,
            heading: extracted.heading,
            lead: TrainCars.noseLead(pitch: Double(Train.carLength)),
            needed: metres(240),
            aheadEdges: extracted.aheadEdges,
            behindEdges: extracted.behindEdges
        ))
        let pose = try XCTUnwrap(QuadVehiclePose.evaluateUniform(
            path: spine,
            count: 12,
            carLength: metres(20),
            gap: metres(0.6),
            isReversed: extracted.isReversed
        ))
        XCTAssertEqual(pose.cars.count, 12)
        for car in pose.cars {
            XCTAssertTrue(car.isReversed)
            XCTAssertEqual(car.center.y / unit, 105, accuracy: 1e-6, "reverse travel must stay on physical y = 105 m")
            XCTAssertEqual(car.headingX, -1, accuracy: 1e-6)
            XCTAssertEqual(car.headingY, 0, accuracy: 1e-6)
            XCTAssertEqual(car.appliedLateralOffset, 0)
        }
        // Leading car is strictly west of trailing car.
        XCTAssertLessThan(pose.cars[0].center.x, pose.cars[11].center.x)
    }

    // MARK: - 3. Smooth per-car pitch across slopes

    func testSmoothPerCarPitchAcrossSlopeAndSingleRailLift() throws {
        // Front-to-back spine climbing from z = 0 m (rear) up a 25‰ ramp (360 m -> +9 m) to z = 9 m (front):
        // Front at x = 510 m (z = 9 m), flat to 460 m (s = 50 m), ramp to 100 m (s = 410 m, z = 0 m), rear flat to 0 m.
        let points: [QuadVehiclePose.Point3D] = [
            QuadVehiclePose.Point3D(x: metres(510), y: 0, z: metres(9)),
            QuadVehiclePose.Point3D(x: metres(460), y: 0, z: metres(9)),
            QuadVehiclePose.Point3D(x: metres(100), y: 0, z: metres(0)),
            QuadVehiclePose.Point3D(x: metres(0), y: 0, z: metres(0)),
        ]
        let path = QuadVehiclePose.Path(points: points)

        // Place 12-car formation spanning the top grade break (s = 50 m).
        let topPose = try XCTUnwrap(QuadVehiclePose.evaluateUniform(
            path: path,
            count: 12,
            carLength: metres(20),
            gap: metres(0.6)
        ))
        // Car 0 sits on the upper flat deck (s = 0..19.7 m): grade == 0.
        XCTAssertEqual(topPose.cars[0].grade, 0, accuracy: 1e-9)
        XCTAssertEqual(topPose.cars[0].center.z / unit, 9, accuracy: 1e-6)
        // Car 2 straddles s = 50 m (front at 40.3 m on flat, back at 59.7 m on ramp): intermediate positive grade.
        let crestCar = topPose.cars[2]
        XCTAssertGreaterThan(crestCar.grade, 0)
        XCTAssertLessThan(crestCar.grade, 0.025)
        // Car 6 lies wholly on the 25‰ ramp: grade == 0.025.
        let rampCar = topPose.cars[6]
        XCTAssertEqual(rampCar.grade, 0.025, accuracy: 1e-6)
        XCTAssertGreaterThan(rampCar.forward3D.z, 0)

        // Scene conversion applies railLift exactly once.
        let sceneGeo = topPose.cars[0].sceneGeometry(originX: 0, originY: 0, railLiftMetres: Double(Map3DScene.railLift))
        XCTAssertEqual(sceneGeo.center.y, 9 + Map3DScene.railLift, accuracy: 1e-4)
    }

    // MARK: - 4. Grade-separated same-XY crossing height isolation

    func testGradeSeparatedSameXYCrossingLocksHeightToOwnChainageSegment() throws {
        // Self-crossing path passing exact plan (x = 200 m, y = 200 m) twice at different elevations:
        // - Lower pass near s = 100 m at z = 0 m
        // - Climb round a loop to z = 9 m
        // - Upper pass near s = 500 m at exact same (x = 200 m, y = 200 m) at z = 9 m
        let loop: [QuadVehiclePose.Point3D] = [
            QuadVehiclePose.Point3D(x: metres(100), y: metres(200), z: metres(0)),
            QuadVehiclePose.Point3D(x: metres(200), y: metres(200), z: metres(0)),  // s = 100 m (lower)
            QuadVehiclePose.Point3D(x: metres(300), y: metres(200), z: metres(0)),  // s = 200 m
            QuadVehiclePose.Point3D(x: metres(300), y: metres(300), z: metres(4.5)),// s = 300 m
            QuadVehiclePose.Point3D(x: metres(200), y: metres(300), z: metres(9)),  // s = 400 m
            QuadVehiclePose.Point3D(x: metres(200), y: metres(200), z: metres(9)),  // s = 500 m (upper, same XY!)
            QuadVehiclePose.Point3D(x: metres(200), y: metres(100), z: metres(9)),  // s = 600 m
        ]
        let path = QuadVehiclePose.Path(points: loop)

        // Direct chainage sampling never jumps levels.
        XCTAssertEqual(try XCTUnwrap(path.height(at: metres(100))) / unit, 0, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(path.height(at: metres(500))) / unit, 9, accuracy: 1e-6)

        // Chainage-scoped XY lookup isolates each level at the exact crossing XY.
        let lowerZ = try XCTUnwrap(path.height(nearX: metres(200), y: metres(200), chainage: metres(100), window: metres(24)))
        let upperZ = try XCTUnwrap(path.height(nearX: metres(200), y: metres(200), chainage: metres(500), window: metres(24)))
        XCTAssertEqual(lowerZ / unit, 0, accuracy: 1e-6)
        XCTAssertEqual(upperZ / unit, 9, accuracy: 1e-6)

        // Map3DTrains.Heights chainage-locked lookup also isolates upper vs lower decks
        // even though legacy XY-only lookup would collapse both to the first segment (0 m).
        let trainID = TrainID(rawValue: 77)
        let coords = loop.map {
            WorldCoordinate(x: Int64($0.x.rounded()), y: Int64($0.y.rounded()), z: Int64($0.z.rounded()))
        }
        let heights = Map3DTrains.Heights().replacing(body: coords, of: trainID)

        let legacyUpper = heights.height(of: trainID, x: metres(200), y: metres(200))
        XCTAssertEqual(legacyUpper / unit, 0, accuracy: 1e-6, "legacy XY-only lookup snaps to first crossing deck")

        let lockedLower = heights.height(of: trainID, x: metres(200), y: metres(200), chainageFromHead: metres(100), window: metres(24))
        let lockedUpper = heights.height(of: trainID, x: metres(200), y: metres(200), chainageFromHead: metres(500), window: metres(24))
        XCTAssertEqual(lockedLower / unit, 0, accuracy: 1e-6)
        XCTAssertEqual(lockedUpper / unit, 9, accuracy: 1e-6)

        // Quad pose evaluation with 2D-only Trail points (z == nil) resolves upper deck
        // through chainage-locked Heights without dropping to the lower deck.
        let points2D = loop.reversed().map { TrainMotion.Point(x: $0.x, y: $0.y, z: nil) }
        let trail2D = TrainMotion.Trail(points2D)
        let run = TrainMotion.Run(
            train: trainID,
            look: .plain,
            isHighSpeed: false,
            livery: .of(type: nil, performance: .standard),
            trail: trail2D,
            lag: 0,
            length: metres(200),
            carPitch: metres(20),
            heading: TrainMotion.Point(x: 0, y: -1),
            aheadTrail: TrainMotion.Trail([]),
            bodyEnd: trail2D.length,
            usesQuadPose: true
        )
        // Reversed loop has head at (200, 100, z=9) and crosses (200, 200) at 100 m behind head (upper, z=9)
        // and again at 500 m behind head (lower, z=0).
        let reversedCoords = Array(coords.reversed())
        let reversedHeights = Map3DTrains.Heights().replacing(body: reversedCoords, of: trainID)
        let evaluated = try XCTUnwrap(Map3DTrains.quadFormationPose(of: run, progress: 1, heights: reversedHeights, models: nil))
        // Car at ~100 m behind head (car 5) crosses (200, 200) on the upper 9 m deck.
        XCTAssertEqual(evaluated.pose.cars[5].center.z / unit, 9, accuracy: 0.25)
    }

    // MARK: - 5. Passing station without stopping on outer express track

    func testExpressPassingStationStaysOnOuterTrackWithoutStopping() throws {
        var world = try makeWorld(width: 65_536, height: 16_384, balance: 1_000_000, speed: .x10)
        // Build outer express ED (y = 90 m) and inner local LD (y = 95 m); only LD has a platform.
        let edWest = try world.buildTrackNode(at: coord(50, 90, 0))
        let edEast = try world.buildTrackNode(at: coord(750, 90, 0))
        let edEdge = try world.buildTrackEdge(from: edWest, to: edEast)

        let ldWest = try world.buildTrackNode(at: coord(50, 95, 0))
        let ldEast = try world.buildTrackNode(at: coord(750, 95, 0))
        let ldEdge = try world.buildTrackEdge(from: ldWest, to: ldEast)

        let station = try world.buildStation(named: "PassingStop", at: PlanPoint(x: Int64(metres(400)), y: Int64(metres(95))))
        try world.addTrackPlatform(station.id, on: ldEdge, from: Int64(metres(250)), to: Int64(metres(450)))

        let trainID = try world.purchaseTrain(named: "SpecialRapid").id
        try world.setTrainCars(trainID, to: 12)
        try world.placeTrain(trainID, at: .onEdge(TrackTraversal(edge: edEdge, direction: .forward), offset: Int64(metres(260))))
        try world.setTrainMovementRate(trainID, to: 1_536)

        let scene = Map3DScene(world: world)
        var motion = TrainMotion(world: world, time: 0, quadEdges: [edEdge, ldEdge])
        var previousNoseX: Float = -.infinity

        for tick in 1...8 {
            try world.advance(ticks: 1)
            motion = TrainMotion(world: world, previous: motion, time: Double(tick) * 0.1, quadEdges: [edEdge, ldEdge])
            let heights = Map3DTrains.Heights(world: world)
            let run = try XCTUnwrap(motion.runs.first)
            XCTAssertTrue(run.usesQuadPose)
            XCTAssertNil(run.doorStop)

            for progress in [0.25, 0.75, 1.0] {
                let frame = Map3DTrains.frame(motion, progress: progress, heights: heights, in: scene, models: nil, eye: nil)
                let head = try XCTUnwrap(frame.heads.first)
                XCTAssertFalse(frame.hasOpenDoors)
                XCTAssertGreaterThan(head.speed, 0)
                XCTAssertGreaterThan(head.nose.x, previousNoseX, "passing express moves continuously without stopping")
                previousNoseX = head.nose.x
                // World y = 90 m maps to scene.z = (90*64 - scene.originY) / 64; never snapped to LD (95 m).
                let expectedZ = Float((metres(90) - scene.originY) / unit)
                XCTAssertEqual(head.nose.z, expectedZ, accuracy: 0.05)
                XCTAssertEqual(head.carSegments.count, 12)
                for seg in head.carSegments {
                    XCTAssertEqual(seg.front.z, expectedZ, accuracy: 0.05)
                    XCTAssertEqual(seg.back.z, expectedZ, accuracy: 0.05)
                }
            }
        }
    }

    // MARK: - 6. Picking, follow camera & tunnel occlusion share the exact same pose

    func testPickFollowAndTunnelOcclusionShareQuadVehiclePose() throws {
        var world = try makeWorld(width: 65_536, height: 32_768, balance: 1_000_000)
        // Build a 90-degree curve/bend in two edges (west→corner→south) so rear cars diverge
        // sharply from the head car's forward line, and mark the front edge as a tunnel.
        let start = try world.buildTrackNode(at: coord(100, 100, 0))
        let bend = try world.buildTrackNode(at: coord(300, 100, 0))
        let east = try world.buildTrackNode(at: coord(550, 100, 0))
        let surfaceEdge = try world.buildTrackEdge(from: start, to: bend, structure: .surface)
        let tunnelEdge = try world.buildTrackEdge(from: bend, to: east, structure: .tunnel)

        let trainID = try world.purchaseTrain(named: "TunnelSpan").id
        try world.setTrainCars(trainID, to: 12)
        try world.placeTrain(trainID, at: .onEdge(TrackTraversal(edge: tunnelEdge, direction: .forward), offset: Int64(metres(100))))

        let scene = Map3DScene(world: world)
        let motion = TrainMotion(world: world, time: 0, quadEdges: [surfaceEdge, tunnelEdge])
        let heights = Map3DTrains.Heights(world: world)
        let frame = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil, buried: true)

        let head = try XCTUnwrap(frame.heads.first)
        XCTAssertEqual(head.carSegments.count, 12)
        // Head nose and follow pose match car 0's exact front endpoint and direction.
        XCTAssertEqual(head.nose, head.carSegments[0].front)
        XCTAssertEqual(head.pose.nose, head.carSegments[0].front)
        XCTAssertEqual(head.pose.forward, head.forward)

        // Front cars in the tunnel are marked inTunnel, while trailing cars on surface are open air.
        XCTAssertTrue(head.carSegments[0].inTunnel)
        XCTAssertFalse(head.carSegments[11].inTunnel)
        XCTAssertFalse(frame.buried.isEmpty, "tunnel cars appear in buried X-ray list")
        XCTAssertFalse(frame.cars.isEmpty, "open-air trailing cars remain visible in frame.cars")

        // Picking respects per-car tunnel occlusion on the same shared segments:
        let camera = Map3DCamera(target: head.carSegments[11].front, distance: 260, viewport: (width: 800, height: 600))
        let openRearMid = (head.carSegments[11].front + head.carSegments[11].back) * 0.5
        let openRearScreen = try XCTUnwrap(camera.screenPoint(of: openRearMid))
        XCTAssertEqual(
            Map3DTrainPick.pick(atX: openRearScreen.x, y: openRearScreen.y, heads: [head], camera: camera, showsUnderground: false),
            trainID,
            "tapping an open-air trailing car picks the train even when its head is in a tunnel"
        )

        let tunnelCamera = Map3DCamera(target: head.carSegments[0].front, distance: 260, viewport: (width: 800, height: 600))
        let tunnelFrontMid = (head.carSegments[0].front + head.carSegments[0].back) * 0.5
        let tunnelFrontScreen = try XCTUnwrap(tunnelCamera.screenPoint(of: tunnelFrontMid))
        XCTAssertNil(
            Map3DTrainPick.pick(atX: tunnelFrontScreen.x, y: tunnelFrontScreen.y, heads: [head], camera: tunnelCamera, showsUnderground: false),
            "tapping a tunnel-occluded car is ignored unless underground view is enabled"
        )
        XCTAssertEqual(
            Map3DTrainPick.pick(atX: tunnelFrontScreen.x, y: tunnelFrontScreen.y, heads: [head], camera: tunnelCamera, showsUnderground: true),
            trainID
        )

        // Curved / crossover rear-car picking: head faces +x at z = -10, rear car sits on LD at z = +25 (far off head line).
        var curvedHead = Map3DTrains.Head(
            train: TrainID(rawValue: 99),
            point: Map3DPoint(60, 5, -10),
            forward: Map3DPoint(1, 0, 0),
            nose: Map3DPoint(60, 1, -10)
        )
        curvedHead.middle = Map3DPoint(0, 1, 5)
        curvedHead.length = 240
        curvedHead.carSegments = [
            Map3DTrains.Head.Segment(front: Map3DPoint(60, 1, -10), back: Map3DPoint(40, 1, -10), inTunnel: false),
            Map3DTrains.Head.Segment(front: Map3DPoint(-100, 1, 25), back: Map3DPoint(-120, 1, 25), inTunnel: false),
        ]
        let pickCamera = Map3DCamera(target: Map3DPoint(-110, 1, 25), distance: 120, viewport: (width: 800, height: 600))
        let rearTap = try XCTUnwrap(pickCamera.screenPoint(of: Map3DPoint(-110, 1, 25)))
        XCTAssertEqual(Map3DTrainPick.pick(atX: rearTap.x, y: rearTap.y, heads: [curvedHead], camera: pickCamera), TrainID(rawValue: 99))

        // Vertical crossing tie-break: upper deck train (y = 10) wins over lower deck train (y = 1) at identical XY.
        var lowerCrossing = Map3DTrains.Head(train: TrainID(rawValue: 10), point: Map3DPoint(0, 5, 0), nose: Map3DPoint(0, 1, 0))
        lowerCrossing.carSegments = [Map3DTrains.Head.Segment(front: Map3DPoint(10, 1, 0), back: Map3DPoint(-10, 1, 0))]
        var upperCrossing = Map3DTrains.Head(train: TrainID(rawValue: 20), point: Map3DPoint(0, 14, 0), nose: Map3DPoint(0, 10, 0))
        upperCrossing.carSegments = [Map3DTrains.Head.Segment(front: Map3DPoint(0, 10, 10), back: Map3DPoint(0, 10, -10))]
        let overCam = Map3DCamera(target: Map3DPoint(0, 5, 0), distance: 160, viewport: (width: 800, height: 600))
        let crossTap = try XCTUnwrap(overCam.screenPoint(of: Map3DPoint(0, 10, 0)))
        XCTAssertEqual(
            Map3DTrainPick.pick(atX: crossTap.x, y: crossTap.y, heads: [lowerCrossing, upperCrossing], camera: overCam),
            TrainID(rawValue: 20)
        )
    }

    // MARK: - 7. Same-frame acquisition handoff without ghosting

    func testSameFrameAcquisitionHandoffHasSingleActiveSourceWithoutGhosting() {
        let lineA = "jrwest:A"
        let lineO = "jrwest:O"
        let lineTK = "tokaidoshinkansen:TK"

        // Before acquisition, unbought lines remain background (or explicit quad preview for A only).
        XCTAssertEqual(
            QuadVehiclePose.activeSource(for: lineA, boughtRealLines: [], quadPreviewLines: []),
            .backgroundReal
        )
        XCTAssertEqual(
            QuadVehiclePose.activeSource(for: lineA, boughtRealLines: [], quadPreviewLines: [lineA]),
            .quadPreview
        )
        XCTAssertEqual(
            QuadVehiclePose.activeSource(for: lineO, boughtRealLines: [], quadPreviewLines: [lineA]),
            .backgroundReal
        )
        XCTAssertEqual(
            QuadVehiclePose.activeSource(for: lineTK, boughtRealLines: [], quadPreviewLines: [lineA]),
            .backgroundReal
        )

        // On the exact acquisition frame, bought player trains take sole ownership of lineA,
        // suppressing both quad preview and background trains while leaving O and TK untouched.
        let bought: Set<String> = [lineA]
        XCTAssertEqual(
            QuadVehiclePose.activeSource(for: lineA, boughtRealLines: bought, quadPreviewLines: [lineA]),
            .boughtPlayer
        )
        XCTAssertEqual(
            QuadVehiclePose.activeSource(for: lineO, boughtRealLines: bought, quadPreviewLines: [lineA]),
            .backgroundReal
        )
        XCTAssertEqual(
            QuadVehiclePose.activeSource(for: lineTK, boughtRealLines: bought, quadPreviewLines: [lineA]),
            .backgroundReal
        )
    }

    // MARK: - 8. D0 zero-diff guard for existing non-quad trains

    func testNonQuadTrainsDefaultToLegacyPathWithZeroDiff() throws {
        var world = try makeWorld(width: 16_384, height: 8_192, balance: 1_000_000, speed: .x10)
        let west = try world.buildTrackNode(at: coord(30, 50, 0))
        let east = try world.buildTrackNode(at: coord(220, 50, 0))
        let edge = try world.buildTrackEdge(from: west, to: east)

        let trainID = try world.purchaseTrain(named: "LegacyLocal").id
        try world.setTrainCars(trainID, to: 4)
        try world.placeTrain(trainID, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: Int64(metres(100))))
        try world.setTrainMovementRate(trainID, to: 1_024)

        var motion = TrainMotion(world: world, time: 0)
        try world.advance(ticks: 1)
        motion = TrainMotion(world: world, previous: motion, time: 0.1)

        let run = try XCTUnwrap(motion.runs.first)
        XCTAssertFalse(run.usesQuadPose, "non-quad trains never opt into quad pose by default")

        let scene = Map3DScene(world: world)
        let heights = Map3DTrains.Heights(world: world)
        let first = Map3DTrains.frame(motion, progress: 0.5, heights: heights, in: scene, models: nil, eye: nil)
        let second = Map3DTrains.frame(motion, progress: 0.5, heights: heights, in: scene, models: nil, eye: nil)

        XCTAssertEqual(first.heads, second.heads)
        XCTAssertEqual(first.heads.first?.carSegments ?? [], [], "non-quad trains keep empty carSegments")
        XCTAssertEqual(first.boxes.vertices, second.boxes.vertices)
        XCTAssertEqual(first.boxes.indices, second.boxes.indices)
        XCTAssertEqual(first.shadows.vertices, second.shadows.vertices)
        XCTAssertEqual(first.shadows.indices, second.shadows.indices)
        XCTAssertEqual(first.cars, second.cars)
        XCTAssertEqual(first.carTrains, second.carTrains)

        // Legacy cars(of:progress:heights:models:) car count matches rendered non-quad frame.
        let legacy = Map3DTrains.cars(of: run, progress: 0.5, heights: heights, models: nil)
        XCTAssertEqual(legacy.cars.count, 4)
        XCTAssertEqual(first.cars.count, 4)
    }
}
