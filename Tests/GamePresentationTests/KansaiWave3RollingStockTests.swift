import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1391: ``KansaiWave3RollingStockSpec`` and
/// ``KansaiWave3StockValidator`` against decision 1369's contract
/// (`tools/kansai-map/kansai_wave3_spec.json`) and the Kansai map's lines
/// (`tools/kansai-map/kansai_lines.json`).
final class KansaiWave3RollingStockTests: XCTestCase {
    private static func repositoryFile(_ path: String, file: StaticString = #filePath) throws -> [String: Any] {
        let root = URL(fileURLWithPath: "\(file)").deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent(path))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any], path)
    }

    /// The contract's lines: id → (wave, Chinese name).
    private static func contractLines() throws -> [String: (wave: String, chinese: String)] {
        let spec = try repositoryFile("tools/kansai-map/kansai_wave3_spec.json")
        let lines = try XCTUnwrap(spec["lines"] as? [[String: Any]])
        var found: [String: (wave: String, chinese: String)] = [:]
        for line in lines {
            let id = try XCTUnwrap(line["id"] as? String)
            found[id] = (try XCTUnwrap(line["wave"] as? String), try XCTUnwrap(line["zh"] as? String))
        }
        return found
    }

    /// The Kansai map's line sections: `system:lineID` → Chinese name.
    private static func mapLines() throws -> [String: String] {
        let map = try repositoryFile("tools/kansai-map/kansai_lines.json")
        var found: [String: String] = [:]
        for line in try XCTUnwrap(map["lines"] as? [[String: Any]]) {
            for section in line["sections"] as? [[String: Any]] ?? [] {
                let id = "\(try XCTUnwrap(section["system"] as? String)):\(try XCTUnwrap(section["lineID"] as? String))"
                found[id] = try XCTUnwrap(section["zh"] as? String)
            }
        }
        return found
    }

    private let spec = KansaiWave3RollingStockSpec.self

    func testEveryContractLineIsCoveredWithItsWaveAndName() throws {
        let contract = try Self.contractLines()
        let covered = spec.lines.filter { $0.scope != .gameExisting && $0.scope != .outsideSpec }
        XCTAssertEqual(Set(covered.map(\.id)), Set(contract.keys), "a contract line is missing or one was added")
        XCTAssertEqual(covered.count, contract.count)
        for line in covered {
            let entry = try XCTUnwrap(contract[line.id], line.id)
            XCTAssertEqual(line.scope.rawValue, entry.wave, line.id)
            XCTAssertEqual(line.chinese, entry.chinese, line.id)
        }
        // Wave 3 is nine lines: 3A four, 3B four, 3C one.
        XCTAssertEqual(contract.values.filter { $0.wave.hasPrefix("3") }.count, 9)
        XCTAssertEqual(spec.lines.filter { $0.scope == .wave3A }.map(\.id),
                       ["kitaosaka:NB", "hankyu:HKKB", "hankyu:HKTB", "osakametro:T"])
        XCTAssertEqual(spec.lines.filter { $0.scope == .wave3B }.map(\.id),
                       ["osakametro:C", "jrwest:H", "jrwest:HZ", "jrwest:G"])
        XCTAssertEqual(spec.lines.filter { $0.scope == .wave3C }.map(\.id), ["osakametro:Y"])
    }

    func testPartnersAreOnTheMapAndTheOthersAreNot() throws {
        let contract = try Self.contractLines()
        let map = try Self.mapLines()
        for line in spec.lines where line.scope == .gameExisting {
            XCTAssertEqual(map[line.id], line.chinese, line.id)
            XCTAssertNil(contract[line.id], line.id)
        }
        let outside = spec.lines.filter { $0.scope == .outsideSpec }
        XCTAssertEqual(outside.map(\.id), ["osakametro:K", "osakametro:S"])
        for line in outside {
            XCTAssertNil(map[line.id], "\(line.id) is on the map now: record its scope")
            XCTAssertNil(contract[line.id], "\(line.id) is in the contract now: record its wave")
        }
        XCTAssertEqual(Set(spec.lines.map(\.id)).count, spec.lines.count)
    }

    func testEveryLineStockAndThroughPairFits() {
        XCTAssertEqual(KansaiWave3StockValidator.violations(), [])
    }

    func testGaugeAndSupplyByLine() {
        let thirdRail = Set(spec.lines.filter { $0.traction.power == .dc750ThirdRail }.map(\.id))
        XCTAssertEqual(thirdRail, ["kitaosaka:NB", "osakametro:M", "osakametro:T", "osakametro:C", "osakametro:Y", "osakametro:S"])
        let overhead = Set(spec.lines.filter { $0.traction.power == .dc1500Overhead }.map(\.id))
        XCTAssertEqual(overhead, ["hankyu:HK", "hankyu:HKKB", "hankyu:HKTB", "osakametro:K", "kintetsu:A", "hanshin:HSN",
                                  "hanshin:HS", "jrwest:H", "jrwest:HZ", "jrwest:G"])
        let cape = Set(spec.lines.filter { $0.traction.gauge == .cape }.map(\.id))
        XCTAssertEqual(cape, ["jrwest:H", "jrwest:HZ", "jrwest:G"])
        for line in spec.lines where line.traction.gauge == .standard {
            XCTAssertEqual(line.traction.gauge.millimetres, 1_435, line.id)
        }
        // Only the Kita-Osaka Kyuko's system is not yet laid by GameCore.
        XCTAssertEqual(spec.gaugeNotYetInGame, ["kitaosaka:NB"])
    }

    func testSakaisujiHankyuAndKintetsuHanshinRunThrough() throws {
        let pairs = Set(spec.throughPairs.map { [$0.from, $0.to] })
        XCTAssertTrue(pairs.contains(["osakametro:K", "hankyu:HK"]))
        XCTAssertTrue(pairs.contains(["kintetsu:A", "hanshin:HSN"]))
        XCTAssertTrue(pairs.contains(["hanshin:HSN", "hanshin:HS"]))
        for pair in spec.throughPairs {
            let from = try XCTUnwrap(spec.line(pair.from)), to = try XCTUnwrap(spec.line(pair.to))
            XCTAssertEqual(from.traction, to.traction, "\(pair.from) ↔ \(pair.to)")
        }
        for id in ["osakametro:K", "hankyu:HK", "kintetsu:A", "hanshin:HSN", "hanshin:HS"] {
            XCTAssertEqual(spec.line(id)?.traction, .standardOverhead, id)
        }
    }

    func testThroughPairsMeetWhereTheContractSharesAStation() throws {
        let contract = try Self.repositoryFile("tools/kansai-map/kansai_wave3_spec.json")
        let shared = try XCTUnwrap(contract["shared"] as? [String: [String]])
        for pair in spec.throughPairs {
            guard let key = pair.sharedKey else { continue }
            let members = Set(try XCTUnwrap(shared[key], key).compactMap { $0.split(separator: "|").first.map(String.init) })
            XCTAssertTrue(members.isSuperset(of: [pair.from, pair.to]), "\(key): \(pair.from) ↔ \(pair.to)")
            XCTAssertTrue(key.hasSuffix("|\(pair.at)"), key)
        }
    }

    func testThirdRailAndOverheadTrainsAreNotMixed() {
        // A Midosuji train onto the overhead-wired Sakaisuji Line, Hankyu, Kintetsu or Hanshin.
        for id in ["osakametro:K", "hankyu:HKKB", "hankyu:HKTB", "kintetsu:A", "hanshin:HS"] {
            XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DOsakaMetro30000.key, onto: id),
                           [.powerMismatch(line: id, stock: Map3DOsakaMetro30000.key)], id)
        }
        // An overhead train onto a third-rail line.
        for id in ["kitaosaka:NB", "osakametro:T", "osakametro:C", "osakametro:Y", "osakametro:S"] {
            XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DHankyu2300.key, onto: id),
                           [.powerMismatch(line: id, stock: Map3DHankyu2300.key)], id)
            XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DHanshin1000.key, onto: id),
                           [.powerMismatch(line: id, stock: Map3DHanshin1000.key)], id)
        }
        // The Chuo Line's 400 series and the Sakaisuji Line's 66 series
        // swapped: one Osaka Metro system, two supplies.
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DOsakaMetro400.key, onto: "osakametro:K"),
                       [.powerMismatch(line: "osakametro:K", stock: Map3DOsakaMetro400.key)])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DOsakaMetro66.key, onto: "osakametro:C"),
                       [.powerMismatch(line: "osakametro:C", stock: Map3DOsakaMetro66.key)])
        // Kyoto's 20 series is not the Chuo Line's 20 series: overhead-wired.
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DKyotoSubway20.key, onto: "osakametro:C"),
                       [.powerMismatch(line: "osakametro:C", stock: Map3DKyotoSubway20.key)])
        // The Kita-Osaka Kyuko's 9000 series onto Hankyu.
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DKitaOsaka9000.key, onto: "hankyu:HK"),
                       [.powerMismatch(line: "hankyu:HK", stock: Map3DKitaOsaka9000.key)])
        // The Sakaisuji Line wired with its system's usual third-rail stand-in.
        var lines = spec.lines
        guard let index = lines.firstIndex(where: { $0.id == "osakametro:K" }) else { return XCTFail("osakametro:K") }
        let sakaisuji = lines[index]
        lines[index] = KansaiWave3StockLine(
            id: sakaisuji.id, chinese: sakaisuji.chinese, scope: sakaisuji.scope, traction: sakaisuji.traction,
            cars: sakaisuji.cars, fleet: sakaisuji.fleet, standInKey: Map3DOsakaMetro30000.key, depot: sakaisuji.depot)
        XCTAssertEqual(KansaiWave3StockValidator.violations(lines: lines),
                       [.powerMismatch(line: "osakametro:K", stock: Map3DOsakaMetro30000.key)])
        // A pair joining a third-rail line to an overhead one.
        let broken = [KansaiWave3ThroughPair(from: "osakametro:K", to: "osakametro:T", at: "天神橋筋六丁目", sharedKey: nil, via: nil)]
        XCTAssertEqual(KansaiWave3StockValidator.violations(through: broken),
                       [.throughPowerMismatch(from: "osakametro:K", to: "osakametro:T")])
    }

    func testCapeGaugeTrainsAreKeptOffStandardGauge() {
        // A JR train: same 1,500 V overhead supply, but 1,067 mm.
        for id in ["hankyu:HK", "hankyu:HKKB", "hankyu:HKTB", "osakametro:K", "kintetsu:A", "hanshin:HSN", "hanshin:HS"] {
            XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DJRWest323.key, onto: id),
                           [.gaugeMismatch(line: id, stock: Map3DJRWest323.key)], id)
        }
        // Nankai's Rapi:t onto a third-rail metro: both wrong.
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DNankai50000.key, onto: "osakametro:Y"),
                       [.gaugeMismatch(line: "osakametro:Y", stock: Map3DNankai50000.key),
                        .powerMismatch(line: "osakametro:Y", stock: Map3DNankai50000.key)])
        // And a Hankyu train onto JR, and JR's 321 onto Hankyu.
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DHankyu2300.key, onto: "jrwest:G"),
                       [.gaugeMismatch(line: "jrwest:G", stock: Map3DHankyu2300.key)])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DHankyu1000.key, onto: "jrwest:H"),
                       [.gaugeMismatch(line: "jrwest:H", stock: Map3DHankyu1000.key)])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DJRWest321.key, onto: "hankyu:HKKB"),
                       [.gaugeMismatch(line: "hankyu:HKKB", stock: Map3DJRWest321.key)])
        // A pending series recorded at the wrong gauge.
        var lines = spec.lines
        guard let index = lines.firstIndex(where: { $0.id == "hankyu:HKKB" }) else { return XCTFail("hankyu:HKKB") }
        let kobe = lines[index]
        let wrong = KansaiWave3Stock(name: "JR 207 系", traction: .capeOverhead, modelKey: nil)
        lines[index] = KansaiWave3StockLine(
            id: kobe.id, chinese: kobe.chinese, scope: kobe.scope, traction: kobe.traction, cars: kobe.cars,
            fleet: kobe.fleet + [wrong], standInKey: kobe.standInKey, depot: kobe.depot)
        XCTAssertEqual(KansaiWave3StockValidator.violations(lines: lines),
                       [.gaugeMismatch(line: "hankyu:HKKB", stock: "JR 207 系")])
        let broken = [KansaiWave3ThroughPair(from: "jrwest:H", to: "hankyu:HK", at: "京橋", sharedKey: nil, via: nil)]
        XCTAssertEqual(KansaiWave3StockValidator.violations(through: broken),
                       [.throughGaugeMismatch(from: "jrwest:H", to: "hankyu:HK")])
    }

    func testUnknownModelsAndLinesAreRejected() {
        // A series with no set yet is not in the table.
        XCTAssertNil(spec.modelTraction["osakaMetroMissing"])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: "osakaMetroMissing", onto: "osakametro:T"),
                       [.unknownModel(line: "osakametro:T", model: "osakaMetroMissing")])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DFukuokaAirportLine.key, onto: "osakametro:T"),
                       [.unknownModel(line: "osakametro:T", model: Map3DFukuokaAirportLine.key)])
        // The sets the lines' own series now have fit.
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DOsakaMetro400.key, onto: "osakametro:C"), [])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DOsakaMetro22.key, onto: "osakametro:T"), [])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DOsakaMetro23.key, onto: "osakametro:Y"), [])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DKitaOsaka9000.key, onto: "osakametro:M"), [])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DKintetsu8A.key, onto: "kintetsu:A"), [])
        XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: Map3DHankyu2300.key, onto: "kintetsu:KN"),
                       [.unknownLine("kintetsu:KN")])
    }

    func testDepotsAreRecordedAsTheGameHasThem() {
        let measured = spec.lines.filter { if case .measured = $0.depot { true } else { false } }
        XCTAssertEqual(measured.map(\.id), ["hanshin:HS", "kintetsu:A"])
        for line in spec.lines {
            if case .surveyPending = line.depot {
                XCTAssertEqual(RealLineDepotSite.sites(of: line.id).count, 0, line.id)
            }
        }
        // A measured depot made up for a line nobody surveyed.
        var lines = spec.lines
        guard let nb = lines.firstIndex(where: { $0.id == "kitaosaka:NB" }),
              let hs = lines.firstIndex(where: { $0.id == "hanshin:HS" }) else { return XCTFail("lines") }
        lines[nb] = Self.line(lines[nb], depot: .measured(english: "Momoyamadai Depot"))
        lines[hs] = Self.line(lines[hs], depot: .surveyPending(candidate: "尼崎車庫"))
        XCTAssertEqual(KansaiWave3StockValidator.violations(lines: lines),
                       [.depotSiteMissing(line: "kitaosaka:NB", depot: "Momoyamadai Depot"),
                        .depotAlreadyMeasured(line: "hanshin:HS")])
    }

    private static func line(_ line: KansaiWave3StockLine, depot: KansaiWave3Depot) -> KansaiWave3StockLine {
        KansaiWave3StockLine(id: line.id, chinese: line.chinese, scope: line.scope, traction: line.traction, cars: line.cars,
                             fleet: line.fleet, standInKey: line.standInKey, depot: depot)
    }

    func testReusedAndPendingModels() {
        XCTAssertTrue(spec.reusedModelKeys.isSubset(of: Set(spec.modelTraction.keys)))
        XCTAssertEqual(spec.reusedModelKeys, [
            Map3DOsakaMetro30000.key, Map3DOsakaMetro400.key, Map3DOsakaMetro20.key, Map3DOsakaMetro22.key, Map3DOsakaMetro23.key,
            Map3DOsakaMetro25.key, Map3DOsakaMetro30000A.key, Map3DOsakaMetro66.key, Map3DKitaOsaka9000.key, Map3DKitaOsaka8000.key,
            Map3DHankyu2300.key, Map3DHankyu1300.key, Map3DHankyu1000.key, Map3DHankyu8000.key, Map3DHankyu9000.key,
            Map3DHanshin1000.key, Map3DHanshin5700.key, Map3DHanshin8000.key, Map3DKintetsu5820.key, Map3DKintetsu8A.key, Map3DKintetsu9020.key,
            Map3DJRWest207.key, Map3DJRWest321.key, Map3DJRWest223.key, Map3DJRWest225.key,
        ])
        // Every line now has a model of its own.
        XCTAssertEqual(spec.lines.filter { $0.standInKey != nil }.map(\.id), [])
        XCTAssertEqual(spec.pendingModels, [
        ])
        // Every Wave 3 train now has a model in the game.
        let pending = Set(spec.pendingModels)
        for name in ["阪神 1000 系", "阪神 5700 系", "阪神 8000 系", "大阪地鐵 30000 系", "大阪地鐵 30000A 系", "阪急 2300 系", "阪急 1300 系", "JR 223 系", "JR 225 系", "阪急 1000 系",
                     "阪急 8000 系", "阪急 9000 系", "大阪地鐵 400 系", "大阪地鐵 20 系", "大阪地鐵 22 系", "大阪地鐵 23 系", "大阪地鐵 25 系", "大阪地鐵 66 系",
                     "近鐵 8A 系", "近鐵 5820 系", "近鐵 9020 系", "北大阪急行 9000 形", "北大阪急行 8000 形", "JR 207 系", "JR 321 系"] {
            XCTAssertFalse(pending.contains(name), name)
        }
        XCTAssertEqual(spec.pendingModels.count, pending.count)
        // A line with no model of its own names a stand-in.
        for line in spec.lines where line.fleet.allSatisfy(\.isPending) {
            XCTAssertNotNil(line.standInKey, line.id)
        }
    }

    func testModelsToday() {
        // What `japanFormation` draws each line as on `main` today.
        let drawn = Dictionary(uniqueKeysWithValues: spec.lines.map { ($0.id, spec.drawnModelKeys(of: $0)) })
        XCTAssertEqual(drawn["kitaosaka:NB"], [Map3DKitaOsaka9000.key, Map3DOsakaMetro30000.key, Map3DKitaOsaka8000.key])
        XCTAssertEqual(drawn["hankyu:HKKB"], [Map3DHankyu1000.key, Map3DHankyu8000.key])
        XCTAssertEqual(drawn["hankyu:HKTB"], [Map3DHankyu1000.key, Map3DHankyu9000.key])
        XCTAssertEqual(drawn["osakametro:C"], [Map3DOsakaMetro400.key, Map3DOsakaMetro20.key, Map3DOsakaMetro30000A.key])
        for id in ["jrwest:H", "jrwest:HZ", "jrwest:G"] {
            XCTAssertEqual(drawn[id], [Map3DJRWest321.key, Map3DJRWest207.key], id)
        }
        XCTAssertEqual(drawn["hankyu:HK"], [Map3DHankyu2300.key, Map3DHankyu1300.key])
        XCTAssertEqual(drawn["osakametro:M"], [Map3DOsakaMetro30000.key, Map3DKitaOsaka9000.key])
        XCTAssertEqual(drawn["hanshin:HS"], [Map3DHanshin1000.key, Map3DHanshin5700.key, Map3DHanshin8000.key])
        // Decision 1755: Kintetsu's own stock on its line, and through
        // onto the Hanshin Namba Line (never the 8A there).
        XCTAssertEqual(drawn["hanshin:HSN"], [Map3DHanshin1000.key, Map3DKintetsu5820.key, Map3DKintetsu9020.key])
        XCTAssertEqual(drawn["kintetsu:A"], [Map3DKintetsu5820.key, Map3DKintetsu9020.key, Map3DKintetsu8A.key])
        XCTAssertEqual(drawn["osakametro:K"], [Map3DOsakaMetro66.key, Map3DHankyu1300.key])
        XCTAssertEqual(drawn["osakametro:T"], [Map3DOsakaMetro22.key])
        XCTAssertEqual(drawn["osakametro:Y"], [Map3DOsakaMetro23.key])
        XCTAssertEqual(drawn["osakametro:S"], [Map3DOsakaMetro25.key])
        XCTAssertEqual(spec.notYetDrawn, [])
        // Modelled, but not what the map draws on the line: the JR Kobe
        // Line's 223 and 225, and on Kintetsu's line Hanshin's 1000
        // (drawn on the Hanshin side only, decision 1755).
        XCTAssertEqual(spec.modelledButNotDrawn, [
            "osakametro:T": ["大阪地鐵 30000 系"],
            "jrwest:G": ["JR 223 系", "JR 225 系"],
            "kintetsu:A": ["阪神 1000 系"],
        ])
    }

    func testCarsMatchWhatTheMapDrawsToday() {
        for line in spec.lines {
            XCTAssertGreaterThan(line.cars, 0, line.id)
            guard let drawn = Map3DRealTrains.japanFormation(system: line.system, id: line.network, name: line.network),
                  !drawn.key.isEmpty else { continue }
            XCTAssertEqual(line.cars, drawn.cars, line.id)
            for key in spec.drawnModelKeys(of: line) {
                XCTAssertTrue(line.fleet.contains { $0.modelKey == key } || line.standInKey == key, "\(line.id): \(key)")
            }
        }
        XCTAssertEqual(spec.line("kitaosaka:NB")?.cars, Map3DKitaOsaka9000.cars)
        XCTAssertEqual(spec.line("osakametro:C")?.cars, Map3DOsakaMetro400.cars)
        XCTAssertEqual(spec.line("osakametro:T")?.cars, Map3DOsakaMetro22.cars)
        XCTAssertEqual(spec.line("osakametro:Y")?.cars, Map3DOsakaMetro23.cars)
        XCTAssertEqual(spec.line("osakametro:K")?.cars, Map3DOsakaMetro66.cars)
        XCTAssertEqual(spec.line("hankyu:HKKB")?.cars, Map3DHankyu1000.cars)
        XCTAssertEqual(spec.line("jrwest:G")?.cars, Map3DJRWest321.cars)
        XCTAssertEqual(spec.line("jrwest:G")?.cars, Map3DJRWest207.cars)
    }
}
