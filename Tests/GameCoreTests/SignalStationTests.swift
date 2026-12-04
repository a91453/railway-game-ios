import Foundation
@testable import GameCore
import XCTest

/// Decision 1153: a signal station, where a line's trains stop only to turn
/// back (or wait) and no passenger boards, alights, changes or arrives.
final class SignalStationTests: XCTestCase {
    private let a = StationID(rawValue: 1), b = StationID(rawValue: 2), c = StationID(rawValue: 3)

    // MARK: - The command

    func testASignalStationIsClosedAndStaysClosed() throws {
        var (world, _, _, _) = try TurnbackTests.switchback()
        try world.setStationSignal(b, to: true)
        let station = try XCTUnwrap(world.station(id: b))
        XCTAssertTrue(station.isSignal)
        XCTAssertEqual(station.operationMode, .closed)
        XCTAssertThrowsGameError(try world.setStationOperationMode(b, to: .normalFlow), .stationIsSignal(b))
        XCTAssertThrowsGameError(try world.setStationOperationMode(b, to: .flowControl), .stationIsSignal(b))
        XCTAssertNoThrow(try world.setStationOperationMode(b, to: .closed), "asking for the mode it has changes nothing")
        XCTAssertThrowsGameError(try world.buildStationCommerce(at: b), .stationIsSignal(b))
        XCTAssertThrowsGameError(try world.expandStation(at: b), .stationIsSignal(b))
        XCTAssertThrowsGameError(try world.setStationDepot(b, to: true), .stationIsSignal(b))
        // Asked again, nothing changes.
        let before = world
        try world.setStationSignal(b, to: true)
        XCTAssertEqual(world, before)
        // Made ordinary again, it is open.
        try world.setStationSignal(b, to: false)
        XCTAssertFalse(try XCTUnwrap(world.station(id: b)).isSignal)
        XCTAssertEqual(world.station(id: b)?.operationMode, .normalFlow)
        XCTAssertNoThrow(try world.setStationOperationMode(b, to: .flowControl))
        XCTAssertThrowsGameError(try world.setStationSignal(StationID(rawValue: 99), to: true), .unknownStation(StationID(rawValue: 99)))
    }

    func testOnlyAPlainStationBecomesASignalStation() throws {
        var (world, _, _, _) = try TurnbackTests.switchback()
        let spare = try world.buildStation(named: "Spare", at: PlanPoint(x: 20_000, y: 10_000)).id
        try world.setStationDepot(spare, to: true)
        XCTAssertThrowsGameError(try world.setStationSignal(spare, to: true), .stationIsDepot(spare))
        try world.setStationDepot(spare, to: false)
        world.economy = GameEconomy(balance: 1_000_000_000, costs: world.economy.costs)
        try world.buildStationCommerce(at: spare)
        XCTAssertThrowsGameError(try world.setStationSignal(spare, to: true), .stationHasCommerce(spare))
        XCTAssertFalse(try XCTUnwrap(world.station(id: spare)).isSignal)
        try world.demolishStationCommerce(at: spare)
        try world.setStationSignal(spare, to: true)
        XCTAssertTrue(try XCTUnwrap(world.station(id: spare)).isSignal)
    }

    func testASignalStationHasNoTransfers() throws {
        var (world, _, _, _) = try TurnbackTests.switchback()
        world.setRealTransfers(true)
        try world.setTransfers([b: 2])
        XCTAssertEqual(world.station(id: b)?.transferPoints, 2)
        try world.setStationSignal(b, to: true)
        XCTAssertEqual(world.station(id: b)?.transferPoints, 0)
        XCTAssertThrowsGameError(try world.setTransfers([b: 1]), .invalidStationDemand)
        XCTAssertNoThrow(try world.setTransfers([b: 0]))
    }

    // MARK: - Trains and passengers

    /// The switchback A–C–B, its line calling A, B, C, with B a signal
    /// station: the train still turns back there (decision 63), and the
    /// riders from A to C ride on through it; nobody boards, alights or
    /// waits at B.
    func testTrainsTurnBackAtASignalStationAndRidersRideOn() throws {
        var (world, _, line, train) = try TurnbackTests.switchback()
        for station in [a, b, c] {
            try world.setStationDemand(station, to: StationDemand(kind: .office, dailyTrips: 0))
        }
        try world.setStationSignal(b, to: true)
        let service = try XCTUnwrap(world.lines.first { $0.id == line })
        XCTAssertEqual(world.journey(of: service, service: 0)?.intermediateTurnbacks, [1, 3])
        let record = try XCTUnwrap(world.passengers.firstIndex { $0.station == a })
        world.passengers[record].release(5, to: c, along: PassengerTrip(line: line, direction: .outbound), at: .zero)
        var calledAtB = false
        for _ in 0..<3_600 {
            try world.advance(ticks: 1)
            if case .waitingAtStop(1, _)? = world.train(id: train)?.execution {
                calledAtB = true
                XCTAssertEqual(world.riderCount(of: train), 5, "the riders stay on at the signal station")
            }
            XCTAssertEqual(world.passengerLedger(of: b).waiting, 0)
            if world.passengerLedger(of: a).arrived == 5 { break }
        }
        XCTAssertTrue(calledAtB, "the train stops at the signal station")
        XCTAssertEqual(world.passengerLedger(of: a).arrived, 5)
        XCTAssertEqual(world.passengerLedger(of: a).abandoned, 0)
        XCTAssertEqual(world.passengerLedger(of: b).released, 0)
        XCTAssertNil(world.riderProblem())
        XCTAssertNil(world.passengerProblem())
    }

    // MARK: - Saving

    func testASignalStationIsSavedAsOne() throws {
        var (world, _, _, _) = try TurnbackTests.switchback()
        try world.setStationSignal(b, to: true)
        let data = try JSONEncoder().encode(world)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertEqual(text.components(separatedBy: #""signal":true"#).count, 2, "only the signal station is written with it")
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: data), world)
    }

    func testAStationOfAnotherFormIsRefused() throws {
        func decode(_ json: String) throws -> Station {
            try JSONDecoder().decode(Station.self, from: Data(json.utf8))
        }
        let point = #""point":{"x":10,"y":10}"#
        XCTAssertTrue(try decode(#"{"id":1,"name":"S",\#(point),"signal":true,"operationMode":"closed"}"#).isSignal)
        XCTAssertFalse(try decode(#"{"id":1,"name":"S",\#(point)}"#).isSignal)
        for bad in [
            #""signal":false"#,
            #""signal":true"#,
            #""signal":true,"operationMode":"flowControl""#,
            #""signal":true,"operationMode":"closed","depot":true"#,
            #""signal":true,"operationMode":"closed","commerce":"convenienceStore""#,
        ] {
            XCTAssertThrowsError(try decode(#"{"id":1,"name":"S",\#(point),\#(bad)}"#), bad)
        }
    }

    /// The version 122 fixture: the switchback with B a signal station,
    /// run a while with riders from A to C.
    func testTheVersion122SaveKeepsItsSignalStation() throws {
        var (world, _, line, _) = try TurnbackTests.switchback()
        for station in [a, b, c] {
            try world.setStationDemand(station, to: StationDemand(kind: .office, dailyTrips: 0))
        }
        try world.setStationSignal(b, to: true)
        let record = try XCTUnwrap(world.passengers.firstIndex { $0.station == a })
        world.passengers[record].release(5, to: c, along: PassengerTrip(line: line, direction: .outbound), at: .zero)
        try world.advance(ticks: 120)

        // The file is version 122's, whatever this build writes: never
        // written again under a later version's name.
        let url = SavedGameTests.fixtures.appendingPathComponent("v122-signal-station.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["SIGNAL_STATION_SAVE_NEW"] != nil, SavedGame.currentVersion == 122 {
            try encoder.encode(SavedGame(world: world)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"saveVersion\" : 122"), "the fixture is a version 122 save")
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded.stations.map(\.isSignal), [false, true, false])
        XCTAssertEqual(loaded.station(id: b)?.operationMode, .closed)
        // It runs on as the game it was saved from.
        try loaded.advance(ticks: 3_000)
        try world.advance(ticks: 3_000)
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(loaded.passengerLedger(of: a).arrived, 5)
    }
}
