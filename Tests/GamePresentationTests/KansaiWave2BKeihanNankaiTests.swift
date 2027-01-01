@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1349 (KANSAI-WAVE2B-KEIHAN-NANKAI): Keihan's Main and Oto
/// Lines with its Nakanoshima Line, and Nankai's Main Line with its
/// Airport Line, each company's two lines sold together: bought on the
/// real ground and on flat ground, removed and bought again, drawn as
/// their trains and announced by their names.
@MainActor
final class KansaiWave2BKeihanNankaiTests: XCTestCase {
    static let keihan = ["keihan:KH", "keihan:KHN"]
    static let nankai = ["nankai:NK", "nankai:NKA"]
    static let ids = keihan + nankai

    // Decision 2531: what the tests below begin with, each bought once.
    private static let real = KansaiBoughtGames.Plan.sold(ids), flat = KansaiBoughtGames.Plan.sold(ids, .init(flat: true))
    private static let keihanAlone = KansaiBoughtGames.Plan.sold(keihan), nankaiAlone = KansaiBoughtGames.Plan.sold(nankai)
    private static var games: KansaiBoughtGames?

    private static func shared() -> KansaiBoughtGames {
        let shared = games ?? KansaiBoughtGames([flat, real, keihanAlone, keihanAlone, nankaiAlone, nankaiAlone])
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

    /// What each bundle is: its lines, their Japanese names, their stops
    /// and trains, and the station the two share.
    private static let bundles: [(ids: [String], japanese: [String], stops: [Int], trains: [Int], shared: String)] = [
        // Decision 1711: Keihan Main 28 -> 32 sets, Nankai Main 24 -> 28 sets.
        (keihan, ["京阪本線・鴨東線", "京阪中之島線"], [42, 5], [32, 4], "天滿橋"),
        (nankai, ["南海本線", "南海空港線"], [41, 3], [28, 4], "泉佐野"),
    ]

    func testBuyOnTheRealGround() throws {
        try checkPurchase(flat: false)
    }

    func testBuyOnFlatGround() throws {
        try checkPurchase(flat: true)
    }

    private func checkPurchase(flat: Bool) throws {
        let game = try Self.shared().game(flat ? Self.flat : Self.real), session = game.session
        XCTAssertEqual(game.purchases.count, Self.bundles.count)
        for (bundle, purchase) in zip(Self.bundles, game.purchases) {
            let listed = purchase.offer.bundle
            XCTAssertEqual(listed.lines.map(\.id), bundle.ids)
            XCTAssertEqual(listed.lines.map { $0.name(in: .japanese) }, bundle.japanese)
            let offer = purchase.offer
            XCTAssertNil(offer.problem, "\(offer.offers.last?.line.id ?? "")")
            let plans = try XCTUnwrap(offer.acquisitions, bundle.ids[0])
            // Keihan's each on a way of its own, meeting at the station they
            // share; Nankai's Airport Line leaves the Main Line's own track
            // at Izumisano (decision 2386).
            XCTAssertEqual(plans.map { $0.joins?.line }, [nil, bundle.ids == Self.nankai ? "nankai:NK" : nil], bundle.ids[0])
            XCTAssertTrue(purchase.isBought, purchase.message)
            let world = purchase.world
            let lines = try bundle.ids.map { id in
                try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) }, id)
            }
            XCTAssertEqual(lines.map { $0.stops.count }, bundle.stops)
            XCTAssertEqual(lines.map { $0.assignedTrains.count }, bundle.trains)
            // One station where the two meet, both lines calling at it,
            // each with platforms of its own, all at one height.
            let stations = world.stations.filter { $0.name == bundle.shared }
            XCTAssertEqual(stations.count, 1, bundle.shared)
            let station = try XCTUnwrap(stations.first)
            for line in lines {
                XCTAssertTrue(line.stops.contains(station.id), "\(line.name) calls at \(bundle.shared)")
            }
            XCTAssertGreaterThanOrEqual(world.network.platforms(of: station.id).count, 4, bundle.shared)
            let levels = world.network.platforms(of: station.id).compactMap { platform in
                world.trackGeometry(of: platform.edge).map {
                    Double($0.location(at: (platform.start + platform.end) / 2).position.z) / SharedStationLayoutTests.metre
                }
            }
            let low = try XCTUnwrap(levels.min()), high = try XCTUnwrap(levels.max())
            XCTAssertLessThanOrEqual(high - low, 0.5, "\(bundle.shared): \(levels)")
            if bundle.shared == "天滿橋" {
                let depths = SharedStationLayoutTests.overGround(station.id, in: world)
                XCTAssertTrue(depths.allSatisfy { $0 < 0 }, "Temmabashi under the ground: \(depths)")
            }
        }
        // Nothing of the four is left on sale, and no train starts the
        // day in a deadlock.
        XCTAssertTrue(session.realLineBundles.allSatisfy { bundle in !bundle.lines.contains { Self.ids.contains($0.id) } })
        XCTAssertTrue(session.world.deadlockedTrains().isEmpty)
        XCTAssertEqual(session.world.ground.isMapped, !flat)
    }

    func testRebuyKeihansLines() throws {
        try RealLineBoughtAgainTests.boughtAgain(Self.keihan) {
            let game = try Self.shared().game(Self.keihanAlone)
            game.checkBought(Self.keihan)
            return game.session
        }
    }

    /// Decision 2386: the Airport Line on the Main Line's track at Izumisano
    /// goes first: bought again alone it stands on the same platforms, and
    /// both do bought again together.
    func testRebuyNankaisLines() throws {
        let games = Self.shared()
        func bought() throws -> GameSession {
            let game = try games.game(Self.nankaiAlone)
            game.checkBought(Self.nankai)
            return game.session
        }
        let all = try KansaiHanwaKankuTests.removedAndLaidOutAgain(Self.nankai, in: bought(), by: games)
        try RealLineBoughtAgainTests.boughtAgain(Self.nankai, removing: ["nankai:NKA"], bought)
        try all()
    }

    func testFormationsGaugesAndNames() throws {
        // Decision 1461: the Main Line draws the 8300 series' four cars;
        // its trains still have the six cars they were bought with.
        // Decision 1810 & decision 1813: the Nakanoshima Line draws its own eight-car
        // 3000 series and seven-car 13000 series commuters; the Main Line adds 3000
        // and 13000 series alongside its 8000 series primary.
        for (id, key, cars, bought) in [("keihan:KH", "keihan8000", 8, 8), ("keihan:KHN", "keihan3000", 8, 8),
                                        ("nankai:NK", "nankai8300", 4, 6), ("nankai:NKA", "nankai50000", 6, 6)] {
            let formation = try XCTUnwrap(RealLineStock.formation(ofRealLine: id), id)
            XCTAssertEqual(formation.key, key, id)
            XCTAssertEqual(formation.cars, cars, id)
            XCTAssertNotNil(Map3DTrainSet.set(forKey: formation.key, count: cars), id)
            let parts = id.split(separator: ":").map(String.init)
            XCTAssertEqual(DemoRealLines.cars(ofLine: "\(parts[0])|\(parts[1])", system: parts[0]), bought, id)
        }
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KH", number: 1), Map3DKeihan13000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KH", number: 2), Map3DKeihan3000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KHN", number: 1), Map3DKeihan13000.key)
        XCTAssertNotNil(Map3DTrainSet.set(forKey: Map3DKeihan13000.key, count: Map3DKeihan13000.cars))
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "nankai:NK", number: 1), Map3DNankai12000.key)
        XCTAssertNotNil(Map3DTrainSet.set(forKey: Map3DNankai12000.key, count: Map3DNankai12000.cars))
        XCTAssertEqual(TrackGauge.ofRealLine("keihan:KH"), .standard)
        XCTAssertEqual(TrackGauge.ofRealLine("keihan:KHN"), .standard)
        XCTAssertEqual(TrackGauge.ofRealLine("nankai:NK"), .cape)
        XCTAssertEqual(TrackGauge.ofRealLine("nankai:NKA"), .cape)
        for (id, english, chinese, japanese) in [
            ("keihan", "Keihan Electric Railway", "京阪電鐵", "京阪電気鉄道"),
            ("nankai", "Nankai Electric Railway", "南海電鐵", "南海電気鉄道"),
        ] {
            let system = try XCTUnwrap(RealRailways.System.everyOverseas.first { $0.id == id }, id)
            XCTAssertEqual(system.name(in: .english), english)
            XCTAssertEqual(system.name(in: .traditionalChinese), chinese)
            XCTAssertEqual(system.name(in: .japanese), japanese)
            XCTAssertEqual(OverseasMap.map(ofSystem: id), .kansai)
        }
    }

    func testStationReadings() {
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("樟葉"), "くずは")
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("關目"), "せきめ")
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("浪花橋"), "なにわ橋")
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("Gion-shijo"), "ぎおんしじょう")
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("天下茶屋"), "てんがちゃや")
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("蛸地藏"), "たこじぞう")
        XCTAssertEqual(CabSpeechLanguage.jaJP.spokenName("孝子"), "きょうし")
        XCTAssertEqual(CabSpeechLanguage.enUS.spokenName("岸里玉出"), "kishinosato tamade")
        XCTAssertEqual(CabSpeechLanguage.enUS.spokenName("石清水八幡宮"), "iwashimizu hachimangu")
        XCTAssertEqual(CabSpeechLanguage.enUS.spokenName("和歌山大学前"), "wakayama daigaku mae")
    }
}

/// Decision 1349: the four lines beside the lines they meet, bought before
/// them and after them: one station where two lines share a name, each
/// line on its real level.
@MainActor
final class KansaiWave2BInterchangeTests: XCTestCase {
    // Decision 2531: every order the tests below buy, laid out side by side
    // from the first test on.
    private static let others = ["jrwest:O", "osakametro:M"], jr = ["jrwest:R", "jrwest:S", "jrwest:HRK"]
    private static let osakaOrders = [others + KansaiWave2BKeihanNankaiTests.ids, KansaiWave2BKeihanNankaiTests.ids + others]
    private static let airportOrders = [jr + KansaiWave2BKeihanNankaiTests.nankai, KansaiWave2BKeihanNankaiTests.nankai + jr]
    private static var games: KansaiBoughtGames?

    private static func shared() -> KansaiBoughtGames {
        let shared = games ?? KansaiBoughtGames((osakaOrders + airportOrders).map { .lines($0) })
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

    /// The platforms `line` laid at the one station named `name`, their
    /// heights.
    private static func heights(
        of line: String, at name: String, in world: GameWorld, laid: [SharedStationLayoutTests.Laid], _ order: [String]
    ) throws -> [Int64] {
        let stations = world.stations.filter { $0.name == name }
        XCTAssertEqual(stations.count, 1, "\(order): one \(name)")
        let station = try XCTUnwrap(stations.first)
        let own = try XCTUnwrap(world.acquisition(of: line)?.line.flatMap { world.line(id: $0) }, line)
        XCTAssertTrue(own.stops.contains(station.id), "\(order): \(line) calls at \(name)")
        return laid.filter { $0.station == station.id && $0.line == line }.flatMap(\.points).map(\.z)
    }

    /// Keihan over the Loop Line at Kyobashi and Nankai over it at
    /// Shin-Imamiya, Nankai's Namba on its viaduct over the Midosuji
    /// Line's under the street, Keihan's Yodoyabashi at the Midosuji
    /// Line's depth, and the Nakanoshima Line under the Midosuji Line
    /// beside Oebashi, a station of its own.
    func testOsakasInterchangesBothPurchaseOrders() throws {
        for (order, game) in zip(Self.osakaOrders, try Self.shared().games(Self.osakaOrders.map { .lines($0) })) {
            game.checkBought(order)
            let world = game.session.world, laidBy = game.laidBy
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            for (name, upper, lower) in [("京橋", "keihan:KH", "jrwest:O"), ("新今宮", "nankai:NK", "jrwest:O"), ("難波", "nankai:NK", "osakametro:M")] {
                let top = try XCTUnwrap(Self.heights(of: upper, at: name, in: world, laid: laid, order).min(), "\(order): \(name)")
                let bottom = try XCTUnwrap(Self.heights(of: lower, at: name, in: world, laid: laid, order).max(), "\(order): \(name)")
                XCTAssertGreaterThanOrEqual(top - bottom, TrackStructure.clearance, "\(order): \(name)")
            }
            // Yodoyabashi: one station, the two lines' platforms at one depth.
            let keihan = try Self.heights(of: "keihan:KH", at: "淀屋橋", in: world, laid: laid, order)
            let midosuji = try Self.heights(of: "osakametro:M", at: "淀屋橋", in: world, laid: laid, order)
            let all = keihan + midosuji
            XCTAssertLessThanOrEqual(Double((all.max() ?? 0) - (all.min() ?? 0)), SharedStationLayoutTests.metre / 2, "\(order): 淀屋橋")
            // Oebashi and Naniwabashi are no part of Yodoyabashi, and the
            // Nakanoshima Line's tunnel is a crossing's clearance under
            // the Midosuji Line's.
            for name in ["大江橋", "浪花橋", "北濱", "天滿橋", "泉佐野"] {
                XCTAssertEqual(world.stations.count { $0.name == name }, 1, "\(order): \(name)")
            }
            let oebashi = try XCTUnwrap(Self.heights(of: "keihan:KHN", at: "大江橋", in: world, laid: laid, order).max(), "\(order): 大江橋")
            let over = try XCTUnwrap(midosuji.min(), "\(order): 淀屋橋")
            XCTAssertGreaterThanOrEqual(over - oebashi, TrackStructure.clearance, "\(order): the Nakanoshima Line under the Midosuji Line")
            XCTAssertTrue(world.deadlockedTrains().isEmpty, "\(order)")
        }
    }

    /// Nankai's Airport Line beside JR's Kansai Airport Line: Rinku Town
    /// and Kansai Airport one station each, the two lines' platforms side
    /// by side at one height, whichever company is bought first.
    func testTheAirportLinesShareRinkuTownAndTheAirport() throws {
        for (order, game) in zip(Self.airportOrders, try Self.shared().games(Self.airportOrders.map { .lines($0) })) {
            game.checkBought(order)
            let world = game.session.world, laidBy = game.laidBy
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            for name in ["臨空城", "關西機場"] {
                let own = try Self.heights(of: "nankai:NKA", at: name, in: world, laid: laid, order)
                let theirs = try Self.heights(of: "jrwest:S", at: name, in: world, laid: laid, order)
                XCTAssertFalse(own.isEmpty, "\(order): Nankai's platforms at \(name)")
                XCTAssertFalse(theirs.isEmpty, "\(order): JR's platforms at \(name)")
                let all = own + theirs
                XCTAssertLessThanOrEqual(Double((all.max() ?? 0) - (all.min() ?? 0)), SharedStationLayoutTests.metre / 2, "\(order): \(name)")
            }
            // Decision 2049: across one island at Rinku Town.
            XCTAssertEqual(try Self.gap("臨空城", in: world, laidBy), RealLineAcquisition.islandSpacing / SharedStationLayoutTests.metre, accuracy: 0.5, "\(order)")
            XCTAssertEqual(world.stations.count { $0.name == "泉佐野" }, 1, "\(order)")
            let found = SharedStationLayoutTests.stacked(laid, in: world).filter { $0.hasPrefix("臨空城: ") || $0.hasPrefix("關西機場: ") || $0.hasPrefix("泉佐野: ") }
            XCTAssertEqual(found, [], "\(order)")
            XCTAssertTrue(world.deadlockedTrains().isEmpty, "\(order)")
        }
    }

    /// Decision 2049: a game that bought Nankai's lines before the Airport
    /// Line shared Rinku Town's island, its track out in the whole lane.
    /// It loads with that track as it was, JR's lines are still sold beside
    /// it, and the Airport Line removed and bought again comes in to the
    /// island.
    func testAnOlderGameKeepsTheAirportLineWhereItWasLaid() throws {
        let games = Self.shared()
        games.beginTheRest()
        let bought = try games.opened(.init())
        _ = try games.buy(KansaiWave2BKeihanNankaiTests.nankai, on: bought) {
            $0.lanes["nankai:NKA"] = [RealLineLane(beside: "jrwest:S", offset: 25, turnCosine: 0.5)]
        }
        let saved = try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: bought.world))).world
        XCTAssertEqual(saved, bought.world)
        let session = try games.opened(.init())
        session.world = saved
        let track = Set(try XCTUnwrap(saved.acquisition(of: "nankai:NKA")?.track))
        func laid(_ edges: Set<TrackEdgeID>) -> [TrackEdgeID: TrackGeometry] {
            edges.reduce(into: [:]) { $0[$1] = session.world.trackGeometry(of: $1) }
        }
        let before = laid(track)
        XCTAssertEqual(before.count, track.count)

        var laidBy: [TrackPlatform: String] = [:]
        for platform in saved.network.platforms { laidBy[platform] = track.contains(platform.edge) ? "nankai:NKA" : "nankai:NK" }
        laidBy.merge(try games.buy(Self.jr, on: session)) { own, _ in own }
        XCTAssertEqual(laid(track), before, "JR's lines leave the Airport Line's track as it was")
        XCTAssertGreaterThan(try Self.gap("臨空城", in: session.world, laidBy), 40)
        for _ in 0..<60 { try session.world.advance(ticks: 1) }
        XCTAssertTrue(session.world.deadlockedTrains().isEmpty)

        session.selectLine(try XCTUnwrap(session.world.acquisition(of: "nankai:NKA")?.line))
        session.removeSelectedLine()
        XCTAssertNil(session.world.acquisition(of: "nankai:NKA"), session.message?.text ?? "")
        laidBy = laidBy.filter { $0.value != "nankai:NKA" }
        let left = laidBy
        laidBy = try games.buy(["nankai:NKA"], on: session).merging(left) { $1 }
        XCTAssertEqual(try Self.gap("臨空城", in: session.world, laidBy), RealLineAcquisition.islandSpacing / SharedStationLayoutTests.metre, accuracy: 0.5)
    }

    /// The nearest two tracks of Nankai's Airport Line and JR's at the
    /// station `name`, in metres.
    private static func gap(_ name: String, in world: GameWorld, _ laidBy: [TrackPlatform: String]) throws -> Double {
        let station = try XCTUnwrap(world.stations.first { $0.name == name }, name)
        let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
        return try XCTUnwrap(SharedStationLayoutTests.between("nankai:NKA", "jrwest:S", at: station.id, in: laid), name).distance
    }
}

/// Decision 1349: the four lines bought as they are sold and played a
/// whole day under the realistic rules: no deadlock, and the first and
/// the last train of each line sent both ways.
@MainActor
final class KansaiWave2BDayTests: XCTestCase {
    /// The first and the last departure of each line's whole run, either
    /// way (`tools/kansai-map/extract_kansai_runs.py`): 05:00 and 24:00,
    /// the Airport Line's 05:30 and 23:30.
    private static let departures: [String: [Int64]] = [
        "keihan:KH": [18_000, 86_400],
        "keihan:KHN": [18_000, 86_400],
        "nankai:NK": [18_000, 86_400],
        "nankai:NKA": [19_800, 84_600],
    ]

    func testFirstAndLastDeparturesBothWays() throws {
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        let ids = KansaiWave2BKeihanNankaiTests.ids
        try TimetableCheckupAllBoughtTests.buyAsSold(ids, in: session)
        var world = session.world
        var stuck = 0
        for _ in 0..<(24 * 60) {
            try world.advance(ticks: 1)
            if !world.deadlockedTrains().isEmpty { stuck += 1 }
        }
        XCTAssertEqual(stuck, 0, "minutes of the day with a deadlock")
        // Follow the night to the timetable's last arrival. The midnight
        // departures reach the ends at 01:20 and 01:26; the trains that
        // end the day at the far end then run back empty, the length of
        // the line, to the stations they stand at overnight (the map
        // pack's positioning runs): the last is timetabled into Sakai at
        // 02:39:57, and half an hour is allowed for running late (they
        // came in up to ten minutes late, the last at 02:49). Nothing
        // leaves again before 04:56.
        // Decision 1711: the two Main Lines' times hold the game's
        // station, so the midnight departures reach the ends at 01:31
        // and 01:37 and the last empty run is timetabled into Ishizugawa
        // at 02:55:39.
        let lines = try ids.map { id in try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) }, id) }
        let lastArrival = try XCTUnwrap(lines.flatMap(\.runs).compactMap { $0.times.last?.arrival }.max())
        XCTAssertEqual(lastArrival, 96_939, "the timetable's last arrival")
        while world.clock.now.seconds < lastArrival + 30 * 60 {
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
                for departure in try XCTUnwrap(Self.departures[id]) {
                    let index = try XCTUnwrap(runs.first { line.runs[$0].times.first?.departure == departure }, "\(id) \(from) \(departure)")
                    XCTAssertEqual(line.runDays[index], 0, "\(id) \(from) \(departure)")
                }
            }
        }
    }
}
