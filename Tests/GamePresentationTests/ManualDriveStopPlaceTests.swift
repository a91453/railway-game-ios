@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2383: where a train driven by hand stands, and what the panel
/// says of it on the way: the same at any frame rate and on both platforms,
/// from one set of figures, taken over anywhere on its way.
final class ManualDriveStopPlaceTests: XCTestCase {
    private typealias Notch = ManualDrive.Notch
    private let train = ManualDrive.Train(.standard)

    // MARK: At any frame rate

    /// SplitMix64, as Android's tests have it.
    private struct Rng {
        var state: UInt64

        mutating func u64() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func int(_ bound: Int) -> Int { Int(u64() % UInt64(bound)) }
        mutating func double(_ low: Double, _ high: Double) -> Double { low + (high - low) * (Double(u64() >> 11) / 9_007_199_254_740_992) }
    }

    /// A run made up from `seed`.
    private func run(_ seed: UInt64) -> ManualDrive {
        var rng = Rng(state: seed)
        let performances: [TrainPerformance] = [.standard, .metro, .emu3000, .highSpeed, .steam]
        let rails: [ManualDrive.Rail] = [.dry, .wet, .storm, .snow]
        let train = ManualDrive.Train(performances[rng.int(5)]), rail = rails[rng.int(4)]
        let grades = (0..<12).map { _ in rng.double(-0.03, 0.03) }
        let start = rng.double(50, 300), end = rng.double(350, 600), limit = rng.double(8, 20)
        let stop = rng.double(700, 1_500), scheduled = rng.double(60, 160), speed = rng.double(0, train.topSpeed * 0.5)
        let assists = rng.int(2) == 1, protects = rng.int(2) == 1
        return ManualDrive(
            train: train, course: .init(stop: stop, limits: [.init(start: start, end: end, speed: limit)], scheduled: scheduled, grades: grades, rail: rail),
            speed: speed, assists: assists, protects: protects
        )
    }

    /// The handle of a driver who looks once a second.
    private func look(_ drive: ManualDrive) -> Notch {
        let braking = drive.train.braking
        if drive.remaining > drive.speed * drive.speed / (2 * braking * 0.5) + drive.speed * 2.5 {
            return drive.speed < drive.limit(at: drive.distance) - 2 ? .fullPower : .neutral
        }
        let needed = drive.speed * drive.speed / (2 * max(drive.remaining - drive.speed * 0.5, 0.5))
        return Notch(step: -min(max(Int((needed / braking * 5).rounded(.up)), 1), 7))
    }

    /// A second cut into frames: 120, 60, 30, 20 and 15 a second, one that
    /// stalls, and one of no steady rate.
    private func second(_ kind: Int, _ rng: inout Rng) -> [Double] {
        switch kind {
        case 5: return [0.25, 0.5, 0.25]
        case 6:
            let cuts = [0] + (0..<9).map { _ in rng.double(0, 1) }.sorted() + [1]
            return zip(cuts.dropFirst(), cuts).map { $0 - $1 }
        default:
            let rate = [120, 60, 30, 20, 15][kind]
            return [Double](repeating: 1 / Double(rate), count: rate)
        }
    }

    /// How each run ends: its seed, how, the bits of the metres past the
    /// point and of the seconds late, the times its wheels went, its marks.
    /// `DriveMotionAndClosureEnginesTest.kt` reads this table and drives
    /// the same runs.
    private static let stands = """
    1|stopped|bfb0b5fea2d74000|c025574b6d5616d8|16|97
    2|stopped|3fe84145953dec00|403a13d35131466c|21|74
    3|stopped|3fd4b9251997f800|402ccb8391662908|12|75
    4|stopped|bfb6e828d4244000|c03b7828b717d868|0|88
    5|stopped|bf40e664b9600000|403e77f02a0ec72c|0|86
    6|stopped|bfc39d8bc10da000|c047e5db4ea84248|14|77
    7|stopped|bfb4a2b07e56e000|c046cbc8a03b995a|0|78
    8|stopped|3fb2de07fe5f0000|c04d08ec3ebb63d0|10|51
    9|stopped|3fdca46fe5440000|c03db0492d7e07cc|12|67
    10|stopped|bff5eb7c3df9ac00|404a977a3577ad10|20|72
    11|stopped|bfd8dd6fd83e1000|c020b651d0684200|26|88
    12|stopped|bf30b13ca1400000|c03367f838f86aec|16|77
    13|stopped|bfa5faaf441fc000|c02da12c0a0a9ce0|11|95
    14|stopped|3fc63c2c08766000|c0423e0589d26fee|29|65
    15|stopped|3ec771ef40000000|c0428460aaa3e516|0|63
    16|stopped|3f9a7182b4cc8000|c005448bf037dcc0|50|100
    """

    func testTheSameHandleStandsAtTheSamePlaceAtAnyFrameRateAndOnBothPlatforms() throws {
        var lines: [String] = []
        for seed in UInt64(1)...16 {
            var ended: [ManualDrive] = []
            for kind in 0..<7 {
                var drive = run(seed), rng = Rng(state: seed)
                for _ in 0..<600 where !drive.isOver {
                    drive.set(look(drive))
                    for frame in second(kind, &rng) { drive.advance(seconds: frame) }
                }
                ended.append(drive)
            }
            for (kind, drive) in ended.enumerated() { XCTAssertEqual(drive, ended[0], "seed \(seed), frames \(kind)") }
            let result = try XCTUnwrap(ended[0].result)
            lines.append("\(seed)|\(result.outcome)|\(String(result.offset.bitPattern, radix: 16))|\(String(result.lateness.bitPattern, radix: 16))"
                + "|\(ended[0].slips)|\(result.total)")
        }
        XCTAssertEqual(lines.joined(separator: "\n"), Self.stands)
    }

    /// A frame of 0.2 s left 2 × 10⁻¹⁷ s over, driven as a step of its own:
    /// it changed no speed, so the train was not slowing and the bar lost
    /// its pointer.
    func testAFrameLeavesNoScrapOfAStep() throws {
        for frame in [0.1, 0.2, 0.25, 0.3, 0.5, 5] {
            var drive = ManualDrive(train: train, course: .init(stop: 180, scheduled: 60), speed: 14)
            drive.set(Notch(step: -2))
            for _ in 0..<100 { drive.advance(seconds: ManualDrive.stepSeconds) }
            drive.advance(seconds: frame)
            XCTAssertLessThan(drive.net, -0.1, "\(frame)")
            XCTAssertNotNil(drive.predictedStopOffsetMetres, "\(frame)")
        }
    }

    func testWhatAFrameLeavesOfAStepIsKeptForTheNext() {
        var drive = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 60), speed: 10)
        drive.advance(seconds: 0.015)
        XCTAssertEqual(drive.distance, 0)
        XCTAssertEqual(drive.elapsed, 0)
        XCTAssertEqual(drive.pendingSeconds, 0.015, accuracy: 1e-12)
        drive.advance(seconds: 0.015)
        XCTAssertEqual(drive.elapsed, 0.02)
        XCTAssertEqual(drive.distance, 0.2, accuracy: 1e-4)
        XCTAssertEqual(drive.pendingSeconds, 0.01, accuracy: 1e-12)
        // No time, and none that is a time.
        let before = drive
        for seconds in [0, -1, -Double.infinity, .nan] { drive.advance(seconds: seconds) }
        XCTAssertEqual(drive, before)
        // Whatever it is told, no more than five seconds at once.
        drive.advance(seconds: .infinity)
        XCTAssertEqual(drive.elapsed, 5.02, accuracy: 1e-9)
        // An hour of 120 a second is an hour.
        var long = ManualDrive(train: train, course: .init(stop: 1e6, scheduled: 1e6))
        for _ in 0..<(3_600 * 120) { long.advance(seconds: 1.0 / 120) }
        XCTAssertEqual(long.elapsed + long.pendingSeconds, 3_600, accuracy: 1e-6)
        // Over, it keeps nothing.
        var ended = ManualDrive(train: train, course: .init(stop: 3, scheduled: 60), speed: 1)
        ended.set(.fullBrake)
        for _ in 0..<2_000 where !ended.isOver { ended.advance(seconds: 0.007) }
        XCTAssertTrue(ended.isOver)
        XCTAssertEqual(ended.pendingSeconds, 0)
    }

    // MARK: One set of figures

    /// Where "stop ahead" first shows, the brake the rail takes still
    /// stops the train short of the point, on any rail and fall. On snow
    /// and a fall of 2% it showed hundreds of metres too late.
    func testStopAheadShowsWhileTheRailsBrakeStillStopsShortOfThePoint() {
        for performance in [TrainPerformance.standard, .metro, .emu3000, .highSpeed, .steam] {
            let train = ManualDrive.Train(performance)
            for rail in [ManualDrive.Rail.dry, .wet, .storm, .snow] {
                for grade in [0.02, 0, -0.01, -0.02, -0.035] {
                    var drive = ManualDrive(train: train, course: .init(stop: 30_000, scheduled: 1e5, grades: [grade, grade], rail: rail),
                                            speed: train.topSpeed, distance: 5_000)
                    drive.set(.fullPower)
                    while !drive.isStopAhead, !drive.isOver, drive.speed > 0 { drive.advance(seconds: 0.1) }
                    // The hardest step of the timetable's braking the wheels do not slide on.
                    drive.set(Notch(step: rail == .snow ? -4 : -5))
                    while drive.speed > 0, !drive.isOver { drive.advance(seconds: 0.1) }
                    XCTAssertEqual(drive.slips, 0)
                    XCTAssertLessThan(drive.distance, 30_000, "\(performance.topSpeed) km/h, \(rail), \(grade)")
                }
            }
        }
    }

    /// On a dry level way, and climbing, it shows where it did.
    func testStopAheadIsAsBeforeOnADryLevelWay() {
        let speed = train.topSpeed, room = speed * speed / (2 * train.braking) * ManualDrive.stopAheadShare
        for grades in [[], [0.02, 0.02]] {
            func shows(_ stop: Double) -> Bool { ManualDrive(train: train, course: .init(stop: stop, scheduled: 100, grades: grades), speed: speed).isStopAhead }
            XCTAssertTrue(shows(room - 0.01))
            XCTAssertFalse(shows(room + 0.01))
        }
    }

    /// The pointer against the stand, once the brake is on: each kind of
    /// train, brake step and grade.
    func testThePredictedStandIsWhereTheTrainStands() throws {
        for performance in [TrainPerformance.standard, .metro, .emu3000, .highSpeed, .steam] {
            for grade in [-0.02, 0, 0.02] {
                for step in [3, 5, 7] {
                    let train = ManualDrive.Train(performance)
                    var drive = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 120, grades: [grade, grade]), speed: 9, distance: 850)
                    drive.set(Notch(step: -step))
                    drive.advance(seconds: 2)
                    guard drive.speed > 0 else { continue }
                    let from = drive.distance
                    let told = try XCTUnwrap(drive.predictedStopOffsetMetres)
                    while drive.speed > 0, !drive.isOver { drive.advance(seconds: 1.0 / 60) }
                    let stood = min(max(drive.distance - 1_000, -ManualDrive.StopBar.showMetres), ManualDrive.StopBar.pastMetres)
                    // It takes the train to go on slowing as now: a steam
                    // engine's resistance falls with its speed, a hundredth
                    // or so of the way it had left.
                    XCTAssertEqual(told, stood, accuracy: max(ManualDrive.StopBar.perfectMetres, 0.02 * (drive.distance - from)),
                                   "\(performance.topSpeed) km/h, \(grade), B\(step)")
                }
            }
        }
    }

    // MARK: At the point

    func testAStandIsTheStopsWithinItsWindowEitherSideOfThePoint() {
        func stand(_ short: Double, _ notch: Notch = Notch(step: -1), protects: Bool = false) -> ManualDrive {
            var drive = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 60), speed: 0, distance: 1_000 - short)
            drive.setProtection(protects)
            drive.set(notch)
            drive.advance(seconds: ManualDrive.stepSeconds)
            return drive
        }
        for (short, position) in [(0.0, 50), (0.5, 50), (-0.5, 50), (25, 0), (-12.5, 0), (50, 0), (-50, 0)] {
            XCTAssertEqual(stand(short).result?.outcome, .stopped, "\(short)")
            XCTAssertEqual(stand(short).result?.position, position, "\(short)")
            XCTAssertEqual(stand(short).result?.run(of: TrainID(rawValue: 1)).isWellFormed, true, "\(short)")
        }
        XCTAssertNil(stand(50.01).result, "it may pull forward")
        XCTAssertEqual(stand(-50.01).result?.outcome, .passed)
        XCTAssertNil(stand(0, .neutral).result, "until the brake says it stays")
        XCTAssertNil(stand(3, .neutral, protects: true).result)
        XCTAssertEqual(stand(-0.01, .neutral, protects: true).result?.outcome, .stopped, "nowhere to pull forward to")
    }

    /// From any crawl every brake step comes to a stand, at once and for
    /// good, on a fall and a climb too.
    func testACrawlComesToAStand() {
        for speed in [1e-9, 0.001, 0.05, 0.3] {
            for grade in [-0.02, 0, 0.02] {
                for step in 3...8 {
                    var drive = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 60, grades: [grade]), speed: speed, distance: 900)
                    drive.set(Notch(step: -step))
                    for _ in 0..<200 {
                        drive.advance(seconds: 1.0 / 60)
                        XCTAssertGreaterThanOrEqual(drive.speed, 0)
                    }
                    XCTAssertEqual(drive.speed, 0, "\(speed) m/s, \(grade), \(step)")
                    let stood = drive.distance
                    drive.advance(seconds: 5)
                    XCTAssertEqual(drive.distance, stood)
                    XCTAssertLessThan(stood - 900, 1)
                    XCTAssertNil(drive.predictedStopOffsetMetres)
                }
            }
        }
    }

    /// A signal the head has passed held the stop back: the train stood on
    /// the point, its brake on, and the run went on.
    func testASignalBehindTheTrainDoesNotKeepItsStopFromCounting() {
        func stand(signal: Double) -> ManualDrive {
            var drive = ManualDrive(train: train, course: .init(stop: 1_000, scheduled: 60), speed: 0, distance: 999.8)
            drive.setProtection(true)
            drive.setSignal(signal)
            drive.set(Notch(step: -3))
            drive.advance(seconds: 1)
            return drive
        }
        XCTAssertEqual(stand(signal: 990).result?.outcome, .stopped)
        XCTAssertNil(stand(signal: 999.8).result, "at the head it still holds")
        XCTAssertNil(stand(signal: 999.9).result)
        XCTAssertEqual(stand(signal: 1_000).result?.outcome, .stopped, "at the stop it is not before it")
    }

    func testAWayWithOneGradeOrNone() {
        XCTAssertEqual(ManualDrive.Course(stop: 1, scheduled: 1).grade(at: 5), 0)
        XCTAssertEqual(ManualDrive.Course(stop: 1, scheduled: 1).steepestFall(from: 0, to: 9), 0)
        let one = ManualDrive.Course(stop: 1, scheduled: 1, grades: [-0.01])
        for place in [-1e9, 0, 24, 1e9] {
            XCTAssertEqual(one.grade(at: place), -0.01)
            XCTAssertEqual(one.steepestFall(from: place, to: place + 1), -0.01)
        }
        XCTAssertEqual(one.steepestFall(from: 5, to: 4), 0)
        XCTAssertEqual(one.grade(at: .nan), 0)
    }

    // MARK: Taken over on the way

    /// Four stations a kilometre and a half apart, its train calling at
    /// `calls` of them, there and back.
    private func line(calling calls: [Int]) throws -> (GameWorld, TrainID) {
        let start = try GameWorld(
            bounds: WorldBounds(width: 400_000, height: 32_768),
            economy: GameEconomy(balance: 1_000_000_000, costs: ConstructionCosts(track: 100, station: 1_000, train: 500)), clock: GameClock()
        )
        var world = try LineBuilder.line(through: (0..<4).map { PlanPoint(x: 8_192 + Int64($0) * 96_000, y: 8_192) }, in: start)
        world.setRealisticOperation(true)
        let train = try XCTUnwrap(world.trains.first).id, line = try XCTUnwrap(world.lines.first).id
        if calls.count < 4 {
            try world.unassignTrain(train)
            let pattern = try world.addLinePattern(line, calling: calls)
            try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1), pattern: pattern)
            try world.assignTrain(train, to: line, pattern: pattern)
        }
        world.setSpeed(.x1)
        return (world, train)
    }

    /// Taken over at every second there and back: the run goes to the next
    /// call, not to a station the train passes, from where and as fast as
    /// the timetable's train runs, and never from too near its call.
    func testTakenOverAtAnySecondItRunsToTheTrainsNextCall() throws {
        for calls in [[0, 1, 2, 3], [0, 3], [0, 2, 3]] {
            var (world, train) = try line(calling: calls)
            var legs: Set<Int> = [], near = 0
            for _ in 0..<1_500 {
                try world.advance(ticks: 10)
                let found = try XCTUnwrap(world.train(id: train))
                guard case .travellingToStop(let stop, let cycle)? = found.execution, cycle == 0, let run = world.manualDriveTakeOver(of: train) else {
                    XCTAssertNil(ManualDriveRun.takeOver(train, in: world), "standing, or there")
                    continue
                }
                let left = Double(run.run.length - run.covered) / Double(WorldCoordinate.unitsPerMetre)
                guard let taken = ManualDriveRun.takeOver(train, in: world, protects: true) else {
                    XCTAssertLessThan(left, Double(ManualDriveRun.shortestMetres), "\(calls), stop \(stop)")
                    near += 1
                    continue
                }
                legs.insert(stop)
                XCTAssertGreaterThanOrEqual(left, Double(ManualDriveRun.shortestMetres))
                XCTAssertEqual(taken.drive.course.stop, left, accuracy: 3)
                XCTAssertEqual(taken.drive.speed, world.trainSpeedKMH(of: train) / 3.6, accuracy: 1e-9)
                XCTAssertGreaterThanOrEqual(taken.drive.course.scheduled, Double(run.run.seconds - run.elapsed))
                // Where the run ends is the station called at.
                let place = try XCTUnwrap(taken.track.place(metres: taken.drive.course.stop)).coordinate
                let station = try XCTUnwrap(world.station(id: found.timetable[stop].station)).point
                XCTAssertLessThan(abs(place.x - station.x), Train.carLength * 5, "\(calls), stop \(stop)")
                // The first moment of the player's is no brake of ATS-P's.
                var drive = taken.drive
                drive.advance(seconds: ManualDrive.stepSeconds)
                XCTAssertFalse(drive.protected)
            }
            XCTAssertGreaterThanOrEqual(legs.count, calls.count, "\(calls): there, and turned back: \(legs)")
            XCTAssertGreaterThan(near, 0)
        }
    }

    /// Before a curve its timetable slows it for, a metro runs over ATS-P's
    /// curve on a dry rail: taken over there the player was braked at once.
    /// It is taken over as soon as it is under it.
    func testATrainOverATSPsCurveIsTakenOverOnlyOnceItIsUnderIt() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 262_144, height: 262_144),
            economy: GameEconomy(balance: 1_000_000_000, costs: ConstructionCosts(track: 100, station: 1_000, train: 500)), clock: GameClock()
        )
        let r: Int64 = 110 * 64, k = r * 5523 / 10_000, x: Int64 = 8_192, y: Int64 = 8_192
        let points = [
            WorldCoordinate(x: x, y: y), WorldCoordinate(x: x + 9_000, y: y), WorldCoordinate(x: x + 68_096, y: y),
            WorldCoordinate(x: x + 68_096 + r, y: y + r), WorldCoordinate(x: x + 68_096 + r, y: y + r + 64_000),
            WorldCoordinate(x: x + 68_096 + r, y: y + r + 73_000),
        ]
        let nodes = try points.map { try world.buildTrackNode(at: $0) }
        let first = try world.buildTrackEdge(from: nodes[0], to: nodes[1], gauge: .standard)
        _ = try world.buildTrackEdge(from: nodes[1], to: nodes[2], gauge: .standard)
        _ = try world.buildTrackEdge(from: nodes[2], to: nodes[3], curve: .cubic(
            PlanPoint(x: points[2].x + k, y: points[2].y), PlanPoint(x: points[3].x, y: points[3].y - k)), gauge: .standard)
        _ = try world.buildTrackEdge(from: nodes[3], to: nodes[4], gauge: .standard)
        let last = try world.buildTrackEdge(from: nodes[4], to: nodes[5], gauge: .standard)
        let a = try world.buildStation(named: "A", at: PlanPoint(x: x + 4_000, y: y + 512)).id
        try world.addTrackPlatform(a, on: first, from: 0, to: 9_000)
        let b = try world.buildStation(named: "B", at: PlanPoint(x: points[4].x + 512, y: points[4].y + 4_000)).id
        try world.addTrackPlatform(b, on: last, from: 0, to: 9_000)
        let line = try world.createLine(named: "Main", stops: [a, b]).id
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        world.setRealisticOperation(true)
        world.setCurveSpeedLimits(true)
        let train = try world.purchaseTrain(named: "Metro", as: .c381).id
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: first, direction: .forward), offset: 9_000))
        try world.setTrainMovementRate(train, to: 1_024)
        try world.assignTrain(train, to: line)
        world.setSpeed(.x1)

        var refused = 0, after = 0
        for _ in 0..<1_200 {
            try world.advance(ticks: 10)
            guard case .travellingToStop(1, cycle: 0)? = world.train(id: train)?.execution, let run = world.manualDriveTakeOver(of: train),
                  run.run.length - run.covered >= ManualDriveRun.shortestMetres * WorldCoordinate.unitsPerMetre else { continue }
            guard let taken = ManualDriveRun.takeOver(train, in: world, protects: true) else {
                refused += 1
                continue
            }
            if refused > 0 { after += 1 }
            var drive = taken.drive
            drive.advance(seconds: ManualDrive.stepSeconds)
            XCTAssertFalse(drive.protected, "\(taken.drive.speedKMH) km/h")
        }
        XCTAssertGreaterThan(refused, 0, "the way has such a place")
        XCTAssertLessThan(refused, 15, "and it is soon past")
        XCTAssertGreaterThan(after, 0)
    }
}
