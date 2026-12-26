import Foundation
import GameCore
@testable import GameCoreC
@testable import GamePresentation
import XCTest

/// Decision 2229: Hong Kong's and Rovaniemi's lines in the build catalog of
/// the C ABI are the ones GamePresentation sells there, can be bought and
/// run, and Taiwan's nine are as they were.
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
        var world = GameWorld.newOverseasGame(ground, balance: Money(100_000_000_000))
        try world.mapGround()
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = railways
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        return session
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
    /// places, trains, way of running, headway and riders.
    private func check(_ map: OverseasMap, system: String, _ catalog: [CatalogLineSpec], trains: [String: Int]) throws {
        let railways = try Self.railways(map)
        let onSale = try Self.session(map, railways).buyableRealLines
        XCTAssertEqual(catalog.map(\.key), onSale.map(\.id))
        let file = Self.resources.appendingPathComponent("MapPacks/\(map.packFolder)/\(system).json")
        let lines = try JSONDecoder().decode(SystemFile.self, from: Data(contentsOf: file)).lines
        for (spec, line) in zip(catalog, onSale) {
            let key = spec.key
            let source = try XCTUnwrap(lines.first { "\(system):\($0.id)" == key }, key)
            XCTAssertEqual(spec.name, line.chinese, key)
            XCTAssertEqual(spec.colorRgb, Int(source.color.dropFirst(), radix: 16), key)
            XCTAssertEqual(spec.stops.map(\.name), line.stops, key)
            XCTAssertEqual(spec.stops.map(\.name), source.stations.map(\.name), key)
            XCTAssertEqual(spec.stops.map(\.latitude), source.stations.map(\.lat), key)
            XCTAssertEqual(spec.stops.map(\.longitude), source.stations.map(\.lon), key)
            XCTAssertEqual(spec.carsPerTrain, line.cars, key)
            XCTAssertEqual(spec.trainType, line.trainType, key)
            XCTAssertEqual(spec.keepsRight, line.keepsRight, key)
            XCTAssertEqual(spec.isStateTrack, system == "vr", key)
            // Whole minutes, and VR's few trains a day the longest wait a line can be set to.
            XCTAssertEqual(spec.defaultHeadwayMinutes, source.peakHeadwaySec.map { ($0 + 59) / 60 } ?? 60, key)
            XCTAssertNotNil(LineCode(spec.code), key)

            // What the purchase there brings, and what its stations' riders are then.
            let session = try Self.session(map, railways)
            let offer = session.realLineOffer(for: line)
            let price = try XCTUnwrap(offer.price, offer.problem ?? key)
            let bought = try XCTUnwrap(offer.acquisition, key).trainsBought
            XCTAssertEqual(spec.initialTrains, trains[key] ?? bought, key)
            XCTAssertLessThanOrEqual(spec.initialTrains, bought, key)
            XCTAssertTrue(session.acquireRealLine(offer), key)
            for stop in spec.stops {
                let station = try XCTUnwrap(session.world.stations.first { $0.name == stop.name }, "\(key) \(stop.name)")
                let demand = try XCTUnwrap(session.world.stationDemand(of: station.id), "\(key) \(stop.name)")
                XCTAssertEqual(stop.demandKind, demand.kind, "\(key) \(stop.name)")
                XCTAssertEqual(stop.dailyTrips, demand.dailyTrips, "\(key) \(stop.name)")
            }

            // The same price for the same train and station, and in Finland, where
            // the track is the state's, for the whole line.
            let quote = try quoted(map, key)
            let costs = ConstructionCosts.newGame
            let train = costs.train.amount + Int64(line.cars - 1) * costs.car.amount
            XCTAssertEqual(price.trains.amount, Int64(bought) * train, key)
            if spec.isStateTrack { XCTAssertEqual(quote.cost, price.total.amount, key) }
        }
    }

    func testHongKongSellsWhatGamePresentationDoes() throws {
        // Fewer than the purchase on iOS brings where the plainer track holds no more.
        try check(.hongKong, system: "hkmtr", hongKongLineCatalog, trains: [
            "hkmtr:TCL": 6, "hkmtr:AEL": 4, "hkmtr:EAL_LMC": 2, "hkmtr:SIL": 4,
        ])
    }

    func testRovaniemiSellsWhatGamePresentationDoes() throws {
        try check(.rovaniemi, system: "vr", rovaniemiLineCatalog, trains: [:])
    }

    // MARK: - Through the C ABI

    private struct Entry: Equatable {
        var key = "", name = "", code = ""
        var fields: [Int64] = []
        var cost: Int64 { fields[3] }
        var isOwned: Bool { fields[4] & 1 != 0 }
    }

    private func create(_ code: String, _ mode: Int32) throws -> UnsafeMutableRawPointer {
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

    private func quoted(_ map: OverseasMap, _ key: String) throws -> Entry {
        let handle = try create(map.regionID.rawValue, 1)
        defer { worldFree(handle) }
        return try XCTUnwrap(catalog(handle).first { $0.key == key }, key)
    }

    /// Every line of the map bought one after the other, in the order given,
    /// is one more line each time, and the trains run.
    private func buyAndRun(_ region: String, _ specs: [CatalogLineSpec], hours: Int) throws {
        let handle = try create(region, 0)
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

    /// In a managed game each line alone is within the money it starts
    /// with and costs what the catalog asks, and a line the company cannot pay for changes nothing.
    func testAManagedGameCanAffordEachLine() throws {
        for (region, specs) in [("hongKong", hongKongLineCatalog), ("rovaniemi", rovaniemiLineCatalog)] {
            let handle = try create(region, 1)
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

    /// A map sells its own lines and no other's; Kyushu and Kansai none yet.
    func testEachMapSellsItsOwnLines() throws {
        let taiwan = ["tymc:A", "trtc:BL", "trtc:R", "trtc:G", "trtc:BR", "trtc:Y", "ntdlrt:V", "ntalrt:K", "sanying:LB"]
        XCTAssertEqual(taiwanLineCatalog.map(\.key), taiwan)
        let expected: [(String, [String])] = [
            ("taiwan", taiwan),
            ("hongKong", ["hkmtr:TCL", "hkmtr:AEL", "hkmtr:EAL_LMC", "hkmtr:TKL_LHP", "hkmtr:SIL", "hkmtr:DRL"]),
            ("rovaniemi", ["vr:KJA", "vr:MUL"]),
            ("kyushu", []), ("kansai", []),
        ]
        for (region, keys) in expected {
            let handle = try create(region, 1)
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
            XCTAssertTrue(spec.stops.allSatisfy { $0.headingDegrees == nil }, spec.key)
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
        let shape = (spec.isElevated ? "raised" : "under") + (spec.isLightRail ? " light" : "")
        return "\(spec.code) \(spec.name) \(String(spec.colorRgb, radix: 16)) \(shape) \(spec.elevationMetres) \(spec.trainType?.rawValue ?? "-") "
            + "\(spec.carsPerTrain) \(spec.initialTrains) \(spec.defaultHeadwayMinutes) \(spec.stops.count) \(String(hash, radix: 16))"
    }
}
