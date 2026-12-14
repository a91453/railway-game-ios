import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1476: ``NagoyaWave1WiringSpec`` and its checker
/// (``NagoyaWave1WiringChecker``) against decision 1405's contract
/// (`tools/nagoya-map/nagoya_wave1_spec.json`, decision 1436's airport
/// amendment) and decision 1472's readiness tables
/// (`tools/nagoya-map/nagoya_wave1_readiness.json`), row by row.
final class NagoyaWave1WiringTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let lineIDs = ["meitetsu:TA", "jrcentral:CA", "jrcentral:CF", "kintetsu:E", "nagoyasubway:H", "nagoyasubway:M", "aonami:AN"]

    // MARK: - The contract, as JSON

    private struct Contract: Decodable {
        struct Service: Decodable {
            var peakTph: Int
            var peakHeadwayMin: Double
            var offpeakTph: Int
            var offpeakHeadwayMin: Double
        }

        struct Stock: Decodable {
            var series: String
            var use: String
            var cars: [Int]
            var maxKmh: Int?
        }

        struct Loop: Decodable {
            var totalStations: Int
            var closingVia: [String]
            var closesAt: String
        }

        struct Line: Decodable {
            var id: String
            var operatorJA: String
            var nameZH: String
            var nameEN: String
            var nameJA: String
            var topology: String
            var termini: [String]?
            var loop: Loop?
            var lengthKm: Double
            var service: Service
            var gameServices: [String]
            var rollingStock: [Stock]
            var status: String
            var stations: [String]
        }

        struct Station: Decodable {
            var code: String
            var line: String
            var ja: String
            var zh: String
            var en: String
            var kana: String
            var hub: String?
            var hardReading: Bool?
            var zhAlt: String?
            var enAlt: String?
            var note: String?
        }

        struct Interchange: Decodable {
            var ja: String
            var zh: String
            var members: [String]
            var distinctNames: [String: String]
            var externalLinks: [String]
        }

        struct Point: Decodable {
            var lat: Double
            var lon: Double
        }

        struct Runway: Decodable {
            var designator: String?
            var lengthM: Int
            var widthM: Int
        }

        struct PlannedRunway: Decodable {
            var lengthM: Int
            var widthM: Int
            var designator: String?
            var plannedOpeningBy: String
        }

        struct Candidate: Decodable {
            var lat: Double
            var lon: Double
        }

        struct Position: Decodable {
            var station: String
            var status: String
            var candidates: [Candidate]
            var differenceM: Int
        }

        struct Airport: Decodable {
            var iata: String
            var icao: String
            var nameJA: String
            var nameZH: String
            var nameEN: String
            var referencePoint: Point
            var elevationM: Double
            var elevationFt: Int
            var runwayElevationM: Double
            var runwayElevationFt: Int
            var runways: [Runway]
            var plannedRunway: PlannedRunway
            var railStation: String
            var railLine: String
            var fastestRailToMeitetsuNagoyaMin: Int
            var railStationPosition: Position
            var verification: String
        }

        struct Offset: Decodable {
            var east: Double
            var north: Double
        }

        struct Box: Decodable {
            var east: Double
            var north: Double
            var height: Double
        }

        struct Triangles: Decodable {
            var near: Int
            var far: Int
        }

        struct Level: Decodable {
            var tracks: String
            var real: String
            var model: String
            var modelRailHeightM: Double?
            var mismatch: String?
        }

        struct Landmark: Decodable {
            var railHeightM: Double?
            var suppressesPlatforms: String
            var keepsBelowM: Double?
            var when: String?
        }

        struct Plateau: Decodable {
            var dataset: String
            var fiscalYear: Int
            var note: String?
        }

        struct PlateauStation: Decodable {
            var id: String
            var nameJA: String
            var nameZH: String
            var nameEN: String
            var region: String
            var packFlag: String
            var modelOrigin: Point
            var bboxCentreOffsetM: Offset
            var registration: Point
            var gsi: Point
            var bboxM: Box
            var triangles: Triangles
            var levels: [Level]
            var stationLandmark: [Landmark]
            var plateau: Plateau
        }

        struct Game: Decodable {
            var nagoya_pack_in_game: Bool
            var tokyo_pack_in_game: Bool
            var hokuriku_pack_in_game: Bool
            var mapPacksDir: String
            var packFolderAliases: [String: [String]]
            var regionsOpen: [String: Bool]
        }

        var version: Int
        var decision: Int
        var game: Game
        var lines: [Line]
        var interchanges: [String: Interchange]
        var airport: Airport
        var plateau_stations: [PlateauStation]
        var stations: [Station]
    }

    private struct Readiness: Decodable {
        struct TractionClass: Decodable {
            var gaugeMm: Int
            var current: String
            var volts: Int
            var collection: String
        }

        struct TractionLine: Decodable {
            var lineClass: String
            var sources: [String]

            enum CodingKeys: String, CodingKey {
                case lineClass = "class"
                case sources
            }
        }

        struct Traction: Decodable {
            var classes: [String: TractionClass]
            var lines: [String: TractionLine]
            var rollingStock: [String: String]
        }

        var version: Int
        var decision: Int
        var spec: String
        var traction: Traction
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ path: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: root.appendingPathComponent(path)))
    }

    private static func contract() throws -> Contract { try decode(Contract.self, "tools/nagoya-map/nagoya_wave1_spec.json") }
    private static func readiness() throws -> Readiness { try decode(Readiness.self, "tools/nagoya-map/nagoya_wave1_readiness.json") }

    private static var specStations: [NagoyaWave1Station] { NagoyaWave1WiringSpec.lines.flatMap(\.stations) }

    // MARK: - Lines

    func testTheSevenLinesMatchTheContract() throws {
        let contract = try Self.contract()
        XCTAssertEqual(contract.version, 1)
        XCTAssertEqual(contract.decision, 1405)
        XCTAssertEqual(contract.lines.map(\.id), Self.lineIDs)
        XCTAssertEqual(NagoyaWave1WiringSpec.lines.map(\.id), Self.lineIDs)
        for (json, line) in zip(contract.lines, NagoyaWave1WiringSpec.lines) {
            XCTAssertEqual(json.operatorJA, line.operatorJA, line.id)
            XCTAssertEqual(json.nameZH, line.zhName, line.id)
            XCTAssertEqual(json.nameEN, line.enName, line.id)
            XCTAssertEqual(json.nameJA, line.jaName, line.id)
            XCTAssertEqual(json.lengthKm, line.lengthKm, line.id)
            XCTAssertEqual(json.status, "planned", line.id)
            XCTAssertEqual(json.service.peakTph, line.service.peakTph, line.id)
            XCTAssertEqual(json.service.peakHeadwayMin, line.service.peakHeadwayMin, line.id)
            XCTAssertEqual(json.service.offpeakTph, line.service.offpeakTph, line.id)
            XCTAssertEqual(json.service.offpeakHeadwayMin, line.service.offpeakHeadwayMin, line.id)
            XCTAssertEqual(json.gameServices, line.gameServices, line.id)
            XCTAssertEqual(json.rollingStock.map(\.series), line.rollingStock.map(\.series), line.id)
            XCTAssertEqual(json.rollingStock.map(\.use), line.rollingStock.map(\.use), line.id)
            XCTAssertEqual(json.rollingStock.map(\.cars), line.rollingStock.map(\.cars), line.id)
            XCTAssertEqual(json.rollingStock.map(\.maxKmh), line.rollingStock.map(\.maxKmh), line.id)
            XCTAssertEqual(json.stations, line.stations.map(\.code), line.id)
            switch line.topology {
            case .linear(let termini):
                XCTAssertEqual(json.topology, "linear", line.id)
                XCTAssertEqual(json.termini, termini, line.id)
            case .loop(let total, let closingVia, let closesAt):
                XCTAssertEqual(json.topology, "loop", line.id)
                XCTAssertEqual(json.loop?.totalStations, total)
                XCTAssertEqual(json.loop?.closingVia, closingVia)
                XCTAssertEqual(json.loop?.closesAt, closesAt)
            }
        }
    }

    func testTheMeijoLineClosesRoundItsLoop() {
        let meijo = NagoyaWave1WiringSpec.meijo
        XCTAssertEqual(meijo.loopOrder.first, "M01")
        XCTAssertEqual(meijo.loopOrder.last, "M01")
        XCTAssertEqual(Array(meijo.loopOrder.suffix(6)), ["M24", "M25", "M26", "M27", "M28", "M01"])
        XCTAssertEqual(meijo.stations.filter { $0.hub != nil }.map(\.code), ["M01", "M05", "M12", "M17"])
        XCTAssertEqual(NagoyaWave1WiringSpec.lines.filter { if case .loop = $0.topology { true } else { false } }.map(\.id), ["nagoyasubway:M"])
    }

    // MARK: - Stations

    func testTheEightyStationsMatchTheContractRowByRow() throws {
        let contract = try Self.contract()
        XCTAssertEqual(contract.stations.count, 80)
        let rows = NagoyaWave1WiringSpec.lines.flatMap { line in line.stations.map { (line.id, $0) } }
        XCTAssertEqual(rows.count, contract.stations.count)
        for (json, (lineID, station)) in zip(contract.stations, rows) {
            let at = "\(lineID)|\(station.code)"
            XCTAssertEqual(json.code, station.code, at)
            XCTAssertEqual(json.line, lineID, at)
            XCTAssertEqual(json.zh, station.zhName, at)
            XCTAssertEqual(json.ja, station.jaName, at)
            XCTAssertEqual(json.en, station.enName, at)
            XCTAssertEqual(json.kana, station.hiraganaReading, at)
            XCTAssertEqual(json.hub, station.hub, at)
            XCTAssertEqual(json.hardReading ?? false, station.hardReading, at)
            XCTAssertEqual(json.zhAlt, station.zhAlt, at)
            XCTAssertEqual(json.enAlt, station.enAlt, at)
            XCTAssertEqual(json.note, station.note, at)
            XCTAssertEqual(station.ttsRisk, station.derivedRisk, at)
        }
    }

    func testCountsAndRisks() {
        let stations = Self.specStations
        XCTAssertEqual(stations.count, NagoyaWave1WiringSpec.expectedRows)
        XCTAssertEqual(NagoyaWave1WiringSpec.lines.map(\.stations.count), [12, 12, 11, 11, 14, 12, 8])
        XCTAssertEqual(stations.filter { $0.ttsRisk == .high }.count, 15)
        XCTAssertEqual(stations.filter { $0.ttsRisk == .medium }.count, 7)
        let keys = NagoyaWave1Voice.keys
        XCTAssertEqual(keys.count, 70)
        XCTAssertEqual(keys.count * 2, 140, "Japanese and English, one take each")
        for risk in NagoyaWave1TTSRisk.allCases {
            XCTAssertEqual(keys.filter { $0.risk == risk }.count, NagoyaWave1WiringSpec.expectedRiskCounts[risk], risk.rawValue)
        }
    }

    func testRenamesAreMarked() {
        let byCode = Dictionary(uniqueKeysWithValues: Self.specStations.map { ($0.code, $0) })
        XCTAssertEqual(NagoyaWave1WiringSpec.renames.map(\.code), ["M07", "AN07"])
        XCTAssertEqual(byCode["M07"]?.jaName, "名古屋城")
        XCTAssertEqual(byCode["M07"]?.enAlt, "Nagoyajo")
        XCTAssertEqual(byCode["M07"]?.ttsRisk, .medium)
        XCTAssertEqual(byCode["AN07"]?.jaName, "港北")
        XCTAssertEqual(byCode["AN07"]?.ttsRisk, .medium)
        for rename in NagoyaWave1WiringSpec.renames {
            let note = byCode[rename.code]?.note ?? ""
            XCTAssertTrue(note.contains(rename.former) && note.contains(rename.since), rename.code)
        }
    }

    // MARK: - Voice

    /// Decision 1472's ledger, rebuilt from the JSON as its Python builds it.
    func testVoiceKeysMatchTheReadinessLedger() throws {
        let contract = try Self.contract()
        func risk(_ station: Contract.Station) -> String {
            if station.hardReading == true { return "高" }
            return station.note != nil || station.zhAlt != nil || station.enAlt != nil ? "中" : "低"
        }
        var order: [String] = []
        var groups: [String: [Contract.Station]] = [:]
        for station in contract.stations {
            if groups[station.ja] == nil { order.append(station.ja) }
            groups[station.ja, default: []].append(station)
        }
        let rank = ["高", "中", "低"]
        let keys = NagoyaWave1Voice.keys
        XCTAssertEqual(keys.map(\.jaName), order)
        for (ja, key) in zip(order, keys) {
            let group = try XCTUnwrap(groups[ja])
            let first = try XCTUnwrap(group.first)
            XCTAssertEqual(key.zhKey, first.zh, ja)
            XCTAssertEqual(key.enName, first.en, ja)
            XCTAssertEqual(key.hiraganaReading, first.kana, ja)
            XCTAssertEqual(key.hub, first.hub, ja)
            XCTAssertEqual(key.codes, group.map(\.code), ja)
            let wanted = group.map(risk).min { (rank.firstIndex(of: $0) ?? 0) < (rank.firstIndex(of: $1) ?? 0) }
            XCTAssertEqual(key.risk.rawValue, wanted, ja)
            XCTAssertEqual(key.writtenTextJa, key.risk == .low ? ja : first.kana, ja)
        }
        // The ten merged rows: Nagoya on four lines, Kanayama on four,
        // Sakae, Ozone, Chikusa and Motoyama on two.
        XCTAssertEqual(keys.filter { $0.codes.count > 1 }.map(\.codes), [
            ["NH34", "CA66", "CF01", "M01"], ["CA68", "CF00", "H08", "AN01"], ["CF03", "H12"], ["CF04", "M12"],
            ["H10", "M05"], ["H16", "M17"],
        ])
    }

    func testTheFifteenHardReadings() throws {
        let contract = try Self.contract()
        let hard = contract.stations.filter { $0.hardReading == true }
        XCTAssertEqual(NagoyaWave1Voice.hardReadings.map(\.jaName), hard.map(\.ja))
        XCTAssertEqual(NagoyaWave1Voice.hardReadings.map(\.reading), hard.map(\.kana))
        XCTAssertEqual(Set(NagoyaWave1Voice.hardReadings.map(\.jaName)), [
            "稲永", "蒲郡", "大府", "鶴舞", "勝川", "神領", "近鉄富田", "白子", "高畑", "上社", "上前津", "八事", "新瑞橋", "聚楽園", "常滑",
        ])
        let table = NagoyaWave1Voice.japanese
        let samples = [
            "鶴舞": "つるまい", "勝川": "かちがわ", "八事": "やごと", "新瑞橋": "あらたまばし", "稲永": "いなえい", "稻永": "いなえい",
            "白子": "しろこ", "上社": "かみやしろ", "聚楽園": "しゅうらくえん", "聚樂園": "しゅうらくえん", "名古屋城": "なごやじょう",
        ]
        for (name, reading) in samples {
            XCTAssertEqual(table[name], reading, name)
        }
        for (name, reading) in table {
            XCTAssertTrue(NagoyaWave1Voice.isHiragana(reading), name)
            XCTAssertNil(table[reading], "\(name) reads as another key")
        }
        XCTAssertNil(table["名古屋"], "a low-risk name is read as written")
        XCTAssertEqual(NagoyaWave1Voice.hiragana("ささしまライブ"), "ささしまらいぶ")
    }

    /// The announcer's tables serve every map: where one already reads a
    /// Nagoya name, it reads it the Nagoya way.
    func testReadingsAgreeWithTheAnnouncer() {
        for (name, reading) in NagoyaWave1Voice.japanese {
            let spoken = CabAnnouncerPronunciation.spoken(name, for: .japanese)
            if spoken != name {
                XCTAssertEqual(spoken, reading, name)
            }
        }
    }

    // MARK: - Interchanges

    func testTheNineInterchangesMatchTheContract() throws {
        let contract = try Self.contract()
        let hubs = NagoyaWave1Interchange.wave1
        XCTAssertEqual(hubs.count, 9)
        XCTAssertEqual(Set(hubs.map(\.id)), Set(contract.interchanges.keys))
        for hub in hubs {
            let json = try XCTUnwrap(contract.interchanges[hub.id], hub.id)
            XCTAssertEqual(json.ja, hub.jaName, hub.id)
            XCTAssertEqual(json.zh, hub.zhName, hub.id)
            XCTAssertEqual(json.members, hub.members, hub.id)
            XCTAssertEqual(json.distinctNames, hub.distinctNames, hub.id)
            XCTAssertEqual(json.externalLinks, hub.externalLinks, hub.id)
        }
    }

    func testNagoyaKeepsMeitetsuAndKintetsuNamesApart() throws {
        let nagoya = try XCTUnwrap(NagoyaWave1Interchange.wave1.first { $0.id == "nagoya" })
        XCTAssertEqual(nagoya.distinctNames.keys.sorted(), ["E01", "NH36"])
        let keys = NagoyaWave1Voice.keys
        XCTAssertEqual(keys.first { $0.codes.contains("NH36") }?.codes, ["NH36"])
        XCTAssertEqual(keys.first { $0.codes.contains("NH36") }?.jaName, "名鉄名古屋")
        XCTAssertEqual(keys.first { $0.codes.contains("E01") }?.codes, ["E01"])
        XCTAssertEqual(keys.first { $0.codes.contains("E01") }?.jaName, "近鉄名古屋")
        XCTAssertEqual(keys.first { $0.jaName == "名古屋" }?.codes, ["CA68", "CF00", "H08", "AN01"])
    }

    // MARK: - Traction

    func testTractionMatchesTheReadinessTables() throws {
        let readiness = try Self.readiness()
        XCTAssertEqual(readiness.version, 1)
        XCTAssertEqual(readiness.decision, 1472)
        XCTAssertEqual(readiness.spec, "nagoya_wave1_spec.json")
        let classes = readiness.traction.classes
        XCTAssertEqual(Set(classes.keys), Set(NagoyaWave1Traction.allCases.map(\.rawValue)))
        for traction in NagoyaWave1Traction.allCases {
            let json = try XCTUnwrap(classes[traction.rawValue])
            XCTAssertEqual(json.gaugeMm, traction.gaugeMm, traction.rawValue)
            XCTAssertEqual(json.current, "DC", traction.rawValue)
            XCTAssertEqual(json.volts, traction.volts, traction.rawValue)
            XCTAssertEqual(json.collection, traction.collection.rawValue, traction.rawValue)
        }
        XCTAssertEqual(Set(readiness.traction.lines.keys), Set(Self.lineIDs))
        var stock: [String: String] = [:]
        for line in NagoyaWave1WiringSpec.lines {
            XCTAssertEqual(readiness.traction.lines[line.id]?.lineClass, line.traction.rawValue, line.id)
            XCTAssertGreaterThanOrEqual(readiness.traction.lines[line.id]?.sources.count ?? 0, 2, line.id)
            for car in line.rollingStock {
                stock["\(line.id)|\(car.series)"] = line.traction.rawValue
            }
        }
        XCTAssertEqual(readiness.traction.rollingStock, stock)
    }

    func testTheCompatibilityMatrix() throws {
        let readiness = try Self.readiness()
        let byID = Dictionary(uniqueKeysWithValues: NagoyaWave1WiringSpec.lines.map { ($0.id, $0.traction) })
        func mismatches(_ a: String, _ b: String) throws -> [NagoyaWave1Traction.Mismatch] {
            try XCTUnwrap(byID[a]).mismatches(with: XCTUnwrap(byID[b]))
        }
        // Kintetsu and the subway: one gauge, but not one current or rail.
        XCTAssertEqual(try mismatches("kintetsu:E", "nagoyasubway:H"), [.power, .collection])
        XCTAssertEqual(try mismatches("kintetsu:E", "nagoyasubway:M"), [.power, .collection])
        XCTAssertEqual(try mismatches("meitetsu:TA", "kintetsu:E"), [.gauge])
        XCTAssertEqual(try mismatches("aonami:AN", "nagoyasubway:H"), [.gauge, .power, .collection])
        XCTAssertEqual(try mismatches("jrcentral:CA", "jrcentral:CF"), [])
        XCTAssertEqual(try mismatches("meitetsu:TA", "aonami:AN"), [])
        XCTAssertEqual(try mismatches("nagoyasubway:H", "nagoyasubway:M"), [])
        // The pairs the game's gauge-only dispatch cannot tell apart, as
        // decision 1472 derives them from its classes, are the forbidden.
        let classes = readiness.traction.classes
        var blind: [[String]] = []
        for (index, a) in Self.lineIDs.enumerated() {
            for b in Self.lineIDs[(index + 1)...] {
                let ca = try XCTUnwrap(classes[XCTUnwrap(readiness.traction.lines[a]?.lineClass)])
                let cb = try XCTUnwrap(classes[XCTUnwrap(readiness.traction.lines[b]?.lineClass)])
                if ca.gaugeMm == cb.gaugeMm, ca.volts != cb.volts || ca.collection != cb.collection { blind.append([a, b]) }
            }
        }
        XCTAssertEqual(NagoyaWave1TrackJoin.forbidden.map { [$0.lineA, $0.lineB] }, blind)
        XCTAssertEqual(NagoyaWave1TrackJoin.planned, [])
        // Kintetsu Nagoya and the Higashiyama Line's Nagoya are one interchange.
        let nagoya = try XCTUnwrap(NagoyaWave1Interchange.wave1.first { $0.id == "nagoya" })
        XCTAssertTrue(nagoya.members.contains("E01") && nagoya.members.contains("H08"))
    }

    func testTheGameGaugeAgreesWhereItKnowsTheSystem() {
        XCTAssertEqual(TrackGauge.ofRealLine("kintetsu:E"), .standard)
        for line in NagoyaWave1WiringSpec.lines {
            if let gauge = TrackGauge.ofRealLine(line.id) {
                XCTAssertEqual(gauge, line.traction.trackGauge, line.id)
            }
        }
        XCTAssertEqual(NagoyaWave1Traction.capeDC1500Overhead.trackGauge, .cape)
        XCTAssertEqual(NagoyaWave1Traction.standardDC600ThirdRail.trackGauge, .standard)
    }

    // MARK: - Airport

    func testTheAirportMatchesTheContract() throws {
        let json = try Self.contract().airport
        let airport = NagoyaWave1Airport.chubuCentrair
        XCTAssertEqual(json.iata, airport.iata)
        XCTAssertEqual(json.icao, airport.icao)
        XCTAssertEqual(json.nameJA, airport.nameJA)
        XCTAssertEqual(json.nameZH, airport.nameZH)
        XCTAssertEqual(json.nameEN, airport.nameEN)
        XCTAssertEqual(json.referencePoint.lat, airport.referencePoint.lat)
        XCTAssertEqual(json.referencePoint.lon, airport.referencePoint.lon)
        XCTAssertEqual(json.elevationM, airport.elevationM)
        XCTAssertEqual(json.elevationFt, airport.elevationFt)
        XCTAssertEqual(json.runwayElevationM, airport.runwayElevationM)
        XCTAssertEqual(json.runwayElevationFt, airport.runwayElevationFt)
        XCTAssertEqual(json.runways.map(\.designator), airport.runways.map(\.designator))
        XCTAssertEqual(json.runways.map(\.lengthM), airport.runways.map(\.lengthM))
        XCTAssertEqual(json.runways.map(\.widthM), airport.runways.map(\.widthM))
        XCTAssertEqual(json.plannedRunway.lengthM, airport.plannedRunway.lengthM)
        XCTAssertEqual(json.plannedRunway.widthM, airport.plannedRunway.widthM)
        XCTAssertNil(json.plannedRunway.designator)
        XCTAssertEqual(airport.plannedRunway.designator, "")
        XCTAssertEqual(json.plannedRunway.plannedOpeningBy, airport.plannedRunwayOpeningBy)
        XCTAssertEqual(json.railStation, airport.railStation)
        XCTAssertEqual(json.railLine, airport.railLine)
        XCTAssertEqual(json.fastestRailToMeitetsuNagoyaMin, airport.fastestRailToMeitetsuNagoyaMin)
        XCTAssertEqual(json.railStationPosition.station, airport.railStation)
        XCTAssertEqual(json.railStationPosition.status == "pending", airport.railStationPositionPending)
        XCTAssertEqual(json.railStationPosition.candidates.map(\.lat), airport.railStationCandidates.map(\.lat))
        XCTAssertEqual(json.railStationPosition.candidates.map(\.lon), airport.railStationCandidates.map(\.lon))
        XCTAssertEqual(json.railStationPosition.differenceM, airport.railStationDifferenceM)
        // The two candidates are some 54 m apart, both about 1 km east of
        // the reference point.
        let candidates = airport.railStationCandidates
        XCTAssertEqual(NagoyaWave1WiringChecker.distanceM(candidates[0], candidates[1]), 54, accuracy: 5)
        for candidate in candidates {
            XCTAssertEqual(NagoyaWave1WiringChecker.distanceM(candidate, airport.referencePoint), 1_000, accuracy: 100)
        }
        // TA24 has no point of its own until the map settles it.
        let ta24 = try XCTUnwrap(Self.specStations.first { $0.code == "TA24" })
        XCTAssertEqual(ta24.hub, "chubu-airport")
        XCTAssertTrue(ta24.note?.contains("54 m") ?? false)
    }

    // MARK: - PLATEAU stations

    func testTheSevenPlateauStationsMatchTheContract() throws {
        let contract = try Self.contract()
        let stations = NagoyaWave1PlateauStation.wave1
        XCTAssertEqual(stations.map(\.id), ["nagoya", "toyohashi", "hamamatsu", "tokyo", "shinagawa", "shin-yokohama", "kanazawa"])
        XCTAssertEqual(contract.plateau_stations.map(\.id), stations.map(\.id))
        for (json, station) in zip(contract.plateau_stations, stations) {
            let id = station.id
            XCTAssertEqual(json.nameJA, station.nameJA, id)
            XCTAssertEqual(json.nameZH, station.nameZH, id)
            XCTAssertEqual(json.nameEN, station.nameEN, id)
            XCTAssertEqual(json.region, station.region.rawValue, id)
            XCTAssertEqual(json.modelOrigin.lat, station.modelOrigin.lat, id)
            XCTAssertEqual(json.modelOrigin.lon, station.modelOrigin.lon, id)
            XCTAssertEqual(json.bboxCentreOffsetM.east, station.bboxCentreOffsetEastM, id)
            XCTAssertEqual(json.bboxCentreOffsetM.north, station.bboxCentreOffsetNorthM, id)
            XCTAssertEqual(json.registration.lat, station.registration.lat, id)
            XCTAssertEqual(json.registration.lon, station.registration.lon, id)
            XCTAssertEqual(json.gsi.lat, station.gsi.lat, id)
            XCTAssertEqual(json.gsi.lon, station.gsi.lon, id)
            XCTAssertEqual(json.bboxM.east, station.bboxEastM, id)
            XCTAssertEqual(json.bboxM.north, station.bboxNorthM, id)
            XCTAssertEqual(json.bboxM.height, station.bboxHeightM, id)
            XCTAssertEqual(json.triangles.near, station.nearTriangles, id)
            XCTAssertEqual(json.triangles.far, station.farTriangles, id)
            XCTAssertEqual(json.plateau.dataset, station.plateauDataset, id)
            XCTAssertEqual(json.plateau.fiscalYear, station.plateauFiscalYear, id)
            XCTAssertEqual(json.levels.map(\.tracks), station.levels.map(\.tracks), id)
            XCTAssertEqual(json.levels.map(\.real), station.levels.map(\.real.rawValue), id)
            XCTAssertEqual(json.levels.map(\.model), station.levels.map(\.model.rawValue), id)
            XCTAssertEqual(json.levels.map(\.modelRailHeightM), station.levels.map(\.modelRailHeightM), id)
            XCTAssertEqual(json.levels.map(\.mismatch), station.levels.map(\.mismatch), id)
            XCTAssertEqual(json.stationLandmark.map(\.railHeightM), station.landmark.map(\.railHeightM), id)
            XCTAssertEqual(json.stationLandmark.map(\.suppressesPlatforms), station.landmark.map(\.suppressesPlatforms), id)
            XCTAssertEqual(json.stationLandmark.map(\.keepsBelowM), station.landmark.map(\.keepsBelowM), id)
            XCTAssertEqual(json.stationLandmark.map(\.when), station.landmark.map(\.when), id)
        }
        // Nagoya's conventional lines: raised in reality, on the ground in
        // the model.
        let nagoya = try XCTUnwrap(stations.first)
        XCTAssertEqual(nagoya.levels.compactMap(\.mismatch).count, 1)
        XCTAssertEqual(nagoya.levels[1].real, .elevated)
        XCTAssertEqual(nagoya.levels[1].model, .ground)
        // Shinagawa: two landmark heights, by how the Tokyo map draws the Keikyu.
        let shinagawa = try XCTUnwrap(stations.first { $0.id == "shinagawa" })
        XCTAssertEqual(shinagawa.landmark.map(\.railHeightM), [7.0, 0.5])
        XCTAssertTrue(shinagawa.landmark.allSatisfy { $0.when != nil })
        XCTAssertEqual(stations.filter { $0.landmark.count > 1 }.map(\.id), ["shinagawa"])
    }

    // MARK: - Pending

    /// Decision 1472's `--pending`, rebuilt from the JSON and the game.
    func testPendingItemsMatchTheContract() throws {
        let contract = try Self.contract()
        var items: [NagoyaWave1PendingItem] = [.init("stations", "lat/lon")]
        let flags = [
            "nagoya_pack_in_game": contract.game.nagoya_pack_in_game, "tokyo_pack_in_game": contract.game.tokyo_pack_in_game,
            "hokuriku_pack_in_game": contract.game.hokuriku_pack_in_game,
        ]
        for station in contract.plateau_stations {
            let scope = "plateau:\(station.id)"
            if flags[station.packFlag] == false { items.append(.init(scope, "map")) }
            items.append(.init(scope, "groundElevationM"))
            for level in station.levels {
                if ["ground", "elevated", "elevatedUpper"].contains(level.model), level.modelRailHeightM == nil {
                    items.append(.init(scope, "levels[\(level.tracks)].modelRailHeightM"))
                }
                if level.mismatch != nil { items.append(.init(scope, "levels[\(level.tracks)]")) }
            }
            if station.plateau.note?.contains("接回時") ?? false { items.append(.init(scope, "plateau.provider")) }
            if station.stationLandmark.count > 1 { items.append(.init(scope, "stationLandmark")) }
        }
        let airport = contract.airport
        if airport.railStationPosition.status == "pending" { items.append(.init("airport:NGO", "railStationPosition")) }
        for runway in airport.runways { items.append(.init("airport:NGO", "runways[\(runway.designator ?? "")].thresholds")) }
        if airport.plannedRunway.designator == nil { items.append(.init("airport:NGO", "plannedRunway.designator")) }
        if airport.verification.contains("AIP"), airport.verification.contains("沒有直接開啟") {
            items.append(.init("airport:NGO", "elevationM/runwayElevationM"))
        }
        if !contract.game.nagoya_pack_in_game {
            if Self.lineIDs.contains(where: { TrackGauge.ofRealLine($0) == nil }) { items.append(.init("game", "TrackGauge.ofRealLine")) }
            items.append(.init("game", "electrification"))
        }
        XCTAssertEqual(NagoyaWave1PendingItem.wave1, items)
        XCTAssertEqual(NagoyaWave1PendingItem.wave1.count, 27)
    }

    func testNoMapIsOpenYet() throws {
        let contract = try Self.contract()
        XCTAssertFalse(NagoyaWave1WiringSpec.mapPackInGame)
        XCTAssertEqual(contract.game.nagoya_pack_in_game, NagoyaWave1WiringSpec.mapPackInGame)
        for (region, open) in contract.game.regionsOpen {
            XCTAssertEqual(RegionID(rawValue: region)?.isOpenForGameplay, open, region)
        }
        let packs = Self.root.appendingPathComponent(contract.game.mapPacksDir)
        for alias in contract.game.packFolderAliases["nagoya_pack_in_game"] ?? [] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: packs.appendingPathComponent(alias).path), alias)
        }
    }

    // MARK: - Checker

    func testTheCheckerFindsNothingInTheSpec() {
        XCTAssertEqual(NagoyaWave1WiringChecker().problems(), [])
    }

    private static func replacing(_ code: String, in lines: [NagoyaWave1Line], _ change: (inout NagoyaWave1Station) -> Void) -> [NagoyaWave1Line] {
        lines.map { line in
            var line = line
            line.stations = line.stations.map { station in
                var station = station
                if station.code == code { change(&station) }
                return station
            }
            return line
        }
    }

    func testMergingMeitetsuNagoyaIntoNagoyaIsCaught() {
        var checker = NagoyaWave1WiringChecker()
        checker.checksAnnouncer = false
        checker.lines = Self.replacing("NH36", in: checker.lines) {
            $0.jaName = "名古屋"
            $0.zhName = "名古屋"
            $0.enName = "Nagoya"
            $0.hiraganaReading = "なごや"
        }
        let problems = checker.problems()
        XCTAssertTrue(problems.contains(.merged("NH36", "nagoya")), "\(problems)")
        XCTAssertTrue(problems.contains(.merged("NH36", "名古屋")), "\(problems)")
        XCTAssertTrue(problems.contains(.countMismatch("voice keys 69")), "\(problems)")
    }

    func testMergingKintetsuNagoyaIntoNagoyaIsCaught() {
        var checker = NagoyaWave1WiringChecker()
        checker.checksAnnouncer = false
        checker.lines = Self.replacing("E01", in: checker.lines) {
            $0.jaName = "名古屋"
            $0.zhName = "名古屋"
            $0.hiraganaReading = "なごや"
        }
        XCTAssertTrue(checker.problems().contains(.merged("E01", "nagoya")))
    }

    func testJoiningKintetsuToTheSubwayIsCaught() {
        for subway in ["nagoyasubway:H", "nagoyasubway:M"] {
            var checker = NagoyaWave1WiringChecker()
            checker.joins = [.init(lineA: "kintetsu:E", lineB: subway, hub: "nagoya")]
            let problems = checker.problems()
            XCTAssertTrue(problems.contains(.tractionMismatch("kintetsu:E", subway)), "\(problems)")
            XCTAssertTrue(problems.contains(.forbiddenJoin("kintetsu:E", subway)), "\(problems)")
        }
    }

    func testOtherJoins() {
        var checker = NagoyaWave1WiringChecker()
        checker.joins = [.init(lineA: "meitetsu:TA", lineB: "kintetsu:E", hub: "nagoya")]
        XCTAssertEqual(checker.problems(), [.tractionMismatch("meitetsu:TA", "kintetsu:E")])
        checker.joins = [.init(lineA: "jrcentral:CA", lineB: "jrcentral:CF", hub: "nagoya")]
        XCTAssertEqual(checker.problems(), [])
        checker.joins = [.init(lineA: "jrcentral:CA", lineB: "meitetsu:NH", hub: "nagoya")]
        XCTAssertEqual(checker.problems(), [.unknownLine("jrcentral:CA|meitetsu:NH")])
    }

    func testAnUnlistedBlindSpotIsCaught() {
        // Were the Aonami Line third-rail 1,435 mm, it and Kintetsu would be
        // a pair the game could not tell apart.
        var checker = NagoyaWave1WiringChecker()
        checker.lines = checker.lines.map { line in
            var line = line
            if line.id == "aonami:AN" { line.traction = .standardDC600ThirdRail }
            return line
        }
        XCTAssertEqual(checker.problems(), [.blindSpotUnlisted("kintetsu:E", "aonami:AN")])
    }

    func testCoordinatesOutsideTheRegionAreCaught() {
        var checker = NagoyaWave1WiringChecker()
        checker.plateau[0].registration = .init(lat: 34.6937, lon: 135.5023)
        let problems = checker.problems()
        XCTAssertTrue(problems.contains(.outsideRegion("nagoya.registration")), "\(problems)")
        XCTAssertTrue(problems.contains(.registrationOff("nagoya")), "\(problems)")

        checker = NagoyaWave1WiringChecker()
        checker.airport.referencePoint = .init(lat: 35.7720, lon: 140.3929)
        checker.airport.railStationCandidates[1] = .init(lat: 34.4, lon: 136.8)
        XCTAssertEqual(checker.problems(), [.outsideRegion("airport:NGO"), .outsideRegion("airport:TA24")])

        // A Tokyo station checked against the Tokyo box, not Nagoya's.
        XCTAssertTrue(NagoyaWave1WiringChecker.inside(NagoyaWave1PlateauStation.wave1[3].registration, .jpTokyo))
        XCTAssertFalse(NagoyaWave1WiringChecker.inside(NagoyaWave1PlateauStation.wave1[3].registration, .jpNagoya))
    }

    func testARegistrationOffTheBoxCentreIsCaught() {
        var checker = NagoyaWave1WiringChecker()
        checker.plateau[3].bboxCentreOffsetEastM = 0
        XCTAssertEqual(checker.problems(), [.registrationOff("tokyo")])
    }

    func testPlateauShapeErrorsAreCaught() {
        var checker = NagoyaWave1WiringChecker()
        checker.plateau[4].bboxNorthM = 700
        checker.plateau[5].farTriangles = 9_000
        checker.plateau[0].landmark[0].railHeightM = nil
        checker.plateau[4].landmark[1].when = nil
        checker.plateau[2].levels[0].modelRailHeightM = 3
        let problems = Set(checker.problems())
        XCTAssertEqual(problems, [
            .boundingBox("shinagawa"), .landmark("shinagawa"), .triangles("shin-yokohama"), .landmark("nagoya"),
            .landmark("hamamatsu|東海道新幹線（相對式 2 面 2 線＋通過線 2）"),
        ])
    }

    func testAirportErrorsAreCaught() {
        var checker = NagoyaWave1WiringChecker()
        checker.airport.runwayElevationM = 3.0
        checker.airport.plannedRunway.designator = "18R/36L"
        checker.airport.runways.append(checker.airport.plannedRunway)
        checker.airport.railStation = "TA23"
        XCTAssertEqual(Set(checker.problems()), [
            .airport("runway below aerodrome"), .airport("plannedRunway.designator"), .airport("runways"), .airport("railStation"),
        ])
    }

    func testRowErrorsAreCaught() {
        var checker = NagoyaWave1WiringChecker()
        checker.checksAnnouncer = false
        checker.lines = Self.replacing("CA47", in: checker.lines) { $0.ttsRisk = .low }
        checker.lines = Self.replacing("AN02", in: checker.lines) { $0.hiraganaReading = "ささしまらいぶ・" }
        checker.lines = Self.replacing("H09", in: checker.lines) { $0.code = "H08" }
        checker.lines = Self.replacing("M07", in: checker.lines) { $0.note = nil }
        let problems = Set(checker.problems())
        XCTAssertTrue(problems.contains(.riskMismatch("jrcentral:CA|CA47")), "\(problems)")
        XCTAssertTrue(problems.contains(.notHiragana("aonami:AN|AN02")), "\(problems)")
        XCTAssertTrue(problems.contains(.kanaMismatch("aonami:AN|AN02")), "\(problems)")
        XCTAssertTrue(problems.contains(.duplicateCode("nagoyasubway:H|H08")), "\(problems)")
        XCTAssertTrue(problems.contains(.renameMissing("M07")), "\(problems)")
        // Its alternate English spelling keeps the row at medium risk.
        XCTAssertFalse(problems.contains(.riskMismatch("nagoyasubway:M|M07")), "\(problems)")
    }

    func testABrokenLoopIsCaught() {
        var checker = NagoyaWave1WiringChecker()
        checker.lines = checker.lines.map { line in
            var line = line
            if line.id == "nagoyasubway:M" { line.topology = .loop(totalStations: 28, closingVia: ["M24", "M25", "M26", "M27"], closesAt: "M01") }
            return line
        }
        XCTAssertEqual(checker.problems(), [.topologyBroken("nagoyasubway:M")])
    }

    func testAHubMemberOutOfStepIsCaught() {
        var checker = NagoyaWave1WiringChecker()
        checker.interchanges[1].members.removeLast()
        XCTAssertEqual(checker.problems(), [.hubMismatch("kanayama")])
    }
}
