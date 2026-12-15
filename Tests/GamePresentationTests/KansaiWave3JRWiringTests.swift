import Foundation
@testable import GamePresentation
import GameCore
import XCTest

/// Decision 1471: ``KansaiWave3JRWiringSpec`` and its checker
/// (``KansaiWave3JRWiringChecker``) against the repository's JSON (decision
/// 1369's contract `tools/kansai-map/kansai_wave3_spec.json`, decision
/// 1435's lines `tools/kansai-map/kansai_wave3b_lines.json` and staged
/// timings, the map pack's stations) and against decisions 1380's, 1381's
/// and 1391's tables and ``RealTrackLevel/declared``.
final class KansaiWave3JRWiringTests: XCTestCase {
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
            let anchors: [String: [String]]
            let audioKeys: [String]
        }

        struct Pronunciation: Decodable {
            let pending: [String]
        }

        let lines: [Line]
        let shared: [String: [String]]
        let separate: [[String]]
        let trackLevels: [String: Level]
        let undeclared: [String]
        let pronunciation: Pronunciation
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
            let gaugeMm: Int
            let electrification: String
            let singleTrack: Bool
        }

        struct TrackSection: Decodable {
            let from, to: String
            let tracks: Int
        }

        struct Section: Decodable {
            let system, lineID, ja, zh, en: String
            let track: Track
            let trackSections: [TrackSection]?
            /// `[code, N02's name, Japanese, Chinese, English]`.
            let stations: [[String]]
        }

        struct Line: Decodable {
            let key: String
            let sections: [Section]
        }

        let decision: Int
        let lines: [Line]
    }

    private struct Staged: Decodable {
        struct Seg: Decodable {
            let run: Int64
        }

        struct Line: Decodable {
            let id: String
            let peakHeadwaySec, offpeakHeadwaySec: Int64
            let singleTrack: Bool
            let dwellSec: [Int64]
            let segs: [Seg]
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

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func decode<T: Decodable>(_ type: T.Type, _ path: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: root.appendingPathComponent(path)))
    }

    private static func contract() throws -> Contract {
        try decode(Contract.self, "tools/kansai-map/kansai_wave3_spec.json")
    }

    private static func linesTable() throws -> [String: LinesTable.Section] {
        let table = try decode(LinesTable.self, "tools/kansai-map/kansai_wave3b_lines.json")
        var sections: [String: LinesTable.Section] = [:]
        for line in table.lines {
            for section in line.sections { sections["\(section.system):\(section.lineID)"] = section }
        }
        return sections
    }

    private static let packSystems = ["hanshin", "kintetsu", "osakametro", "hankyu", "jrwest", "keihan", "nankai"]

    /// The map pack's lines, by `<system>:<id>`.
    private static func packLines() throws -> [String: Pack.Line] {
        var lines: [String: Pack.Line] = [:]
        for system in packSystems {
            let pack = try decode(Pack.self, "RailwayGameApp/Resources/MapPacks/kansai/\(system).json")
            for line in pack.lines { lines["\(system):\(line.id)"] = line }
        }
        return lines
    }

    /// Where a row is: the contract's candidate for a contract row, else
    /// the map pack's station of that line and name (`<line>|<name>`).
    private static func coordinate(of row: String, contract: Contract, pack: [String: Pack.Line]) -> Coordinate? {
        if let station = contract.rows[row], let lat = station.lat, let lon = station.lon { return Coordinate(lat: lat, lon: lon) }
        let name = KansaiWave3BKey.name(of: row)
        guard let station = pack[KansaiWave3BKey.line(of: row)]?.stations.first(where: { $0.name == name }) else { return nil }
        return Coordinate(lat: station.lat, lon: station.lon)
    }

    private static func metres(_ a: Coordinate, _ b: Coordinate) -> Double {
        let lat1 = a.lat * .pi / 180, lon1 = a.lon * .pi / 180
        let lat2 = b.lat * .pi / 180, lon2 = b.lon * .pi / 180
        let h = pow(sin((lat2 - lat1) / 2), 2) + cos(lat1) * cos(lat2) * pow(sin((lon2 - lon1) / 2), 2)
        return 2 * 6_371_008.8 * asin(sqrt(h))
    }

    private static let lineIDs = ["jrwest:H", "jrwest:HZ", "jrwest:G"]

    /// The checker with the lines on sale's stops from the map pack.
    private static func checker() throws -> KansaiWave3JRWiringChecker {
        var checker = KansaiWave3JRWiringChecker()
        let pack = try packLines()
        for id in KansaiWave3JRWiringSpec.joinedLinesOnSale {
            checker.onSaleStops[id] = try XCTUnwrap(pack[id], id).stations.map(\.name)
        }
        return checker
    }

    // MARK: - Rows

    func testTheContractsLinesMatchRowByRow() throws {
        let contract = try Self.contract()
        XCTAssertEqual(contract.lines.filter { $0.wave == "3B" && $0.id.hasPrefix("jrwest:") }.map(\.id), Self.lineIDs)
        for line in KansaiWave3JRWiringSpec.lines {
            let json = try XCTUnwrap(contract.lines.first { $0.id == line.id }, line.id)
            XCTAssertEqual(json.wave, "3B", line.id)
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
                XCTAssertNotNil(row.lat, at)
                XCTAssertNotNil(row.lon, at)
            }
        }
    }

    func testTheLinesTableMatchesRowByRow() throws {
        let sections = try Self.linesTable()
        XCTAssertEqual(try Self.decode(LinesTable.self, "tools/kansai-map/kansai_wave3b_lines.json").decision, 1435)
        for line in KansaiWave3JRWiringSpec.lines {
            let section = try XCTUnwrap(sections[line.id], line.id)
            XCTAssertEqual(section.zh, line.zhName, line.id)
            XCTAssertEqual(section.ja, line.jaName, line.id)
            XCTAssertEqual(section.en, line.enName, line.id)
            XCTAssertEqual(section.track.gaugeMm, KansaiWave3JRWiringSpec.traction.gauge.millimetres, line.id)
            XCTAssertEqual(section.track.electrification, "DC 1500 V overhead", line.id)
            XCTAssertEqual(section.stations.count, line.stations.count, line.id)
            for (row, station) in zip(section.stations, line.stations) {
                let at = line.row(station)
                XCTAssertEqual(row.count, 5, at)
                guard row.count == 5 else { continue }
                XCTAssertEqual(row[0], station.code, at)
                XCTAssertEqual(row[2], station.jaName, at)
                XCTAssertEqual(row[3], station.zhKey, at)
                XCTAssertEqual(row[4], station.enName, at)
            }
        }
        // N02 spells Shinobugaoka's small ke as ヶ; the contract and the
        // operator write ケ, and so does this table.
        XCTAssertEqual(sections["jrwest:H"]?.stations[15][1], "忍ヶ丘")
        XCTAssertEqual(KansaiWave3JRWiringSpec.gakkentoshi.stations[15].jaName, "忍ケ丘")
    }

    func testCounts() throws {
        let lines = KansaiWave3JRWiringSpec.lines
        XCTAssertEqual(lines.map(\.stations.count), [24, 9, 23])
        let rows = lines.flatMap(\.stations)
        XCTAssertEqual(rows.count, KansaiWave3JRWiringSpec.expectedRows)
        XCTAssertEqual(rows.filter { $0.status == .new }.count, KansaiWave3JRWiringSpec.expectedNewStations)
        XCTAssertEqual(rows.filter { $0.status == .existing }.count, 6)
        XCTAssertEqual(rows.filter { $0.status == .shared }.count, 0)
        XCTAssertEqual(lines.map { $0.stations.filter { $0.status == .new }.count }, [23, 7, 20])
        XCTAssertEqual(Set(rows.filter { $0.status == .new }.map(\.canonicalStationKey)).count, 50)
        // Decision 1369's work order: H 23, HZ 7, G 20.
        let readme = try String(contentsOf: Self.root.appendingPathComponent("tools/kansai-map/WAVE3_README.md"), encoding: .utf8)
        XCTAssertTrue(readme.contains("H 23、HZ 7、G 20"))
        XCTAssertEqual(lines.compactMap(\.stations.first?.zhKey), ["木津", "京橋", "大阪"])
        XCTAssertEqual(lines.compactMap(\.stations.last?.zhKey), ["京橋", "尼崎", "篠山口"])
        // None is on sale yet, nor in the map pack.
        let contract = try Self.contract()
        let pack = try Self.packLines()
        for id in Self.lineIDs {
            XCTAssertNil(contract.game.lines[id], id)
            XCTAssertNil(pack[id], id)
        }
    }

    func testTheCheckerFindsNothingInTheSpec() throws {
        XCTAssertEqual(try Self.checker().problems(), [])
        XCTAssertEqual(KansaiWave3JRWiringChecker().problems(), [])
    }

    func testTheCheckerCatchesBrokenRows() throws {
        var checker = try Self.checker()
        checker.lines[0].stations[21].hiraganaReading = ""
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.emptyField("jrwest:H|JR-H39")))
        XCTAssertTrue(problems.contains(.notHiragana("jrwest:H|JR-H39")))

        checker = try Self.checker()
        checker.lines[1].stations[5].hiraganaReading = "エビエ"
        XCTAssertTrue(checker.problems().contains(.notHiragana("jrwest:HZ|JR-H46")))

        checker = try Self.checker()
        checker.lines[2].stations.append(checker.lines[2].stations[5])
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.duplicateCode("jrwest:G|JR-G52")))
        XCTAssertTrue(problems.contains(.countMismatch("rows 57")))

        // A row that names another operator's station.
        checker = try Self.checker()
        checker.lines[2].stations[9].canonicalStationKey = "hankyu|寶塚"
        XCTAssertTrue(checker.problems().contains(.merged("jrwest|寶塚", "hankyu|寶塚")))

        // A station on sale counted as built.
        checker = try Self.checker()
        checker.lines[2].stations[1].status = .new
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.countMismatch("new 51")))
        XCTAssertTrue(problems.contains(.joinBroken("jrwest:G|JR-G48")))
    }

    // MARK: - Joins

    func testJoinsMatchTheContract() throws {
        let contract = try Self.contract()
        let own = Set(Self.lineIDs)
        let touching = contract.shared.filter { _, members in members.contains { own.contains(KansaiWave3BKey.line(of: $0)) } }
        XCTAssertEqual(Set(touching.keys), Set(KansaiWave3JRJoin.wave3JR.map(\.canonicalStationKey)))
        for join in KansaiWave3JRJoin.wave3JR {
            XCTAssertEqual(contract.shared[join.canonicalStationKey], join.members, join.canonicalStationKey)
            // The lines on sale's members are the stations of the map's
            // lines, by the contract's anchors.
            for member in join.members where !own.contains(KansaiWave3BKey.line(of: member)) {
                let anchor = try XCTUnwrap(contract.game.anchors[member], member)
                XCTAssertEqual(anchor.first, KansaiWave3BKey.name(of: join.canonicalStationKey), member)
                XCTAssertNotNil(contract.game.lines[KansaiWave3BKey.line(of: member)], member)
            }
        }
        XCTAssertEqual(KansaiWave3JRWiringSpec.joinedLinesOnSale.filter { contract.game.lines[$0] == nil }, [])
    }

    func testTheCheckerCatchesBrokenJoins() throws {
        // Kitashinchi put in Osaka's station.
        var checker = try Self.checker()
        checker.joins[2].members.append("jrwest:HZ|JR-H44")
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.joinBroken("jrwest:HZ|JR-H44")))
        XCTAssertTrue(problems.contains(.merged("jrwest|大阪", "jrwest|北新地")))

        // Amagasaki left out: its rows build nothing and no join names them.
        checker = try Self.checker()
        checker.joins.remove(at: 1)
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.unjoinedRow("jrwest:HZ|JR-H49")))
        XCTAssertTrue(problems.contains(.unjoinedRow("jrwest:G|JR-G49")))
        XCTAssertTrue(problems.contains(.joinBroken("jrwest|尼崎")))

        // Hanshin's Amagasaki is not JR's.
        checker = try Self.checker()
        checker.joins[1].members.append("hanshin:HS|HS09")
        XCTAssertTrue(checker.problems().contains(.joinBroken("jrwest|尼崎")))
    }

    // MARK: - Levels

    func testLevelsMatchTheContractTheGameAndTheOtherWaves() throws {
        let contract = try Self.contract()
        let named: [String: RealTrackLevel] = ["underground": .underground, "ground": .ground, "elevated": .elevated]
        var planned: [String: KansaiWave3JRLevel] = [:]
        for (key, value) in contract.trackLevels {
            planned[key] = KansaiWave3JRLevel(try XCTUnwrap(named[value.name], key), value.tier)
        }
        let own = Set(Self.lineIDs)
        XCTAssertEqual(planned.filter { own.contains(KansaiWave3BKey.line(of: $0.key)) }, KansaiWave3JRTrackLevels.contracted)
        for (key, level) in KansaiWave3JRTrackLevels.neighbours {
            XCTAssertEqual(planned[key], level, key)
            XCTAssertNil(RealTrackLevel.declared[key], key)
        }
        // Written for Ebie: decision 1381's, nothing the contract says.
        for (key, level) in KansaiWave3JRTrackLevels.proposed {
            XCTAssertNil(planned[key], key)
            XCTAssertEqual(KansaiWave3BTrackLevels.proposed[key].map { KansaiWave3JRLevel($0.level, $0.tier) }, level, key)
        }
        XCTAssertEqual(KansaiWave3JRTrackLevels.declared.count, 8)
        XCTAssertEqual(
            Set(contract.undeclared.filter { own.contains(KansaiWave3BKey.line(of: $0)) }), Set(KansaiWave3JRTrackLevels.undeclared)
        )
        // Kitashinchi as decision 1381 has it among its neighbours.
        XCTAssertEqual(
            KansaiWave3BTrackLevels.neighbours["jrwest:HZ|北新地"].map { KansaiWave3JRLevel($0.level, $0.tier) },
            KansaiWave3JRTrackLevels.contracted["jrwest:HZ|北新地"]
        )
        // Takarazuka stays out in decision 1380's table too.
        XCTAssertTrue(KansaiWave3ATrackLevels.undeclared.contains("jrwest:G|寶塚"))

        // Not wired: the game declares none of them yet, and what it does
        // declare at their stations is what these tables expect.
        for key in KansaiWave3JRTrackLevels.declared.keys.sorted() + KansaiWave3JRTrackLevels.undeclared {
            XCTAssertNil(RealTrackLevel.declared[key], key)
        }
        let existing = KansaiWave3JRTrackLevels.existing
        XCTAssertEqual(existing["jrwest:A|大阪"], KansaiWave3JRLevel(.elevated, 0))
        XCTAssertEqual(existing["jrwest:O|大阪"], KansaiWave3JRLevel(.elevated, 0))
        XCTAssertEqual(existing["jrwest:HRK|大阪"], KansaiWave3JRLevel(.underground, 0))
        XCTAssertEqual(existing["jrwest:O|京橋"], KansaiWave3JRLevel(.elevated, 0))
        XCTAssertEqual(existing["keihan:KH|京橋"], KansaiWave3JRLevel(.elevated, 1))
        XCTAssertNil(existing["jrwest:A|尼崎"])
        XCTAssertNil(existing["jrwest:A|塚本"])
    }

    func testKyobashiStandsOnThreeLevels() throws {
        let checker = try Self.checker()
        XCTAssertEqual(checker.problems(), [])
        // JR's two lines on the ground, the Loop Line over them, Keihan over that.
        XCTAssertEqual(KansaiWave3JRTrackLevels.declared["jrwest:H|京橋"], KansaiWave3JRLevel(.ground, 0))
        XCTAssertEqual(KansaiWave3JRTrackLevels.declared["jrwest:HZ|京橋"], KansaiWave3JRLevel(.ground, 0))
        XCTAssertEqual(KansaiWave3JRTrackLevels.orders.filter { $0.station == "京橋" }.count, 3)
        // Keihan's Kyobashi, 209 m off, is the same station by its name and
        // storey (decision 1349), not a boundary.
        XCTAssertFalse(KansaiWave3JRStationBoundary.wave3JR.contains { $0.theirs == "keihan|京橋" })
        let contract = try Self.contract()
        let pack = try Self.packLines()
        let jr = try XCTUnwrap(Self.coordinate(of: "jrwest:HZ|JR-H41Z", contract: contract, pack: pack))
        let keihan = try XCTUnwrap(Self.coordinate(of: "keihan:KH|京橋", contract: contract, pack: pack))
        XCTAssertEqual(Self.metres(jr, keihan).rounded(), 209)
    }

    func testTheCheckerCatchesLevelMistakes() throws {
        // Kitashinchi on a viaduct: decision 1381 has it under the ground.
        var checker = try Self.checker()
        checker.levels["jrwest:HZ|北新地"] = KansaiWave3JRLevel(.elevated, 0)
        XCTAssertTrue(checker.problems().contains(.levelConflict("jrwest:HZ|北新地")))

        // Takarazuka declared.
        checker = try Self.checker()
        checker.levels["jrwest:G|寶塚"] = KansaiWave3JRLevel(.ground, 0)
        XCTAssertTrue(checker.problems().contains(.mustStayUndeclared("jrwest:G|寶塚")))

        // Kyobashi's JR platforms put over the Loop Line, the Tozai Line's
        // left on the ground.
        checker = try Self.checker()
        checker.levels["jrwest:H|京橋"] = KansaiWave3JRLevel(.elevated, 1)
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.wrongOrder("京橋")))
        XCTAssertTrue(problems.contains(.notAlike("jrwest:H|京橋")))
        XCTAssertTrue(problems.contains(.throughBroken("jrwest:HZ>jrwest:H@京橋")))

        // The Takarazuka Line's Osaka not beside the Kyoto-Kobe Line's.
        checker = try Self.checker()
        checker.levels["jrwest:G|大阪"] = KansaiWave3JRLevel(.ground, 0)
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.notAlike("jrwest:G|大阪")))
        XCTAssertTrue(problems.contains(.sharedTrackBroken("jrwest:G on jrwest:A 大阪")))

        // A key for a station the line does not have.
        checker = try Self.checker()
        checker.levels["jrwest:HZ|福島"] = KansaiWave3JRLevel(.underground, 0)
        XCTAssertTrue(checker.problems().contains(.unknownStation("jrwest:HZ|福島")))

        // Amagasaki's Kyoto-Kobe Line platforms undeclared.
        checker = try Self.checker()
        checker.levels["jrwest:A|尼崎"] = nil
        XCTAssertTrue(checker.problems().contains(.missingLevel("jrwest:A|尼崎")))

        // The game declaring the Loop Line's Kyobashi otherwise.
        checker = try Self.checker()
        checker.existingLevels["jrwest:HZ|京橋"] = KansaiWave3JRLevel(.underground, 0)
        XCTAssertTrue(checker.problems().contains(.levelConflict("jrwest:HZ|京橋")))
    }

    // MARK: - Through running, shared track, prerequisites

    func testThroughRunsMatchTheRollingStockSpec() throws {
        let own = Set(Self.lineIDs)
        let pairs = KansaiWave3RollingStockSpec.throughPairs.filter { own.contains($0.from) || own.contains($0.to) }
        XCTAssertEqual(pairs.count, KansaiWave3JRThroughRun.wave3JR.count)
        for run in KansaiWave3JRThroughRun.wave3JR {
            let pair = try XCTUnwrap(pairs.first { $0.from == run.from && $0.to == run.onto }, "\(run.from)>\(run.onto)")
            XCTAssertEqual(pair.at, run.at)
            XCTAssertEqual(pair.sharedKey, run.sharedKey)
            XCTAssertNil(pair.via)
        }
        // One gauge and supply: 1,067 mm under 1,500 V, as decision 1391 says.
        for id in Self.lineIDs {
            let line = try XCTUnwrap(KansaiWave3RollingStockSpec.line(id), id)
            XCTAssertEqual(line.traction, KansaiWave3JRWiringSpec.traction, id)
            XCTAssertEqual(line.scope, .wave3B, id)
            XCTAssertEqual(line.cars, 7, id)
        }
        let stockLines = KansaiWave3RollingStockSpec.lines.filter { own.contains($0.id) }
        XCTAssertEqual(stockLines.map(\.id), Self.lineIDs)
        XCTAssertEqual(KansaiWave3StockValidator.violations(lines: stockLines, through: pairs), [])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DJRWest321.key, onto: "jrwest:HZ"), [])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DJRWest207.key, onto: "jrwest:H"), [])
        // A third-rail train on a JR line: both wrong.
        XCTAssertEqual(
            KansaiWave3StockValidator.violations(dispatching: Map3DOsakaMetro30000.key, onto: "jrwest:G"),
            [.gaugeMismatch(line: "jrwest:G", stock: Map3DOsakaMetro30000.key), .powerMismatch(line: "jrwest:G", stock: Map3DOsakaMetro30000.key)]
        )
    }

    func testTheCheckerCatchesBrokenThroughRuns() throws {
        // Onward the wrong way.
        var checker = try Self.checker()
        checker.through[1].onwardTo = "篠山口"
        XCTAssertTrue(checker.problems().contains(.throughBroken("jrwest:HZ>jrwest:G@尼崎")))

        // Through at a station that is not the Tozai Line's end.
        checker = try Self.checker()
        checker.through[0].at = "北新地"
        XCTAssertTrue(checker.problems().contains(.throughBroken("jrwest:HZ>jrwest:H@北新地")))

        // Two levels at the through station.
        checker = try Self.checker()
        checker.levels["jrwest:HZ|尼崎"] = KansaiWave3JRLevel(.underground, 0)
        let problems = checker.problems()
        XCTAssertTrue(problems.contains(.throughBroken("jrwest:HZ>jrwest:G@尼崎")))
        XCTAssertTrue(problems.contains(.notAlike("jrwest:HZ|尼崎")))
    }

    func testTheTakarazukaLineOnTheKyotoKobeLinesTrack() throws {
        let shared = KansaiWave3JRSharedTrack.takarazukaOnKyotoKobe
        XCTAssertEqual(shared.corridor.junctionStops, ["尼崎"])
        XCTAssertEqual(shared.corridor.tracks, 4)
        XCTAssertEqual(shared.corridor.calls, ["大阪", "塚本", "尼崎"])
        XCTAssertTrue(SharedCorridorSpec.declared(of: "jrwest:G").isEmpty, "wired before its decision")
        // Decision 1435: four tracks from Osaka to Amagasaki, two beyond.
        let section = try XCTUnwrap(Self.linesTable()["jrwest:G"])
        let tracks = try XCTUnwrap(section.trackSections)
        XCTAssertEqual(tracks.map(\.from), ["JR-G47", "JR-G49"])
        XCTAssertEqual(tracks.map(\.to), ["JR-G49", "JR-G69"])
        XCTAssertEqual(tracks.map(\.tracks), [4, 2])
        let codes = KansaiWave3JRWiringSpec.takarazuka.stations.map(\.code)
        let calls = try codes[XCTUnwrap(codes.firstIndex(of: tracks[0].from))...XCTUnwrap(codes.firstIndex(of: tracks[0].to))]
        XCTAssertEqual(calls.compactMap { code in KansaiWave3JRWiringSpec.takarazuka.stations.first { $0.code == code }?.zhKey }, shared.calls)
        XCTAssertEqual(shared.tracks, tracks[0].tracks)
        // The Kyoto-Kobe Line's stops there, one after another.
        let a = try XCTUnwrap(Self.packLines()["jrwest:A"]).stations.map(\.name)
        let start = try XCTUnwrap(a.firstIndex(of: "大阪"))
        XCTAssertEqual(Array(a[start..<(start + 3)]), shared.calls)

        var checker = try Self.checker()
        checker.sharedTracks[0].calls = ["大阪", "尼崎"]
        XCTAssertTrue(checker.problems().contains(.sharedTrackBroken("jrwest:G on jrwest:A")))
        checker = try Self.checker()
        checker.onSaleStops["jrwest:A"] = ["大阪", "尼崎"]
        XCTAssertTrue(checker.problems().contains(.sharedTrackBroken("jrwest:G on jrwest:A")))
    }

    func testPrerequisites() throws {
        let needs = Dictionary(uniqueKeysWithValues: KansaiWave3JRPrerequisite.wave3JR.map { ($0.line, $0) })
        XCTAssertEqual(needs["jrwest:H"]?.joinsOnSale, ["jrwest:O"])
        XCTAssertEqual(needs["jrwest:HZ"]?.joinsOnSale, ["jrwest:O", "jrwest:A"])
        XCTAssertEqual(needs["jrwest:G"]?.joinsOnSale, ["jrwest:A", "jrwest:O", "jrwest:HRK"])
        XCTAssertEqual(needs["jrwest:G"]?.runsOn, "jrwest:A")
        XCTAssertEqual(needs["jrwest:HZ"]?.runsThroughOnto, ["jrwest:H", "jrwest:G"])
        // Every line it needs is on sale.
        let contract = try Self.contract()
        for need in KansaiWave3JRPrerequisite.wave3JR {
            for id in need.joinsOnSale + [need.runsOn].compactMap({ $0 }) {
                XCTAssertNotNil(contract.game.lines[id], "\(need.line) needs \(id)")
            }
        }
        var checker = try Self.checker()
        checker.prerequisites[0].joinsOnSale = []
        XCTAssertTrue(checker.problems().contains(.prerequisiteBroken("jrwest:H")))
        checker = try Self.checker()
        checker.prerequisites[2].to = "新三田"
        XCTAssertTrue(checker.problems().contains(.prerequisiteBroken("jrwest:G")))
        checker = try Self.checker()
        checker.prerequisites[1].runsThroughOnto = ["jrwest:H"]
        XCTAssertTrue(checker.problems().contains(.prerequisiteBroken("jrwest:HZ")))
    }

    // MARK: - Boundaries

    func testBoundariesCoverTheContractsSeparateGroups() throws {
        let contract = try Self.contract()
        let own = Set(KansaiWave3JRWiringSpec.lines.flatMap { $0.stations.map(\.canonicalStationKey) })
        let touching = contract.separate.filter { $0.contains { own.contains($0) } }
        XCTAssertEqual(touching, KansaiWave3JRStationBoundary.contractSeparateGroups)
        // Every pair of a group with a JR station of these lines is a boundary.
        let pairs = Set(KansaiWave3JRStationBoundary.wave3JR.map { Set([$0.ours, $0.theirs]) })
        for group in KansaiWave3JRStationBoundary.separateGroups {
            for ours in group where own.contains(ours) && KansaiWave3JRWiringSpec.lines.contains(where: { line in
                line.stations.contains { $0.canonicalStationKey == ours && $0.status == .new }
            }) {
                for theirs in group where theirs != ours {
                    // Umeda's other stations among themselves are decision 1380's and 1381's.
                    XCTAssertTrue(pairs.contains([ours, theirs]), "\(ours) / \(theirs)")
                }
            }
        }
        // The work order's four.
        for name in ["北新地≠阪急大阪梅田", "北新地≠西梅田", "海老江≠野田阪神", "JR寶塚≠阪急寶塚", "JR塚口≠阪急塚口"] {
            XCTAssertTrue(KansaiWave3JRStationBoundary.wave3JR.contains { $0.name == name }, name)
        }
    }

    func testBoundaryDistancesAreTheRepositorysCoordinates() throws {
        let contract = try Self.contract()
        let pack = try Self.packLines()
        for boundary in KansaiWave3JRStationBoundary.wave3JR {
            let ours = Self.coordinate(of: boundary.ourRow, contract: contract, pack: pack)
            let theirs = Self.coordinate(of: boundary.theirRow, contract: contract, pack: pack)
            if let candidate = boundary.candidateMetres {
                let a = try XCTUnwrap(ours, boundary.ourRow), b = try XCTUnwrap(theirs, boundary.theirRow)
                XCTAssertEqual(Int(Self.metres(a, b).rounded()), candidate, boundary.name)
            } else {
                XCTAssertTrue(ours == nil || theirs == nil, "\(boundary.name): measurable")
            }
        }
    }

    /// Every station of another body within the junction reach of a row
    /// of these lines is held apart by a boundary (Keihan's Kyobashi, one
    /// station with JR's by decision 1349's storeys, aside).
    func testEveryNearStationIsABoundary() throws {
        let contract = try Self.contract()
        let pack = try Self.packLines()
        var others: [(body: String, at: Coordinate)] = []
        for line in contract.lines where !Self.lineIDs.contains(line.id) {
            for row in line.stations {
                if let lat = row.lat, let lon = row.lon { others.append((row.canonicalKey, Coordinate(lat: lat, lon: lon))) }
            }
        }
        for (id, line) in pack {
            for station in line.stations {
                others.append(("\(KansaiWave3BKey.system(of: id))|\(station.name)", Coordinate(lat: station.lat, lon: station.lon)))
            }
        }
        let pairs = Set(KansaiWave3JRStationBoundary.wave3JR.map { Set([$0.ours, $0.theirs]) })
        let reach = Double(KansaiWave3BWiringSpec.junctionReachMetres)
        var near: Set<Set<String>> = []
        for line in KansaiWave3JRWiringSpec.lines {
            for station in line.stations {
                let here = try XCTUnwrap(Self.coordinate(of: line.row(station), contract: contract, pack: pack), line.row(station))
                for other in others where other.body != station.canonicalStationKey && Self.metres(here, other.at) <= reach {
                    near.insert([station.canonicalStationKey, other.body])
                }
            }
        }
        near.remove(["jrwest|京橋", "keihan|京橋"])
        XCTAssertEqual(near.subtracting(pairs), [])
        XCTAssertEqual(near.count, 11)
    }

    func testTheCheckerCatchesBoundariesLeftUnsafe() throws {
        func index(_ name: String, in checker: KansaiWave3JRWiringChecker) throws -> Int {
            try XCTUnwrap(checker.boundaries.firstIndex { $0.name == name }, name)
        }
        // Takarazuka by name alone: one name.
        var checker = try Self.checker()
        var at = try index("JR寶塚≠阪急寶塚", in: checker)
        checker.boundaries[at].safeguard = .distinctNames
        XCTAssertTrue(checker.problems().contains(.unsafeBoundary("JR寶塚≠阪急寶塚")))

        // Shin-Fukushima said to be out of reach at 298 m.
        checker = try Self.checker()
        at = try index("新福島≠JR福島", in: checker)
        checker.boundaries[at].safeguard = .beyondReach
        XCTAssertTrue(checker.problems().contains(.unsafeBoundary("新福島≠JR福島")))

        // Osaka is the Takarazuka Line's end: Hanshin's Osaka-Umeda, 224 m
        // off, is apart only by both being declared.
        checker = try Self.checker()
        at = try index("JR大阪≠阪神大阪梅田", in: checker)
        checker.boundaries[at].safeguard = .distinctNames
        XCTAssertTrue(checker.problems().contains(.unsafeBoundary("JR大阪≠阪神大阪梅田")))

        // Kitashinchi undeclared, here and in decision 1381's table.
        checker = try Self.checker()
        checker.levels["jrwest:HZ|北新地"] = nil
        checker.otherWaveLevels["jrwest:HZ|北新地"] = nil
        XCTAssertTrue(checker.problems().contains(.missingLevel("jrwest:HZ|北新地")))

        // Ebie undeclared and decision 1381's proposal gone.
        checker = try Self.checker()
        checker.levels["jrwest:HZ|海老江"] = nil
        checker.otherWaveLevels["jrwest:HZ|海老江"] = nil
        XCTAssertTrue(checker.problems().contains(.missingLevel("jrwest:HZ|海老江")))

        // Two stations a group keeps apart put in one.
        checker = try Self.checker()
        checker.separateGroups.append(["jrwest|尼崎", "jrwest|大阪"])
        XCTAssertEqual(checker.problems(), [])
        checker.joins[1].members.append("jrwest:G|JR-G47")
        XCTAssertTrue(checker.problems().contains(.merged("jrwest|尼崎", "jrwest|大阪")))
    }

    // MARK: - Single track

    func testTheGakkentoshiLinesSingleTrack() throws {
        let contract = KansaiWave3JRSingleTrackContract.gakkentoshi
        let stops = KansaiWave3JRWiringSpec.gakkentoshi.stops
        XCTAssertEqual(contract.profile.issues(stops: stops), [])
        let legs = try XCTUnwrap(contract.profile.legs(stops: stops))
        XCTAssertEqual(legs, Array(repeating: 1, count: 8) + Array(repeating: 2, count: 15))
        XCTAssertNil(contract.profile.uniformTracks)
        XCTAssertEqual(contract.profile.cuts(stops: stops).map(\.name), ["松井山手"])
        XCTAssertEqual(contract.passingStations(stops: stops), ["祝園", "JR三山木", "京田邊", "大住", "松井山手"])
        let blocks = contract.blocks(stops: stops)
        XCTAssertEqual(blocks.map(\.from), [0, 2, 4, 6, 7])
        XCTAssertEqual(blocks.map(\.to), [2, 4, 6, 7, 8])
        XCTAssertEqual(blocks.map(\.deadEnd), [true, false, false, false, false])
        // Not wired: the purchase still lays every line by its own flag.
        XCTAssertNil(RealLineTrackProfile.declared(for: ["jrwest:H"]))

        // Decision 1435's sections, by code.
        let section = try XCTUnwrap(Self.linesTable()["jrwest:H"])
        let codes = Dictionary(uniqueKeysWithValues: KansaiWave3JRWiringSpec.gakkentoshi.stations.map { ($0.code, $0.zhKey) })
        let tracks = try XCTUnwrap(section.trackSections)
        XCTAssertEqual(tracks.map { codes[$0.from] }, contract.profile.segments.map(\.from))
        XCTAssertEqual(tracks.map { codes[$0.to] }, contract.profile.segments.map(\.to))
        XCTAssertEqual(tracks.map(\.tracks), contract.profile.segments.map(\.tracks))
        // Its one old flag says single all the way: the wiring reads the
        // sections, never the flag.
        XCTAssertTrue(section.track.singleTrack)
        XCTAssertNotEqual(contract.profile.uniformTracks, 1)
    }

    /// With decision 1435's estimated timings, trains over the single
    /// stretch can follow one another no closer than 690 s: the staged
    /// 600 s peak is too close for every train to run to Kizu, so the
    /// wiring turns trains at Matsuiyamate (as most do) or spaces them.
    func testTheSingleStretchsLeastHeadway() throws {
        let staged = try Self.decode(Staged.self, "tools/kansai-map/staged/wave3b/jrwest/jrwest.json")
        let line = try XCTUnwrap(staged.lines.first { $0.id == "H" })
        XCTAssertTrue(line.singleTrack)
        let stops = KansaiWave3JRWiringSpec.gakkentoshi.stops
        let runs = line.segs.map(\.run)
        let dwell = try XCTUnwrap(line.dwellSec.first)
        XCTAssertTrue(line.dwellSec.allSatisfy { $0 == dwell })
        let contract = KansaiWave3JRSingleTrackContract.gakkentoshi
        let least = try XCTUnwrap(contract.leastHeadway(stops: stops, runs: runs, dwell: dwell, turn: dwell))
        XCTAssertEqual(least, 690)
        XCTAssertGreaterThan(least, line.peakHeadwaySec)
        XCTAssertLessThanOrEqual(least, line.offpeakHeadwaySec)
        XCTAssertNil(contract.leastHeadway(stops: stops, runs: Array(runs.dropLast()), dwell: dwell, turn: dwell))
    }

    func testTheCheckerCatchesSingleTrackMistakes() throws {
        // Laid double all the way (the guard against a double track where
        // there is one).
        var checker = try Self.checker()
        checker.singleTrack.profile = .uniform(line: "jrwest:H", from: "木津", to: "京橋", tracks: 2)
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.doubleOnSingle("木津-西木津")))
        XCTAssertTrue(problems.contains(.doubleOnSingle("大住-松井山手")))
        XCTAssertTrue(problems.contains(.doubleOnSingle("松井山手")))

        // Single all the way, as the old flag would lay it.
        checker = try Self.checker()
        checker.singleTrack.profile = .uniform(line: "jrwest:H", from: "木津", to: "京橋", tracks: 1)
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.singleOnDouble("松井山手-長尾")))
        XCTAssertTrue(problems.contains(.singleOnDouble("鴫野-京橋")))

        // The double track cut short at Kyotanabe.
        checker = try Self.checker()
        checker.singleTrack.profile = RealLineTrackProfile(lines: ["jrwest:H"], segments: [
            TrackSegmentSpec(from: "木津", to: "京田邊", tracks: 1),
            TrackSegmentSpec(from: "京田邊", to: "京橋", tracks: 2),
        ])
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.doubleOnSingle("京田邊-大住")))
        XCTAssertTrue(problems.contains(.doubleOnSingle("大住-松井山手")))
        XCTAssertTrue(problems.contains(.doubleOnSingle("松井山手")))

        // No loop anywhere on the single stretch: one train from Kizu to
        // Matsuiyamate at a time.
        checker = try Self.checker()
        for name in checker.singleTrack.stationTracks.keys { checker.singleTrack.stationTracks[name] = 1 }
        XCTAssertTrue(checker.problems().contains(.noPassingStation("jrwest:H")))

        // A loop claimed on the double stretch.
        checker = try Self.checker()
        checker.singleTrack.stationTracks["長尾"] = 2
        XCTAssertTrue(checker.problems().contains(.singleOnDouble("長尾")))
    }

    // MARK: - Readings

    func testEveryRiskyStationHasAReading() throws {
        let table = KansaiWave3JRPronunciationOverrides.japanese
        let entries = KansaiWave3JRPronunciationOverrides.entries
        XCTAssertEqual(entries.count, 51)
        XCTAssertEqual(entries.filter { $0.risk == .high }.count, 30)
        XCTAssertEqual(entries.filter { $0.risk == .medium }.count, 21)
        XCTAssertEqual(table.count, 62)
        for (name, reading) in table {
            XCTAssertTrue(KansaiWave3BPronunciationOverrides.isHiragana(reading), name)
            XCTAssertNil(table[reading], "\(name) reads as another key")
        }
        // The contract's rows read as it writes them.
        let contract = try Self.contract()
        let pending = Set(contract.pronunciation.pending), recorded = Set(contract.game.audioKeys)
        for line in contract.lines where Self.lineIDs.contains(line.id) {
            for row in line.stations {
                if row.risk == "低" {
                    XCTAssertNil(table[row.stationKey], row.code)
                } else {
                    XCTAssertEqual(table[row.stationKey], row.writtenTextJa, row.code)
                    XCTAssertEqual(table[row.ja], row.writtenTextJa, row.code)
                    // Waiting for a voice, or recorded already (Tsukamoto).
                    XCTAssertTrue(pending.contains(row.stationKey) || recorded.contains(row.stationKey), row.code)
                }
            }
        }
        XCTAssertTrue(recorded.contains("塚本"))
        let watched: [String: String] = [
            "放出": "はなてん", "四條畷": "しじょうなわて", "四条畷": "しじょうなわて", "同志社前": "どうししゃまえ", "住道": "すみのどう",
            "鴻池新田": "こうのいけしんでん", "海老江": "えびえ", "加島": "かしま", "北伊丹": "きたいたみ", "道場": "どうじょう",
            "祝園": "ほうその", "御幣島": "みてじま", "生瀨": "なまぜ", "生瀬": "なまぜ", "三田": "さんだ", "德庵": "とくあん", "徳庵": "とくあん",
        ]
        for (name, reading) in watched {
            XCTAssertEqual(table[name], reading, name)
        }
        for name in KansaiWave3JRPronunciationOverrides.watched {
            XCTAssertNotNil(table[name], name)
        }
    }

    /// No name of the three lines reads otherwise than the announcer or
    /// decisions 1380's and 1381's tables read it; the announcer has none
    /// of them yet.
    func testReadingsAgreeWithTheAnnouncerAndTheOtherWaves() {
        let others = KansaiWave3APronunciationOverrides.japanese.merging(KansaiWave3BPronunciationOverrides.japanese) { first, _ in first }
        var shared: [String] = []
        for line in KansaiWave3JRWiringSpec.lines {
            for station in line.stations {
                for name in [station.zhKey, station.jaName] {
                    let spoken = CabAnnouncerPronunciation.spoken(name, for: .japanese)
                    XCTAssertEqual(spoken, name, "\(line.row(station)) is read already")
                    if station.ttsRisk != .low, let other = others[name] {
                        XCTAssertEqual(other, station.writtenTextJa, name)
                        shared.append(name)
                    }
                }
            }
        }
        XCTAssertEqual(Set(shared), ["塚口", "寶塚", "宝塚"])

        var checker = KansaiWave3JRWiringChecker()
        checker.otherReadings["塚口"] = "つかくち"
        XCTAssertTrue(checker.problems().contains(.readingConflict("塚口")))
        checker = KansaiWave3JRWiringChecker()
        checker.lines[2].stations[3].ttsRisk = .medium
        checker.lines[2].stations.append(KansaiWave3JRStation("JR-G99", "塚口", "塚口", "Tsukaguchi", "つかぐち", .high, "jrwest|塚口", .existing))
        XCTAssertTrue(checker.problems().contains(.readingConflict("塚口")))
    }
}
