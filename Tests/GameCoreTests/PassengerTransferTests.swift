import Foundation
@testable import GameCore
import XCTest

final class PassengerTransferTests: XCTestCase {
    private let a = StationID(rawValue: 1)
    private let b = StationID(rawValue: 2)
    private let c = StationID(rawValue: 3)

    private func world(types: (first: TrainType, second: TrainType)? = nil) throws -> GameWorld {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 1_000_000)
        let track = TestLine(tiles: 7)
        try track.build(in: &world)
        for (name, x) in [("A", 1), ("B", 3), ("C", 5)] {
            try track.buildStation(named: name, beside: x, at: 1, in: &world)
        }
        let first = try world.createLine(named: "First", stops: [a, b]).id
        let second = try world.createLine(named: "Second", stops: [b, c]).id
        for line in [first, second] {
            try world.setLineServiceWindow(line, to: .allDay)
            try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        }
        let one = try world.purchaseTrain(named: "One").id
        let two = try world.purchaseTrain(named: "Two").id
        if let types {
            try world.setTrainType(one, to: types.first)
            try world.setTrainType(two, to: types.second)
        }
        try world.placeTrain(one, at: track.at(1, facingEast: true))
        try world.placeTrain(two, at: track.at(3, facingEast: true))
        try world.setTrainMovementRate(one, to: 1024)
        try world.setTrainMovementRate(two, to: 1024)
        try world.assignTrain(one, to: first)
        try world.assignTrain(two, to: second)
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 0))
        world.setPassengerRoutingMode(.network)
        world.setSpeed(.normal)
        return world
    }

    func testPassengerChangesTrainsAndOriginLedgerStaysConserved() throws {
        var world = try world()
        let route = try XCTUnwrap(world.passengerRoutes(from: a, to: c).first)
        XCTAssertEqual(route.legs.map(\.from), [a, b])
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: route))
        let origin = try XCTUnwrap(world.passengers.firstIndex { $0.station == a })
        world.passengers[origin].release(5, along: journey, at: world.clock.now)

        try world.advance(ticks: 1)
        XCTAssertEqual(world.riders(of: TrainID(rawValue: 1)).map(\.count), [5])
        try world.advance(ticks: 1)
        XCTAssertEqual(world.riders(of: TrainID(rawValue: 1)), [])
        let transfer = try XCTUnwrap(world.waitingPassengers(at: b).first)
        XCTAssertEqual(transfer.journey?.origin, a)
        XCTAssertEqual(transfer.journey?.current, 1)
        XCTAssertEqual(transfer.count, 5)
        XCTAssertGreaterThan(transfer.readyAt!, world.clock.now)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 5)

        var loaded = try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world))
        try world.advance(ticks: 15)
        for _ in 0..<15 { try loaded.advance(ticks: 1) }
        XCTAssertEqual(world, loaded)
        let ledger = world.passengerLedger(of: a)
        XCTAssertEqual(ledger.released, 5)
        XCTAssertEqual(ledger.arrived, 5)
        XCTAssertEqual(ledger.waiting + ledger.riding + ledger.overflowed + ledger.abandoned, 0)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)), world)
    }

    func testNetworkDemandUsesRoutesAndBatchMatchesMinuteSteps() throws {
        var batched = try world()
        try batched.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 1_000))
        try batched.setStationDemand(c, to: StationDemand(kind: .office, dailyTrips: 1_000))
        var stepped = batched

        try batched.advance(ticks: 30)
        for _ in 0..<30 { try stepped.advance(ticks: 1) }
        XCTAssertEqual(batched, stepped)
        let ledger = batched.passengerLedger(of: a)
        XCTAssertGreaterThan(ledger.released, 0)
        XCTAssertEqual(ledger.released,
            ledger.waiting + ledger.riding + ledger.arrived + ledger.overflowed + ledger.abandoned)
        XCTAssertTrue(batched.passengers.flatMap(\.waiting).allSatisfy { $0.journey != nil })
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(batched)), batched)
    }

    private func assertConservedAndSaveable(_ world: GameWorld, file: StaticString = #filePath, line: UInt = #line) throws {
        for station in world.stations {
            let ledger = world.passengerLedger(of: station.id)
            XCTAssertEqual(ledger.released,
                ledger.waiting + ledger.riding + ledger.arrived + ledger.overflowed + ledger.abandoned,
                file: file, line: line)
        }
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)), world,
                       file: file, line: line)
    }

    /// A transfer group becomes ready to board part way through a minute,
    /// whatever second its first train left at. With no release plan to
    /// wake every minute, a long advance still boards it exactly as minute
    /// by minute does, and it arrives.
    func testReadyTransfersBoardTheSameInABatchAsMinuteByMinute() throws {
        for offset in stride(from: 0, to: 300, by: 7) {
            var batched = try world()
            batched.setSpeed(.x1)
            if offset > 0 { try batched.advance(ticks: offset) }
            batched.setSpeed(.normal)
            let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(batched.passengerRoutes(from: a, to: c).first)))
            batched.passengers[0].release(5, along: journey, at: batched.clock.now)
            var stepped = batched
            try batched.advance(ticks: 40)
            for _ in 0..<40 { try stepped.advance(ticks: 1) }
            XCTAssertEqual(batched, stepped, "offset \(offset) s")
            XCTAssertEqual(batched.passengerLedger(of: a).arrived, 5, "offset \(offset) s")
        }
    }

    /// With no trips to release (no plan), a transfer that becomes ready
    /// while a train waits with its doors open boards at the same minute in
    /// one long advance as minute by minute: the idle minutes are not
    /// skipped over it. Second's run leaves B at 07:09:10; its train is sent
    /// out at 07:05 and waits there; 400 change at B at 07:06, ready at
    /// 07:08.
    func testATransferReadyWhileATrainWaitsBoardsTheSameInABatch() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 8_192, height: 4_096), economy: GameEconomy(balance: 1_000_000, costs: testCosts),
                                  clock: GameClock(now: GameTime(minutes: 365), speed: .normal))
        let track = TestLine(tiles: 7)
        try track.build(in: &world)
        for (name, x) in [("A", 1), ("B", 3), ("C", 5)] {
            try track.buildStation(named: name, beside: x, at: 1, in: &world)
        }
        let first = try world.createLine(named: "First", stops: [a, b]).id
        let second = try world.createLine(named: "Second", stops: [b, c]).id
        for line in [first, second] {
            try world.setLineServiceWindow(line, to: .allDay)
            try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        }
        try world.setLineRuns(second, to: [LineRun(from: 0, to: 1, times: [
            LineRunTime(arrival: 25_750, departure: 25_750), LineRunTime(arrival: 25_870, departure: 25_870),
        ])])
        let train = try world.purchaseTrain(named: "Two").id
        try world.placeTrain(train, at: track.at(3, facingEast: true))
        try world.setTrainMovementRate(train, to: 1024)
        try world.assignTrain(train, to: second)
        // No trips of its own to release: A's demand is 0.
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 0))
        world.setPassengerRoutingMode(.network)
        try world.advance(ticks: 61)
        let route = try XCTUnwrap(world.passengerRoutes(from: a, to: c).first)
        let next = try XCTUnwrap(PassengerJourney(origin: a, route: route)?.next)
        world.passengers.insert(StationPassengers(station: b), at: 1)
        XCTAssertEqual(world.passengers[1].enqueueTransfer(400, along: next, at: world.clock.now, readyAt: GameTime(minutes: 428)), 400)
        world.passengers[0].released += 400
        var batched = world, stepped = world
        try batched.advance(ticks: 4)
        for _ in 0..<4 { try stepped.advance(ticks: 1) }
        XCTAssertGreaterThan(stepped.riderCount(of: train), 0)
        XCTAssertEqual(batched, stepped)
    }

    /// B has no demand of its own: passengers only change trains there.
    /// Those the smaller connecting train leaves behind are counted at B,
    /// and the count stays once B's queue is empty and through a save.
    func testATransferStationKeepsItsLeftBehindCount() throws {
        var world = try world(types: (first: .a, second: .apm))
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(2_000, along: journey, at: world.clock.now)
        var refused: Int64 = 0
        for _ in 0..<120 {
            try world.advance(ticks: 1)
            XCTAssertGreaterThanOrEqual(world.passengerLedger(of: b).refused, refused, "the count never falls back")
            refused = world.passengerLedger(of: b).refused
        }
        XCTAssertGreaterThan(refused, 0)
        XCTAssertEqual(world.waitingPassengers(at: b), [], "B's queue has emptied")
        try assertConservedAndSaveable(world)
    }

    func testMultipleRoutesReleasedInTheSameMinuteSurviveSaving() throws {
        var world = try world()
        let alternate = try world.createLine(named: "Alternate", stops: [a, b]).id
        try world.setLineServiceWindow(alternate, to: .allDay)
        try world.setLineTrainsInService(alternate, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        for train in world.trains { try world.unassignTrain(train.id) }
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 100_000))
        try world.setStationDemand(c, to: StationDemand(kind: .office, dailyTrips: 100_000))

        try world.advance(ticks: 1)
        let waiting = world.waitingPassengers(at: a)
        XCTAssertEqual(Set(waiting.map(\.line)).count, 2)
        XCTAssertEqual(Set(waiting.map(\.destination)), [b])
        try assertConservedAndSaveable(world)
    }

    func testBatchMatchesMinuteStepsAcrossOpeningAndClosingWindows() throws {
        for window in [ServiceWindow.hours(open: 2, close: 6), .hours(open: 0, close: 5)] {
            var batched = try world()
            for train in batched.trains { try batched.unassignTrain(train.id) }
            try batched.setLineServiceWindow(LineID(rawValue: 2), to: window)
            try batched.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 100_000))
            try batched.setStationDemand(c, to: StationDemand(kind: .office, dailyTrips: 100_000))
            var stepped = batched
            try batched.advance(ticks: 10)
            for _ in 0..<10 { try stepped.advance(ticks: 1) }
            XCTAssertEqual(batched, stepped, "\(window)")
            XCTAssertGreaterThan(batched.passengerLedger(of: a).released, 0)
            try assertConservedAndSaveable(batched)
        }
    }

    func testBatchMatchesMinuteStepsAcrossServiceLevelChanges() throws {
        var batched = try world()
        for train in batched.trains { try batched.unassignTrain(train.id) }
        try batched.setLineTrainsInService(LineID(rawValue: 2), to: TrainsInService(peak: 1, offPeak: 0, low: 0))
        try batched.setServiceDay(ServiceDay(bands: [.init(start: 0, level: .low),
            .init(start: 2, level: .peak), .init(start: 6, level: .offPeak)]))
        try batched.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 100_000))
        try batched.setStationDemand(c, to: StationDemand(kind: .office, dailyTrips: 100_000))
        var stepped = batched
        try batched.advance(ticks: 10)
        for _ in 0..<10 { try stepped.advance(ticks: 1) }
        XCTAssertEqual(batched, stepped)
        XCTAssertGreaterThan(batched.passengerLedger(of: a).released, 0)
        try assertConservedAndSaveable(batched)
    }

    func testTransferOverflowIsChargedToTheOriginalStation() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: world.clock.now)
        try world.advance(ticks: 1)
        try world.setStationDemand(b, to: StationDemand(kind: .office, dailyTrips: 0))
        let index = try XCTUnwrap(world.passengers.firstIndex { $0.station == b })
        world.passengers[index].release(3_998, to: c,
            along: PassengerTrip(line: LineID(rawValue: 2), direction: .outbound), at: world.clock.now)

        try world.advance(ticks: 1)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 2)
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 3)
        XCTAssertEqual(world.passengerLedger(of: b).released, 3_998)
        XCTAssertEqual(world.passengerLedger(of: b).abandoned, 0)
        try assertConservedAndSaveable(world)
    }

    func testRemovingTheNextLineAbandonsWaitingJourneysAtTheirOrigin() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: GameTime(minutes: -1))
        try world.removeLine(LineID(rawValue: 2))
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 5)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 0)
        try assertConservedAndSaveable(world)
    }

    func testRemovingAPatternAbandonsItsQueueAndPreservesLaterPatternIdentity() throws {
        var world = try world()
        let line = try world.createLine(named: "Patterns", stops: [a, b, c]).id
        try world.setLineServiceWindow(line, to: .allDay)
        let first = try world.addLinePattern(line, calling: [0, 1, 2])
        let later = try world.addLinePattern(line, calling: [0, 2])
        for pattern in [first, later] {
            try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1), pattern: pattern)
        }
        let routes = world.passengerRoutes(from: a, to: c)
        let oldFirst = try XCTUnwrap(routes.first { $0.legs.count == 1 && $0.legs[0].pattern == first })
        let oldLater = try XCTUnwrap(routes.first { $0.legs.count == 1 && $0.legs[0].pattern == later })
        world.passengers[0].release(5, along: try XCTUnwrap(PassengerJourney(origin: a, route: oldFirst)), at: GameTime(minutes: -1))
        world.passengers[0].release(7, along: try XCTUnwrap(PassengerJourney(origin: a, route: oldLater)), at: GameTime(minutes: -1))

        try world.removeLinePattern(line, at: first)
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 5)
        XCTAssertEqual(world.waitingPassengers(at: a).first?.journey?.leg.pattern, 0)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 7)
        try assertConservedAndSaveable(world)
    }

    /// Decision 2194: a station where only transferring passengers of the
    /// pattern waited keeps no record once they have left: a save refuses
    /// one with nothing in it.
    func testRemovingAPatternLeavesNoEmptyRecordAtATransfer() throws {
        var world = try world()
        let line = LineID(rawValue: 2)
        let pattern = try world.addLinePattern(line, calling: [0, 1])
        try world.setLineTrainsInService(line, to: .none)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1), pattern: pattern)
        let route = try XCTUnwrap(world.passengerRoutes(from: a, to: c).first { $0.legs.count == 2 && $0.legs[1].pattern == pattern })
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: route))
        world.passengers[0].release(5, along: journey, at: GameTime(minutes: -1))
        XCTAssertEqual(world.passengers[0].abandonGroups { _ in false }.map(\.count), [5], "they ride to B")
        var transfer = StationPassengers(station: b)
        _ = transfer.enqueueTransfer(5, along: try XCTUnwrap(journey.next), at: GameTime(minutes: -1), readyAt: GameTime(minutes: -1))
        XCTAssertEqual(world.passengers.map(\.station), [a])
        world.passengers.append(transfer)

        world.reindexPassengerJourneys(on: line, removing: pattern)

        XCTAssertFalse(world.passengers.contains(where: \.isEmpty))
        XCTAssertEqual(world.passengers.map(\.station), [a])
        XCTAssertEqual(world.passengers.first?.abandoned, 5)
        XCTAssertEqual(try JSONDecoder().decode([StationPassengers].self, from: JSONEncoder().encode(world.passengers)), world.passengers)
    }

    func testBreakingTheTrackAbandonsThePlannedQueue() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: GameTime(minutes: -1))
        try world.removeTrackPlatform(a, on: .edge(2), from: 0)
        try world.removeTrackEdge(.edge(2))
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 5)
        try assertConservedAndSaveable(world)
    }

    /// Decision 275: the same track and platform taken out and laid again
    /// in one edit, as levelling a platform's stretch does, keeps the queue
    /// waiting for it.
    func testTrackLaidAgainInOneEditKeepsThePlannedQueue() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: GameTime(minutes: -1))
        let track = TestLine(tiles: 7)
        try world.editTrackAsOne { (world: inout GameWorld) throws(GameError) in
            try world.removeTrackPlatform(a, on: .edge(2), from: 0)
            try world.removeTrackEdge(.edge(2))
            let edge = try world.buildTrackEdge(from: track.node(1), to: track.node(2))
            try world.addTrackPlatform(a, on: edge, from: 0, to: TestLine.tile / 2)
        }
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 0)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 5)
        try assertConservedAndSaveable(world)
    }

    /// Decision 521, cause two: a track preview's copy leaves the
    /// passengers alone after each step (nobody sent away, so no step
    /// goes through the waiting groups), and prices the steps as a
    /// pricing copy does.
    func testATrackPreviewCopyPricesTrackWithoutSendingPassengersAway() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: GameTime(minutes: -1))
        let track = TestLine(tiles: 7)
        func steps(_ world: inout GameWorld) throws {
            try world.removeTrackPlatform(a, on: .edge(2), from: 0)
            try world.removeTrackEdge(.edge(2))
            _ = try world.buildTrackEdge(from: track.node(1), to: track.node(2))
        }
        var priced = world.pricingCopy()
        try steps(&priced)
        var previewed = world.trackPreviewCopy()
        try steps(&previewed)
        XCTAssertEqual(priced.passengerLedger(of: a).abandoned, 5)
        XCTAssertEqual(previewed.passengerLedger(of: a).abandoned, 0)
        XCTAssertEqual(previewed.passengerLedger(of: a).waiting, 5)
        XCTAssertEqual(previewed.economy.balance, priced.economy.balance)
        XCTAssertEqual(previewed.network, priced.network)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 5)
    }

    /// One edit that leaves the track broken sends the queue away at its
    /// end, as the commands one at a time do.
    func testTrackLeftBrokenByOneEditAbandonsThePlannedQueue() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: GameTime(minutes: -1))
        try world.editTrackAsOne { (world: inout GameWorld) throws(GameError) in
            try world.removeTrackPlatform(a, on: .edge(2), from: 0)
            try world.removeTrackEdge(.edge(2))
        }
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 5)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 0)
        try assertConservedAndSaveable(world)
    }

    /// An edit that fails part way changes nothing, the queue included.
    func testAFailedEditMadeAsOneChangesNothing() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: GameTime(minutes: -1))
        let before = world
        XCTAssertThrowsError(try world.editTrackAsOne { (world: inout GameWorld) throws(GameError) in
            try world.removeTrackPlatform(a, on: .edge(2), from: 0)
            try world.removeTrackEdge(.edge(2))
            try world.removeTrackEdge(.edge(99))
        }) { XCTAssertEqual($0 as? GameError, .unknownTrackEdge(.edge(99))) }
        XCTAssertEqual(world, before)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 5)
        XCTAssertEqual(world.network.edge(.edge(2))?.id, .edge(2))
    }

    func testStoppingATrainAbandonsItsRidersOnTheOriginalLedger() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: world.clock.now)
        try world.advance(ticks: 1)
        let train = TrainID(rawValue: 1)
        try world.unassignTrain(train)
        try world.stopTrainService(train)
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 5)
        try assertConservedAndSaveable(world)
    }

    func testReverseTransferArrivesAndFaresAreChargedOnlyOnce() throws {
        var world = try world()
        world.setEconomyMode(.management)
        try world.setStationDemand(c, to: StationDemand(kind: .office, dailyTrips: 0))
        let journey = try XCTUnwrap(PassengerJourney(origin: c, route: XCTUnwrap(world.passengerRoutes(from: c, to: a).first)))
        XCTAssertEqual(journey.legs.map(\.direction), [.inbound, .inbound])
        let index = try XCTUnwrap(world.passengers.firstIndex { $0.station == c })
        world.passengers[index].release(5, along: journey, at: world.clock.now)
        try world.advance(ticks: 30)
        XCTAssertEqual(world.passengerLedger(of: c).arrived, 5)
        XCTAssertEqual(world.accounts.pending.fareTrips, 5)
        let expected = GameWorld.wholeDollars(5 * (try XCTUnwrap(world.tripFare(from: c, to: a))).amount)
        XCTAssertEqual(world.accounts.pending.fareRevenue, expected)
        try assertConservedAndSaveable(world)
    }

    func testTurningOffAllPlannedServiceAbandonsTransfers() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: world.clock.now)
        try world.advance(ticks: 2)
        try world.setLineTrainsInService(LineID(rawValue: 2), to: .none)
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 5)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 0)
        XCTAssertEqual(world.waitingPassengers(at: b), [])
        try assertConservedAndSaveable(world)
    }

    func testRouteCreditsAreFairAtMaximumDemandAndIndependentOfReleaseChunks() throws {
        let world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        // The credit algorithm depends only on weights; journey identity
        // is exercised by the world save/continuation test below.
        var batched = PassengerRouteBalance(origin: a, destination: c,
            journeys: [journey, journey, journey], weights: [5, 3, 2], balances: [0, 0, 0])
        var stepped = batched
        let million = StationDemand.maximumDailyTrips
        XCTAssertEqual(batched.allocate(million), [500_000, 300_000, 200_000])
        var shares: [Int64] = [0, 0, 0]
        var remaining = million
        for count in [Int64(1), 7, 113, 10_001, million - 10_122] {
            let allocated = stepped.allocate(count)
            for index in shares.indices { shares[index] += allocated[index] }
            remaining -= count
        }
        XCTAssertEqual(remaining, 0)
        XCTAssertEqual(shares, [500_000, 300_000, 200_000])
        XCTAssertEqual(batched, stepped)
        XCTAssertEqual(stepped.balances, [0, 0, 0])
        var oneAtATime = PassengerRouteBalance(origin: a, destination: c,
            journeys: [journey, journey], weights: [1, 1], balances: [0, 0])
        XCTAssertEqual(oneAtATime.allocate(1), [1, 0])
        XCTAssertEqual(oneAtATime.allocate(1), [0, 1])
    }

    func testMultipleRouteCreditsSurviveSavingAndServiceOptionChanges() throws {
        var world = try world()
        for train in world.trains { try world.unassignTrain(train.id) }
        for headway in [Int64(6), 8, 10] {
            let line = try world.createLine(named: "Direct \(headway)", stops: [a, c]).id
            try world.setLineServiceWindow(line, to: .allDay)
            try world.setLineTargetHeadways(line, to: TargetHeadways(peak: headway, offPeak: headway, low: headway))
        }
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: StationDemand.maximumDailyTrips))
        try world.setStationDemand(c, to: StationDemand(kind: .office, dailyTrips: StationDemand.maximumDailyTrips))
        try world.advance(ticks: 17)
        XCTAssertEqual(world.passengerRouteBalances.first?.journeys.count, 3)
        var loaded = try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world))
        try world.advance(ticks: 103)
        for _ in 0..<103 { try loaded.advance(ticks: 1) }
        XCTAssertEqual(world, loaded)
        XCTAssertGreaterThan(world.passengerLedger(of: a).overflowed, 0)
        try world.removeLine(LineID(rawValue: 4))
        try world.advance(ticks: 1)
        XCTAssertFalse(world.passengerRouteBalances.flatMap(\.journeys).flatMap(\.legs).contains { $0.line == LineID(rawValue: 4) })
        try assertConservedAndSaveable(world)
    }

    func testAPlannedPassengerDoesNotBoardTheWrongPattern() throws {
        var world = try world()
        let first = LineID(rawValue: 1)
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        let pattern = try world.addLinePattern(first, calling: [0, 1])
        try world.setLineTrainsInService(first, to: TrainsInService(peak: 1, offPeak: 1, low: 1), pattern: pattern)
        try world.unassignTrain(TrainID(rawValue: 1))
        try world.assignTrain(TrainID(rawValue: 1), to: first, pattern: pattern)
        world.passengers[0].release(5, along: journey, at: world.clock.now)
        try world.advance(ticks: 1)
        XCTAssertEqual(world.riderCount(of: TrainID(rawValue: 1)), 0)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 5)
        try assertConservedAndSaveable(world)
    }

    func testAPlannedPassengerDoesNotBoardAnOldTimetableMissingTheirStop() throws {
        var world = try world()
        world.setSpeed(.x10)
        try world.advance(ticks: 8)
        try world.setLineStops(LineID(rawValue: 1), to: [a, c])
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        XCTAssertEqual(journey.legs.map(\.to), [c])
        world.passengers[0].release(5, along: journey, at: world.clock.now)
        try world.advance(ticks: 1)
        XCTAssertEqual(world.riderCount(of: TrainID(rawValue: 1)), 0)
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 5)
        try assertConservedAndSaveable(world)
    }

    func testDemandAcrossMidnightAndOvernightServiceMatchesMinuteSteps() throws {
        var batched = try world()
        for train in batched.trains { try batched.unassignTrain(train.id) }
        try batched.advance(ticks: 1_438)
        try batched.setLineServiceWindow(LineID(rawValue: 2), to: .hours(open: 1_439, close: 1_442))
        try batched.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 100_000))
        try batched.setStationDemand(c, to: StationDemand(kind: .office, dailyTrips: 100_000))
        var stepped = batched
        try batched.advance(ticks: 8)
        for _ in 0..<8 { try stepped.advance(ticks: 1) }
        XCTAssertEqual(batched, stepped)
        XCTAssertGreaterThan(batched.passengerLedger(of: a).released, 0)
        try assertConservedAndSaveable(batched)
    }

    func testAWindowThatNeverRunsItsPlannedLevelAbandonsTheQueue() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: GameTime(minutes: -1))
        try world.setLineTrainsInService(LineID(rawValue: 2), to: TrainsInService(peak: 1, offPeak: 0, low: 0))
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 5, "the next peak still runs")
        try world.setLineServiceWindow(LineID(rawValue: 2), to: .hours(open: 0, close: 60))
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 5)
        try assertConservedAndSaveable(world)
    }

    /// A slower line can leave a pattern sharing its single track no room
    /// at any level (decision 62): the pattern's queue leaves at once, as
    /// when its trains in service are set to none, and the world still
    /// loads.
    func testASlowerLineThatCrowdsOutAPatternAbandonsItsQueue() throws {
        let (west, middle, east) = (SingleTrackMeet.west, SingleTrackMeet.middle, SingleTrackMeet.east)
        var world = try SingleTrackMeet.world()
        try world.removeTrackPlatform(middle, on: .edge(5), from: 3_072)
        let id = try world.createLine(named: "Single", stops: [west, middle, east]).id
        try world.setLineServiceWindow(id, to: .allDay)
        try world.setLineTrainsInService(id, to: .none)
        let short = try world.addLinePattern(id, calling: [0, 1])
        let onward = try world.addLinePattern(id, calling: [1, 2])
        for pattern in [short, onward] {
            try world.setLineTrainsInService(id, to: TrainsInService(peak: 1, offPeak: 1, low: 1), pattern: pattern)
        }
        try world.setLineTargetHeadways(id, to: TargetHeadways(peak: 60, offPeak: 60, low: 60), pattern: short)
        try world.assignTrain(SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(1), offset: 3_072), to: id, pattern: short)
        try world.setTrafficControl(true)
        try world.setStationDemand(middle, to: StationDemand(kind: .residential, dailyTrips: 0))
        world.setPassengerRoutingMode(.network)
        XCTAssertNotNil(world.lineHeadway(id, at: .peak, pattern: onward))
        let route = try XCTUnwrap(world.passengerRoutes(from: middle, to: east).first)
        XCTAssertEqual(route.legs.map(\.pattern), [onward])
        let origin = try XCTUnwrap(world.passengers.firstIndex { $0.station == middle })
        world.passengers[origin].release(5, along: try XCTUnwrap(PassengerJourney(origin: middle, route: route)), at: GameTime(minutes: -1))

        try world.setLinePerformance(id, to: TrainPerformance(acceleration: 300, braking: 300, topSpeed: 10))
        XCTAssertNil(world.lineHeadway(id, at: .peak, pattern: onward))
        XCTAssertEqual(world.passengerLedger(of: middle).abandoned, 5)
        XCTAssertEqual(world.passengerLedger(of: middle).waiting, 0)
        try assertConservedAndSaveable(world)
    }

    /// Lengthening a train is the same: a train too long for the passing
    /// loop's berths makes the line one single-track block, which can crowd
    /// out a pattern whose queue then has no trip.
    func testALongerTrainThatCrowdsOutAPatternAbandonsItsQueue() throws {
        let (west, middle, east) = (SingleTrackMeet.west, SingleTrackMeet.middle, SingleTrackMeet.east)
        var world = try SingleTrackMeet.world()
        let id = try world.createLine(named: "Single", stops: [west, middle, east]).id
        try world.setLineServiceWindow(id, to: .allDay)
        try world.setLineTrainsInService(id, to: .none)
        let short = try world.addLinePattern(id, calling: [0, 1])
        let onward = try world.addLinePattern(id, calling: [1, 2])
        for pattern in [short, onward] {
            try world.setLineTrainsInService(id, to: TrainsInService(peak: 1, offPeak: 1, low: 1), pattern: pattern)
        }
        try world.setLineTargetHeadways(id, to: TargetHeadways(peak: 60, offPeak: 60, low: 60), pattern: short)
        try world.assignTrain(SingleTrackMeet.stand(&world, edge: SingleTrackMeet.forward(1), offset: 3_072), to: id, pattern: short)
        let spare = try world.purchaseTrain(named: "Spare").id
        try world.setTrainCars(spare, to: 2)
        try world.assignTrain(spare, to: id, pattern: onward)
        try world.setTrafficControl(true)
        try world.setLinePerformance(id, to: TrainPerformance(acceleration: 300, braking: 300, topSpeed: 10))
        try world.setStationDemand(middle, to: StationDemand(kind: .residential, dailyTrips: 0))
        world.setPassengerRoutingMode(.network)
        XCTAssertNotNil(world.lineHeadway(id, at: .peak, pattern: onward))
        let route = try XCTUnwrap(world.passengerRoutes(from: middle, to: east).first)
        XCTAssertEqual(route.legs.map(\.pattern), [onward])
        let origin = try XCTUnwrap(world.passengers.firstIndex { $0.station == middle })
        world.passengers[origin].release(5, along: try XCTUnwrap(PassengerJourney(origin: middle, route: route)), at: GameTime(minutes: -1))

        try world.setTrainCars(spare, to: 3)
        XCTAssertNotNil(world.lineHeadway(id, at: .peak, pattern: onward), "three cars still pass at M")
        XCTAssertEqual(world.passengerLedger(of: middle).waiting, 5)
        try world.setTrainCars(spare, to: 4)
        XCTAssertNil(world.lineHeadway(id, at: .peak, pattern: onward))
        XCTAssertEqual(world.passengerLedger(of: middle).abandoned, 5)
        XCTAssertEqual(world.passengerLedger(of: middle).waiting, 0)
        try assertConservedAndSaveable(world)
    }

    /// Nobody changes trains at a closed station (the reference's
    /// `metroStationAllowsTransfer`): B is where the lines meet.
    func testNoOneChangesTrainsAtAClosedStation() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: GameTime(minutes: -1))
        try world.setStationOperationMode(b, to: .closed)
        XCTAssertEqual(world.passengerRoutes(from: a, to: c), [])
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 0, "their change at B is gone")
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 5)
        try world.setStationOperationMode(b, to: .flowControl)
        XCTAssertFalse(world.passengerRoutes(from: a, to: c).isEmpty, "flow control still lets them change")
    }

    /// Riders bound for a station that closes on the way cannot get off
    /// there and cannot ride on past it: they leave the train there,
    /// counted as abandoned at their origin, and every step stays saveable.
    func testRidersBoundForAClosedStationOnTheWayLeaveThere() throws {
        var world = try world()
        world.setPassengerRoutingMode(.direct)
        let through = try world.createLine(named: "Through", stops: [a, b, c]).id
        try world.setLineServiceWindow(through, to: .allDay)
        try world.setLineTrainsInService(through, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let one = TrainID(rawValue: 1)
        try world.unassignTrain(one)
        try world.assignTrain(one, to: through)
        let origin = try XCTUnwrap(world.passengers.firstIndex { $0.station == a })
        world.passengers[origin].release(5, to: b, along: PassengerTrip(line: through, direction: .outbound),
                                         at: world.clock.now)
        try world.advance(ticks: 1)
        XCTAssertEqual(world.riderCount(of: one), 5)
        try world.setStationOperationMode(b, to: .closed)
        for _ in 0..<6 {
            try world.advance(ticks: 1)
            try assertConservedAndSaveable(world)
        }
        XCTAssertEqual(world.riderCount(of: one), 0)
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 5)
        XCTAssertEqual(world.passengerLedger(of: a).arrived, 0)
    }

    func testInvalidRouteCreditStateIsRejected() throws {
        var world = try world()
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 100_000))
        try world.setStationDemand(c, to: StationDemand(kind: .office, dailyTrips: 100_000))
        try world.advance(ticks: 1)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        let balances = try XCTUnwrap(saved["passengerRouteBalances"] as? [[String: Any]])
        XCTAssertFalse(balances.isEmpty)
        func rejects(_ edit: (inout [String: Any]) throws -> Void) throws {
            var object = saved
            var entries = balances
            try edit(&entries[0])
            object["passengerRouteBalances"] = entries
            XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: object)))
        }
        try rejects { $0["weights"] = [Int64.max] }
        try rejects { $0["origin"] = 99 }
        try rejects { entry in
            var journeys = try XCTUnwrap(entry["journeys"] as? [[String: Any]])
            journeys[0]["current"] = 1
            entry["journeys"] = journeys
        }
        // A journey listed twice, as builds before #366's item 10 saved, is
        // not refused: that balance alone is dropped and the save loads.
        var twice = saved
        var entries = balances
        let journeys = try XCTUnwrap(entries[0]["journeys"] as? [[String: Any]])
        entries[0]["journeys"] = [journeys[0], journeys[0]]
        entries[0]["weights"] = [1, 1]
        entries[0]["balances"] = [0, 0]
        twice["passengerRouteBalances"] = entries
        let loaded = try JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: twice))
        XCTAssertEqual(loaded.passengerRouteBalances.count, balances.count - 1)
        // A next ride that starts out of walking reach of the last.
        try rejects { entry in
            var journeys = try XCTUnwrap(entry["journeys"] as? [[String: Any]])
            var legs = try XCTUnwrap(journeys[0]["legs"] as? [[String: Any]])
            guard legs.count == 2 else { return XCTFail("A to C changes at B") }
            legs[1]["from"] = 99
            journeys[0]["legs"] = legs
            entry["journeys"] = journeys
        }
    }

    /// Each service's journey, capacity and whether it runs, kept from one
    /// call of `advance(ticks:)` to the next (`GameWorld.RouteMemo`), change
    /// nothing: beside a world whose kept memo is dropped before every call,
    /// passengers changing trains a tick at a time, with the service day,
    /// the trains in service and traffic control changed between the calls,
    /// leave the two the same after each.
    func testTheServicesKeptBetweenAdvancesChangeNothing() throws {
        var kept = try world()
        try kept.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 1_000))
        try kept.setStationDemand(c, to: StationDemand(kind: .office, dailyTrips: 1_000))
        var fresh = kept
        let second = kept.lines[1].id
        let legs = try XCTUnwrap(kept.passengerRoutes(from: a, to: c).first).legs.map(PassengerJourneyLeg.init)
        XCTAssertEqual(legs.count, 2)
        let peakAllDay = ServiceDay(bands: [ServiceDay.Band(start: 0, level: .peak)])
        func both(_ change: (inout GameWorld) throws -> Void) rethrows {
            try change(&kept)
            try change(&fresh)
        }
        var lent = 0
        for step in 0..<120 {
            switch step {
            // The line passengers change to runs no trains at the peak,
            // and then, by the day alone, none at all.
            case 30: try both { try $0.setLineTrainsInService(second, to: TrainsInService(peak: 0, offPeak: 1, low: 1)) }
            case 50: try both { try $0.setServiceDay(peakAllDay) }
            case 70: try both { try $0.setServiceDay(.standard) }
            case 90: try both { try $0.setTrafficControl(true) }
            default: break
            }
            if kept.routeMemo.keepsServices { lent += 1 }
            fresh.routeMemo = GameWorld.RouteMemo()
            try kept.advance(ticks: 1)
            try fresh.advance(ticks: 1)
            XCTAssertTrue(kept == fresh && SavedGame(world: kept) == SavedGame(world: fresh), "after step \(step)")
            // What it keeps answers as the world now does.
            var memo = GameWorld.DispatchMemo()
            kept.routeMemo.lend(to: &memo, for: GameWorld.RouteMemo.ServiceKey(kept))
            for leg in legs where memo.scheduledServices[GameWorld.ScheduledService(line: leg.line, pattern: leg.pattern)] != nil {
                XCTAssertEqual(kept.isServed(leg, memo: &memo), kept.isServed(leg), "after step \(step): \(leg)")
            }
            for line in kept.lines {
                for (service, journey) in memo.journeys[line.id] ?? [:] {
                    XCTAssertEqual(journey, kept.journey(of: line, service: service), "after step \(step): \(line.id)")
                }
            }
        }
        XCTAssertGreaterThan(lent, 100, "advances lent kept services")
        XCTAssertGreaterThan(kept.passengerLedger(of: a).arrived, 0, "passengers changed trains and arrived")
    }
}

/// Changing trains between two stations a short walk apart (Phase 5F): the
/// `Railway/` site's under-450 m transfer rule.
final class WalkingTransferTests: XCTestCase {
    private let a = StationID(rawValue: 1)
    private let b = StationID(rawValue: 2)
    private let near = StationID(rawValue: 3)
    private let c = StationID(rawValue: 4)

    /// A at column 1 and B at 3 on the first line; the second line runs from
    /// B's neighbour 32 m east of it to C, 496 m further on.
    private func world() throws -> GameWorld {
        var world = try makeWorld(width: 65_536, height: 4_096, balance: 1_000_000)
        let track = TestLine(tiles: 38)
        try track.build(in: &world)
        for (name, x) in [("A", 1), ("B", 3), ("Near", 5), ("C", 36)] {
            try track.buildStation(named: name, beside: x, at: 1, in: &world)
        }
        let first = try world.createLine(named: "First", stops: [a, b]).id
        let second = try world.createLine(named: "Second", stops: [near, c]).id
        for line in [first, second] {
            try world.setLineServiceWindow(line, to: .allDay)
            try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        }
        let one = try world.purchaseTrain(named: "One").id
        let two = try world.purchaseTrain(named: "Two").id
        try world.placeTrain(one, at: track.at(1, facingEast: true))
        try world.placeTrain(two, at: track.at(5, facingEast: true))
        try world.setTrainMovementRate(one, to: 1024)
        try world.setTrainMovementRate(two, to: 1024)
        try world.assignTrain(one, to: first)
        try world.assignTrain(two, to: second)
        try world.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 0))
        world.setPassengerRoutingMode(.network)
        world.setSpeed(.normal)
        return world
    }

    func testWalksFollowTheDistanceAtTheReferenceSpeedAndTiers() throws {
        let world = try world()
        // 32 m: a same-platform change (over 20 m, up to 50 m), 23.04 s at
        // 5 km/h, rounded up.
        XCTAssertEqual(world.walkingTransfer(from: b, to: near)?.seconds, 24)
        XCTAssertEqual(world.walkingTransfer(from: b, to: near)?.tier, .samePlatform)
        XCTAssertEqual(world.walkingTransfer(from: near, to: b)?.seconds, 24)
        // 64 m: a passage, 46.08 s.
        XCTAssertEqual(world.walkingTransfer(from: a, to: near)?.seconds, 47)
        XCTAssertEqual(world.walkingTransfer(from: a, to: near)?.tier, .passage)
        XCTAssertNil(world.walkingTransfer(from: b, to: b))
        // 496 m is past the 450 m limit.
        XCTAssertNil(world.walkingTransfer(from: near, to: c))
        XCTAssertNil(world.walkingTransfer(from: b, to: StationID(rawValue: 99)))
        // Exactly on the limit is too far; just inside it walks.
        let limit = GameWorld.walkingTransferMetres * WorldCoordinate.unitsPerMetre
        let origin = PlanPoint(x: 0, y: 0)
        XCTAssertNil(PassengerWalk(from: origin, to: PlanPoint(x: limit, y: 0), station: c))
        XCTAssertEqual(PassengerWalk(from: origin, to: PlanPoint(x: limit - 1, y: 0), station: c)?.seconds, 324)
        XCTAssertEqual(PassengerWalk(from: origin, to: PlanPoint(x: limit - 1, y: 0), station: c)?.tier, .virtual)
    }

    func testTiersPenaltiesAndWalkTimesFollowTheReference() {
        func tier(_ units: Int64) -> PassengerTransferTier? {
            PassengerTransferTier.of(squaredDistance: units * units)
        }
        let metre = WorldCoordinate.unitsPerMetre
        XCTAssertEqual(tier(0), .overlap)
        XCTAssertEqual(tier(20 * metre), .overlap)
        XCTAssertEqual(tier(20 * metre + 1), .samePlatform)
        XCTAssertEqual(tier(50 * metre), .samePlatform)
        XCTAssertEqual(tier(50 * metre + 1), .passage)
        XCTAssertEqual(tier(250 * metre), .passage)
        XCTAssertEqual(tier(250 * metre + 1), .virtual)
        XCTAssertEqual(tier(450 * metre - 1), .virtual)
        XCTAssertNil(tier(450 * metre), "strictly less than 450 m")
        XCTAssertEqual(PassengerTransferTier.allCases.map(\.penaltySeconds), [720, 720, 1_080, 1_530])
        XCTAssertEqual(PassengerTransferRules.minimumChangeSeconds, 120)
        // 5 km/h: 100 m in 72 s, 1 m in 0.72 s (rounded up to 1 s).
        XCTAssertEqual(PassengerTransferTier.walkSeconds(squaredDistance: (100 * metre) * (100 * metre)), 72)
        XCTAssertEqual(PassengerTransferTier.walkSeconds(squaredDistance: metre * metre), 1)
        XCTAssertEqual(PassengerTransferTier.walkSeconds(squaredDistance: 0), 0)
    }

    func testRouteWalksBetweenNearbyStations() throws {
        let world = try world()
        let route = try XCTUnwrap(world.passengerRoutes(from: a, to: c).first)
        XCTAssertEqual(route.legs.map(\.from), [a, near])
        XCTAssertEqual(route.legs.map(\.to), [b, c])
        XCTAssertEqual(route.transfers, 1)
        // 32 m: a same-platform change, 15 min × 0.8, and a 24 s walk.
        XCTAssertEqual(route.transferMinutes, 12)
        XCTAssertEqual(route.walkMinutes, 1)
        // A walk never ends a journey: every route to Near rides into it.
        let toNear = world.passengerRoutes(from: a, to: near)
        XCTAssertFalse(toNear.isEmpty)
        XCTAssertTrue(toNear.allSatisfy { $0.legs.last?.to == near })
        XCTAssertNotNil(PassengerJourney(origin: a, route: route))
    }

    func testPassengersWalkToTheNextTrainAndStayConserved() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: world.clock.now)

        try world.advance(ticks: 1)
        XCTAssertEqual(world.riders(of: TrainID(rawValue: 1)).map(\.count), [5])
        try world.advance(ticks: 1)
        XCTAssertEqual(world.riders(of: TrainID(rawValue: 1)), [])
        XCTAssertEqual(world.waitingPassengers(at: b), [])
        let walking = try XCTUnwrap(world.waitingPassengers(at: near).first)
        XCTAssertEqual(walking.journey?.origin, a)
        XCTAssertEqual(walking.journey?.current, 1)
        XCTAssertEqual(walking.count, 5)
        // The reference's least change time, longer than the 24 s walk.
        XCTAssertEqual(walking.readyAt, GameTime(seconds: walking.since.seconds + 120))
        XCTAssertEqual(world.passengerLedger(of: a).waiting, 5)
        XCTAssertEqual(world.passengerLedger(of: near).released, 0)
        XCTAssertEqual(world.passengerLedger(of: near).waiting, 0)

        var loaded = try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world))
        XCTAssertEqual(loaded, world)
        var batched = world
        try batched.advance(ticks: 60)
        for _ in 0..<60 { try loaded.advance(ticks: 1) }
        XCTAssertEqual(batched, loaded)
        let ledger = batched.passengerLedger(of: a)
        XCTAssertEqual(ledger.released, 5)
        XCTAssertEqual(ledger.arrived, 5)
        XCTAssertEqual(ledger.waiting + ledger.riding + ledger.overflowed + ledger.abandoned, 0)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(batched)), batched)
    }

    func testRemovingTheWalkedToLineAbandonsAtTheOrigin() throws {
        var world = try world()
        let journey = try XCTUnwrap(PassengerJourney(origin: a, route: XCTUnwrap(world.passengerRoutes(from: a, to: c).first)))
        world.passengers[0].release(5, along: journey, at: GameTime(minutes: -1))
        try world.removeLine(LineID(rawValue: 2))
        let ledger = world.passengerLedger(of: a)
        XCTAssertEqual(ledger.abandoned, 5)
        XCTAssertEqual(ledger.waiting, 0)
    }

    func testNetworkDemandWalksAndBatchMatchesMinuteSteps() throws {
        var batched = try world()
        try batched.setStationDemand(a, to: StationDemand(kind: .residential, dailyTrips: 2_000))
        try batched.setStationDemand(c, to: StationDemand(kind: .office, dailyTrips: 2_000))
        var stepped = batched
        try batched.advance(ticks: 90)
        for _ in 0..<90 { try stepped.advance(ticks: 1) }
        XCTAssertEqual(batched, stepped)
        let ledger = batched.passengerLedger(of: a)
        XCTAssertGreaterThan(ledger.released, 0)
        XCTAssertGreaterThan(ledger.arrived, 0)
        XCTAssertEqual(ledger.released,
            ledger.waiting + ledger.riding + ledger.arrived + ledger.overflowed + ledger.abandoned)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(batched)), batched)
    }

    func testASaveWithAJourneyOutOfWalkingReachIsRefused() throws {
        var world = try world()
        let route = try XCTUnwrap(world.passengerRoutes(from: a, to: c).first)
        world.passengers[0].release(5, along: try XCTUnwrap(PassengerJourney(origin: a, route: route)), at: GameTime(minutes: -1))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(world)
        XCTAssertNoThrow(try JSONDecoder().decode(GameWorld.self, from: data))
        // Move the walked-to station 500 m away in the save's text.
        var json = try XCTUnwrap(String(data: data, encoding: .utf8))
        let point = TestLine.centre(5, 1)
        let moved = #"{"x":\#(point.x + 500 * 64),"y":\#(point.y)}"#
        let original = #"{"x":\#(point.x),"y":\#(point.y)}"#
        XCTAssertEqual(json.components(separatedBy: original).count, 2, "The station's point appears once")
        json = json.replacingOccurrences(of: original, with: moved)
        XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: Data(json.utf8)))
    }
}
