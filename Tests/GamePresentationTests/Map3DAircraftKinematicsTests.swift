import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1210: aircraft approach flare (`x + (1 - x) * x^5`), post-touchdown
/// nose-wheel derotation, smooth take-off rotation, C¹ lift-off climb transition
/// and landing-gear retraction kinematics.
final class Map3DAircraftKinematicsTests: XCTestCase {
    private typealias K = Map3DAircraft.Kinematics

    func testFlareCurveBoundaryValuesC1EntryAndZeroTouchdownSinkRate() {
        XCTAssertEqual(K.flareProgress(0), 0, accuracy: 1e-12)
        XCTAssertEqual(K.flareProgress(1), 1, accuracy: 1e-12)
        XCTAssertEqual(K.flareProgress(-0.5), 0, accuracy: 1e-12)
        XCTAssertEqual(K.flareProgress(1.5), 1, accuracy: 1e-12)
        XCTAssertEqual(K.flareProgress(.nan), 0)

        // C⁰ and C¹ continuity at flareDistance (300 m).
        let L = K.flareDistance
        let eps = 1e-4
        let hBefore = K.landingApproachHeight(distanceOut: L + eps)
        let hAt = K.landingApproachHeight(distanceOut: L)
        let hAfter = K.landingApproachHeight(distanceOut: L - eps)
        XCTAssertEqual(hAt, L * Map3DAircraft.glide, accuracy: 1e-9)
        let slopeAbove = (hBefore - hAt) / eps
        let slopeBelow = (hAt - hAfter) / eps
        XCTAssertEqual(slopeAbove, Map3DAircraft.glide, accuracy: 1e-5)
        XCTAssertEqual(slopeBelow, Map3DAircraft.glide, accuracy: 1e-5)

        // Touchdown height is 0 and touchdown vertical slope approaches 0.
        XCTAssertEqual(K.landingApproachHeight(distanceOut: 0), 0, accuracy: 1e-12)
        let nearTouchdownSlope = K.landingApproachHeight(distanceOut: 0.05) / 0.05
        XCTAssertLessThan(nearTouchdownSlope, Map3DAircraft.glide * 0.01, "touchdown vertical velocity approaches 0")

        // Strict monotonic descent with zero NaN or negative altitude.
        var previous = Double.infinity
        for out in stride(from: 600.0, through: 0.0, by: -2.0) {
            let h = K.landingApproachHeight(distanceOut: out)
            XCTAssertTrue(h.isFinite && h >= 0)
            XCTAssertLessThanOrEqual(h, previous)
            previous = h
        }
    }

    func testApproachPitchAndFrontWheelDerotationAreSmooth() {
        let L = K.flareDistance
        XCTAssertEqual(K.landingApproachPitch(distanceOut: L + 100), K.approachPitch, accuracy: 1e-9)
        XCTAssertEqual(K.landingApproachPitch(distanceOut: L), K.approachPitch, accuracy: 1e-9)
        XCTAssertEqual(K.landingApproachPitch(distanceOut: 0), K.touchdownPitch, accuracy: 1e-9)

        // Exact C⁰ match across touchdown (out = 0 -> t = 0) and gentle nose lowering to 0.
        XCTAssertEqual(K.landingDerotationPitch(secondsAfterTouchdown: 0), K.touchdownPitch, accuracy: 1e-9)
        XCTAssertEqual(K.landingDerotationPitch(secondsAfterTouchdown: K.derotationDuration), 0, accuracy: 1e-9)
        XCTAssertEqual(K.landingDerotationPitch(secondsAfterTouchdown: K.derotationDuration + 10), 0, accuracy: 1e-9)

        // Monotonic nose lowering during derotation.
        var previous = K.touchdownPitch + 1e-6
        for t in stride(from: 0.0, through: K.derotationDuration + 1.0, by: 0.1) {
            let pitch = K.landingDerotationPitch(secondsAfterTouchdown: t)
            XCTAssertTrue(pitch.isFinite && pitch >= 0)
            XCTAssertLessThanOrEqual(pitch, previous)
            previous = pitch
        }
        // Derivative at both ends of derotation is near zero (no nose slam).
        let startSlope = abs(K.landingDerotationPitch(secondsAfterTouchdown: 0.02) - K.touchdownPitch) / 0.02
        let endSlope = abs(K.landingDerotationPitch(secondsAfterTouchdown: K.derotationDuration - 0.02)) / 0.02
        XCTAssertLessThan(startSlope, 0.005)
        XCTAssertLessThan(endSlope, 0.005)
    }

    func testTakeOffRotationClimbTransitionAndGearRetractionAreSmooth() {
        let rollDuration = 32.0
        XCTAssertEqual(K.takeOffRotationPitch(rollTime: 0, rollDuration: rollDuration), 0)
        XCTAssertEqual(K.takeOffRotationPitch(rollTime: rollDuration - K.rotationDuration, rollDuration: rollDuration), 0)
        XCTAssertEqual(K.takeOffRotationPitch(rollTime: rollDuration, rollDuration: rollDuration), K.liftOffPitch, accuracy: 1e-9)

        // Exact pitch continuity at lift-off.
        XCTAssertEqual(K.climbPitch(secondsAfterLiftOff: 0), K.liftOffPitch, accuracy: 1e-9)
        XCTAssertEqual(K.climbPitch(secondsAfterLiftOff: K.initialClimbPitchDuration), K.initialClimbPitch, accuracy: 1e-9)
        XCTAssertEqual(K.climbPitch(secondsAfterLiftOff: K.gearRetractStart + K.gearRetractDuration + 5), K.steadyClimbPitch, accuracy: 1e-9)

        // Climb position: C¹ lift-off (zero vertical velocity jump, continuous horizontal speed).
        let v0 = 75.0
        let eps = 0.01
        let p0 = K.climbPosition(secondsAfterLiftOff: 0, liftOffSpeed: v0)
        let pEps = K.climbPosition(secondsAfterLiftOff: eps, liftOffSpeed: v0)
        XCTAssertEqual(p0.distance, 0)
        XCTAssertEqual(p0.height, 0)
        XCTAssertEqual(pEps.distance / eps, v0, accuracy: 0.1, "continuous groundspeed at lift-off")
        XCTAssertLessThan(pEps.height / eps, 0.05, "vertical speed ramps smoothly from 0 at lift-off")

        // Beyond liftOffBlendDistance, slope matches exact 9° climb.
        let pA = K.climbPosition(secondsAfterLiftOff: 20, liftOffSpeed: v0)
        let pB = K.climbPosition(secondsAfterLiftOff: 21, liftOffSpeed: v0)
        XCTAssertEqual((pB.height - pA.height) / (pB.distance - pA.distance), Map3DAircraft.climb, accuracy: 1e-6)

        // Gear stays down on ground/approach and early climb, smoothly retracts to 0.
        XCTAssertEqual(K.gearDeployment(phase: .approach, secondsAfterLiftOff: 0), 1)
        XCTAssertEqual(K.gearDeployment(phase: .takeOffRoll, secondsAfterLiftOff: 0), 1)
        XCTAssertEqual(K.gearDeployment(phase: .climb, secondsAfterLiftOff: K.gearRetractStart), 1)
        let midGear = K.gearDeployment(phase: .climb, secondsAfterLiftOff: K.gearRetractStart + K.gearRetractDuration / 2)
        XCTAssertEqual(midGear, 0.5, accuracy: 1e-4)
        XCTAssertEqual(K.gearDeployment(phase: .climb, secondsAfterLiftOff: K.gearRetractStart + K.gearRetractDuration), 0)
    }

    func testEndToEndFlightPoseContinuityAcrossAllAircraftKinds() throws {
        let field = Map3DAircraft.Laid.Field(
            seed: 11,
            airports: [0],
            stands: [],
            runways: [.init(a: Map3DPoint(0, 0, 0), b: Map3DPoint(3_600, 0, 0), length: 3_600)],
            wide: 0.3,
            propeller: 0.2
        )
        for kind in Map3DAircraft.Kind.allCases {
            // Landing sweep: final 12 s of approach through 10 s of rollout at 0.25 s steps.
            let landing = Map3DAircraft.Laid.Flight(time: 1_000, landing: true, runway: 0, kind: kind, livery: 0)
            var lastLanding: Map3DAircraft.Drawn?
            for second in stride(from: 988.0, through: 1_010.0, by: 0.25) {
                let pose = try XCTUnwrap(Map3DAircraft.Laid.pose(of: landing, on: field, second: second, northEast: true), "\(kind) landing @ \(second)")
                XCTAssertTrue(pose.height.isFinite && pose.height >= 0 && pose.pitch.isFinite, "\(kind) finite")
                if let prev = lastLanding {
                    XCTAssertLessThanOrEqual(abs(pose.height - prev.height), 2.0, "\(kind) height smooth @ \(second)")
                    XCTAssertLessThanOrEqual(abs(pose.pitch - prev.pitch), 0.015, "\(kind) pitch smooth @ \(second)")
                }
                lastLanding = pose
            }

            // Take-off sweep: rotation through initial climb and gear retraction at 0.25 s steps.
            let takeOff = Map3DAircraft.Laid.Flight(time: 1_000, landing: false, runway: 0, kind: kind, livery: 0)
            let roll = Map3DAircraft.figures(kind).liftOff / Map3DAircraft.thrust
            var lastTakeOff: Map3DAircraft.Drawn?
            for second in stride(from: 1_000.0 + max(0, roll - 6), through: 1_000.0 + roll + 15, by: 0.25) {
                let pose = try XCTUnwrap(Map3DAircraft.Laid.pose(of: takeOff, on: field, second: second, northEast: true), "\(kind) takeoff @ \(second)")
                XCTAssertTrue(pose.height.isFinite && pose.height >= 0 && pose.pitch.isFinite && pose.gearDeployment.isFinite, "\(kind) finite")
                if let prev = lastTakeOff {
                    XCTAssertLessThanOrEqual(abs(pose.height - prev.height), 4.5, "\(kind) climb height smooth @ \(second)")
                    XCTAssertLessThanOrEqual(abs(pose.pitch - prev.pitch), 0.03, "\(kind) takeoff pitch smooth @ \(second)")
                }
                lastTakeOff = pose
            }
            let climbed = try XCTUnwrap(lastTakeOff)
            XCTAssertEqual(climbed.gearDeployment, 0, accuracy: 1e-4, "\(kind) gear retracted after 15 s climb")
        }
    }
}
