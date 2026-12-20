import GameCore
@testable import GamePresentation
import XCTest

final class StationDepartureBoardAdvisorTests: XCTestCase {
    private typealias Board = StationDepartureBoardAdvisor

    private func route(_ names: [String]) throws -> (GameWorld, ServiceLine) {
        var world = try makeWorld(width: 32_768, balance: 1_000_000)
        var stops: [StationID] = []
        for (index, name) in names.enumerated() {
            let point = PlanPoint(x: Int64(index + 1) * 4_096, y: 2_048)
            stops.append(try world.buildStation(named: name, at: point).id)
        }
        let line = try world.createLine(named: "Rail", stops: stops)
        return (world, line)
    }

    private func times(_ start: Int64, count: Int) -> [LineRunTime] {
        (0..<count).map { index in
            let arrival = start + Int64(index) * 600
            return LineRunTime(arrival: arrival, departure: index == 0 ? arrival : arrival + 90)
        }
    }

    func testOnlyOpenHighSpeedPassengerStationsHaveABoard() throws {
        let (original, line) = try route(["A", "B"])
        var world = original
        let a = line.stops[0]
        XCTAssertNil(Board(world: world, station: a, language: .english))
        try world.setLinePerformance(line.id, to: .highSpeed)
        let board = try XCTUnwrap(Board(world: world, station: a, language: .english))
        XCTAssertEqual(board.title, "High-speed rail departures")
        XCTAssertTrue(board.rows(.westbound).isEmpty)
        XCTAssertTrue(board.rows(.eastbound).isEmpty)
        try world.setStationOperationMode(a, to: .closed)
        XCTAssertNil(Board(world: world, station: a, language: .english))
        world.enableFreight()
        try world.setLineFreight(line.id, to: true)
        XCTAssertNil(Board(world: world, station: line.stops[1], language: .english))
    }

    func testCorridorNameNeedsARealMapAndMatchingRegionAndAddsNoFictitiousRuns() throws {
        let (original, line) = try route(["博多", "小倉"])
        var world = original
        let station = line.stops[0]
        XCTAssertNil(Board(world: world, station: station, region: .fukuoka, language: .japanese))
        world.setGeoAnchor(GeoAnchor(latitude: 335_900_000, longitude: 1_304_200_000))
        XCTAssertNil(Board(world: world, station: station, region: .jpKansai, language: .japanese))
        let board = try XCTUnwrap(Board(world: world, station: station, region: .fukuoka, language: .japanese))
        XCTAssertEqual(board.title, "新幹線の発車案内")
        XCTAssertTrue(board.rows(.eastbound).isEmpty)
        XCTAssertTrue(board.rows(.westbound).isEmpty)
    }

    func testBothDirectionsUseDeparturesNotArrivalsAndDoNotChangeWorld() throws {
        let (original, line) = try route(["A", "B", "C"])
        var world = original
        try world.setLinePerformance(line.id, to: .highSpeed)
        try world.setLineRuns(line.id, to: [
            LineRun(from: 0, to: 2, times: times(600, count: 3)),
            LineRun(from: 2, to: 0, times: times(900, count: 3)),
            LineRun(from: 0, to: 2, times: times(300, count: 2), passes: [1]),
            LineRun(from: 0, to: 1, times: times(480, count: 2)),
        ])
        let before = world
        let board = try XCTUnwrap(Board(world: world, station: line.stops[1], language: .traditionalChinese))
        let down = board.rows(.westbound)
        let up = board.rows(.eastbound)
        XCTAssertEqual(down.map(\.departureHHMM), ["00:21"])
        XCTAssertEqual(up.map(\.departureHHMM), ["00:26"])
        XCTAssertEqual(down.first?.destination, "往 C")
        XCTAssertEqual(up.first?.destination, "往 A")
        XCTAssertEqual(down.first?.statusText, "準點")
        XCTAssertEqual(down.first?.platform, "月台未定")
        XCTAssertEqual(try XCTUnwrap(down.first).trainNumber % 2, 1)
        XCTAssertEqual(try XCTUnwrap(up.first).trainNumber % 2, 0)
        XCTAssertEqual(board.down, "下行")
        XCTAssertEqual(board.up, "上行")
        XCTAssertEqual(world, before)
    }

    func testRunHoursAndWeekdaysDoNotRenumberTheRemainingDeparture() throws {
        let (original, line) = try route(["A", "B"])
        var world = original
        try world.setLinePerformance(line.id, to: .highSpeed)
        try world.setLineRuns(line.id, to: [
            LineRun(from: 0, to: 1, times: times(300, count: 2)),
            LineRun(from: 0, to: 1, times: times(600, count: 2), days: 1), // Sunday only
            LineRun(from: 0, to: 1, times: times(900, count: 2)),
        ])
        let first = try XCTUnwrap(Board(world: world, station: line.stops[0], language: .english))
        XCTAssertEqual(first.rows(.westbound).map(\.departureHHMM), ["00:05", "00:15"])
        try world.setLineRunHours(line.id, to: LineRunHours(first: 600, last: 900))
        let later = try XCTUnwrap(Board(world: world, station: line.stops[0], language: .english))
        XCTAssertEqual(later.rows(.westbound), Array(first.rows(.westbound).suffix(1)))
    }

    func testSanyoUsesCorridorOrderAndNamesInAllThreeLanguages() throws {
        let (original, line) = try route(["博多", "小倉", "新下関", "厚狭", "新山口", "徳山", "新岩国"])
        var world = original
        try world.setLineRuns(line.id, to: [
            LineRun(from: 0, to: 6, times: times(300, count: 7)),
            LineRun(from: 6, to: 0, times: times(600, count: 7)),
        ])
        try world.recordLineAcquisition(line: line.id, realLine: "sanyoshinkansen:SY", dailyRiders: 0)
        for (language, title, kind, number, destination, status) in [
            (DisplayLanguage.english, "Shinkansen departures", "Kodama", "830", "To Shin-Iwakuni", "On time"),
            (.traditionalChinese, "新幹線發車資訊", "回聲", "830 號", "往 新岩國", "準點"),
            (.japanese, "新幹線の発車案内", "こだま", "830 号", "新岩国行き", "定刻"),
        ] {
            let board = try XCTUnwrap(Board(world: world, station: line.stops[0], language: language))
            XCTAssertEqual(board.title, title)
            XCTAssertEqual(board.initialDirection, .eastbound)
            let row = try XCTUnwrap(board.rows(.eastbound).first)
            XCTAssertEqual(row.service, kind)
            XCTAssertEqual(row.numberText, number)
            XCTAssertEqual(row.destination, destination)
            XCTAssertEqual(row.statusText, status)
            XCTAssertEqual(row.departureHHMM, "00:05")
            let other = try XCTUnwrap(Board(world: world, station: line.stops[1], language: language))
            XCTAssertEqual(other.rows(.eastbound).first?.trainNumber, row.trainNumber)
            XCTAssertEqual(other.rows(.westbound).first?.trainNumber, 831)
        }
    }

    func testLiveHighSpeedSetShiftsExpectedSecondsAndKeepsScheduledMinute() throws {
        var world = try makeWorld(balance: 1_000_000, speed: .normal)
        let track = TestLine(tiles: 7, gauge: .shinkansen)
        try track.build(in: &world)
        let a = try track.buildStation(named: "A", beside: 1, at: 1, in: &world)
        let b = try track.buildStation(named: "B", beside: 3, at: 1, in: &world)
        let c = try track.buildStation(named: "C", beside: 5, at: 1, in: &world)
        let train = try world.purchaseTrain(named: "Fast", as: .highSpeed).id
        try world.placeTrain(train, at: track.at(1, facingEast: true))
        try world.setTrainTimetable(train, to: [
            ScheduledStop(station: a, arrival: .zero, departure: GameTime(seconds: 45)),
            ScheduledStop(station: b, arrival: GameTime(minutes: 10), departure: GameTime(minutes: 11)),
            ScheduledStop(station: c, arrival: GameTime(minutes: 20), departure: GameTime(minutes: 21)),
        ])
        try world.advance(ticks: 6)
        try world.startTrainService(train)
        XCTAssertEqual(world.lateness(of: train), 315)
        let before = world
        for (language, text) in [(DisplayLanguage.english, "Delayed +5 min"),
                                 (.traditionalChinese, "誤點 +5 分"), (.japanese, "遅れ +5分")] {
            let board = try XCTUnwrap(Board(world: world, station: b, language: language))
            let row = try XCTUnwrap(board.rows(.westbound).first)
            XCTAssertEqual(row.scheduledSeconds, 660)
            XCTAssertEqual(row.expectedSeconds, 975)
            XCTAssertEqual(row.departureHHMM, "00:11")
            XCTAssertEqual(row.status, .delayed(minutes: 5))
            XCTAssertEqual(row.statusText, text)
        }
        let origin = try XCTUnwrap(Board(world: world, station: a, language: .traditionalChinese))
        XCTAssertEqual(origin.rows(.westbound).first?.statusText, "即將發車")
        XCTAssertEqual(world, before)
    }

    func testDepartedRequiresAnActualDepartureAndExpiresAfterOneMinute() throws {
        var world = DemoWorld.make(in: .english)
        let line = try XCTUnwrap(world.lines.first)
        try world.setLinePerformance(line.id, to: .highSpeed)
        let train = try XCTUnwrap(line.trains.first)
        world.setSpeed(.x10)
        for _ in 0..<300 {
            try world.advance(ticks: 1)
            if world.train(id: train)?.times?.departure != nil { break }
        }
        let left = try XCTUnwrap(world.train(id: train)?.times?.departure)
        try world.advance(ticks: 1)
        let board = try XCTUnwrap(Board(world: world, station: line.stops[0], language: .japanese))
        let row = try XCTUnwrap(board.rows(.westbound).first)
        XCTAssertEqual(row.expectedSeconds, left.seconds)
        XCTAssertEqual(row.statusText, "発車済")
        try world.advance(ticks: 60)
        let later = try XCTUnwrap(Board(world: world, station: line.stops[0], language: .japanese))
        XCTAssertFalse(later.rows(.westbound).contains { $0.id == row.id })
    }

    func testMayApplyMatchesEligibilityAcrossHighSpeedCorridorNormalAndIndependentCases() throws {
        var (world, line) = try route(["A", "B"])
        let a = line.stops[0]
        let b = line.stops[1]
        XCTAssertFalse(Board.mayApply(world: world, station: a))
        XCTAssertNil(Board(world: world, station: a, language: .english))

        try world.setLinePerformance(line.id, to: .highSpeed)
        XCTAssertTrue(Board.mayApply(world: world, station: a))
        XCTAssertNotNil(Board(world: world, station: a, language: .english))

        try world.setStationOperationMode(a, to: .closed)
        XCTAssertFalse(Board.mayApply(world: world, station: a))
        XCTAssertNil(Board(world: world, station: a, language: .english))

        world.enableFreight()
        try world.setLineFreight(line.id, to: true)
        XCTAssertFalse(Board.mayApply(world: world, station: b))
        XCTAssertNil(Board(world: world, station: b, language: .english))

        // Real Shinkansen corridor station matches only on a real map of the same region.
        var (hakataWorld, hakataLine) = try route(["博多", "小倉"])
        let hakata = hakataLine.stops[0]
        XCTAssertFalse(Board.mayApply(world: hakataWorld, station: hakata, region: .fukuoka))
        hakataWorld.setGeoAnchor(GeoAnchor(latitude: 335_900_000, longitude: 1_304_200_000))
        XCTAssertFalse(Board.mayApply(world: hakataWorld, station: hakata, region: .jpKansai))
        XCTAssertTrue(Board.mayApply(world: hakataWorld, station: hakata, region: .fukuoka))

        // Independent running high-speed train calling at a station qualifies until stopped.
        var ind = try makeWorld(balance: 1_000_000, speed: .normal)
        let track = TestLine(tiles: 5, gauge: .shinkansen)
        try track.build(in: &ind)
        let s1 = try track.buildStation(named: "S1", beside: 1, at: 1, in: &ind)
        let s2 = try track.buildStation(named: "S2", beside: 3, at: 1, in: &ind)
        let train = try ind.purchaseTrain(named: "Solo", as: .highSpeed).id
        try ind.placeTrain(train, at: track.at(1, facingEast: true))
        try ind.setTrainTimetable(train, to: [
            ScheduledStop(station: s1, arrival: .zero, departure: GameTime(seconds: 60)),
            ScheduledStop(station: s2, arrival: GameTime(minutes: 10), departure: GameTime(minutes: 11)),
        ])
        XCTAssertFalse(Board.mayApply(world: ind, station: s1))
        try ind.startTrainService(train)
        XCTAssertTrue(Board.mayApply(world: ind, station: s1))
        XCTAssertNotNil(Board(world: ind, station: s1, language: .english))
    }
}
