import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2071: pure-integer platform and multi-storey station walk engine
/// (`Map3DStationWalkRegistry` and `Map3DStationWalkEngine`), covering outdoor
/// platform generation, yellow-line safety, Minquan West 5-storey layout and
/// 3-route parity with `Map3DStationCutaway.Plan.minquanWest`, Slide-Clamp
/// containment (including a 10,000-tap stress test), 5-ray anti-clipping camera
/// with asymmetric damping, avatar fade, Reduce Motion jumps, trilingual
/// accessibility prompts, `Map3DFollow.Pose.Rig` adapter, and 16 worked cases
/// with FNV-1a 64-bit digest pin.
final class Map3DStationWalkTests: XCTestCase {
    private typealias Spec = Map3DStationWalkRegistry
    private typealias Engine = Map3DStationWalkEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Registry & constants

    func testRegistryHoldsTogether() {
        XCTAssertEqual(Spec.problems(), [])
        XCTAssertEqual(Spec.constants.count, 45)
        XCTAssertEqual(Set(Spec.constants.map(\.name)).count, 45)
        XCTAssertEqual(Spec.yellowLineSetbackMm, Map3DStationCrowdFlowRegistry.yellowLineSetbackMm)
        XCTAssertEqual(Spec.yellowLineSetbackMm, 800)
        XCTAssertEqual(Spec.boomReleaseGainPermille, Map3DCameraFollowClippingRegistry.glideDampingGainPermille)
        XCTAssertEqual(Spec.boomReleaseGainPermille, 2_500)
        XCTAssertEqual(Spec.stickYawRateDecidegPerSec, Map3DCameraFollowClippingRegistry.maxYawRateDecidegPerSec)
        XCTAssertEqual(Spec.overShoulderBoomPresetsMm, [2_700, 4_100, 6_000])
        XCTAssertEqual(Spec.firstPersonEyeHeightMm, 1_600)
        XCTAssertEqual(Spec.walkSpeedMmPerSec, 1_600)
        XCTAssertEqual(Spec.fastWalkSpeedMmPerSec, 3_000)
        XCTAssertEqual(Spec.minquanWestLayout.zones.map(\.storeyCode), ["GL", "1F", "B1", "B2", "B3"])
        XCTAssertEqual(Spec.minquanWestLayout.guidedRoutes.count, 3)
        XCTAssertEqual(Spec.cases.count, 16)
        XCTAssertEqual(Spec.cases.map(\.id), (1 ... 16).map { $0 < 10 ? "W0\($0)" : "W\($0)" })
        XCTAssertFalse(Spec.pendingConstants.isEmpty)
        XCTAssertTrue(Spec.pendingConstants.allSatisfy { $0.provenance == .gameDefault })
    }

    // MARK: - Pure integer math

    func testIntegerSqrtAndTrigPrecision() {
        XCTAssertEqual(Engine.isqrt(-5), 0)
        XCTAssertEqual(Engine.isqrt(0), 0)
        XCTAssertEqual(Engine.isqrt(1), 1)
        XCTAssertEqual(Engine.isqrt(3), 1)
        XCTAssertEqual(Engine.isqrt(4), 2)
        XCTAssertEqual(Engine.isqrt(1_000_000), 1_000)
        XCTAssertEqual(Engine.isqrt(Int.max), 3_037_000_499)

        XCTAssertEqual(Engine.sinScaled(0), 0)
        XCTAssertEqual(Engine.cosScaled(0), 10_000)
        XCTAssertEqual(Engine.sinScaled(900), 10_000)
        XCTAssertEqual(Engine.cosScaled(900), 0)
        XCTAssertEqual(Engine.sinScaled(1_800), 0)
        XCTAssertEqual(Engine.cosScaled(1_800), -10_000)
        XCTAssertEqual(Engine.sinScaled(2_700), -10_000)
        XCTAssertEqual(Engine.cosScaled(2_700), 0)
        XCTAssertEqual(Engine.sinScaled(-900), -10_000)
        XCTAssertEqual(Engine.sinScaled(300), 5_000)
        XCTAssertEqual(Engine.cosScaled(600), 5_000)

        XCTAssertEqual(Engine.atan2Decideg(dxMm: 0, dzMm: 0), 0)
        XCTAssertEqual(Engine.atan2Decideg(dxMm: 0, dzMm: -100), 0)
        XCTAssertEqual(Engine.atan2Decideg(dxMm: 100, dzMm: -100), 450)
        XCTAssertEqual(Engine.atan2Decideg(dxMm: 100, dzMm: 0), 900)
        XCTAssertEqual(Engine.atan2Decideg(dxMm: 100, dzMm: 100), 1_350)
        XCTAssertEqual(Engine.atan2Decideg(dxMm: 0, dzMm: 100), 1_800)
        XCTAssertEqual(Engine.atan2Decideg(dxMm: -100, dzMm: 100), 2_250)
        XCTAssertEqual(Engine.atan2Decideg(dxMm: -100, dzMm: 0), 2_700)
        XCTAssertEqual(Engine.atan2Decideg(dxMm: -100, dzMm: -100), 3_150)
        // Large delta never overflows 64-bit integer multiplication.
        XCTAssertEqual(Engine.atan2Decideg(dxMm: 500_000_000_000, dzMm: -500_000_000_000), 450)
        XCTAssertGreaterThan(
            Engine.distanceXZMm(
                Map3DWalkPointXZMm(xMm: 0, zMm: 0),
                Map3DWalkPointXZMm(xMm: 3_000_000_000, zMm: 4_000_000_000)
            ),
            4_999_000_000
        )
    }

    // MARK: - Outdoor platform auto-generation & yellow-line enforcement

    func testOutdoorPlatformGenerationAndYellowLineSetback() throws {
        let island = try XCTUnwrap(Engine.generateOutdoorPlatformZone(Spec.outdoorIsland120x9Spec))
        XCTAssertEqual(island.storeyCode, "PLAT")
        XCTAssertTrue(island.isPlatform)
        XCTAssertEqual(island.yellowLineSetbackMm, 800)
        XCTAssertEqual(island.polygonMm.count, 4)
        // 9_000 mm island width less 2 * 800 mm = 7_400 mm (-3_700 ... +3_700).
        XCTAssertEqual(island.polygonMm.map(\.xMm).min(), -3_700)
        XCTAssertEqual(island.polygonMm.map(\.xMm).max(), 3_700)
        // 120_000 mm length less 2 * 300 mm = 119_400 mm (-59_700 ... +59_700).
        XCTAssertEqual(island.polygonMm.map(\.zMm).min(), -59_700)
        XCTAssertEqual(island.polygonMm.map(\.zMm).max(), 59_700)

        let tapPastEastTrack = Engine.clampPointToZone(Map3DWalkPointXZMm(xMm: 4_450, zMm: 0), in: island)
        XCTAssertTrue(tapPastEastTrack.clampedToBoundary)
        XCTAssertEqual(tapPastEastTrack.point, Map3DWalkPointXZMm(xMm: 3_700, zMm: 0))

        let tapPastWestTrack = Engine.clampPointToZone(Map3DWalkPointXZMm(xMm: -4_450, zMm: -20_000), in: island)
        XCTAssertTrue(tapPastWestTrack.clampedToBoundary)
        XCTAssertEqual(tapPastWestTrack.point, Map3DWalkPointXZMm(xMm: -3_700, zMm: -20_000))

        // Side platform deducts 800 mm on track side (+X) and 300 mm on wall side (-X).
        let sideSpec = Map3DOutdoorPlatformSpec(
            zoneID: "side-test", centerXMm: 0, centerZMm: 0, floorYMm: 1_150, clearanceHeightMm: 10_000,
            lengthMm: 60_000, widthMm: 4_000, headingDecideg: 0, isIslandPlatform: false
        )
        let side = try XCTUnwrap(Engine.generateOutdoorPlatformZone(sideSpec))
        XCTAssertEqual(side.polygonMm.map(\.xMm).min(), -1_700) // -2_000 + 300
        XCTAssertEqual(side.polygonMm.map(\.xMm).max(), 1_200)  // +2_000 - 800

        // Rotated platforms across all quadrants generate walkable interiors.
        for heading in [0, 350, 900, 1_350, 2_100, 3_250] {
            let rotSpec = Map3DOutdoorPlatformSpec(
                zoneID: "rot-\(heading)", centerXMm: 5_000, centerZMm: -3_000, floorYMm: 1_150,
                clearanceHeightMm: 10_000, lengthMm: 50_000, widthMm: 6_000,
                headingDecideg: heading, isIslandPlatform: true
            )
            let zone = try XCTUnwrap(Engine.generateOutdoorPlatformZone(rotSpec))
            XCTAssertTrue(Engine.isWalkable(Map3DWalkPointXZMm(xMm: 5_000, zMm: -3_000), in: zone), "heading \(heading)")
        }

        // Narrow platforms that cannot hold 800 mm yellow line + 600 mm minimum walkable strip are rejected.
        XCTAssertNil(Engine.generateOutdoorPlatformZone(Map3DOutdoorPlatformSpec(
            zoneID: "too-narrow-island", centerXMm: 0, centerZMm: 0, floorYMm: 1_150,
            clearanceHeightMm: 10_000, lengthMm: 80_000, widthMm: 2_199, headingDecideg: 0, isIslandPlatform: true
        )))
        XCTAssertNotNil(Engine.generateOutdoorPlatformZone(Map3DOutdoorPlatformSpec(
            zoneID: "exact-min-island", centerXMm: 0, centerZMm: 0, floorYMm: 1_150,
            clearanceHeightMm: 10_000, lengthMm: 80_000, widthMm: 2_200, headingDecideg: 0, isIslandPlatform: true
        )))
        XCTAssertNil(Engine.generateOutdoorPlatformZone(Map3DOutdoorPlatformSpec(
            zoneID: "too-narrow-side", centerXMm: 0, centerZMm: 0, floorYMm: 1_150,
            clearanceHeightMm: 10_000, lengthMm: 80_000, widthMm: 1_699, headingDecideg: 0, isIslandPlatform: false
        )))
        XCTAssertNil(Engine.generateOutdoorPlatformZone(Map3DOutdoorPlatformSpec(
            zoneID: "too-low-clearance", centerXMm: 0, centerZMm: 0, floorYMm: 1_150,
            clearanceHeightMm: 1_600, lengthMm: 80_000, widthMm: 5_000, headingDecideg: 0, isIslandPlatform: true
        )))
    }

    // MARK: - Minquan West 5-storey & 3-route parity with Map3DStationCutaway

    func testMinquanWestMatchesStationCutawayRoutesWithinTwoPercent() throws {
        let cutaway = Map3DStationCutaway.Plan.minquanWest
        let walkLayout = Spec.minquanWestLayout

        XCTAssertEqual(walkLayout.zones.count, cutaway.storeys.count)
        XCTAssertEqual(walkLayout.zones.map(\.storeyCode), cutaway.storeys.map(\.id.rawValue))
        for (zone, storey) in zip(walkLayout.zones, cutaway.storeys) {
            XCTAssertEqual(zone.floorYMm, Int((storey.floor * 1_000).rounded()), zone.storeyCode)
        }

        XCTAssertEqual(walkLayout.guidedRoutes.count, cutaway.routes.count)
        for (walkRoute, cutawayRoute) in zip(walkLayout.guidedRoutes, cutaway.routes) {
            let metrics = Engine.routeMetrics(for: walkRoute)
            let cutawayLevelMm = Int((cutawayRoute.levelMetres * 1_000).rounded())
            let cutawayClimbMm = Int((cutawayRoute.climbMetres * 1_000).rounded())
            let levelDiffMm = abs(metrics.levelLengthMm - cutawayLevelMm)
            let maxAllowedDiffMm = cutawayLevelMm * Spec.routeLengthTolerancePermille / Spec.permilleScale
            XCTAssertLessThanOrEqual(
                levelDiffMm, maxAllowedDiffMm,
                "\(walkRoute.id): level \(metrics.levelLengthMm) mm vs cutaway \(cutawayLevelMm) mm (> 2%)"
            )
            XCTAssertLessThanOrEqual(abs(metrics.climbLengthMm - cutawayClimbMm), 10, walkRoute.id)
            XCTAssertEqual(metrics.isStepFree, cutawayRoute.isStepFree, walkRoute.id)

            // Every waypoint and every same-storey leg is strictly walkable inside its zone.
            for (i, wp) in walkRoute.waypoints.enumerated() {
                let zone = try XCTUnwrap(walkLayout.zone(forStorey: wp.storeyCode), "\(walkRoute.id)[\(i)]")
                let pt = Map3DWalkPointXZMm(xMm: wp.xMm, zMm: wp.zMm)
                XCTAssertTrue(Engine.isWalkable(pt, in: zone), "\(walkRoute.id)[\(i)] outside \(zone.id)")
                if i > 0, walkRoute.waypoints[i - 1].storeyCode == wp.storeyCode {
                    let prev = Map3DWalkPointXZMm(xMm: walkRoute.waypoints[i - 1].xMm, zMm: walkRoute.waypoints[i - 1].zMm)
                    XCTAssertTrue(Engine.segmentStaysWalkable(from: prev, to: pt, in: zone), "\(walkRoute.id) leg \(i - 1)->\(i)")
                }
            }
        }
    }

    // MARK: - Slide-Clamp containment on rotated, concave, and obstacle-filled zones

    func testSlideClampAlongDiagonalConcaveAndObstacles() throws {
        let layout = Spec.minquanWestLayout

        // 1. Rotated B1 platform: sliding diagonally toward track boundary moves along edge without crossing yellow line.
        let b1 = try XCTUnwrap(layout.zone(forStorey: "B1"))
        let b1EdgeStart = Engine.clampPointToZone(Map3DWalkPointXZMm(xMm: 2_000, zMm: 45_000), in: b1).point
        let b1Slide = Engine.resolveSlideMove(
            from: b1EdgeStart,
            to: Map3DWalkPointXZMm(xMm: b1EdgeStart.xMm + 500, zMm: b1EdgeStart.zMm + 500),
            in: b1
        )
        XCTAssertTrue(b1Slide.clampedToBoundary)
        XCTAssertTrue(Engine.isWalkable(b1Slide.point, in: b1))

        // 2. Concave B2 L-shape: trying to cut across the reflex corner (4_000, 12_000) stays strictly inside B2.
        let b2 = try XCTUnwrap(layout.zone(forStorey: "B2"))
        let concaveStart = Map3DWalkPointXZMm(xMm: 3_500, zMm: 25_000)
        let concaveDesired = Map3DWalkPointXZMm(xMm: 25_000, zMm: 8_000)
        XCTAssertTrue(Engine.isWalkable(concaveStart, in: b2))
        XCTAssertTrue(Engine.isWalkable(concaveDesired, in: b2))
        // Straight chord crosses outside the concave notch around (14_250, 16_500)!
        XCTAssertFalse(Engine.segmentStaysWalkable(from: concaveStart, to: concaveDesired, in: b2))
        let concaveMove = Engine.resolveSlideMove(from: concaveStart, to: concaveDesired, in: b2)
        XCTAssertTrue(concaveMove.clampedToBoundary)
        XCTAssertTrue(Engine.isWalkable(concaveMove.point, in: b2))
        XCTAssertTrue(Engine.segmentStaysWalkable(from: concaveStart, to: concaveMove.point, in: b2))

        // 3. Obstacle pillar b2-col-east (x: 28_000...31_000, z: -22_000...-19_000): diagonal push slides along Z face.
        let pillarStart = Map3DWalkPointXZMm(xMm: 27_950, zMm: -20_500)
        let pillarPush = Engine.resolveSlideMove(
            from: pillarStart,
            to: Map3DWalkPointXZMm(xMm: 28_250, zMm: -20_100),
            in: b2
        )
        XCTAssertTrue(pillarPush.blockedByObstacle)
        XCTAssertTrue(Engine.isWalkable(pillarPush.point, in: b2))
        XCTAssertLessThan(pillarPush.point.xMm, 28_000)
        XCTAssertGreaterThan(pillarPush.point.zMm, pillarStart.zMm, "should slide along pillar face")

        // 4. Extreme coordinates clamp cleanly with zero integer overflow.
        for huge in [
            Map3DWalkPointXZMm(xMm: 1_000_000_000, zMm: -1_000_000_000),
            Map3DWalkPointXZMm(xMm: -1_000_000_000, zMm: 1_000_000_000),
        ] {
            let clamped = Engine.clampPointToZone(huge, in: b2)
            XCTAssertTrue(clamped.clampedToBoundary)
            XCTAssertTrue(Engine.isWalkable(clamped.point, in: b2))
        }
    }

    // MARK: - Dual-stick deadzone, sprint detent, yaw/pitch limits

    func testDualStickDeadzoneSprintAndLookRateLimits() {
        let layout = Spec.minquanWestLayout
        let base = Engine.enterStation(
            layout: layout, storeyCode: "B3", startXZMm: Map3DWalkPointXZMm(xMm: 14_000, zMm: -2_000),
            headingDecideg: 900, cameraMode: .overShoulderMiniature, boomPresetIndex: 1, currentGameSpeed: 1
        )

        // Exact deadzone edge (120 permille) stays still.
        let atDeadzone = Engine.step(
            state: base,
            command: Map3DStationWalkCommand(dtMs: 100, inputMode: .dualStick, moveStickXPermille: 0, moveStickYPermille: 120),
            layout: layout
        )
        XCTAssertEqual(atDeadzone.movedDistanceMm, 0)
        XCTAssertFalse(atDeadzone.state.isFastWalking)

        // Normal full stick (1_000 permille) walks at 1_600 mm/s -> 160 mm in 100 ms.
        let normalWalk = Engine.step(
            state: base,
            command: Map3DStationWalkCommand(dtMs: 100, inputMode: .dualStick, moveStickXPermille: 0, moveStickYPermille: 1_000),
            layout: layout
        )
        XCTAssertEqual(normalWalk.movedDistanceMm, 160)
        XCTAssertFalse(normalWalk.state.isFastWalking)

        // Exactly 1_350 permille is NOT sprint yet; 1_351 triggers 3_000 mm/s -> 300 mm in 100 ms.
        let beforeSprint = Engine.step(
            state: base,
            command: Map3DStationWalkCommand(dtMs: 100, inputMode: .dualStick, moveStickXPermille: 0, moveStickYPermille: 1_350),
            layout: layout
        )
        XCTAssertFalse(beforeSprint.state.isFastWalking)
        XCTAssertEqual(beforeSprint.movedDistanceMm, 160)

        let sprint = Engine.step(
            state: base,
            command: Map3DStationWalkCommand(
                dtMs: 100, inputMode: .dualStick, moveStickXPermille: 0, moveStickYPermille: 1_351,
                lookYawDeltaDecideg: -500, lookPitchDeltaDecideg: -500
            ),
            layout: layout
        )
        XCTAssertTrue(sprint.state.isFastWalking)
        // Heading turns to 81.0 deg before stepping 300 mm diagonally -> floor Euclidean distance 299 mm.
        XCTAssertEqual(sprint.movedDistanceMm, 299)
        // Yaw clamped by maxYawStep(100ms) = 90 decideg; pitch clamped by 600 * 100 / 1000 = 60 decideg.
        XCTAssertEqual(sprint.state.headingDecideg, 810)
        XCTAssertEqual(sprint.state.pitchDecideg, 80)
    }

    // MARK: - Vertical connectors (stairs, escalator, step-free lift)

    func testVerticalConnectorsBothDirectionsAndRangeGuard() {
        let layout = Spec.minquanWestLayout

        // Escalator 1F -> B2 -> 1F
        let at1F = Engine.enterStation(
            layout: layout, storeyCode: "1F", startXZMm: Map3DWalkPointXZMm(xMm: -11_805, zMm: 80_624)
        )
        let downB2 = Engine.step(
            state: at1F,
            command: Map3DStationWalkCommand(dtMs: 16, inputMode: .tapToMove, requestedConnectorID: "conn-1f-b2-escalator"),
            layout: layout
        )
        XCTAssertEqual(downB2.state.storeyCode, "B2")
        XCTAssertEqual(downB2.state.yMm, -12_000)
        XCTAssertEqual(downB2.usedConnectorID, "conn-1f-b2-escalator")
        XCTAssertEqual(downB2.accessibilityEvent?.isStepFree, false)

        let backUp1F = Engine.step(
            state: downB2.state,
            command: Map3DStationWalkCommand(dtMs: 16, inputMode: .tapToMove, requestedConnectorID: "conn-1f-b2-escalator"),
            layout: layout
        )
        XCTAssertEqual(backUp1F.state.storeyCode, "1F")
        XCTAssertEqual(backUp1F.state.yMm, 900)

        // Lift B2 -> B1 step-free
        let atLiftB2 = Engine.enterStation(
            layout: layout, storeyCode: "B2", startXZMm: Map3DWalkPointXZMm(xMm: -23_659, zMm: 2_863)
        )
        let upB1 = Engine.step(
            state: atLiftB2,
            command: Map3DStationWalkCommand(dtMs: 16, inputMode: .tapToMove, requestedConnectorID: "conn-b2-b1-lift"),
            layout: layout
        )
        XCTAssertEqual(upB1.state.storeyCode, "B1")
        XCTAssertEqual(upB1.usedConnectorID, "conn-b2-b1-lift")
        XCTAssertEqual(upB1.accessibilityEvent?.isStepFree, true)

        // Out of trigger radius (> 1_500 mm) ignores connector request.
        let tooFar = Engine.enterStation(
            layout: layout, storeyCode: "B2", startXZMm: Map3DWalkPointXZMm(xMm: -20_000, zMm: 2_863)
        )
        let denied = Engine.step(
            state: tooFar,
            command: Map3DStationWalkCommand(dtMs: 16, inputMode: .tapToMove, requestedConnectorID: "conn-b2-b1-lift"),
            layout: layout
        )
        XCTAssertEqual(denied.state.storeyCode, "B2")
        XCTAssertNil(denied.usedConnectorID)
    }

    // MARK: - Guided routes & Reduce Motion key-stop jumps

    func testGuidedRouteFullWalkAndReduceMotionKeyStops() throws {
        let layout = Spec.minquanWestLayout
        let route = try XCTUnwrap(layout.route(id: "exit10-to-red"))

        // 1. Reduce Motion key-stop jump visits only key stops (skipping plain concourse bends) until final platform.
        let keyStops = Engine.guidedKeyStopIndices(for: route)
        XCTAssertEqual(keyStops, [0, 1, 2, 4, 8, 9, 10, 11, 12])
        var jumpState = Engine.enterStation(
            layout: layout, storeyCode: "GL", startXZMm: Map3DWalkPointXZMm(xMm: 77_000, zMm: -30_000),
            reduceMotion: true
        )
        jumpState.activeRouteID = route.id
        jumpState.activeRouteWaypointIndex = 0
        var visitedStoreys: [String] = [jumpState.storeyCode]
        for _ in 0 ..< keyStops.count {
            let res = Engine.step(
                state: jumpState,
                command: Map3DStationWalkCommand(
                    dtMs: 16, inputMode: .guidedRoute, guidedRouteID: route.id,
                    advanceKeyStop: true, reduceMotion: true
                ),
                layout: layout
            )
            jumpState = res.state
            let zone = try XCTUnwrap(layout.zone(forStorey: jumpState.storeyCode))
            XCTAssertTrue(Engine.isWalkable(Map3DWalkPointXZMm(xMm: jumpState.xMm, zMm: jumpState.zMm), in: zone))
            if visitedStoreys.last != jumpState.storeyCode { visitedStoreys.append(jumpState.storeyCode) }
            if res.reachedDestination { break }
        }
        XCTAssertEqual(visitedStoreys, ["GL", "B2", "B1"])
        XCTAssertEqual(jumpState.activeRouteWaypointIndex, route.waypoints.count - 1)

        // 2. Normal continuous guided walk completes red-to-orange across B1 -> B2 -> B3.
        let transferRoute = try XCTUnwrap(layout.route(id: "red-to-orange"))
        var walkState = Engine.enterStation(
            layout: layout, storeyCode: "B1",
            startXZMm: Map3DWalkPointXZMm(xMm: transferRoute.waypoints[0].xMm, zMm: transferRoute.waypoints[0].zMm)
        )
        var reached = false
        var frames = 0
        while !reached && frames < 1_500 {
            let res = Engine.step(
                state: walkState,
                command: Map3DStationWalkCommand(dtMs: 100, inputMode: .guidedRoute, guidedRouteID: transferRoute.id),
                layout: layout
            )
            walkState = res.state
            let zone = try XCTUnwrap(layout.zone(forStorey: walkState.storeyCode))
            XCTAssertTrue(Engine.isWalkable(Map3DWalkPointXZMm(xMm: walkState.xMm, zMm: walkState.zMm), in: zone))
            reached = res.reachedDestination
            frames += 1
        }
        XCTAssertTrue(reached, "red-to-orange should complete within 1500 frames")
        XCTAssertEqual(walkState.storeyCode, "B3")
    }

    // MARK: - 5-ray anti-clipping camera, asymmetric damping & avatar fade

    func testAllFiveRaysPullBackAsymmetricDampingAndAvatarFade() {
        var state = Engine.enterStation(
            layout: Spec.minquanWestLayout, storeyCode: "B2",
            startXZMm: Map3DWalkPointXZMm(xMm: 0, zMm: 0), headingDecideg: 0,
            cameraMode: .overShoulderMiniature, boomPresetIndex: 1
        )
        state.pitchDecideg = 0
        // Anchor is at (380, -10_550, 0), camera pulls back along +Z (facing North).
        let rayOffsetBlockers: [(String, Map3DWalkBox3DMm)] = [
            ("center", Map3DWalkBox3DMm(id: "c", minXMm: 360, maxXMm: 400, minYMm: -10_570, maxYMm: -10_530, minZMm: 1_500, maxZMm: 1_700)),
            ("left", Map3DWalkBox3DMm(id: "l", minXMm: 110, maxXMm: 150, minYMm: -10_570, maxYMm: -10_530, minZMm: 1_500, maxZMm: 1_700)),
            ("right", Map3DWalkBox3DMm(id: "r", minXMm: 610, maxXMm: 650, minYMm: -10_570, maxYMm: -10_530, minZMm: 1_500, maxZMm: 1_700)),
            ("up", Map3DWalkBox3DMm(id: "u", minXMm: 360, maxXMm: 400, minYMm: -10_370, maxYMm: -10_330, minZMm: 1_500, maxZMm: 1_700)),
            ("down", Map3DWalkBox3DMm(id: "d", minXMm: 360, maxXMm: 400, minYMm: -10_720, maxYMm: -10_680, minZMm: 1_500, maxZMm: 1_700)),
        ]
        for (label, box) in rayOffsetBlockers {
            let cam = Engine.resolveCamera(state: state, zone: nil, blockers: [box], dtMs: 16)
            XCTAssertEqual(cam.nearestRayHitMm, 1_500, "ray \(label) should hit at 1500 mm")
            XCTAssertEqual(cam.targetBoomMm, 1_250, "ray \(label) target boom")
            XCTAssertEqual(cam.resolvedBoomMm, 1_250, "ray \(label) instant pull-in")
            XCTAssertTrue(cam.pullInTriggered, "ray \(label) pullInTriggered")
        }

        // Steep upward look hits B2 ceiling slab (-8_000 mm) and pulls boom in cleanly.
        var steepState = state
        steepState.pitchDecideg = 550
        let ceilingCam = Engine.resolveCamera(
            state: steepState, zone: Spec.minquanWestLayout.zone(forStorey: "B2"), blockers: [], dtMs: 16
        )
        XCTAssertNotNil(ceilingCam.nearestRayHitMm)
        XCTAssertLessThan(ceilingCam.resolvedBoomMm, Spec.overShoulderBoomMediumMm)

        // Asymmetric release: smooth gradual return to full 4_100 mm boom over multiple frames.
        var releaseState = state
        releaseState.currentBoomMm = 600
        var previousBoom = 600
        var frames = 0
        while releaseState.currentBoomMm < Spec.overShoulderBoomMediumMm && frames < 400 {
            let cam = Engine.resolveCamera(state: releaseState, zone: nil, blockers: [], dtMs: 16)
            XCTAssertFalse(cam.pullInTriggered)
            XCTAssertGreaterThan(cam.resolvedBoomMm, previousBoom)
            previousBoom = cam.resolvedBoomMm
            releaseState.currentBoomMm = cam.resolvedBoomMm
            frames += 1
        }
        XCTAssertEqual(releaseState.currentBoomMm, Spec.overShoulderBoomMediumMm)
        XCTAssertGreaterThan(frames, 10, "release must be smooth, not instant")

        // Avatar fade curve boundaries.
        XCTAssertEqual(Engine.avatarOpacityPermille(boomMm: 1_000, cameraMode: .overShoulderMiniature), 1_000)
        XCTAssertEqual(Engine.avatarOpacityPermille(boomMm: 900, cameraMode: .overShoulderMiniature), 1_000)
        XCTAssertEqual(Engine.avatarOpacityPermille(boomMm: 725, cameraMode: .overShoulderMiniature), 500)
        XCTAssertEqual(Engine.avatarOpacityPermille(boomMm: 600, cameraMode: .overShoulderMiniature), 142)
        XCTAssertEqual(Engine.avatarOpacityPermille(boomMm: 550, cameraMode: .overShoulderMiniature), 0)
        XCTAssertEqual(Engine.avatarOpacityPermille(boomMm: 400, cameraMode: .overShoulderMiniature), 0)
        XCTAssertEqual(Engine.avatarOpacityPermille(boomMm: 4_100, cameraMode: .firstPerson1600Mm), 0)

        // Preset cycling and shoulder toggle.
        let cycled = Engine.cyclingBoomPreset(Engine.cyclingBoomPreset(state))
        XCTAssertEqual(cycled.boomPresetIndex, 0)
        XCTAssertEqual(Engine.togglingShoulderSide(state).shoulderSide, .left)
    }

    // MARK: - First-person, outdoor ground guard, and Map3DFollow.Pose.Rig adapter

    func testFirstPersonOutdoorGroundGuardAndFollowRigAdapter() throws {
        let elevatedLayout = try XCTUnwrap(Engine.generateOutdoorPlatformLayout(Spec.outdoorElevated120x9Spec))
        let fpState = Engine.withCameraMode(
            .firstPerson1600Mm,
            state: Engine.enterStation(
                layout: elevatedLayout, storeyCode: "PLAT",
                startXZMm: Map3DWalkPointXZMm(xMm: 0, zMm: 0), headingDecideg: 900, currentGameSpeed: 4
            )
        )
        XCTAssertEqual(fpState.currentBoomMm, 0)
        XCTAssertEqual(fpState.avatarOpacityPermille, 0)

        let res = Engine.step(
            state: fpState,
            command: Map3DStationWalkCommand(
                dtMs: 16, inputMode: .tapToMove,
                outdoorGroundHeightMm: 0,
                outdoorOverheadDeckBottomMm: 15_000,
                outdoorOverheadDeckTopMm: 17_000
            ),
            layout: elevatedLayout
        )
        XCTAssertEqual(res.camera.anchorMm.yMm, 13_600)
        XCTAssertEqual(res.camera.eyeMm.yMm, 13_200)
        XCTAssertEqual(res.camera.groundClearanceOutcome, .clampedBelowDeck)

        // Swift-only Map3DFollow.Pose.Rig conversion preserves exact eye & orientation with zooms == false.
        let origin = Map3DPoint(100, 0, -50)
        let rig = Engine.toFollowRig(camera: res.camera, origin: origin)
        XCTAssertFalse(rig.zooms)
        XCTAssertEqual(rig.anchor.x, 100, accuracy: 0.001)
        XCTAssertEqual(rig.anchor.y, 13.6, accuracy: 0.001)
        XCTAssertEqual(rig.anchor.z, -50, accuracy: 0.001)
        XCTAssertEqual(rig.offset.y, -0.4, accuracy: 0.001)
        XCTAssertEqual(rig.heading, .pi / 2, accuracy: 0.001)
        XCTAssertEqual(rig.lookDown, 4.0 * .pi / 180, accuracy: 0.001)
        XCTAssertEqual(rig.lens, 58.0 * .pi / 180, accuracy: 0.001)

        // Verify Map3DFollow places the camera at the exact rig eye even in portrait viewport.
        let pose = Map3DFollow.Pose(forward: Map3DPoint(1, 0, 0), nose: origin, rail: origin, rig: rig)
        let baseCam = Map3DCamera(target: origin, distance: 120, heading: 0, viewport: (width: 390, height: 844))
        let followedCam = Map3DFollow(train: TrainID(rawValue: 1)).camera(following: pose, from: baseCam, elapsed: 0.016)
        XCTAssertEqual(followedCam.heading, rig.heading, accuracy: 0.001)
        XCTAssertEqual(followedCam.lens ?? 0, rig.lens, accuracy: 0.001)
        let expectedEye = rig.anchor + rig.offset
        XCTAssertEqual(followedCam.eye.x, expectedEye.x, accuracy: 0.01)
        XCTAssertEqual(followedCam.eye.y, expectedEye.y, accuracy: 0.01)
        XCTAssertEqual(followedCam.eye.z, expectedEye.z, accuracy: 0.01)
    }

    // MARK: - Speed lock & trilingual accessibility strings

    func testEntryExitSpeedLockAndTrilingualAccessibility() {
        let entered = Engine.enterStation(layout: Spec.minquanWestLayout, storeyCode: "B1", currentGameSpeed: 8)
        XCTAssertEqual(entered.savedGameSpeedBeforeEntry, 8)
        XCTAssertEqual(Engine.exitStationRestoredGameSpeed(entered), 8)
        var noSaved = entered
        noSaved.savedGameSpeedBeforeEntry = nil
        XCTAssertEqual(Engine.exitStationRestoredGameSpeed(noSaved), Spec.forcedWalkGameSpeedMultiplier)

        XCTAssertEqual(Engine.language(from: .english), .en)
        XCTAssertEqual(Engine.language(from: .traditionalChinese), .zhHant)
        XCTAssertEqual(Engine.language(from: .japanese), .ja)

        for mode in Map3DStationWalkInputMode.allCases {
            let texts = Map3DStationWalkLanguage.allCases.map { Engine.inputModeHint(mode, language: $0) }
            XCTAssertEqual(Set(texts).count, 3, mode.rawValue)
            XCTAssertTrue(texts.allSatisfy { !$0.isEmpty })
        }
        for mode in Map3DStationWalkCameraMode.allCases {
            let texts = Map3DStationWalkLanguage.allCases.map { Engine.cameraModeHint(mode, language: $0) }
            XCTAssertEqual(Set(texts).count, 3, mode.rawValue)
        }
        let sampleEvents: [Map3DStationWalkAnnouncement] = [
            .init(kind: .enteredStation, storeyCode: "1F", targetLabelKey: "", distanceM: 0, isPlatform: false, isStepFree: true),
            .init(kind: .movedOnStorey, storeyCode: "B2", targetLabelKey: "", distanceM: 12, isPlatform: false, isStepFree: true),
            .init(kind: .clampedAtBoundary, storeyCode: "B1", targetLabelKey: "", distanceM: 0, isPlatform: true, isStepFree: true),
            .init(kind: .clampedAtBoundary, storeyCode: "B2", targetLabelKey: "", distanceM: 0, isPlatform: false, isStepFree: true),
            .init(kind: .changedStorey, storeyCode: "B2", targetLabelKey: "lift-gl-b2", distanceM: 12, isPlatform: false, isStepFree: true),
            .init(kind: .changedStorey, storeyCode: "B3", targetLabelKey: "stairs-b2-b3", distanceM: 12, isPlatform: true, isStepFree: false),
            .init(kind: .guidedStep, storeyCode: "1F", targetLabelKey: "gate-1f", distanceM: 20, isPlatform: false, isStepFree: false),
            .init(kind: .arrivedDestination, storeyCode: "B3", targetLabelKey: "platform-orange", distanceM: 5, isPlatform: true, isStepFree: false),
            .init(kind: .cameraModeChanged, storeyCode: "B1", targetLabelKey: Map3DStationWalkCameraMode.firstPerson1600Mm.rawValue, distanceM: 0, isPlatform: true, isStepFree: true),
        ]
        for event in sampleEvents {
            let texts = Map3DStationWalkLanguage.allCases.map { Engine.accessibilityText(event, language: $0) }
            XCTAssertEqual(Set(texts).count, 3, event.kind.rawValue)
            XCTAssertTrue(texts.allSatisfy { !$0.isEmpty })
        }
    }

    // MARK: - 16 cross-platform worked cases & FNV-1a 64-bit digest pin

    func testWorkedCasesMatchRegistryAndFNV1aDigestPin() {
        XCTAssertEqual(Engine.mismatches(), [])
        XCTAssertEqual(Engine.allLines(), Spec.cases.map(\.expectedLine))
        XCTAssertEqual(Engine.computedCasesDigestFNV1a64(), Spec.standardCasesDigestFNV1a64)
        XCTAssertEqual(Engine.hex16(Engine.computedCasesDigestFNV1a64()), "f10fd67fe11a6304")
    }

    // MARK: - 10,000 random tap-to-move stress test (0 wall clips, 0 falls, 0 yellow-line crossings)

    func testTenThousandRandomTapStressZeroViolationsAndDigest() throws {
        var rngState: UInt64 = 2_071
        func next(_ bound: Int) -> Int {
            rngState = rngState &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((rngState >> 33) % UInt64(bound))
        }

        let layout = Spec.minquanWestLayout
        let outdoorLayout = try XCTUnwrap(Engine.generateOutdoorPlatformLayout(Spec.outdoorIsland120x9Spec))
        var states: [Map3DStationWalkState] = layout.zones.map { zone in
            Engine.enterStation(layout: layout, storeyCode: zone.storeyCode)
        } + [Engine.enterStation(layout: outdoorLayout, storeyCode: "PLAT")]

        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for i in 0 ..< 10_000 {
            let idx = i % states.count
            let isOutdoor = idx == states.count - 1
            let activeLayout = isOutdoor ? outdoorLayout : layout
            let zone = try XCTUnwrap(activeLayout.zone(forStorey: states[idx].storeyCode))
            let cmd = Map3DStationWalkCommand(
                dtMs: 16 + next(85),
                inputMode: .tapToMove,
                tapTargetXZMm: Map3DWalkPointXZMm(xMm: next(300_000) - 150_000, zMm: next(300_000) - 100_000),
                tapFastWalk: next(2) == 1,
                lookYawDeltaDecideg: next(401) - 200,
                lookPitchDeltaDecideg: next(121) - 60,
                reduceMotion: next(5) == 0
            )
            let res = Engine.step(state: states[idx], command: cmd, layout: activeLayout)
            states[idx] = res.state
            let pt = Map3DWalkPointXZMm(xMm: res.state.xMm, zMm: res.state.zMm)

            XCTAssertTrue(Engine.isPointInPolygon(pt, polygon: zone.polygonMm), "wall clip at step \(i) on \(zone.id)")
            for box in zone.obstaclesMm {
                XCTAssertFalse(Engine.isPointInsideObstacle(pt, box: box), "obstacle hit at step \(i) on \(box.id)")
            }
            XCTAssertEqual(res.state.yMm, zone.floorYMm, "fall at step \(i) on \(zone.id)")
            if isOutdoor {
                XCTAssertLessThanOrEqual(abs(pt.xMm), 3_700, "outdoor yellow line crossed at step \(i)")
            }
            if zone.storeyCode == "B3" {
                XCTAssertTrue((-9_200 ... 5_200).contains(pt.zMm), "B3 yellow line crossed at step \(i)")
            }
            if zone.storeyCode == "B1" {
                // B1 physical island across range is [-5_600, +5_600]; with 800 mm yellow line setback, |across| <= 4_800 mm.
                let acrossScaled = (pt.xMm + 19_000) * 9_336 - (pt.zMm - 15_000) * 3_584
                XCTAssertLessThanOrEqual(abs(acrossScaled), 48_050_000, "B1 yellow line crossed at step \(i)")
            }
            let rec = "\(res.state.storeyCode),\(res.state.xMm),\(res.state.yMm),\(res.state.zMm),\(res.state.headingDecideg),\(res.camera.resolvedBoomMm),\(res.camera.avatarOpacityPermille)\n"
            for byte in rec.utf8 {
                hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
            }
        }
        XCTAssertEqual(Engine.hex16(hash), "57afbc62e0712aaa")
    }

    // MARK: - Determinism, Codable, and zero-float source guard

    func testDeterministicAndCodable() throws {
        XCTAssertEqual(Engine.allLines(), Engine.allLines())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()

        let layoutData = try encoder.encode(Spec.minquanWestLayout)
        XCTAssertEqual(try decoder.decode(Map3DStationWalkLayout.self, from: layoutData), Spec.minquanWestLayout)
        XCTAssertEqual(try encoder.encode(Spec.minquanWestLayout), layoutData)

        let casesData = try encoder.encode(Spec.cases)
        XCTAssertEqual(try decoder.decode([Map3DStationWalkCase].self, from: casesData), Spec.cases)

        let state = Engine.enterStation(layout: Spec.minquanWestLayout, storeyCode: "B2", currentGameSpeed: 3)
        let result = Engine.step(state: state, command: Map3DStationWalkCommand(dtMs: 16), layout: Spec.minquanWestLayout)
        let resultData = try encoder.encode(result)
        XCTAssertEqual(try decoder.decode(Map3DStationWalkStepResult.self, from: resultData), result)
    }

    func testCoreSpecAndEngineContainZeroFloatingPointAndZeroPlatformImports() throws {
        let specSrc = try String(
            contentsOf: Self.root.appendingPathComponent("Sources/GamePresentation/Map3DStationWalkSpec.swift"),
            encoding: .utf8
        )
        let engineSrc = try String(
            contentsOf: Self.root.appendingPathComponent("Sources/GamePresentation/Map3DStationWalkEngine.swift"),
            encoding: .utf8
        )
        let engineCore = engineSrc.components(separatedBy: "// MARK: - Swift-only DisplayLanguage & Map3DFollow.Pose.Rig adapters").first ?? engineSrc

        for (name, raw) in [("Spec", specSrc), ("EngineCore", engineCore)] {
            let noComments = raw
                .replacingOccurrences(of: "//.*", with: "", options: .regularExpression)
                .replacingOccurrences(of: "\"[^\"]*\"", with: "\"\"", options: .regularExpression)
            XCTAssertNil(
                noComments.range(of: #"\b(Float|Double|CGFloat)\b|\d\.\d"#, options: .regularExpression),
                "\(name) must not use floating-point types or literals"
            )
            XCTAssertNil(
                noComments.range(of: #"\bimport\s+(Metal|UIKit|SwiftUI|AppKit|GameCore)\b"#, options: .regularExpression),
                "\(name) must not import rendering, UI, or GameCore modules"
            )
        }
    }
}
