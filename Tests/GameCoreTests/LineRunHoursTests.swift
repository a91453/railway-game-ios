import Foundation
@testable import GameCore
import XCTest

/// Decision 1150, later (save version 120): a line with a real timetable
/// (decision 133) sends only the runs from its first train to its last
/// (``LineRunHours``); the runs before and after are left out, and every
/// run it sends keeps its own times.
final class LineRunHoursTests: XCTestCase {
    private let track = TestLine(tiles: 7)
    private let alpha = StationID(rawValue: 1)
    private let beta = StationID(rawValue: 2)
    private let gamma = StationID(rawValue: 3)
    private let main = LineID(rawValue: 1)
    private let blue = TrainID(rawValue: 1)

    /// Alpha → Gamma leaving at 00:10, and back from Gamma at 00:30.
    private let out = LineRun(from: 0, to: 2, times: [
        LineRunTime(arrival: 600, departure: 600), LineRunTime(arrival: 900, departure: 960), LineRunTime(arrival: 1_200, departure: 1_200),
    ])
    private let back = LineRun(from: 2, to: 0, times: [
        LineRunTime(arrival: 1_800, departure: 1_800), LineRunTime(arrival: 2_100, departure: 2_160), LineRunTime(arrival: 2_400, departure: 2_400),
    ])
    /// Only the run out.
    private let outOnly = LineRunHours(first: 0, last: 600)

    /// Alpha, Beta and Gamma on a straight track, the line Main calling at
    /// all three with the runs out and back, and the train Blue at Alpha.
    private func world() throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 8_192, height: 4_096), economy: fixtureEconomy(balance: 1_000_000, costs: testCosts))
        try track.build(in: &world)
        try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        try track.buildStation(named: "Beta", beside: 3, at: 0, in: &world)
        try track.buildStation(named: "Gamma", beside: 5, at: 0, in: &world)
        _ = try world.createLine(named: "Main", stops: [alpha, beta, gamma])
        try world.setLineServiceWindow(main, to: .allDay)
        _ = try world.purchaseTrain(named: "Blue")
        try world.placeTrain(blue, at: track.at(1, facingEast: true))
        try world.setTrainMovementRate(blue, to: 1_024)
        try world.assignTrain(blue, to: main)
        try world.setLineRuns(main, to: [out, back])
        world.setSpeed(.normal)
        return world
    }

    func testTheRunsAfterTheLastTrainAreNotSent() throws {
        var world = try world()
        try world.setLineRunHours(main, to: outOnly)
        XCTAssertEqual(world.line(id: main)?.runHours, outOnly)
        try world.advance(ticks: 90)
        // The run out went at its time; the run back never does.
        XCTAssertEqual(world.line(id: main)?.runDays, [0, nil])
        XCTAssertEqual(world.stationsStoppedAt(by: blue), [gamma])
        XCTAssertNil(world.train(id: blue)?.execution)
        XCTAssertEqual(world.line(id: main)?.dueRuns(at: GameTime(seconds: 1_800)).map(\.run), [])

        // Every run again: the next day's run back is due once more.
        try world.setLineRunHours(main, to: nil)
        XCTAssertNil(world.line(id: main)?.runHours)
        XCTAssertEqual(world.line(id: main)?.dueRuns(at: GameTime(seconds: 86_400 + 1_800)).map(\.run), [0, 1])
    }

    func testTheRunsBeforeTheFirstTrainAreNotSent() throws {
        var world = try world()
        try world.setLineRunHours(main, to: LineRunHours(first: 1_800, last: 1_800))
        try world.advance(ticks: 90)
        // No train was sent: the run back needs one at Gamma.
        XCTAssertEqual(world.line(id: main)?.runDays, [nil, nil])
        XCTAssertEqual(world.stationsStoppedAt(by: blue), [alpha])
    }

    /// Advancing many minutes at once still matches minute by minute. Blue
    /// stays at Gamma, where the run back would have taken it, so the run
    /// out finds no train at Alpha the next days: hours leave the trains
    /// where the last run sent ends them.
    func testIdleMinutesAreSkippedExactly() throws {
        var once = try world()
        try once.setLineRunHours(main, to: outOnly)
        var stepwise = once
        try once.advance(ticks: 3_000)
        for _ in 0..<3_000 { try stepwise.advance(ticks: 1) }
        XCTAssertEqual(once, stepwise)
        XCTAssertEqual(once.line(id: main)?.runDays, [0, nil])
    }

    func testBadHoursAreRefusedAndChangeNothing() throws {
        let world = try world()
        func refuses(_ id: LineID, _ hours: LineRunHours?, in world: GameWorld, _ expected: GameError) {
            var copy = world
            XCTAssertThrowsError(try copy.setLineRunHours(id, to: hours)) { XCTAssertEqual($0 as? GameError, expected) }
            XCTAssertEqual(copy, world)
        }
        refuses(LineID(rawValue: 9), outOnly, in: world, .unknownLine(LineID(rawValue: 9)))
        refuses(main, LineRunHours(first: 700, last: 600), in: world, .invalidServiceWindow)
        refuses(main, LineRunHours(first: -1, last: 600), in: world, .invalidServiceWindow)
        refuses(main, LineRunHours(first: 0, last: LineRun.latestSecond), in: world, .invalidServiceWindow)
        refuses(main, LineRunHours(first: 3_000, last: 4_000), in: world, .invalidServiceWindow)
        var plain = world
        try plain.setLineRuns(main, to: [])
        refuses(main, outOnly, in: plain, .invalidLineRuns)
    }

    /// New stops end the runs and their hours; a timetable laid again
    /// keeps them while they keep one of its runs.
    func testTheHoursGoWithTheRuns() throws {
        var world = try world()
        try world.setLineRunHours(main, to: outOnly)
        var again = world
        try again.setLineRuns(main, to: [out, back])
        XCTAssertEqual(again.line(id: main)?.runHours, outOnly)
        try again.setLineRuns(main, to: [back])
        XCTAssertNil(again.line(id: main)?.runHours)
        var stops = world
        try stops.setLineStops(main, to: [alpha, gamma])
        XCTAssertNil(stops.line(id: main)?.runHours)
        let copy = try world.duplicateLine(main, named: "Copy")
        XCTAssertEqual(world.line(id: copy.id)?.runHours, outOnly)
    }

    func testTheHoursAreSavedOnlyWhenSet() throws {
        var world = try world()
        let plain = String(decoding: try JSONEncoder().encode(SavedGame(world: world)), as: UTF8.self)
        XCTAssertFalse(plain.contains("runHours"))
        try world.setLineRunHours(main, to: outOnly)
        let data = try JSONEncoder().encode(SavedGame(world: world))
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("runHours"))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: data).world, world)
        for hours in [["first": 700, "last": 600], ["first": 0, "last": Int(LineRun.latestSecond)]] {
            var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            var saved = try XCTUnwrap(object["world"] as? [String: Any])
            var lines = try XCTUnwrap(saved["lines"] as? [[String: Any]])
            lines[0]["runHours"] = hours
            saved["lines"] = lines
            object["world"] = saved
            XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: object)), "\(hours)")
        }
    }

    /// The fixture: Main sending only its run out, run a day and a little.
    func testTheVersion120SaveKeepsItsRunHours() throws {
        var world = try world()
        try world.setLineRunHours(main, to: outOnly)
        try world.advance(ticks: 1_442)

        // The file is version 120's, whatever this build writes: never
        // written again under a later version's name.
        let url = SavedGameTests.fixtures.appendingPathComponent("v120-line-run-hours.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["LINE_RUN_HOURS_SAVE_NEW"] != nil, SavedGame.currentVersion == 120 {
            try encoder.encode(SavedGame(world: world)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"saveVersion\" : 120"), "the fixture is a version 120 save")
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded.line(id: main)?.runHours, outOnly)
        XCTAssertEqual(loaded.line(id: main)?.runDays, [0, nil])
        // It runs on as the game it was saved from.
        try loaded.advance(ticks: 1_440)
        try world.advance(ticks: 1_440)
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(try encoder.encode(SavedGame(world: loaded)), try encoder.encode(SavedGame(world: world)))
    }
}
