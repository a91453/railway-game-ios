@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1312. A tap may come well after the map worked out the alert.
@MainActor
final class MapAlertActionsTests: XCTestCase {
    private func alert(_ kind: MapAlert.Kind, at station: Int? = nil) -> MapAlert {
        MapAlert(kind: kind, station: station.map { StationID(rawValue: $0) }, location: TestLine.centre(station ?? 0, 0))
    }

    func testFullWinsInEitherOrderWithoutSwallowingOtherCausesAtTheStation() {
        let crowded = alert(.crowded(waiting: 500), at: 1)
        let full = alert(.full(waiting: 1_000), at: 1)
        let other = alert(.crowded(waiting: 500), at: 2)
        let line = alert(.lineWithoutTrains(LineID(rawValue: 1)), at: 1)
        let freight = alert(.materialsShort, at: 1)
        XCTAssertEqual(full.id, crowded.id)
        let input = [crowded, other, freight, line, full, line]
        let state = MapAlertReadState()
        XCTAssertEqual(state.ordered(input), [full, line, other, freight])
        XCTAssertEqual(state.ordered(input.reversed()), [full, line, other, freight])
    }

    func testSeverityThenUnreadThenNumericSubjectRegardlessOfInputOrAnchor() {
        let stuck = alert(.trainStuck(TrainID(rawValue: 8)))
        let full = alert(.full(waiting: 900), at: 5)
        let first = alert(.lineWithoutTrains(LineID(rawValue: 1)), at: 1)
        let second = alert(.lineWithoutTrains(LineID(rawValue: 2)), at: 3)
        let tenth = alert(.lineWithoutTrains(LineID(rawValue: 10)), at: 2)
        var reads = MapAlertReadState()
        reads.markRead(first.id)
        reads.markRead(stuck.id)
        let expected = [stuck, full, second, tenth, first]
        for i in expected.indices {
            let rotated = Array(expected[i...] + expected[..<i])
            XCTAssertEqual(reads.ordered(rotated), expected)
            XCTAssertEqual(reads.ordered(rotated.reversed()), expected)
        }
    }

    func testOnlyAnEndedIncidentBecomesUnreadAgain() {
        let crowd = alert(.crowded(waiting: 500), at: 1)
        let full = alert(.full(waiting: 1_000), at: 1)
        let train = alert(.trainStuck(TrainID(rawValue: 4)))
        let moved = MapAlert(kind: train.kind, station: nil, location: TestLine.centre(5, 1))
        var reads = MapAlertReadState()
        reads.markRead(crowd.id)
        reads.markRead(train.id)
        XCTAssertFalse(MapAlertReadState().isRead(train.id), "a different session")
        reads.reconcile(with: [full, moved])
        XCTAssertTrue(reads.isRead(full.id))
        XCTAssertTrue(reads.isRead(moved.id))
        reads.reconcile(with: [moved])
        reads.reconcile(with: [full, moved])
        XCTAssertFalse(reads.isRead(full.id))
        XCTAssertTrue(reads.isRead(train.id))
        reads.reconcile(with: [])
        XCTAssertTrue(reads.isEmpty)
    }

    func testFoldingPreservesOrderAcrossGroupsAndKeepsReadAlertsReachable() {
        let full = alert(.full(waiting: 1_000), at: 1)
        let crowded = alert(.crowded(waiting: 600), at: 1)
        let lineA = alert(.lineWithoutTrains(LineID(rawValue: 1)), at: 2)
        let lineB = alert(.lineWithoutTrains(LineID(rawValue: 2)), at: 1)
        let sight = AttractionID(rawValue: 3)
        let bubbles = [lineB, crowded, lineA, full, alert(.sightWithoutStation(sight))].map {
            MapMarks.Bubble(alert: $0, lineName: nil, trainName: nil, sight: nil, waitReason: nil)
        }
        var reads = MapAlertReadState()
        let initial = reads.arrange(bubbles, markedSights: [sight], limit: 1)
        XCTAssertEqual(initial.onMap.map(\.top.alert), [full])
        XCTAssertEqual(initial.onMap.first?.more, 1)
        XCTAssertEqual(initial.folded.map(\.alert), [lineA, lineB])
        reads.markRead(full.id)
        reads.markRead(lineA.id)
        let after = reads.arrange(bubbles, markedSights: [sight], limit: 5)
        XCTAssertEqual(after.onMap.map(\.top.alert), [lineB])
        XCTAssertEqual(after.folded.map(\.alert), [full, lineA])
    }

    private func emptyLine() throws -> GameWorld {
        var world = try makeWorld(width: 9_216, height: 4_096, balance: 1_000_000)
        let track = TestLine(tiles: 9)
        try track.build(in: &world)
        let a = try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        let b = try track.buildStation(named: "Beta", beside: 7, at: 0, in: &world)
        try world.createLine(named: "Main", stops: [a, b])
        return world
    }

    func testStuckTrainJumpFollowsItsLiveHeadAndClearsTheStation() throws {
        var world = try emptyLine()
        let train = try world.purchaseTrain(named: "Express").id
        let alert = MapAlert(kind: .trainStuck(train), station: nil, location: TestLine.centre(2, 1))
        try world.placeTrain(train, at: TestLine(tiles: 9).at(6, facingEast: true))
        let head = try XCTUnwrap(world.bodyPath(of: train).first)
        let session = GameSession(world: world)
        session.selectStation(try XCTUnwrap(world.stations.first?.id))
        let intent = try XCTUnwrap(session.jump(to: alert))
        XCTAssertEqual(intent.target, .train(train))
        XCTAssertEqual(intent.location, PlanPoint(x: head.x, y: head.y))
        XCTAssertNotEqual(intent.location, alert.location)
        XCTAssertEqual(session.tappedTrainID, train)
        XCTAssertEqual(session.followedTrainID, train)
        XCTAssertNil(session.selectedStationID)
        XCTAssertEqual(session.world, world)
    }

    func testBothCrowdingLevelsJumpToRidersAndQuoteTheNextExpansion() throws {
        let world = try emptyLine()
        let station = try XCTUnwrap(world.stations.last)
        let price = try XCTUnwrap(world.nextStationExpansion(of: station.id)?.price)
        for kind in [MapAlert.Kind.crowded(waiting: station.capacity / 2), .full(waiting: station.capacity)] {
            let alert = MapAlert(kind: kind, station: station.id, location: TestLine.centre(0, 0))
            let session = GameSession(world: world)
            let intent = try XCTUnwrap(session.jump(to: alert))
            XCTAssertEqual(intent.target, .station(station.id, .riders))
            XCTAssertEqual(intent.cost, price)
            XCTAssertEqual(intent.cashShortfall, price - world.economy.balance)
            XCTAssertEqual(session.selectedStationID, station.id)
            XCTAssertEqual(session.cameraRequest?.location, station.location)
            XCTAssertEqual(session.world, world)
        }
    }

    func testEmptyLineUsesCurrentFirstStopAndShowsEvenOneCentShortWithoutBorrowing() throws {
        var world = try emptyLine()
        let line = try XCTUnwrap(world.lines.first)
        let alert = try XCTUnwrap(world.mapAlerts().first)
        try world.setLineStops(line.id, to: Array(line.stops.reversed()))
        let price = try XCTUnwrap(world.lineStaffingPlan(line.id, headway: 10)?.cost)
        try world.economy.spend(world.economy.balance - price + 1)
        let session = GameSession(world: world)
        let news = session.news
        let intent = try XCTUnwrap(session.jump(to: alert))
        XCTAssertEqual(intent.target, .line(line.id))
        XCTAssertEqual(intent.location, world.stations.last?.location)
        XCTAssertNotEqual(intent.location, alert.location)
        XCTAssertEqual(session.openedLineID, line.id)
        XCTAssertEqual(intent.cost, price)
        XCTAssertEqual(intent.cashShortfall, 1)
        XCTAssertTrue(try XCTUnwrap(session.message).text.contains(Money(1).centsText(in: .twd)))
        XCTAssertEqual(session.news, news)
        XCTAssertTrue(session.commandLog.entries.isEmpty)
        XCTAssertEqual(session.world, world)

        world.economy.earn(1)
        XCTAssertEqual(alert.navigationIntent(in: world)?.cashShortfall, .zero)
    }

    func testPartlyStaffedLineQuotesOnlyMissingTrainsAndRespectsUnlimitedFunds() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        try world.setTrafficControl(false)
        let id = try XCTUnwrap(world.lines.first?.id)
        try world.setLineTrainsInService(id, to: TrainsInService(peak: 3, offPeak: 2, low: 1))
        let alert = try XCTUnwrap(world.situationAlerts().first { $0.kind == .lineWithoutTrains(id) })
        XCTAssertEqual(alert.fleetShortfall?.buying, 2)
        XCTAssertTrue(alert.text(in: .english, lineName: "Main").contains("1/3"))
        try world.setLineTrainsInService(id, to: TrainsInService(peak: 2, offPeak: 2, low: 1))
        let price = world.purchaseCost(of: nil, cars: 4)
        world.economy.settle(.zero - world.economy.balance - 57)
        let session = GameSession(world: world)
        let before = session.world
        let intent = try XCTUnwrap(session.jump(to: alert))
        XCTAssertEqual(intent.target, .line(id))
        XCTAssertEqual(intent.cost, price)
        XCTAssertEqual(intent.cashShortfall, price + 57)
        XCTAssertTrue(session.commandLog.entries.isEmpty)
        XCTAssertEqual(session.world, before)

        world.setUnlimitedFunds(true)
        XCTAssertEqual(alert.navigationIntent(in: world)?.cashShortfall, .zero)
        try world.setLineTrainsInService(id, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        XCTAssertFalse(world.situationAlerts().contains { $0.id == alert.id })
        XCTAssertNil(alert.navigationIntent(in: world)?.cost, "the old quote is no longer relevant")
    }

    func testFinancialAndFreightJumpsDoNotBuyAnythingOrTakeOutALoan() throws {
        var world = try emptyLine()
        world.economy.settle(.zero - world.economy.balance - 1)
        let session = GameSession(world: world)
        let station = try XCTUnwrap(world.stations.first?.id)
        let line = try XCTUnwrap(world.lines.first?.id)
        let crisis = alert(.insolvency(days: 1), at: station.rawValue)
        let freight = alert(.materialsShort, at: station.rawValue)
        let loss = alert(.lineLosingMoney(line), at: station.rawValue)
        XCTAssertEqual(session.jump(to: crisis)?.target, .loans(station))
        XCTAssertEqual(session.jump(to: freight)?.target, .station(station, .freight))
        XCTAssertEqual(session.jump(to: loss)?.target, .line(line))
        XCTAssertNil(session.message)
        XCTAssertTrue(session.commandLog.entries.isEmpty)
        XCTAssertEqual(session.world, world)
    }

    func testDeletedTargetsLeaveSelectionAndCameraAlone() throws {
        var world = try emptyLine()
        let line = try XCTUnwrap(world.mapAlerts().first)
        let a = try XCTUnwrap(world.stations.first)
        let train = try world.purchaseTrain(named: "Local").id
        let station = MapAlert(kind: .full(waiting: a.capacity), station: a.id, location: a.location)
        let stuck = MapAlert(kind: .trainStuck(train), station: nil, location: a.location)
        try world.removeLine(try XCTUnwrap(world.lines.first?.id))
        try world.removeStation(a.id)
        try world.sellTrain(train)
        let session = GameSession(world: world)
        let b = try XCTUnwrap(world.stations.first)
        session.selectStation(b.id)
        for alert in [line, station, stuck] {
            XCTAssertNil(alert.navigationIntent(in: world))
            XCTAssertNil(session.jump(to: alert))
            XCTAssertFalse(session.respond(to: alert))
            XCTAssertEqual(session.selectedStationID, b.id)
            XCTAssertNil(session.openedLineID)
            XCTAssertNil(session.cameraRequest)
        }
        XCTAssertEqual(session.world, world)
    }
}
