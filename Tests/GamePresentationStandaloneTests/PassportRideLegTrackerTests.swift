import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2261: which rides on the 3D map count for the passport's food
/// (``PassportRideLegTracker``).
final class PassportRideLegTrackerTests: XCTestCase {
    private typealias Tracker = PassportRideLegTracker

    private let train = TrainID(rawValue: 1)

    /// Station `number`, 900 m on from the one before.
    private func stop(_ number: Int, doors: Bool = true, metres: Int64 = 900) -> Tracker.Stop {
        Tracker.Stop(station: StationID(rawValue: number), point: PlanPoint(x: Int64(number) * metres * 64, y: 0), doorsOpened: doors)
    }

    private func see(_ stop: Tracker.Stop?, _ time: Int64, _ view: Map3DFollow.View = .window, train: TrainID? = nil) -> Tracker.Sighting {
        Tracker.Sighting(train: train ?? self.train, view: view, stop: stop, atEpochSec: time)
    }

    /// The rides `sightings` end.
    private func arrivals(_ sightings: [Tracker.Sighting?]) -> [Tracker.Arrival] {
        var tracker = Tracker()
        return sightings.compactMap { tracker.observe($0) }
    }

    func testAWholeRide() throws {
        let rides = arrivals([see(stop(1), 100), see(stop(1), 110), see(nil, 111), see(nil, 150), see(stop(2, doors: false), 160), see(stop(2), 162), see(stop(2), 170)])
        XCTAssertEqual(rides.count, 1, "Once a stop")
        let ride = try XCTUnwrap(rides.first)
        XCTAssertEqual(ride.station, StationID(rawValue: 2))
        XCTAssertEqual(ride.atEpochSec, 162)
        XCTAssertEqual(ride.leg, RideLegQualification(isWindowOrCabView: true, boardedAtPreviousStop: true, isContinuous: true,
                                                      doorsOpenedOnArrival: true, distanceM: 900, elapsedSec: 52))
        XCTAssertTrue(ride.leg.isQualified)
    }

    func testEachStopOfALongRideCounts() {
        let rides = arrivals([see(stop(1), 0), see(nil, 5), see(stop(2), 60, .cab), see(nil, 65, .cab), see(stop(3), 120), see(nil, 125), see(stop(1), 200)])
        XCTAssertEqual(rides.map(\.station.rawValue), [2, 3, 1])
        XCTAssertTrue(rides.allSatisfy(\.leg.isQualified), "From the window to the cab and back is still inside")
    }

    func testARideTakenUpBetweenStopsDoesNotCount() {
        let rides = arrivals([see(nil, 0), see(stop(2), 60), see(nil, 70), see(stop(3), 130)])
        XCTAssertEqual(rides.map(\.leg.boardedAtPreviousStop), [false, true])
        XCTAssertEqual(rides.map(\.leg.isQualified), [false, true], "The next one is whole")
    }

    func testAJumpIntoATrainAtThePlatformIsNoArrival() {
        XCTAssertEqual(arrivals([see(stop(2, doors: false), 0), see(stop(2), 3), see(stop(2), 30)]), [])
    }

    func testLookingFromOutsideOnTheWayDoesNotCount() {
        let looked = arrivals([see(stop(1), 0), see(nil, 10), see(nil, 20, .side), see(nil, 30), see(stop(2), 60)])
        XCTAssertEqual(looked.map(\.leg.isWindowOrCabView), [false])
        XCTAssertEqual(looked.map(\.leg.isQualified), [false])
        // Before it leaves, the player may look about.
        XCTAssertEqual(arrivals([see(stop(1), 0, .back), see(stop(1), 5), see(nil, 10), see(stop(2), 60)]).map(\.leg.isQualified), [true])
        for view in Map3DFollow.View.allCases {
            let ride = arrivals([see(stop(1), 0, view), see(nil, 10, view), see(stop(2), 60, view)])
            XCTAssertEqual(ride.map(\.leg.isQualified), [view == .window || view == .cab], view.rawValue)
        }
    }

    func testLeavingTheTrainBeginsAgain() {
        XCTAssertEqual(arrivals([see(stop(1), 0), see(nil, 10), nil, see(nil, 20), see(stop(2), 60)]).map(\.leg.isQualified), [false])
        let other = TrainID(rawValue: 2)
        XCTAssertEqual(arrivals([see(stop(1), 0), see(nil, 10), see(nil, 20, train: other), see(stop(2), 60, train: other)]).map(\.leg.isQualified), [false])
    }

    func testAStopWithoutItsDoorsOpenedIsPassed() {
        let rides = arrivals([see(stop(1), 0), see(nil, 10), see(stop(2, doors: false), 60), see(nil, 70), see(stop(3), 130)])
        XCTAssertEqual(rides.map(\.station.rawValue), [3])
        XCTAssertEqual(rides.map(\.leg.distanceM), [1_800])
    }

    /// Two stops close by count by the time, and at once by the distance.
    func testDistanceOrTime() {
        func isWhole(metres: Int64, seconds: Int64) -> [Bool] {
            arrivals([see(stop(1, metres: metres), 0), see(nil, 0), see(stop(2, metres: metres), seconds)]).map(\.leg.isQualified)
        }
        XCTAssertEqual(isWhole(metres: 200, seconds: 0), [true])
        XCTAssertEqual(isWhole(metres: 199, seconds: 9), [false])
        XCTAssertEqual(isWhole(metres: 199, seconds: 10), [true])
        XCTAssertEqual(isWhole(metres: 199, seconds: -50), [false], "A clock set back")
    }

    // MARK: Into the passport

    func testAWholeRideUnlocksTheFoodOfItsRegionsPage() {
        func recorded(_ key: String, system: String, view: Map3DFollow.View = .window) -> [PassportJournalRecord] {
            let ride = arrivals([see(stop(1), 0, view), see(nil, 10, view), see(stop(2), 60, view)])[0]
            let real = StationStamps.RealStation(key: key, chinese: key, english: nil, system: system)
            return Tracker.record(ride, at: real, to: PassportJournalSavePayload()).records
        }
        XCTAssertEqual(recorded("基隆", system: "tra_sched"),
                       [PassportJournalRecord(entryID: "tw:station:keelung", openedAtEpochSec: 60, foodAtEpochSec: 60, colorAtEpochSec: nil)])
        XCTAssertEqual(recorded("基隆", system: "tra_sched", view: .side), [])
        XCTAssertEqual(recorded("猴硐", system: "tra_sched"), [], "No page")
        let hongKong = OverseasMap.hongKong.systems.sorted()[0]
        XCTAssertEqual(recorded("中環", system: hongKong).map(\.entryID), ["hk:station:central"])
        XCTAssertEqual(recorded("基隆", system: hongKong), [], "Another region's station of the name")
    }

    // MARK: A train that runs

    /// A line of two stations 1 km apart and a train on it, watched from the
    /// window at every tick.
    func testARunningTrainsSightings() throws {
        var world = GameWorld(
            bounds: try WorldBounds(width: 131_072, height: 16_384),
            economy: GameEconomy(balance: 1_000_000_000, costs: testCosts)
        )
        let y: Int64 = 8_192
        let nodes = try [4_096, 8_192, 72_192, 76_288].map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: y)) }
        let first = try world.buildTrackEdge(from: nodes[0], to: nodes[1])
        _ = try world.buildTrackEdge(from: nodes[1], to: nodes[2])
        let last = try world.buildTrackEdge(from: nodes[2], to: nodes[3])
        let a = try world.buildStation(named: "A", at: PlanPoint(x: 6_144, y: y + 512)).id
        try world.addTrackPlatform(a, on: first, from: 0, to: 4_096)
        let b = try world.buildStation(named: "B", at: PlanPoint(x: 74_240, y: y + 512)).id
        try world.addTrackPlatform(b, on: last, from: 0, to: 4_096)
        let line = try world.createLine(named: "Main", stops: [a, b]).id
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let id = try world.purchaseTrain(named: "T").id
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: first, direction: .forward), offset: 4_096))
        try world.setTrainMovementRate(id, to: 1_024)
        try world.assignTrain(id, to: line)
        world.setSpeed(.x10)

        XCTAssertNil(Tracker.Sighting(train: TrainID(rawValue: 99), view: .window, in: world, atEpochSec: 0))
        var tracker = Tracker()
        var rides: [Tracker.Arrival] = []
        for tick in 0..<60_000 where rides.count < 2 {
            try world.advance(ticks: 1)
            let sighting = try XCTUnwrap(Tracker.Sighting(train: id, view: .window, in: world, atEpochSec: Int64(tick / 10)))
            if let ride = tracker.observe(sighting) {
                guard case .waitingAtStop? = world.train(id: id)?.execution else { return XCTFail("It stands at the stop") }
                rides.append(ride)
            }
        }
        XCTAssertEqual(rides.map(\.station), [b, a])
        XCTAssertTrue(rides.allSatisfy(\.leg.isQualified))
        XCTAssertEqual(rides.map(\.leg.distanceM), [1_064, 1_064])
    }
}
