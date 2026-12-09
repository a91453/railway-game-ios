import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1041 (KUMAMOTO-TRAM): the Kumamoto City Tram's Lines A and B
/// on Fukuoka's map, street trams bought as a light rail to the operator's
/// timetable (its GTFS, CC BY 2.1 JP): sold together, A first and B from
/// Karashimacho, where they part; on standard gauge under 600 V wires, at
/// 40 km/h, with the real Ōe depot beside Line A and the Kami-Kumamoto
/// depot past Line B's end. Its day's lateness is the checkup's
/// (`TimetableCheckupAllBoughtTests.testKumamotoTram`).
@MainActor
final class KumamotoTramTests: XCTestCase {
    static let a = "kumamotocity:A", b = "kumamotocity:B"

    /// Line A's 26 stops and Line B's 28, the operator's every trip of
    /// the day (481 and 265 a week's worth of days apart, with the empty
    /// runs to and from the depots), each line's trams overnight in its
    /// depot; Line A's trips that turn at Kumamoto-Ekimae run on to
    /// Tasakibashi; sold together, on standard gauge, each with its depot.
    func testThePackHasTheLines() throws {
        let railways = try FukuokaRailwaysTests.railways()
        let lineA = try XCTUnwrap(railways.metroRuns[Self.a])
        XCTAssertEqual(lineA.stops.count, 26)
        XCTAssertEqual(lineA.stops.first, "健軍町")
        XCTAssertEqual(lineA.stops.last, "田崎橋")
        // Decision 1158: with the 13 runs out of the Ōe depot to Kengunmachi,
        // Kengun-kōban-mae and Kuwamizu-kōsaten before nine that the game
        // runs stop by stop as the timetable times them, from
        // Miso-tenjin-mae, the stop the depot's track comes out towards
        // (481 without).
        XCTAssertEqual(lineA.runs.filter { !$0.positioning }.count, 494)
        let out = lineA.runs.filter { $0.train.hasPrefix("出庫") }
        XCTAssertEqual(out.count, 13)
        XCTAssertTrue(out.allSatisfy { $0.calls.first?.station == "味噌天神前" && ["健軍町", "健軍交番前", "神水交差點"].contains($0.calls.last?.station ?? "") })
        XCTAssertEqual(lineA.overnight, ["交通局前": 22], "every tram of Line A stands overnight in the Ōe depot, beside Kōtsūkyoku-mae")
        XCTAssertFalse(lineA.runs.contains { !$0.positioning && ($0.calls.first?.station == "熊本站前" || $0.calls.last?.station == "熊本站前") },
                       "the trips turning at Kumamoto-Ekimae run on to Tasakibashi")
        let lineB = try XCTUnwrap(railways.metroRuns[Self.b])
        XCTAssertEqual(lineB.stops.count, 28)
        XCTAssertEqual(lineB.stops.last, "上熊本")
        XCTAssertEqual(lineB.runs.filter { !$0.positioning }.count, 265)
        let fromKarashimacho = try XCTUnwrap(railways.metroRuns["\(Self.b) after \(Self.a)"])
        XCTAssertEqual(fromKarashimacho.stops.first, "辛島町", "after Line A, from where they part")
        XCTAssertEqual(fromKarashimacho.stops.count, 10)
        XCTAssertEqual(fromKarashimacho.overnight, ["上熊本": 9])
        // Decision 1255 (KUMAMOTO-TRAM-THROUGH): Line B through onto Line A
        // from Karashimacho to Kengunmachi: the operator's own trips from
        // end to end at the operator's own times, which lie between Line
        // A's all the way, but only those a tram of Line B's own turns
        // for at Kengunmachi (each trip out with the trip in 3 to 12
        // minutes before it; the real trams of the others run on as Line
        // A's): 84 a weekday, 106 a Saturday, a Sunday or a holiday (186
        // with their days); its eight trams overnight in the
        // Kami-Kumamoto depot; no trip turning back on Line A's track
        // between the ends, and never more than two of its trams at
        // Kengunmachi at once by the timetable.
        let through = try XCTUnwrap(railways.metroRuns["\(Self.b) through \(Self.a)"])
        XCTAssertEqual(through.stops, lineB.stops)
        XCTAssertEqual(through.overnight, ["上熊本": 8])
        XCTAssertEqual(through.runs.filter { !$0.positioning }.count, 186)
        XCTAssertEqual((0..<7).map { day in through.runs.count { $0.days.contains(day) } }, [106, 84, 84, 84, 84, 84, 106], "Sunday first")
        XCTAssertFalse(through.runs.contains(where: \.positioning), "every tram at its end for its trip")
        XCTAssertTrue(through.runs.allSatisfy { run in
            [["上熊本", "健軍町"], ["健軍町", "上熊本"]].contains([run.calls.first?.station ?? "", run.calls.last?.station ?? ""])
        }, "every trip from end to end")
        for day in 0..<7 {
            // At Kengunmachi each tram goes out 3 to 12 minutes after it
            // came in, the first in the first out, and a third never
            // comes in while two stand there.
            let turns = through.runs.filter { $0.days.contains(day) }.compactMap { run -> (at: Int64, out: Bool)? in
                run.calls.first?.station == "健軍町" ? run.calls.first.map { ($0.departure, true) } : run.calls.last.map { ($0.arrival, false) }
            }.sorted { $0.at < $1.at }
            var standing: [Int64] = []
            for turn in turns {
                guard turn.out else {
                    standing.append(turn.at)
                    XCTAssertLessThanOrEqual(standing.count, 2, "weekday \(day), in at \(turn.at)")
                    continue
                }
                guard let came = standing.first else { XCTFail("weekday \(day): no tram for the trip out at \(turn.at)"); continue }
                standing.removeFirst()
                XCTAssertTrue((180...720).contains(turn.at - came), "weekday \(day), in at \(came), out at \(turn.at)")
            }
            XCTAssertEqual(standing, [], "weekday \(day): every tram in goes out again")
        }
        // Line A's trips that start or end at Karashimacho, where Line B
        // leaves its track: six with their days (three to it on a
        // weekday; one to it and two from it on a rest day), kept in its
        // own timetable for when it is bought alone.
        XCTAssertEqual(lineA.runs.filter { !$0.positioning && [$0.calls.first?.station, $0.calls.last?.station].contains("辛島町") }.map(\.train).sorted(),
                       ["211", "26", "267", "301", "33", "438"])

        for id in [Self.a, Self.b] {
            XCTAssertEqual(TrackGauge.ofRealLine(id), .standard, id)
        }
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.a).map(\.chinese), ["大江車庫"])
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.b).map(\.chinese), ["上熊本車庫"])
        let bundles = try FukuokaRailwaysTests.fukuoka().realLineListings.map { $0.bundle.lines.map(\.id) }
            .filter { $0.contains(Self.a) || $0.contains(Self.b) }
        XCTAssertEqual(bundles, [[Self.a, Self.b]], "sold together, Line A laid first")
    }

    /// A new game begun round Kumamoto buys the two together: Line A with 22 trams and the Ōe
    /// depot's 22 tracks, Line B with 8 trams and the Kami-Kumamoto
    /// depot's 9 (as its own track from Karashimacho is laid, one to
    /// spare), run through onto Line A from Karashimacho to
    /// Kengunmachi (decision 1255), its tracks leaving Line A's past
    /// Karashimacho on a turnout each and the one toward Kami-Kumamoto
    /// crossing Line A's other track on a diamond; Line A's trips that
    /// start or end at Karashimacho taken off its timetable (their real
    /// trams go on as Line B's or come as them; in the game one that
    /// ended there stood on the main line, its way back to the Ōe depot
    /// never free in the morning peak);
    /// Line A not removed
    /// while Line B runs on it; every track of both on standard gauge;
    /// and a whole day with every run of both sent and no deadlock of more
    /// than one tram or past four minutes.
    func testANewGameBuysThemTogether() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.contains { $0.id == Self.a } })
        XCTAssertTrue(listing.isBuyable)
        let offer = session.realLineBundleOffer(for: listing.bundle)
        XCTAssertNil(offer.problem, offer.problemText(in: .traditionalChinese) ?? "")
        let acquisitions = try XCTUnwrap(offer.acquisitions)
        XCTAssertEqual(acquisitions.map(\.realLine), [Self.a, Self.b])
        XCTAssertEqual(acquisitions.map { $0.depot?.name }, ["大江車庫", "上熊本車庫"])
        XCTAssertEqual(acquisitions.map { $0.depot?.platforms.count }, [22, 9])
        XCTAssertEqual(acquisitions.map(\.trains.count), [22, 8])
        XCTAssertEqual(acquisitions.last?.joins?.line, Self.a, "Line B joins Line A's track at Karashimacho")
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")

        let world = session.world
        for id in [Self.a, Self.b] {
            let bought = try XCTUnwrap(world.acquisition(of: id))
            let line = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line)))
            XCTAssertEqual(line.depots.count, 1, id)
            let track = Set(try XCTUnwrap(bought.track))
            XCTAssertEqual(Set(world.network.edges.filter { track.contains($0.id) }.map(\.gauge)), [.standard], id)
        }
        let lineA = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: Self.a)?.line)))
        let lineB = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: Self.b)?.line)))
        let names = lineB.stops.map { world.station(id: $0)?.name ?? "" }
        XCTAssertEqual(lineB.stops.count, 28)
        XCTAssertEqual(Set([names.first, names.last]), ["上熊本", "健軍町"], "Line B runs through from Kami-Kumamoto to Kengunmachi")
        let shared = Set(lineB.stops).intersection(lineA.stops)
        XCTAssertEqual(shared.count, 19, "Line B calls at Line A's stops from Karashimacho to Kengunmachi")
        XCTAssertTrue(shared.contains { world.station(id: $0)?.name == "辛島町" })
        let karashimacho = try XCTUnwrap(shared.first { world.station(id: $0)?.name == "辛島町" })
        XCTAssertEqual(RealLineLaying.runsTurning(at: karashimacho, of: lineA), [], "none of Line A's runs starts or ends where Line B leaves its track")
        XCTAssertEqual(lineA.runs.count, 494 - 6, "its timetable's trips but the six at Karashimacho")
        XCTAssertNotNil(session.lineRemovalRefusal(lineA.id), "Line A not removed while Line B runs on its track")
        XCTAssertNil(session.lineRemovalRefusal(lineB.id))

        // A tram turning back between the ends, or one standing at an end
        // between runs, holds the next one a while: on 2026-11-27, 21 such
        // minutes in the day, each with one tram, the longest 4 in a row,
        // each cleared by itself (decision 1041 §4,
        // KUMAMOTO-TRAM-MINUTE-DEADLOCKS).
        var played = world
        var stuck = 0, longest = 0, most = 0
        for _ in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            let locked = played.deadlockedTrains().count
            stuck = locked > 0 ? stuck + 1 : 0
            longest = max(longest, stuck)
            most = max(most, locked)
        }
        XCTAssertLessThanOrEqual(longest, 4, "minutes in a row with a deadlock")
        XCTAssertLessThanOrEqual(most, 1, "trams in a deadlock at once")
        for id in [Self.a, Self.b] {
            let line = try XCTUnwrap(played.line(id: try XCTUnwrap(played.acquisition(of: id)?.line)))
            let due = line.runs.filter { $0.runs(onDay: 0) && $0.fits(onDay: 0) }.count
            XCTAssertGreaterThan(due, 0, id)
            XCTAssertEqual(zip(line.runs, line.runDays).filter { $0.1 != nil }.count, due, "\(id): every run of the day sent")
        }
    }

    /// Decision 1145 (KUMAMOTO-CTL-DEADLOCK): under the new game's rules
    /// (no block sections, traffic control) no tram is deadlocked through
    /// the morning. On `main` four stood at 09:32 round Kotsukyoku-mae:
    /// an empty tram for the Oe depot from the west, queued behind two
    /// service trams, claimed the depot's turnouts from its first metre;
    /// one from the east waited for it holding the same turnouts, and the
    /// service tram at Kotsukyoku-mae waited for that one.
    func testUnderTheNewGamesRulesNoTramIsDeadlockedInTheMorning() throws {
        let session = try TimetableCheckupAllBoughtTests.fukuoka(rules: .simple, start: 2)
        try TimetableCheckupAllBoughtTests.buyTogether([Self.a, Self.b], in: session)
        var played = session.world
        var most = 0, at: GameTime?
        for _ in 0..<(11 * 60) {
            try played.advance(ticks: 1)
            let locked = played.deadlockedTrains().count
            if locked > most { (most, at) = (locked, played.clock.now) }
        }
        XCTAssertEqual(most, 0, "trams in a deadlock at once, at minute \(at?.minute ?? 0)")
    }

    /// REVIEW-L39 P3-1: a tram added to the bought line later, by the
    /// line card's one tap or by its count, runs at the line's 40 km/h as
    /// those bought with it do, not at its type's 110 km/h.
    func testATramAddedLaterRunsAtFortyKilometresAnHour() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.contains { $0.id == Self.a } })
        XCTAssertTrue(session.acquireRealLines(session.realLineBundleOffer(for: listing.bundle)), session.message?.text ?? "")
        let id = try XCTUnwrap(session.world.acquisition(of: Self.a)?.line)
        XCTAssertEqual(session.world.line(id: id)?.performance.topSpeed, 40)
        let before = Set(session.world.trains.map(\.id))
        XCTAssertEqual(Set(session.world.trains.filter { before.contains($0.id) && session.world.assignedLine(of: $0.id) == id }.map(\.performance.topSpeed)), [40])

        session.selectLine(id)
        session.addTrainToSelectedLine()
        let tapped = session.world.trains.filter { !before.contains($0.id) }
        XCTAssertEqual(tapped.count, 1, session.message?.text ?? "")
        XCTAssertEqual(tapped.map(\.performance.topSpeed), [40], "one tap")

        var world = session.world
        _ = try GameSession.addTrains(2, of: nil, cars: 1, to: id, in: &world, language: .english, orAtTheFarEnd: true)
        let counted = world.trains.filter { !before.contains($0.id) && world.assignedLine(of: $0.id) == id }
        XCTAssertGreaterThan(counted.count, 1, "the tap's and at least one by the count")
        XCTAssertEqual(Set(counted.map(\.performance.topSpeed)), [40], "by the count")

        // Only the tram lines: another line's trains run as their type.
        let trams = Set([Self.a, Self.b].compactMap { world.acquisition(of: $0)?.line })
        XCTAssertEqual(trams.count, 2)
        for line in world.lines {
            XCTAssertEqual(RealBranchLine.streetTramPerformance(of: line.id, in: world) != nil, trams.contains(line.id), line.name)
        }
    }
}
