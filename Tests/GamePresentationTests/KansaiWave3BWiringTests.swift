import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1381: ``KansaiWave3BWiringSpec``, its contracts
/// (``SakaisujiHankyuThroughContract``, ``NambaComplexInterchangeSpec``) and
/// its checker (``KansaiWave3BStationBoundaryChecker``) against the
/// repository's JSON: decision 1369's contract
/// (`tools/kansai-map/kansai_wave3_spec.json`), the lines on sale
/// (`tools/kansai-map/kansai_lines.json`) and the map pack's stations.
final class KansaiWave3BWiringTests: XCTestCase {
    // MARK: - The repository's JSON

    private struct Contract: Decodable {
        struct Station: Decodable {
            let code, stationKey, canonicalKey, ja, en, kana, risk, status, writtenTextJa: String
            let lat, lon: Double?

            enum CodingKeys: String, CodingKey {
                case code, stationKey, canonicalKey, ja, en, kana, risk, status, lat, lon
                case writtenTextJa = "writtenText_ja"
            }
        }

        struct Line: Decodable {
            let id, wave, zh: String
            let stations: [Station]
        }

        /// `["elevated", 1]`.
        struct Level: Decodable {
            let name: String
            let tier: Int

            init(from decoder: Decoder) throws {
                var values = try decoder.unkeyedContainer()
                name = try values.decode(String.self)
                tier = try values.decode(Int.self)
            }
        }

        struct Game: Decodable {
            let lines: [String: Int]
        }

        let lines: [Line]
        let shared: [String: [String]]
        let separate: [[String]]
        let trackLevels: [String: Level]
        let undeclared: [String]
        let game: Game

        /// Every row, by `<line>|<code>`.
        var rows: [String: Station] {
            var rows: [String: Station] = [:]
            for line in lines {
                for station in line.stations { rows["\(line.id)|\(station.code)"] = station }
            }
            return rows
        }
    }

    private struct LinesTable: Decodable {
        struct Track: Decodable {
            let gaugeMm: Int?
            let electrification: String?
        }

        struct Section: Decodable {
            let system, lineID: String
            let zh: String?
            let track: Track
            /// `[code, the source's name, Japanese, Chinese, English]`.
            let stations: [[String?]]
        }

        struct Line: Decodable {
            let sections: [Section]
        }

        let lines: [Line]
    }

    private struct Pack: Decodable {
        struct Station: Decodable {
            let name: String
            let lat, lon: Double
        }

        struct Line: Decodable {
            let id: String
            let stations: [Station]
        }

        let lines: [Line]
    }

    private struct Coordinate {
        var lat: Double
        var lon: Double
    }

    /// Where the repository says a row's station is: the map pack's
    /// station of that line and name, else the contract's candidate.
    private struct Atlas {
        var rows: [String: Contract.Station]
        var sections: [String: LinesTable.Section]
        var pack: [String: Coordinate]

        func zhName(of row: String) -> String? {
            for line in KansaiWave3BWiringSpec.lines {
                if let station = line.stations.first(where: { line.row($0) == row }) { return station.zhKey }
            }
            if let station = rows[row] { return station.stationKey }
            let code = KansaiWave3BKey.name(of: row)
            guard let station = sections[KansaiWave3BKey.line(of: row)]?.stations.first(where: { $0.count == 5 && $0[0] == code }) else {
                return nil
            }
            return station[3]
        }

        func coordinate(of row: String) -> Coordinate? {
            guard let zh = zhName(of: row) else { return nil }
            if let found = pack["\(KansaiWave3BKey.line(of: row))|\(zh)"] { return found }
            if let station = rows[row], let lat = station.lat, let lon = station.lon { return Coordinate(lat: lat, lon: lon) }
            return nil
        }
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func decode<T: Decodable>(_ type: T.Type, _ path: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: root.appendingPathComponent(path)))
    }

    private static func contract() throws -> Contract {
        try decode(Contract.self, "tools/kansai-map/kansai_wave3_spec.json")
    }

    /// The lines on sale, by `<system>:<id>`.
    private static func sections() throws -> [String: LinesTable.Section] {
        let table = try decode(LinesTable.self, "tools/kansai-map/kansai_lines.json")
        var sections: [String: LinesTable.Section] = [:]
        for line in table.lines {
            for section in line.sections { sections["\(section.system):\(section.lineID)"] = section }
        }
        return sections
    }

    /// The map pack's stations, by `<line>|<Chinese name>`.
    private static func packCoordinates() throws -> [String: Coordinate] {
        var coordinates: [String: Coordinate] = [:]
        for system in ["hanshin", "kintetsu", "osakametro", "hankyu", "jrwest"] {
            let pack = try decode(Pack.self, "RailwayGameApp/Resources/MapPacks/kansai/\(system).json")
            for line in pack.lines {
                for station in line.stations {
                    coordinates["\(system):\(line.id)|\(station.name)"] = Coordinate(lat: station.lat, lon: station.lon)
                }
            }
        }
        return coordinates
    }

    private static func atlas() throws -> Atlas {
        try Atlas(rows: contract().rows, sections: sections(), pack: packCoordinates())
    }

    private static func metres(_ a: Coordinate, _ b: Coordinate) -> Double {
        let lat1 = a.lat * .pi / 180, lon1 = a.lon * .pi / 180
        let lat2 = b.lat * .pi / 180, lon2 = b.lon * .pi / 180
        let h = pow(sin((lat2 - lat1) / 2), 2) + cos(lat1) * cos(lat2) * pow(sin((lon2 - lon1) / 2), 2)
        return 2 * 6_371_008.8 * asin(sqrt(h))
    }

    private static let lineIDs = ["osakametro:C", "osakametro:Y", "osakametro:K", "osakametro:S", "kintetsu:A", "hanshin:HS", "hanshin:HSN"]

    private func boundaryIndex(_ name: String, in checker: KansaiWave3BStationBoundaryChecker) throws -> Int {
        try XCTUnwrap(checker.boundaries.firstIndex { $0.name == name }, name)
    }

    // MARK: - Rows

    func testTheContractsLinesMatchRowByRow() throws {
        let contract = try Self.contract()
        var compared: [String] = []
        for line in KansaiWave3BWiringSpec.lines {
            guard case .contract(let block) = line.source else { continue }
            let json = try XCTUnwrap(contract.lines.first { $0.id == line.id }, line.id)
            compared.append(line.id)
            XCTAssertEqual(json.wave, block, line.id)
            XCTAssertEqual(json.zh, line.zhName, line.id)
            XCTAssertEqual(json.stations.count, line.stations.count, line.id)
            for (row, station) in zip(json.stations, line.stations) {
                let at = line.row(station)
                XCTAssertEqual(row.code, station.code, at)
                XCTAssertEqual(row.stationKey, station.zhKey, at)
                XCTAssertEqual(row.ja, station.jaName, at)
                XCTAssertEqual(row.en, station.enName, at)
                XCTAssertEqual(row.kana, station.hiraganaReading, at)
                XCTAssertEqual(row.risk, station.ttsRisk.rawValue, at)
                XCTAssertEqual(row.canonicalKey, station.canonicalStationKey, at)
                XCTAssertEqual(row.status, station.status.rawValue, at)
                XCTAssertEqual(row.writtenTextJa, station.writtenTextJa, at)
            }
        }
        XCTAssertEqual(compared, ["osakametro:C", "osakametro:Y"])
        XCTAssertEqual(KansaiWave3BWiringSpec.chuo.source, .contract(block: "3B"))
        XCTAssertEqual(KansaiWave3BWiringSpec.yotsubashi.source, .contract(block: "3C"))
    }

    /// A line says it is the contract's exactly when the contract has it:
    /// the day the contract takes the Sakaisuji or Sennichimae Line, this
    /// fails until their rows are held to it like the other two.
    func testOnlyTheContractsLinesClaimTheContract() throws {
        let contract = try Self.contract()
        let ids = Set(contract.lines.map(\.id))
        for line in KansaiWave3BWiringSpec.lines {
            var claims = false
            if case .contract = line.source { claims = true }
            XCTAssertEqual(ids.contains(line.id), claims, "\(line.id): its source and the contract disagree")
        }
        XCTAssertEqual(KansaiWave3BWiringSpec.lines.map(\.id), Self.lineIDs)
        XCTAssertEqual(KansaiWave3BWiringSpec.lines.filter { $0.source == .writtenHere }.map(\.id), ["osakametro:K", "osakametro:S"])
        // The contract's own 3B block: the Chuo Line is this batch's, the
        // three JR lines are not.
        XCTAssertEqual(contract.lines.filter { $0.wave == "3B" }.map(\.id), ["osakametro:C", "jrwest:H", "jrwest:HZ", "jrwest:G"])
        XCTAssertEqual(contract.lines.filter { $0.wave == "3C" }.map(\.id), ["osakametro:Y"])
    }

    /// A station name the contract has on any line reads the same here.
    func testNamesTheContractAlsoHasAgree() throws {
        let contract = try Self.contract()
        var labels: [String: Contract.Station] = [:]
        for line in contract.lines {
            for row in line.stations where labels[row.stationKey] == nil { labels[row.stationKey] = row }
        }
        var compared = 0
        for line in KansaiWave3BWiringSpec.lines {
            for station in line.stations {
                guard let row = labels[station.zhKey] else { continue }
                compared += 1
                let at = line.row(station)
                XCTAssertEqual(row.ja, station.jaName, at)
                XCTAssertEqual(row.kana, station.hiraganaReading, at)
                XCTAssertEqual(row.risk, station.ttsRisk.rawValue, at)
                XCTAssertEqual(row.writtenTextJa, station.writtenTextJa, at)
                // Operators spell a shared name's English their own way.
                if line.system == "osakametro" { XCTAssertEqual(row.en, station.enName, at) }
            }
        }
        XCTAssertEqual(compared, 40)
        // The lines written here take these from the contract's lines.
        for name in ["天神橋筋六丁目", "南森町", "堺筋本町", "動物園前", "阿波座", "難波", "谷町九丁目"] {
            XCTAssertNotNil(labels[name], name)
        }
    }

    func testLinesOnSaleMatchTheLinesTable() throws {
        let sections = try Self.sections()
        let game = try Self.contract().game.lines
        let onSale = KansaiWave3BWiringSpec.lines.filter { $0.source == .onSale }
        XCTAssertEqual(onSale.map(\.id), ["kintetsu:A", "hanshin:HS", "hanshin:HSN"])
        for line in onSale {
            let section = try XCTUnwrap(sections[line.id], line.id)
            XCTAssertEqual(section.zh, line.zhName, line.id)
            XCTAssertEqual(section.stations.count, line.stations.count, line.id)
            XCTAssertEqual(game[line.id], line.stations.count, line.id)
            for (row, station) in zip(section.stations, line.stations) {
                let at = line.row(station)
                XCTAssertEqual(row.count, 5, at)
                guard row.count == 5 else { continue }
                XCTAssertEqual(row[0], station.code, at)
                XCTAssertEqual(row[2], station.jaName, at)
                XCTAssertEqual(row[3], station.zhKey, at)
                XCTAssertEqual(row[4], station.enName, at)
                XCTAssertEqual(station.status, .existing, at)
            }
        }
    }

    func testTractionMatchesTheLinesTable() throws {
        let sections = try Self.sections()
        var compared: [String] = []
        for (id, traction) in KansaiWave3BTraction.byLine.sorted(by: { $0.key < $1.key }) {
            guard let track = sections[id]?.track else { continue }
            compared.append(id)
            XCTAssertEqual(track.gaugeMm, traction.gaugeMillimetres, id)
            XCTAssertEqual(track.electrification, traction.electrification, id)
        }
        XCTAssertEqual(compared, ["hankyu:HK", "hanshin:HS", "hanshin:HSN", "kintetsu:A", "osakametro:M"])
        for line in KansaiWave3BWiringSpec.lines {
            XCTAssertEqual(KansaiWave3BTraction.byLine[line.id], line.traction, line.id)
        }
        XCTAssertEqual(KansaiWave3BTraction.overhead1500.electrification, "DC 1500 V overhead")
        XCTAssertEqual(KansaiWave3BTraction.thirdRail750.electrification, "DC 750 V third rail")
    }

    func testCounts() {
        let lines = KansaiWave3BWiringSpec.lines
        XCTAssertEqual(lines.map(\.stations.count), [15, 11, 10, 14, 24, 33, 11])
        // Six routes: Hanshin's is two line ids.
        let byID = Dictionary(uniqueKeysWithValues: lines.map { ($0.id, $0.stations.count) })
        XCTAssertEqual(KansaiWave3BWiringSpec.routes.count, 6)
        XCTAssertEqual(KansaiWave3BWiringSpec.routes.map { $0.reduce(0) { $0 + (byID[$1] ?? 0) } }, [15, 11, 10, 14, 24, 44])
        XCTAssertEqual(KansaiWave3BWiringSpec.routes.flatMap { $0 }, Self.lineIDs)
        let rows = lines.flatMap(\.stations)
        XCTAssertEqual(rows.count, 118)
        XCTAssertEqual(rows.count, KansaiWave3BWiringSpec.expectedRows)
        XCTAssertEqual(rows.filter { $0.status == .new }.count, 38)
        XCTAssertEqual(rows.filter { $0.status == .new }.count, KansaiWave3BWiringSpec.expectedNewStations)
        XCTAssertEqual(rows.filter { $0.status == .existing }.count, 74)
        XCTAssertEqual(rows.filter { $0.status == .shared }.count, 6)
        XCTAssertEqual(lines.map { $0.stations.filter { $0.status == .new }.count }, [14, 8, 6, 10, 0, 0, 0])
        XCTAssertEqual(Set(rows.filter { $0.status == .new }.map(\.canonicalStationKey)).count, 38)
        XCTAssertEqual(KansaiWave3BWiringSpec.expectedFirstBuilt, 41)
        // The ends of each line.
        XCTAssertEqual(lines.compactMap(\.stations.first?.zhKey), ["夢洲", "西梅田", "天神橋筋六丁目", "野田阪神", "大阪難波", "大阪梅田", "尼崎"])
        XCTAssertEqual(lines.compactMap(\.stations.last?.zhKey), ["長田", "住之江公園", "天下茶屋", "南巽", "近鐵奈良", "元町", "大阪難波"])
    }

    func testTheCheckerFindsNothingInTheSpec() {
        XCTAssertEqual(KansaiWave3BStationBoundaryChecker().problems(), [])
    }

    func testTheCheckerCatchesBrokenRows() {
        var checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[2].stations[9].hiraganaReading = ""
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.emptyField("osakametro:K|K20")))
        XCTAssertTrue(problems.contains(.notHiragana("osakametro:K|K20")))

        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[0].stations[0].hiraganaReading = "ユメシマ"
        XCTAssertTrue(checker.problems().contains(.notHiragana("osakametro:C|C09")))

        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[3].stations.append(checker.lines[3].stations[0])
        XCTAssertTrue(checker.problems().contains(.duplicateCode("osakametro:S|S11")))

        // A line on sale builds nothing.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[4].stations[0].status = .new
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.countMismatch("kintetsu:A|A01")))
        XCTAssertTrue(problems.contains(.countMismatch("new 39")))

        // One name, two readings.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[3].stations[8].hiraganaReading = "かくきょう"
        XCTAssertTrue(checker.problems().contains(.readingConflict("鶴橋")))

        // A line on another line's power.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[3].traction = .overhead1500
        XCTAssertTrue(checker.problems().contains(.tractionMismatch("osakametro:S")))
    }

    // MARK: - Joins

    func testJoinsMatchTheContract() throws {
        let contract = try Self.contract()
        let rows = contract.rows
        let contractLines = Set(contract.lines.map(\.id))
        let batch = Set(Self.lineIDs)
        for join in KansaiWave3BJoin.wave3B {
            let known = join.members.filter { contractLines.contains(KansaiWave3BKey.line(of: $0)) }
            if join.inContract {
                XCTAssertEqual(contract.shared[join.canonicalStationKey], known, join.canonicalStationKey)
            } else {
                XCTAssertNil(contract.shared[join.canonicalStationKey], join.canonicalStationKey)
            }
            for member in join.members {
                guard let row = rows[member] else {
                    XCTAssertTrue(batch.contains(KansaiWave3BKey.line(of: member)), member)
                    continue
                }
                XCTAssertEqual(row.canonicalKey, join.canonicalStationKey, member)
                guard !batch.contains(KansaiWave3BKey.line(of: member)) else { continue }
                // The other lines' rows are what the join's kind says.
                switch join.kind {
                case .existingLine: XCTAssertEqual(row.status, "existing", member)
                case .otherWave: XCTAssertEqual(row.status, "new", member)
                case .countedHere: XCTAssertEqual(row.status, "shared", member)
                case .withinBatch: XCTFail("\(member) is not a row of the batch")
                }
            }
        }
        let touching = contract.shared.filter { _, members in
            members.contains { ["osakametro:C", "osakametro:Y"].contains(KansaiWave3BKey.line(of: $0)) }
        }
        XCTAssertEqual(Set(touching.keys), Set(KansaiWave3BJoin.wave3B.filter(\.inContract).map(\.canonicalStationKey)))
    }

    func testSharedStations() throws {
        let joins = Dictionary(uniqueKeysWithValues: KansaiWave3BJoin.wave3B.map { ($0.canonicalStationKey, $0) })
        // Hommachi: three lines, the Midosuji Line's station.
        XCTAssertEqual(joins["osakametro|本町"]?.members, ["osakametro:M|M18", "osakametro:C|C16", "osakametro:Y|Y13"])
        XCTAssertEqual(joins["osakametro|本町"]?.kind, .existingLine)
        // Namba: the Sennichimae Line joins the contract's two.
        XCTAssertEqual(joins["osakametro|難波"]?.members, ["osakametro:M|M20", "osakametro:Y|Y15", "osakametro:S|S16"])
        // Tanimachi 4-chome: the Chuo Line's C18 builds and counts it.
        XCTAssertEqual(joins["osakametro|谷町四丁目"]?.kind, .countedHere)
        XCTAssertEqual(KansaiWave3BWiringSpec.chuo.stations[9].status, .new)
        // Nippombashi: the Sakaisuji Line builds it, the Sennichimae Line reuses it.
        XCTAssertEqual(joins["osakametro|日本橋"]?.kind, .withinBatch)
        XCTAssertEqual(KansaiWave3BWiringSpec.sakaisuji.stations[6].status, .new)
        XCTAssertEqual(KansaiWave3BWiringSpec.sennichimae.stations[6].status, .shared)
        // Hanshin's two lines share Amagasaki and Daimotsu.
        XCTAssertEqual(joins["hanshin|尼崎"]?.members, ["hanshin:HS|HS09", "hanshin:HSN|HS09"])
        XCTAssertEqual(joins["hanshin|大物"]?.members, ["hanshin:HS|HS08", "hanshin:HSN|HS08"])
        // No join crosses operators.
        for join in KansaiWave3BJoin.wave3B {
            let body = KansaiWave3BKey.bodyOperator(of: join.canonicalStationKey)
            XCTAssertTrue(join.members.allSatisfy { KansaiWave3BKey.system(of: $0) == body }, join.canonicalStationKey)
        }

        // A row that builds nothing and no join names.
        var checker = KansaiWave3BStationBoundaryChecker()
        checker.joins.removeAll { $0.canonicalStationKey == "osakametro|阿波座" }
        let problems = checker.problems()
        XCTAssertTrue(problems.contains(.unjoinedRow("osakametro:S|S13")))
        XCTAssertTrue(problems.contains(.joinBroken("osakametro|阿波座")))
    }

    // MARK: - Levels

    func testLevelsMatchTheContractAndTheGame() throws {
        let contract = try Self.contract()
        let named: [String: RealTrackLevel] = ["underground": .underground, "ground": .ground, "elevated": .elevated]
        var planned: [String: KansaiWave3BLevel] = [:]
        for (key, value) in contract.trackLevels {
            planned[key] = KansaiWave3BLevel(try XCTUnwrap(named[value.name], key), value.tier)
        }
        let batch = Set(Self.lineIDs)
        let own = planned.filter { key, _ in ["osakametro:C", "osakametro:Y"].contains(KansaiWave3BKey.line(of: key)) }
        XCTAssertEqual(own, KansaiWave3BTrackLevels.contracted)
        for (key, level) in KansaiWave3BTrackLevels.neighbours {
            XCTAssertEqual(planned[key], level, key)
            XCTAssertFalse(batch.contains(KansaiWave3BKey.line(of: key)), key)
        }
        // What is written here is nothing the contract plans or leaves out.
        for key in KansaiWave3BTrackLevels.proposed.keys {
            XCTAssertNil(planned[key], key)
            XCTAssertFalse(contract.undeclared.contains(key), key)
        }
        let declared = KansaiWave3BTrackLevels.declared
        XCTAssertEqual(declared.count, 27)
        XCTAssertEqual(
            declared.count,
            KansaiWave3BTrackLevels.contracted.count + KansaiWave3BTrackLevels.neighbours.count + KansaiWave3BTrackLevels.proposed.count
        )

        // Left out: the contract's own, and the crossings not yet measured.
        XCTAssertTrue(Set(KansaiWave3BTrackLevels.undeclared).isSubset(of: contract.undeclared))
        let ours = contract.undeclared.filter { ["osakametro:C", "osakametro:Y"].contains(KansaiWave3BKey.line(of: $0)) }
        XCTAssertTrue(Set(ours).isSubset(of: KansaiWave3BTrackLevels.undeclared))
        for key in KansaiWave3BTrackLevels.undeclared + KansaiWave3BTrackLevels.surveyFirst {
            XCTAssertNil(declared[key], key)
            XCTAssertNil(RealTrackLevel.declared[key], key)
        }

        // The lines they meet keep what the game declares today.
        XCTAssertEqual(KansaiWave3BTrackLevels.existing["osakametro:M|難波"], KansaiWave3BLevel(.underground, 0))
        XCTAssertEqual(KansaiWave3BTrackLevels.existing["hanshin:HSN|大阪難波"], KansaiWave3BLevel(.underground, 0))
        XCTAssertEqual(KansaiWave3BTrackLevels.existing["kintetsu:A|鶴橋"], KansaiWave3BLevel(.elevated, 0))
        XCTAssertEqual(KansaiWave3BTrackLevels.existing["jrwest:O|鶴橋"], KansaiWave3BLevel(.elevated, 1))
        // Once wired, the batch's declarations are these.
        for (key, level) in declared {
            if let have = RealTrackLevel.declared[key] {
                XCTAssertEqual(KansaiWave3BLevel(have.level, have.tier), level, key)
            }
        }
    }

    func testTsuruhashiAndKujoStandOnStoreysOfTheirOwn() {
        let levels = KansaiWave3BTrackLevels.declared.merging(KansaiWave3BTrackLevels.existing) { own, _ in own }
        // Tsuruhashi: the Sennichimae Line under the ground, Kintetsu on
        // its viaduct, the Loop Line over it.
        XCTAssertEqual(
            ["osakametro:S|鶴橋", "kintetsu:A|鶴橋", "jrwest:O|鶴橋"].map { levels[$0] },
            [KansaiWave3BLevel(.underground, 0), KansaiWave3BLevel(.elevated, 0), KansaiWave3BLevel(.elevated, 1)]
        )
        // Kujo: Hanshin's tunnel under the Chuo Line's viaduct.
        XCTAssertEqual(levels["hanshin:HSN|九條"], KansaiWave3BLevel(.underground, 0))
        XCTAssertEqual(levels["osakametro:C|九條"], KansaiWave3BLevel(.elevated, 0))
        let orders = KansaiWave3BLevelOrder.wave3B
        XCTAssertEqual(orders.filter { $0.station == "鶴橋" }.map(\.lower), ["osakametro:S|鶴橋", "kintetsu:A|鶴橋"])
        XCTAssertEqual(orders.filter { $0.station == "九條" }.map(\.upper), ["osakametro:C|九條"])
        for order in orders {
            XCTAssertEqual(KansaiWave3BKey.name(of: order.lower), order.station)
            XCTAssertEqual(KansaiWave3BKey.name(of: order.upper), order.station)
        }

        // The Sennichimae Line laid on a viaduct at Tsuruhashi.
        var checker = KansaiWave3BStationBoundaryChecker()
        checker.levels["osakametro:S|鶴橋"] = KansaiWave3BLevel(.elevated, 0)
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.wrongOrder("鶴橋")))
        XCTAssertTrue(problems.contains(.unsafeBoundary("千日前線鶴橋≠近鐵鶴橋")))

        // Both of Kujo's on viaducts.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.levels["hanshin:HSN|九條"] = KansaiWave3BLevel(.elevated, 0)
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.wrongOrder("九條")))
        XCTAssertTrue(problems.contains(.unsafeBoundary("中央線九條≠阪神九條")))

        // Hanshin's Kujo not declared.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.levels["hanshin:HSN|九條"] = nil
        XCTAssertTrue(checker.problems().contains(.missingLevel("hanshin:HSN|九條")))
    }

    func testTheCheckerCatchesLevelMistakes() {
        var checker = KansaiWave3BStationBoundaryChecker()
        checker.existingLevels["osakametro:Y|難波"] = KansaiWave3BLevel(.underground, 1)
        XCTAssertTrue(checker.problems().contains(.levelConflict("osakametro:Y|難波")))

        checker = KansaiWave3BStationBoundaryChecker()
        checker.levels["osakametro:C|堺筋本町"] = KansaiWave3BLevel(.underground, 0)
        XCTAssertTrue(checker.problems().contains(.mustStayUndeclared("osakametro:C|堺筋本町")))

        checker = KansaiWave3BStationBoundaryChecker()
        checker.levels["osakametro:K|堺筋本町"] = KansaiWave3BLevel(.underground, 1)
        XCTAssertTrue(checker.problems().contains(.mustStayUndeclared("osakametro:K|堺筋本町")))

        checker = KansaiWave3BStationBoundaryChecker()
        checker.levels["osakametro:S|梅田"] = KansaiWave3BLevel(.underground, 0)
        XCTAssertTrue(checker.problems().contains(.unknownStation("osakametro:S|梅田")))
    }

    // MARK: - Sakaisuji Line onto Hankyu

    func testSakaisujiRunsThroughOntoHankyuAndNoThirdRailLineDoes() {
        let through = SakaisujiHankyuThroughContract.standard
        XCTAssertEqual(through.required, KansaiWave3BTraction(gaugeMillimetres: 1435, volts: 1500, collection: .overheadWire))
        XCTAssertEqual(through.traction["osakametro:K"], through.required)
        XCTAssertEqual(through.traction["hankyu:HK"], through.required)
        XCTAssertEqual(through.refusals(running: "osakametro:K", onto: "hankyu:HK"), [])
        XCTAssertTrue(through.mayRunThrough("osakametro:K", onto: "hankyu:HK"))
        XCTAssertTrue(through.mayRunThrough("hankyu:HK", onto: "osakametro:K"))

        // A 750 V third rail: neither onto Hankyu nor onto the Sakaisuji Line.
        for line in ["osakametro:M", "osakametro:C", "osakametro:Y", "osakametro:S", "osakametro:T"] {
            XCTAssertEqual(
                through.refusals(running: line, onto: "hankyu:HK"),
                [.voltage(have: 750, need: 1500), .collection(have: .thirdRail, need: .overheadWire)], line
            )
            XCTAssertFalse(through.mayRunThrough(line, onto: "osakametro:K"), line)
            XCTAssertFalse(through.mayRunThrough("osakametro:K", onto: line), line)
            XCTAssertFalse(through.mayRunThrough("hankyu:HK", onto: line), line)
        }

        // The same gauge and power, and no track between them.
        XCTAssertEqual(through.refusals(running: "hanshin:HSN", onto: "hankyu:HK"), [.noConnection("hanshin:HSN", "hankyu:HK")])
        XCTAssertEqual(through.refusals(running: "osakametro:K", onto: "kintetsu:A"), [.noConnection("osakametro:K", "kintetsu:A")])
        XCTAssertEqual(through.refusals(running: "osakametro:K", onto: "nankai:NK"), [.unknownLine("nankai:NK")])

        // Another gauge.
        var narrow = through
        narrow.traction["jrwest:A"] = KansaiWave3BTraction(gaugeMillimetres: 1067, volts: 1500, collection: .overheadWire)
        XCTAssertEqual(narrow.refusals(running: "jrwest:A", onto: "hankyu:HK"), [.gauge(have: 1067, need: 1435)])
    }

    func testTheThroughRoutesAndWhoseTrackTheyRunOn() throws {
        let through = SakaisujiHankyuThroughContract.standard
        XCTAssertEqual(through.boundaryStation, "osakametro|天神橋筋六丁目")
        XCTAssertEqual(KansaiWave3BWiringSpec.sakaisuji.stations.first?.canonicalStationKey, through.boundaryStation)
        XCTAssertEqual(through.mergeStation, "hankyu|淡路")
        XCTAssertEqual(through.routes.map(\.destination), ["高槻市", "北千里"])
        for route in through.routes {
            let path = through.path(toward: route.destination)
            XCTAssertEqual(path.count, 3, route.destination)
            // Osaka Metro's track as far as the boundary, Hankyu's beyond.
            XCTAssertEqual(path.map(\.trackOwner), ["osakametro", "hankyu", "hankyu"], route.destination)
            XCTAssertEqual(path.map(\.from), ["天下茶屋", "天神橋筋六丁目", "淡路"], route.destination)
            XCTAssertEqual(path.last?.to, route.destination)
            // The Senri Line is not on the map: nothing can be laid yet.
            XCTAssertFalse(through.canBeLaid(toward: route.destination), route.destination)
            XCTAssertEqual(through.missingLegs(toward: route.destination).first?.zhName, "阪急千里線（天神橋筋六丁目—淡路）")
        }
        XCTAssertEqual(through.missingLegs(toward: "高槻市").count, 1)
        XCTAssertEqual(through.missingLegs(toward: "北千里").count, 2)
        XCTAssertTrue(through.path(toward: "京都河原町").isEmpty)
        XCTAssertFalse(through.canBeLaid(toward: "京都河原町"))

        // On the Sakaisuji Line's own track: its ten stations, northward.
        XCTAssertEqual(through.legs[0].calls, Array(KansaiWave3BWiringSpec.sakaisuji.stations.map(\.canonicalStationKey).reversed()))
        // On the Kyoto Main Line's track: Hankyu's own stations, Awaji to
        // Takatsuki-shi, as the contract and the lines table have them.
        let contract = try Self.contract()
        let kyoto = try XCTUnwrap(contract.lines.first { $0.id == "hankyu:HK" })
        let codes = kyoto.stations.map(\.code)
        let from = try XCTUnwrap(codes.firstIndex(of: "HK-63"))
        let to = try XCTUnwrap(codes.firstIndex(of: "HK-72"))
        XCTAssertEqual(through.legs[2].hostLine, "hankyu:HK")
        XCTAssertEqual(through.legs[2].calls, kyoto.stations[from...to].map(\.canonicalKey))
        let section = try XCTUnwrap(try Self.sections()["hankyu:HK"])
        let onSale = Set(section.stations.compactMap { $0.count == 5 ? $0[3] : nil })
        for call in through.legs[2].calls {
            XCTAssertTrue(onSale.contains(KansaiWave3BKey.name(of: call)), call)
        }

        // Awaji is Hankyu's station and nobody declares its level.
        XCTAssertTrue(contract.undeclared.contains("hankyu:HK|淡路"))
        XCTAssertTrue(KansaiWave3BTrackLevels.undeclared.contains("hankyu:HK|淡路"))
        XCTAssertNil(RealTrackLevel.declared["hankyu:HK|淡路"])
        // No station is built twice.
        let forbidden = through.forbiddenStationBodies
        XCTAssertEqual(Array(forbidden.prefix(2)), ["hankyu|天神橋筋六丁目", "osakametro|淡路"])
        XCTAssertEqual(forbidden.count, 11)
        let bodies = Set(KansaiWave3BWiringSpec.lines.flatMap(\.stations).map(\.canonicalStationKey))
        XCTAssertTrue(bodies.isDisjoint(with: forbidden))
        // Tenjimbashisuji 6-chome is one station with the Tanimachi Line's.
        XCTAssertEqual(
            KansaiWave3BJoin.wave3B.first { $0.canonicalStationKey == through.boundaryStation }?.members,
            ["osakametro:T|T18", "osakametro:K|K11"]
        )
    }

    func testTheCheckerCatchesABrokenThroughContract() {
        // The Sakaisuji Line said to run on a third rail.
        var checker = KansaiWave3BStationBoundaryChecker()
        checker.through.traction["osakametro:K"] = .thirdRail750
        let problems = checker.problems()
        XCTAssertTrue(problems.contains(.throughBroken("osakametro:K+hankyu:HK")))
        XCTAssertTrue(problems.contains(.tractionMismatch("osakametro:K")))

        // A second Awaji, Osaka Metro's.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[2].stations[1].canonicalStationKey = "osakametro|淡路"
        XCTAssertTrue(checker.problems().contains(.duplicateStation("osakametro|淡路")))

        // Hankyu's own Tenjimbashisuji 6-chome.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.joins.append(.init(canonicalStationKey: "hankyu|天神橋筋六丁目", members: ["osakametro:K|K11"], kind: .otherWave, inContract: false))
        XCTAssertTrue(checker.problems().contains(.duplicateStation("hankyu|天神橋筋六丁目")))

        // Awaji given a level.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.levels["hankyu:HK|淡路"] = KansaiWave3BLevel(.ground, 0)
        XCTAssertTrue(checker.problems().contains(.mustStayUndeclared("hankyu:HK|淡路")))

        // A through train calling at a station of Osaka Metro's on Hankyu's track.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.through.legs[2].calls[1] = "osakametro|上新庄"
        XCTAssertTrue(checker.problems().contains(.duplicateStation("osakametro|上新庄")))

        // A route that skips the Senri Line.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.through.routes[0].legs = [0, 2]
        XCTAssertTrue(checker.problems().contains(.throughBroken("高槻市")))

        // The boundary no longer the Sakaisuji Line's first station.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.through.boundaryStation = "osakametro|扇町"
        XCTAssertTrue(checker.problems().contains(.throughBroken("osakametro|扇町")))
    }

    // MARK: - Namba

    func testNambasStationsStayApart() throws {
        let namba = NambaComplexInterchangeSpec.namba
        XCTAssertEqual(namba.stationBodies, ["osakametro|難波", "hanshin|大阪難波", "kintetsu|大阪難波", "jrwest|JR難波", "nankai|難波"])

        // Osaka Metro's three lines are one station: the Sennichimae Line
        // crosses under the two that run north and south.
        let metro = namba.members.filter { $0.stationBody == "osakametro|難波" }
        XCTAssertEqual(metro.map(\.line), ["osakametro:M", "osakametro:Y", "osakametro:S"])
        XCTAssertTrue(metro.allSatisfy { $0.level == .underground })
        XCTAssertEqual(metro.map(\.tier), [0, 0, -1])
        XCTAssertEqual(metro.map(\.axis), [.northSouth, .northSouth, .eastWest])
        XCTAssertEqual(namba.relation(between: "osakametro|難波", and: "osakametro|難波"), .sameStation)

        // Osaka-Namba is one set of platforms under Hanshin's and
        // Kintetsu's names: the map pack has one coordinate for both.
        XCTAssertEqual(namba.relation(between: "hanshin|大阪難波", and: "kintetsu|大阪難波"), .coBuiltThrough)
        XCTAssertEqual(namba.relation(between: "kintetsu|大阪難波", and: "hanshin|大阪難波"), .coBuiltThrough)
        XCTAssertTrue(namba.mayShareAStation("hanshin|大阪難波", "kintetsu|大阪難波"))
        XCTAssertTrue(SakaisujiHankyuThroughContract.standard.traction["hanshin:HSN"] == KansaiWave3BTraction.byLine["kintetsu:A"])

        // Every other pair is two stations a walk apart.
        let bodies = namba.stationBodies
        let coBuilt: Set<String> = ["hanshin|大阪難波", "kintetsu|大阪難波"]
        var walks = 0
        for (index, a) in bodies.enumerated() {
            for b in bodies.dropFirst(index + 1) where Set([a, b]) != coBuilt {
                walks += 1
                XCTAssertEqual(namba.relation(between: a, and: b), .transfer, "\(a) \(b)")
                XCTAssertFalse(namba.mayShareAStation(a, b), "\(a) \(b)")
                XCTAssertFalse(namba.mayShareAStation(b, a), "\(a) \(b)")
            }
        }
        XCTAssertEqual(walks, 9)
        XCTAssertEqual(namba.links.count, 10)
        // A station that is not Namba's.
        XCTAssertNil(namba.relation(between: "osakametro|難波", and: "osakametro|梅田"))
        XCTAssertFalse(namba.mayShareAStation("osakametro|難波", "osakametro|梅田"))

        // JR-Namba is under the ground off the map; Nankai's Namba is on
        // sale on its viaduct, its level kept here until declared in the game.
        let offMap = namba.members.filter { $0.standing == .notOnMap }
        XCTAssertEqual(offMap.map(\.stationBody), ["jrwest|JR難波"])
        XCTAssertEqual(offMap.map(\.level), [.underground])
        let onSale = try Self.sections()
        for member in offMap {
            XCTAssertNil(onSale[member.line], member.line)
            XCTAssertNil(RealTrackLevel.declared[member.levelKey], member.levelKey)
        }
        XCTAssertNotNil(onSale["nankai:NK"], "nankai:NK")
        XCTAssertNil(RealTrackLevel.declared["nankai:NK|難波"], "nankai:NK|難波")

        // Distances are the map pack's.
        let pack = try Self.packCoordinates()
        let midosuji = try XCTUnwrap(pack["osakametro:M|難波"])
        let hanshin = try XCTUnwrap(pack["hanshin:HSN|大阪難波"])
        let kintetsu = try XCTUnwrap(pack["kintetsu:A|大阪難波"])
        XCTAssertEqual(Self.metres(hanshin, kintetsu), 0, accuracy: 1)
        XCTAssertEqual(Self.metres(midosuji, hanshin), 255, accuracy: 2)
        let osakaNamba: Set<String> = ["hanshin|大阪難波", "kintetsu|大阪難波"]
        for link in namba.links {
            let pair: Set<String> = [link.a, link.b]
            if pair == osakaNamba {
                XCTAssertEqual(link.candidateMetres, 0)
            } else if pair.contains("osakametro|難波"), !pair.isDisjoint(with: osakaNamba) {
                XCTAssertEqual(link.candidateMetres, 255, "\(link.a) \(link.b)")
            } else {
                XCTAssertNil(link.candidateMetres, "\(link.a) \(link.b)")
            }
        }

        XCTAssertEqual(
            namba.problems(
                lines: KansaiWave3BWiringSpec.lines, levels: KansaiWave3BTrackLevels.declared, existingLevels: KansaiWave3BTrackLevels.existing
            ),
            []
        )
    }

    func testTheCheckerCatchesNambaMerges() throws {
        // The Sennichimae Line's Namba made Osaka-Namba.
        var checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[3].stations[5].canonicalStationKey = "hanshin|大阪難波"
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|難波", "hanshin|大阪難波")))

        // Hanshin's Osaka-Namba made Osaka Metro's Namba.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[6].stations[10].canonicalStationKey = "osakametro|難波"
        XCTAssertTrue(checker.problems().contains(.merged("hanshin|大阪難波", "osakametro|難波")))

        // Kintetsu's Osaka-Namba joined to Namba.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.joins.append(.init(canonicalStationKey: "osakametro|難波", members: ["osakametro:Y|Y15", "kintetsu:A|A01"], kind: .existingLine, inContract: false))
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|難波", "kintetsu|大阪難波")))

        // Nankai's Namba said to be Osaka Metro's.
        checker = KansaiWave3BStationBoundaryChecker()
        let nankai = try XCTUnwrap(checker.namba.links.firstIndex { $0.a == "osakametro|難波" && $0.b == "nankai|難波" })
        checker.namba.links[nankai].relation = .sameStation
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|難波", "nankai|難波")))

        // Nankai's Namba laid under the ground: one name on one side of
        // the ground is one station to the purchase.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.namba.members[6].level = .underground
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|難波", "nankai|難波")))

        // The Sennichimae Line on the Midosuji Line's storey.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.namba.members[2].tier = 0
        XCTAssertTrue(checker.problems().contains(.levelConflict("osakametro:S|難波")))

        // Two stations with no link between them.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.namba.links.removeAll { $0.a == "jrwest|JR難波" && $0.b == "nankai|難波" }
        XCTAssertTrue(checker.problems().contains(.joinBroken("jrwest|JR難波+nankai|難波")))

        // Osaka-Namba's two names on two storeys.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.namba.members[4].tier = 1
        XCTAssertTrue(checker.problems().contains(.levelConflict("kintetsu:A|大阪難波")))
    }

    // MARK: - Boundaries

    func testBoundariesCoverTheContractsSeparateGroups() throws {
        let contract = try Self.contract()
        let bodies = Set(KansaiWave3BWiringSpec.lines.flatMap(\.stations).map(\.canonicalStationKey))
        XCTAssertEqual(contract.separate.filter { !bodies.isDisjoint(with: $0) }, KansaiWave3BStationBoundary.contractSeparateGroups)
        let groups = KansaiWave3BStationBoundary.separateGroups
        XCTAssertEqual(groups.count, 18)
        let boundaries = KansaiWave3BStationBoundary.wave3B
        XCTAssertEqual(boundaries.count, 32)
        XCTAssertEqual(Set(boundaries.map(\.name)).count, 32)
        for boundary in boundaries {
            XCTAssertTrue(groups.contains { $0.contains(boundary.ours) && $0.contains(boundary.theirs) }, boundary.name)
            XCTAssertNotEqual(boundary.ours, boundary.theirs, boundary.name)
        }

        // Umeda's six stations and Kitashinchi: each of the batch's two
        // stands against all the others.
        let umeda = try XCTUnwrap(contract.separate.first { $0.contains("osakametro|西梅田") })
        XCTAssertEqual(umeda.count, 7)
        for station in ["osakametro|西梅田", "hanshin|大阪梅田"] {
            var against: Set<String> = [station]
            for boundary in KansaiWave3BStationBoundary.umeda {
                if boundary.ours == station { against.insert(boundary.theirs) }
                if boundary.theirs == station { against.insert(boundary.ours) }
            }
            XCTAssertEqual(against, Set(umeda), station)
        }
        // Nishi-Umeda is never Umeda, Osaka-Umeda or Osaka.
        let nishiUmeda = KansaiWave3BWiringSpec.yotsubashi.stations[0]
        XCTAssertEqual(nishiUmeda.canonicalStationKey, "osakametro|西梅田")
        XCTAssertEqual(nishiUmeda.status, .new)
        XCTAssertFalse(KansaiWave3BJoin.wave3B.contains { $0.members.contains("osakametro:Y|Y11") })

        // Sannomiya: Hanshin's and Hankyu's Kobe-Sannomiya and JR's Sannomiya.
        XCTAssertTrue(groups.contains(["hanshin|神戶三宮", "hankyu|神戶三宮", "jrwest|三之宮"]))
        XCTAssertEqual(KansaiWave3BStationBoundary.sannomiya.map(\.theirs), ["hankyu|神戶三宮", "jrwest|三之宮"])
        // Kintetsu's and JR's Tsuruhashi are one station on two storeys,
        // Hanshin's and Kintetsu's Osaka-Namba one set of platforms: no
        // group holds either pair.
        XCTAssertFalse(groups.contains { $0.contains("kintetsu|鶴橋") && $0.contains("jrwest|鶴橋") })
        XCTAssertFalse(groups.contains { $0.contains("hanshin|大阪難波") && $0.contains("kintetsu|大阪難波") })
    }

    func testBoundaryDistancesAreTheRepositorysCoordinates() throws {
        let atlas = try Self.atlas()
        let reach = RealLineAcquisition.junctionReach / RealLineAcquisition.metre
        XCTAssertEqual(Double(KansaiWave3BWiringSpec.junctionReachMetres), reach)
        var measured: [String] = []
        for boundary in KansaiWave3BStationBoundary.wave3B {
            let ours = atlas.coordinate(of: boundary.ourRow)
            let theirs = boundary.theirRow.flatMap { atlas.coordinate(of: $0) }
            guard let ours, let theirs else {
                // No coordinate on one side: nothing is claimed.
                XCTAssertNil(boundary.candidateMetres, boundary.name)
                continue
            }
            let apart = Self.metres(ours, theirs)
            let said = try XCTUnwrap(boundary.candidateMetres, boundary.name)
            XCTAssertEqual(apart, Double(said), accuracy: 2, boundary.name)
            measured.append(boundary.name)
            if case .beyondReach = boundary.safeguard { XCTAssertGreaterThan(apart, reach, boundary.name) }
        }
        XCTAssertEqual(measured, [
            "阪神大阪梅田≠阪急大阪梅田", "阪神大阪梅田≠梅田", "阪神大阪梅田≠JR大阪", "阪神大阪梅田≠東梅田", "阪神大阪梅田≠北新地",
            "阪神神戶三宮≠阪急神戶三宮", "阪神神戶三宮≠JR三之宮", "中央線九條≠阪神九條", "阪神野田≠JR野田", "阪神巨蛋前≠JR大正", "阪神尼崎≠JR尼崎",
        ])
        // Every row a boundary names is a row the repository has.
        for boundary in KansaiWave3BStationBoundary.wave3B {
            let ours = try XCTUnwrap(atlas.zhName(of: boundary.ourRow), boundary.ourRow)
            XCTAssertEqual("\(KansaiWave3BKey.system(of: boundary.ourRow))|\(ours)", boundary.ours, boundary.name)
            guard let theirRow = boundary.theirRow else { continue }
            let theirs = try XCTUnwrap(atlas.zhName(of: theirRow), theirRow)
            XCTAssertEqual("\(KansaiWave3BKey.system(of: theirRow))|\(theirs)", boundary.theirs, boundary.name)
        }
    }

    /// The purchase's own rule (``RealStationIdentity``) on each boundary:
    /// two declared stations with different names are two stations, one
    /// name on a viaduct and in a tunnel keeps a level each, and one name
    /// on one side of the ground is one station.
    func testThePurchasesOwnRuleOnTheBoundaries() throws {
        func face(_ system: String, _ names: Set<String>, _ level: RealTrackLevel, metres: Double = 0) -> RealStationIdentity.Face {
            RealStationIdentity.Face(system: system, realNames: names, level: level, at: WorldVector(x: metres * RealLineAcquisition.metre, y: 0))
        }
        func proposed(_ key: String) throws -> RealTrackLevel {
            try XCTUnwrap(KansaiWave3BTrackLevels.declared[key], key).level
        }
        func game(_ line: String, _ station: String) throws -> RealTrackLevel {
            try XCTUnwrap(RealTrackLevel.declared(line: line, station: station), "\(line)|\(station)").level
        }

        // Nishi-Umeda, the Yotsubashi Line's first stop, 300 m from Umeda:
        // another station by its names; with Umeda's it would be Umeda.
        let umeda = face("osakametro", ["梅田", "Umeda"], try game("osakametro:M", "梅田"))
        let nishiUmedaLevel = try proposed("osakametro:Y|西梅田")
        XCTAssertEqual(RealStationIdentity.relation(face("osakametro", ["西梅田", "Nishi-Umeda"], nishiUmedaLevel, metres: 300), umeda), .separate)
        XCTAssertEqual(RealStationIdentity.relation(face("osakametro", ["梅田"], nishiUmedaLevel, metres: 300), umeda), .same)

        // Nodahanshin, the Sennichimae Line's first stop, beside Hanshin's
        // Noda: names are compared whole.
        let noda = face("hanshin", ["野田", "Noda"], try proposed("hanshin:HS|野田"))
        let nodahanshin = face("osakametro", ["野田阪神", "Nodahanshin"], try proposed("osakametro:S|野田阪神"), metres: 150)
        XCTAssertEqual(RealStationIdentity.relation(nodahanshin, noda), .separate)

        // Namba is not Osaka-Namba, 255 m away.
        let osakaNamba = face("kintetsu", ["大阪難波", "Osaka-Namba"], try game("kintetsu:A", "大阪難波"))
        let namba = face("osakametro", ["難波", "なんば", "Namba"], try proposed("osakametro:S|難波"), metres: 255)
        XCTAssertEqual(RealStationIdentity.relation(namba, osakaNamba), .separate)

        // Kujo, 194 m apart under one name: the Chuo Line's viaduct and
        // Hanshin's tunnel keep a level each.
        let hanshinKujo = face("hanshin", ["九條", "九条", "Kujo"], try proposed("hanshin:HSN|九條"))
        let chuoKujo = face("osakametro", ["九條", "九条", "Kujo"], try proposed("osakametro:C|九條"), metres: 194)
        XCTAssertEqual(RealStationIdentity.relation(chuoKujo, hanshinKujo), .ownLevels)

        // Tsuruhashi: the Sennichimae Line's tunnel under Kintetsu's
        // viaduct keeps its level; Kintetsu's and the Loop Line's, both
        // viaducts, are one station.
        let kintetsuTsuruhashi = face("kintetsu", ["鶴橋", "Tsuruhashi"], try game("kintetsu:A", "鶴橋"))
        let loopTsuruhashi = face("jrwest", ["鶴橋", "Tsuruhashi"], try game("jrwest:O", "鶴橋"), metres: 54)
        let metroTsuruhashi = face("osakametro", ["鶴橋", "Tsuruhashi"], try proposed("osakametro:S|鶴橋"), metres: 100)
        XCTAssertEqual(RealStationIdentity.relation(metroTsuruhashi, kintetsuTsuruhashi), .ownLevels)
        XCTAssertEqual(RealStationIdentity.relation(loopTsuruhashi, kintetsuTsuruhashi), .same)

        // Sannomiya: Hanshin's tunnel and Hankyu's viaduct under one name
        // keep a level each; JR's Sannomiya is another name.
        let hanshinSannomiya = face("hanshin", ["神戶三宮", "神戸三宮", "Kobe-Sannomiya"], try proposed("hanshin:HS|神戶三宮"))
        let hankyuSannomiya = face("hankyu", ["神戶三宮", "神戸三宮", "Kobe-sannomiya"], try proposed("hankyu:HKKB|神戶三宮"), metres: 244)
        let jrSannomiya = face("jrwest", ["三之宮", "三ノ宮", "Sannomiya"], try proposed("jrwest:A|三之宮"), metres: 126)
        XCTAssertEqual(RealStationIdentity.relation(hankyuSannomiya, hanshinSannomiya), .ownLevels)
        XCTAssertEqual(RealStationIdentity.relation(jrSannomiya, hanshinSannomiya), .separate)

        // Hanshin's and Hankyu's Osaka-Umeda bear one name: 530 m apart
        // they are two stations, and within the reach they would not be.
        let hankyuUmeda = face("hankyu", ["大阪梅田", "Osaka-umeda"], try game("hankyu:HK", "大阪梅田"))
        let hanshinUmedaLevel = try game("hanshin:HS", "大阪梅田")
        XCTAssertEqual(RealStationIdentity.relation(face("hanshin", ["大阪梅田", "Osaka-Umeda"], hanshinUmedaLevel, metres: 530), hankyuUmeda), .separate)
        XCTAssertNotEqual(RealStationIdentity.relation(face("hanshin", ["大阪梅田", "Osaka-Umeda"], hanshinUmedaLevel, metres: 400), hankyuUmeda), .separate)

        // Sakuragawa, one name and both under the ground: one station to
        // the purchase, which is why it waits for a survey.
        let hanshinSakuragawa = face("hanshin", ["櫻川", "桜川", "Sakuragawa"], .underground)
        let metroSakuragawa = face("osakametro", ["櫻川", "桜川", "Sakuragawa"], .underground, metres: 100)
        XCTAssertEqual(RealStationIdentity.relation(metroSakuragawa, hanshinSakuragawa), .same)
        let sakuragawa = try XCTUnwrap(KansaiWave3BStationBoundary.wave3B.first { $0.name == "千日前線櫻川≠阪神櫻川" })
        XCTAssertEqual(sakuragawa.safeguard, .surveyFirst)
    }

    func testTheCheckerCatchesMerges() {
        // Nishi-Umeda made the Midosuji Line's Umeda.
        var checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[1].stations[0].canonicalStationKey = "osakametro|梅田"
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|西梅田", "osakametro|梅田")))

        // Nishi-Umeda made JR's Osaka.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[1].stations[0].canonicalStationKey = "jrwest|大阪"
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|西梅田", "jrwest|大阪")))

        // Hanshin's Osaka-Umeda made Hankyu's.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[5].stations[0].canonicalStationKey = "hankyu|大阪梅田"
        XCTAssertTrue(checker.problems().contains(.merged("hanshin|大阪梅田", "hankyu|大阪梅田")))

        // Hanshin's Kobe-Sannomiya made Hankyu's, and JR's Sannomiya.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[5].stations[31].canonicalStationKey = "hankyu|神戶三宮"
        XCTAssertTrue(checker.problems().contains(.merged("hanshin|神戶三宮", "hankyu|神戶三宮")))
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[5].stations[31].canonicalStationKey = "jrwest|三之宮"
        XCTAssertTrue(checker.problems().contains(.merged("hanshin|神戶三宮", "jrwest|三之宮")))

        // The Sennichimae Line's Tsuruhashi made Kintetsu's.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[3].stations[8].canonicalStationKey = "kintetsu|鶴橋"
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|鶴橋", "kintetsu|鶴橋")))

        // The Chuo Line's Kujo made Hanshin's.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[0].stations[5].canonicalStationKey = "hanshin|九條"
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|九條", "hanshin|九條")))

        // The two Tsuruhashi joined.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.joins.append(.init(canonicalStationKey: "osakametro|鶴橋", members: ["osakametro:S|S19", "kintetsu:A|A04"], kind: .withinBatch, inContract: false))
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|鶴橋", "kintetsu|鶴橋")))

        // Nippombashi made Kintetsu-Nippombashi.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.lines[2].stations[6].canonicalStationKey = "kintetsu|近鐵日本橋"
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|日本橋", "kintetsu|近鐵日本橋")))
    }

    func testTheCheckerCatchesBoundariesLeftUnsafe() throws {
        // Nishi-Umeda not declared: nothing keeps a first stop from Umeda.
        var checker = KansaiWave3BStationBoundaryChecker()
        checker.levels["osakametro:Y|西梅田"] = nil
        XCTAssertTrue(checker.problems().contains(.missingLevel("osakametro:Y|西梅田")))

        // A first stop kept apart by levels alone.
        checker = KansaiWave3BStationBoundaryChecker()
        var index = try boundaryIndex("西梅田≠梅田", in: checker)
        checker.boundaries[index].safeguard = .ownLevels(ours: "osakametro:Y|西梅田", theirs: "osakametro:M|梅田")
        XCTAssertTrue(checker.problems().contains(.unsafeBoundary("西梅田≠梅田")))

        // Hanshin's and Hankyu's Osaka-Umeda within the reach.
        checker = KansaiWave3BStationBoundaryChecker()
        index = try boundaryIndex("阪神大阪梅田≠阪急大阪梅田", in: checker)
        checker.boundaries[index].candidateMetres = 400
        XCTAssertTrue(checker.problems().contains(.unsafeBoundary("阪神大阪梅田≠阪急大阪梅田")))

        // Hankyu's Kobe-Sannomiya laid under the ground like Hanshin's.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.levels["hankyu:HKKB|神戶三宮"] = KansaiWave3BLevel(.underground, 0)
        XCTAssertTrue(checker.problems().contains(.unsafeBoundary("阪神神戶三宮≠阪急神戶三宮")))

        // One name said to be two.
        checker = KansaiWave3BStationBoundaryChecker()
        index = try boundaryIndex("千日前線櫻川≠阪神櫻川", in: checker)
        checker.boundaries[index].safeguard = .distinctNames
        XCTAssertTrue(checker.problems().contains(.unsafeBoundary("千日前線櫻川≠阪神櫻川")))

        // Nodahanshin without Ebie declared.
        checker = KansaiWave3BStationBoundaryChecker()
        checker.levels["jrwest:HZ|海老江"] = nil
        XCTAssertTrue(checker.problems().contains(.missingLevel("jrwest:HZ|海老江")))

        // A boundary to a railway the map does not have, given a row.
        checker = KansaiWave3BStationBoundaryChecker()
        index = try boundaryIndex("天下茶屋≠南海天下茶屋", in: checker)
        checker.boundaries[index].theirRow = "nankai:NK|NK05"
        XCTAssertTrue(checker.problems().contains(.unsafeBoundary("天下茶屋≠南海天下茶屋")))
    }

    func testSafeguardsAtFirstStops() {
        let first = Set(KansaiWave3BWiringSpec.lines.compactMap { line in line.stations.first.map { line.row($0) } })
        XCTAssertEqual(first, [
            "osakametro:C|C09", "osakametro:Y|Y11", "osakametro:K|K11", "osakametro:S|S11", "kintetsu:A|A01", "hanshin:HS|HS01", "hanshin:HSN|HS09",
        ])
        var atFirstStops = 0
        for boundary in KansaiWave3BStationBoundary.wave3B {
            guard first.contains(boundary.ourRow) || boundary.theirRow.map({ first.contains($0) }) == true else { continue }
            atFirstStops += 1
            XCTAssertTrue(boundary.safeguard.holdsAtAFirstStop, boundary.name)
        }
        XCTAssertEqual(atFirstStops, 15)
        // Two stations of one system are kept apart only by declarations.
        for boundary in KansaiWave3BStationBoundary.wave3B where boundary.sameOperator {
            XCTAssertTrue(boundary.safeguard.isDeclaredLevels, boundary.name)
        }
        XCTAssertEqual(KansaiWave3BStationBoundary.wave3B.filter(\.sameOperator).map(\.name), ["西梅田≠梅田", "西梅田≠東梅田"])
    }

    // MARK: - Readings

    func testEveryRiskyStationHasAReading() throws {
        let table = KansaiWave3BPronunciationOverrides.japanese
        let entries = KansaiWave3BPronunciationOverrides.entries
        XCTAssertEqual(entries.count, 78)
        XCTAssertEqual(entries.filter { $0.risk == .high }.count, 38)
        XCTAssertEqual(entries.filter { $0.risk == .medium }.count, 39)
        XCTAssertEqual(entries.filter { $0.risk == .low }.map(\.zhKey), ["宇宙廣場"])
        XCTAssertEqual(table.count, 97)

        // Every name at risk, in either language, is given its reading.
        var risky = 0
        for line in KansaiWave3BWiringSpec.lines {
            for station in line.stations where station.ttsRisk != .low {
                risky += 1
                for name in [station.zhKey, station.jaName] {
                    let reading = try XCTUnwrap(table[name], "\(line.row(station)) \(name)")
                    XCTAssertFalse(reading.isEmpty, name)
                    XCTAssertEqual(reading, station.writtenTextJa, name)
                    XCTAssertTrue(KansaiWave3BPronunciationOverrides.isHiragana(reading.replacingOccurrences(of: "・", with: "")), name)
                }
                XCTAssertTrue(KansaiWave3BPronunciationOverrides.isHiragana(station.hiraganaReading), line.row(station))
            }
        }
        XCTAssertEqual(risky, 85)
        for (name, reading) in table {
            XCTAssertNil(table[reading], "\(name) reads as another key")
        }

        // The contract's rows of the batch read as the contract writes them.
        let contract = try Self.contract()
        for line in contract.lines where ["osakametro:C", "osakametro:Y"].contains(line.id) {
            for row in line.stations {
                if row.writtenTextJa != row.ja {
                    XCTAssertEqual(table[row.stationKey], row.writtenTextJa, row.code)
                    XCTAssertEqual(table[row.ja], row.writtenTextJa, row.code)
                } else {
                    XCTAssertNil(table[row.stationKey], row.code)
                }
            }
        }

        let samples: [String: String] = [
            "夢洲": "ゆめしま", "弁天町": "べんてんちょう", "九條": "くじょう", "九条": "くじょう", "堺筋本町": "さかいすじほんまち",
            "天下茶屋": "てんがちゃや", "日本橋": "にっぽんばし", "惠美須町": "えびすちょう", "恵美須町": "えびすちょう", "鶴橋": "つるはし",
            "小路": "しょうじ", "北巽": "きたたつみ", "瓢簞山": "ひょうたんやま", "瓢箪山": "ひょうたんやま", "額田": "ぬかた", "石切": "いしきり",
            "菖蒲池": "あやめいけ", "大和西大寺": "やまとさいだいじ", "新大宮": "しんおおみや", "大物": "だいもつ", "杭瀨": "くいせ", "杭瀬": "くいせ",
            "出屋敷": "でやしき", "鳴尾・武庫川女子大前": "なるお・むこがわじょしだいまえ", "宇宙廣場": "こすもすくえあ", "コスモスクエア": "こすもすくえあ",
        ]
        for (name, reading) in samples {
            XCTAssertEqual(table[name], reading, name)
        }
        // Gakuen-mae is read right from its name: it has a reading and
        // needs no override.
        let gakuenmae = try XCTUnwrap(KansaiWave3BWiringSpec.kintetsuNambaNara.stations.first { $0.zhKey == "學園前" })
        XCTAssertEqual(gakuenmae.hiraganaReading, "がくえんまえ")
        XCTAssertEqual(gakuenmae.writtenTextJa, "学園前")
        XCTAssertNil(table["學園前"])
    }

    /// The lines on sale are given what the announcer says today, and no
    /// name of the batch reads otherwise than the announcer reads it.
    func testReadingsAgreeWithTheAnnouncer() {
        for line in KansaiWave3BWiringSpec.lines {
            for station in line.stations {
                for name in [station.zhKey, station.jaName] {
                    let spoken = CabAnnouncerPronunciation.spoken(name, for: .japanese)
                    if spoken != name {
                        XCTAssertEqual(spoken, station.writtenTextJa, "\(line.row(station)) \(name)")
                    }
                }
                // Tsuruhashi is rated here for the Sennichimae Line; the
                // announcer has no entry for it yet.
                guard line.source == .onSale, station.ttsRisk != .low, station.zhKey != "鶴橋" else { continue }
                XCTAssertEqual(CabAnnouncerPronunciation.spoken(station.zhKey, for: .japanese), station.writtenTextJa, line.row(station))
            }
        }
        XCTAssertEqual(CabAnnouncerPronunciation.spoken("鶴橋", for: .japanese), "鶴橋")
    }

    func testHiragana() {
        XCTAssertTrue(KansaiWave3BPronunciationOverrides.isHiragana("どーむまえ"))
        XCTAssertTrue(KansaiWave3BPronunciationOverrides.isHiragana("あまがさきせんたーぷーるまえ"))
        XCTAssertFalse(KansaiWave3BPronunciationOverrides.isHiragana(""))
        XCTAssertFalse(KansaiWave3BPronunciationOverrides.isHiragana("ーまえ"))
        XCTAssertFalse(KansaiWave3BPronunciationOverrides.isHiragana("まえー"))
        XCTAssertFalse(KansaiWave3BPronunciationOverrides.isHiragana("どーーむ"))
        XCTAssertFalse(KansaiWave3BPronunciationOverrides.isHiragana("ドーム前"))
        XCTAssertFalse(KansaiWave3BPronunciationOverrides.isHiragana("なるお・むこがわ"))
    }
}
