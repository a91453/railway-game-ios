import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1147 (NIPPO-LINE): JR Kyushu's Nippo Line from Kokura to Oita
/// and on to Miyazaki Airport, in the Relay Kamome's system (`jrkyushu`):
/// two lines, Kokura to Oita on two tracks (`NP`) and Oita to Miyazaki
/// Airport on one, a loop at each station (`NS`), sold together (they share
/// Oita), run to JR Kyushu's timetable of its limited expresses. The Hohi
/// Line, which meets them at Oita, is still sold by itself. Their day's
/// lateness is the checkup's (`TimetableCheckupAllBoughtTests.testNippoLine`).
@MainActor
final class NippoLineTests: XCTestCase {
    static let north = "jrkyushu:NP", south = "jrkyushu:NS"
    static let northStops = ["小倉", "下曾根", "朽網", "行橋", "宇島", "中津", "柳之浦", "宇佐", "杵築", "龜川", "別府", "大分"]
    static let southStops = ["大分", "鶴崎", "大在", "幸崎", "佐志生", "熊崎", "臼杵", "津久見", "淺海井", "海崎", "佐伯",
                             "直見", "直川", "重岡", "市棚", "延岡", "南延岡", "土土呂", "門川", "日向市", "東都農", "都農",
                             "川南", "高鍋", "佐土原", "日向住吉", "宮崎神宮", "宮崎", "南宮崎", "宮崎機場"]
    /// The loops south of Oita where one limited express waits for one the
    /// other way, which no train calls at otherwise.
    static let loops: Set = ["佐志生", "熊崎", "淺海井", "海崎", "直見", "直川", "重岡", "市棚", "土土呂", "東都農", "川南", "日向住吉"]
    /// Its stations (Oita once), for the system's other lines' tests.
    static var stops: [String] { northStops + southStops.dropFirst() }
    /// A new game begun round Oita (`pack.json`'s starts).
    static let oita = 6

    /// The two lines' stations with their English and Japanese names, on
    /// 1,067 mm track; the Sonic, Nichirin and Hyuga at the timetable's
    /// times, every train passing the loops but where it waits there for
    /// one the other way.
    func testThePackHasTheLine() throws {
        XCTAssertEqual(FukuokaRailwaysTests.open.issues, [])
        let railways = try FukuokaRailwaysTests.railways()
        for key in ["jrkyushu|NP", "jrkyushu|NS"] {
            let lines = railways.lines.filter { $0.lineKey == key }
            XCTAssertFalse(lines.isEmpty, key)
            XCTAssertTrue(lines.allSatisfy { $0.system.id == "jrkyushu" }, key)
        }
        let stations = railways.stations.filter { $0.system.id == "jrkyushu" && Self.stops.contains($0.chinese) }
        XCTAssertEqual(Set(stations.map(\.chinese)), Set(Self.stops))
        func station(_ chinese: String) -> RealRailways.Station? { stations.first { $0.chinese == chinese } }
        XCTAssertEqual(station("柳之浦")?.english, "Yanagigaura")
        XCTAssertEqual(station("柳之浦")?.japanese, "柳ケ浦")
        XCTAssertEqual(station("宮崎機場")?.english, "Miyazaki Airport")
        XCTAssertEqual(station("宮崎機場")?.japanese, "宮崎空港")
        XCTAssertEqual(station("日向市")?.english, "Hyugashi")

        let north = try XCTUnwrap(railways.metroRuns[Self.north])
        XCTAssertEqual(north.stops, Self.northStops)
        let northReal = north.runs.filter { !$0.positioning }
        XCTAssertEqual(northReal.count, 68)
        // The Sonic 1 leaves Kokura at 7:14 and reaches Oita at 8:44 (the
        // 2026-03-14 timetable).
        let sonic = try XCTUnwrap(northReal.first { $0.calls.first?.station == "小倉" && $0.calls.first?.departure == 7 * 3600 + 14 * 60 })
        XCTAssertEqual(sonic.calls.last?.station, "大分")
        XCTAssertEqual(sonic.calls.last?.arrival, 8 * 3600 + 44 * 60)

        let south = try XCTUnwrap(railways.metroRuns[Self.south])
        XCTAssertEqual(south.stops, Self.southStops)
        let southReal = south.runs.filter { !$0.positioning }
        XCTAssertEqual(southReal.count, 35)
        // The Nichirin 1 leaves Oita at 7:01 and reaches Miyazaki Airport
        // at 10:52.
        let nichirin = try XCTUnwrap(southReal.first { $0.calls.first?.station == "大分" && $0.calls.first?.departure == 7 * 3600 + 1 * 60 })
        XCTAssertEqual(nichirin.calls.last?.station, "宮崎機場")
        XCTAssertEqual(nichirin.calls.last?.arrival, 10 * 3600 + 52 * 60)
        // A loop is called at only by a train that waits there for one the
        // other way; each loop has one at least.
        let waits = southReal.flatMap { run in run.calls.map(\.station).filter { Self.loops.contains($0) && !run.passes.contains($0) } }
        XCTAssertEqual(Set(waits), Self.loops)
        XCTAssertEqual(waits.count, 56)

        XCTAssertEqual(TrackGauge.ofRealLine(Self.north), .cape)
        XCTAssertFalse(RealBranchLine.singleTrackUrban.contains(Self.north), "two tracks north of Oita")
        XCTAssertTrue(RealBranchLine.singleTrackUrban.contains(Self.south), "one south of it")
        let bundles = try FukuokaRailwaysTests.fukuoka().realLineListings.map { $0.bundle.lines.map(\.id) }
            .filter { $0.contains(Self.north) || $0.contains(Self.south) || $0.contains(HohiLineTests.id) }
        XCTAssertEqual(bundles, [[Self.north, Self.south], [HohiLineTests.id]], "the Nippo Line together, the Hohi Line by itself")
    }

    /// Bought together from a new game begun round Oita: six-car sets north
    /// of Oita and four-car ones south of it on 1,067 mm track, one Oita,
    /// and a whole day with every train sent and none in a deadlock.
    func testTheLineIsBoughtAndRunsItsDay() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: Self.oita, balance: RelayKamomeTests.everyLine)
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.map(\.id) == [Self.north, Self.south] })
        XCTAssertTrue(listing.isBuyable)
        let reals = [Self.north, Self.south].compactMap { id in session.buyableRealLines.first { $0.id == id } }
        XCTAssertEqual(reals.map(\.cars), [6, 4])
        try TimetableCheckupAllBoughtTests.buyTogether([Self.north, Self.south], in: session)

        let world = session.world
        XCTAssertEqual(world.stations.filter { $0.name == "大分" }.count, 1, "one Oita")
        var lines: [ServiceLine] = []
        for (id, stops, runs, cars) in [(Self.north, Self.northStops, 68, 6), (Self.south, Self.southStops, 37, 4)] {
            let bought = try XCTUnwrap(world.acquisition(of: id))
            let line = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line)))
            XCTAssertFalse(line.isHighSpeed, id)
            XCTAssertEqual(Set(line.stops.compactMap { world.station(id: $0)?.name }), Set(stops), id)
            XCTAssertEqual(line.runs.count, runs, id)
            for train in line.trains {
                XCTAssertEqual(try XCTUnwrap(world.train(id: train)).cars, cars, id)
            }
            let track = Set(try XCTUnwrap(bought.track))
            XCTAssertEqual(Set(world.network.edges.filter { track.contains($0.id) }.map(\.gauge)), [.cape], id)
            lines.append(line)
        }

        var played = world
        var stuck = 0
        for _ in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            if !played.deadlockedTrains().isEmpty { stuck += 1 }
        }
        // The fifth Hyuga to stand at Nobeoka for the night, at 23:58,
        // finds the four loops its leg names taken, and the dispatcher lets
        // it in to a main platform after a minute (decision 740).
        XCTAssertEqual(stuck, 1, "minutes of the day with a deadlock")
        for line in lines {
            let after = try XCTUnwrap(played.line(id: line.id))
            // Every run of the day sent but, south of Oita, the set that
            // runs empty from Nobeoka at 2:05, the next day.
            let unsent = zip(after.runs, after.runDays).filter { $0.1 == nil }.map(\.0)
            XCTAssertEqual(unsent.map { $0.times.first?.departure ?? 0 }, line.id == lines.first?.id ? [] : [26 * 3600 + 5 * 60 + 35],
                           "every run of the day sent")
        }
    }

    /// Oita, the Hohi Line's end and the Nippo Line's middle, bought in
    /// either order: one station, both lines' platforms at one height side
    /// by side, none over another (real-line-laying §2).
    func testOitaIsOneStationEitherWay() throws {
        for order in [[HohiLineTests.id, Self.north, Self.south], [Self.north, Self.south, HohiLineTests.id]] {
            let session = try FukuokaRailwaysTests.fukuoka(start: Self.oita, balance: RelayKamomeTests.everyLine)
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let world = session.world
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: world), [], "\(order)")
            let stations = world.stations.filter { $0.name == "大分" }
            XCTAssertEqual(stations.count, 1, "\(order): one Oita")
            let oita = try XCTUnwrap(stations.first?.id)
            for id in order {
                let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
                XCTAssertTrue(line.stops.contains(oita), "\(order): \(id) stops at Oita")
            }
        }
    }

    /// A game on the map laid before decision 1115, whose east edge is at
    /// 131.33° E, does not hold Usa, Oita or anything south: the lines are
    /// not offered there.
    func testAnOldMapIsNotOfferedTheLine() throws {
        let session = try KyushuShinkansenOldMapTests.oldFukuoka()
        let listing = session.realLineListings.first { $0.bundle.lines.contains { $0.id == Self.north } }
        XCTAssertFalse(listing?.isBuyable ?? false)
    }
}
