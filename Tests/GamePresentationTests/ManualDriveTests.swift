@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 686: a run the player drives by hand on the 3D map.
final class ManualDriveTests: XCTestCase {
    private let train = ManualDrive.Train(.standard)

    /// How long the timetable's train takes over `metres` from a stand to a
    /// stand: full power, top speed, its braking.
    private func timetableSeconds(_ metres: Double, train: ManualDrive.Train) -> Double {
        let up = train.topSpeed * train.topSpeed / (2 * train.acceleration), down = train.topSpeed * train.topSpeed / (2 * train.braking)
        precondition(metres > up + down)
        return train.topSpeed / train.acceleration + train.topSpeed / train.braking + (metres - up - down) / train.topSpeed
    }

    /// Decision 1401: the matching second-by-second timetable speeds so
    /// ``ManualDrive/allowance(train:course:speeds:)`` gives the same
    /// power-curve allowance the live session adds (decision 1234).
    private func timetableSpeeds(_ metres: Double, train: ManualDrive.Train) -> [Double] {
        let up = train.topSpeed / train.acceleration, down = train.topSpeed / train.braking
        let total = timetableSeconds(metres, train: train)
        let cruiseEnd = total - down
        return stride(from: 0.5, to: total, by: 1).map {
            $0 < up ? train.acceleration * $0 : $0 < cruiseEnd ? train.topSpeed : max(0, train.braking * (total - $0))
        }
    }

    /// Full power, then the timetable's brake step from where it stops the
    /// train a little short, then a light brake to the mark.
    private func driveByTheBook(_ drive: inout ManualDrive) {
        drive.set(.fullPower)
        while !drive.isOver {
            // What the brake still to come on, and the one on now, need.
            let braking = drive.train.braking
            let needed = drive.speed * drive.speed / (2 * braking) + drive.speed * (braking / ManualDrive.jerk) / 2 + drive.speed * 0.05
            if drive.notch.step > 0, drive.remaining <= needed + 3 {
                drive.set(ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep))
            } else if drive.notch.step < 0, drive.speed > 0.2 {
                // Eases or tightens the brake to stop on the mark.
                let wanted = drive.remaining > 0.2 ? drive.speed * drive.speed / (2 * drive.remaining) : braking * 1.4
                let step = Int((wanted / braking * Double(ManualDrive.timetableBrakeStep)).rounded(.up))
                drive.set(ManualDrive.Notch(step: -min(max(step, 1), ManualDrive.Notch.brakeSteps)))
            }
            drive.advance(seconds: 1.0 / 60)
        }
    }

    func testTheHandleHasFivePowerStepsSevenBrakeStepsAndTheEmergencyBrake() {
        XCTAssertEqual(ManualDrive.Notch.all.map(\.mark), ["EB", "B7", "B6", "B5", "B4", "B3", "B2", "B1", "N", "P1", "P2", "P3", "P4", "P5"])
        XCTAssertEqual(ManualDrive.Notch.fullPower.raised, .fullPower, "no further than full power")
        XCTAssertEqual(ManualDrive.Notch.emergency.lowered, .emergency)
        XCTAssertEqual(ManualDrive.Notch.neutral.lowered.mark, "B1")
        XCTAssertEqual(ManualDrive.Notch(step: 3).label(in: .traditionalChinese), "加速 3 段")
        XCTAssertEqual(ManualDrive.Notch(step: -4).label(in: .english), "Brake 4")
        XCTAssertEqual(ManualDrive.Notch.emergency.label(in: .traditionalChinese), "緊急煞車")
        XCTAssertEqual(ManualDrive.Notch.neutral.label(in: .traditionalChinese), "空檔")
    }

    func testTheTrainRunsByItsRunningCurvesFigures() {
        XCTAssertEqual(train.acceleration, 1.5 / 3.6, accuracy: 1e-9, "1.5 km/h a second")
        XCTAssertEqual(train.braking, 2.5 / 3.6, accuracy: 1e-9)
        XCTAssertEqual(train.topSpeed, 110 / 3.6, accuracy: 1e-9)
        XCTAssertEqual(ManualDrive.Train(.highSpeed).rolling, 0.45 / 3.6, accuracy: 1e-9, "a train that coasts rolls as its coast says")

        var drive = ManualDrive(train: train, course: .init(stop: 50_000, scheduled: 3_000))
        drive.set(.fullPower)
        drive.advance(seconds: 2)
        drive.advance(seconds: 2)
        XCTAssertEqual(drive.applied, train.acceleration, accuracy: 1e-9, "the pull has come on")
        let speed = drive.speed
        drive.advance(seconds: 4)
        XCTAssertEqual(drive.speed - speed, train.acceleration * 4, accuracy: 1e-6, "full power is its acceleration")
        // Decision 1401: past its knee (33 km/h) its pull falls, so 110
        // km/h takes some 135 seconds from a stand (73 at one rate).
        for _ in 0..<80 { drive.advance(seconds: 2) }
        XCTAssertEqual(drive.speed, train.topSpeed, "never over its top speed")
        XCTAssertEqual(drive.drive, .holding)

        drive.set(.neutral)
        for _ in 0..<5 { drive.advance(seconds: 2) }
        XCTAssertEqual(drive.drive, .coasting)
        XCTAssertLessThan(drive.speed, train.topSpeed, "it rolls, losing a little speed")
        XCTAssertGreaterThan(drive.speedKMH, 108)

        drive.set(ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep))
        for _ in 0..<3 { drive.advance(seconds: 1) }
        XCTAssertEqual(drive.applied, -train.braking, accuracy: 1e-9, "brake step 5 is the timetable's braking")
        XCTAssertEqual(drive.drive, .braking)
        drive.set(.fullBrake)
        for _ in 0..<3 { drive.advance(seconds: 1) }
        XCTAssertEqual(drive.applied, -train.braking * 1.4, accuracy: 1e-9)
        drive.set(.emergency)
        for _ in 0..<3 { drive.advance(seconds: 1) }
        // Decision 1401: the emergency brake is its kind's: an intercity
        // train's 1.2 times the full service brake (1.6 for every train before).
        XCTAssertEqual(train.emergencyShare, 1.4 * 1.2, accuracy: 1e-12)
        XCTAssertEqual(drive.applied, -train.braking * train.emergencyShare, accuracy: 1e-9)
        XCTAssertTrue(drive.usedEmergency)
    }

    func testARunDoesNotDependOnTheFrameRate() {
        func run(frame: Double) -> ManualDrive {
            var drive = ManualDrive(train: train, course: .init(stop: 5_000, scheduled: 300))
            drive.set(.fullPower)
            var time = 0.0
            while time < 30 - 1e-9 {
                drive.advance(seconds: frame)
                time += frame
            }
            return drive
        }
        let slow = run(frame: 0.1), fast = run(frame: 0.02)
        XCTAssertEqual(slow.distance, fast.distance, accuracy: 1e-6)
        XCTAssertEqual(slow.speed, fast.speed, accuracy: 1e-6)
    }

    func testDrivenByTheBookItStopsOnTheMarkOnTimeWithTopMarks() throws {
        for (performance, metres) in [(TrainPerformance.standard, 3_000.0), (.metro, 1_200), (.emu800, 8_000)] {
            let train = ManualDrive.Train(performance)
            // The timetable's whole seconds, plus the power-curve allowance the
            // live session gives (decisions 1234 and 1401).
            let base = timetableSeconds(metres, train: train).rounded(.up)
            let timetable = ManualDrive.Course(stop: metres, scheduled: base)
            let allowance = ManualDrive.allowance(train: train, course: timetable, speeds: timetableSpeeds(metres, train: train))
            var drive = ManualDrive(train: train, course: .init(stop: metres, scheduled: base + allowance))
            driveByTheBook(&drive)
            let result = try XCTUnwrap(drive.result)
            XCTAssertEqual(result.outcome, .stopped)
            XCTAssertLessThan(abs(result.offset), 3, "\(performance)")
            XCTAssertLessThan(abs(result.lateness), 15, "the timetable can be kept: \(result.lateness)")
            XCTAssertEqual(result.handling, ManualDrive.handlingMarks)
            XCTAssertGreaterThanOrEqual(result.total, 85, "\(performance): \(result)")
            XCTAssertTrue([.s, .a].contains(result.grade))
            // Nothing moves once it is over.
            let distance = drive.distance
            drive.set(.fullPower)
            drive.advance(seconds: 5)
            XCTAssertEqual(drive.distance, distance)
            XCTAssertEqual(drive.reading.phase, .over)
        }
    }

    func testTheMarksFallWithTheDistanceFromTheMarkAndTheTimeOffTheTimetable() {
        // Decision 693: marked by the world's rules, from the run's figures
        // in whole world units and milliseconds.
        func marked(offset: Double = 0, lateness: Double = 0) -> ManualDrive.Result {
            ManualDrive.Result(outcome: .stopped, offset: offset, lateness: lateness, overspeedSeconds: 0, usedEmergency: false)
        }
        XCTAssertEqual(marked(offset: -0.5).position, 50)
        XCTAssertEqual(marked(offset: -12.75).position, 25)
        XCTAssertEqual(marked(offset: -25).position, 0)
        XCTAssertEqual(marked(lateness: 32.5).time, 15)
        XCTAssertEqual(marked(offset: -12.75, lateness: 32.5).run(of: TrainID(rawValue: 4)), DrivenRun(
            train: TrainID(rawValue: 4), outcome: .stopped, offset: -816, lateness: 32_500, overspeed: 0, usedEmergency: false
        ))

        // Stopped ten metres short, late: where a light brake from 150 m
        // brings it to a stand, then the same with the mark 10 m on.
        func braked(stop: Double) -> ManualDrive {
            var drive = ManualDrive(train: train, course: .init(stop: stop, scheduled: 20))
            drive.set(.fullPower)
            while drive.distance < 150 { drive.advance(seconds: 0.1) }
            drive.set(ManualDrive.Notch(step: -3))
            while !drive.isOver, drive.speed > 0 { drive.advance(seconds: 0.1) }
            return drive
        }
        let drive = braked(stop: braked(stop: 5_000).distance + 10)
        let result = drive.result!
        XCTAssertEqual(result.outcome, .stopped)
        XCTAssertEqual(result.offset, -10, accuracy: 1e-6)
        XCTAssertGreaterThan(result.offset, -ManualDrive.stopWindowMetres)
        XCTAssertLessThan(result.position, ManualDrive.positionMarks)
        XCTAssertGreaterThan(result.lateness, 0)
        let text = result.text(in: .traditionalChinese)
        XCTAssertEqual(text.title, "到站")
        XCTAssertTrue(text.lines[0].hasPrefix("差 "), text.lines[0])
        XCTAssertTrue(text.lines[0].hasSuffix(" m 沒到停車點"), text.lines[0])
        XCTAssertEqual(text.total, result.total)
        XCTAssertEqual(text.grade, result.grade.rawValue)
        XCTAssertTrue(result.text(in: .english).lines[0].hasSuffix(" short"))
    }

    func testAStandFarShortOfTheStopIsNotTheEnd() {
        var drive = ManualDrive(train: train, course: .init(stop: 2_000, scheduled: 400))
        drive.set(.fullPower)
        while drive.distance < 100 { drive.advance(seconds: 0.1) }
        drive.set(.fullBrake)
        for _ in 0..<300 { drive.advance(seconds: 0.1) }
        XCTAssertEqual(drive.speed, 0)
        XCTAssertFalse(drive.isOver, "the player pulls forward again")
        let stood = drive.distance
        drive.set(.fullPower)
        for _ in 0..<100 { drive.advance(seconds: 0.1) }
        XCTAssertGreaterThan(drive.distance, stood, "it never runs back, and pulls away once the brake is off")
    }

    func testRunningPastTheStopOrNeverReachingItEndsTheRunWithNoMarks() {
        var past = ManualDrive(train: train, course: .init(stop: 500, scheduled: 60))
        past.set(.fullPower)
        while !past.isOver { past.advance(seconds: 0.1) }
        XCTAssertEqual(past.result?.outcome, .passed)
        XCTAssertEqual(past.result?.total, 0)
        XCTAssertEqual(past.result?.grade, .d)
        XCTAssertEqual(past.result?.text(in: .traditionalChinese).title, "過站了")
        XCTAssertNil(past.result?.text(in: .english).total)

        var never = ManualDrive(train: train, course: .init(stop: 500, scheduled: 60))
        for _ in 0..<2_500 { never.advance(seconds: 0.1) }
        XCTAssertEqual(never.result?.outcome, .timedOut)
        XCTAssertEqual(never.elapsed, 60 + ManualDrive.lateSeconds, accuracy: 0.1)
        XCTAssertEqual(never.result?.text(in: .english).title, "Did not reach the stop in time")
    }

    func testSpeedingAndTheEmergencyBrakeCostHandlingMarks() throws {
        let limit = ManualDrive.Limit(start: 300, end: 600, speed: 40 / 3.6)
        var drive = ManualDrive(train: train, course: .init(stop: 1_500, limits: [limit], scheduled: 120))
        XCTAssertNil(drive.limitHere, "only the train's top speed at first")
        drive.set(.fullPower)
        var sawLimit = false, sawOverspeed = false
        while drive.distance < 1_500 - 60 {
            drive.advance(seconds: 0.05)
            if drive.limitHere != nil {
                XCTAssertEqual(drive.reading.limit, 40)
                sawLimit = true
            }
            if drive.isOverspeed {
                XCTAssertTrue(drive.reading.isOverspeed)
                sawOverspeed = true
            }
        }
        XCTAssertTrue(sawLimit)
        XCTAssertTrue(sawOverspeed)
        XCTAssertNil(drive.limitHere, "past the limit's end")
        drive.set(.emergency)
        while !drive.isOver { drive.advance(seconds: 0.05) }
        let result = try XCTUnwrap(drive.result)
        XCTAssertGreaterThan(result.overspeedSeconds, 5)
        XCTAssertTrue(result.usedEmergency)
        XCTAssertEqual(result.handling, 0)
        if result.outcome == .stopped {
            let lines = result.text(in: .traditionalChinese).lines
            XCTAssertTrue(lines.contains { $0.hasPrefix("超速 ") })
            XCTAssertTrue(lines.contains("用了緊急煞車"))
        }
    }

    func testThePanelsFiguresAreWholeUntilTheLastTenMetres() {
        var drive = ManualDrive(train: train, course: .init(stop: 1_234.4, scheduled: 100))
        XCTAssertEqual(drive.reading.phase, .driving)
        XCTAssertEqual(drive.reading.distanceText(in: .english), "1.2 km")
        XCTAssertEqual(drive.reading.label(in: .traditionalChinese), "0 km/h，空檔，停車點 1.2 km，準點")
        XCTAssertEqual(drive.reading.label(in: .english, stop: "Beta"), "0 km/h, Neutral, next stop Beta, stop in 1.2 km, On time")
        drive = ManualDrive(train: train, course: .init(stop: 8.44, scheduled: 100))
        XCTAssertEqual(drive.reading.distanceText(in: .traditionalChinese), "8.4 m")
        drive = ManualDrive(train: train, course: .init(stop: -3.21, scheduled: 100))
        XCTAssertEqual(drive.reading.distanceText(in: .traditionalChinese), "超過 3.2 m")
        XCTAssertEqual(drive.reading.distanceText(in: .english), "3.2 m past")
        XCTAssertNil(ManualDrive.Reading.waiting.distanceText(in: .english))
        XCTAssertEqual(ManualDrive.Reading.waiting.phase, .waiting)
    }

    /// Decision 690: the card's punctuality is the player's own run
    /// against the timetable: on time until its arrival has passed, then
    /// late by the whole seconds since.
    func testThePanelSaysOnTimeUntilTheTimetablesArrivalThenHowLate() {
        var drive = ManualDrive(train: train, course: .init(stop: 5_000, scheduled: 10))
        XCTAssertEqual(drive.reading.lateness, 0)
        XCTAssertEqual(drive.reading.latenessText(in: .traditionalChinese), "準點")
        for _ in 0..<21 { drive.advance(seconds: 0.5) }
        XCTAssertEqual(drive.reading.lateness, 0, "not a whole second yet")
        for _ in 0..<16 { drive.advance(seconds: 0.5) }
        XCTAssertEqual(drive.reading.lateness, 8)
        XCTAssertEqual(drive.reading.latenessText(in: .traditionalChinese), "晚 8 秒")
        XCTAssertEqual(drive.reading.latenessText(in: .english), "8 s late")
        XCTAssertEqual(ManualDrive.Reading.waiting.lateness, 0)
    }

    /// Decision 704: "stop ahead" shows only once the brake is due: within
    /// one and a half times the timetable's braking distance from this
    /// speed, or the last 200 m; never at a stand, past the point or once
    /// the run is over.
    func testStopAheadShowsOnlyOnceTheBrakeIsDue() {
        let speed = train.topSpeed, braking = speed * speed / (2 * train.braking)
        precondition(braking * ManualDrive.stopAheadShare > ManualDrive.stopAheadMetres)
        var drive = ManualDrive(train: train, course: .init(stop: braking * 1.5 + 50, scheduled: 100), speed: speed)
        XCTAssertFalse(drive.reading.stopAhead)
        XCTAssertNil(drive.reading.stopAheadText(in: .traditionalChinese), "nothing on the way there")
        drive = ManualDrive(train: train, course: .init(stop: braking * 1.5 - 1, scheduled: 100), speed: speed)
        XCTAssertTrue(drive.reading.stopAhead)
        drive = ManualDrive(train: train, course: .init(stop: 160, scheduled: 100), speed: 2)
        XCTAssertEqual(drive.reading.stopAheadText(in: .traditionalChinese), "前方停車 160 m")
        XCTAssertEqual(drive.reading.stopAheadText(in: .english), "Stop ahead 160 m")
        XCTAssertEqual(drive.reading.label(in: .traditionalChinese), "7 km/h，空檔，前方停車 160 m，準點")
        drive = ManualDrive(train: train, course: .init(stop: 201, scheduled: 100), speed: 2)
        XCTAssertFalse(drive.reading.stopAhead, "slow and still far")
        drive = ManualDrive(train: train, course: .init(stop: 161, scheduled: 100))
        XCTAssertFalse(drive.reading.stopAhead, "standing")
        drive = ManualDrive(train: train, course: .init(stop: -3, scheduled: 100), speed: 2)
        XCTAssertFalse(drive.reading.stopAhead, "past the point")
        XCTAssertFalse(ManualDrive.Reading.waiting.stopAhead)
    }

    /// Decision 704: the lever, pushed for power (decision 1964: the other
    /// way up is ``ManualDriveLeverDirectionTests``'). A notch a step from
    /// full power at the top to the emergency brake at the bottom; a drag
    /// moves the handle from where it stood to the nearest notch and no
    /// further than the ends.
    func testTheLeverStandsOnANotchAndADragEndsOnTheNearestOne() {
        typealias Lever = ManualDrive.Lever
        typealias Notch = ManualDrive.Notch
        XCTAssertEqual(Lever.fraction(of: .fullPower, direction: .pushForPower), 0)
        XCTAssertEqual(Lever.fraction(of: .emergency, direction: .pushForPower), 1)
        XCTAssertEqual(Lever.fraction(of: .neutral, direction: .pushForPower), 5.0 / 13, accuracy: 1e-12)
        let step = 1.0 / 13
        XCTAssertEqual(Lever.notch(from: .neutral, dragged: 0, direction: .pushForPower), .neutral)
        XCTAssertEqual(Lever.notch(from: .neutral, dragged: step * 0.49, direction: .pushForPower), .neutral, "less than half a notch: it stays")
        XCTAssertEqual(Lever.notch(from: .neutral, dragged: step * 0.51, direction: .pushForPower), Notch(step: -1))
        XCTAssertEqual(Lever.notch(from: .neutral, dragged: -step * 3, direction: .pushForPower), Notch(step: 3), "up is power")
        XCTAssertEqual(Lever.notch(from: Notch(step: 2), dragged: step * 6.2, direction: .pushForPower), Notch(step: -4))
        XCTAssertEqual(Lever.notch(from: .neutral, dragged: step * 7, direction: .pushForPower), .fullBrake)
        XCTAssertEqual(Lever.notch(from: .neutral, dragged: step * 8, direction: .pushForPower), .emergency, "one notch past the last brake")
        XCTAssertEqual(Lever.notch(from: .neutral, dragged: 40, direction: .pushForPower), .emergency)
        XCTAssertEqual(Lever.notch(from: .neutral, dragged: -40, direction: .pushForPower), .fullPower)
        XCTAssertEqual(Lever.notch(from: Notch(step: -2), dragged: .nan, direction: .pushForPower), Notch(step: -2))
        for notch in Notch.all {
            XCTAssertEqual(Lever.notch(from: .fullPower, dragged: Lever.fraction(of: notch, direction: .pushForPower), direction: .pushForPower), notch)
        }
    }

    /// Decision 704: each notch is felt; reaching or crossing neutral and
    /// the emergency brake are felt harder; no move, nothing.
    func testNeutralAndTheEmergencyBrakeAreFeltHarderThanAStep() {
        typealias Lever = ManualDrive.Lever
        typealias Notch = ManualDrive.Notch
        XCTAssertNil(Lever.detent(from: .neutral, to: .neutral))
        XCTAssertEqual(Lever.detent(from: Notch(step: 2), to: Notch(step: 3)), .step)
        XCTAssertEqual(Lever.detent(from: Notch(step: -3), to: Notch(step: -6)), .step)
        XCTAssertEqual(Lever.detent(from: .neutral, to: Notch(step: 1)), .step, "leaving neutral is a step")
        XCTAssertEqual(Lever.detent(from: .neutral, to: Notch(step: -1)), .step)
        XCTAssertEqual(Lever.detent(from: Notch(step: 1), to: .neutral), .heavy)
        XCTAssertEqual(Lever.detent(from: Notch(step: -1), to: .neutral), .heavy)
        XCTAssertEqual(Lever.detent(from: Notch(step: 2), to: Notch(step: -2)), .heavy, "a drag across neutral")
        XCTAssertEqual(Lever.detent(from: .fullBrake, to: .emergency), .heavy)
        XCTAssertEqual(Lever.detent(from: .emergency, to: .fullBrake), .step)
    }

    // MARK: Decision 1234: how it pulls, rolls and brakes

    /// A run on a long clear way, the handle on `notch` from `kmh`.
    private func running(_ train: ManualDrive.Train, at kmh: Double = 0, notch: ManualDrive.Notch = .fullPower,
                         rail: ManualDrive.Rail = .dry, grades: [Double] = []) -> ManualDrive {
        var drive = ManualDrive(train: train, course: .init(stop: 500_000, scheduled: 100_000, grades: grades, rail: rail), speed: kmh / 3.6)
        drive.set(notch)
        return drive
    }

    /// Runs `drive` on for `seconds`, a frame at a time, `each` after every one.
    private func run(_ drive: inout ManualDrive, seconds: Double, each: (ManualDrive) -> Void = { _ in }) {
        for _ in 0..<Int((seconds * 50).rounded()) where !drive.isOver {
            drive.advance(seconds: ManualDrive.stepSeconds)
            each(drive)
        }
    }

    /// Decision 1401, in place of decision 1234's one knee worked out from
    /// the acceleration: the kind's knee and fade speeds.
    func testFullPowerKeepsItsAccelerationToTheKneeItsPowerToTheFadeThenLess() {
        let commuter = ManualDrive.Train(.metro), express = ManualDrive.Train(.express), highSpeed = ManualDrive.Train(.highSpeed)
        XCTAssertEqual(commuter.kneeSpeed, commuter.topSpeed * 0.45, accuracy: 1e-9, "a metro: its power from 45 per cent of its top speed")
        XCTAssertEqual(commuter.fadeSpeed, commuter.topSpeed, accuracy: 1e-9, "and all the way to it")
        XCTAssertEqual(express.kneeSpeed, express.topSpeed * 0.3, accuracy: 1e-9, "an intercity train: from 30 per cent")
        XCTAssertEqual(express.fadeSpeed, express.topSpeed * 0.9, accuracy: 1e-9)
        XCTAssertEqual(highSpeed.kneeSpeed, highSpeed.topSpeed * 0.47, accuracy: 1e-9, "a high-speed train: from 47 per cent")
        XCTAssertEqual(highSpeed.fadeSpeed, highSpeed.topSpeed * 0.85, accuracy: 1e-9)
        XCTAssertEqual(ManualDrive.Train(.dieselExpress).traction.template, .diesel)
        for train in [commuter, express, highSpeed, self.train] {
            // Up to the knee: one rate, whatever the speed.
            for share in [0.0, 0.3, 0.7, 1.0] {
                XCTAssertEqual(train.acceleration(at: train.kneeSpeed * share), train.acceleration, accuracy: 1e-12)
            }
            // Beyond it: one power to the fade speed, then less, so it
            // gains speed more slowly the faster it runs.
            let knee = train.kneeSpeed, fade = train.fadeSpeed, power = train.acceleration * knee
            var last = train.acceleration
            for share in stride(from: 1.05, through: train.topSpeed / knee, by: 0.05) {
                let speed = knee * share, gains = train.acceleration(at: speed)
                XCTAssertLessThan(gains, last, "it gains speed more slowly the faster it runs")
                if speed <= fade {
                    XCTAssertEqual(gains * speed, power, accuracy: power * 1e-9, "one power to the fade speed")
                } else {
                    XCTAssertEqual(gains * speed * speed, power * fade, accuracy: power * fade * 1e-9, "then with the square of the speed")
                }
                XCTAssertEqual(train.pull(at: speed), gains + train.resistance(at: speed), accuracy: 1e-12, "its pull is that and the resistance")
                last = gains
            }
            XCTAssertGreaterThan(train.acceleration(at: train.topSpeed), 0, "and still reaches its top speed")
        }
        XCTAssertEqual(highSpeed.acceleration(at: highSpeed.topSpeed) / highSpeed.acceleration, 0.47 * 0.85, accuracy: 1e-12)
        // On the way: the express gains speed at its full rate below the
        // knee, more slowly above it, and takes longer to its top speed
        // than its acceleration alone would.
        var drive = running(express)
        run(&drive, seconds: 2)
        let low = drive.speed
        run(&drive, seconds: 4)
        XCTAssertEqual(drive.speed - low, express.acceleration * 4, accuracy: 1e-6)
        XCTAssertEqual(drive.net, express.acceleration, accuracy: 1e-9)
        var seconds = 6.0
        while drive.speed < express.kneeSpeed * 1.3 { run(&drive, seconds: 1); seconds += 1 }
        let high = drive.speed
        run(&drive, seconds: 4)
        XCTAssertLessThan(drive.speed - high, express.acceleration * 4 * 0.8)
        XCTAssertEqual(drive.net, express.acceleration(at: drive.speed), accuracy: 1e-3)
        XCTAssertEqual(drive.applied, express.acceleration, accuracy: 1e-9, "the handle still asks for all of it")
        while drive.speed < express.topSpeed, seconds < 600 { run(&drive, seconds: 1); seconds += 1 }
        XCTAssertEqual(drive.speed, express.topSpeed)
        XCTAssertGreaterThan(seconds, express.topSpeed / express.acceleration + 10)
        XCTAssertEqual(drive.drive, .holding)
        XCTAssertEqual(drive.net, 0, accuracy: 1e-9, "at its top speed the pull only holds it")
        // The commuter is away first; at 60 km/h each is past its knee.
        XCTAssertGreaterThan(commuter.acceleration(at: 5), express.acceleration(at: 5) * 2)
        XCTAssertEqual(commuter.acceleration(at: 60 / 3.6) / commuter.acceleration, 0.6, accuracy: 1e-12, "the metro's knee at 36 km/h")
        XCTAssertEqual(express.acceleration(at: 60 / 3.6) / express.acceleration, 0.65, accuracy: 1e-12, "the express's at 39 km/h")
        // A lower power step is its share of the start's pull, as before,
        // until the curve comes down to it; then it pulls as full power.
        var slow = running(express, at: 20, notch: ManualDrive.Notch(step: 3))
        run(&slow, seconds: 5)
        XCTAssertLessThan(slow.speed, express.kneeSpeed)
        XCTAssertEqual(slow.net, 0.6 * (express.acceleration + express.resistance(at: slow.speed)) - express.resistance(at: slow.speed), accuracy: 2e-3)
        var half = running(express, at: 100, notch: ManualDrive.Notch(step: 3))
        run(&half, seconds: 5)
        XCTAssertEqual(half.net, express.acceleration(at: half.speed), accuracy: 2e-3, "held under the curve")
    }

    func testItRollsAgainstAResistanceThatGrowsWithTheSquareOfTheSpeed() {
        for train in [self.train, ManualDrive.Train(.highSpeed), ManualDrive.Train(.metro)] {
            let basic = train.resistance(at: 0)
            XCTAssertEqual(basic, train.basicRolling)
            XCTAssertGreaterThan(basic, 0)
            XCTAssertLessThanOrEqual(basic, ManualDrive.basicRollingMost)
            XCTAssertEqual(train.resistance(at: train.topSpeed), train.rolling, accuracy: 1e-12, "its rolling figure at its top speed")
            let half = train.resistance(at: train.topSpeed / 2) - basic, full = train.resistance(at: train.topSpeed) - basic
            XCTAssertEqual(full, half * 4, accuracy: 1e-12, "twice the speed, four times the air's part")
        }
        // In neutral only the resistance slows it: more at speed.
        var fast = running(train, at: 110, notch: .neutral)
        run(&fast, seconds: 1)
        XCTAssertEqual(fast.net, -train.resistance(at: fast.speed), accuracy: 1e-4)
        XCTAssertEqual(fast.applied, 0, "neutral asks for nothing")
        var slow = running(train, at: 20, notch: .neutral)
        run(&slow, seconds: 1)
        XCTAssertEqual(slow.net, -train.resistance(at: slow.speed), accuracy: 1e-4)
        XCTAssertLessThan(-slow.net, -fast.net * 0.6)
        XCTAssertEqual(slow.drive, .coasting)
        // It rolls a long way: a minute in neutral from 60 km/h loses less
        // than it would at its top speed's rate.
        var rolling = running(train, at: 60, notch: .neutral)
        run(&rolling, seconds: 60)
        XCTAssertGreaterThan(rolling.speedKMH, 60 - train.rolling * 60 * 3.6)
        XCTAssertLessThan(rolling.speedKMH, 60)
        // The brake's own force is the handle's; the resistance is added.
        var braking = running(train, at: 110, notch: ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep))
        run(&braking, seconds: 3)
        XCTAssertEqual(braking.net, -train.braking - train.resistance(at: braking.speed), accuracy: 1e-3)
        // At a stand nothing moves it.
        var standing = running(train, notch: .neutral)
        run(&standing, seconds: 5)
        XCTAssertEqual(standing.distance, 0)
        XCTAssertNil(standing.drive)
    }

    func testAClimbTakesFromItsSpeedAndAFallGives() {
        // 10 per mille up, all the way.
        let climb = [Double](repeating: 0.01, count: 400), fall = climb.map { -$0 }
        var up = running(train, grades: climb)
        XCTAssertEqual(up.slope, ManualDrive.gravity * 0.01, accuracy: 1e-12)
        run(&up, seconds: 6)
        XCTAssertEqual(up.net, train.acceleration - ManualDrive.gravity * 0.01, accuracy: 1e-9)
        var down = running(train, grades: fall)
        run(&down, seconds: 6)
        XCTAssertEqual(down.net, train.acceleration + ManualDrive.gravity * 0.01, accuracy: 1e-9)
        // Rolling down it gains speed; a brake step holds it back less.
        var rolling = running(train, at: 40, notch: .neutral, grades: fall)
        run(&rolling, seconds: 10)
        XCTAssertGreaterThan(rolling.speedKMH, 40)
        // A grade steeper than the train is made for takes no more than
        // a share of its pull, or gives no more than a share of its brake.
        let steep = running(train, grades: [0.08, 0.08]), cliff = running(train, grades: [-0.2, -0.2])
        XCTAssertEqual(steep.slope, train.acceleration * ManualDrive.gradeShare, accuracy: 1e-12)
        XCTAssertEqual(cliff.slope, -train.braking * ManualDrive.gradeShare, accuracy: 1e-12)
        var climbing = steep
        run(&climbing, seconds: 20)
        XCTAssertGreaterThan(climbing.speed, 3, "it still starts on the steepest climb")
        // Standing on a climb with the handle in neutral it does not run back.
        var held = running(train, notch: .neutral, grades: climb)
        run(&held, seconds: 5)
        XCTAssertEqual(held.distance, 0)
        // Between two figures the grade goes straight from one to the other.
        let course = ManualDrive.Course(stop: 100, scheduled: 60, grades: [0, 0.02, -0.01])
        XCTAssertEqual(course.grade(at: -5), 0)
        XCTAssertEqual(course.grade(at: 12.5), 0.01, accuracy: 1e-12)
        XCTAssertEqual(course.grade(at: 25), 0.02, accuracy: 1e-12)
        XCTAssertEqual(course.grade(at: 37.5), 0.005, accuracy: 1e-12)
        XCTAssertEqual(course.grade(at: 900), -0.01)
        XCTAssertEqual(course.steepestFall(from: 0, to: 20), 0)
        XCTAssertEqual(course.steepestFall(from: 30, to: 60), -0.01)
        XCTAssertEqual(ManualDrive.Course(stop: 100, scheduled: 60).grade(at: 40), 0, "a way with no figures is level")
    }

    func testTheBrakeComesOnAMomentAfterTheHandleAndTheHardestSoonest() {
        // A light step: a first-order lag of 0.22 s, 63% there after it.
        let first = ManualDrive.Notch(step: -1), asked = train.braking / Double(ManualDrive.timetableBrakeStep)
        var drive = running(train, at: 90, notch: first)
        var last = 0.0, steps = 0
        run(&drive, seconds: ManualDrive.brakeLagSeconds) { now in
            XCTAssertLessThan(now.applied, last, "it rises at every step")
            XCTAssertLessThanOrEqual(last - now.applied, ManualDrive.jerk * ManualDrive.stepSeconds + 1e-12, "and never jumps")
            last = now.applied
            steps += 1
        }
        XCTAssertEqual(steps, 11)
        XCTAssertEqual(-drive.applied / asked, 0.63, accuracy: 0.04)
        XCTAssertEqual(drive.drive, .braking)
        run(&drive, seconds: 2)
        XCTAssertEqual(drive.applied, -asked, accuracy: 1e-9, "then it is there")
        // Let go, it goes off the same way.
        drive.set(.neutral)
        run(&drive, seconds: ManualDrive.brakeLagSeconds)
        XCTAssertEqual(-drive.applied / asked, 0.37, accuracy: 0.04)
        run(&drive, seconds: 2)
        XCTAssertEqual(drive.applied, 0)

        /// Seconds until nine tenths of what `notch` asks is on.
        func rise(_ notch: ManualDrive.Notch) -> Double {
            var drive = running(train, at: 110, notch: notch)
            let target = drive.asked(at: drive.speed)
            var seconds = 0.0
            while drive.applied > target * 0.9, seconds < 10 {
                drive.advance(seconds: ManualDrive.stepSeconds)
                seconds += ManualDrive.stepSeconds
                XCTAssertGreaterThanOrEqual(drive.applied, target - 1e-12, "never more than asked")
            }
            return seconds
        }
        let service = rise(ManualDrive.Notch(step: -6)), full = rise(.fullBrake), emergency = rise(.emergency)
        XCTAssertGreaterThan(service, 0.8, "a service step comes on over most of a second")
        XCTAssertLessThan(full, service * 0.75, "the full service brake is faster, though it asks for more")
        XCTAssertLessThan(emergency, full)
        XCTAssertGreaterThan(emergency, ManualDrive.brakeLagSeconds, "even the emergency brake is not there at once")

        // From power the pull goes off first, then the brake comes on.
        var powered = running(train, at: 30)
        run(&powered, seconds: 3)
        powered.set(ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep))
        var crossed = false
        run(&powered, seconds: 3) { now in
            if now.applied < 0 { crossed = true }
            if crossed { XCTAssertLessThanOrEqual(now.applied, 0) }
        }
        XCTAssertEqual(powered.applied, -train.braking, accuracy: 1e-9)
    }

    // MARK: Decision 1234: a wet rail

    func testOnADryRailNothingSpinsOrSlides() {
        for performance in [TrainPerformance.standard, .metro, .highSpeed, .steam] {
            let train = ManualDrive.Train(performance)
            var drive = running(train)
            run(&drive, seconds: 40)
            drive.set(.emergency)
            run(&drive, seconds: 60)
            XCTAssertEqual(drive.slips, 0)
            XCTAssertNil(drive.slip)
            XCTAssertNil(drive.reading.slip)
        }
        XCTAssertNil(ManualDrive.Rail.dry.pullShare)
        XCTAssertNil(ManualDrive.Rail.dry.brakeShare)
        // The worse the weather, the less the rail takes.
        let rails: [ManualDrive.Rail] = [.wet, .storm, .snow]
        XCTAssertEqual(rails.compactMap(\.pullShare), [0.85, 0.7, 0.62])
        XCTAssertEqual(rails.compactMap(\.brakeShare), [1.25, 1.05, 0.85])
        XCTAssertEqual(ManualDrive.Rail(sky: .clear, snow: false), .dry)
        XCTAssertEqual(ManualDrive.Rail(sky: .clear, snow: true), .dry, "snow on the ground under a clear sky: the rail is dry")
        XCTAssertEqual(ManualDrive.Rail(sky: .rain, snow: false), .wet)
        XCTAssertEqual(ManualDrive.Rail(sky: .thunderstorm, snow: false), .storm)
        XCTAssertEqual(ManualDrive.Rail(sky: .typhoon, snow: false), .storm)
        XCTAssertEqual(ManualDrive.Rail(sky: .rain, snow: true), .snow)
        XCTAssertEqual(ManualDrive.Rail(sky: .thunderstorm, snow: true), .snow)
    }

    func testOnAWetRailFullPowerSpinsTheWheelsAndTheTrainGetsItsGripBack() {
        // Rain: full power is more than the rail takes from a stand.
        var drive = running(train, rail: .wet)
        var kinds: Set<ManualDrive.Slip.Kind> = [], least = Double.infinity, gripped = 0, spinning = 0
        run(&drive, seconds: 12) { now in
            if let slip = now.slip { kinds.insert(slip.kind); spinning += 1 } else { gripped += 1 }
            if now.elapsed > 3 { least = min(least, now.net) }
        }
        XCTAssertEqual(kinds, [.spin])
        XCTAssertGreaterThan(drive.slips, 1, "the handle still asks for too much: they go again")
        XCTAssertGreaterThan(spinning, 0)
        XCTAssertGreaterThan(least, 0.3 * train.acceleration, "it lets go, never all of it")
        XCTAssertGreaterThan(drive.speed, 0.5 * train.acceleration * 12, "and still gets away")
        var dry = running(train)
        run(&dry, seconds: 12)
        XCTAssertLessThan(drive.speed, dry.speed, "more slowly than on a dry rail")
        XCTAssertEqual(drive.reading.slip.map { _ in true } ?? false, drive.slip != nil)
        // One step less is within the grip: nothing spins.
        var eased = running(train, notch: ManualDrive.Notch(step: 4), rail: .wet)
        run(&eased, seconds: 20)
        XCTAssertEqual(eased.slips, 0)
        // Easing the handle while they spin ends it at once after the
        // let-go, and it does not come back.
        var caught = running(train, rail: .wet)
        while caught.slip == nil { caught.advance(seconds: ManualDrive.stepSeconds) }
        caught.set(ManualDrive.Notch(step: 3))
        run(&caught, seconds: ManualDrive.Slip.dumpSeconds + 1.5)
        XCTAssertNil(caught.slip)
        XCTAssertEqual(caught.slips, 1)
        // At speed its power is spent and under the grip: no spin.
        var fast = running(train, at: 90, rail: .wet)
        run(&fast, seconds: 10)
        XCTAssertEqual(fast.slips, 0)
        // On snow the third power step is the most that holds.
        var third = running(train, notch: ManualDrive.Notch(step: 3), rail: .snow), fourth = running(train, notch: ManualDrive.Notch(step: 4), rail: .snow)
        run(&third, seconds: 10)
        run(&fourth, seconds: 10)
        XCTAssertEqual(third.slips, 0)
        XCTAssertGreaterThan(fourth.slips, 0)
    }

    func testOnSnowTheBrakeSlidesTheWheelsAndTheTrainStillStops() throws {
        let service = ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep)
        /// How far it runs to a stand from 80 km/h, the handle on `notch`.
        func stopping(_ notch: ManualDrive.Notch, rail: ManualDrive.Rail) -> (metres: Double, slips: Int, least: Double) {
            var drive = running(train, at: 80, notch: notch, rail: rail)
            var least = Double.infinity
            while drive.speed > 0 {
                drive.advance(seconds: ManualDrive.stepSeconds)
                // Once the brake is on, it never lets go of all of it.
                if drive.elapsed > 2, drive.speed > 0 { least = min(least, -drive.net) }
                XCTAssertNotEqual(drive.slip?.kind, .spin)
            }
            return (drive.distance, drive.slips, least)
        }
        let dry = stopping(service, rail: .dry), wet = stopping(service, rail: .wet), snow = stopping(service, rail: .snow)
        XCTAssertEqual(dry.slips, 0)
        XCTAssertEqual(wet.slips, 0, "the timetable's brake step holds in the rain")
        XCTAssertEqual(wet.metres, dry.metres, accuracy: 1e-9)
        XCTAssertGreaterThan(snow.slips, 0, "on snow it is too much")
        XCTAssertGreaterThan(snow.metres, dry.metres * 1.2, "so the brake is due earlier")
        XCTAssertLessThan(snow.metres, dry.metres * 2, "and it still stops, in less than twice the way")
        XCTAssertGreaterThan(snow.least, 0.35 * train.braking)
        // A gentler step holds on snow, and stops shorter than the slide.
        let gentle = stopping(ManualDrive.Notch(step: -4), rail: .snow)
        XCTAssertEqual(gentle.slips, 0)
        XCTAssertLessThan(gentle.metres, snow.metres)
        // The harder the brake in the rain, the more it slides: the full
        // service brake and the emergency brake stop no shorter than the
        // rail lets them.
        let full = stopping(.fullBrake, rail: .wet), emergency = stopping(.emergency, rail: .snow)
        XCTAssertGreaterThan(full.slips, 0)
        XCTAssertGreaterThan(full.metres, stopping(.fullBrake, rail: .dry).metres)
        XCTAssertGreaterThan(emergency.slips, 0)
        XCTAssertLessThan(emergency.metres, dry.metres * 2)
        // A train at a stand does not slide.
        var standing = running(train, notch: .emergency, rail: .snow)
        run(&standing, seconds: 3)
        XCTAssertEqual(standing.slips, 0)
        // The stopping assist and ATS-P brake within the grip.
        var assisted = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600, rail: .snow), speed: 40 / 3.6, assists: true, protects: true)
        assisted.set(.neutral)
        while !assisted.isOver { assisted.advance(seconds: 1.0 / 60) }
        let result = try XCTUnwrap(assisted.result)
        XCTAssertEqual(result.outcome, .stopped)
        XCTAssertTrue(result.assisted)
        XCTAssertEqual(assisted.slips, 0)
        XCTAssertLessThanOrEqual(abs(result.offset), ManualDrive.exactMetres)
    }

    // MARK: Decision 1234: ATS-P

    func testATSPIsOffUnlessTheRunAsksForIt() {
        var drive = ManualDrive(train: train, course: .init(stop: 500, limits: [.init(start: 100, end: 400, speed: 30 / 3.6)], scheduled: 60))
        XCTAssertFalse(drive.protects)
        drive.setSignal(300)
        drive.set(.fullPower)
        while !drive.isOver {
            drive.advance(seconds: 1.0 / 60)
            XCTAssertNil(drive.protection)
            XCTAssertNil(drive.reading.protection)
        }
        XCTAssertEqual(drive.result?.outcome, .passed, "as before: nothing stops it")
        XCTAssertEqual(drive.result?.protected, false)
        XCTAssertEqual(drive.allowance, 0)
    }

    func testATSPsCurveIsTheSpeedItsBrakeStillSlowsFromInTheRoomLeft() throws {
        typealias ATSP = ManualDrive.ATSP
        let limit = ManualDrive.Limit(start: 1_000, end: 2_000, speed: 60 / 3.6)
        let brake = train.braking * 1.4, curve = brake * ATSP.patternShare
        var drive = ManualDrive(train: train, course: .init(stop: 5_000, limits: [limit], scheduled: 600), speed: 20, distance: 400)
        drive.setProtection(true)
        XCTAssertEqual(drive.protectionBraking, brake, accuracy: 1e-12, "the full service brake")
        // v = √(target² + 2·a·(d − margin)), the room less what the train
        // runs while the brake comes on.
        let target = limit.speed + ATSP.allowance, free = 20 * ATSP.responseSeconds
        var allowed = try XCTUnwrap(drive.pattern())
        XCTAssertEqual(allowed.cause, .limit)
        XCTAssertEqual(allowed.speed, (target * target + 2 * curve * (600 - ATSP.limitMargin - free)).squareRoot(), accuracy: 1e-9)
        // Under the limit, its own speed and the allowance.
        drive = ManualDrive(train: train, course: drive.course, speed: 20, distance: 1_500)
        drive.setProtection(true)
        allowed = try XCTUnwrap(drive.pattern())
        XCTAssertEqual(allowed.speed, target, accuracy: 1e-12)
        XCTAssertEqual(ATSP.allowance * 3.6, 5, accuracy: 1e-12)
        // Past it, the platform's end: a stand short of it.
        drive = ManualDrive(train: train, course: drive.course, speed: 20, distance: 4_700)
        drive.setProtection(true)
        allowed = try XCTUnwrap(drive.pattern())
        XCTAssertEqual(allowed.cause, .stop)
        XCTAssertEqual(allowed.speed, (2 * curve * (300 + ATSP.bufferMetres - ATSP.bufferMargin - free)).squareRoot(), accuracy: 1e-9)
        XCTAssertLessThan(ATSP.bufferMetres, ManualDrive.pastMetres, "the platform's end is where the position earns nothing any more")
        // A signal at danger nearer than that: a stand short of it.
        drive.setSignal(4_900)
        allowed = try XCTUnwrap(drive.pattern())
        XCTAssertEqual(allowed.cause, .signal)
        XCTAssertEqual(allowed.speed, (2 * curve * (200 - ATSP.signalMargin - free)).squareRoot(), accuracy: 1e-9)
        drive.setSignal(nil)
        XCTAssertEqual(drive.pattern()?.cause, .stop)
        // On snow its brake is what the rail holds, and the curve lower.
        var snow = ManualDrive(train: train, course: .init(stop: 5_000, scheduled: 600, rail: .snow), speed: 20, distance: 4_700)
        snow.setProtection(true)
        XCTAssertEqual(snow.protectionBraking, train.braking * 0.85 * ManualDrive.Slip.holdShare, accuracy: 1e-12)
        let dry = (2 * curve * (300 + ATSP.bufferMetres - ATSP.bufferMargin - free)).squareRoot()
        XCTAssertLessThan(try XCTUnwrap(snow.pattern()).speed, dry * 0.8)
        // A fall on the way to the point takes from the brake.
        var falling = ManualDrive(train: train, course: .init(stop: 5_000, scheduled: 600, grades: [Double](repeating: -0.01, count: 300)),
                                  speed: 20, distance: 4_700)
        falling.setProtection(true)
        XCTAssertEqual(try XCTUnwrap(falling.pattern()).speed,
                       (2 * (curve - ManualDrive.gravity * 0.01) * (300 + ATSP.bufferMetres - ATSP.bufferMargin - free)).squareRoot(), accuracy: 1e-9)
    }

    func testATSPWarnsNearItsCurveBrakesOverItAndGivesTheHandleBack() throws {
        typealias ATSP = ManualDrive.ATSP
        // Full power all the way into a 60 km/h limit, and never a brake.
        let limit = ManualDrive.Limit(start: 2_500, end: 3_500, speed: 60 / 3.6)
        var drive = ManualDrive(train: train, course: .init(stop: 8_000, limits: [limit], scheduled: 600), protects: true)
        drive.set(.fullPower)
        var warned: Double?, braked: Double?, released: Double?, entry: Double?, fastest = 0.0, cautions: [ManualDrive.Reading.Caution] = []
        while drive.distance < limit.end, !drive.isOver {
            drive.advance(seconds: ManualDrive.stepSeconds)
            if let protection = drive.protection {
                XCTAssertEqual(protection.cause, .limit)
                if protection.isBraking { braked = braked ?? drive.distance } else if braked == nil { warned = warned ?? drive.distance }
                if let caution = drive.reading.protection, cautions.last?.isBraking != caution.isBraking { cautions.append(caution) }
                XCTAssertEqual(drive.isProtecting, protection.isBraking)
            }
            if braked != nil, !drive.isProtecting { released = released ?? drive.distance }
            if drive.distance >= limit.start {
                entry = entry ?? drive.speed
                fastest = max(fastest, drive.speed)
            }
        }
        let warnedAt = try XCTUnwrap(warned), brakedAt = try XCTUnwrap(braked), releasedAt = try XCTUnwrap(released)
        XCTAssertLessThan(warnedAt, brakedAt, "the warning comes before the brake")
        XCTAssertLessThan(brakedAt, limit.start, "and the brake before the limit")
        XCTAssertGreaterThan(releasedAt, brakedAt, "under the curve again the handle is the player's")
        XCTAssertLessThanOrEqual(try XCTUnwrap(entry), limit.speed + ATSP.allowance + 0.1, "it comes to the limit at its speed")
        XCTAssertLessThanOrEqual(fastest, limit.speed + ATSP.allowance + 0.3, "and is kept to it")
        XCTAssertGreaterThan(fastest, limit.speed, "the player still holds full power")
        XCTAssertEqual(drive.notch, .fullPower, "the handle was never moved")
        XCTAssertTrue(drive.protected)
        XCTAssertEqual(cautions.prefix(2).map(\.isBraking), [false, true])
        XCTAssertEqual(cautions.first?.cause, .limit)
        XCTAssertLessThanOrEqual(try XCTUnwrap(cautions.first).kmh, 115, "the curve is within 5 km/h of its 110")
        // While it brakes the train is heard braking, whatever the handle.
        var braking = ManualDrive(train: train, course: .init(stop: 8_000, limits: [.init(start: 0, end: 8_000, speed: 30 / 3.6)], scheduled: 600),
                                  speed: 20, distance: 100)
        braking.setProtection(true)
        braking.set(.fullPower)
        braking.advance(seconds: 1)
        XCTAssertTrue(braking.isProtecting)
        XCTAssertEqual(braking.drive, .braking)
        XCTAssertLessThan(braking.applied, 0)
        // Turned off, it lets go at once.
        braking.setProtection(false)
        XCTAssertFalse(braking.isProtecting)
        XCTAssertNil(braking.protection)
        XCTAssertTrue(braking.protected, "what it did stays told")
        // A run driven by the book never meets it. Decision 1401: the book
        // reads each brake step at the speed (a high-speed train's grows
        // as it slows), and lets the train roll where even the first step
        // would bring it to a stand short of the mark.
        for (performance, metres) in [(TrainPerformance.standard, 3_000.0), (.metro, 1_200), (.emu800, 8_000), (.highSpeed, 30_000)] {
            let train = ManualDrive.Train(performance)
            var book = ManualDrive(train: train, course: .init(stop: metres, scheduled: 3_000), protects: true)
            book.set(.fullPower)
            var said = 0, braking = false
            while !book.isOver {
                let needed = book.speed * book.speed / (2 * train.braking) + book.speed * (train.braking / ManualDrive.jerk) / 2 + book.speed * 0.3
                if book.notch.step > 0, book.remaining <= needed + 3 {
                    book.set(ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep))
                    braking = true
                } else if braking, book.speed > 0.2 {
                    let wanted = book.remaining > 0.2 ? book.speed * book.speed / (2 * book.remaining) : train.braking * 1.4
                    let first = train.braking(step: 1, at: book.speed)
                    let step = wanted < first * 0.5 ? 0 : min(max(Int((wanted / first).rounded(.up)), 1), ManualDrive.Notch.brakeSteps)
                    book.set(ManualDrive.Notch(step: -step))
                } else if braking, book.notch == .neutral {
                    book.set(ManualDrive.Notch(step: -1))
                }
                book.advance(seconds: 1.0 / 60)
                if book.protection != nil { said += 1 }
            }
            XCTAssertEqual(said, 0, "\(performance)")
            XCTAssertEqual(book.result?.protected, false)
            XCTAssertEqual(book.result?.outcome, .stopped)
        }
    }

    func testATSPStopsItShortOfASignalAtDangerAndTheTimeHeldIsNotTheDrivers() throws {
        typealias ATSP = ManualDrive.ATSP
        var drive = ManualDrive(train: train, course: .init(stop: 4_000, scheduled: 240), protects: true)
        drive.setSignal(1_500)
        drive.set(.fullPower)
        var seconds = 0.0, warned = false
        while seconds < 200 {
            drive.advance(seconds: ManualDrive.stepSeconds)
            seconds += ManualDrive.stepSeconds
            XCTAssertLessThan(drive.distance, 1_500 - ATSP.signalMargin + 0.01, "never nearer the signal than its margin")
            if let protection = drive.protection, !protection.isBraking, protection.cause == .signal { warned = true }
        }
        XCTAssertTrue(warned)
        XCTAssertEqual(drive.speed, 0)
        XCTAssertGreaterThan(drive.distance, 1_500 - ATSP.signalMargin - 10, "and it stands just short of it")
        XCTAssertNil(drive.result, "a stand before a signal is not the stop's")
        XCTAssertEqual(drive.protection?.cause, .signal)
        XCTAssertEqual(drive.reading.protection, .init(cause: .signal, kmh: 0, isBraking: true))
        // Held there, however long, the run is not late for it and does
        // not run out of time.
        XCTAssertGreaterThan(drive.allowance, 0)
        let lateness = drive.lateness
        for _ in 0..<200 { drive.advance(seconds: 5) }
        XCTAssertNil(drive.result)
        XCTAssertEqual(drive.lateness, lateness, accuracy: 1e-6)
        XCTAssertEqual(drive.reading.lateness, max(0, Int(lateness.rounded(.down))))
        // In neutral it still says why the train stands.
        drive.set(.neutral)
        drive.advance(seconds: 1)
        XCTAssertEqual(drive.protection?.cause, .signal)
        // A brake step at the stand does not end the run short of the stop.
        var near = ManualDrive(train: train, course: .init(stop: 4_000, scheduled: 240), speed: 0, distance: 3_970)
        near.setProtection(true)
        near.setSignal(3_998)
        near.set(ManualDrive.Notch(step: -3))
        near.advance(seconds: 1)
        XCTAssertNil(near.result)
        near.setSignal(nil)
        near.advance(seconds: 1)
        XCTAssertEqual(near.result?.outcome, .stopped, "once the way is clear it is a stop as any")
        // The signal clears: the handle is the player's again, and the
        // run goes on to its stop.
        drive.setSignal(nil)
        drive.set(.fullPower)
        drive.advance(seconds: 5)
        XCTAssertFalse(drive.isProtecting)
        XCTAssertGreaterThan(drive.speed, 1)
        XCTAssertNil(drive.protection)
        while !drive.isOver { drive.advance(seconds: 1.0 / 60) }
        let result = try XCTUnwrap(drive.result)
        XCTAssertEqual(result.outcome, .stopped, "ATS-P stops it at the platform's end")
        XCTAssertTrue(result.protected)
        XCTAssertTrue(result.text(in: .english).lines.contains("ATS-P braked"))
        XCTAssertTrue(result.text(in: .traditionalChinese).lines.contains("ATS-P 介入煞車"))
        XCTAssertLessThan(result.lateness, 60, "the time at the signal was taken off")
    }

    func testATSPNeverLetsATrainPastItsPlatformsEnd() throws {
        let rails: [ManualDrive.Rail] = [.dry, .wet, .storm, .snow]
        for performance in [TrainPerformance.standard, .metro, .highSpeed, .emu800, .express, .steam] {
            for rail in rails {
                for coasts in [false, true] {
                    var drive = ManualDrive(train: ManualDrive.Train(performance), course: .init(stop: 2_500, scheduled: 600, rail: rail), protects: true)
                    drive.set(.fullPower)
                    var frames = 0
                    while !drive.isOver, frames < 60 * 900 {
                        // Full power to the end, or let roll from half way.
                        if coasts, drive.distance > 1_250, drive.notch != .neutral { drive.set(.neutral) }
                        drive.advance(seconds: 1.0 / 60)
                        frames += 1
                    }
                    let result = try XCTUnwrap(drive.result, "\(performance) \(rail) \(coasts)")
                    XCTAssertEqual(result.outcome, .stopped, "\(performance) \(rail) \(coasts)")
                    XCTAssertTrue(result.protected)
                    XCTAssertGreaterThan(result.offset, 0, "nobody braked for the mark")
                    XCTAssertLessThanOrEqual(result.offset, ManualDrive.ATSP.bufferMetres, "\(performance) \(rail) \(coasts): \(result.offset)")
                }
            }
        }
        // A run stopped by hand on the mark is not said to have been braked.
        var own = ManualDrive(train: train, course: .init(stop: 600, scheduled: 60), speed: 10, distance: 500)
        own.setProtection(true)
        own.setAssist(true)
        while !own.isOver { own.advance(seconds: 1.0 / 60) }
        XCTAssertEqual(own.result?.protected, false)
        XCTAssertFalse(try XCTUnwrap(own.result).text(in: .english).lines.contains("ATS-P braked"))
    }

    // MARK: Decision 1234: the timetable can still be kept

    func testARunIsGivenWhatItsPowerCurveClimbsAndAWetRailCostIt() {
        /// The timetable's speed each second: its acceleration to `peak`, a
        /// minute there, its braking to a stand.
        func timetable(_ train: ManualDrive.Train, peak: Double) -> [Double] {
            let up = peak / train.acceleration, down = peak / train.braking, total = up + 60 + down
            return stride(from: 0.5, to: total, by: 1).map { $0 < up ? train.acceleration * $0 : $0 < up + 60 ? peak : max(0, train.braking * (total - $0)) }
        }
        let level = ManualDrive.Course(stop: 20_000, scheduled: 900)
        for performance in [TrainPerformance.standard, .metro, .highSpeed, .express] {
            let train = ManualDrive.Train(performance)
            // To its knee speed it runs as the timetable's train: nothing.
            XCTAssertEqual(ManualDrive.allowance(train: train, course: level, speeds: timetable(train, peak: train.kneeSpeed * 0.98)), 0, accuracy: 1e-9)
            // To its top speed: what full power really loses, counted
            // when both run at the top speed.
            let given = ManualDrive.allowance(train: train, course: level, speeds: timetable(train, peak: train.topSpeed))
            var drive = running(train)
            var seconds = 0.0
            while drive.speed < train.topSpeed {
                drive.advance(seconds: ManualDrive.stepSeconds)
                seconds += ManualDrive.stepSeconds
            }
            let straight = train.topSpeed / train.acceleration
            let lost = seconds - straight - (drive.distance - train.topSpeed * train.topSpeed / (2 * train.acceleration)) / train.topSpeed
            XCTAssertGreaterThan(given, 0.5, "\(performance)")
            XCTAssertEqual(given, lost, accuracy: max(1.5, lost * 0.2), "\(performance)")
        }
        // A climb costs more, a fall gives some back (never below nothing),
        // and so does snow, pulling away and braking.
        let speeds = timetable(train, peak: train.topSpeed)
        let plain = ManualDrive.allowance(train: train, course: level, speeds: speeds)
        let climb = ManualDrive.Course(stop: 20_000, scheduled: 900, grades: [Double](repeating: 0.01, count: 900))
        let fall = ManualDrive.Course(stop: 20_000, scheduled: 900, grades: [Double](repeating: -0.01, count: 900))
        XCTAssertGreaterThan(ManualDrive.allowance(train: train, course: climb, speeds: speeds), plain + 3)
        XCTAssertLessThan(ManualDrive.allowance(train: train, course: fall, speeds: speeds), plain)
        XCTAssertGreaterThanOrEqual(ManualDrive.allowance(train: train, course: fall, speeds: speeds), 0)
        let rain = ManualDrive.allowance(train: train, course: .init(stop: 20_000, scheduled: 900, rail: .wet), speeds: speeds)
        let snow = ManualDrive.allowance(train: train, course: .init(stop: 20_000, scheduled: 900, rail: .snow), speeds: speeds)
        XCTAssertGreaterThan(rain, plain)
        XCTAssertGreaterThan(snow, rain + 5)
        XCTAssertEqual(ManualDrive.allowance(train: train, course: level, speeds: []), 0)
        XCTAssertEqual(ManualDrive.allowance(train: train, course: level, speeds: [20, 20, 20]), 0, "a train that only runs on gains nothing")
    }

    // MARK: Decision 1234: neutral catches the handle

    func testNeutralCatchesAHandlePulledBackThroughIt() {
        typealias Lever = ManualDrive.Lever
        let notch = 1.0 / Double(ManualDrive.Notch.all.count - 1)
        let power = ManualDrive.Notch(step: 3), brake = ManualDrive.Notch(step: -2)
        // Pulled back from P3: neutral at three notches, and still neutral
        // where the first brake notch would otherwise have been taken.
        XCTAssertEqual(Lever.notch(from: power, dragged: 2.4 * notch, direction: .pushForPower).mark, "P1")
        XCTAssertEqual(Lever.notch(from: power, dragged: 3 * notch, direction: .pushForPower), .neutral)
        XCTAssertEqual(Lever.notch(from: power, dragged: 3.6 * notch, direction: .pushForPower), .neutral, "past half a notch: caught")
        XCTAssertEqual(Lever.notch(from: power, dragged: (3.5 + Lever.neutralCatch - 0.01) * notch, direction: .pushForPower), .neutral)
        XCTAssertEqual(Lever.notch(from: power, dragged: (3.5 + Lever.neutralCatch + 0.01) * notch, direction: .pushForPower).mark, "B1", "pulled on, it goes into the brake")
        XCTAssertEqual(Lever.notch(from: power, dragged: 5.2 * notch, direction: .pushForPower).mark, "B2", "the notches beyond are where they were")
        // The same coming up out of the brake.
        XCTAssertEqual(Lever.notch(from: brake, dragged: -2 * notch, direction: .pushForPower), .neutral)
        XCTAssertEqual(Lever.notch(from: brake, dragged: -2.7 * notch, direction: .pushForPower), .neutral)
        XCTAssertEqual(Lever.notch(from: brake, dragged: -2.9 * notch, direction: .pushForPower).mark, "P1")
        // From neutral itself, and among the notches of one side, nothing
        // is held.
        XCTAssertEqual(Lever.notch(from: .neutral, dragged: 0.51 * notch, direction: .pushForPower).mark, "B1")
        XCTAssertEqual(Lever.notch(from: .neutral, dragged: -0.51 * notch, direction: .pushForPower).mark, "P1")
        XCTAssertEqual(Lever.notch(from: brake, dragged: 0.6 * notch, direction: .pushForPower).mark, "B3")
        XCTAssertEqual(Lever.notch(from: power, dragged: -0.6 * notch, direction: .pushForPower).mark, "P4")
        XCTAssertLessThan(Lever.neutralCatch, 0.5, "the first notch beyond still has room of its own")
        XCTAssertGreaterThan(Lever.neutralCatch, 0.2)
        // Reaching neutral is felt as before.
        XCTAssertEqual(Lever.detent(from: power, to: .neutral), .heavy)
    }
}
