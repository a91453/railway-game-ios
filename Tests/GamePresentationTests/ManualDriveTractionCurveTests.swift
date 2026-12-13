@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1401: each kind of train pulls and brakes by its own curve
/// (``ManualDrive/TractionCurve``) when it is driven by hand.
final class ManualDriveTractionCurveTests: XCTestCase {
    typealias Curve = ManualDrive.TractionCurve
    typealias Template = ManualDrive.TractionCurve.Template

    // MARK: The templates

    func testEveryTemplateHasAKneeAFadeAndAnEmergencyBrakeStrongerThanTheService() {
        let expected: [Template: (power: Double, fade: Double, emergency: Double, lowSpeed: Double)] = [
            .highSpeed: (0.47, 0.85, 1.33, 1.8), .intercity: (0.30, 0.90, 1.20, 1), .japanese: (0.30, 0.90, 1.21, 1),
            .metro: (0.45, 1.00, 1.35, 1), .tram: (0.50, 1.00, 1.25, 1), .diesel: (0.30, 0.90, 1.20, 1), .steam: (0.25, 0.85, 1.20, 1),
        ]
        XCTAssertEqual(Set(expected.keys), Set(Template.allCases))
        for template in Template.allCases {
            let curve = Curve(template)
            guard let figures = expected[template] else {
                XCTFail("\(template) has no figures")
                continue
            }
            XCTAssertEqual(curve.template, template)
            XCTAssertEqual(curve.powerShare, figures.power)
            XCTAssertEqual(curve.fadeShare, figures.fade)
            XCTAssertEqual(curve.emergencyRatio, figures.emergency)
            XCTAssertEqual(curve.lowSpeedBrake, figures.lowSpeed)
            XCTAssertGreaterThan(curve.powerShare, 0, "\(template)")
            XCTAssertLessThanOrEqual(curve.powerShare, curve.fadeShare, "\(template)")
            XCTAssertLessThanOrEqual(curve.fadeShare, 1, "\(template)")
            XCTAssertGreaterThan(curve.emergencyRatio, 1, "\(template)")
            XCTAssertGreaterThanOrEqual(curve.lowSpeedBrake, 1, "\(template): never weaker than the timetable's")
        }
    }

    func testEveryTrainTypeHasAKind() {
        for type in TrainType.allCases {
            let performance = type.spec.performance ?? .standard
            let template = Template(type: type, performance: performance)
            switch type.spec.family {
            case .highSpeed: XCTAssertEqual(template, .highSpeed, type.rawValue)
            case .metro: XCTAssertEqual(template, .metro, type.rawValue)
            case .special: XCTAssertTrue([.metro, .highSpeed].contains(template), type.rawValue)
            case .railway: XCTAssertNotNil(Template.railwayTypes[type.rawValue], "\(type.rawValue): a railway type is named, not guessed")
            }
            XCTAssertEqual(ManualDrive.Train(performance, type: type).traction, Curve(template), type.rawValue)
        }
        XCTAssertEqual(Template(type: .highSpeed, performance: .highSpeed), .highSpeed)
        XCTAssertEqual(Template(type: .emu3000, performance: .emu3000), .intercity)
        XCTAssertEqual(Template(type: .steam, performance: .steam), .steam)
        XCTAssertEqual(Template(type: .maglev, performance: .highSpeed), .highSpeed, "a maglev at 300 km/h")
        XCTAssertEqual(Template(type: .maglev, performance: .metro), .metro, "a maglev at 80 km/h")
        for code in ["C381", "APM", "MONORAIL"] {
            XCTAssertEqual(Template(type: TrainType(rawValue: code), performance: .metroC381), .metro, code)
        }
        XCTAssertEqual(Template(type: TrainType(rawValue: "DR3100"), performance: .dieselExpress), .diesel)
        XCTAssertEqual(Template(type: TrainType(rawValue: "SUMMER"), performance: .midsummerFormosa), .steam, "behind a steam locomotive")
        XCTAssertEqual(Template(type: TrainType(rawValue: "KEIKYU1000"), performance: .keikyuNew1000), .japanese)
        // Every name in the table is a type the catalog has.
        for code in Template.railwayTypes.keys {
            XCTAssertNotNil(TrainType(rawValue: code), code)
        }
    }

    func testTheStandardCarRunsAsItsPerformanceSays() {
        XCTAssertEqual(Template(type: nil, performance: .standard), .intercity)
        XCTAssertEqual(Template(type: nil, performance: .highSpeed), .highSpeed)
        XCTAssertEqual(Template(type: nil, performance: .metro), .metro)
        XCTAssertEqual(Template(type: nil, performance: .metroC381), .metro)
        XCTAssertEqual(Template(type: nil, performance: .steam), .steam)
        XCTAssertEqual(Template(type: nil, performance: .dieselRailcar), .diesel)
        XCTAssertEqual(Template(type: nil, performance: .keikyuNew1000), .japanese)
        XCTAssertEqual(Template(type: nil, performance: .emu800), .intercity)
        // A performance of its own: by its figures.
        XCTAssertEqual(Template(performance: TrainPerformance(acceleration: 1_800, braking: 2_000, topSpeed: 260)), .highSpeed)
        XCTAssertEqual(Template(performance: TrainPerformance(acceleration: 3_300, braking: 3_600, topSpeed: 70)), .metro)
        XCTAssertEqual(Template(performance: TrainPerformance(acceleration: 1_000, braking: 2_000, topSpeed: 70)), .intercity)
        for spec in TrainPerformanceCatalog.builtIn {
            XCTAssertTrue(Template.allCases.contains(Template(performance: spec.performance)), spec.code)
        }
        XCTAssertEqual(ManualDrive.Train(.highSpeed).traction.template, .highSpeed)
        XCTAssertEqual(ManualDrive.Train(acceleration: 0.5, braking: 0.7, topSpeed: 30, rolling: 0).traction.template, .intercity)
    }

    // MARK: Full power and the power steps

    func testTheCurveIsWholeAtBothKneesAndNeverRises() {
        for template in Template.allCases {
            let curve = Curve(template), top = 100.0
            for knee in [top * curve.powerShare, top * curve.fadeShare] {
                let below = curve.fullShare(at: knee * (1 - 1e-9), topSpeed: top), above = curve.fullShare(at: knee * (1 + 1e-9), topSpeed: top)
                XCTAssertEqual(below, above, accuracy: 1e-8, "\(template): no jump at \(knee)")
            }
            var last = 1.0
            for index in 0...1_200 {
                let speed = top * 1.2 * Double(index) / 1_200, share = curve.fullShare(at: speed, topSpeed: top)
                XCTAssertLessThanOrEqual(share, last + 1e-15, "\(template) at \(speed)")
                XCTAssertGreaterThan(share, 0)
                XCTAssertLessThanOrEqual(share, 1)
                last = share
            }
            XCTAssertEqual(curve.fullShare(at: top, topSpeed: top), curve.powerShare * (curve.fadeShare < 1 ? curve.fadeShare : 1),
                           accuracy: 1e-12, "\(template) at its top speed")
            XCTAssertEqual(curve.fullShare(at: .nan, topSpeed: top), 1)
        }
    }

    func testThePowerStepsAreTheirShareOfTheStartHeldUnderTheCurve() {
        for template in Template.allCases {
            let curve = Curve(template), top = 100.0
            for index in 0...100 {
                let speed = top * Double(index) / 100
                let full = curve.fullShare(at: speed, topSpeed: top)
                var last = 0.0
                for step in 1...ManualDrive.Notch.powerSteps {
                    let share = curve.stepShare(step, at: speed, topSpeed: top)
                    XCTAssertGreaterThanOrEqual(share, last, "\(template) P\(step) at \(speed)")
                    XCTAssertLessThanOrEqual(share, full + 1e-15)
                    XCTAssertGreaterThan(share, 0, "it still pulls up to its top speed")
                    XCTAssertEqual(share, min(Double(step) / 5, full), accuracy: 1e-15)
                    last = share
                }
                XCTAssertEqual(curve.stepShare(ManualDrive.Notch.powerSteps, at: speed, topSpeed: top), full)
            }
            // At low speed each step is a fifth more; at the top only the
            // lower steps are told apart.
            for step in 1...5 {
                XCTAssertEqual(curve.stepShare(step, at: top * curve.powerShare * 0.5, topSpeed: top), Double(step) / 5, accuracy: 1e-15)
            }
            XCTAssertEqual(curve.stepShare(0, at: 10, topSpeed: top), 0)
            XCTAssertEqual(curve.stepShare(9, at: 10, topSpeed: top), curve.fullShare(at: 10, topSpeed: top))
        }
        // A high-speed train at 250 km/h: steps 3 to 5 pull alike.
        let curve = Curve(.highSpeed), top = 300 / 3.6, speed = 250 / 3.6
        XCTAssertLessThan(curve.fullShare(at: speed, topSpeed: top), 0.6)
        XCTAssertEqual(curve.stepShare(3, at: speed, topSpeed: top), curve.stepShare(5, at: speed, topSpeed: top))
        XCTAssertLessThan(curve.stepShare(2, at: speed, topSpeed: top), curve.stepShare(3, at: speed, topSpeed: top))
    }

    func testWithNoResistanceAStepGainsExactlyItsShare() {
        // A train with no rolling of its own: what the handle gains is the curve's.
        let train = ManualDrive.Train(acceleration: 1, braking: 1, topSpeed: 25, rolling: 0, traction: Curve(.metro))
        XCTAssertEqual(train.resistance(at: 20), 0)
        for (kmh, step) in [(20.0, 2), (20, 5), (60, 2), (60, 3), (75, 5)] {
            var drive = ManualDrive(train: train, course: .init(stop: 100_000, scheduled: 10_000), speed: kmh / 3.6)
            drive.set(ManualDrive.Notch(step: step))
            for _ in 0..<100 { drive.advance(seconds: ManualDrive.stepSeconds) }
            let expected = train.acceleration * train.traction.stepShare(step, at: drive.speed, topSpeed: train.topSpeed)
            XCTAssertEqual(drive.net, expected, accuracy: 2e-3, "P\(step) at \(kmh) km/h")
        }
    }

    // MARK: The brake

    func testAHighSpeedTrainsBrakeIsStrongerAtLowSpeedAndNeverUnderTheTimetables() {
        let train = ManualDrive.Train(.highSpeed), curve = train.traction
        func kmh(_ value: Double) -> Double { value / 3.6 }
        XCTAssertEqual(curve.brakeFactor(at: kmh(300)), 1, accuracy: 1e-12, "at 300 km/h the timetable's")
        XCTAssertEqual(curve.brakeFactor(at: kmh(330)), 1, accuracy: 1e-12)
        XCTAssertEqual(curve.brakeFactor(at: kmh(70)), 1.8, accuracy: 1e-12)
        XCTAssertEqual(curve.brakeFactor(at: 0), 1.8, accuracy: 1e-12)
        XCTAssertEqual(curve.brakeFactor(at: kmh(185)), 1.4, accuracy: 1e-12, "straight between")
        let ratio = curve.brakeFactor(at: kmh(300)) / curve.brakeFactor(at: kmh(70))
        XCTAssertGreaterThanOrEqual(ratio, 0.45)
        XCTAssertLessThanOrEqual(ratio, 0.56, "some 0.55 of the low-speed brake at 300 km/h")
        // Brake step 5 in km/h a second: 1.5 at 300 km/h, 2.7 under 70.
        let five = ManualDrive.timetableBrakeStep
        XCTAssertEqual(train.braking(step: five, at: kmh(300)) * 3.6, 1.5, accuracy: 1e-9)
        XCTAssertEqual(train.braking(step: five, at: kmh(60)) * 3.6, 2.7, accuracy: 1e-9)
        var last = Double.infinity
        for index in 0...330 {
            let speed = kmh(Double(index)), factor = curve.brakeFactor(at: speed)
            XCTAssertLessThanOrEqual(factor, last + 1e-12, "it eases as the speed rises")
            XCTAssertLessThanOrEqual(abs(factor - (last.isFinite ? last : factor)), 0.8 / 230 + 1e-12, "with no jump")
            XCTAssertGreaterThanOrEqual(train.braking(step: five, at: speed), train.braking - 1e-12, "never under the timetable's")
            XCTAssertGreaterThan(train.emergencyBraking(at: speed), train.serviceBraking(at: speed), "the emergency brake beyond the service")
            XCTAssertEqual(train.serviceBraking(at: speed), train.braking(step: ManualDrive.Notch.brakeSteps, at: speed), accuracy: 1e-12)
            last = factor
        }
    }

    func testEveryOtherKindBrakesAlikeAtAnySpeedAndItsEmergencyBrakeIsItsOwn() {
        for template in Template.allCases where template != .highSpeed {
            let train = ManualDrive.Train(acceleration: 1, braking: 1, topSpeed: 40, rolling: 0, traction: Curve(template))
            for speed in [0.0, 10, 25, 40] {
                XCTAssertEqual(train.traction.brakeFactor(at: speed), 1, "\(template)")
                for step in 1...ManualDrive.Notch.brakeSteps {
                    XCTAssertEqual(train.braking(step: step, at: speed), Double(step) / Double(ManualDrive.timetableBrakeStep), accuracy: 1e-12)
                }
                XCTAssertEqual(train.emergencyBraking(at: speed), 1.4 * train.traction.emergencyRatio, accuracy: 1e-12)
            }
            XCTAssertEqual(train.emergencyShare, 1.4 * train.traction.emergencyRatio, accuracy: 1e-12)
            XCTAssertGreaterThan(train.emergencyShare, 1.6, "\(template): no weaker than every train's before")
        }
        XCTAssertEqual(ManualDrive.Train(.metro).emergencyShare, 1.4 * 1.35, accuracy: 1e-12)
        XCTAssertEqual(ManualDrive.Train(.emu800).emergencyShare, 1.4 * 1.2, accuracy: 1e-12)
        XCTAssertEqual(ManualDrive.Train(.keikyuNew1000).emergencyShare, 1.4 * 1.21, accuracy: 1e-12)
        XCTAssertEqual(ManualDrive.Train(acceleration: 1, braking: 1, topSpeed: 40, rolling: 0).braking(step: 9, at: 10), 1.4, accuracy: 1e-12)
    }

    // MARK: Driven

    func testDrivenItPullsHardestAwayAndStillReachesItsTopSpeedThenStops() throws {
        for performance in [TrainPerformance.standard, .metro, .highSpeed, .emu800, .keikyuNew1000, .steam, .dieselExpress] {
            let train = ManualDrive.Train(performance)
            var drive = ManualDrive(train: train, course: .init(stop: 1_000_000, scheduled: 100_000))
            drive.set(.fullPower)
            drive.advance(seconds: 3)
            let away = drive.net
            XCTAssertEqual(away, train.acceleration, accuracy: 1e-9, "\(performance): full power from a stand")
            var seconds = 3.0, near: Double?
            while drive.speed < train.topSpeed, seconds < 1_200 {
                drive.advance(seconds: 0.5)
                seconds += 0.5
                XCTAssertFalse(drive.speed.isNaN)
                XCTAssertLessThanOrEqual(drive.speed, train.topSpeed)
                if near == nil, drive.speed >= train.topSpeed * 0.9 { near = drive.net }
            }
            XCTAssertEqual(drive.speed, train.topSpeed, "\(performance): it gets there")
            let high = try XCTUnwrap(near)
            XCTAssertGreaterThan(high, 0, "\(performance)")
            XCTAssertLessThan(high, away * 0.6, "\(performance): near its top speed it gains far less than from a stand")

            // From its top speed: the emergency brake stops it shortest,
            // then the full service brake, then the timetable's step.
            func stand(_ notch: ManualDrive.Notch) -> Double {
                var stopping = ManualDrive(train: train, course: .init(stop: 1_000_000, scheduled: 100_000), speed: train.topSpeed)
                stopping.set(notch)
                var last = 0.0
                while stopping.speed > 0, stopping.elapsed < 1_000 {
                    stopping.advance(seconds: 0.25)
                    XCTAssertGreaterThanOrEqual(stopping.speed, 0)
                    XCTAssertFalse(stopping.distance.isNaN)
                    XCTAssertGreaterThanOrEqual(stopping.distance, last, "it never runs back")
                    last = stopping.distance
                }
                XCTAssertEqual(stopping.speed, 0, "\(performance) \(notch.mark)")
                return stopping.distance
            }
            let service = stand(ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep)), full = stand(.fullBrake), emergency = stand(.emergency)
            XCTAssertLessThan(emergency, full, "\(performance)")
            XCTAssertLessThan(full, service, "\(performance)")
            // Never longer than the timetable's braking and the brake's coming on.
            let timetable = train.topSpeed * train.topSpeed / (2 * train.braking)
            XCTAssertLessThanOrEqual(service, timetable + train.topSpeed, "\(performance)")
        }
    }

    func testAHighSpeedTrainStopsShorterThanItsTimetableFrom300() {
        let train = ManualDrive.Train(.highSpeed)
        var drive = ManualDrive(train: train, course: .init(stop: 100_000, scheduled: 10_000), speed: train.topSpeed)
        drive.set(ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep))
        drive.advance(seconds: 3)
        let high = -drive.net
        while drive.speedKMH > 60 { drive.advance(seconds: 0.5) }
        drive.advance(seconds: 2)
        let low = -drive.net
        XCTAssertGreaterThan(low, high * 1.3, "it brakes harder as it slows: \(high) then \(low)")
        while drive.speed > 0 { drive.advance(seconds: 0.5) }
        let timetable = train.topSpeed * train.topSpeed / (2 * train.braking)
        XCTAssertLessThan(drive.distance, timetable * 0.8, "the timetable's step brakes harder than the timetable assumes, never softer")
        XCTAssertGreaterThan(drive.distance, timetable * 0.5)
    }

    func testOnAWetRailAHighSpeedTrainsBrakeHoldsAtTheTimetablesStepAtAnySpeed() {
        let train = ManualDrive.Train(.highSpeed)
        for kmh in [280.0, 160, 60] {
            var drive = ManualDrive(train: train, course: .init(stop: 100_000, scheduled: 10_000, rail: .wet), speed: kmh / 3.6)
            drive.set(ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep))
            for _ in 0..<200 where drive.speed > 0 { drive.advance(seconds: ManualDrive.stepSeconds) }
            XCTAssertEqual(drive.slips, 0, "\(kmh) km/h: the rain takes the timetable's step")
        }
        // The full service brake slides in the rain, as any train's.
        var full = ManualDrive(train: train, course: .init(stop: 100_000, scheduled: 10_000, rail: .wet), speed: 60 / 3.6)
        full.set(.fullBrake)
        for _ in 0..<200 where full.speed > 0 { full.advance(seconds: ManualDrive.stepSeconds) }
        XCTAssertGreaterThan(full.slips, 0)
    }

    func testATSPStillStopsAHighSpeedTrainAtFullPowerBeforeItsPlatformsEnd() throws {
        let train = ManualDrive.Train(.highSpeed)
        var drive = ManualDrive(train: train, course: .init(stop: 9_000, scheduled: 600), speed: train.topSpeed, protects: true)
        drive.set(.fullPower)
        var frames = 0
        while !drive.isOver, frames < 60 * 900 {
            drive.advance(seconds: 1.0 / 60)
            frames += 1
        }
        let result = try XCTUnwrap(drive.result)
        XCTAssertEqual(result.outcome, .stopped)
        XCTAssertTrue(result.protected)
        XCTAssertGreaterThan(result.offset, 0)
        XCTAssertLessThanOrEqual(result.offset, ManualDrive.ATSP.bufferMetres)
        XCTAssertEqual(drive.protectionBraking, train.braking * ManualDrive.ATSP.brakeShare, accuracy: 1e-12,
                       "its curve is drawn for the timetable's figures, which the brake never falls under")
    }
}
