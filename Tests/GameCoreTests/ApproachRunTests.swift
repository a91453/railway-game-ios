import XCTest
@testable import GameCore

/// Decision 1061: a run with time to spare holds its top speed on the open
/// line and spends the time coming up to its stop.
final class ApproachRunTests: XCTestCase {
    private let metre = WorldCoordinate.unitsPerMetre

    /// The Taiwan High Speed Rail from Taichung to Banqiao: 152.6 km in
    /// the real timetable's 41 minutes.
    func testALongRunWithTimeToSpareHoldsItsTopSpeed() throws {
        let length = 152_600 * metre
        let seconds: Int64 = 2460
        guard case .limited(let curve)? = RunCurve(length: length, duration: seconds * 1000, performance: .highSpeed, limits: []) else {
            return XCTFail("the run comes up to its stop slowly")
        }
        // Ten minutes out it is at its top speed (to within the cap's
        // 1/4096), where the one cruise speed was 246 km/h.
        XCTAssertGreaterThanOrEqual(curve.speed(at: 600_000), 299)
        XCTAssertLessThanOrEqual(curve.speed(at: 600_000), 300)
        // It arrives when the timetable says, not before.
        XCTAssertEqual(curve.distance(at: seconds * 1000), length)
        let arrival = curve.time(atDistance: length)
        XCTAssertLessThanOrEqual(arrival, seconds * 1000)
        XCTAssertGreaterThan(arrival, (seconds - 2) * 1000)
        // The last kilometres are at 45 % of its top speed, and no more
        // than a quarter of the run.
        let approach = try XCTUnwrap(RunCurve.approach(length: length, duration: seconds * 1000, performance: .highSpeed, limits: []))
        XCTAssertEqual(approach.speed, 135)
        XCTAssertEqual(approach.end, length)
        XCTAssertGreaterThanOrEqual(approach.start, length - length / 4)
        let inside = curve.time(atDistance: approach.start + 1000 * metre)
        XCTAssertLessThanOrEqual(curve.speed(at: inside), 135)
        // Never back, never faster than the top speed.
        var last: Int64 = 0
        for second in stride(from: Int64(0), through: seconds, by: 10) {
            let covered = curve.distance(at: second * 1000)
            XCTAssertGreaterThanOrEqual(covered, last)
            XCTAssertLessThanOrEqual(curve.speed(at: second * 1000), 300)
            last = covered
        }
    }

    /// A run timed at the least second its performance builds a curve for
    /// (every leg of a line under a new game's rules) is as it was.
    func testARunAtItsLeastSecondIsAsItWas() throws {
        for performance in [TrainPerformance.highSpeed, .standard, .local, .metro, .express] {
            for kilometres in [Int64(1), 3, 12, 60, 150] {
                let length = kilometres * 1000 * metre
                let least = try XCTUnwrap(RunCurve.leastSeconds(length: length, performance: performance, limits: []))
                XCTAssertNil(RunCurve.approach(length: length, duration: least * 1000, performance: performance, limits: []))
                XCTAssertEqual(RunCurve(length: length, duration: least * 1000, performance: performance, limits: []),
                               RunningCurve(length: length, duration: least * 1000, performance: performance).map(RunCurve.plain))
            }
        }
    }

    /// A realistic leg (decision 207): 4 % more than its least time. The
    /// train cruises at its top speed, where it cruised some way below.
    func testARealisticLegsMarginIsSpentComingUpToTheStop() throws {
        let length = 30_000 * metre
        let performance = TrainPerformance.express
        let least = try XCTUnwrap(RunCurve.leastSeconds(length: length, performance: performance, limits: []))
        let seconds = least + (least * GameWorld.recoveryMarginPercent + 99) / 100
        let before = try XCTUnwrap(RunningCurve(length: length, duration: seconds * 1000, performance: performance))
        guard case .limited(let curve)? = RunCurve(length: length, duration: seconds * 1000, performance: performance, limits: []) else {
            return XCTFail("the run comes up to its stop slowly")
        }
        let halfway = curve.time(atDistance: length / 2)
        XCTAssertGreaterThanOrEqual(curve.speed(at: halfway), performance.topSpeed - 1)
        XCTAssertLessThan(before.distance(at: 300_000), curve.distance(at: 300_000))
        XCTAssertEqual(curve.distance(at: seconds * 1000), length)
    }

    /// A run with so much time that it can be done at the approach speed
    /// throughout (Banqiao to Taipei, 7.2 km in 8 minutes) is as it was.
    func testAVeryLooseRunIsAsItWas() {
        let length = 7200 * metre
        XCTAssertNil(RunCurve.approach(length: length, duration: 480_000, performance: .highSpeed, limits: []))
        XCTAssertEqual(RunCurve(length: length, duration: 480_000, performance: .highSpeed, limits: []),
                       RunningCurve(length: length, duration: 480_000, performance: .highSpeed).map(RunCurve.plain))
    }

    /// More time than a quarter of the run at the approach speed takes:
    /// the cruise speed gives way for the rest, still above the old one.
    func testAStretchOfAQuarterAtMostThenTheCruiseSpeedGivesWay() throws {
        // Taoyuan to Taipei: 36.4 km in 17 minutes.
        let length = 36_400 * metre
        let approach = try XCTUnwrap(RunCurve.approach(length: length, duration: 1_020_000, performance: .highSpeed, limits: []))
        XCTAssertEqual(approach.start, length - length / 4)
        guard case .limited(let curve)? = RunCurve(length: length, duration: 1_020_000, performance: .highSpeed, limits: []) else {
            return XCTFail("the run comes up to its stop slowly")
        }
        let peak = curve.speed(at: curve.time(atDistance: length / 3))
        XCTAssertGreaterThan(peak, 135)
        XCTAssertLessThan(peak, 300)
        XCTAssertEqual(curve.distance(at: 1_020_000), length)
    }

    /// Short legs (under ``RunCurve/approachMinimumLength``) and urban
    /// metros (under ``RunCurve/approachMinimumTopSpeed``, even on a 25 km
    /// depot deadhead run such as Siu Ho Wan to Hong Kong at the default
    /// ``TrainPerformance/standard`` 110 km/h) keep their single cruise
    /// speed so peak-hour block clearance does not regress.
    func testAShortOrMetroRunIsAsItWas() throws {
        for (length, performance) in [(10_000 * metre, TrainPerformance.express),
                                      (25_000 * metre, TrainPerformance.metro),
                                      (25_000 * metre, TrainPerformance.standard)] {
            let least = try XCTUnwrap(RunCurve.leastSeconds(length: length, performance: performance, limits: []))
            let seconds = least + (least * GameWorld.recoveryMarginPercent + 99) / 100
            XCTAssertNil(RunCurve.approach(length: length, duration: seconds * 1000, performance: performance, limits: []))
            XCTAssertEqual(RunCurve(length: length, duration: seconds * 1000, performance: performance, limits: []),
                           RunningCurve(length: length, duration: seconds * 1000, performance: performance).map(RunCurve.plain))
        }
    }

    /// Under a curve limit on the way the run keeps to both.
    func testACurveLimitOnTheWayStillHolds() throws {
        let length = 60_000 * metre
        let limit = TrackSpeedLimit(start: 20_000 * metre, end: 22_000 * metre, speed: 200)
        let least = try XCTUnwrap(RunCurve.leastSeconds(length: length, performance: .highSpeed, limits: [limit]))
        let seconds = least + 120
        guard case .limited(let curve)? = RunCurve(length: length, duration: seconds * 1000, performance: .highSpeed, limits: [limit]) else {
            return XCTFail("a limited run")
        }
        XCTAssertLessThanOrEqual(curve.speed(at: curve.time(atDistance: 21_000 * metre)), 200)
        XCTAssertGreaterThanOrEqual(curve.speed(at: curve.time(atDistance: 35_000 * metre)), 299)
        XCTAssertEqual(curve.distance(at: seconds * 1000), length)
    }
}
