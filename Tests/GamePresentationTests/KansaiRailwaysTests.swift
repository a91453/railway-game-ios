import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1262: Kansai's map pack, Japan's second map: the Midosuji
/// Line, the Sanyo Shinkansen's section on this map, the Tokaido
/// Shinkansen, JR West's Kyoto and Kobe Lines and Osaka Loop Line and
/// Hankyu's Kyoto Main Line (stations from the MLIT's National Land
/// Numerical Information N02, track and tunnels from OpenStreetMap, every
/// trip laid out from estimated headways). Open since decision 1278
/// (KANSAI-OPEN).
@MainActor
final class KansaiRailwaysTests: XCTestCase {
    /// The bundled files read with Kansai open.
    nonisolated static let open: RealRailways.Loaded = RealRailways.load(overseas: [.kansai], pack: HongKongRailwaysTests.pack) { name, ext in
        try BundledRealData.file(name, ext)
    }

    static func railways() throws -> RealRailways {
        try XCTUnwrap(open.railways)
    }

    nonisolated static func ground() throws -> OverseasGround {
        try OverseasGround(city: .kansai, pack: try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)))
    }

    /// Decision 1273: the railways with the runs of the lines held back
    /// (the two Shinkansen, which wait for their through running) read
    /// beside the ones on sale, from `tools/kansai-map/held_runs.json`
    /// (`extract_kansai_runs.py`'s `HELD_RUNS`, which no game reads): what
    /// a test buys all four of Shin-Osaka's lines from.
    static func railwaysWithTheLinesHeldBack(file: StaticString = #filePath) throws -> RealRailways {
        var railways = try railways()
        let root = URL(fileURLWithPath: "\(file)").deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let held = try RealLineRuns.metroLines(data: Data(contentsOf: root.appendingPathComponent("tools/kansai-map/held_runs.json")))
        XCTAssertTrue(Set(held.keys).isDisjoint(with: railways.metroRuns.keys), "a line held back is on sale too")
        railways.metroRuns.merge(held) { sold, _ in sold }
        return railways
    }

    /// A game on Kansai's map with its railways, as the launcher would
    /// start it once the map is open, round the `start`th of its places to
    /// begin (Osaka, Kyoto, Kobe, Nara, Otsu, Wakayama), on the pack's
    /// real ground; with `flat`, on flat ground, as a player may choose
    /// (decision 198); with `rules`, under those rules (the game's own
    /// where none is given); with `held`, with the lines held back on
    /// sale too (``railwaysWithTheLinesHeldBack(file:)``).
    static func kansai(
        start: Int = 0, balance: Money = Money(400_000_000_000), flat: Bool = false, rules: NewGameRules? = nil, held: Bool = false
    ) throws -> GameSession {
        let ground = try Self.ground()
        var world = GameWorld.newOverseasGame(ground, balance: balance, start: start)
        if flat || rules != nil {
            var options = NewGameOptions()
            options.rules = rules ?? .realistic
            options.ground = flat ? .flat : .real
            options.apply(to: &world)
        }
        if !flat, ground.heights != nil { try world.mapGround() }
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = held ? try railwaysWithTheLinesHeldBack() : try railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        return session
    }

    /// The lines the pack runs: each line's stations, its ends and its
    /// length in kilometres.
    static let lines: [(system: String, id: String, stations: Int, first: String, last: String, km: ClosedRange<Double>)] = [
        ("osakametro", "M", 20, "江坂", "中百舌鳥", 24.0...25.0),
        ("sanyoshinkansen", "SYK", 2, "新神戶", "新大阪", 32.0...33.2),
        ("tokaidoshinkansen", "TK", 3, "新大阪", "米原", 106.0...108.0),
        ("jrwest", "A", 33, "京都", "神戶", 75.0...76.5),
        ("jrwest", "R", 35, "天王寺", "和歌山", 60.5...61.8),
        ("jrwest", "S", 3, "日根野", "關西機場", 10.8...11.8),
        ("jrwest", "HRK", 6, "京都", "關西機場", 99.0...100.5),
        ("hankyu", "HK", 28, "大阪梅田", "京都河原町", 47.0...48.2),
        ("hanshin", "HS", 33, "大阪梅田", "元町", 31.8...32.2),
        ("hanshin", "HSN", 11, "尼崎", "大阪難波", 10.0...10.3),
        ("kintetsu", "A", 24, "大阪難波", "近鐵奈良", 32.5...33.0),
        // Decision 1349.
        ("keihan", "KH", 42, "淀屋橋", "出町柳", 51.0...51.8),
        ("keihan", "KHN", 5, "中之島", "天滿橋", 2.8...3.0),
        ("nankai", "NK", 41, "難波", "和歌山市", 63.8...64.5),
        ("nankai", "NKA", 3, "泉佐野", "關西機場", 8.6...8.9),
    ]

    /// The lines on sale: the ones the pack's `metro_runs.json` holds, so
    /// a line `tools/kansai-map/extract_kansai_runs.py` holds back
    /// (`LEFT_OUT`, each with its reason) is bought by no test here, and
    /// one it puts back is bought by all of them, in both orders.
    static let onSale: [String] = {
        guard let railways = try? railways() else { return [] }
        return railways.metroRuns.keys
            .filter { key in OverseasMap.kansai.systems.contains { key.hasPrefix("\($0):") } }.sorted()
    }()

    // MARK: - The switch

    /// Decision 1278 (KANSAI-OPEN): the map is open: the game as it ships
    /// reads its railways and credits them, its pack and each prefecture's
    /// part is an asset pack downloaded when the player asks for it, and
    /// flights from Taiwan to Osaka open it, as Fukuoka's are.
    func testKansaiIsOpen() throws {
        XCTAssertTrue(OverseasMaps.open.contains(.kansai))
        let shipped = RealRailways.load(pack: HongKongRailwaysTests.pack) { try BundledRealData.file($0, $1) }
        XCTAssertEqual(shipped.issues.map(\.file), [], "every file of the open maps reads")
        let railways = try XCTUnwrap(shipped.railways)
        let systems = Set(railways.lines.map(\.system.id))
        XCTAssertTrue(systems.isSuperset(of: ["osakametro", "jrwest", "hankyu"]))
        XCTAssertTrue(railways.lines.contains { $0.lineKey == "sanyoshinkansen|SY" }, "Fukuoka's section stays")
        XCTAssertTrue(railways.lines.contains { $0.lineKey == "sanyoshinkansen|SYK" }, "and Kansai's is read beside it")
        for id in Self.onSale {
            XCTAssertNotNil(railways.metroRuns[id], id)
        }
        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            XCTAssertTrue(DataSourceCredits.sections(in: language).contains { $0.id == "kansaiRailways" })
        }
        let repository = BundledRealData.directory.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for folder in [OverseasMap.kansai.packFolder] + OverseasMap.kansai.partFolders {
            let object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: Data(contentsOf: repository.appendingPathComponent("RailwayGameApp/AssetPacks/\(folder).json"))) as? [String: Any], folder
            )
            XCTAssertEqual(object["assetPackID"] as? String, "mappack-\(folder)")
            XCTAssertEqual((object["downloadPolicy"] as? [String: Any]).map { Array($0.keys) }, ["onDemand"], folder)
        }
        XCTAssertTrue(OverseasMap.kansai.downloadsOnDemand)
        XCTAssertTrue(OverseasMap.kansai.opensByFlights)
        let routes = AirRoutes(cities: OverseasMaps.open)
        XCTAssertTrue(routes.offers(OverseasMap.kansai.rawValue))
        XCTAssertEqual(routes.routes(to: OverseasMap.kansai.rawValue).map(\.from), [AirMap.taiwan.id])
        XCTAssertEqual(OverseasMap.kansai.pickerName(in: .traditionalChinese), "日本・京阪神")
        XCTAssertEqual(OverseasMap.fukuoka.pickerName(in: .traditionalChinese), "日本・九州")
        XCTAssertEqual(OverseasMap.kansai.pickerName(in: .japanese), "日本・京阪神")
        XCTAssertEqual(OverseasMap.kansai.regionID, .jpKansai)
        XCTAssertEqual(RegionID.jpKansai.overseasMap, .kansai)
    }

    // MARK: - The railways

    /// The lines with their stations in order, read without an issue,
    /// each as long as the real line; the ones on sale have their runs.
    func testTheLinesAndTheirStations() throws {
        XCTAssertEqual(Self.open.issues, [])
        let railways = try Self.railways()
        let keys = Set(railways.lines.filter { OverseasMap.kansai.systems.contains($0.system.id) }.map(\.lineKey))
        XCTAssertEqual(keys, ["osakametro|M", "sanyoshinkansen|SYK", "tokaidoshinkansen|TK", "jrwest|A", "jrwest|O", "jrwest|R", "jrwest|S", "jrwest|HRK", "hankyu|HK", "hanshin|HS", "hanshin|HSN", "kintetsu|A",
                              "keihan|KH", "keihan|KHN", "nankai|NK", "nankai|NKA"])
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai))
        for line in Self.lines {
            let stops = try XCTUnwrap(railways.stops["\(line.system)|\(line.id)"], line.id)
            XCTAssertEqual(stops.count, line.stations, line.id)
            if let runs = railways.metroRuns["\(line.system):\(line.id)"] {
                XCTAssertEqual(runs.stops.count, line.stations, line.id)
                XCTAssertEqual(runs.stops.first, line.first, line.id)
                XCTAssertEqual(runs.stops.last, line.last, line.id)
            }
            let network = try JSONSerialization.jsonObject(with: pack.file(line.system, "json")) as? [String: Any]
            let listed = try XCTUnwrap(network?["lines"] as? [[String: Any]])
            let stations = try XCTUnwrap(listed.first { $0["id"] as? String == line.id }?["stations"] as? [[String: Any]])
            let km = try XCTUnwrap((stations.last?["d"] as? NSNumber)?.doubleValue)
            XCTAssertTrue(line.km.contains(km), "\(line.id): \(km) km")
        }
        // Decision 1300: the Osaka Loop Line is on sale as a 19-station ring
        // with its Morinomiya Depot.
        let loopRuns = try XCTUnwrap(railways.metroRuns["jrwest:O"])
        XCTAssertTrue(loopRuns.ring)
        XCTAssertEqual(loopRuns.stops.count, 19)
        XCTAssertEqual(loopRuns.stops.first, "天王寺")
        XCTAssertEqual(loopRuns.stops.last, "新今宮")
        XCTAssertEqual(railways.stops["jrwest|O"]?.count, 19)
        XCTAssertFalse(Self.onSale.isEmpty)
        let known = Set(Self.lines.map { "\($0.system):\($0.id)" }).union(["jrwest:O"])
        XCTAssertTrue(Set(Self.onSale).isSubset(of: known), "\(Self.onSale)")
    }

    /// Every station has its English and Japanese names beside its Chinese
    /// one; the ones a traveller knows are as the operators write them.
    func testStationsHaveTheirNames() throws {
        let railways = try Self.railways()
        let stations = railways.stations.filter { OverseasMap.kansai.systems.contains($0.system.id) }
        XCTAssertEqual(stations.count, 2 + 3 + 87 + 20 + 28 + 42 + 24 + 46 + 43)
        for station in stations {
            XCTAssertNotNil(station.english, station.chinese)
            XCTAssertNotNil(station.japanese, station.chinese)
        }
        func station(_ system: String, _ name: String) -> RealRailways.Station? {
            stations.first { $0.system.id == system && $0.chinese == name }
        }
        XCTAssertEqual(station("jrwest", "尼崎")?.english, "Amagasaki")
        XCTAssertEqual(station("jrwest", "三之宮")?.japanese, "三ノ宮")
        XCTAssertEqual(station("jrwest", "新今宮")?.english, "Shin-Imamiya")
        XCTAssertEqual(station("jrwest", "天王寺")?.english, "Tennoji")
        XCTAssertEqual(station("osakametro", "天王寺")?.english, "Tennoji")
        XCTAssertEqual(station("osakametro", "難波")?.japanese, "なんば")
        XCTAssertEqual(station("hankyu", "大阪梅田")?.english, "Osaka-umeda")
        XCTAssertEqual(station("tokaidoshinkansen", "京都")?.english, "Kyoto")
        XCTAssertEqual(station("jrwest", "京都")?.japanese, "京都")
        XCTAssertEqual(station("sanyoshinkansen", "新神戶")?.japanese, "新神戸")
    }

    /// The lines are drawn in the colours `track_lines.geojson` gives them:
    /// the JR Kyoto and Kobe Lines' is not the Sanyo Shinkansen's nor the
    /// Tokaido Shinkansen's (decision 1262 §1).
    func testEachLineHasItsOwnColour() throws {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai))
        let drawn = try JSONSerialization.jsonObject(with: pack.file("track_lines", "geojson")) as? [String: Any]
        let features = try XCTUnwrap(drawn?["features"] as? [[String: Any]])
        XCTAssertEqual(features.count, 16)
        var colours: [String: String] = [:]
        for feature in features {
            let properties = try XCTUnwrap(feature["properties"] as? [String: Any])
            let key = try XCTUnwrap(properties["lineKey"] as? String), colour = try XCTUnwrap(properties["color"] as? String)
            let system = try XCTUnwrap(RealRailways.System.everyOverseas.first { $0.id == properties["sys"] as? String }, key)
            let own = try XCTUnwrap(system.color(ofLine: key), key)
            XCTAssertEqual(String(format: "#%02X%02X%02X", Int(own.red), Int(own.green), Int(own.blue)), colour, key)
            colours[key] = colour
        }
        XCTAssertNotEqual(colours["jrwest|A"], colours["sanyoshinkansen|SYK"])
        XCTAssertNotEqual(colours["jrwest|A"], colours["tokaidoshinkansen|TK"])
        XCTAssertEqual(colours["sanyoshinkansen|SYK"], "#0072BC")
    }

    /// Both of Japan's maps read together, as the game will once both are
    /// open: the Sanyo Shinkansen is one system with a section on each,
    /// and neither pack's file of it hides the other's: both lines, both
    /// timetables, both sets of names, and Kyushu's runs (Kansai's
    /// section is held back from sale, decision 1262 §5).
    func testBothMapsOfJapanKeepTheirSanyoShinkansenSections() throws {
        let both = RealRailways.load(overseas: [.fukuoka, .kansai], pack: HongKongRailwaysTests.pack) { try BundledRealData.file($0, $1) }
        XCTAssertEqual(both.issues, [])
        let railways = try XCTUnwrap(both.railways)
        XCTAssertEqual(Set(railways.lines.filter { $0.system.id == "sanyoshinkansen" }.map(\.lineKey)), ["sanyoshinkansen|SY", "sanyoshinkansen|SYK"])
        let system = try XCTUnwrap(railways.operations?.system(id: "sanyoshinkansen"))
        XCTAssertEqual(system.lines.map(\.id), ["SY", "SYK"])
        XCTAssertNotNil(railways.metroRuns["sanyoshinkansen:SY"])
        for line in ["SY", "SYK"] {
            XCTAssertNotNil(railways.operations?.timetable(forSystem: "sanyoshinkansen")?.lines[line], line)
        }
        let stations = railways.stations.filter { $0.system.id == "sanyoshinkansen" }
        XCTAssertEqual(stations.first { $0.chinese == "博多" }?.english, "Hakata")
        XCTAssertEqual(stations.first { $0.chinese == "新神戶" }?.english, "Shin-Kobe")
        // Each alone reads as before.
        let alone = try XCTUnwrap(Self.railways().operations?.system(id: "sanyoshinkansen"))
        XCTAssertEqual(alone.lines.map(\.id), ["SYK"])
        let kyushu = try XCTUnwrap(FukuokaRailwaysTests.railways().operations?.system(id: "sanyoshinkansen"))
        XCTAssertEqual(kyushu.lines.map(\.id), ["SY"])
    }

    /// ``RealRailways/joinedLines(_:_:)``: lines as a list and by id, the
    /// first's kept where both have one.
    func testJoinedLines() throws {
        let listed = try RealRailways.joinedLines(Data(#"{"system":"A","lines":[{"id":"X","n":1}]}"#.utf8), Data(#"{"system":"B","lines":[{"id":"X","n":2},{"id":"Y","n":3}]}"#.utf8))
        let first = try XCTUnwrap(JSONSerialization.jsonObject(with: listed) as? [String: Any])
        XCTAssertEqual(first["system"] as? String, "A")
        XCTAssertEqual((first["lines"] as? [[String: Any]])?.map { "\($0["id"] as? String ?? "")\(($0["n"] as? NSNumber)?.intValue ?? 0)" }, ["X1", "Y3"])
        let keyed = try RealRailways.joinedLines(Data(#"{"lines":{"X":{"n":1}}}"#.utf8), Data(#"{"lines":{"X":{"n":2},"Y":{"n":3}}}"#.utf8))
        let second = try XCTUnwrap((JSONSerialization.jsonObject(with: keyed) as? [String: Any])?["lines"] as? [String: [String: Any]])
        XCTAssertEqual(second.keys.sorted(), ["X", "Y"])
        XCTAssertEqual((second["X"]?["n"] as? NSNumber)?.intValue, 1)
        XCTAssertThrowsError(try RealRailways.joinedLines(Data("[]".utf8), Data("{}".utf8)))
    }

    // MARK: - The map

    /// The map is the pack's extent, its six places to begin in order, and
    /// its pack is cut as `kansai_packs.json` says: Osaka's the base, a
    /// part for each other prefecture, each place to begin in its own.
    func testTheMapAndItsParts() throws {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai))
        XCTAssertEqual(try pack.extent(), MapPack.Extent(north: 35.80, south: 34.15, west: 135.00, east: 136.46))
        let ground = try Self.ground()
        XCTAssertEqual(ground.layout.starts.map(\.name), ["大阪", "京都", "神戶", "奈良", "大津", "和歌山"])
        XCTAssertEqual(OverseasMap.kansai.partFolders, ["kansai-kyoto", "kansai-hyogo", "kansai-nara", "kansai-shiga", "kansai-wakayama"])
        for (index, start) in ground.layout.starts.enumerated() {
            let folder = OverseasMap.kansai.partFolder(forStartIndex: index)
            let held = OverseasMap.kansai.partFolders(atLatitude: start.coordinate.latitude, longitude: start.coordinate.longitude)
            XCTAssertEqual(held, folder.map { [$0] } ?? [], start.name)
        }
        XCTAssertNil(OverseasMap.kansai.partFolder(forStartIndex: 0))
        XCTAssertNil(OverseasMap.kansai.partFolder(forStartIndex: 6))
        // Fukuoka's places are none of Kansai's parts, nor Kansai's of Fukuoka's.
        XCTAssertEqual(OverseasMap.kansai.partFolders(atLatitude: 33.264, longitude: 130.3), [])
        XCTAssertEqual(OverseasMap.fukuoka.partFolders(atLatitude: 35.012, longitude: 135.768), [])
        let links = pack.regionLinks
        XCTAssertEqual(links.borderPortals.map(\.id), ["portal-sanyo-kansai", "portal-tokaido-central", "portal-hokuriku-south"])
        XCTAssertEqual(Set(links.connectedRegionIDs), [.jpNagoya, .jpSanyo, .jpHokuriku])
        XCTAssertEqual(OverseasMap.kansai.mapPackPlaces(in: .traditionalChinese), "含關西（大阪、京都、兵庫、奈良、滋賀、和歌山），大阪為基礎包，其餘各府縣可分別下載與刪除。")
        XCTAssertEqual(OverseasMap.kansai.partTitle("kansai-shiga", in: .english), "Kansai · Shiga")
    }

    /// Umeda, where the map is opened, is on the Midosuji Line.
    func testTheArrivalIsUmeda() throws {
        let umeda = try XCTUnwrap(try Self.railways().stations.first { $0.system.id == "osakametro" && $0.chinese == "梅田" })
        XCTAssertEqual(umeda.coordinate.latitude, OverseasMap.kansai.arrival.latitude, accuracy: 0.001)
        XCTAssertEqual(umeda.coordinate.longitude, OverseasMap.kansai.arrival.longitude, accuracy: 0.001)
    }

    // MARK: - Bought

    /// Each bundle on sale is offered on the map, bought with its
    /// trains, and runs a whole day with no train in a deadlock.
    func testEachLineIsBoughtAndRunsADay() throws {
        let realistic = try Self.kansai(rules: .realistic)
        XCTAssertEqual(realistic.buyableRealLines.map(\.id).sorted(), Self.onSale)
        for bundle in realistic.realLineBundles {
            let ids = bundle.lines.map(\.id)
            let needsBlocks = ids.contains { RealBranchLine.onSaleInBlockSectionsOnly.contains($0) }
            let session = try Self.kansai(rules: needsBlocks ? .realistic : nil)
            let match = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == ids }, ids.joined(separator: "+"))
            let offer = session.realLineBundleOffer(for: match)
            XCTAssertNil(offer.problemText(in: .traditionalChinese), ids.joined(separator: "+"))
            XCTAssertTrue(session.acquireRealLines(offer), "\(ids.joined(separator: "+")): \(session.message?.text ?? "")")
            let ranLines = try ids.map { id -> ServiceLine in
                let bought = try XCTUnwrap(session.world.acquisition(of: id), id)
                let ran = try XCTUnwrap(session.world.line(id: try XCTUnwrap(bought.line)), id)
                XCTAssertGreaterThan(ran.assignedTrains.count, 0, id)
                return ran
            }
            var played = session.world
            var stuck = 0
            for _ in 0..<(24 * 60) {
                try played.advance(ticks: 1)
                if !played.deadlockedTrains().isEmpty { stuck += 1 }
            }
            XCTAssertEqual(stuck, 0, "\(ids.joined(separator: "+")): minutes of the day with a deadlock")
            for ran in ranLines {
                let after = try XCTUnwrap(played.line(id: ran.id))
                XCTAssertGreaterThan(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, 0, ran.name)
            }
        }
    }

    // MARK: - Orders asked for

    /// A tool, not a check: `KANSAI_ORDERS="jrwest:A,sanyoshinkansen:SYK;tokaidoshinkansen:TK"`
    /// buys each list in its order on a map of its own (any line on sale
    /// or held back; on flat ground with `KANSAI_FLAT=1`) and prints what
    /// each purchase answered and which platforms ended stacked or on two
    /// levels, for whoever works on the stations two lines share
    /// (decisions 1262 §5 and 1273).
    func testTheOrdersAsked() throws {
        guard let asked = ProcessInfo.processInfo.environment["KANSAI_ORDERS"], !asked.isEmpty else {
            throw XCTSkip("KANSAI_ORDERS names no order")
        }
        let flat = ProcessInfo.processInfo.environment["KANSAI_FLAT"] != nil
        for order in asked.split(separator: ";").map({ $0.split(separator: ",").map(String.init) }) {
            let session = try Self.kansai(flat: flat, held: true)
            var laidBy: [TrackPlatform: String] = [:]
            var answers: [String] = []
            for id in order {
                guard let real = session.buyableRealLines.first(where: { $0.id == id }) else {
                    answers.append("\(id): not on sale")
                    continue
                }
                let offer = session.realLineOffer(for: real)
                if let problem = offer.problem {
                    answers.append("\(id): refused: \(problem)")
                    continue
                }
                let bought = session.acquireRealLine(offer)
                answers.append(bought ? "\(id): bought" : "\(id): not bought: \(session.message?.text ?? "")")
                for platform in session.world.network.platforms where laidBy[platform] == nil {
                    laidBy[platform] = id
                }
            }
            let laid = SharedStationLayoutTests.platforms(of: session.world, laidBy: laidBy)
            print("ORDER \(order.joined(separator: ","))")
            answers.forEach { print("  \($0)") }
            print("  stacked \(Set(SharedStationLayoutTests.stacked(laid, in: session.world)).sorted())")
            print("  uneven \(SharedStationLayoutTests.uneven(laid, in: session.world))")
        }
    }
}
