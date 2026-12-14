import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1380: ``KansaiWave3AWiringSpec`` and its checker
/// (``KansaiWave3AStationBoundaryChecker``) against decision 1369's
/// contract, `tools/kansai-map/kansai_wave3_spec.json`, row by row.
final class KansaiWave3AWiringTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let lineIDs = ["kitaosaka:NB", "hankyu:HKKB", "hankyu:HKTB", "osakametro:T"]

    private static func contract() throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent("tools/kansai-map/kansai_wave3_spec.json"))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private static func contractLines(_ contract: [String: Any]) throws -> [[String: Any]] {
        try XCTUnwrap(contract["lines"] as? [[String: Any]])
    }

    /// Every row of every line of the contract, by `<line>|<code>`.
    private static func contractRows(_ contract: [String: Any]) throws -> [String: [String: Any]] {
        var rows: [String: [String: Any]] = [:]
        for line in try contractLines(contract) {
            let id = try XCTUnwrap(line["id"] as? String)
            for station in try XCTUnwrap(line["stations"] as? [[String: Any]]) {
                let code = try XCTUnwrap(station["code"] as? String)
                rows["\(id)|\(code)"] = station
            }
        }
        return rows
    }

    private static func string(_ row: [String: Any], _ key: String) -> String { row[key] as? String ?? "" }

    // MARK: - Rows

    func testTheFourLinesMatchTheContractRowByRow() throws {
        let contract = try Self.contract()
        let wave = try Self.contractLines(contract).filter { $0["wave"] as? String == "3A" }
        XCTAssertEqual(wave.compactMap { $0["id"] as? String }, Self.lineIDs)
        XCTAssertEqual(KansaiWave3AWiringSpec.lines.map(\.id), Self.lineIDs)
        for (json, line) in zip(wave, KansaiWave3AWiringSpec.lines) {
            XCTAssertEqual(json["zh"] as? String, line.zhName)
            let stations = try XCTUnwrap(json["stations"] as? [[String: Any]])
            XCTAssertEqual(stations.count, line.stations.count, line.id)
            for (row, station) in zip(stations, line.stations) {
                let at = line.row(station)
                XCTAssertEqual(Self.string(row, "code"), station.code, at)
                XCTAssertEqual(Self.string(row, "stationKey"), station.zhKey, at)
                XCTAssertEqual(Self.string(row, "ja"), station.jaName, at)
                XCTAssertEqual(Self.string(row, "en"), station.enName, at)
                XCTAssertEqual(Self.string(row, "kana"), station.hiraganaReading, at)
                XCTAssertEqual(Self.string(row, "risk"), station.ttsRisk.rawValue, at)
                XCTAssertEqual(Self.string(row, "canonicalKey"), station.canonicalStationKey, at)
                XCTAssertEqual(Self.string(row, "status"), station.status.rawValue, at)
                XCTAssertEqual(Self.string(row, "writtenText_ja"), station.writtenTextJa, at)
            }
        }
    }

    func testCounts() {
        let lines = KansaiWave3AWiringSpec.lines
        XCTAssertEqual(lines.map(\.stations.count), [6, 16, 19, 26])
        let rows = lines.flatMap(\.stations)
        XCTAssertEqual(rows.count, 67)
        XCTAssertEqual(rows.filter { $0.status == .new }.count, 59)
        XCTAssertEqual(rows.filter { $0.status == .existing }.count, 6)
        XCTAssertEqual(rows.filter { $0.status == .shared }.count, 2)
        XCTAssertEqual(lines.map { $0.stations.filter { $0.status == .new }.count }, [5, 14, 16, 24])
        XCTAssertEqual(Set(rows.filter { $0.status == .new }.map(\.canonicalStationKey)).count, 59)
        XCTAssertEqual(KansaiWave3AWiringSpec.expectedFirstBuilt, 60)
    }

    func testTheCheckerFindsNothingInTheSpec() {
        XCTAssertEqual(KansaiWave3AStationBoundaryChecker().problems(), [])
    }

    // MARK: - Joins

    func testJoinsMatchTheContract() throws {
        let contract = try Self.contract()
        let shared = try XCTUnwrap(contract["shared"] as? [String: [String]])
        let waveLines = Set(Self.lineIDs)
        let touching = shared.filter { _, members in members.contains { member in waveLines.contains { member.hasPrefix("\($0)|") } } }
        XCTAssertEqual(Set(touching.keys), Set(KansaiWave3AJoin.wave3A.map(\.canonicalStationKey)))
        let rows = try Self.contractRows(contract)
        for join in KansaiWave3AJoin.wave3A {
            XCTAssertEqual(touching[join.canonicalStationKey], join.members, join.canonicalStationKey)
            for member in join.members {
                let row = try XCTUnwrap(rows[member], member)
                XCTAssertEqual(Self.string(row, "canonicalKey"), join.canonicalStationKey, member)
            }
        }
    }

    func testSharedStationsAlignWithTheLinesOnSale() throws {
        let joins = Dictionary(uniqueKeysWithValues: KansaiWave3AJoin.wave3A.map { ($0.canonicalStationKey, $0) })
        // Osaka-umeda and Juso: one station with the Kyoto Line's.
        for key in ["hankyu|大阪梅田", "hankyu|十三"] {
            let join = try XCTUnwrap(joins[key])
            XCTAssertEqual(join.kind, .existingLine)
            XCTAssertEqual(join.members.first?.hasPrefix("hankyu:HK|"), true)
            XCTAssertEqual(join.members.count, 3)
        }
        // Tennoji: the Midosuji Line's.
        XCTAssertEqual(joins["osakametro|天王寺"]?.members, ["osakametro:M|M23", "osakametro:T|T27"])
        // Esaka: the Kita-Osaka Kyuko joins the Midosuji Line's station.
        let esaka = try XCTUnwrap(joins["osakametro|江坂"])
        XCTAssertTrue(esaka.crossesOperators)
        XCTAssertEqual(esaka.members, ["osakametro:M|M11", "kitaosaka:NB|M11"])
        XCTAssertEqual(KansaiWave3AWiringSpec.kitaOsakaNB.stations.last?.canonicalStationKey, "osakametro|江坂")
        XCTAssertEqual(KansaiWave3AJoin.wave3A.filter(\.crossesOperators).map(\.canonicalStationKey), ["osakametro|江坂"])
        // Hankyu's Nakatsu: the Kobe Line builds it, the Takarazuka Line reuses it.
        let nakatsu = try XCTUnwrap(joins["hankyu|中津"])
        XCTAssertEqual(nakatsu.kind, .withinWave)
        XCTAssertEqual(KansaiWave3AWiringSpec.hankyuKobe.stations[1].status, .new)
        XCTAssertEqual(KansaiWave3AWiringSpec.hankyuTakarazuka.stations[1].status, .shared)
        // Tanimachi 4-chome: counted in the Chuo Line's C18.
        XCTAssertEqual(joins["osakametro|谷町四丁目"]?.kind, .crossWave)
    }

    // MARK: - Boundaries

    func testBoundariesMatchTheContract() throws {
        let contract = try Self.contract()
        let separate = try XCTUnwrap(contract["separate"] as? [[String]])
        let keys = Set(KansaiWave3AWiringSpec.lines.flatMap(\.stations).map(\.canonicalStationKey))
        let touching = separate.filter { !keys.isDisjoint(with: $0) }
        XCTAssertEqual(touching, KansaiWave3AStationBoundaryChecker.separateGroups)
        for boundary in KansaiWave3AStationBoundaryChecker.boundaries {
            XCTAssertTrue(touching.contains { $0.contains(boundary.ours) && $0.contains(boundary.theirs) }, boundary.name)
        }
        XCTAssertEqual(KansaiWave3AStationBoundaryChecker.boundaries.map(\.name), ["東梅田≠梅田", "阪急寶塚≠JR寶塚", "阪急中津≠地鐵中津", "阪急塚口≠JR塚口"])
    }

    func testBoundaryDistancesAreTheContractsCoordinates() throws {
        let rows = try Self.contractRows(Self.contract())
        func metres(_ a: [String: Any], _ b: [String: Any]) throws -> Double {
            let lat1 = try XCTUnwrap(a["lat"] as? Double) * .pi / 180, lon1 = try XCTUnwrap(a["lon"] as? Double) * .pi / 180
            let lat2 = try XCTUnwrap(b["lat"] as? Double) * .pi / 180, lon2 = try XCTUnwrap(b["lon"] as? Double) * .pi / 180
            let h = pow(sin((lat2 - lat1) / 2), 2) + cos(lat1) * cos(lat2) * pow(sin((lon2 - lon1) / 2), 2)
            return 2 * 6_371_008.8 * asin(sqrt(h))
        }
        let reach = RealLineAcquisition.junctionReach / RealLineAcquisition.metre
        for boundary in KansaiWave3AStationBoundaryChecker.boundaries {
            let ours = try XCTUnwrap(rows[boundary.ourRow], boundary.ourRow)
            let theirs = try XCTUnwrap(rows[boundary.theirRow], boundary.theirRow)
            XCTAssertEqual(Self.string(ours, "canonicalKey"), boundary.ours)
            XCTAssertEqual(Self.string(theirs, "canonicalKey"), boundary.theirs)
            let apart = try metres(ours, theirs)
            XCTAssertEqual(apart, Double(boundary.candidateMetres), accuracy: 2, boundary.name)
            // Only the one inside the junction reach of one operator relies
            // on level declarations.
            if case .declaredLevels = boundary.safeguard {
                XCTAssertTrue(boundary.sameOperator)
                XCTAssertLessThan(Double(boundary.candidateMetres), reach)
            } else {
                XCTAssertFalse(boundary.sameOperator, boundary.name)
            }
        }
    }

    /// Higashi-Umeda, declared under the ground with its own names, is
    /// another station than Umeda by the purchase's own rule, though
    /// within its reach; with Umeda's names it would join it.
    func testHigashiUmedaStaysApartFromUmeda() throws {
        let boundary = try XCTUnwrap(KansaiWave3AStationBoundaryChecker.boundaries.first)
        let metres = Double(boundary.candidateMetres)
        let umedaLevel = try XCTUnwrap(RealTrackLevel.declared(line: "osakametro:M", station: "梅田")?.level)
        let umeda = RealStationIdentity.Face(system: "osakametro", realNames: ["梅田", "Umeda"], level: umedaLevel, at: WorldVector(x: 0, y: 0))
        let level = try XCTUnwrap(KansaiWave3ATrackLevels.declared["osakametro:T|東梅田"])
        XCTAssertEqual(level, KansaiWave3ALevel(.underground, 0))
        let at = WorldVector(x: metres * RealLineAcquisition.metre, y: 0)
        let higashi = RealStationIdentity.Face(system: "osakametro", realNames: ["東梅田", "Higashi-Umeda"], level: level.level, at: at)
        XCTAssertEqual(RealStationIdentity.relation(higashi, umeda), .separate)
        let misnamed = RealStationIdentity.Face(system: "osakametro", realNames: ["梅田"], level: level.level, at: at)
        XCTAssertEqual(RealStationIdentity.relation(misnamed, umeda), .same)
    }

    func testTheCheckerCatchesMerges() {
        // Higashi-Umeda made the Midosuji Line's Umeda.
        var checker = KansaiWave3AStationBoundaryChecker()
        checker.lines[3].stations[9].canonicalStationKey = "osakametro|梅田"
        XCTAssertTrue(checker.problems().contains(.merged("osakametro|東梅田", "osakametro|梅田")))

        // Hankyu's Nakatsu made the Metro's.
        checker = KansaiWave3AStationBoundaryChecker()
        checker.lines[1].stations[1].canonicalStationKey = "osakametro|中津"
        XCTAssertTrue(checker.problems().contains(.merged("hankyu|中津", "osakametro|中津")))

        // Hankyu's Takarazuka made JR's.
        checker = KansaiWave3AStationBoundaryChecker()
        checker.lines[2].stations[18].canonicalStationKey = "jrwest|寶塚"
        XCTAssertTrue(checker.problems().contains(.merged("hankyu|寶塚", "jrwest|寶塚")))

        // Hankyu's Tsukaguchi made JR's.
        checker = KansaiWave3AStationBoundaryChecker()
        checker.lines[1].stations[5].canonicalStationKey = "jrwest|塚口"
        XCTAssertTrue(checker.problems().contains(.merged("hankyu|塚口", "jrwest|塚口")))

        // Hankyu's and JR's Takarazuka joined.
        checker = KansaiWave3AStationBoundaryChecker()
        checker.joins.append(.init(canonicalStationKey: "hankyu|寶塚", members: ["hankyu:HKTB|HK-56", "jrwest:G|JR-G56"], kind: .crossWave, crossesOperators: true))
        XCTAssertTrue(checker.problems().contains(.merged("hankyu|寶塚", "jrwest|寶塚")))
    }

    func testTheCheckerCatchesLevelMistakes() {
        var checker = KansaiWave3AStationBoundaryChecker()
        checker.levels["osakametro:T|東梅田"] = nil
        checker.existingLevels["osakametro:T|東梅田"] = nil
        XCTAssertTrue(checker.problems().contains(.missingLevel("osakametro:T|東梅田")))

        checker = KansaiWave3AStationBoundaryChecker()
        checker.levels["hankyu:HKTB|寶塚"] = KansaiWave3ALevel(.elevated, 0)
        XCTAssertTrue(checker.problems().contains(.mustStayUndeclared("hankyu:HKTB|寶塚")))

        checker = KansaiWave3AStationBoundaryChecker()
        checker.existingLevels["osakametro:T|天王寺"] = KansaiWave3ALevel(.underground, 0)
        XCTAssertTrue(checker.problems().contains(.levelConflict("osakametro:T|天王寺")))
    }

    func testTheCheckerCatchesBrokenRows() {
        var checker = KansaiWave3AStationBoundaryChecker()
        checker.lines[2].stations[17].hiraganaReading = ""
        let problems = checker.problems()
        XCTAssertTrue(problems.contains(.emptyField("hankyu:HKTB|HK-55")))
        XCTAssertTrue(problems.contains(.notHiragana("hankyu:HKTB|HK-55")))

        checker = KansaiWave3AStationBoundaryChecker()
        checker.lines[0].stations[0].hiraganaReading = "ミノオカヤノ"
        XCTAssertTrue(checker.problems().contains(.notHiragana("kitaosaka:NB|M06")))

        checker = KansaiWave3AStationBoundaryChecker()
        checker.lines[3].stations.append(checker.lines[3].stations[0])
        XCTAssertTrue(checker.problems().contains(.duplicateCode("osakametro:T|T11")))

        checker = KansaiWave3AStationBoundaryChecker()
        checker.lines[1].stations[0].status = .new
        XCTAssertFalse(checker.problems().isEmpty)
    }

    // MARK: - Levels

    func testLevelsMatchTheContractAndTheGame() throws {
        let contract = try Self.contract()
        let json = try XCTUnwrap(contract["trackLevels"] as? [String: [Any]])
        let waveLines = Set(Self.lineIDs)
        let named: [String: RealTrackLevel] = ["underground": .underground, "ground": .ground, "elevated": .elevated]
        var ours: [String: KansaiWave3ALevel] = [:]
        for (key, value) in json where waveLines.contains(where: { key.hasPrefix("\($0)|") }) {
            let name = try XCTUnwrap(value.first as? String)
            let level = try XCTUnwrap(named[name], key)
            let tier = try XCTUnwrap(value.last as? Int, key)
            ours[key] = KansaiWave3ALevel(level, tier)
        }
        XCTAssertEqual(ours, KansaiWave3ATrackLevels.declared)
        let undeclared = try XCTUnwrap(contract["undeclared"] as? [String])
        XCTAssertTrue(Set(KansaiWave3ATrackLevels.undeclared).isSubset(of: undeclared))
        XCTAssertTrue(Set(undeclared.filter { key in waveLines.contains { key.hasPrefix("\($0)|") } }).isSubset(of: KansaiWave3ATrackLevels.undeclared))
        // The lines they meet keep what the game declares today.
        XCTAssertEqual(KansaiWave3ATrackLevels.existing["hankyu:HK|大阪梅田"], KansaiWave3ALevel(.elevated, 0))
        XCTAssertEqual(KansaiWave3ATrackLevels.existing["osakametro:M|梅田"], KansaiWave3ALevel(.underground, 0))
        XCTAssertEqual(KansaiWave3ATrackLevels.existing["osakametro:M|天王寺"], KansaiWave3ALevel(.underground, 0))
        // Wave 3A's declarations, once wired, are these.
        for (key, level) in KansaiWave3ATrackLevels.declared {
            if let have = RealTrackLevel.declared[key] {
                XCTAssertEqual(KansaiWave3ALevel(have.level, have.tier), level, key)
            }
        }
        for key in KansaiWave3ATrackLevels.undeclared {
            XCTAssertNil(RealTrackLevel.declared[key], key)
        }
    }

    // MARK: - Readings

    func testEveryRiskyStationHasAReading() throws {
        let contract = try Self.contract()
        var risky: [String: String] = [:]
        for line in try Self.contractLines(contract) where line["wave"] as? String == "3A" {
            for row in try XCTUnwrap(line["stations"] as? [[String: Any]]) where Self.string(row, "risk") != "低" {
                risky[Self.string(row, "stationKey")] = Self.string(row, "kana")
                risky[Self.string(row, "ja")] = Self.string(row, "kana")
            }
        }
        let table = KansaiWave3APronunciationOverrides.japanese
        XCTAssertEqual(table, risky)
        XCTAssertEqual(KansaiWave3APronunciationOverrides.entries.count, 61)
        XCTAssertEqual(KansaiWave3APronunciationOverrides.entries.filter { $0.risk == .high }.count, 32)
        for (name, reading) in table {
            XCTAssertTrue(KansaiWave3APronunciationOverrides.isHiragana(reading), name)
            XCTAssertNil(table[reading], "\(name) reads as another key")
        }
        let samples = [
            "神崎川": "かんざきがわ", "武庫之莊": "むこのそう", "武庫之荘": "むこのそう", "夙川": "しゅくがわ",
            "服部天神": "はっとりてんじん", "賣布神社": "めふじんじゃ", "売布神社": "めふじんじゃ", "清荒神": "きよしこうじん",
            "箕面萱野": "みのおかやの", "野江內代": "のえうちんだい", "野江内代": "のえうちんだい", "喜連瓜破": "きれうりわり",
        ]
        for (name, reading) in samples {
            XCTAssertEqual(table[name], reading, name)
        }
        // Where the announcer already reads a name, it reads it the same.
        for (name, reading) in table {
            let spoken = CabAnnouncerPronunciation.spoken(name, for: .japanese)
            if spoken != name {
                XCTAssertEqual(spoken, reading, name)
            }
        }
    }

    // MARK: - Trains

    func testFleetPlan() {
        let plans = KansaiWave3AFleetPlan.wave3A
        XCTAssertEqual(plans.map(\.line), Self.lineIDs)
        XCTAssertEqual(plans.filter { $0.status == .drawn }.map(\.line), Self.lineIDs)
        XCTAssertEqual(plans.filter { $0.status == .standInNotMapped }.map(\.line), [])
        let byLine = Dictionary(uniqueKeysWithValues: plans.map { ($0.line, $0) })
        // The Kita-Osaka Kyuko's 9000 series, the Midosuji Line's 30000
        // series its odd-numbered trains, as the Midosuji Line has them
        // the other way round.
        XCTAssertEqual(byLine["kitaosaka:NB"]?.modelKey, Map3DKitaOsaka9000.key)
        XCTAssertEqual(byLine["kitaosaka:NB"]?.cars, 10)
        XCTAssertEqual(byLine["kitaosaka:NB"]?.alternateKey, Map3DOsakaMetro30000.key)
        XCTAssertEqual(byLine["kitaosaka:NB"]?.runKeys, [Map3DKitaOsaka8000.key])
        let midosuji = Map3DRealTrains.formation(system: "osakametro", id: "M", name: "")
        XCTAssertEqual(midosuji.key, Map3DOsakaMetro30000.key)
        XCTAssertEqual(midosuji.alternate, Map3DKitaOsaka9000.key)
        // Hankyu's 1000 series on both lines (with the 8000 series on Kobe and the 9000 on Takarazuka), not the Kyoto Line's 2300.
        XCTAssertEqual(byLine["hankyu:HKKB"]?.modelKey, Map3DHankyu1000.key)
        XCTAssertEqual(byLine["hankyu:HKKB"]?.cars, 8)
        XCTAssertEqual(byLine["hankyu:HKKB"]?.alternateKey, Map3DHankyu8000.key)
        XCTAssertEqual(byLine["hankyu:HKTB"]?.modelKey, Map3DHankyu1000.key)
        XCTAssertEqual(byLine["hankyu:HKTB"]?.cars, 8)
        XCTAssertEqual(byLine["hankyu:HKTB"]?.alternateKey, Map3DHankyu9000.key)
        XCTAssertEqual(Map3DRealTrains.formation(system: "hankyu", id: "HK", name: "").key, Map3DHankyu2300.key)
        // Decision 1464: the Tanimachi Line now runs its own six-car 22 series.
        XCTAssertEqual(byLine["osakametro:T"]?.modelKey, Map3DOsakaMetro22.key)
        XCTAssertEqual(byLine["osakametro:T"]?.cars, 6)
        XCTAssertNil(byLine["osakametro:T"]?.alternateKey)
    }

    /// Each plan against what ``Map3DRealTrains`` draws for the line on
    /// `main` today: a line marked drawn has exactly its model, cars and
    /// alternate; a line not yet mapped draws boxes. When the wiring names
    /// the Tanimachi Line's train, this goes red until the plan says so.
    func testCarsMatchWhatTheMapDrawsToday() throws {
        for plan in KansaiWave3AFleetPlan.wave3A {
            let parts = plan.line.split(separator: ":").map(String.init)
            XCTAssertEqual(parts.count, 2, plan.line)
            let system = try XCTUnwrap(parts.first, plan.line), id = try XCTUnwrap(parts.last, plan.line)
            let formation = Map3DRealTrains.formation(system: system, id: id, name: "")
            switch plan.status {
            case .drawn:
                XCTAssertNotNil(Map3DRealTrains.japanFormation(system: system, id: id, name: ""), plan.line)
                XCTAssertEqual(formation.key, plan.modelKey, plan.line)
                XCTAssertEqual(formation.cars, plan.cars, plan.line)
                XCTAssertEqual(formation.alternate, plan.alternateKey, plan.line)
                XCTAssertEqual(Set(formation.runs.values.map(\.key)), plan.runKeys, plan.line)
            case .standInNotMapped:
                XCTAssertNil(Map3DRealTrains.japanFormation(system: system, id: id, name: ""), plan.line)
                XCTAssertEqual(formation.key, "", plan.line)
                XCTAssertEqual(formation.cars, 3, plan.line)
                XCTAssertNotEqual(plan.modelKey, "", plan.line)
            }
        }
    }
}
