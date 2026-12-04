import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1096 (`REF-FOLLOW-FRAMING-PORTAL`): unit tests for follow-camera
/// leading headroom, skewed tunnel portal wingwall clearance, and per-car
/// sequential tunnel lighting.
final class Map3DFollowPortalLightingTests: XCTestCase {
    private let trainID = TrainID(rawValue: 42)

    // MARK: - 1. Follow-camera leading headroom

    func testLeadingHeadroomIsZeroWhenStationaryOrCrawling() {
        let viewport: (Float, Float) = (390, 844)
        let distance = Map3DFollow.distance(viewportHeight: viewport.1)
        for speed: Float in [-5, 0, 0.2, Map3DFollow.leadMinSpeed] {
            XCTAssertEqual(
                Map3DFollow.leadingHeadroom(speed: speed, headingDelta: 0, distance: distance, tilt: Map3DFollow.View.aboveBack.tilt, viewport: viewport),
                0,
                accuracy: 1e-6,
                "speed \(speed) should produce zero lead"
            )
        }
        // Stationary camera matches exact baseline framing with zero jump.
        let rail = Map3DPoint(50, 2, -20)
        let head = Map3DTrains.Head(
            train: trainID,
            point: rail + Map3DPoint(0, Map3DTrains.carHeight + Map3DTrains.headClearance, 0),
            forward: Map3DPoint(1, 0, 0)
        )
        let start = Map3DCamera(target: .zero, distance: 400, heading: .pi / 2, viewport: viewport)
        let cam = Map3DFollow(train: trainID, view: .aboveBack).camera(following: head, from: start, elapsed: 1 / 60)
        XCTAssertEqual(cam.viewProjection.project(rail)?.y ?? 0, -Map3DFollow.aheadShare, accuracy: 0.001)
    }

    func testLeadingHeadroomRampsSmoothlyWithSpeedAndShiftsTargetForward() {
        let viewport: (Float, Float) = (390, 844)
        let distance = Map3DFollow.distance(viewportHeight: viewport.1)
        let tilt = Map3DFollow.View.aboveBack.tilt

        let speeds: [Float] = [0.5, 3, 8, 15, 22, 40]
        let leads = speeds.map {
            Map3DFollow.leadingHeadroom(speed: $0, headingDelta: 0, distance: distance, tilt: tilt, viewport: viewport)
        }
        XCTAssertEqual(leads[0], 0, accuracy: 1e-6)
        for index in 1..<leads.count {
            XCTAssertGreaterThanOrEqual(leads[index], leads[index - 1], "lead must be monotonically non-decreasing with speed")
        }
        XCTAssertGreaterThan(leads[2], 0.5)
        XCTAssertLessThan(leads[2], leads[4])
        XCTAssertEqual(leads[4], leads[5], accuracy: 1e-5, "clamped at full speed cap")
        XCTAssertLessThanOrEqual(leads[5], Map3DFollow.maxLeadDistance)

        // Compare moving train vs stationary train camera target along east (+x) tangent.
        let rail = Map3DPoint(100, 2, -50)
        let stationary = Map3DTrains.Head(
            train: trainID,
            point: rail + Map3DPoint(0, Map3DTrains.carHeight + Map3DTrains.headClearance, 0),
            forward: Map3DPoint(1, 0, 0)
        )
        var moving = stationary
        moving.speed = 25

        let start = Map3DCamera(target: .zero, distance: 400, heading: .pi / 2, viewport: viewport)
        let follow = Map3DFollow(train: trainID, view: .aboveBack)
        let stillCam = follow.camera(following: stationary, from: start, elapsed: 1 / 60)
        let moveCam = follow.camera(following: moving, from: start, elapsed: 1 / 60)

        XCTAssertGreaterThan(moveCam.target.x, stillCam.target.x + 5, "moving train shifts look target forward along travel tangent")
        XCTAssertEqual(moveCam.target.z, stillCam.target.z, accuracy: 0.01)
        // Locomotive nose remains comfortably inside the lower half of the viewport.
        let projectedNose = try? XCTUnwrap(moveCam.viewProjection.project(rail))
        XCTAssertNotNil(projectedNose)
        if let projectedNose {
            XCTAssertLessThan(projectedNose.y, -Map3DFollow.aheadShare)
            XCTAssertGreaterThan(projectedNose.y, -0.75, "nose stays safely above bottom viewport edge")
        }
    }

    func testLeadingHeadroomClampsOnTightCurvesAndClosePinch() {
        let viewport: (Float, Float) = (390, 844)
        let fullDistance = Map3DFollow.distance(viewportHeight: viewport.1)
        let closeDistance = fullDistance * Map3DFollow.scales.lowerBound
        let tilt = Map3DFollow.View.aboveBack.tilt

        let straight = Map3DFollow.leadingHeadroom(speed: 25, headingDelta: 0, distance: fullDistance, tilt: tilt, viewport: viewport)
        let moderateCurve = Map3DFollow.leadingHeadroom(speed: 25, headingDelta: 22 * .pi / 180, distance: fullDistance, tilt: tilt, viewport: viewport)
        let tightCurve = Map3DFollow.leadingHeadroom(speed: 25, headingDelta: 45 * .pi / 180, distance: fullDistance, tilt: tilt, viewport: viewport)

        XCTAssertGreaterThan(straight, moderateCurve)
        XCTAssertGreaterThan(moderateCurve, 0)
        XCTAssertEqual(tightCurve, 0, accuracy: 1e-6, "tight curve clamps lead down to zero")

        let closeLead = Map3DFollow.leadingHeadroom(speed: 25, headingDelta: 0, distance: closeDistance, tilt: tilt, viewport: viewport)
        XCTAssertGreaterThan(closeLead, 0)
        XCTAssertLessThan(closeLead, straight, "pinching closer proportionally clamps lead to preserve viewport framing")

        // Non-train vehicles (bus) and cab/window/side views are unaffected by speed lead.
        let pose = Map3DFollow.Pose(
            forward: Map3DPoint(1, 0, 0),
            nose: Map3DPoint(10, 0, 0),
            rail: Map3DPoint(10, 0, 0),
            middle: Map3DPoint(0, 0, 0),
            length: 40,
            speed: 25
        )
        let stillPose = Map3DFollow.Pose(
            forward: pose.forward, nose: pose.nose, rail: pose.rail, middle: pose.middle, length: pose.length, speed: 0
        )
        let start = Map3DCamera(heading: .pi / 2, viewport: viewport)
        let busFollow = Map3DFollow(bus: BusID(route: BusRouteID(rawValue: 1), run: 0), view: .back)
        XCTAssertEqual(
            busFollow.camera(following: pose, from: start, elapsed: 1 / 60),
            busFollow.camera(following: stillPose, from: start, elapsed: 1 / 60)
        )
        for view in [Map3DFollow.View.cab, .window, .side] {
            let f = Map3DFollow(train: trainID, view: view)
            // Decision 1160: the side view's speed feel is off here, so
            // only the lead is compared.
            XCTAssertEqual(
                f.camera(following: pose, from: start, elapsed: 1 / 60, reduceMotion: true),
                f.camera(following: stillPose, from: start, elapsed: 1 / 60, reduceMotion: true),
                "\(view) view must not apply trailing lead"
            )
        }
    }

    // MARK: - 2. Skewed tunnel portal wingwall clearance

    func testOutsideClearanceSubtractsTrackEnvelopeAndPreservesDisjointFaces() throws {
        let volume = try XCTUnwrap(Map3DScene.Builder.PortalClearanceVolume(
            from: Map3DPoint(0, 0, 0),
            to: Map3DPoint(20, 0, 0)
        ))
        // A vertical wall crossing right through the track at x = 10, z in -6...6, y in -1...6.
        let wall = [
            Map3DPoint(10, -1, -6),
            Map3DPoint(10, -1, 6),
            Map3DPoint(10, 6, 6),
            Map3DPoint(10, 6, -6),
        ]
        let clipped = Map3DScene.Builder.outsideClearance(wall, volumes: [volume])
        XCTAssertFalse(clipped.isEmpty, "portions outside track envelope remain")
        for poly in clipped {
            XCTAssertGreaterThanOrEqual(poly.count, 3)
            // Centroid of every surviving piece must lie strictly outside the clearance prism.
            let centroid = poly.reduce(Map3DPoint.zero, +) * (1 / Float(poly.count))
            XCTAssertFalse(volume.contains(centroid, margin: -0.02), "surviving piece centroid \(centroid) must be outside track envelope")
        }

        // An overhead wall completely above 4.8 m is untouched.
        let highWall = [
            Map3DPoint(10, 5.2, -4),
            Map3DPoint(10, 5.2, 4),
            Map3DPoint(10, 7.0, 4),
            Map3DPoint(10, 7.0, -4),
        ]
        XCTAssertEqual(Map3DScene.Builder.outsideClearance(highWall, volumes: [volume]), [highWall])
    }

    func testSafeWingwallExtentRetractsSplayAndLengthAgainstAdjacentAndSkewedTracks() throws {
        let portal = Map3DScene.Builder.Portal(
            point: Map3DPoint(0, 0, 0),
            into: Map3DPoint(1, 0, 0),
            halfWidth: Map3DScene.Builder.boreHalfWidth
        )
        let outer = portal.halfWidth + Map3DScene.Builder.portalShoulder // 5.2 m

        // No nearby track: keeps full default splay (2 m) and length (8 m).
        let unblocked = try XCTUnwrap(Map3DScene.Builder.safeWingwallExtent(portal: portal, side: 1, outer: outer, volumes: []))
        XCTAssertEqual(unblocked.splay, Map3DScene.Builder.portalSplay, accuracy: 0.001)
        XCTAssertEqual(unblocked.length, Map3DScene.Builder.portalWing, accuracy: 0.001)

        // Parallel adjacent track at z = 8.0 m (clearance envelope z in 5.95...10.05):
        // default splay (5.2 -> 7.2 + 0.45 = 7.65) would encroach, but zero splay (5.65 < 5.95) clears cleanly.
        let parallel = try XCTUnwrap(Map3DScene.Builder.PortalClearanceVolume(
            from: Map3DPoint(-20, 0, 8.0),
            to: Map3DPoint(20, 0, 8.0)
        ))
        let retracted = try XCTUnwrap(Map3DScene.Builder.safeWingwallExtent(portal: portal, side: 1, outer: outer, volumes: [parallel]))
        XCTAssertLessThan(retracted.splay, Map3DScene.Builder.portalSplay)
        XCTAssertEqual(retracted.length, Map3DScene.Builder.portalWing, accuracy: 0.001)
        // Opposite side (-1) stays fully splayed.
        let otherSide = try XCTUnwrap(Map3DScene.Builder.safeWingwallExtent(portal: portal, side: -1, outer: outer, volumes: [parallel]))
        XCTAssertEqual(otherSide.splay, Map3DScene.Builder.portalSplay, accuracy: 0.001)

        // Skewed track crossing diagonally right outside the portal across z = 5.2 at x = -4.5 m:
        // shortens wingwall length so it stops cleanly before the skewed track envelope.
        let skewed = try XCTUnwrap(Map3DScene.Builder.PortalClearanceVolume(
            from: Map3DPoint(-9, 0, 2.5),
            to: Map3DPoint(-1, 0, 9.0)
        ))
        let shortened = try XCTUnwrap(Map3DScene.Builder.safeWingwallExtent(portal: portal, side: 1, outer: outer, volumes: [skewed]))
        XCTAssertLessThan(shortened.length, Map3DScene.Builder.portalWing)
        XCTAssertGreaterThanOrEqual(shortened.length, Map3DScene.Builder.minWingwallLength)

        // Overhead viaduct 8 m above does not affect wingwalls below.
        let viaduct = try XCTUnwrap(Map3DScene.Builder.PortalClearanceVolume(
            from: Map3DPoint(-12, 8.0, 5.5),
            to: Map3DPoint(4, 8.0, 5.5)
        ))
        let underViaduct = try XCTUnwrap(Map3DScene.Builder.safeWingwallExtent(portal: portal, side: 1, outer: outer, volumes: [viaduct]))
        XCTAssertEqual(underViaduct, unblocked)
    }

    func testPortalSceneGeometryNeverIntrudesIntoAdjacentSkewedSurfaceTrack() throws {
        // Build a real scene with a tunnel portal at x = 192 m (12_288) and a
        // skewed surface track passing just south of the portal approach.
        var world = try GameWorld(
            bounds: WorldBounds(width: 81_920, height: 32_768),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 16_384))
        let portal = try world.buildTrackNode(at: WorldCoordinate(x: 12_288, y: 16_384))
        let down = try world.buildTrackNode(at: WorldCoordinate(x: 30_720, y: 16_384, z: -256))
        try world.buildTrackEdge(from: a, to: portal)
        try world.buildTrackEdge(from: portal, to: down, structure: .tunnel)

        // Adjacent skewed surface track passing ~7 m south of the portal mouth.
        let s1 = try world.buildTrackNode(at: WorldCoordinate(x: 11_264, y: 16_384 + 384)) // x=176m, +6m south
        let s2 = try world.buildTrackNode(at: WorldCoordinate(x: 13_312, y: 16_384 + 512)) // x=208m, +8m south
        try world.buildTrackEdge(from: s1, to: s2)

        let scene = Map3DScene(world: world)
        let p1 = scene.point(worldX: 11_264, worldY: 16_384 + 384, height: 0) + Map3DPoint(0, Map3DScene.railLift, 0)
        let p2 = scene.point(worldX: 13_312, worldY: 16_384 + 512, height: 0) + Map3DPoint(0, Map3DScene.railLift, 0)
        let envelope = try XCTUnwrap(Map3DScene.Builder.PortalClearanceVolume(from: p1, to: p2))

        // Verify no concrete/portal triangle centroid lies inside the adjacent track's kinematic envelope.
        let portalColors: Set<UInt32> = [Map3DPalette.concrete, Map3DPalette.portal]
        for chunk in scene.chunks {
            let verts = chunk.mesh.vertices
            let idx = chunk.mesh.indices
            for start in stride(from: 0, to: idx.count - 2, by: 3) {
                let v0 = verts[Int(idx[start])]
                let v1 = verts[Int(idx[start + 1])]
                let v2 = verts[Int(idx[start + 2])]
                guard portalColors.contains(v0.color) else { continue }
                let centroid = (v0.position + v1.position + v2.position) * (1 / 3)
                guard centroid.y > Map3DScene.railLift + 0.1 else { continue }
                XCTAssertFalse(
                    envelope.contains(centroid, margin: -0.05),
                    "portal concrete triangle centroid \(centroid) intruded into adjacent skewed track envelope"
                )
            }
        }
    }

    // MARK: - 3. Per-car sequential tunnel lighting

    func testPointAndCarImmersionRampSmoothlyAcrossPortalBoundary() {
        // Tunnel spans [100, 300] along a 400 m track.
        let isTunnel: (Float) -> Bool = { $0 >= 100 && $0 <= 300 }

        XCTAssertEqual(Map3DTrainTunnelLighting.pointImmersion(at: 80, length: 400, isTunnel: isTunnel), 0, accuracy: 1e-4)
        XCTAssertEqual(Map3DTrainTunnelLighting.pointImmersion(at: 94, length: 400, isTunnel: isTunnel), 0, accuracy: 1e-4)
        let approaching = Map3DTrainTunnelLighting.pointImmersion(at: 97, length: 400, isTunnel: isTunnel)
        let atPortal = Map3DTrainTunnelLighting.pointImmersion(at: 100, length: 400, isTunnel: isTunnel)
        let insideRamp = Map3DTrainTunnelLighting.pointImmersion(at: 103, length: 400, isTunnel: isTunnel)
        let deepInside = Map3DTrainTunnelLighting.pointImmersion(at: 110, length: 400, isTunnel: isTunnel)

        XCTAssertGreaterThan(approaching, 0)
        XCTAssertLessThan(approaching, atPortal)
        XCTAssertEqual(atPortal, 0.5, accuracy: 0.02)
        XCTAssertGreaterThan(insideRamp, atPortal)
        XCTAssertLessThan(insideRamp, deepInside)
        XCTAssertEqual(deepInside, 1, accuracy: 1e-4)

        // Exiting portal at s = 300 dims symmetrically back to 0.
        XCTAssertEqual(Map3DTrainTunnelLighting.pointImmersion(at: 300, length: 400, isTunnel: isTunnel), 0.5, accuracy: 0.02)
        XCTAssertEqual(Map3DTrainTunnelLighting.pointImmersion(at: 310, length: 400, isTunnel: isTunnel), 0, accuracy: 1e-4)

        // A 4-car train (each car 20 m) straddling entry portal at s = 100:
        // Car 0 [100...120], Car 1 [80...100], Car 2 [60...80], Car 3 [40...60].
        let car0 = Map3DTrainTunnelLighting.carImmersion(back: 100, mid: 110, front: 120, length: 400, isTunnel: isTunnel)
        let car1 = Map3DTrainTunnelLighting.carImmersion(back: 80, mid: 90, front: 100, length: 400, isTunnel: isTunnel)
        let car2 = Map3DTrainTunnelLighting.carImmersion(back: 60, mid: 70, front: 80, length: 400, isTunnel: isTunnel)
        let car3 = Map3DTrainTunnelLighting.carImmersion(back: 40, mid: 50, front: 60, length: 400, isTunnel: isTunnel)

        XCTAssertGreaterThan(car0, 0.8)
        XCTAssertGreaterThan(car1, 0.05)
        XCTAssertLessThan(car1, car0)
        XCTAssertEqual(car2, 0, accuracy: 1e-4)
        XCTAssertEqual(car3, 0, accuracy: 1e-4)
    }

    func testDaytimeSequentialPerCarLightingInTunnelFrame() throws {
        // 6-car EMU800 train half inside a tunnel at daytime (lights == 0):
        // front at x = 192 + 60 = 252 m (3 cars inside tunnel, 1 straddling, 2 outside).
        var world = try GameWorld(
            bounds: WorldBounds(width: 81_920, height: 32_768),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 16_384))
        let portal = try world.buildTrackNode(at: WorldCoordinate(x: 12_288, y: 16_384))
        let down = try world.buildTrackNode(at: WorldCoordinate(x: 30_720, y: 16_384, z: -256))
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 61_440, y: 16_384, z: -256))
        try world.buildTrackEdge(from: a, to: portal)
        let tunnelEdge = try world.buildTrackEdge(from: portal, to: down, structure: .tunnel)
        try world.buildTrackEdge(from: down, to: end, structure: .tunnel)

        let train = try world.purchaseTrain(named: "DayTunnel").id
        try world.setTrainType(train, to: .emu800)
        try world.setTrainCars(train, to: 6)
        // Nose 60 m past portal inside tunnel; tail 60 m behind nose -> straddles portal.
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: tunnelEdge, direction: .forward), offset: 3_840))

        let scene = Map3DScene(world: world)
        let pack = Map3DModelPack.standard
        let eye = scene.point(worldX: 12_288, worldY: 16_384, height: 20)
        let before = Map3DTrains.frame(
            TrainMotion(world: world, time: 0),
            progress: 1,
            heights: Map3DTrains.Heights(world: world),
            in: scene,
            models: pack,
            eye: eye
        )
        XCTAssertEqual(before.instances.count, 6)

        // Front car deep inside tunnel has high immersion; rear car outside tunnel has 0 immersion;
        // immersion decreases monotonically from front car to rear car.
        let immersions = before.instances.map(\.tunnelImmersion)
        XCTAssertGreaterThan(immersions.first ?? 0, 0.9, "front car deep inside tunnel")
        XCTAssertEqual(immersions.last ?? 1, 0, accuracy: 0.01, "rear car outside tunnel")
        for index in 1..<immersions.count {
            XCTAssertLessThanOrEqual(immersions[index], immersions[index - 1] + 1e-4, "cars dim monotonically toward open air")
        }

        // Apply Map3DTrainLights in DAYTIME (lights = 0): only immersed cars get lit saloon windows,
        // and only the immersed front end gets headlamps (rear car in daylight stays unlit).
        var daytime = before
        Map3DTrainLights.add(to: &daytime, pack: pack, lights: 0)
        let addedWindows = daytime.instances.dropFirst(before.instances.count)
        XCTAssertFalse(addedWindows.isEmpty, "immersed tunnel cars light up windows in daytime")
        XCTAssertLessThan(addedWindows.count, before.instances.count, "open-air trailing cars stay unlit in daytime")

        let addedLamps = daytime.boxes.vertices.dropFirst(before.boxes.vertices.count)
        XCTAssertFalse(addedLamps.isEmpty, "front car in tunnel turns on headlamps in daytime")
        XCTAssertTrue(addedLamps.allSatisfy { !Map3DTrainLights.isRed($0.color) }, "rear car outside tunnel keeps tail lamps off in daytime")

        // At night (lights = 1), all cars light up uniformly as before.
        var nighttime = before
        Map3DTrainLights.add(to: &nighttime, pack: pack, lights: 1)
        let nightWindows = nighttime.instances.dropFirst(before.instances.count)
        XCTAssertGreaterThan(nightWindows.count, addedWindows.count, "night lights open-air cars too")
    }

    func testRealTrainKmImmersionRampsAtPortal() {
        // Real line 2 km long, tunnel from 1.0 km to 2.0 km.
        let isTunnel: (Double) -> Bool = { $0 >= 1.0 }
        let farOutside = Map3DTrainTunnelLighting.carImmersion(
            frontKm: 0.90, backKm: 0.88, way: 1, lineLengthKm: 2.0, isRing: false, isTunnel: isTunnel
        )
        let entering = Map3DTrainTunnelLighting.carImmersion(
            frontKm: 1.00, backKm: 0.98, way: 1, lineLengthKm: 2.0, isRing: false, isTunnel: isTunnel
        )
        let inside = Map3DTrainTunnelLighting.carImmersion(
            frontKm: 1.05, backKm: 1.03, way: 1, lineLengthKm: 2.0, isRing: false, isTunnel: isTunnel
        )
        XCTAssertEqual(farOutside, 0, accuracy: 1e-4)
        XCTAssertGreaterThan(entering, 0.05)
        XCTAssertLessThan(entering, inside)
        XCTAssertEqual(inside, 1, accuracy: 1e-4)
    }
}
