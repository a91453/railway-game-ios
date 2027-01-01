@testable import GameCore
@testable import GamePresentation
import XCTest

@MainActor
final class KansaiWave2AHanshinKintetsuTests: XCTestCase {
    static let ids = ["hanshin:HS", "hanshin:HSN", "kintetsu:A"]

    // Decision 2541: the three bought once on each ground, side by side.
    private static let real = KansaiBoughtGames.Plan.sold(ids), flat = KansaiBoughtGames.Plan.sold(ids, .init(flat: true))
    private static var games: KansaiBoughtGames?

    private static func shared() -> KansaiBoughtGames {
        let shared = games ?? KansaiBoughtGames([real, flat, real])
        games = shared
        return shared
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            games?.end()
            games = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    func testBuyAndJoin() throws {
        for game in try Self.shared().games([Self.real, Self.flat]) { try checkPurchase(game) }
    }

    private func checkPurchase(_ game: KansaiBoughtGames.Game) throws {
        let session = game.session
        XCTAssertEqual(game.purchases.count, 1, "sold together")
        let purchase = try XCTUnwrap(game.purchases.first), bundle = purchase.offer.bundle
        XCTAssertEqual(bundle.lines.map(\.id), Self.ids)
        XCTAssertEqual(bundle.lines.map { $0.name(in: .japanese) }, ["阪神本線", "阪神なんば線", "近鉄難波線・奈良線"])
        let offer = purchase.offer
        XCTAssertNil(offer.problem, "\(offer.offers.last?.line.id ?? "")")
        let plans = try XCTUnwrap(offer.acquisitions)
        XCTAssertEqual(plans.compactMap { $0.joins?.line }, Array(Self.ids.prefix(2)))
        XCTAssertEqual(plans.map { $0.joins?.stop }, [nil, 1, 0])
        XCTAssertTrue(purchase.isBought, purchase.message)
        let world = session.world
        let lines = try Self.ids.map { id in
            try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) }, id)
        }
        XCTAssertEqual(lines.map { $0.stops.count }, [33, 11, 24])
        // Decision 1427: the Main Line's 20, counted by the game's dwell
        // and five minutes at each end.
        XCTAssertEqual(lines.map { $0.assignedTrains.count }, [20, 6, 18])
        let stops = lines.map { Array($0.stops.reversed()) }
        guard stops.map(\.count) == [33, 11, 24] else { return }
        XCTAssertEqual(stops[0][8], stops[1][0])
        XCTAssertEqual(stops[0][7], stops[1][1])
        XCTAssertEqual(world.station(id: stops[1][0])?.name, "尼崎")
        XCTAssertEqual(world.station(id: stops[1][1])?.name, "大物")
        XCTAssertEqual(stops[1].last, stops[2].first)
        XCTAssertEqual(world.station(id: stops[2][0])?.name, "大阪難波")
        let heights = SharedStationLayoutTests.overGround(stops[2][0], in: world)
        XCTAssertEqual(heights.count, 8)
        XCTAssertTrue(heights.allSatisfy { $0 < 0 })
        XCTAssertEqual(world.network.platforms(of: stops[1][0]).count, 4)
        XCTAssertEqual(Set(world.stations.filter(\.isDepot).map(\.name)), ["尼崎車庫", "石屋川車庫", "西大寺檢車區"])
        XCTAssertNotNil(session.lineRemovalRefusal(lines[0].id))
        XCTAssertNotNil(session.lineRemovalRefusal(lines[1].id))
    }

    func testRebuyNaraLine() throws {
        try RealLineBoughtAgainTests.boughtAgain(Self.ids, removing: ["kintetsu:A"]) {
            let game = try Self.shared().game(Self.real)
            game.checkBought(Self.ids)
            return game.session
        }
    }

    func testCommuterFormationsAndReadings() throws {
        // Decision 1755: six cars on all three, and the Nara Line's own
        // 5820 series where Hanshin's 1000 stood in.
        let expected = [("hanshin1000", 6), ("hanshin1000", 6), ("kintetsu5820", 6)]
        for (id, (key, cars)) in zip(Self.ids, expected) {
            let formation = try XCTUnwrap(RealLineStock.formation(ofRealLine: id))
            XCTAssertEqual(formation.key, key, id)
            XCTAssertEqual(formation.cars, cars)
            XCTAssertEqual(Map3DTrainSet.set(forKey: formation.key, count: cars)?.fixedCars, cars)
        }
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("大物"), "だいもつ")
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("青木"), "おおぎ")
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("尼崎泳池前"), "あまがさきせんたーぷーるまえ")
        XCTAssertEqual(CabSpeechLanguage.enUS.spokenName("近鉄日本橋"), "kintetsu nippombashi")
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("Osaka-Uehommachi"), "おおさかうえほんまち")
    }
}

@MainActor
final class KansaiWave2AInterchangeTests: XCTestCase {
    // Decision 2541: the two orders' lines laid out side by side.
    private static var games: KansaiBoughtGames?

    override class func tearDown() {
        MainActor.assumeIsolated {
            games?.end()
            games = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    func testBothPurchaseOrders() throws {
        let privateLines = KansaiWave2AHanshinKintetsuTests.ids
        let others = ["jrwest:O", "osakametro:M"]
        let orders = [others + privateLines, privateLines + others], plans = orders.map { KansaiBoughtGames.Plan.lines($0) }
        let games = KansaiBoughtGames(plans)
        Self.games = games
        for (order, game) in zip(orders, try games.games(plans)) {
            game.checkBought(order)
            let world = game.session.world, laidBy = game.laidBy
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            for (name, upper, lower) in [("福島", "jrwest:O", "hanshin:HS"), ("西九條", "hanshin:HSN", "jrwest:O"), ("鶴橋", "jrwest:O", "kintetsu:A")] {
                let stations = world.stations.filter { $0.name == name }
                XCTAssertEqual(stations.count, 1, name)
                let station = try XCTUnwrap(stations.first)
                func heights(_ line: String) -> [Int64] {
                    laid.filter { $0.station == station.id && $0.line == line }.flatMap(\.points).map(\.z)
                }
                let top = try XCTUnwrap(heights(upper).min(), name)
                let bottom = try XCTUnwrap(heights(lower).max(), name)
                XCTAssertGreaterThanOrEqual(top - bottom, TrackStructure.clearance, name)
            }
            for name in ["難波", "大阪難波"] {
                XCTAssertEqual(world.stations.count { $0.name == name }, 1, name)
            }
        }
    }
}

@MainActor
final class KansaiWave2ADayTests: XCTestCase {
    func testFirstAndLastDeparturesBothWays() throws {
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        let ids = KansaiWave2AHanshinKintetsuTests.ids
        try TimetableCheckupAllBoughtTests.buyAsSold(ids, in: session)
        var world = session.world
        var stuck = 0
        for _ in 0..<(24 * 60) {
            try world.advance(ticks: 1)
            if !world.deadlockedTrains().isEmpty { stuck += 1 }
        }
        XCTAssertEqual(stuck, 0)
        // Follow the midnight departures to the ends. Empty stock
        // returning to the yard may wait for a berth during the night.
        for _ in 0..<(2 * 60) {
            try world.advance(ticks: 1)
            for train in world.deadlockedTrains() {
                XCTAssertEqual(world.train(id: train)?.isDeadheading, true, "blocked passenger service")
            }
        }
        XCTAssertTrue(world.deadlockedTrains().isEmpty)
        XCTAssertTrue(world.trains.allSatisfy { $0.execution == nil })
        for id in ids {
            let line = try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) })
            XCTAssertTrue(line.runDays.allSatisfy { $0 == 0 }, id)
            for from in [0, line.stops.count - 1] {
                let runs = line.runs.indices.filter {
                    line.runs[$0].from == from && line.runs[$0].to == line.stops.count - 1 - from
                }
                // Decision 1693: the Hanshin Main Line's trains toward
                // 大阪梅田 leave five minutes after those from it.
                let back: Int64 = id == "hanshin:HS" && world.station(id: line.stops[from])?.name == "元町" ? 300 : 0
                for departure: Int64 in [18_000 + back, 86_400 + back] {
                    let index = try XCTUnwrap(runs.first { line.runs[$0].times.first?.departure == departure }, "\(id) \(from) \(departure)")
                    XCTAssertEqual(line.runDays[index], 0, "\(id) \(from) \(departure)")
                }
            }
        }
    }
}
