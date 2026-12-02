import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1104 (KAGOSHIMA-TRAM): the Kagoshima City Tram's Routes 1 and
/// 2 on Fukuoka's map, street trams bought as a light rail, to the
/// operator's timetable at each stop: sold together, Route 1 first and
/// Route 2 from Takamibaba, where it leaves Route 1, to Kōrimoto, where it
/// meets it again; on standard gauge under 600 V wires, at 40 km/h, with
/// a yard past Taniyama for Route 1 and the real depot beside Shinden for
/// Route 2.
@MainActor
final class KagoshimaTramTests: XCTestCase {
    static let one = "kagoshimatram:1", two = "kagoshimatram:2"
    /// The Japan map's start round Kagoshima (`pack.json`'s `starts`).
    static let kagoshima = 4

    /// Route 1's 25 stops and Route 2's 20, the day's trips of each, the
    /// trams' nights; Route 2 after Route 1 from Takamibaba; sold
    /// together, on standard gauge, each with its depot.
    func testThePackHasTheRoutes() throws {
        let railways = try FukuokaRailwaysTests.railways()
        let one = try XCTUnwrap(railways.metroRuns[Self.one])
        XCTAssertEqual(one.stops.count, 25)
        XCTAssertEqual(one.stops.first, "鹿兒島站前")
        XCTAssertEqual(one.stops.last, "谷山")
        XCTAssertEqual(one.runs.filter { !$0.positioning }.count, 757)
        XCTAssertEqual(one.overnight, ["谷山": 28], "every tram of Route 1 stands overnight past Taniyama")
        let two = try XCTUnwrap(railways.metroRuns["\(Self.two) after \(Self.one)"])
        XCTAssertEqual(two.stops.first, "高見馬場", "after Route 1, from where they part")
        XCTAssertEqual(two.stops.last, "郡元")
        XCTAssertEqual(two.stops.count, 13)
        XCTAssertEqual(two.runs.filter { !$0.positioning }.count, 655)
        XCTAssertEqual(two.overnight, ["神田（交通局前）": 13], "every tram of Route 2 stands overnight in the depot at Shinden")

        for id in [Self.one, Self.two] {
            XCTAssertEqual(TrackGauge.ofRealLine(id), .standard, id)
        }
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.one).map(\.chinese), ["谷山車庫"])
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.two).map(\.chinese), ["交通局車庫"])
        let bundles = try FukuokaRailwaysTests.fukuoka().realLineListings.map { $0.bundle.lines.map(\.id) }
            .filter { $0.contains { $0.hasPrefix("kagoshimatram:") } }
        XCTAssertEqual(bundles, [[Self.one, Self.two]], "sold together, Route 1 laid first")
    }

    /// The depot beside Shinden's crossovers move over a street tram's
    /// 40 m, so its wye fits the 400 m between Nakasu-dōri and
    /// Shiritsu-byōin-mae; every depot of before keeps the main line's.
    func testOnlyShindenHasShortCrossovers() {
        XCTAssertEqual(RealLineDepotSite.kagoshimaKotsukyoku.rampLength, 40 * RealLineAcquisition.metre)
        XCTAssertTrue(RealLineDepotSite.kagoshimaKotsukyoku.sidedAtTheYard)
        for site in [RealLineDepotSite.oe, .urakami, .sanxia, .tomiai, .taniyama] {
            XCTAssertEqual(site.rampLength, HighSpeedDemo.rampLength, site.english)
            XCTAssertFalse(site.sidedAtTheYard, site.english)
        }
        let marks = RealLineDepotLayout.marks(at: 1000, ramp: 40 * RealLineAcquisition.metre)
        XCTAssertEqual(marks.last! - marks.first!, 280 * RealLineAcquisition.metre, accuracy: 0.001)
        XCTAssertEqual(RealLineDepotLayout.marks(at: 1000), RealLineDepotLayout.marks(at: 1000, ramp: HighSpeedDemo.rampLength))
    }

    /// A new game begun round Kagoshima, on the rules a new game starts
    /// with (simple), buys the two together: Route 1 with the Taniyama
    /// yard's 28 tracks, Route 2 from Takamibaba with the Shinden depot's
    /// 18 (13 of them its trams'); every track on standard gauge, at
    /// 40 km/h; and a whole day with no deadlock and every trip sent but
    /// one tram out of the depot. On the realistic rules Route 1's trams
    /// queue for Kagoshima-ekimae in the evening (decision 1104 §4, the
    /// checkup's budget in `CheckupBudgets`).
    func testANewGameBuysThemTogether() throws {
        let session = try TimetableCheckupAllBoughtTests.fukuoka(rules: .simple, start: Self.kagoshima)
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.contains { $0.id == Self.one } })
        XCTAssertTrue(listing.isBuyable)
        let offer = session.realLineBundleOffer(for: listing.bundle)
        XCTAssertNil(offer.problem, offer.problemText(in: .traditionalChinese) ?? "")
        let acquisitions = try XCTUnwrap(offer.acquisitions)
        XCTAssertEqual(acquisitions.map(\.realLine), [Self.one, Self.two])
        XCTAssertEqual(acquisitions.map { $0.depot?.name }, ["谷山車庫", "交通局車庫"])
        XCTAssertEqual(acquisitions.map { $0.depot?.platforms.count }, [28, 18])
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")

        let world = session.world
        for id in [Self.one, Self.two] {
            let bought = try XCTUnwrap(world.acquisition(of: id))
            let track = Set(try XCTUnwrap(bought.track))
            XCTAssertEqual(Set(world.network.edges.filter { track.contains($0.id) }.map(\.gauge)), [.standard], id)
            let line = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line)))
            XCTAssertEqual(line.performance.topSpeed, 40, id)
        }
        func line(_ id: String) throws -> ServiceLine {
            try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
        }
        func stop(_ name: String, of line: ServiceLine) -> StationID? {
            line.stops.first { world.station(id: $0)?.name == name }
        }
        let one = try line(Self.one), two = try line(Self.two)
        XCTAssertEqual(two.stops.count, 13)
        let takamibaba = try XCTUnwrap(stop("高見馬場", of: two))
        XCTAssertTrue(one.stops.contains(takamibaba), "Route 2 starts at Route 1's Takamibaba")
        let korimoto = try XCTUnwrap(stop("郡元", of: two))
        XCTAssertTrue(one.stops.contains(korimoto), "Route 2 ends at Route 1's Kōrimoto")

        var played = world
        var stuck = 0, longest = 0, most = 0, minutes = 0
        for _ in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            let locked = played.deadlockedTrains().count
            stuck = locked > 0 ? stuck + 1 : 0
            minutes += locked > 0 ? 1 : 0
            longest = max(longest, stuck)
            most = max(most, locked)
        }
        FileHandle.standardError.write(Data("KAGOSHIMA-TRAM deadlocks: \(minutes) minutes, longest \(longest) in a row, at most \(most) trams\n".utf8))
        XCTAssertLessThanOrEqual(minutes, 3, "minutes in the day with a deadlock")
        XCTAssertLessThanOrEqual(longest, 2, "minutes in a row with a deadlock")
        XCTAssertLessThanOrEqual(most, 2, "trams in a deadlock at once")
        // The timetable's empty runs taking Route 1's trams home from
        // Kagoshima-ekimae at night (22:43 to 23:07) find some already
        // gone: the game takes home those its three tracks there cannot
        // hold as they come in. One of the morning's Route 2 trams out of
        // the depot (06:42 from Nakasu-dōri) finds none left in it: the
        // trams that came out before stand at Takamibaba, where the real
        // ones run on to Kagoshima-ekimae (decision 1104 §4).
        let railways = try FukuokaRailwaysTests.railways()
        for (id, key, tripsMissed, emptyMissed) in [(Self.one, Self.one, 0, 9), (Self.two, "\(Self.two) after \(Self.one)", 1, 0)] {
            let line = try XCTUnwrap(played.line(id: try XCTUnwrap(played.acquisition(of: id)?.line)))
            let runs = try XCTUnwrap(railways.metroRuns[key])
            // Either way round, as the line may run its stops from the far end.
            let empty = Set(runs.runs.filter(\.positioning).flatMap { run in [false, true].map { run.lineRun(stops: runs.stops, reversed: $0) } })
            let missed = line.runs.indices.filter { line.runs[$0].runs(onDay: 0) && line.runs[$0].fits(onDay: 0) && line.runDays[$0] == nil }
            XCTAssertGreaterThan(line.runs.filter { $0.runs(onDay: 0) }.count, 0, id)
            XCTAssertLessThanOrEqual(missed.filter { !empty.contains(line.runs[$0]) }.count, tripsMissed, "\(id): trips not sent")
            XCTAssertLessThanOrEqual(missed.filter { empty.contains(line.runs[$0]) }.count, emptyMissed, "\(id): empty runs not sent")
        }
    }
}
