import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1258: the tiles at the top of a line's page and its badge.
final class LineDetailMetricsTests: XCTestCase {
    private func week(trips: Int64, late: Int64) throws -> WeeklyPunctuality {
        var tally = LineTally()
        tally.trips = trips
        tally.lateTrips = late
        return try XCTUnwrap(WeeklyPunctuality(records: [LineDay(day: 0, tally: tally)], settledDay: 1))
    }

    func testAPassengerLineShowsFourTilesInTheAndroidOrder() throws {
        let metrics = LineDetailMetrics(
            isFreight: false, closed: false, assigned: 5, running: 3, headway: 8,
            report: nil, punctuality: try week(trips: 100, late: 4), in: .english
        )
        XCTAssertEqual(metrics.tiles.map(\.id), ["line.metric.headway", "line.metric.trains", "line.metric.riders", "line.metric.punctuality"])
        XCTAssertEqual(metrics.tiles.map(\.value), ["8 min", "3 / 5", "—", "96%"])
        XCTAssertEqual(metrics.tiles[3].tone, .good)
        XCTAssertEqual(try XCTUnwrap(metrics.tiles[3].fraction), 0.96, accuracy: 0.0001)
        XCTAssertEqual(metrics.health, .onTime)
    }

    func testAFreightLineShowsNoRidersOrPunctuality() throws {
        let metrics = LineDetailMetrics(
            isFreight: true, closed: false, assigned: 2, running: 0, headway: nil,
            report: nil, punctuality: try week(trips: 100, late: 50), in: .traditionalChinese
        )
        XCTAssertEqual(metrics.tiles.map(\.title), ["班距", "運行中列車"])
        XCTAssertEqual(metrics.tiles.map(\.value), ["—", "0 / 2"])
        XCTAssertNil(metrics.health)
    }

    func testPunctualityTonesFollowTheAndroidThresholds() throws {
        XCTAssertEqual(LineDetailMetrics.tone(ofPunctuality: 900), .good)
        XCTAssertEqual(LineDetailMetrics.tone(ofPunctuality: 899), .warning)
        XCTAssertEqual(LineDetailMetrics.tone(ofPunctuality: 750), .warning)
        XCTAssertEqual(LineDetailMetrics.tone(ofPunctuality: 749), .bad)
        let late = LineDetailMetrics(
            isFreight: false, closed: false, assigned: 1, running: 1, headway: 20,
            report: nil, punctuality: try week(trips: 100, late: 30), in: .english
        )
        XCTAssertEqual(late.health, .delayed)
        XCTAssertEqual(late.tiles[3].tone, .bad)
        let some = LineDetailMetrics(
            isFreight: false, closed: false, assigned: 1, running: 1, headway: 20,
            report: nil, punctuality: try week(trips: 100, late: 20), in: .english
        )
        XCTAssertEqual(some.health, .minorDelay)
    }

    func testAClosedLineSaysSoAndNoCountIsAnEmDash() {
        let metrics = LineDetailMetrics(
            isFreight: false, closed: true, assigned: 0, running: 0, headway: nil,
            report: nil, punctuality: nil, in: .english
        )
        XCTAssertEqual(metrics.health, .closed)
        XCTAssertEqual(metrics.health?.text(in: .traditionalChinese), "已收班")
        XCTAssertEqual(metrics.tiles[3].value, "—")
        XCTAssertNil(metrics.tiles[3].fraction)
        XCTAssertEqual(metrics.tiles[3].tone, .plain)
    }

    func testAWorldLineReadsItsTrains() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 1_000_000, speed: .x10)
        let track = TestLine(tiles: 7, row: 1)
        try track.build(in: &world)
        let alpha = try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        let beta = try track.buildStation(named: "Beta", beside: 5, at: 0, in: &world)
        let main = try world.createLine(named: "Main", stops: [alpha, beta]).id
        let train = try world.purchaseTrain(named: "T1")
        try world.placeTrain(train.id, at: track.at(1, facingEast: true))
        try world.assignTrain(train.id, to: main)
        let metrics = try XCTUnwrap(world.lineDetailMetrics(main, headway: 6, at: world.clock.now, in: .english))
        XCTAssertEqual(metrics.tiles.map(\.value).prefix(2), ["6 min", "0 / 1"])
        XCTAssertNil(world.lineDetailMetrics(LineID(rawValue: 99), headway: nil, at: world.clock.now, in: .english))
    }
}
