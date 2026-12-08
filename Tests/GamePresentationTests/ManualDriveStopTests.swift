@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 710: stopping a train driven by hand: the bar over the last
/// 200 m, the mark at the stopping point, and the look from beside.
final class ManualDriveStopTests: XCTestCase {
    private typealias Bar = ManualDrive.StopBar
    private let train = ManualDrive.Train(.standard)

    private func bar(_ metres: Double, phase: ManualDrive.Reading.Phase = .driving) -> Bar? {
        Bar(phase: phase, remainingTenths: Int((metres * 10).rounded()))
    }

    func testTheBarShowsOverTheLastTwoHundredMetresOfARunBeingDriven() {
        XCTAssertNil(bar(200.1), "not yet")
        XCTAssertNotNil(bar(200))
        XCTAssertNotNil(bar(0))
        XCTAssertNotNil(bar(-30), "past the point, until the run is given up")
        XCTAssertNil(bar(50, phase: .waiting), "not before the train has left")
        XCTAssertNil(bar(0.2, phase: .over), "gone once the train stands or has run past")
        XCTAssertNil(Bar(phase: .driving, remainingTenths: nil))
        XCTAssertNil(ManualDrive.Reading.waiting.stopBar)
    }

    func testTheRunsReadingCarriesTheBarAndLosesItWhenTheTrainStands() {
        var drive = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 120), speed: 5, distance: 700)
        XCTAssertNil(drive.reading.stopBar, "300 m to go")
        drive = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 120), speed: 0.3, distance: 999.2)
        XCTAssertEqual(drive.reading.stopBar?.state, .short)
        XCTAssertEqual(drive.reading.stopBar?.remainingTenths, 8)
        drive.set(ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep))
        drive.advance(seconds: 5)
        XCTAssertEqual(drive.result?.outcome, .stopped)
        XCTAssertNil(drive.reading.stopBar, "the result card takes over")
    }

    func testShortOnTargetAndPastMeetAtHalfAMetreEitherSide() {
        XCTAssertEqual(bar(0.6)?.state, .short)
        XCTAssertEqual(bar(0.5)?.state, .onTarget, "half a metre short still earns the position's full marks")
        XCTAssertEqual(bar(0)?.state, .onTarget)
        XCTAssertEqual(bar(-0.5)?.state, .onTarget)
        XCTAssertEqual(bar(-0.6)?.state, .past)
        // The same half metre the marks are given by.
        XCTAssertEqual(DrivenRun.marks(outcome: .stopped, offset: -DrivenRun.exactOffset, lateness: 0, overspeed: 0, usedEmergency: false).position,
                       DrivenRun.positionMarks)
        XCTAssertEqual(ManualDrive.exactMetres * Double(WorldCoordinate.unitsPerMetre), Double(DrivenRun.exactOffset))
    }

    func testTheMarkerRunsAlongTheBarAndIsOverTheTargetOnlyWhenOnIt() throws {
        XCTAssertEqual(Bar.share(short: 200), 0)
        XCTAssertEqual(Bar.share(short: 500), 0, "held on the bar")
        XCTAssertEqual(Bar.share(short: -12.5), 1)
        XCTAssertEqual(Bar.share(short: -40), 1)
        XCTAssertEqual(Bar.share(short: .nan), 0)
        XCTAssertEqual(Bar.share(short: 125), 0.09, accuracy: 1e-9, "straight between 200 m and 50 m")
        XCTAssertEqual(Bar.share(short: 0), 0.67, accuracy: 1e-9, "the point is the target's middle")
        XCTAssertEqual(Bar.target.lowerBound, 0.62, accuracy: 1e-9)
        XCTAssertEqual(Bar.target.upperBound, 0.72, accuracy: 1e-9)
        // Never backwards as the train goes on, and inside the target
        // exactly when the state says so.
        var last = -1.0
        for tenths in stride(from: 2_000, through: -300, by: -1) {
            let bar = try XCTUnwrap(Bar(phase: .driving, remainingTenths: tenths))
            XCTAssertGreaterThanOrEqual(bar.marker, last)
            XCTAssertTrue((0...1).contains(bar.marker))
            XCTAssertEqual(Bar.target.contains(bar.marker), bar.state == .onTarget, "\(tenths)")
            last = bar.marker
        }
        // The last ten metres take more of the bar than the first 150.
        XCTAssertGreaterThan(Bar.share(short: 0) - Bar.share(short: 10), Bar.share(short: 50) - Bar.share(short: 200))
    }

    func testTheBarsWordsSayOnlyWhereTheTrainIs() throws {
        let zh = DisplayLanguage.traditionalChinese, en = DisplayLanguage.english
        XCTAssertEqual(try XCTUnwrap(bar(38)).text(in: zh), "40 m", "the same figure as the strip above: tens of metres until the last ten")
        XCTAssertEqual(try XCTUnwrap(bar(4.2)).text(in: en), "4.2 m")
        XCTAssertEqual(try XCTUnwrap(bar(0.2)).text(in: zh), "在目標上")
        XCTAssertEqual(try XCTUnwrap(bar(0.2)).text(in: en), "On the mark")
        XCTAssertEqual(try XCTUnwrap(bar(-1.3)).text(in: zh), "超過 1.3 m")
        XCTAssertEqual(try XCTUnwrap(bar(-1.3)).text(in: en), "1.3 m past")
        XCTAssertEqual([Bar.State.short, .onTarget, .past].map { Bar.text(of: $0, in: zh) }, ["未到位", "停車目標", "越位"])
        XCTAssertEqual([Bar.State.short, .onTarget, .past].map { Bar.text(of: $0, in: en) }, ["Short", "Stop here", "Past"])
        // VoiceOver.
        XCTAssertEqual(Bar.title(in: zh), "停車位置")
        XCTAssertEqual(try XCTUnwrap(bar(38)).value(in: zh), "未到位，還差 40 m")
        XCTAssertEqual(try XCTUnwrap(bar(38)).value(in: en), "Short, 40 m to go")
        XCTAssertEqual(try XCTUnwrap(bar(0)).value(in: zh), "在停車目標上")
        XCTAssertEqual(try XCTUnwrap(bar(-1.3)).value(in: zh), "越位，超過停車目標 1.3 m")
        XCTAssertEqual(try XCTUnwrap(bar(-1.3)).value(in: en), "Past, 1.3 m past the stopping point")
    }

    func testComingOntoTheTargetAndRunningPastItAreFelt() {
        XCTAssertEqual(Bar.feel(from: .short, to: .onTarget), .onTarget)
        XCTAssertEqual(Bar.feel(from: .onTarget, to: .past), .past)
        XCTAssertEqual(Bar.feel(from: .short, to: .past), .past, "a frame may skip the half metre")
        XCTAssertNil(Bar.feel(from: nil, to: .short), "the bar showing is not felt")
        XCTAssertNil(Bar.feel(from: nil, to: .onTarget), "nor a bar that first shows on the target")
        XCTAssertNil(Bar.feel(from: .short, to: .short))
        XCTAssertNil(Bar.feel(from: .onTarget, to: nil), "the stop itself is the result's to say")
    }

    func testAStoppedRunIsLookedAtFromBesideUnlessMotionIsReduced() {
        func result(_ outcome: ManualDrive.Outcome) -> ManualDrive.Result {
            ManualDrive.Result(outcome: outcome, offset: -0.4, lateness: 3, overspeedSeconds: 0, usedEmergency: false)
        }
        typealias Look = ManualDrive.StopLook
        XCTAssertEqual(Look.view(chosen: .cab, result: result(.stopped), looking: true, reduceMotion: false), .side)
        XCTAssertEqual(Look.view(chosen: .cab, result: result(.stopped), looking: false, reduceMotion: false), .cab, "and back after a while")
        XCTAssertEqual(Look.view(chosen: .cab, result: result(.stopped), looking: true, reduceMotion: true), .cab, "the camera stays put")
        XCTAssertEqual(Look.view(chosen: .back, result: result(.passed), looking: true, reduceMotion: false), .back, "nothing at a platform to look at")
        XCTAssertEqual(Look.view(chosen: .back, result: result(.timedOut), looking: true, reduceMotion: false), .back)
        XCTAssertEqual(Look.view(chosen: .aboveBack, result: nil, looking: true, reduceMotion: false), .aboveBack, "not while driving")
        XCTAssertTrue((5...12).contains(Look.seconds), "long enough to read the card, not a wait")
        // The look stands nearer than the view from beside, and only it.
        XCTAssertEqual(Look.scale(result: result(.stopped), looking: true, reduceMotion: false), Look.scale)
        XCTAssertNil(Look.scale(result: result(.stopped), looking: false, reduceMotion: false))
        XCTAssertNil(Look.scale(result: result(.stopped), looking: true, reduceMotion: true))
        XCTAssertNil(Look.scale(result: result(.passed), looking: true, reduceMotion: false))
        XCTAssertTrue(Map3DFollow.scales.contains(Look.scale))
        XCTAssertLessThan(Look.scale, 1)
        XCTAssertEqual(Look.backText(chosen: .cab, looking: true, in: .traditionalChinese), "回駕駛室")
        XCTAssertEqual(Look.backText(chosen: .cab, looking: true, in: .english), "Back to the cab")
        XCTAssertEqual(Look.backText(chosen: .cab, looking: false, in: .traditionalChinese), "好", "already back in the cab")
        XCTAssertEqual(Look.backText(chosen: .cab, looking: false, in: .english), "OK")
        for looking in [true, false] {
            XCTAssertEqual(Look.backText(chosen: .back, looking: looking, in: .traditionalChinese), ManualDrive.doneText(in: .traditionalChinese))
        }
    }

    /// The look's distance takes the pinch's place for the view from
    /// beside while it lasts, and leaves the pinch's as it was.
    func testTheLookFromBesideStandsAtItsOwnDistance() {
        let pose = Map3DFollow.Pose(forward: Map3DPoint(0, 0, -1), nose: Map3DPoint(0, 0, -40), rail: Map3DPoint(0, 0, -40), middle: Map3DPoint(0, 0, 0), length: 80)
        var camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 100, heading: 0)
        camera.viewport = (2_622, 1_206)
        var follow = Map3DFollow(train: TrainID(rawValue: 1), view: .side)
        follow.scale = 2
        let middle = Map3DPoint(0, Map3DTrains.carHeight / 2, 0)
        let pinched = (follow.camera(following: pose, from: camera, elapsed: 0, turnsAtOnce: true).eye - middle).length
        follow.lookScale = ManualDrive.StopLook.scale
        let look = (follow.camera(following: pose, from: camera, elapsed: 0, turnsAtOnce: true).eye - middle).length
        XCTAssertEqual(look / pinched, ManualDrive.StopLook.scale / 2, accuracy: 0.001)
        XCTAssertEqual(follow.scale, 2, "the pinch's distance is kept for after")
        // The train's length seen across the eye's distance through the
        // lens, on an iPhone on its side: some six tenths of the width.
        let across = Map3DFollow.sideAcross / Map3DFollow.sideAway
        let share = 40 * across / look / (tanf(Map3DFollow.watchLens / 2) * camera.viewport.width / camera.viewport.height)
        XCTAssertTrue((0.55...0.7).contains(share), "\(share)")
        follow.view = .back
        XCTAssertEqual(follow.camera(following: pose, from: camera, elapsed: 0, turnsAtOnce: true).distance,
                       { follow.lookScale = nil; return follow.camera(following: pose, from: camera, elapsed: 0, turnsAtOnce: true).distance }(),
                       "the other views do not use it")
    }

    func testTheMarkIsAPostLeftOfTheTrackAndABarBetweenTheRails() {
        typealias Mark = ManualDrive.StopMark
        var mesh = Map3DMesh()
        // The train comes along +x: its left is −z (north on the map).
        let rail = Map3DPoint(100, 7, 50)
        Mark.add(to: &mesh, at: rail, forward: Map3DPoint(3, 0, 0))
        XCTAssertFalse(mesh.vertices.isEmpty)
        let xs = mesh.vertices.map(\.position.x), ys = mesh.vertices.map(\.position.y), zs = mesh.vertices.map(\.position.z)
        XCTAssertEqual(try XCTUnwrap(ys.max()), rail.y + Mark.postHeight, accuracy: 1e-3)
        XCTAssertEqual(try XCTUnwrap(ys.min()), rail.y - Mark.barUnderRail - Mark.barHeight, accuracy: 1e-3)
        XCTAssertEqual(try XCTUnwrap(zs.min()), rail.z - Mark.postAcross - Mark.boardSide / 2, accuracy: 1e-3, "the board, left of the track")
        XCTAssertEqual(try XCTUnwrap(zs.max()), rail.z + Mark.barWidth / 2, accuracy: 1e-3, "nothing right of the rails")
        XCTAssertLessThan(Mark.barWidth / 2, 0.5335, "the bar lies inside the 1,067 mm gauge")
        XCTAssertGreaterThan(Mark.postAcross - Mark.boardSide / 2, Map3DTrains.carWidth / 2, "the board is clear of the car's side")
        XCTAssertEqual(try XCTUnwrap(xs.max()) - (try XCTUnwrap(xs.min())), Mark.barLength, accuracy: 1e-3)
        // Nothing above the rails between them: the train runs over the bar.
        for vertex in mesh.vertices where abs(vertex.position.z - rail.z) < Map3DTrains.carWidth / 2 {
            XCTAssertLessThan(vertex.position.y, rail.y)
        }
        // The board and the bar are lit at night; the post is not.
        XCTAssertTrue(mesh.vertices.contains { $0.layer == Map3DVertex.glowing })
        XCTAssertTrue(mesh.vertices.contains { $0.layer != Map3DVertex.glowing })
        var none = Map3DMesh()
        Mark.add(to: &none, at: rail, forward: Map3DPoint(0, 1, 0))
        XCTAssertTrue(none.vertices.isEmpty, "no way on the plan, no mark")
    }

    // MARK: The stopping assist

    /// A run 600 m long, entered at `kmh`, the handle put on `notch` and
    /// left there: where it ended.
    private func assistedRun(from kmh: Double, notch: ManualDrive.Notch, train: ManualDrive.Train? = nil, assists: Bool = true) -> ManualDrive {
        var drive = ManualDrive(train: train ?? self.train, course: .init(stop: 600, scheduled: 600), speed: kmh / 3.6, assists: assists)
        drive.set(notch)
        var frames = 0
        while !drive.isOver, frames < 60 * 600 {
            drive.advance(seconds: 1.0 / 60)
            frames += 1
        }
        return drive
    }

    func testTheAssistStopsATrainSlowedInTimeOnThePoint() throws {
        var worst = 0.0, helped = 0
        for train in [self.train, ManualDrive.Train(.highSpeed)] {
            for kmh in stride(from: 20.0, through: 110, by: 15) {
                for step in [0, -1, -2, -3, -4] {
                    // Coasting or braking lightly from 600 m: by 200 m the
                    // train is at a speed the service brake stops from.
                    let drive = assistedRun(from: min(kmh, train.topSpeed * 3.6), notch: ManualDrive.Notch(step: step), train: train)
                    guard let result = drive.result, result.assisted else { continue }
                    worst = max(worst, abs(result.offset))
                    helped += 1
                    guard result.outcome != .stopped || abs(result.offset) > ManualDrive.exactMetres else { continue }
                    XCTFail("\(kmh) km/h, step \(step): \(result.outcome), \(result.offset) m")
                }
            }
        }
        XCTAssertGreaterThan(helped, 5, "worst \(worst) m")
        // And it does take the brake in the plain case.
        let drive = assistedRun(from: 60, notch: .neutral)
        XCTAssertEqual(drive.result?.assisted, true)
        XCTAssertEqual(drive.result?.outcome, .stopped, "the assist holds the train at the stand: no brake step of the player's needed")
    }

    func testTheAssistLeavesTheHandleToThePlayerUntilTheBrakeIsDueAndWhenThePowerIsOn() {
        // Off: a train left coasting runs past.
        XCTAssertEqual(assistedRun(from: 60, notch: .neutral, assists: false).result?.outcome, .passed)
        XCTAssertEqual(assistedRun(from: 60, notch: .neutral, assists: false).result?.assisted, false)
        // Far from the stop it does nothing, whatever the speed.
        var far = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600), speed: 20, assists: true)
        far.advance(seconds: 2)
        XCTAssertFalse(far.isAssisting)
        XCTAssertNil(far.assistAsked())
        // Crawling from far off inside the bar's reach: not yet.
        let crawl = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600), speed: 2, distance: 450)
        var crawling = crawl
        crawling.setAssist(true)
        XCTAssertNil(crawling.assistAsked(), "150 m at 7 km/h asks for almost no brake")
        // Too fast for the timetable's braking: the player's to slow first.
        var fast = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600), speed: 13, distance: 500)
        fast.setAssist(true)
        XCTAssertNil(fast.assistAsked())
        // With the power on it never takes over.
        var powered = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600), speed: 10, distance: 500)
        powered.setAssist(true)
        XCTAssertNotNil(powered.assistAsked())
        powered.set(ManualDrive.Notch(step: 1))
        XCTAssertNil(powered.assistAsked())
        powered.set(.emergency)
        XCTAssertNil(powered.assistAsked(), "nor over the emergency brake")
    }

    /// REVIEW-L20 P2-6: with the assist on, a train inside the bar's reach
    /// and too fast for it to take the brake is told so, in the bar's
    /// label; before, nothing said why the assist did not come.
    func testTooFastForTheAssistIsSaid() throws {
        // 100 m to go at 47 km/h asks for 0.87 m/s² against the
        // timetable's 0.8: the assist does not take it.
        var fast = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600), speed: 13, distance: 500)
        XCTAssertFalse(fast.reading.isTooFastForAssist, "the assist is off: nothing to say")
        fast.setAssist(true)
        XCTAssertNil(fast.assistAsked())
        XCTAssertTrue(fast.reading.isTooFastForAssist)
        let bar = try XCTUnwrap(fast.reading.stopBar)
        XCTAssertEqual(ManualDrive.StopAssist.tooFastText(in: .english), "Too fast: brake")
        XCTAssertEqual(ManualDrive.StopAssist.tooFastText(in: .traditionalChinese), "太快，先煞車")
        XCTAssertEqual(bar.value(in: .english, tooFastForAssist: true),
                       "Short, 100 m to go, too fast for the stopping assist: brake harder")
        XCTAssertEqual(bar.value(in: .traditionalChinese, tooFastForAssist: true), "未到位，還差 100 m，太快，輔助停車接不了手：請加重煞車")
        XCTAssertEqual(bar.value(in: .english), "Short, 100 m to go")
        // With the power still on too: it is as much too fast.
        fast.set(ManualDrive.Notch(step: 1))
        XCTAssertTrue(fast.reading.isTooFastForAssist)
        // On the emergency brake the player is doing all there is.
        fast.set(.emergency)
        XCTAssertFalse(fast.reading.isTooFastForAssist)
        // The player brakes: once the train is slow enough the assist
        // takes the brake, and the label is the assist's.
        fast.set(ManualDrive.Notch(step: -ManualDrive.Notch.brakeSteps))
        var said = 0
        while !fast.isAssisting, !fast.isOver {
            if fast.reading.isTooFastForAssist { said += 1 }
            fast.advance(seconds: 1.0 / 60)
        }
        XCTAssertGreaterThan(said, 0)
        XCTAssertTrue(fast.isAssisting, "taken once slow enough")
        XCTAssertFalse(fast.reading.isTooFastForAssist)
        // Not said where the assist would not take the brake anyway: far
        // off, crawling, standing, or over.
        var far = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600), speed: 30, assists: true)
        far.advance(seconds: 1)
        XCTAssertFalse(far.reading.isTooFastForAssist, "outside the bar's reach")
        var crawling = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600), speed: 2, distance: 450)
        crawling.setAssist(true)
        XCTAssertFalse(crawling.reading.isTooFastForAssist)
        XCTAssertFalse(ManualDrive.Reading.waiting.isTooFastForAssist)
        while !fast.isOver { fast.advance(seconds: 1.0 / 60) }
        XCTAssertFalse(fast.reading.isTooFastForAssist)
    }

    func testARunTheAssistHelpedSaysSoAndTheBarShowsItHolding() throws {
        var drive = ManualDrive(train: train, course: .init(stop: 600, scheduled: 60), speed: 10, distance: 500)
        drive.setAssist(true)
        XCTAssertFalse(drive.reading.isAssisting)
        drive.advance(seconds: 1)
        XCTAssertTrue(drive.reading.isAssisting)
        XCTAssertTrue(drive.assisted)
        // Taking the power back ends its hold, not what it did.
        drive.set(ManualDrive.Notch(step: 1))
        drive.advance(seconds: 0.1)
        XCTAssertFalse(drive.reading.isAssisting)
        XCTAssertTrue(drive.assisted)
        drive.set(.neutral)
        while !drive.isOver { drive.advance(seconds: 1.0 / 60) }
        let result = try XCTUnwrap(drive.result)
        XCTAssertTrue(result.assisted)
        XCTAssertTrue(result.text(in: .traditionalChinese).lines.contains("用了輔助停車"))
        XCTAssertTrue(result.text(in: .english).lines.contains("Stopping assist helped"))
        let own = assistedRun(from: 60, notch: .neutral, assists: false)
        XCTAssertFalse(try XCTUnwrap(own.result).text(in: .traditionalChinese).lines.contains("用了輔助停車"))
        XCTAssertEqual(ManualDrive.StopAssist.title(in: .traditionalChinese), "輔助停車")
        let bar = try XCTUnwrap(ManualDrive.StopBar(phase: .driving, remainingTenths: 400))
        XCTAssertEqual(bar.value(in: .traditionalChinese, assisting: true), "未到位，還差 40 m，輔助停車煞車中")
        XCTAssertEqual(bar.value(in: .english, assisting: true), "Short, 40 m to go, stopping assist braking")
        XCTAssertTrue(ManualDrive.StopAssist.isOnByDefault)
    }

    // MARK: Decision 1234: where it would stand

    func testThePredictedStandIsWhereASteadySlowingBringsIt() throws {
        // A train with no resistance of its own slows at one rate: the
        // stand told is v² / 2a on from the head, all the way in.
        let plain = ManualDrive.Train(acceleration: 0.5, braking: 0.7, topSpeed: 30, rolling: 0)
        var drive = ManualDrive(train: plain, course: .init(stop: 1_000, scheduled: 120), speed: 12, distance: 760)
        drive.set(ManualDrive.Notch(step: -4))
        XCTAssertNil(drive.predictedStopOffsetMetres, "farther than the bar reaches")
        drive.advance(seconds: 4)
        XCTAssertEqual(drive.net, -0.56, accuracy: 1e-9, "brake step 4 of 5 is on")
        let told = try XCTUnwrap(drive.predictedStopOffsetMetres)
        XCTAssertEqual(told, drive.distance + drive.speed * drive.speed / (2 * 0.56) - 1_000, accuracy: 1e-9)
        while drive.speed > 0 {
            drive.advance(seconds: 1.0 / 60)
            if let now = drive.predictedStopOffsetMetres { XCTAssertEqual(now, told, accuracy: 1e-6, "the same until it stands") }
        }
        XCTAssertEqual(drive.distance - 1_000, told, accuracy: 1e-3, "and there it stands")
        XCTAssertNil(drive.predictedStopOffsetMetres, "a train at a stand is where it is")

        // With the way's resistance and its grade in it: told from how
        // the train really slows, so it closes on where it will stand.
        let falls = [Double](repeating: -0.008, count: 60)
        for grades in [[], falls] {
            var real = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 120, grades: grades), speed: 11, distance: 850)
            real.set(ManualDrive.Notch(step: -4))
            var tellings: [(remaining: Double, told: Double)] = []
            while real.speed > 0 {
                real.advance(seconds: 1.0 / 60)
                if let now = real.predictedStopOffsetMetres { tellings.append((real.remaining, now)) }
            }
            let stood = real.distance - 1_000
            let early = try XCTUnwrap(tellings.first { $0.remaining < 120 }), late = try XCTUnwrap(tellings.last { $0.told - stood != 0 })
            XCTAssertEqual(early.told, stood, accuracy: 3, "\(grades.count): within a few metres from far off")
            XCTAssertEqual(late.told, stood, accuracy: 0.05, "and exact at the end")
            for telling in tellings where abs(telling.remaining - stood * -1) < 20 {
                XCTAssertEqual(telling.told, stood, accuracy: ManualDrive.StopBar.perfectMetres, "in the last metres, well within the best aim")
            }
        }
        // The same brake on a fall stands farther on than on the level.
        func stand(_ grades: [Double]) throws -> Double {
            var drive = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 120, grades: grades), speed: 11, distance: 850)
            drive.set(ManualDrive.Notch(step: -4))
            drive.advance(seconds: 3)
            return try XCTUnwrap(drive.predictedStopOffsetMetres)
        }
        XCTAssertGreaterThan(try stand(falls), try stand([]) + 5)
    }

    func testNoStandIsToldWhileTheTrainDoesNotSlowOrTheBarDoesNotShow() throws {
        // Under power: it does not slow.
        var drive = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 120), speed: 8, distance: 900)
        drive.set(.fullPower)
        drive.advance(seconds: 2)
        XCTAssertNil(drive.predictedStopOffsetMetres)
        XCTAssertNil(drive.reading.predictedTenths)
        XCTAssertNil(drive.reading.stopBar?.prediction)
        // Rolling: at this rate it would run far past, so the pointer
        // stands at the bar's far end.
        drive.set(.neutral)
        drive.advance(seconds: 2)
        XCTAssertEqual(drive.predictedStopOffsetMetres, ManualDrive.StopBar.pastMetres)
        XCTAssertEqual(drive.reading.stopBar?.prediction?.aim, .past)
        XCTAssertEqual(drive.reading.stopBar?.prediction?.marker, 1)
        // Braking hard from far inside the reach: short, and never off
        // the bar's near end.
        var hard = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 120), speed: 6, distance: 810)
        hard.set(.fullBrake)
        hard.advance(seconds: 2)
        let short = try XCTUnwrap(hard.predictedStopOffsetMetres)
        XCTAssertLessThan(short, -100)
        XCTAssertGreaterThanOrEqual(short, -ManualDrive.StopBar.showMetres)
        XCTAssertEqual(hard.reading.stopBar?.prediction?.aim, .short)
        XCTAssertEqual(hard.reading.predictedTenths.map { $0 % 10 }, 0, "whole metres until the last ten")
        // Outside the bar's reach, standing, and once the run is over.
        var far = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 120), speed: 20, distance: 100)
        far.set(.fullBrake)
        far.advance(seconds: 2)
        XCTAssertNil(far.predictedStopOffsetMetres)
        XCTAssertNil(ManualDrive.Reading.waiting.predictedTenths)
        while !hard.isOver { hard.advance(seconds: 1.0 / 60) }
        XCTAssertNil(hard.predictedStopOffsetMetres)
        XCTAssertNil(hard.reading.predictedTenths)
    }

    func testTheBarsPointerSaysWhereTheTrainWouldStand() throws {
        typealias Aim = Bar.Prediction.Aim
        func pointer(_ offset: Double, remaining: Double = 40) throws -> Bar.Prediction {
            try XCTUnwrap(Bar(phase: .driving, remainingTenths: Int(remaining * 10), predictedTenths: Int((offset * 10).rounded()))?.prediction)
        }
        XCTAssertNil(try XCTUnwrap(bar(40)).prediction, "none told, none drawn")
        XCTAssertEqual(Bar.perfectMetres, 0.3)
        let aims: [(Double, Aim)] = [(-12, .short), (-0.6, .short), (-0.5, .onTarget), (-0.4, .onTarget), (-0.3, .perfect), (0, .perfect),
                                     (0.3, .perfect), (0.5, .onTarget), (0.6, .past), (9, .past)]
        for (offset, aim) in aims {
            let pointer = try pointer(offset)
            XCTAssertEqual(pointer.aim, aim, "\(offset)")
            XCTAssertEqual(pointer.marker, Bar.share(short: -offset), accuracy: 1e-12, "drawn where a head standing there would be")
            XCTAssertEqual(Bar.target.contains(pointer.marker), aim == .onTarget || aim == .perfect, "\(offset)")
        }
        XCTAssertEqual(try pointer(-12).text(in: .english), "Stops 10 m short")
        XCTAssertEqual(try pointer(-4.2).text(in: .english), "Stops 4.2 m short")
        XCTAssertEqual(try pointer(-4.2).text(in: .traditionalChinese), "會差 4.2 m 沒到")
        XCTAssertEqual(try pointer(0.4).text(in: .english), "Stops on the mark")
        XCTAssertEqual(try pointer(0.4).text(in: .traditionalChinese), "會停在目標上")
        XCTAssertEqual(try pointer(0.1).text(in: .english), "Stops dead on the mark")
        XCTAssertEqual(try pointer(0.1).text(in: .traditionalChinese), "會停得正準")
        XCTAssertEqual(try pointer(2.5).text(in: .english), "Stops 2.5 m past")
        XCTAssertEqual(try pointer(2.5).text(in: .traditionalChinese), "會超過 2.5 m")
        // VoiceOver reads it after where the train is; not while the
        // assist has the brake.
        let bar = try XCTUnwrap(Bar(phase: .driving, remainingTenths: 400, predictedTenths: -42))
        XCTAssertEqual(bar.value(in: .english), "Short, 40 m to go, Stops 4.2 m short")
        XCTAssertEqual(bar.value(in: .traditionalChinese), "未到位，還差 40 m，會差 4.2 m 沒到")
        XCTAssertEqual(bar.value(in: .english, assisting: true), "Short, 40 m to go, stopping assist braking")
        // The run's reading carries it to the bar.
        var drive = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 120), speed: 6, distance: 960)
        drive.set(ManualDrive.Notch(step: -3))
        drive.advance(seconds: 3)
        let told = try XCTUnwrap(drive.predictedStopOffsetMetres)
        let tenths = try XCTUnwrap(drive.reading.predictedTenths)
        XCTAssertEqual(Double(tenths) / 10, told, accuracy: 0.5)
        XCTAssertEqual(drive.reading.stopBar?.prediction?.offsetTenths, tenths)
    }

    func testTheAssistBrakesForTheWaysResistanceAndGradeAndWithinTheRailsGrip() throws {
        // On a fall and on a climb it still stops on the point.
        for grade in [-0.015, 0.015] {
            var drive = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600, grades: [Double](repeating: grade, count: 40)),
                                    speed: 45 / 3.6, assists: true)
            drive.set(.neutral)
            var frames = 0
            while !drive.isOver, frames < 60 * 900 {
                // Far off the driver keeps the speed, as a driver does: a
                // climb would stand the train, a fall run away with it.
                if drive.remaining > 190, drive.speed < 9 { drive.set(ManualDrive.Notch(step: 3)) }
                else if drive.remaining > 190, drive.speed > 11 { drive.set(ManualDrive.Notch(step: -2)) }
                else if drive.notch != .neutral, !drive.isAssisting { drive.set(.neutral) }
                drive.advance(seconds: 1.0 / 60)
                frames += 1
            }
            let result = try XCTUnwrap(drive.result, "\(grade)")
            XCTAssertEqual(result.outcome, .stopped, "\(grade)")
            XCTAssertTrue(result.assisted, "\(grade)")
            XCTAssertLessThanOrEqual(abs(result.offset), ManualDrive.exactMetres, "\(grade): \(result.offset)")
        }
        // On snow it takes the brake only for what the rail holds, and
        // says so when the train is too fast for that.
        var dry = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600), speed: 11.2, distance: 500)
        var snow = ManualDrive(train: train, course: .init(stop: 600, scheduled: 600, rail: .snow), speed: 11.2, distance: 500)
        dry.setAssist(true)
        snow.setAssist(true)
        XCTAssertNotNil(dry.assistAsked(), "0.65 m/s² asked: within the timetable's braking")
        XCTAssertNil(snow.assistAsked(), "more than the snow holds")
        XCTAssertTrue(snow.reading.isTooFastForAssist)
        XCTAssertFalse(dry.reading.isTooFastForAssist)
    }
}
