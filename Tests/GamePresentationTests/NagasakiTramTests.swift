import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1102 (NAGASAKI-TRAM): the Nagasaki Electric Tramway's Routes
/// 1 and 3 on Fukuoka's map, street trams bought as a light rail, to a
/// timetable laid out from the operator's first and last trams and
/// headways: sold together, Route 1 first and Route 3 from Nagasaki
/// Station, where it leaves Route 1; on standard gauge under 600 V wires,
/// at 40 km/h, with the Urakami depot beside Route 1 and the Hotarujaya
/// depot past Route 3's end. Route 5 is in the pack but not on sale.
@MainActor
final class NagasakiTramTests: XCTestCase {
    static let one = "nagasakitram:1", three = "nagasakitram:3", five = "nagasakitram:5"

    /// Route 1's 26 stops and Route 3's 24, the day's trips of each, the
    /// trams' nights; Route 3 after Route 1 from Nagasaki Station; sold
    /// together, on standard gauge, each with its depot; Route 5's runs in
    /// the pack, not on sale.
    func testThePackHasTheRoutes() throws {
        let railways = try FukuokaRailwaysTests.railways()
        let one = try XCTUnwrap(railways.metroRuns[Self.one])
        XCTAssertEqual(one.stops.count, 26)
        XCTAssertEqual(one.stops.first, "赤迫")
        XCTAssertEqual(one.stops.last, "崇福寺")
        XCTAssertEqual(one.runs.filter { !$0.positioning }.count, 263)
        XCTAssertEqual(one.overnight, ["浦上車庫": 14], "every tram of Route 1 stands overnight in the Urakami depot")
        let three = try XCTUnwrap(railways.metroRuns["\(Self.three) after \(Self.one)"])
        XCTAssertEqual(three.stops.first, "長崎站前", "after Route 1, from where they part")
        XCTAssertEqual(three.stops.last, "螢茶屋")
        XCTAssertEqual(three.runs.filter { !$0.positioning }.count, 192)
        XCTAssertEqual(three.overnight, ["螢茶屋": 6])
        let five = try XCTUnwrap(railways.metroRuns["\(Self.five) after \(Self.three)"])
        XCTAssertEqual(five.stops.first, "市役所", "after Route 3, from where they part")
        XCTAssertEqual(five.stops.last, "石橋")
        XCTAssertEqual(five.runs.filter { !$0.positioning }.count, 176)
        XCTAssertFalse(try FukuokaRailwaysTests.fukuoka().buyableRealLines.contains { $0.id == Self.five },
                       "Route 5 crosses Route 1 on the flat, which a line laid on its own cannot yet do")

        for id in [Self.one, Self.three] {
            XCTAssertEqual(TrackGauge.ofRealLine(id), .standard, id)
        }
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.one).map(\.chinese), ["浦上車庫"])
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.three).map(\.chinese), ["螢茶屋車庫"])
        let bundles = try FukuokaRailwaysTests.fukuoka().realLineListings.map { $0.bundle.lines.map(\.id) }
            .filter { $0.contains { $0.hasPrefix("nagasakitram:") } }
        XCTAssertEqual(bundles, [[Self.one, Self.three]], "sold together, Route 1 laid first")
    }

    /// A new game begun round Nagasaki buys the two together: Route 1
    /// with the Urakami depot's 14 tracks, Route 3 from Nagasaki Station
    /// with the Hotarujaya depot's 10 (6 of them its trams'); every track on standard gauge, at
    /// 40 km/h; and a whole day with every run sent and no long deadlock.
    func testANewGameBuysThemTogether() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: 3, balance: RelayKamomeTests.everyLine)
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.contains { $0.id == Self.one } })
        XCTAssertTrue(listing.isBuyable)
        let offer = session.realLineBundleOffer(for: listing.bundle)
        XCTAssertNil(offer.problem, offer.problemText(in: .traditionalChinese) ?? "")
        let acquisitions = try XCTUnwrap(offer.acquisitions)
        XCTAssertEqual(acquisitions.map(\.realLine), [Self.one, Self.three])
        XCTAssertEqual(acquisitions.map { $0.depot?.name }, ["浦上車庫", "螢茶屋車庫"])
        XCTAssertEqual(acquisitions.map { $0.depot?.platforms.count }, [14, 10])
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")

        let world = session.world
        for id in [Self.one, Self.three] {
            let bought = try XCTUnwrap(world.acquisition(of: id))
            let track = Set(try XCTUnwrap(bought.track))
            XCTAssertEqual(Set(world.network.edges.filter { track.contains($0.id) }.map(\.gauge)), [.standard], id)
            let line = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line)))
            XCTAssertEqual(line.performance.topSpeed, 40, id)
        }
        // Decision 2468: the depots' sidings are drawn on ballast, those of
        // Urakami's bank with a bridge along them too, never as a stop.
        let kinds = Map3DTrackKind.edges(in: world)
        let sidings = world.stations.filter(\.isDepot).flatMap { world.network.platforms(of: $0.id) }.compactMap { world.network.edge($0.edge) }
        XCTAssertEqual(sidings.count, 24)
        XCTAssertTrue(sidings.contains { $0.sectionSpans.contains { !$0.kind.isGroundLevel } }, "a siding over a road")
        for siding in sidings { XCTAssertNil(kinds[siding.id], "siding \(siding.id)") }
        func line(_ id: String) throws -> ServiceLine {
            try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
        }
        func stop(_ name: String, of line: ServiceLine) -> StationID? {
            line.stops.first { world.station(id: $0)?.name == name }
        }
        let one = try line(Self.one), three = try line(Self.three)
        XCTAssertEqual(three.stops.count, 7)
        let nagasakiStation = try XCTUnwrap(stop("長崎站前", of: three))
        XCTAssertTrue(one.stops.contains(nagasakiStation), "Route 3 starts at Route 1's Nagasaki Station")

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
        FileHandle.standardError.write(Data("NAGASAKI-TRAM deadlocks: \(minutes) minutes, longest \(longest) in a row, at most \(most) trams\n".utf8))
        // On 2026-12-01, one minute in the day with two trams held, which
        // cleared by itself (decision 1102 §4).
        XCTAssertLessThanOrEqual(minutes, 3, "minutes in the day with a deadlock")
        XCTAssertLessThanOrEqual(longest, 2, "minutes in a row with a deadlock")
        XCTAssertLessThanOrEqual(most, 2, "trams in a deadlock at once")
        for id in [Self.one, Self.three] {
            let line = try XCTUnwrap(played.line(id: try XCTUnwrap(played.acquisition(of: id)?.line)))
            let due = line.runs.filter { $0.runs(onDay: 0) && $0.fits(onDay: 0) }.count
            XCTAssertGreaterThan(due, 0, id)
            XCTAssertEqual(zip(line.runs, line.runDays).filter { $0.1 != nil }.count, due, "\(id): every run of the day sent")
        }
    }
}
