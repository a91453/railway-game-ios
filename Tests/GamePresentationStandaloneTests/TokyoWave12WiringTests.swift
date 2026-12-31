import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1478: ``TokyoWave12WiringSpec`` and its checker
/// (``TokyoWave12WiringChecker``) against the repository's JSON (decision
/// 1425's contract `tools/tokyo-map/tokyo_wave12_spec.json` and decision
/// 1477's readiness file `tools/tokyo-map/tokyo_wave12_readiness.json`),
/// the cab announcer's tables, ``TrackGauge/ofRealLine(_:)`` and
/// ``AirportCatalog``.
final class TokyoWave12WiringTests: XCTestCase {
    // MARK: - The repository's JSON

    private struct Contract: Decodable {
        struct Stock: Decodable {
            let series: String
            let cars: [Int]
            let maxKmh: Int
        }

        struct Service: Decodable {
            let peakHeadwayMin, offpeakHeadwayMin: Double
        }

        struct Branch: Decodable {
            let stations: [String]
            let joins: String
        }

        struct Line: Decodable {
            let id, `operator`, nameJA, status, topology: String
            let wave: Int
            let stations: [String]
            let rollingStock: [Stock]
            let service: Service
            let branch: Branch?
            let joins: String?
        }

        struct Station: Decodable {
            let code, line, ja: String
            let hub: String?
            let lat, lon: Double?
        }

        struct Interchange: Decodable {
            let ja: String
            let members: [String]
        }

        struct ThroughNode: Decodable {
            let peer, hub: String
        }

        struct Level: Decodable {
            let tracks, real, model: String
            let modelRailHeightM: Double?
        }

        struct Bearing: Decodable {
            let tracks: String
            let osmDeg: Double
            let modelDeg: Double?
        }

        struct Landmark: Decodable {
            let railHeightM: Double
            let suppressesPlatforms: String
            let keepsBelowM: Double?
            let when: String?
        }

        struct PlateauSource: Decodable {
            let note: String?
        }

        struct Plateau: Decodable {
            let id, nameJA, nameZH, nameEN, region, packFlag: String
            let levels: [Level]
            let trackBearings: [Bearing]
            let stationLandmark: [Landmark]
            let plateau: PlateauSource
            let checklist: [String]
        }

        let decision, version: Int
        let game: [String: Bool]
        let lines: [Line]
        let stations: [Station]
        let interchanges: [String: Interchange]
        let throughNodes: [String: ThroughNode]
        let plateauStations: [Plateau]

        enum CodingKeys: String, CodingKey {
            case decision, version, game, lines, stations, interchanges, throughNodes
            case plateauStations = "plateau_stations"
        }
    }

    private struct Readiness: Decodable {
        struct TractionClass: Decodable {
            let gaugeMm, volts: Int
            let current, collection, zh: String
        }

        struct TractionLine: Decodable {
            let `class`: String
            let sources: [String]
        }

        struct Traction: Decodable {
            let classes: [String: TractionClass]
            let lines: [String: TractionLine]
            let rollingStock: [String: String]
        }

        struct Voice: Decodable {
            let otherMapReadings: [String]
            let high, medium, namedOutOfScope, readings: [String: String]
        }

        let decision: Int
        let traction: Traction
        let voice: Voice
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func data(_ path: String) throws -> Data {
        try Data(contentsOf: root.appendingPathComponent(path))
    }

    private static func contract() throws -> Contract {
        try JSONDecoder().decode(Contract.self, from: data("tools/tokyo-map/tokyo_wave12_spec.json"))
    }

    private static func readiness() throws -> Readiness {
        try JSONDecoder().decode(Readiness.self, from: data("tools/tokyo-map/tokyo_wave12_readiness.json"))
    }

    /// `{name: readings}` from every `{"ja": …, "kana": …}` of the other
    /// maps' JSON decision 1477 reads.
    private static func otherMapReadings(_ readiness: Readiness) throws -> [String: Set<String>] {
        var readings: [String: Set<String>] = [:]
        func walk(_ node: Any) {
            if let object = node as? [String: Any] {
                if let ja = object["ja"] as? String, let kana = object["kana"] as? String { readings[ja, default: []].insert(kana) }
                object.values.forEach(walk)
            } else if let array = node as? [Any] {
                array.forEach(walk)
            }
        }
        for path in readiness.voice.otherMapReadings {
            walk(try JSONSerialization.jsonObject(with: data(path)))
        }
        return readings
    }

    /// The checker with the other maps' readings from their JSON.
    private static func checker() throws -> TokyoWave12WiringChecker {
        var checker = TokyoWave12WiringChecker()
        for (name, readings) in try otherMapReadings(readiness()) { checker.otherReadings[name, default: []].formUnion(readings) }
        return checker
    }

    private static let lineIDs = [
        "jreast:JY", "jreast:JK", "jreast:JC", "jreast:JT", "metro:G", "metro:M", "toei:A", "keikyu:KK", "keikyu:KK-airport",
        "jreast:JO", "tokyu:TY",
    ]

    private static func index(of code: String, in checker: TokyoWave12WiringChecker) -> (line: Int, station: Int, branch: Bool)? {
        for (l, line) in checker.lines.enumerated() {
            if let s = line.stations.firstIndex(where: { $0.code == code }) { return (l, s, false) }
            if let s = line.branch.firstIndex(where: { $0.code == code }) { return (l, s, true) }
        }
        return nil
    }

    private static func edit(_ code: String, in checker: inout TokyoWave12WiringChecker, _ change: (inout TokyoWave12Station) -> Void) {
        guard let at = index(of: code, in: checker) else { return XCTFail(code) }
        if at.branch { change(&checker.lines[at.line].branch[at.station]) } else { change(&checker.lines[at.line].stations[at.station]) }
    }

    // MARK: - Rows

    func testTheContractsLinesMatchRowByRow() throws {
        let contract = try Self.contract()
        XCTAssertEqual(contract.decision, 1425)
        XCTAssertEqual(contract.version, 1)
        XCTAssertEqual(contract.game["tokyo_pack_in_game"], TokyoWave12WiringSpec.packInGame)
        XCTAssertEqual(contract.lines.map(\.id), Self.lineIDs)
        XCTAssertEqual(TokyoWave12WiringSpec.lines.map(\.id), Self.lineIDs)
        let stations = Dictionary(uniqueKeysWithValues: contract.stations.map { ($0.code, $0) })
        for (json, line) in zip(contract.lines, TokyoWave12WiringSpec.lines) {
            XCTAssertEqual(json.wave, line.wave, line.id)
            XCTAssertEqual(json.operator, line.system, line.id)
            XCTAssertEqual(json.nameJA, line.jaName, line.id)
            XCTAssertEqual(json.status, "planned", line.id)
            XCTAssertEqual(json.topology, line.topology.rawValue, line.id)
            XCTAssertEqual(json.stations, line.stations.map(\.code), line.id)
            XCTAssertEqual(json.branch?.stations ?? [], line.branch.map(\.code), line.id)
            XCTAssertEqual(json.branch?.joins, line.branchJoins, line.id)
            XCTAssertEqual(json.joins, line.joins, line.id)
            XCTAssertEqual(json.service.peakHeadwayMin, line.peakHeadwayMinutes, line.id)
            XCTAssertEqual(json.service.offpeakHeadwayMin, line.offpeakHeadwayMinutes, line.id)
            XCTAssertEqual(json.rollingStock.map(\.series), line.rollingStock.map(\.series), line.id)
            XCTAssertEqual(json.rollingStock.map(\.cars), line.rollingStock.map(\.cars), line.id)
            XCTAssertEqual(json.rollingStock.map(\.maxKmh), line.rollingStock.map(\.maxKmh), line.id)
            for station in line.allStations {
                let at = line.row(station)
                let row = try XCTUnwrap(stations[station.code], at)
                XCTAssertEqual(row.line, line.id, at)
                XCTAssertEqual(row.ja, station.jaName, at)
                // An interchange's member is its body; any other row its
                // operator's body of its name.
                XCTAssertEqual(station.canonicalStationKey, row.hub.map { "hub:\($0)" } ?? "\(line.system)|\(row.ja)", at)
                // Not in the contract, so not here: nothing made up.
                XCTAssertNil(station.zhKey, at)
                XCTAssertNil(station.enName, at)
            }
        }
        XCTAssertEqual(contract.stations.count, TokyoWave12WiringSpec.expectedRows)
        XCTAssertEqual(Set(TokyoWave12WiringSpec.rows.map(\.station.code)), Set(stations.keys))
    }

    func testReadingsAndRisksMatchTheReadinessFile() throws {
        let readiness = try Self.readiness()
        XCTAssertEqual(readiness.decision, 1477)
        let voice = readiness.voice
        let names = Set(TokyoWave12WiringSpec.rows.map(\.station.jaName))
        XCTAssertEqual(Set(voice.readings.keys), names)
        for name in voice.namedOutOfScope.keys { XCTAssertFalse(names.contains(name), name) }
        // Decision 1477's rule: listed high, listed medium, then names whose
        // readings nest though their writing does not, 町, ケ.
        var nested: Set<String> = []
        for (a, ka) in voice.readings {
            for (b, kb) in voice.readings where a != b && ka.count >= 3 && kb.contains(ka) && !b.contains(a) {
                nested.formUnion([a, b])
            }
        }
        func risk(_ name: String) -> TokyoWave12TTSRisk {
            if voice.high[name] != nil { return .high }
            if voice.medium[name] != nil || nested.contains(name) || name.contains("町") || name.contains("ケ") || name.contains("ヶ") {
                return .medium
            }
            return .low
        }
        XCTAssertEqual(nested, ["四ツ谷", "四谷三丁目", "中野", "中延", "馬込", "駒込"])
        for (line, station) in TokyoWave12WiringSpec.rows {
            let at = line.row(station)
            XCTAssertEqual(station.hiraganaReading, voice.readings[station.jaName], at)
            XCTAssertEqual(station.ttsRisk, risk(station.jaName), at)
            XCTAssertEqual(station.writtenTextJa, station.ttsRisk == .low ? station.jaName : station.hiraganaReading, at)
        }
    }

    func testCounts() {
        let lines = TokyoWave12WiringSpec.lines
        XCTAssertEqual(lines.count, TokyoWave12WiringSpec.expectedLines)
        XCTAssertEqual(lines.map(\.allStations.count), [30, 47, 24, 5, 19, 29, 20, 26, 6, 11, 21])
        XCTAssertEqual(TokyoWave12WiringSpec.rows.count, TokyoWave12WiringSpec.expectedRows)
        let keys = TokyoWave12VoiceKey.wave12
        XCTAssertEqual(keys.count, 187)
        XCTAssertEqual(keys.filter { $0.risk == .high }.count, 47)
        XCTAssertEqual(keys.filter { $0.risk == .medium }.count, 27)
        XCTAssertEqual(keys.filter { $0.risk == .low }.count, 113)
        let shared = keys.filter { $0.rows.count > 1 }
        XCTAssertEqual(shared.count, 32)
        XCTAssertEqual(shared.reduce(0) { $0 + $1.rows.count - 1 }, 51)
        let byKey = Dictionary(uniqueKeysWithValues: keys.map { ($0.key, $0) })
        XCTAssertEqual(byKey["新橋"]?.rows.count, 6)
        XCTAssertEqual(byKey["東京"]?.rows.count, 6)
        XCTAssertEqual(byKey["横浜"]?.rows.count, 5)
        XCTAssertEqual(byKey["品川"]?.rows.count, 5)
        // 195 station bodies: a name two operators share outside an
        // interchange (Kanda, Ueno, Tokyo Metro's and the Asakusa Line's
        // Nihombashi, JR's and Tokyu's Musashi-Kosugi) is one recording but
        // two stations.
        let bodies = Set(TokyoWave12WiringSpec.rows.map(\.station.canonicalStationKey))
        XCTAssertEqual(bodies.count, 195)
        var bodiesByName: [String: Set<String>] = [:]
        for (_, station) in TokyoWave12WiringSpec.rows { bodiesByName[station.jaName, default: []].insert(station.canonicalStationKey) }
        XCTAssertEqual(bodiesByName.filter { $0.value.count > 1 }.keys.sorted(), ["上野", "五反田", "御茶ノ水", "日本橋", "武蔵小杉", "浅草", "神田", "荻窪"].sorted())
    }

    func testTheCheckerFindsNothingInTheSpec() throws {
        XCTAssertEqual(try Self.checker().problems(), [])
        XCTAssertEqual(TokyoWave12WiringChecker().problems(), [])
    }

    func testTheCheckerCatchesBrokenRows() throws {
        var checker = try Self.checker()
        Self.edit("JY04", in: &checker) { $0.hiraganaReading = "" }
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.emptyField("jreast:JY|JY04")))
        XCTAssertTrue(problems.contains(.notHiragana("jreast:JY|JY04")))

        checker = try Self.checker()
        Self.edit("JY04", in: &checker) { $0.hiraganaReading = "オカチマチ" }
        XCTAssertTrue(checker.problems().contains(.notHiragana("jreast:JY|JY04")))

        // 御茶ノ水 read without its ノ.
        checker = try Self.checker()
        Self.edit("JC03", in: &checker) { $0.hiraganaReading = "おちゃみず" }
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.kanaNotRead("jreast:JC|JC03")))
        XCTAssertTrue(problems.contains(.voiceSplit("metro:M|M20")) || problems.contains(.voiceSplit("jreast:JC|JC03")))

        checker = try Self.checker()
        checker.lines[3].stations.append(checker.lines[3].stations[1])
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.duplicateCode("jreast:JT|JT02")))
        XCTAssertTrue(problems.contains(.countMismatch("rows 239")))

        // Ginza's Kanda made JR's station: one name, two operators, no
        // interchange.
        checker = try Self.checker()
        Self.edit("G13", in: &checker) { $0.canonicalStationKey = "jreast|神田" }
        XCTAssertTrue(checker.problems().contains(.bodyBroken("metro:G|G13")))

        // One of Shimbashi's six rows read otherwise.
        checker = try Self.checker()
        Self.edit("A10", in: &checker) { $0.hiraganaReading = "あらたばし" }
        XCTAssertFalse(checker.problems().filter { if case .voiceSplit = $0 { true } else { false } }.isEmpty)
    }

    // MARK: - The Marunouchi Line's branch

    func testTheBranchEndSharesItsKeyAndNoOtherCaseTwinDoes() throws {
        let marunouchi = TokyoWave12WiringSpec.marunouchi
        XCTAssertEqual(marunouchi.branch.map(\.code), ["m03", "m04", "m05", "m06"])
        XCTAssertEqual(marunouchi.branchJoins, "M06")
        let byCode = Dictionary(uniqueKeysWithValues: marunouchi.allStations.map { ($0.code, $0) })
        XCTAssertEqual(byCode["m06"]?.voiceKey, byCode["M06"]?.voiceKey)
        XCTAssertEqual(byCode["m06"]?.canonicalStationKey, "metro|中野坂上")
        XCTAssertEqual(byCode["M06"]?.canonicalStationKey, "metro|中野坂上")
        for number in ["03", "04", "05"] {
            XCTAssertNotEqual(byCode["m\(number)"]?.voiceKey, byCode["M\(number)"]?.voiceKey, number)
            XCTAssertNotEqual(byCode["m\(number)"]?.canonicalStationKey, byCode["M\(number)"]?.canonicalStationKey, number)
        }
        XCTAssertEqual(TokyoWave12VoiceKey.wave12.first { $0.key == "中野坂上" }?.rows, ["metro:M|M06", "metro:M|m06"])

        // 方南町 (m03) put under 新高円寺 (M03)'s name and reading.
        var checker = try Self.checker()
        Self.edit("m03", in: &checker) {
            $0.jaName = "新高円寺"
            $0.hiraganaReading = "しんこうえんじ"
            $0.canonicalStationKey = "metro|新高円寺"
        }
        let problems = checker.problems()
        XCTAssertTrue(problems.contains(.caseTwinMerged("M03/m03")))
        XCTAssertTrue(problems.contains(.countMismatch("voice keys 186")))

        // The branch end named apart from the station it joins.
        checker = try Self.checker()
        Self.edit("m06", in: &checker) {
            $0.jaName = "中野坂上南"
            $0.hiraganaReading = "なかのさかうえみなみ"
            $0.canonicalStationKey = "metro|中野坂上南"
        }
        XCTAssertTrue(checker.problems().contains(.branchBroken("m06>M06")))
    }

    // MARK: - Interchanges

    func testInterchangesMatchTheContract() throws {
        let contract = try Self.contract()
        XCTAssertEqual(Set(contract.interchanges.keys), Set(TokyoWave12Interchange.wave12.map(\.id)))
        for hub in TokyoWave12Interchange.wave12 {
            let json = try XCTUnwrap(contract.interchanges[hub.id], hub.id)
            XCTAssertEqual(json.ja, hub.jaName, hub.id)
            XCTAssertEqual(json.members, hub.members, hub.id)
        }
        XCTAssertEqual(TokyoWave12Interchange.wave12.count, 11)
        XCTAssertEqual(TokyoWave12Interchange.wave12.reduce(0) { $0 + $1.members.count }, 36)
        // Every hub is one recording.
        for hub in TokyoWave12Interchange.wave12 {
            let keys = TokyoWave12VoiceKey.wave12.filter { !$0.hubs.isEmpty && $0.hubs.contains(hub.id) }
            XCTAssertEqual(keys.map(\.key), [hub.jaName], hub.id)
        }

        // Akihabara added to Tokyo's interchange.
        var checker = try Self.checker()
        checker.interchanges[0].members.append("JK28")
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.hubBroken("tokyo|JK28")))
        XCTAssertTrue(problems.contains(.bodyBroken("jreast:JK|JK28")))

        // A member the lines do not have.
        checker = try Self.checker()
        checker.interchanges[9].members.append("KS45")
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.hubBroken("oshiage|KS45")))
    }

    // MARK: - Traction

    func testTractionMatchesTheReadinessFile() throws {
        let traction = try Self.readiness().traction
        XCTAssertEqual(Set(traction.classes.keys), Set(TokyoWave12TractionClass.allCases.map(\.rawValue)))
        for cls in TokyoWave12TractionClass.allCases {
            let json = try XCTUnwrap(traction.classes[cls.rawValue], cls.rawValue)
            XCTAssertEqual(json.gaugeMm, cls.gauge.millimetres, cls.rawValue)
            XCTAssertEqual(json.volts, cls.volts, cls.rawValue)
            XCTAssertEqual(json.current, "DC", cls.rawValue)
            XCTAssertEqual(json.collection, cls.collection.rawValue, cls.rawValue)
        }
        XCTAssertEqual(traction.lines.count, 14)
        XCTAssertEqual(Set(traction.lines.keys), Set(TokyoWave12Traction.lines.keys))
        for (line, json) in traction.lines {
            XCTAssertEqual(json.class, TokyoWave12Traction.of(line)?.rawValue, line)
            XCTAssertGreaterThanOrEqual(json.sources.count, 2, line)
        }
        XCTAssertEqual(Set(TokyoWave12Traction.throughPartners), Set(traction.lines.keys).subtracting(Self.lineIDs))
        // Every series of the contract classed as its line.
        var stock: [String: String] = [:]
        for line in TokyoWave12WiringSpec.lines {
            for series in line.rollingStock { stock["\(line.id)|\(series.series)"] = line.traction?.rawValue }
        }
        XCTAssertEqual(traction.rollingStock, stock)
    }

    func testGinzaAndAsakusaShareTheGaugeButNotThePower() throws {
        let ginza = try XCTUnwrap(TokyoWave12Traction.of("metro:G"))
        let asakusa = try XCTUnwrap(TokyoWave12Traction.of("toei:A"))
        let keikyu = try XCTUnwrap(TokyoWave12Traction.of("keikyu:KK"))
        let yamanote = try XCTUnwrap(TokyoWave12Traction.of("jreast:JY"))
        XCTAssertTrue(ginza.isGaugeCompatible(with: asakusa))
        XCTAssertFalse(ginza.isCompatible(with: asakusa))
        XCTAssertFalse(asakusa.isCompatible(with: ginza))
        XCTAssertEqual(ginza.mismatches(with: asakusa), [.voltage, .collection])
        XCTAssertFalse(TokyoWave12Traction.of("metro:M")?.isCompatible(with: keikyu) ?? true)
        XCTAssertEqual(ginza.mismatches(with: yamanote), [.gauge, .voltage, .collection])
        XCTAssertEqual(asakusa.mismatches(with: yamanote), [.gauge])
        XCTAssertTrue(asakusa.isCompatible(with: keikyu))
        XCTAssertEqual(TokyoWave12Traction.gaugeOnlyBlindSpots(lines: Self.lineIDs), [
            ["metro:G", "toei:A"], ["metro:G", "keikyu:KK"], ["metro:G", "keikyu:KK-airport"],
            ["metro:M", "toei:A"], ["metro:M", "keikyu:KK"], ["metro:M", "keikyu:KK-airport"],
        ])
        // The checker: a Ginza train classed as the Asakusa Line's.
        var checker = try Self.checker()
        checker.stockTraction["metro:G|1000系"] = .standardOverhead1500
        XCTAssertTrue(checker.problems().contains(.fleetIncompatible("metro:G|1000系")))
        checker = try Self.checker()
        checker.traction["keisei:KS"] = nil
        XCTAssertTrue(checker.problems().contains(.tractionMissing("keisei:KS")))
    }

    // MARK: - Through running

    func testTheFourThroughRunsMatchTheContractAndPass() throws {
        let contract = try Self.contract()
        var nodes: [String: Contract.ThroughNode] = [:]
        for run in TokyoWave12ThroughRun.wave12 {
            nodes[run.node] = Contract.ThroughNode(peer: run.peer, hub: run.hub)
            nodes[run.peer] = Contract.ThroughNode(peer: run.node, hub: run.hub)
        }
        XCTAssertEqual(Set(contract.throughNodes.keys), Set(nodes.keys))
        for (node, json) in contract.throughNodes {
            XCTAssertEqual(json.peer, nodes[node]?.peer, node)
            XCTAssertEqual(json.hub, nodes[node]?.hub, node)
        }
        let lines = TokyoWave12WiringSpec.lines
        let pairs = TokyoWave12ThroughRun.wave12.map {
            [TokyoWave12ThroughRun.line(of: $0.node, in: lines) ?? "?", TokyoWave12ThroughRun.line(of: $0.peer, in: lines) ?? "?"]
        }
        XCTAssertEqual(pairs, [["keikyu:KK", "toei:A"], ["toei:A", "keisei:KS"], ["tokyu:TY", "metro:F"], ["tokyu:TY", "mm:MM"]])
        for pair in pairs {
            let a = try XCTUnwrap(TokyoWave12Traction.of(pair[0])), b = try XCTUnwrap(TokyoWave12Traction.of(pair[1]))
            XCTAssertTrue(a.isCompatible(with: b), "\(pair)")
            XCTAssertTrue(b.isCompatible(with: a), "\(pair)")
        }
        // The Toyoko Line's 5050 series runs onto the Fukutoshin Line's
        // 1,067 mm, not Tokyo Metro's 1,435 mm Ginza Line beside it.
        XCTAssertFalse(TokyoWave12Traction.of("tokyu:TY")?.isCompatible(with: .standardThirdRail600) ?? true)
    }

    func testTheCheckerCatchesBrokenThroughRuns() throws {
        // Tokyo Metro registered as one system: the Fukutoshin Line taken
        // for 1,435 mm.
        var checker = try Self.checker()
        checker.traction["metro:F"] = .standardThirdRail600
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.throughIncompatible("TY01>metro:F16")))
        XCTAssertTrue(problems.contains(.fleetIncompatible("TY01>metro:F16 tokyu:TY|5050系")))

        // The 5050 series classed 1,435 mm: wrong on its own line and on
        // both lines it runs onto.
        checker = try Self.checker()
        checker.stockTraction["tokyu:TY|5050系"] = .standardOverhead1500
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.fleetIncompatible("tokyu:TY|5050系")))
        XCTAssertTrue(problems.contains(.fleetIncompatible("TY21>mm:MM01 tokyu:TY|5050系")))

        // A boundary in the middle of a line, or at the wrong hub.
        checker = try Self.checker()
        checker.through[0].node = "KK01"
        XCTAssertTrue(checker.problems().contains(.throughBroken("KK01>A07")))
        checker = try Self.checker()
        checker.through[2].hub = "shinjuku"
        XCTAssertTrue(checker.problems().contains(.throughBroken("TY01>metro:F16")))
    }

    // MARK: - The game's gauge table

    /// JR East's is registered as decision 1477 expects (decision 1855),
    /// the others not yet.
    func testTheGameHasRegisteredJREastOnly() throws {
        for line in TokyoWave12Traction.lines.keys.sorted() {
            XCTAssertEqual(TrackGauge.ofRealLine(line), line.hasPrefix("jreast:") ? TokyoWave12Traction.expectedGauge(ofRealLine: line) : nil, line)
            XCTAssertEqual(TokyoWave12Traction.expectedGauge(ofRealLine: line)?.loading, .conventional, line)
        }
        XCTAssertEqual(TokyoWave12WiringSpec.systems, ["jreast", "keikyu", "keisei", "metro", "mm", "toei", "tokyu"])
        XCTAssertEqual(TokyoWave12Traction.systemsSplitByLine, ["metro": [.standard: ["G", "M"], .cape: ["F"]]])
        XCTAssertEqual(TokyoWave12Traction.expectedGauge(ofRealLine: "metro:F"), .cape)
        XCTAssertEqual(TokyoWave12Traction.expectedGauge(ofRealLine: "metro:G"), .standard)
        XCTAssertEqual(TokyoWave12Traction.expectedGauge(ofRealLine: "keikyu:KK-airport"), .standard)

        // Registered the way decision 1477 says it must not be.
        var checker = try Self.checker()
        checker.registeredGauge = { $0.hasPrefix("metro:") ? .standard : nil }
        XCTAssertEqual(checker.problems(), [.gaugeRegistration("metro:F")])
        checker.registeredGauge = { $0.hasPrefix("jreast:") ? .shinkansen : nil }
        XCTAssertEqual(checker.problems().count, 5)
        // And the right way.
        checker.registeredGauge = { TokyoWave12Traction.expectedGauge(ofRealLine: $0) }
        XCTAssertEqual(checker.problems(), [])
    }

    // MARK: - Readings against the announcer and other maps

    func testReadingsAgreeWithTheAnnouncerAndTheOtherMaps() throws {
        let japanese = CabAnnouncerPronunciation.overrides(for: .japanese)
        let chinese = CabAnnouncerPronunciation.overrides(for: .traditionalChinese)
        for key in TokyoWave12VoiceKey.wave12 {
            // Not in the announcer's table yet: every one is to record.
            XCTAssertEqual(CabAnnouncerPronunciation.spoken(key.key, for: .japanese), key.key, key.key)
            XCTAssertNil(japanese[key.key], key.key)
            XCTAssertNil(chinese[key.key], key.key)
        }
        let others = try Self.checker().otherReadings
        var differs: [String] = []
        for key in TokyoWave12VoiceKey.wave12 where !(others[key.key] ?? []).subtracting([key.reading]).isEmpty {
            differs.append(key.key)
            XCTAssertEqual(key.risk, .high, key.key)
        }
        // 三田: みた here, さんだ on the Kansai map; 日本橋: にほんばし here,
        // にっぽんばし in decision 1381's Osaka Metro table. Both high.
        XCTAssertEqual(differs.sorted(), ["三田", "日本橋"].sorted())
        XCTAssertTrue(others["三田"]?.contains("さんだ") ?? false)
        XCTAssertTrue(others["日本橋"]?.contains("にっぽんばし") ?? false)

        // Osaka's 日本橋 added to the announcer's table.
        var checker = try Self.checker()
        checker.announcerJapanese["日本橋"] = "にっぽんばし"
        XCTAssertEqual(checker.problems(), [.announcerConflict("日本橋")])
        // A Tokyo name taken as a Chinese key.
        checker = try Self.checker()
        checker.announcerChinese["押上"] = "押尚"
        XCTAssertEqual(checker.problems(), [.announcerChineseKey("押上")])
        // 三田 no longer high.
        checker = try Self.checker()
        Self.edit("A08", in: &checker) { $0.ttsRisk = .medium }
        let problems = checker.problems()
        XCTAssertTrue(problems.contains(.otherMapNotHigh("三田")))
        XCTAssertTrue(problems.contains(.countMismatch("high 46")))
        // Two names read alike, one of them not high.
        checker = try Self.checker()
        Self.edit("JY10", in: &checker) { $0.hiraganaReading = "こまごめ" }
        Self.edit("A02", in: &checker) { $0.hiraganaReading = "こまごめ" }
        XCTAssertTrue(checker.problems().contains(.homophoneNotHigh("駒込")))
    }

    // MARK: - PLATEAU stations and Haneda

    func testPlateauStationsMatchTheContract() throws {
        let contract = try Self.contract()
        XCTAssertEqual(contract.plateauStations.map(\.id), TokyoWave12PlateauStation.wave12.map(\.id))
        for (json, station) in zip(contract.plateauStations, TokyoWave12PlateauStation.wave12) {
            XCTAssertEqual(json.nameJA, station.nameJa, station.id)
            XCTAssertEqual(json.nameZH, station.nameZh, station.id)
            XCTAssertEqual(json.nameEN, station.nameEn, station.id)
            XCTAssertEqual(json.region, "jp-tokyo", station.id)
            XCTAssertEqual(json.packFlag, "tokyo_pack_in_game", station.id)
            XCTAssertEqual(json.checklist.count, station.checklistItems, station.id)
            XCTAssertEqual(json.stationLandmark.count, station.landmarkOptions.count, station.id)
            for (option, landmark) in zip(json.stationLandmark, station.landmarkOptions) {
                XCTAssertEqual(option.railHeightM, landmark.railHeightM, station.id)
                XCTAssertEqual(option.suppressesPlatforms, landmark.suppressesPlatforms, station.id)
                XCTAssertEqual(option.keepsBelowM, landmark.keepsBelowM, station.id)
                XCTAssertEqual(option.when, landmark.when, station.id)
            }
            XCTAssertEqual(station.hub, contract.interchanges[station.id] == nil ? nil : station.id, station.id)
        }
        // Shin-Yokohama has no Wave 1 or 2 line.
        let names = Set(TokyoWave12WiringSpec.rows.map(\.station.jaName))
        XCTAssertFalse(names.contains("新横浜"))

        var checker = try Self.checker()
        checker.plateau[1].landmarkOptions[0].when = nil
        XCTAssertTrue(checker.problems().contains(.pendingBroken("plateau:shinagawa|stationLandmark")))
        checker = try Self.checker()
        checker.pending.removeAll { $0.scope == "plateau:shin-yokohama" && $0.field == "line" }
        XCTAssertTrue(checker.problems().contains(.pendingBroken("plateau:shin-yokohama|line")))
    }

    func testHanedaIsTheAirportLinesLastTwoStops() throws {
        let airport = TokyoWave12WiringSpec.keikyuAirport
        XCTAssertEqual(airport.id, TokyoWave12Haneda.line)
        XCTAssertEqual(airport.joins, "KK11")
        XCTAssertEqual(airport.stations.suffix(2).map(\.code), [TokyoWave12Haneda.terminal3, TokyoWave12Haneda.terminal1And2])
        let hub = try XCTUnwrap(TokyoWave12Interchange.wave12.first { $0.id == TokyoWave12Haneda.hub })
        XCTAssertEqual(hub.members, [TokyoWave12Haneda.terminal1And2])
        XCTAssertFalse(hub.members.contains(TokyoWave12Haneda.terminal3))
        let contract = try Self.contract()
        let t3 = try XCTUnwrap(contract.stations.first { $0.code == TokyoWave12Haneda.terminal3 })
        XCTAssertNil(t3.lat)
        XCTAssertNil(t3.hub)
        // The game knows Haneda only as a destination.
        XCTAssertNotNil(AirportCatalog.destinations[TokyoWave12Haneda.airportKey])
        XCTAssertFalse(AirportCatalog.places.contains { $0.key == TokyoWave12Haneda.airportKey })
        XCTAssertFalse(AirportCatalog.runways.keys.contains { $0.hasPrefix(TokyoWave12Haneda.airportKey) })
    }

    // MARK: - Pending

    /// Decision 1477's pending list, derived again from the contract by its
    /// rules, against ``TokyoWave12Pending``.
    func testPendingMatchesTheContract() throws {
        let contract = try Self.contract()
        let pending = TokyoWave12Pending.wave12
        XCTAssertEqual(pending.count, 26)
        for item in pending { XCTAssertFalse(item.resolveWhen.isEmpty, "\(item.scope)|\(item.field)") }
        let fields = Set(pending.map { "\($0.scope)|\($0.field)" })
        XCTAssertEqual(fields.count, pending.count)

        // Stations: 202 codes with no coordinates, 36 with an approximate
        // hub centre only.
        XCTAssertEqual(contract.stations.filter { $0.lat == nil }.count, 202)
        XCTAssertEqual(contract.stations.filter { $0.lat != nil }.count, 36)
        XCTAssertTrue(fields.isSuperset(of: ["stations|lat/lon", "stations|lat/lon（精確）", "stations|en", "stations|zh"]))

        // PLATEAU, by decision 1477's rules.
        var plateau: [String] = []
        let names = Set(contract.stations.map(\.ja))
        for station in contract.plateauStations {
            let scope = "plateau:\(station.id)"
            if contract.game[station.packFlag] == false { plateau.append("\(scope)|map") }
            plateau.append("\(scope)|groundElevationM")
            if contract.interchanges[station.id] == nil, !names.contains(station.nameJA) { plateau.append("\(scope)|line") }
            for level in station.levels where ["ground", "elevated", "elevatedUpper"].contains(level.model) {
                if level.modelRailHeightM == nil { plateau.append("\(scope)|levels[\(level.tracks)].modelRailHeightM") }
                if level.real != level.model { plateau.append("\(scope)|levels[\(level.tracks)]") }
            }
            for bearing in station.trackBearings {
                if let model = bearing.modelDeg {
                    let gap = abs(bearing.osmDeg - model).truncatingRemainder(dividingBy: 360)
                    if min(gap, 360 - gap) > 1.0 { plateau.append("\(scope)|trackBearings[\(bearing.tracks)]") }
                } else if !bearing.tracks.contains("地下") {
                    plateau.append("\(scope)|trackBearings[\(bearing.tracks)].modelDeg")
                }
            }
            if station.plateau.note?.contains("接回時") == true { plateau.append("\(scope)|plateau.provider") }
            if station.stationLandmark.count > 1 { plateau.append("\(scope)|stationLandmark") }
        }
        XCTAssertEqual(pending.filter { $0.scope.hasPrefix("plateau:") }.map { "\($0.scope)|\($0.field)" }, plateau)

        // Haneda: KK16 has no coordinates, the contract has no airport, the
        // game no Place or runway.
        XCTAssertEqual(pending.filter { $0.scope == "airport:HND" }.map(\.field), [
            "KK16.lat/lon", "KK17.lat/lon（精確）", "referencePoint/elevationM/runways", "AirportCatalog",
        ])
        // The game: what holds today.
        XCTAssertEqual(pending.filter { $0.scope == "game" }.map(\.field), ["TrackGauge.ofRealLine", "TrackGauge.ofRealLine[metro]", "electrification"])
        XCTAssertTrue(TokyoWave12WiringSpec.systems.filter { $0 != "jreast" }.allSatisfy { system in
            TokyoWave12Traction.lines.keys.filter { $0.hasPrefix("\(system):") }.allSatisfy { TrackGauge.ofRealLine($0) == nil }
        }, "a system besides JR East's is registered now: update TokyoWave12Pending")
        XCTAssertEqual(pending.filter { TokyoWave12Pending.addedHere.contains("\($0.scope)|\($0.field)") }.count, 1)

        var checker = try Self.checker()
        checker.pending.removeAll { $0.field == "zh" }
        XCTAssertEqual(checker.problems(), [.pendingBroken("stations|zh")])
        checker = try Self.checker()
        checker.pending.append(checker.pending[0])
        XCTAssertEqual(checker.problems(), [.pendingBroken("stations|lat/lon")])
    }
}
