import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1273 (KANSAI-SHINOSAKA-UMEDA-WIRING): Kansai's three lines on
/// sale (the JR Kyoto and Kobe Lines, the Midosuji Line, Hankyu's Kyoto
/// Main Line) bought in every order, and Shin-Osaka with the two
/// Shinkansen (on sale since decision 1301) beside them.
///
/// Shin-Osaka stands as the real station's three levels do, whichever
/// line is bought first: JR on the ground, the Midosuji Line's viaduct
/// 10 m over it, the Shinkansen's 18 m over it
/// (``VerticalInterchangeRule``, ``RealTrackLevel/declared``). Umeda, Hankyu's
/// Osaka-umeda and JR's Osaka stay three stations.
@MainActor
final class KansaiShinOsakaTests: XCTestCase {
    static let metre = SharedStationLayoutTests.metre
    static let jr = "jrwest:A", midosuji = "osakametro:M", hankyu = "hankyu:HK"
    static let sanyo = "sanyoshinkansen:SYK", tokaido = "tokaidoshinkansen:TK"

    // MARK: - Each purchase made once (decision 2457)

    /// The map a test buys on, and the lines bought on it so far, in order.
    private struct Purchases: Hashable {
        let flat: Bool
        let rules: NewGameRules?
        let order: [String]
    }

    private typealias Bought = (session: GameSession, laidBy: [TrackPlatform: String])

    /// The three lines as the game lists them.
    private static let listed = [jr, midosuji, hankyu]
    /// The maps opened, the games with one line bought and the two-line
    /// prefix of ``listed`` (`[jr, midosuji]`), which several orders go on
    /// from; only copied once made.
    private static var shared: [Purchases: Bought] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated {
            shared = [:]
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// `purchases` made, and which of them laid each platform
    /// (``SharedStationLayoutTests/buy(_:on:file:line:)``): on a copy of
    /// the game with the lines before the last.
    private static func made(_ purchases: Purchases, file: StaticString, line: UInt) throws -> Bought {
        if let made = shared[purchases] { return made }
        let order = purchases.order
        guard let last = order.last else {
            let opened: Bought = (try KansaiRailwaysTests.kansai(flat: purchases.flat, rules: purchases.rules).kept(), [:])
            shared[purchases] = opened
            return opened
        }
        let before = try made(Purchases(flat: purchases.flat, rules: purchases.rules, order: order.dropLast()), file: file, line: line)
        let session = before.session.copy()
        let laidBy = try SharedStationLayoutTests.buy([last], on: session, file: file, line: line).merging(before.laidBy) { _, first in first }
        if order.count == 1 || (order.count == 2 && listed.starts(with: order)) { shared[purchases] = (session.kept(), laidBy) }
        return (session, laidBy)
    }

    // MARK: -

    /// Every order of `lines`.
    static func orders(of lines: [String]) -> [[String]] {
        guard lines.count > 1 else { return [lines] }
        return lines.indices.flatMap { index -> [[String]] in
            var rest = lines
            let first = rest.remove(at: index)
            return orders(of: rest).map { [first] + $0 }
        }
    }

    /// The heights of the platforms `line` laid at the station `name`,
    /// lowest and highest, in world units.
    static func heights(of line: String, at name: String, in laid: [SharedStationLayoutTests.Laid], world: GameWorld) -> ClosedRange<Double>? {
        let heights = laid.filter { $0.line == line && world.station(id: $0.station)?.name == name }.flatMap(\.points).map { Double($0.z) }
        guard let low = heights.min(), let high = heights.max() else { return nil }
        return low...high
    }

    /// The ground under Shin-Osaka: the highest under its four lines'
    /// stations, which its storeys stand over.
    static func groundUnderShinOsaka(in session: GameSession) throws -> Double {
        let railways = try XCTUnwrap(session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let stations = [(jr, "jrwest|A"), (midosuji, "osakametro|M"), (sanyo, "sanyoshinkansen|SYK"), (tokaido, "tokaidoshinkansen|TK")]
        return try stations.map { _, key -> Double in
            let stop = try XCTUnwrap(railways.stops[key]?.first { $0.chinese == "新大阪" }, key)
            let at = frame.worldPosition(latitude: stop.coordinate.latitude, longitude: stop.coordinate.longitude)
            return Double(session.world.groundHeight(at: WorldVector(at).plan) ?? 0)
        }.max() ?? 0
    }

    /// Buys `order` and checks Shin-Osaka's levels and Umeda's stations.
    @discardableResult
    func bought(_ order: [String], flat: Bool, rules: NewGameRules? = nil, file: StaticString = #filePath, line: UInt = #line) throws -> GameSession {
        let (session, laidBy) = try Self.made(Purchases(flat: flat, rules: rules, order: order), file: file, line: line)
        let world = session.world
        let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
        let said = "\(order)\(flat ? " on flat ground" : "")"
        let metre = Self.metre
        // One Shin-Osaka, every line bought stopping there.
        let shinOsaka = world.stations.filter { $0.name == "新大阪" }
        XCTAssertEqual(shinOsaka.count, 1, said, file: file, line: line)
        for id in order where id != Self.hankyu {
            let ran = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: id)?.line)))
            XCTAssertTrue(shinOsaka.contains { ran.stops.contains($0.id) }, "\(said): \(id) stops at Shin-Osaka", file: file, line: line)
        }
        // Its three levels: the ground, 10 m and 18 m over the station's
        // ground, each line's platforms level.
        let base = try Self.groundUnderShinOsaka(in: session)
        let levels: [(String, Double?)] = [(Self.jr, nil), (Self.midosuji, 10), (Self.sanyo, 18), (Self.tokaido, 18)]
        var stood: [String: ClosedRange<Double>] = [:]
        let sanyoBeforeTokaido = order.firstIndex(of: Self.sanyo).flatMap { s in order.firstIndex(of: Self.tokaido).map { s < $0 } } == true
        for (id, over) in levels where order.contains(id) {
            // Decision 1301: bought after the Sanyo Shinkansen, the Tokaido
            // Shinkansen joins its double-throat Shin-Osaka platforms rather
            // than laying a second set of its own there.
            if id == Self.tokaido, sanyoBeforeTokaido {
                XCTAssertNil(Self.heights(of: id, at: "新大阪", in: laid, world: world), "\(said): \(id) shares Sanyo's Shin-Osaka platforms", file: file, line: line)
                if let sanyoHeights = stood[Self.sanyo] { stood[id] = sanyoHeights }
                continue
            }
            let heights = try XCTUnwrap(Self.heights(of: id, at: "新大阪", in: laid, world: world), "\(said): \(id)", file: file, line: line)
            stood[id] = heights
            if let over {
                XCTAssertEqual(heights.lowerBound, base + over * metre, accuracy: 1, "\(said): \(id) \(over) m over Shin-Osaka's ground", file: file, line: line)
                XCTAssertEqual(heights.upperBound, base + over * metre, accuracy: 1, "\(said): \(id) level", file: file, line: line)
            } else {
                // On the ground: within a station's reach of it (a
                // cutting or a bank as any station on the ground), and no
                // higher than the station's ground.
                XCTAssertLessThanOrEqual(heights.upperBound, base + metre / 2, "\(said): \(id) on the ground", file: file, line: line)
                XCTAssertGreaterThanOrEqual(heights.lowerBound, base - 10 * metre, "\(said): \(id) on the ground", file: file, line: line)
                XCTAssertLessThanOrEqual(heights.upperBound - heights.lowerBound, metre / 2, "\(said): \(id) level", file: file, line: line)
            }
        }
        // Platforms over one another only on two storeys, a crossing's
        // clearance apart or more; the two Shinkansen side by side.
        let storey = [Self.jr: 0, Self.midosuji: 1, Self.sanyo: 2, Self.tokaido: 2]
        for found in Set(SharedStationLayoutTests.stacked(laid, in: world)) {
            let pair = order.filter { found.contains($0) }
            XCTAssertTrue(found.hasPrefix("新大阪: ") && pair.count == 2 && storey[pair[0]] != storey[pair[1]], "\(said): \(found)", file: file, line: line)
        }
        for (a, b) in [(Self.midosuji, Self.jr), (Self.sanyo, Self.jr), (Self.tokaido, Self.jr), (Self.sanyo, Self.midosuji), (Self.tokaido, Self.midosuji)] {
            guard let upper = stood[a], let lower = stood[b] else { continue }
            XCTAssertGreaterThanOrEqual(upper.lowerBound - lower.upperBound, Double(TrackStructure.clearance), "\(said): \(a) over \(b)", file: file, line: line)
        }
        // Decision 1301: Kyoto stands on two levels when both JR Kyoto Line
        // (ground) and Tokaido Shinkansen (elevated viaduct) are bought.
        let bothAtKyoto = order.contains(Self.jr) && order.contains(Self.tokaido)
        let uneven = SharedStationLayoutTests.uneven(laid, in: world).filter { !bothAtKyoto || $0 != "京都" }
        XCTAssertEqual(uneven, Set(order.compactMap { storey[$0] }).count > 1 ? ["新大阪"] : [], said, file: file, line: line)
        // Umeda, Osaka-umeda and Osaka: three stations, each its own
        // line's alone.
        for (name, id) in [("梅田", Self.midosuji), ("大阪梅田", Self.hankyu), ("大阪", Self.jr)] {
            let stations = world.stations.filter { $0.name == name }
            XCTAssertEqual(stations.count, order.contains(id) ? 1 : 0, "\(said): \(name)", file: file, line: line)
            let laidThere = Set(laid.filter { platform in stations.contains { $0.id == platform.station } }.map(\.line))
            XCTAssertEqual(laidThere, order.contains(id) ? [id] : [], "\(said): \(name)'s platforms", file: file, line: line)
        }
        return session
    }

    /// The minutes of a day `session`'s trains stand in a deadlock, every
    /// line having run.
    func deadlockedMinutesOfADay(_ session: GameSession, _ said: String, file: StaticString = #filePath, line: UInt = #line) throws -> Int {
        var played = session.world
        var stuck = 0
        for _ in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            if !played.deadlockedTrains().isEmpty { stuck += 1 }
        }
        for ran in played.lines where !ran.assignedTrains.isEmpty {
            XCTAssertGreaterThan(zip(ran.runs, ran.runDays).filter { $0.1 != nil }.count, 0, "\(said): \(ran.name) ran", file: file, line: line)
        }
        return stuck
    }

    // MARK: - The three lines on sale

    /// The pack sells sixteen lines (decision 1300 adds the Osaka Loop Line;
    /// decision 1301 adds the Sanyo and Tokaido Shinkansen with Shin-Osaka
    /// through running; decision 1303 adds the JR Hanwa Line, Kansai Airport
    /// Line and Limited Express Haruka, decision 1333 adds Hanshin and Kintetsu,
    /// decision 1349 Keihan and Nankai).
    func testTheThreeLinesAreOnSale() {
        XCTAssertEqual(KansaiRailwaysTests.onSale, [Self.hankyu, "hanshin:HS", "hanshin:HSN", Self.jr, "jrwest:HRK", "jrwest:O", "jrwest:R", "jrwest:S", "keihan:KH", "keihan:KHN", "kintetsu:A", "nankai:NK", "nankai:NKA", Self.midosuji, Self.sanyo, Self.tokaido])
    }

    /// Bought in each of their six orders on the map's real ground: every
    /// purchase goes through, Shin-Osaka on its levels and Umeda's three
    /// stations apart. Before, the Midosuji Line bought after Hankyu's was
    /// refused (three of the six), and bought before it took Osaka-umeda's
    /// platforms as Umeda's.
    func testEveryOrderOnRealGround() throws {
        for order in Self.orders(of: [Self.jr, Self.midosuji, Self.hankyu]) {
            try bought(order, flat: false)
        }
    }

    /// And on flat ground (decision 198): the two orders that buy the
    /// Midosuji Line after Hankyu's and after JR's; with
    /// `KANSAI_EVERY_ORDER=1` all six.
    func testOrdersOnFlatGround() throws {
        let every = ProcessInfo.processInfo.environment["KANSAI_EVERY_ORDER"] != nil
        let orders = every ? Self.orders(of: [Self.jr, Self.midosuji, Self.hankyu]) : [[Self.hankyu, Self.midosuji, Self.jr], [Self.jr, Self.hankyu, Self.midosuji]]
        for order in orders {
            try bought(order, flat: true)
        }
    }

    /// The three, bought as the game lists them, run a whole day under
    /// the realistic rules with no train in a deadlock. With
    /// `KANSAI_EVERY_ORDER_DAY=1`, in each of the six orders under the
    /// simple rules and the realistic ones (twelve days, most of an hour;
    /// `KANSAI_DAY_SHARD=0/3` runs every third of them): run for the
    /// decision, not by CI.
    func testTheThreeLinesRunADay() throws {
        let listed = Self.listed
        let environment = ProcessInfo.processInfo.environment
        var days: [(order: [String], rules: NewGameRules)] = [(listed, .realistic)]
        if environment["KANSAI_EVERY_ORDER_DAY"] != nil {
            days = Self.orders(of: listed).flatMap { order in NewGameRules.allCases.map { (order, $0) } }
            if let shard = environment["KANSAI_DAY_SHARD"]?.split(separator: "/").compactMap({ Int($0) }), shard.count == 2, shard[1] > 0 {
                days = days.enumerated().filter { $0.offset % shard[1] == shard[0] }.map(\.element)
            }
        }
        for (order, rules) in days {
            let session = try bought(order, flat: false, rules: rules)
            let stuck = try deadlockedMinutesOfADay(session, "\(order) \(rules)")
            XCTAssertEqual(stuck, 0, "\(order) \(rules): minutes of the day with a deadlock")
            print("KANSAI_DAY \(order.joined(separator: ",")) \(rules): \(stuck) minutes with a deadlock")
        }
    }

    // MARK: - Shin-Osaka's four lines

    /// The two Shinkansen laid beside the others: the four lines of
    /// Shin-Osaka bought with the Sanyo Shinkansen before the Tokaido, the
    /// other two anywhere among them: JR's line first on the real ground,
    /// the Shinkansen first on flat ground; with `KANSAI_EVERY_ORDER=1` in
    /// each of those twelve orders on both.
    ///
    /// The Tokaido Shinkansen bought before the Sanyo:
    /// ``KansaiShinkansenThroughTests/testTheTokaidoBoughtFirstRunsADay()``
    /// (decision 1415).
    func testShinOsakasFourLinesStandOnThreeLevels() throws {
        let four = [Self.jr, Self.midosuji, Self.sanyo, Self.tokaido]
        let every = ProcessInfo.processInfo.environment["KANSAI_EVERY_ORDER"] != nil
        let sanyoFirst = Self.orders(of: four).filter { $0.firstIndex(of: Self.sanyo)! < $0.firstIndex(of: Self.tokaido)! }
        XCTAssertEqual(sanyoFirst.count, 12)
        let orders = every ? sanyoFirst : [[Self.jr, Self.midosuji, Self.sanyo, Self.tokaido], [Self.sanyo, Self.tokaido, Self.midosuji, Self.jr]]
        for (index, order) in orders.enumerated() {
            try bought(order, flat: !every && index % 2 == 1)
            if every { try bought(order, flat: true) }
        }
    }

    /// What the purchase asks decision 1264's rules: at Shin-Osaka each
    /// line a storey at its height, level as far as where the lines it
    /// crosses cross it (the two Shinkansen cross JR and the Midosuji
    /// Line, each of those the two Shinkansen); nowhere else a storey.
    func testTheRulesAsked() throws {
        let session = try Self.made(Purchases(flat: true, rules: nil, order: []), file: #filePath, line: #line).session
        let railways = try XCTUnwrap(session.railways)
        let laying = session.realLineLaying
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let traces = try XCTUnwrap(session.realRailwayTraces)
        func line(_ id: String) throws -> RealBranchLine {
            try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id)
        }
        let expected: [(String, RealTrackLevel, Double, Int)] = [
            (Self.jr, .ground, 0, 2), ("jrwest:HRK", .ground, 0, 2), (Self.midosuji, .elevated, 10, 2), (Self.sanyo, .elevated, 18, 3), (Self.tokaido, .elevated, 18, 3),
        ]
        for (id, level, over, crossings) in expected {
            let storey = try XCTUnwrap(laying.storey(of: try line(id), at: "新大阪", railways: railways, frame: frame, traces: traces), id)
            XCTAssertEqual(storey.level, level, id)
            XCTAssertEqual(storey.over, over * Self.metre, accuracy: 1, id)
            XCTAssertEqual(storey.stations.count, 5, id)
            XCTAssertEqual(storey.crossings.count, crossings, id)
        }
        for id in [Self.jr, Self.midosuji, Self.hankyu, Self.sanyo, Self.tokaido] {
            let real = try line(id)
            for name in try XCTUnwrap(railways.metroRuns[id]).stops where name != "新大阪" {
                XCTAssertNil(laying.storey(of: real, at: name, railways: railways, frame: frame, traces: traces), "\(id) \(name)")
            }
        }
    }
}
