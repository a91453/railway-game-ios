import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// HEALTH-168 (decision 1322): the ledger ``RunAttribution`` keeps for
/// `DepotReturnReportTests`, and what it found in Fukuoka's Kyushu and
/// Sanyo Shinkansen world: the Sanyo trains out of Hakata keep to their
/// own track to Kokura.
@MainActor
final class RunAttributionTests: XCTestCase {
    // MARK: - The counted day

    private func trip(arrival: Int64?, due: Int64, deadhead: Bool = false, interrupted: Bool = false) -> TrainTrip {
        let from = StationID(rawValue: 1), to = StationID(rawValue: 2)
        var trip = TrainTrip(train: TrainID(rawValue: 1), line: LineID(rawValue: 1), from: from, to: to,
                             scheduledDeparture: GameTime(seconds: due - 600), scheduledArrival: GameTime(seconds: due), isDeadhead: deadhead,
                             calls: [TripCall(station: from, arrival: GameTime(seconds: due - 900), departure: GameTime(seconds: due - 600))])
        if let arrival {
            trip.calls.append(TripCall(station: to, arrival: GameTime(seconds: arrival)))
            trip.arrival = GameTime(seconds: arrival)
        }
        trip.isInterrupted = interrupted
        return trip
    }

    /// A trip is the counted day's when its last call falls in the hours
    /// settled into that day, as the line accounts count it: after the
    /// day's first second, up to the next day's first. An empty run, a
    /// trip cut short and one still running are not counted.
    func testATripCountsOnTheDayItsLastCallFallsIn() throws {
        let world = try GameWorld(bounds: WorldBounds(width: 131_072, height: 65_536), economy: GameEconomy(balance: 1_000_000))
        let day = GameTime.secondsPerDay
        let ledger = RunAttribution(counted: 1, world: world)
        XCTAssertFalse(ledger.counts(trip(arrival: day, due: day)), "the first second belongs to the day before")
        XCTAssertTrue(ledger.counts(trip(arrival: day + 1, due: day)))
        XCTAssertTrue(ledger.counts(trip(arrival: 2 * day, due: 2 * day)), "midnight closes the day")
        XCTAssertFalse(ledger.counts(trip(arrival: 2 * day + 1, due: 2 * day)))
        XCTAssertFalse(ledger.counts(trip(arrival: day + 3_600, due: day + 3_600, deadhead: true)))
        XCTAssertFalse(ledger.counts(trip(arrival: day + 3_600, due: day + 3_600, interrupted: true)))
        XCTAssertFalse(ledger.counts(trip(arrival: nil, due: day + 3_600)))
    }

    /// Late is more than five minutes at the last call (decision 207):
    /// 300 seconds is on time, 301 is late.
    func testLateIsMoreThanFiveMinutesAtTheLastCall() {
        let day = GameTime.secondsPerDay
        XCTAssertEqual(trip(arrival: day + 3_900, due: day + 3_600).isLate, false)
        XCTAssertEqual(trip(arrival: day + 3_901, due: day + 3_600).isLate, true)
        XCTAssertNil(trip(arrival: day + 3_901, due: day + 3_600, interrupted: true).isLate)
    }

    /// Over two days of Rovaniemi's two lines: every run sent is paired
    /// with its trip, every line's ledger adds up to its accounts, and the
    /// world watched ends as the world not watched.
    func testTheLedgerAddsUpToTheLineAccounts() throws {
        var world = try TimetableCheckupWorlds.rovaniemi()
        world.setSpeed(.normal)
        var plain = world
        let counted = (world.clock.now.seconds + 51 * 3_600) / GameTime.secondsPerDay - 1
        let end = max(world.clock.now.seconds + 51 * 3_600, RunsNotSent.closed(day: counted, of: world.lines.filter(\.hasRuns)))
        var ledger = RunAttribution(counted: counted, world: world)
        while world.clock.now.seconds < end {
            let before = world
            try world.advance(ticks: 1)
            ledger.observe(world, before: before)
        }
        while plain.clock.now.seconds < end { try plain.advance(ticks: 1) }
        XCTAssertEqual(world, plain, "watching changes nothing")
        XCTAssertTrue(ledger.unpaired.isEmpty, "\(ledger.unpaired)")
        XCTAssertFalse(ledger.sent.isEmpty)
        let text = ledger.ledger(of: world) { RunsNotSent.on(counted, of: $0, at: world.clock.now) }
        let lines = text.split(separator: "\n").filter { $0.hasPrefix("ATTRIBUTION line ") }
        XCTAssertEqual(lines.count, ledger.timetabled.count, text)
        XCTAssertTrue(lines.allSatisfy { $0.contains(" AGREES") }, text)
        for id in ledger.timetabled {
            let tally = try XCTUnwrap(world.lineDays(id).first { $0.day == counted }?.tally)
            let mine = ledger.trips.values.filter { $0.trip.line == id && ledger.counts($0.trip) }
            XCTAssertEqual(Int64(mine.count), tally.trips)
            XCTAssertEqual(Int64(mine.count { $0.trip.isLate == true }), tally.lateTrips)
            // Every counted trip of a timetabled line is one of its runs.
            XCTAssertTrue(mine.allSatisfy { $0.run != nil }, "\(mine.filter { $0.run == nil }.map(\.trip.sentOut))")
        }
    }

    // MARK: - Fukuoka's Kyushu and Sanyo Shinkansen

    /// The report's world (`DepotReturnReportTests.testSanyoShinkansen`):
    /// Fukuoka under the realistic rules, the Kyushu Shinkansen bought,
    /// then the Sanyo.
    private static func kyushuAndSanyo() throws -> GameWorld {
        if let bought { return bought }
        let session = try TimetableCheckupAllBoughtTests.fukuoka(rules: .realistic)
        try TimetableCheckupAllBoughtTests.buyTogether(["kyushushinkansen:KS"], in: session)
        try TimetableCheckupAllBoughtTests.buyTogether(["sanyoshinkansen:SY"], in: session)
        bought = session.world
        return session.world
    }

    /// Bought once for the tests that only read it.
    private static var bought: GameWorld?

    private static func line(_ real: String, in world: GameWorld) throws -> ServiceLine {
        try XCTUnwrap(world.acquisitions.first { $0.realLine == real }?.line.flatMap { world.line(id: $0) }, real)
    }

    /// The runs the 168 report named, found by what they are and not by
    /// their place in the list: the through runs from Kokura at 11:01,
    /// 11:45 and 19:01, once each, among 68 Kyushu, 98 Sanyo and 40
    /// through runs a day; and `DEPOT_RETURN_ATTRIBUTION_RUNS` finds them
    /// the same way.
    func testTheRunsTheReportNamedAreFoundByStationAndTime() throws {
        let world = try Self.kyushuAndSanyo()
        let day: Int64 = 1
        for (real, count) in [("kyushushinkansen:KS", 68), ("sanyoshinkansen:SY", 98), ("kyushushinkansen:THROUGH", 40)] {
            let line = try Self.line(real, in: world)
            XCTAssertEqual(line.runs.count { $0.runs(onDay: day) && line.sends($0) }, count, real)
        }
        let through = try Self.line("kyushushinkansen:THROUGH", in: world)
        let watched = RunAttribution.watched("kyushushinkansen:THROUGH=小倉@11:01,小倉@11:45,小倉@19:01", day: day, in: world)
        XCTAssertEqual(watched.count, 3)
        XCTAssertEqual(Set(watched.map(\.run)).count, 3)
        for (found, minutes) in zip(watched, [11 * 60 + 1, 11 * 60 + 45, 19 * 60 + 1]) {
            let run = through.runs[found.run]
            XCTAssertEqual(found.line, through.id)
            XCTAssertEqual(world.station(id: through.stops[run.from])?.name, "小倉")
            XCTAssertEqual(world.station(id: through.stops[run.to])?.name, "鹿兒島中央")
            XCTAssertEqual(run.start(onDay: day) - day * GameTime.secondsPerDay, Int64(minutes) * 60)
        }
        // By index too, as the ledger numbers them.
        let byIndex = RunAttribution.watched("kyushushinkansen:THROUGH=\(watched[1].run)", day: day, in: world)
        XCTAssertEqual(byIndex.map(\.run), [watched[1].run])
        XCTAssertTrue(RunAttribution.watched("kyushushinkansen:THROUGH=小倉@03:33;nowhere:X=1", day: day, in: world).isEmpty)
    }

    /// Decision 1322: a Sanyo train that came into Hakata from Kokura and
    /// turns back there runs to Kokura on its own track. Its way to
    /// Kokura's platform shares only the first metres out of Hakata's
    /// platform with the way it came in by; with the tie of one crossover
    /// either way decided for the shortest, it shared the whole 56 km (the
    /// track toward Hakata, against the trains on it).
    func testSanyoTrainsOutOfHakataRunOnTheirOwnTrack() throws {
        let world = try Self.kyushuAndSanyo()
        let line = try Self.line("sanyoshinkansen:SY", in: world)
        let names = line.stops.map { world.station(id: $0)?.name ?? "?" }
        let hakata = try XCTUnwrap(names.firstIndex(of: "博多")), kokura = try XCTUnwrap(names.firstIndex(of: "小倉"))
        let length = try XCTUnwrap(line.trains.compactMap { world.train(id: $0)?.length }.max())
        let out = try XCTUnwrap(line.routePreferences.preference(from: hakata, to: kokura))
        let back = try XCTUnwrap(line.routePreferences.preference(from: kokura, to: hakata))
        // Where a train from the east stands at Kokura.
        let fromTheEast = try XCTUnwrap(line.routePreferences.preference(from: kokura - 1, to: kokura)).platform
        var checked = 0
        for berth in world.berths(of: line.stops[kokura], length: length) where berth.traversal.edge == fromTheEast.edge {
            let atKokura = TrainPlacement(position: .onEdge(berth.traversal, offset: berth.offset), trailEdges: [], length: length)
            for platform in back.platformList ?? [back.platform] {
                guard let cameIn = world.preferredPath(from: atKokura.position, preference: back.toPlatformAlone(platform), length: length) else { continue }
                let turned = world.turnedRound(world.placement(atKokura, after: cameIn))
                let goesOut = try XCTUnwrap(world.preferredPath(from: turned.position, preference: out, length: length), "a way back out of \(platform.edge)")
                let inbound = Set(cameIn.traversals.map(\.edge))
                let shared = goesOut.traversals.map(\.edge).filter(inbound.contains).compactMap { world.network.edge($0)?.length }.reduce(0, +)
                XCTAssertLessThan(shared / WorldCoordinate.unitsPerMetre, 2_000, "out of Hakata's \(platform.edge) on the track it came in by")
                XCTAssertGreaterThan(goesOut.distance / WorldCoordinate.unitsPerMetre, 50_000, "Hakata to Kokura")
                checked += 1
            }
        }
        XCTAssertGreaterThanOrEqual(checked, 2, "the platforms the Sanyo trains turn back on at Hakata")
    }
}
