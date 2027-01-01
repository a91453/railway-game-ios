import Foundation
import GameCore
@testable import GameCoreC
@testable import GamePresentation
import XCTest

/// Decisions 2229 and 2241: the lines of Hong Kong, Rovaniemi, Kansai and
/// Kyushu in the build catalog of the C ABI are the ones GamePresentation
/// sells there, can be bought and run, and Taiwan's nine are as they were.
@MainActor
final class OverseasLineCatalogTests: XCTestCase {
    private nonisolated static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Resources")

    private nonisolated static func pack(_ map: OverseasMap) -> MapPack? {
        MapPack(root: resources.appendingPathComponent("MapPacks/\(map.packFolder)"))
    }

    /// A game on `map` with its railways and its people, as the iOS
    /// launcher starts it.
    private static func session(_ map: OverseasMap, _ railways: RealRailways) throws -> GameSession {
        let ground = try OverseasGround(city: map, pack: XCTUnwrap(pack(map)))
        // The whole of a map bought tile by tile (Kansai's and Kyushu's), as a game of the C ABI has it.
        var world = GameWorld.newOverseasGame(ground, wholeMap: true, balance: Money(100_000_000_000_000))
        try world.mapGround()
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = railways
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        return session
    }

    /// Decision 2541: another game on `blank`'s map, as ``session(_:_:)``
    /// opens one, without the map read again. `blank` has nothing bought.
    private static func another(_ blank: GameSession) -> GameSession {
        let session = GameSession(world: blank.world, language: .traditionalChinese)
        session.railways = blank.railways
        session.population = blank.population
        session.water = blank.water
        session.heights = blank.heights
        session.realRailwayTracesMemo = blank.realRailwayTracesMemo
        session.buyableRealLinesMemo = blank.buyableRealLinesMemo
        return session
    }

    /// What ``sideBySide(_:_:)``'s threads share, read and written with `state` held.
    private final class SideBySide<T>: @unchecked Sendable {
        let state = NSCondition()
        var next = 0, working = 0, results: [Int: Result<T, any Error>] = [:]
    }

    /// Decision 2541: `work` of 0 to `count - 1` on at most four threads, a CI
    /// runner's cores, each with the stack a debug build of an offer needs;
    /// returned in that order once every thread has ended. What is made is
    /// looked at by the test, on its own thread.
    private nonisolated static func sideBySide<T>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> T) throws -> [T] {
        let made = SideBySide<T>()
        made.working = min(4, count)
        for _ in 0..<made.working {
            let thread = Thread {
                while let index = made.state.withLock({ () -> Int? in
                    guard made.next < count else {
                        made.working -= 1
                        made.state.broadcast()
                        return nil
                    }
                    made.next += 1
                    return made.next - 1
                }) {
                    let result = Result { try work(index) }
                    made.state.withLock { made.results[index] = result }
                }
            }
            thread.stackSize = 16 << 20
            #if os(macOS)
            thread.qualityOfService = .userInitiated
            #endif
            thread.start()
        }
        return try made.state.withLock {
            while made.working > 0 { made.state.wait() }
            return try (0..<count).map { try made.results[$0]!.get() }
        }
    }

    /// The runs ahead (`NightSkip`) the purchases asked for wait for the main
    /// actor, each with a copy of its world: they find their games gone and end.
    override class func tearDown() {
        MainActor.assumeIsolated { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5)) }
        super.tearDown()
    }

    private static func railways(_ map: OverseasMap) throws -> RealRailways {
        let loaded = RealRailways.load(overseas: [map], pack: { pack($0) }) { name, ext in
            try Data(contentsOf: resources.appendingPathComponent("RealRailways/\(name).\(ext)"))
        }
        XCTAssertEqual(loaded.issues, [])
        return try XCTUnwrap(loaded.railways)
    }

    /// A system's lines in its map pack.
    private struct SystemFile: Decodable {
        struct Line: Decodable {
            struct Station: Decodable {
                let name: String
                let lat: Double
                let lon: Double
            }

            let id: String
            let name: String
            let color: String
            let peakHeadwaySec: Int64?
            let stations: [Station]
        }

        let lines: [Line]
    }

    // MARK: - The same lines as GamePresentation's

    /// Which lines, in which order, and each one's name, colour, stations,
    /// places, trains, way of running and headway. Returns the map's game,
    /// nothing bought in it.
    @discardableResult
    private func checkLines(_ map: OverseasMap, _ catalog: [CatalogLineSpec], signals: Set<String> = []) throws -> GameSession {
        let blank = try Self.session(map, Self.railways(map))
        let onSale = blank.buyableRealLines
        XCTAssertEqual(catalog.map(\.key), onSale.map(\.id))
        XCTAssertEqual(Set(catalog.map(\.code)).count, catalog.count, "a code names one line of the map")
        var files: [String: [SystemFile.Line]] = [:]
        for (spec, line) in zip(catalog, onSale) {
            let key = spec.key
            let system = String(key.prefix { $0 != ":" })
            if files[system] == nil {
                let file = Self.resources.appendingPathComponent("MapPacks/\(map.packFolder)/\(system).json")
                files[system] = try JSONDecoder().decode(SystemFile.self, from: Data(contentsOf: file)).lines
            }
            let source = try XCTUnwrap(files[system]?.first { "\(system):\($0.id)" == key }, key)
            let stations = source.stations.filter { !signals.contains($0.name) }
            XCTAssertEqual(spec.name, line.chinese, key)
            XCTAssertEqual(spec.colorRgb, Int(source.color.dropFirst(), radix: 16), key)
            XCTAssertEqual(spec.stops.map(\.name), line.stops.filter { !signals.contains($0) }, key)
            XCTAssertEqual(spec.stops.map(\.name), stations.map(\.name), key)
            XCTAssertEqual(spec.stops.map(\.latitude), stations.map(\.lat), key)
            XCTAssertEqual(spec.stops.map(\.longitude), stations.map(\.lon), key)
            XCTAssertEqual(spec.carsPerTrain, line.cars, key)
            XCTAssertEqual(spec.trainType, line.trainType, key)
            XCTAssertEqual(spec.keepsRight, line.keepsRight, key)
            XCTAssertEqual(spec.isRing, line.isRing, key)
            XCTAssertEqual(spec.isLightRail, line.tier == .lightRail, key)
            XCTAssertEqual(spec.isStateTrack, system == "vr", key)
            // Whole minutes, and the longest wait a line can be set to for those with fewer trains a day.
            XCTAssertEqual(spec.defaultHeadwayMinutes, source.peakHeadwaySec.map { min(60, ($0 + 59) / 60) } ?? 60, key)
            XCTAssertNotNil(LineCode(spec.code), key)
        }
        return blank
    }

    /// What the purchase on iOS of the lines `keys` brings, and what their stations' riders are then.
    /// `trains` are the lines sold here with fewer; `after` those iOS sells once another is bought.
    /// Each line is bought in a game of its own, like `blank`; their offers are laid out side by side.
    private func checkPurchases(
        _ map: OverseasMap, _ catalog: [CatalogLineSpec], _ blank: GameSession, keys: [String]? = nil, trains: [String: Int], after: [String: String] = [:]
    ) throws {
        let handle = try Self.create(map.regionID.rawValue, 1)
        defer { worldFree(handle) }
        let quotes = catalog.contains(where: \.isStateTrack) ? self.catalog(handle) : []
        let specs = catalog.filter { keys?.contains($0.key) ?? true }
        // The lines sold on the blank map, those another waits for among them, then the rest.
        let hosts = Set(specs.compactMap { after[$0.key] })
        let first = catalog.map(\.key).filter { key in after[key] == nil && (hosts.contains(key) || specs.contains { $0.key == key }) }
        var offers = try Self.offers(first.map { ($0, blank) })
        var games: [String: GameSession] = [:]
        for host in hosts {
            let session = Self.another(blank)
            XCTAssertTrue(session.acquireRealLine(try XCTUnwrap(offers[host], host)), host)
            session.cancelNightSkipLookAhead()
            games[host] = session
        }
        offers.merge(try Self.offers(specs.compactMap { spec in after[spec.key].flatMap { games[$0] }.map { (spec.key, $0) } })) { $1 }
        for spec in specs {
            let key = spec.key
            let session = after[key].flatMap { games[$0] } ?? Self.another(blank)
            let offer = try XCTUnwrap(offers.removeValue(forKey: key), key)
            let price = try XCTUnwrap(offer.price, offer.problem ?? key)
            let bought = try XCTUnwrap(offer.acquisition, key).trainsBought
            XCTAssertEqual(spec.initialTrains, trains[key] ?? bought, key)
            XCTAssertLessThanOrEqual(spec.initialTrains, bought, key)
            XCTAssertTrue(session.acquireRealLine(offer), key)
            session.cancelNightSkipLookAhead()
            for stop in spec.stops {
                let station = try XCTUnwrap(session.world.stations.first { $0.name == stop.name }, "\(key) \(stop.name)")
                let demand = try XCTUnwrap(session.world.stationDemand(of: station.id), "\(key) \(stop.name)")
                XCTAssertEqual(stop.demandKind, demand.kind, "\(key) \(stop.name)")
                XCTAssertEqual(stop.dailyTrips, demand.dailyTrips, "\(key) \(stop.name)")
            }

            // The same price for the same train, and in Finland, where the
            // track is the state's, for the whole line.
            let box = try XCTUnwrap(WorldBox.from(handle))
            XCTAssertEqual(price.trains.amount, Int64(bought) * box.world.purchaseCost(of: spec.trainType, cars: spec.carsPerTrain).amount, key)
            if spec.isStateTrack { XCTAssertEqual(quotes.first { $0.key == key }?.cost, price.total.amount, key) }
        }
    }

    /// The offer of each line in the game it is to be bought in, by the line.
    private static func offers(_ lines: [(key: String, game: GameSession)]) throws -> [String: RealLineOffer] {
        let asked = try lines.map { key, game in (line: try XCTUnwrap(game.buyableRealLines.first { $0.id == key }, key), laying: game.realLineLaying) }
        let offers = try sideBySide(asked.count) { asked[$0].laying.offer(for: asked[$0].line) }
        return Dictionary(uniqueKeysWithValues: zip(lines.map(\.key), offers))
    }

    func testHongKongSellsWhatGamePresentationDoes() throws {
        let blank = try checkLines(.hongKong, hongKongLineCatalog)
        // Fewer than the purchase on iOS brings where the plainer track holds no more.
        try checkPurchases(.hongKong, hongKongLineCatalog, blank, trains: [
            "hkmtr:TCL": 6, "hkmtr:AEL": 4, "hkmtr:EAL_LMC": 2, "hkmtr:SIL": 4,
        ])
    }

    func testRovaniemiSellsWhatGamePresentationDoes() throws {
        try checkPurchases(.rovaniemi, rovaniemiLineCatalog, checkLines(.rovaniemi, rovaniemiLineCatalog), trains: [:])
    }

    /// Fewer trains than the purchase on iOS brings, where more stop each other on track with no depot.
    private nonisolated static let kansaiFleets: [String: Int] = [
        "osakametro:M": 10, "sanyoshinkansen:SYK": 3, "tokaidoshinkansen:TK": 4, "jrwest:A": 14, "jrwest:O": 14,
        "hankyu:HK": 14, "jrwest:R": 18, "hanshin:HS": 16, "keihan:KH": 22, "keihan:KHN": 3, "nankai:NK": 20, "nankai:NKA": 2,
    ]

    private nonisolated static let kyushuFleets: [String: Int] = [
        "fksubway:K": 8, "fksubway:H": 4, "fksubway:N": 10, "kyushushinkansen:KS": 8, "jrkyushu:HH": 4, "jrkyushu:NP": 7,
        "jrkyushu:NS": 6, "sanyoshinkansen:SY": 5, "kumamotocity:A": 13, "kumamotocity:B": 7, "nagasakitram:1": 12,
        "nagasakitram:3": 8, "kagoshimatram:1": 14, "kagoshimatram:2": 10,
    ]

    /// Every line's names, places and trains; the purchases of the short ones, as laying a
    /// long one on iOS takes up to a minute here. The rest's riders are held to
    /// what those purchases gave by ``testTheLongLinesRidersAreAsBought()``.
    func testKansaiSellsWhatGamePresentationDoes() throws {
        let blank = try checkLines(.kansai, kansaiLineCatalog)
        try checkPurchases(.kansai, kansaiLineCatalog, blank, keys: Self.kansaiBought, trains: Self.kansaiFleets)
    }

    func testKyushuSellsWhatGamePresentationDoes() throws {
        // Tateno's switchback is a signal station, where nobody gets on or off.
        let blank = try checkLines(.fukuoka, kyushuLineCatalog, signals: ["立野折返線"])
        try checkPurchases(
            .fukuoka, kyushuLineCatalog, blank, keys: Self.kyushuBought, trains: Self.kyushuFleets,
            after: ["kumamotocity:B": "kumamotocity:A", "kagoshimatram:2": "kagoshimatram:1"]
        )
    }

    private nonisolated static let kansaiBought = [
        "osakametro:M", "sanyoshinkansen:SYK", "jrwest:O", "jrwest:S", "hanshin:HSN", "keihan:KHN", "nankai:NKA",
    ]
    private nonisolated static let kyushuBought = [
        "fksubway:K", "fksubway:H", "fksubway:N", "kumamotocity:A", "kumamotocity:B", "nagasakitram:3", "kagoshimatram:2",
        "kitakyushumonorail:KM",
    ]

    func testTheLongLinesRidersAreAsBought() {
        let long = (kansaiLineCatalog + kyushuLineCatalog).filter { !Self.kansaiBought.contains($0.key) && !Self.kyushuBought.contains($0.key) }
        XCTAssertEqual(long.map(Self.digest), [
            "TK 東海道新幹線 f4c9c raised 18 HSR 16 4 4 3 8d2429c1513867f0",
            "A JR 京都・神戶線 2d9cdb ground 0 B 7 14 3 33 a9606c45b2669ee3",
            "HK 阪急京都本線 21ab36 raised 28 B 8 14 4 28 7b73d130280ce1e8",
            "R 阪和線 f39800 ground 0 B 8 18 5 35 d344590ba52dfcd1",
            "HRK 關空特急遙 1d4e89 raised 38 B 6 5 30 6 3f8025058ec61164",
            "HS 阪神本線 73bc raised 28 B 6 16 8 33 458a272cded4cc7b",
            "KT 近鐵難波・奈良線 d71920 ground 0 B 8 18 6 24 3387e4cd8ec5a42",
            "KH 京阪本線・鴨東線 8c60 ground 0 B 8 22 6 42 25efe9b5b8166853",
            "NK 南海本線 65af ground 0 B 6 20 8 41 f04c037b81d70e90",
            "KS 九州新幹線 c8102e raised 28 HSR 8 8 15 12 17690775deada197",
            "NK 西九州新幹線 a6192e raised 18 HSR 6 3 30 5 c5698248c6f5e6ac",
            "RK 海鷗接力號 faaf18 ground 0 - 6 5 30 6 2d74a7773ae63deb",
            "HH 豐肥本線 9c5b34 ground 0 - 4 4 60 13 657a440085d7cd24",
            "NP 日豐本線（小倉—大分） 2e6db4 ground 0 - 6 7 30 12 e21c60892bf37fec",
            "NS 日豐本線（大分—宮崎機場） d9381e ground 0 - 4 6 60 30 2c4a08abc5834973",
            "SY 山陽新幹線 72bc raised 38 HSR 16 5 15 7 d96dbbc1b57e2d7",
            "N1 長崎電車1號系統 79c3 ground light 0 C 1 12 7 26 46bc56adbfc0b8bb",
            "K1 鹿兒島市電1系統 888c4 ground light 0 C 1 14 6 25 67ba33d04414db2a",
        ])
    }

    // MARK: - Through the C ABI

    private struct Entry: Equatable {
        var key = "", name = "", code = ""
        var fields: [Int64] = []
        var cost: Int64 { fields[3] }
        var isOwned: Bool { fields[4] & 1 != 0 }
    }

    private nonisolated static func create(_ code: String, _ mode: Int32) throws -> UnsafeMutableRawPointer {
        try XCTUnwrap(code.withCString { worldCreateRegionNew($0, mode) }, code)
    }

    private func catalog(_ handle: UnsafeMutableRawPointer) -> [Entry] {
        (0..<worldCatalogCount(handle)).map { index in
            var fields = [Int64](repeating: -1, count: catalogLineStride)
            var texts = [[CChar]](repeating: [CChar](repeating: 0, count: 128), count: 3)
            var key = texts[0], name = texts[1], code = texts[2]
            let length = worldCatalogInfo(handle, index, &fields, Int32(fields.count), &key, 128, &name, 128, &code, 128)
            texts = [key, name, code]
            let read = texts.map { text in String(decoding: text.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
            XCTAssertEqual(Int(length), read[0].utf8.count)
            return Entry(key: read[0], name: read[1], code: read[2], fields: fields)
        }
    }

    /// Every line of the map bought one after the other, in the order given,
    /// is one more line each time, and the trains run.
    private func buyAndRun(_ region: String, _ specs: [CatalogLineSpec], hours: Int) throws {
        let handle = try Self.create(region, 0)
        defer { worldFree(handle) }
        let box = try XCTUnwrap(WorldBox.from(handle))
        XCTAssertEqual(Int(worldCatalogCount(handle)), specs.count)
        for (count, spec) in specs.enumerated() {
            let entry = try XCTUnwrap(catalog(handle).first { $0.key == spec.key })
            XCTAssertEqual(entry.name, spec.name)
            XCTAssertEqual(entry.code, spec.code)
            XCTAssertFalse(entry.isOwned, spec.key)
            XCTAssertEqual(entry.fields[0], Int64(spec.colorRgb), spec.key)
            XCTAssertEqual(entry.fields[1], Int64(spec.stops.count), spec.key)
            XCTAssertGreaterThan(entry.fields[2], 0, spec.key)
            XCTAssertGreaterThan(entry.cost, 0, spec.key)
            XCTAssertEqual(entry.fields[5], Int64(spec.initialTrains), spec.key)
            XCTAssertEqual(entry.fields[6], Int64(spec.carsPerTrain), spec.key)
            XCTAssertEqual(entry.fields[7], spec.defaultHeadwayMinutes, spec.key)

            var spent: Int64 = 0
            var index: Int32 = -1
            XCTAssertEqual(spec.key.withCString { worldBuyLine(handle, $0, &spent, &index) }, 0, spec.key)
            XCTAssertEqual(rg_world_line_count(handle), Int32(count + 1), spec.key)
            XCTAssertEqual(index, Int32(count), spec.key)
            XCTAssertEqual(spent, 0, "\(spec.key) in a free game")
            let line = try XCTUnwrap(box.world.lines.last)
            XCTAssertEqual(line.stops.count, spec.stops.count, spec.key)
            XCTAssertEqual(line.assignedTrains.count, spec.initialTrains, spec.key)
            XCTAssertEqual(spec.key.withCString { worldBuyLine(handle, $0, nil, nil) }, 1, "\(spec.key) twice")
        }
        XCTAssertTrue(catalog(handle).allSatisfy(\.isOwned))

        guard hours > 0 else { return }
        let start = Dictionary(uniqueKeysWithValues: box.world.trains.map { ($0.id, $0.position) })
        var moved: Set<TrainID> = []
        for _ in 0..<(hours * 6) {
            XCTAssertEqual(worldAdvance(handle, 600), 1)
            for train in box.world.trains where start[train.id] != train.position { moved.insert(train.id) }
        }
        for (line, spec) in zip(box.world.lines, specs) {
            XCTAssertFalse(moved.isDisjoint(with: line.assignedTrains), "\(spec.key) stands still")
        }
    }

    func testHongKongLinesAreBoughtAndRun() throws {
        try buyAndRun("hongKong", hongKongLineCatalog, hours: 1)
    }

    func testHongKongLinesAreBoughtInTheOtherOrder() throws {
        try buyAndRun("hongKong", hongKongLineCatalog.reversed(), hours: 0)
    }

    func testRovaniemiLinesAreBoughtAndRun() throws {
        try buyAndRun("rovaniemi", rovaniemiLineCatalog, hours: 2)
        try buyAndRun("rovaniemi", rovaniemiLineCatalog.reversed(), hours: 2)
    }

    func testKansaisLinesAreBought() throws {
        try buyAndRun("kansai", kansaiLineCatalog, hours: 0)
    }

    func testKyushusLinesAreBought() throws {
        try buyAndRun("kyushu", kyushuLineCatalog, hours: 0)
    }

    /// Lines of each kind on one map, a ring, trams on one street and a monorail among them: every train stays
    /// on the track, none stop each other for good, and people ride. (All the lines of a map together run for
    /// hours in a release build; decision 2241 says how long they were watched.)
    func testJapansLinesRunTogether() throws {
        let maps: [(region: String, keys: [String])] = [
            ("kansai", ["jrwest:O", "sanyoshinkansen:SYK", "keihan:KHN", "nankai:NKA"]),
            ("kyushu", ["fksubway:H", "kumamotocity:B", "kitakyushumonorail:KM", "kyushushinkansen:NK"]),
        ]
        // Decision 2541: the two maps' hours side by side.
        let hours = try Self.sideBySide(maps.count) { try Self.hour(in: maps[$0].region, of: maps[$0].keys) }
        for ((region, keys), hour) in zip(maps, hours) {
            XCTAssertEqual(hour.bought.count, keys.count, region)
            for (key, status) in zip(keys, hour.bought) { XCTAssertEqual(status, 0, key) }
            XCTAssertEqual(hour.steps.count, 6, region)
            for step in hour.steps {
                XCTAssertEqual(step.advanced, 1)
                XCTAssertEqual(step.deadlocked, [], region)
                XCTAssertTrue(step.isOnTrack, "a train off the track in \(region)")
            }
            XCTAssertEqual(hour.seconds, 3_600)
            XCTAssertFalse(hour.world.passengers.isEmpty, "nobody rides in \(region)")
            for (line, key) in zip(hour.world.lines, keys) {
                XCTAssertFalse(hour.moved.isDisjoint(with: line.assignedTrains), "\(key) stands still")
            }
        }
    }

    /// An hour of a map's lines, ten minutes at a time, for the test to judge.
    private struct Hour {
        var bought: [Int32] = []
        var steps: [(advanced: Int32, deadlocked: [TrainID], isOnTrack: Bool)] = []
        var moved: Set<TrainID> = []
        var seconds: Int64 = 0
        /// The world at its end.
        var world: GameWorld
    }

    private nonisolated static func hour(in region: String, of keys: [String]) throws -> Hour {
        let handle = try create(region, 0)
        defer { worldFree(handle) }
        let box = try XCTUnwrap(WorldBox.from(handle))
        var hour = Hour(world: box.world)
        hour.bought = keys.map { key in key.withCString { worldBuyLine(handle, $0, nil, nil) } }
        let start = Dictionary(uniqueKeysWithValues: box.world.trains.map { ($0.id, $0.position) })
        let began = worldSeconds(handle)
        for _ in 0..<6 {
            let advanced = worldAdvance(handle, 600)
            hour.steps.append((advanced, box.world.deadlockedTrains(), box.world.trains.allSatisfy { $0.position != nil }))
            for train in box.world.trains where start[train.id] != train.position { hour.moved.insert(train.id) }
        }
        hour.seconds = worldSeconds(handle) - began
        hour.world = box.world
        return hour
    }

    /// Every line bought in the other order: each on its own gauge or beam, keeping left, with the trams' and the
    /// Shinkansen's own top speeds, and a ring where the real one is.
    func testJapansTrackIsTheRealLinesInTheOtherOrder() throws {
        let maps: [(region: String, specs: [CatalogLineSpec])] = [("kansai", kansaiLineCatalog.reversed()), ("kyushu", kyushuLineCatalog.reversed())]
        // Decision 2541: the two maps' lines bought side by side.
        let bought = try Self.sideBySide(maps.count) { try Self.laid(in: maps[$0].region, maps[$0].specs.map(\.key)) }
        for ((region, specs), laidLines) in zip(maps, bought) {
            XCTAssertEqual(laidLines.count, specs.count, region)
            for (spec, purchase) in zip(specs, laidLines) {
                XCTAssertEqual(purchase.status, 0, spec.key)
                let laid = purchase.laid
                XCTAssertFalse(laid.isEmpty, spec.key)
                let isMonorail = spec.key == "kitakyushumonorail:KM"
                XCTAssertTrue(laid.allSatisfy { $0.system == (isMonorail ? .straddle : .conventional) }, spec.key)
                if let gauge = TrackGauge.ofRealLine(spec.key) { XCTAssertTrue(laid.allSatisfy { $0.gauge == gauge }, spec.key) }
                let line = try XCTUnwrap(purchase.line, spec.key)
                XCTAssertEqual(line.isRing, spec.key == "jrwest:O", spec.key)
                XCTAssertFalse(line.keepsRight, spec.key)
                let system = String(spec.key.prefix { $0 != ":" })
                let own = RealBranchLine.streetTramPerformance(system: system)
                    ?? (spec.trainType == .highSpeed ? RealBranchLine.highSpeedPerformance(system: system) : nil)
                if let own { XCTAssertEqual(line.performance, own, spec.key) }
            }
        }
    }

    /// The lines `keys` bought one after the other in a free game: what each
    /// purchase gave back, the track it laid and the world's last line then.
    private nonisolated static func laid(in region: String, _ keys: [String]) throws -> [(status: Int32, laid: [TrackEdge], line: ServiceLine?)] {
        let handle = try create(region, 0)
        defer { worldFree(handle) }
        let box = try XCTUnwrap(WorldBox.from(handle))
        return keys.map { key in
            let before = Set(box.world.network.edges.map(\.id))
            let status = key.withCString { worldBuyLine(handle, $0, nil, nil) }
            return (status, box.world.network.edges.filter { !before.contains($0.id) }, box.world.lines.last)
        }
    }

    /// In a managed game each line alone is within the money it starts
    /// with and costs what the catalog asks, and a line the company cannot pay for changes nothing.
    func testAManagedGameCanAffordEachLine() throws {
        for (region, specs) in [("hongKong", hongKongLineCatalog), ("rovaniemi", rovaniemiLineCatalog)] {
            let handle = try Self.create(region, 1)
            defer { worldFree(handle) }
            for entry in catalog(handle) { XCTAssertEqual(entry.fields[4] & 2, 2, entry.key) }
            let box = try XCTUnwrap(WorldBox.from(handle))
            var refused = false
            for spec in specs {
                let before = box.world
                let cost = try XCTUnwrap(catalog(handle).first { $0.key == spec.key }).cost
                var spent: Int64 = 0
                let result = spec.key.withCString { worldBuyLine(handle, $0, &spent, nil) }
                if result == 2 {
                    refused = true
                    XCTAssertEqual(box.world, before, spec.key)
                } else {
                    XCTAssertEqual(result, 0, spec.key)
                    XCTAssertEqual(spent, cost, spec.key)
                    XCTAssertEqual(before.economy.balance.amount - box.world.economy.balance.amount, cost, spec.key)
                }
            }
            XCTAssertEqual(refused, region == "hongKong")
        }
    }

    /// In Japan the long lines cost more than a game starts with, as on iOS; the rest can be bought at once,
    /// for what the catalog asks, and a line bought leaves the others' prices as they were.
    func testAManagedGameInJapanPaysWhatTheCatalogAsks() throws {
        for (region, keys, dear) in [
            ("kansai", [
                "osakametro:M", "sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:A", "jrwest:O", "hankyu:HK", "jrwest:R", "jrwest:S",
                "jrwest:HRK", "hanshin:HS", "hanshin:HSN", "kintetsu:A", "keihan:KH", "keihan:KHN", "nankai:NK", "nankai:NKA",
            ], ["tokaidoshinkansen:TK", "jrwest:HRK"] as Set<String>),
            ("kyushu", [
                "fksubway:K", "fksubway:H", "fksubway:N", "kyushushinkansen:KS", "kyushushinkansen:NK", "jrkyushu:RK", "jrkyushu:HH",
                "jrkyushu:NP", "jrkyushu:NS", "sanyoshinkansen:SY", "kumamotocity:A", "kumamotocity:B", "nagasakitram:1", "nagasakitram:3",
                "kagoshimatram:1", "kagoshimatram:2", "kitakyushumonorail:KM",
            ], ["kyushushinkansen:KS", "sanyoshinkansen:SY"] as Set<String>),
        ] {
            let handle = try Self.create(region, 1)
            defer { worldFree(handle) }
            let box = try XCTUnwrap(WorldBox.from(handle))
            let offers = catalog(handle)
            XCTAssertEqual(offers.map(\.key), keys, region)
            XCTAssertEqual(Set(offers.filter { $0.fields[4] & 2 == 0 }.map(\.key)), dear, region)
            for key in dear {
                let before = box.world
                XCTAssertEqual(key.withCString { worldBuyLine(handle, $0, nil, nil) }, 2, key)
                XCTAssertEqual(box.world, before, key)
            }
            let key = keys[0]
            let before = box.world.economy.balance.amount
            var spent: Int64 = 0
            XCTAssertEqual(key.withCString { worldBuyLine(handle, $0, &spent, nil) }, 0, key)
            XCTAssertEqual(spent, offers[0].cost, key)
            XCTAssertEqual(before - box.world.economy.balance.amount, spent, key)
            XCTAssertEqual(catalog(handle).map(\.cost), offers.map(\.cost), region)
        }
    }

    /// A map sells its own lines and no other's; Kansai's and Kyushu's are in the test above.
    func testEachMapSellsItsOwnLines() throws {
        let taiwan = ["tymc:A", "trtc:BL", "trtc:R", "trtc:G", "trtc:BR", "trtc:Y", "ntdlrt:V", "ntalrt:K", "sanying:LB"]
        XCTAssertEqual(taiwanLineCatalog.map(\.key), taiwan)
        let expected: [(String, [String])] = [
            ("taiwan", taiwan),
            ("hongKong", ["hkmtr:TCL", "hkmtr:AEL", "hkmtr:EAL_LMC", "hkmtr:TKL_LHP", "hkmtr:SIL", "hkmtr:DRL"]),
            ("rovaniemi", ["vr:KJA", "vr:MUL"]),
        ]
        for (region, keys) in expected {
            let handle = try Self.create(region, 1)
            defer { worldFree(handle) }
            XCTAssertEqual(catalog(handle).map(\.key), keys, region)
        }
        let made = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(made) }
        XCTAssertEqual(catalog(made).map(\.key), taiwan)
    }

    // MARK: - Taiwan's nine lines

    /// Each line's code, name, colour, height, trains, headway and stations as before
    /// decision 2229, and none laid in any of the ways it adds.
    func testTaiwansLinesAreAsTheyWere() {
        XCTAssertEqual(taiwanLineCatalog.map(Self.digest), [
            "A 桃園機場捷運 8246af raised 26 B 4 4 8 6 6cf82bb74188e757",
            "BL 板南線 70bd under -24 B 4 4 4 7 4033bca032f060b8",
            "R 淡水信義線 e3002c under -36 B 4 4 5 7 d4717317647a4738",
            "G 松山新店線 8659 under -48 B 4 4 5 6 acf6abf7747864d",
            "BR 文湖線 c48c31 raised 18 APM 4 4 4 6 4b53868597aa016a",
            "Y 環狀線 c99700 raised 36 C 4 3 6 5 6e36c75e8b8ac239",
            "V 淡海輕軌綠山線 e03c31 raised light 18 C 2 3 7 5 1c4c0b4862422e77",
            "K 安坑輕軌 9e925e raised light 18 C 2 2 8 4 858814953408a2da",
            "LB 三鶯線 2d86c4 raised 18 C 2 3 6 5 2945b7a90d8699a7",
        ])
        for spec in taiwanLineCatalog {
            XCTAssertFalse(spec.isAtGrade || spec.isStateTrack || spec.hasTwoPlatformEnds, spec.key)
            XCTAssertTrue(spec.keepsRight, spec.key)
            XCTAssertEqual(spec.trackOffsetMetres, 0, spec.key)
            XCTAssertEqual(spec.longestCurveReachMetres, 600, spec.key)
            XCTAssertTrue(spec.stops.allSatisfy { $0.headingDegrees == nil && $0.raisedMetres == 0 }, spec.key)
            XCTAssertFalse(spec.isRing || spec.hasRealGauge || spec.runsWholeFleet, spec.key)
            XCTAssertEqual(spec.layout, .standard, spec.key)
            XCTAssertNil(spec.topSpeed, spec.key)
        }
    }

    /// `code name colour height type cars trains headway stations`, and an
    /// FNV-1a hash of every station's name, place and riders.
    private static func digest(_ spec: CatalogLineSpec) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for stop in spec.stops {
            for byte in "\(stop.name) \(stop.latitude) \(stop.longitude) \(stop.demandKind.rawValue) \(stop.dailyTrips);".utf8 {
                hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3
            }
        }
        let shape = (spec.isAtGrade ? "ground" : spec.isElevated ? "raised" : "under") + (spec.isLightRail ? " light" : "")
        return "\(spec.code) \(spec.name) \(String(spec.colorRgb, radix: 16)) \(shape) \(spec.elevationMetres) \(spec.trainType?.rawValue ?? "-") "
            + "\(spec.carsPerTrain) \(spec.initialTrains) \(spec.defaultHeadwayMinutes) \(spec.stops.count) \(String(hash, radix: 16))"
    }
}
