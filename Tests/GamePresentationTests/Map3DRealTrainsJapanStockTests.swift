import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1755: Japan's real lines drawn with the stock they really run,
/// all of it already modelled: Kintetsu's own trains on its Namba and Nara
/// Lines and through onto the Hanshin Namba Line, no retired 700 series on
/// the Sanyo and Tokaido Shinkansen, the Hakata side's runs by what each
/// run is, the 883 series' seven cars, and the MTR's 1,432 mm lines.
final class Map3DRealTrainsJapanStockTests: XCTestCase {
    private typealias Formation = Map3DRealTrains.Formation

    private func drawn(_ line: Formation, _ system: String, upTo count: Int = 300) -> [Formation] {
        (0..<count).map { Map3DRealTrains.formation(of: line, system: system, number: $0) }
    }

    func testKintetsuNambaNaraLineRunsKintetsuStock() throws {
        let line = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "kintetsu", id: "A", name: "A"))
        XCTAssertEqual(line.key, Map3DKintetsu5820.key)
        XCTAssertEqual(line.cars, 6)
        XCTAssertEqual(line.alternate, Map3DKintetsu9020.key)
        XCTAssertTrue(line.runsFollowTrainNumber)
        let kintetsuA: Formation = Map3DRealTrains.formation(of: line, system: "kintetsu", number: 4)
        XCTAssertEqual(kintetsuA, .init(key: Map3DKintetsu5820.key, cars: 6))
        XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "kintetsu", number: 3),
                       .init(key: Map3DKintetsu9020.key, cars: Map3DKintetsu9020.cars))
        XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "kintetsu", number: 2),
                       .init(key: Map3DKintetsu8A.key, cars: Map3DKintetsu8A.cars))
        let keys = Set(drawn(line, "kintetsu").map(\.key))
        XCTAssertEqual(keys, [Map3DKintetsu5820.key, Map3DKintetsu9020.key, Map3DKintetsu8A.key])
        XCTAssertFalse(keys.contains(Map3DHanshin1000.key))
        // Bought trains follow it by their own number.
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "kintetsu:A"), Map3DKintetsu5820.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "kintetsu:A", number: 1), Map3DKintetsu9020.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "kintetsu:A", number: 6), Map3DKintetsu8A.key)
    }

    func testHanshinNambaLineRunsKintetsuThroughTrainsButNever8A() throws {
        let line = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "hanshin", id: "HSN", name: "HSN"))
        XCTAssertEqual(line.key, Map3DHanshin1000.key)
        XCTAssertEqual(line.cars, 6)
        XCTAssertEqual(line.alternate, Map3DKintetsu5820.key)
        let keys = Set(drawn(line, "hanshin").map(\.key))
        XCTAssertEqual(keys, [Map3DHanshin1000.key, Map3DKintetsu5820.key, Map3DKintetsu9020.key])
        XCTAssertFalse(keys.contains(Map3DKintetsu8A.key), "the 8A has no equipment for Hanshin")
        // Every set drawn on either line is one the line's fleet lists.
        for id in ["kintetsu:A", "hanshin:HSN"] {
            let spec = try XCTUnwrap(KansaiWave3RollingStockSpec.line(id))
            let fleet = Set(spec.fleet.compactMap(\.modelKey))
            XCTAssertTrue(Set(KansaiWave3RollingStockSpec.drawnModelKeys(of: spec)).isSubset(of: fleet), id)
            for key in spec.fleet.compactMap(\.modelKey) {
                XCTAssertEqual(KansaiWave3StockValidator.violations(dispatching: key, onto: id), [], "\(id) \(key)")
            }
        }
    }

    func testNoShinkansenLineDrawsTheRetired700Series() throws {
        for (system, id) in [("tokaidoshinkansen", "TK"), ("tokaidoshinkansen", "THROUGH"),
                             ("sanyoshinkansen", "SYK"), ("sanyoshinkansen", "SY")] {
            let line = try XCTUnwrap(Map3DRealTrains.japanFormation(system: system, id: id, name: id))
            XCTAssertEqual(line.key, Map3DN700S.key, id)
            XCTAssertEqual(line.cars, 16, id)
            XCTAssertEqual(line.alternate, Map3DN700A.key, id)
            for formation in drawn(line, system) {
                XCTAssertNotEqual(formation.key, Map3DSeries700.key, id)
                XCTAssertNotEqual(formation.key, Map3DN700ST.key, id)
                if formation.key == Map3DN700S.key || formation.key == Map3DN700A.key { XCTAssertEqual(formation.cars, 16, id) }
            }
            XCTAssertEqual(RealLineStock.setKey(ofRealLine: "\(system):\(id)", number: 0), Map3DN700S.key, id)
            XCTAssertEqual(RealLineStock.setKey(ofRealLine: "\(system):\(id)", number: 1), Map3DN700A.key, id)
        }
        // Still in the garage and showcase.
        XCTAssertNotNil(Map3DTrainSet.byKey[Map3DSeries700.key])
    }

    /// The Hakata side's runs, against the timetable they are the runs of:
    /// the Kodama (every station) the 500 series, the faster run calling at
    /// Tokuyama Kyushu's N700, the other the N700S.
    func testSanyoHakataSideRunsMatchTheirTimetable() throws {
        let url = Map3DRealTrainsTests.resources.appendingPathComponent("MapPacks/fukuoka/sanyoshinkansen_times.json")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let lines = try XCTUnwrap(root["lines"] as? [String: Any])
        let sy = try XCTUnwrap(lines["SY"] as? [String: Any])
        let sets = try XCTUnwrap(sy["sets"] as? [String: [[Int]]])
        XCTAssertEqual(sets.count, 1)
        let trips = try XCTUnwrap(sets.values.first)
        XCTAssertEqual(trips.count, 98)
        let tokuyama = 5
        let line = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "sanyoshinkansen", id: "SY", name: "SY"))
        var seen: Set<String> = []
        for (index, trip) in trips.enumerated() {
            let stops = stride(from: 0, to: trip.count, by: 2).map { trip[$0] }
            let expected: Formation = stops.count == 7 ? .init(key: Map3DShinkansen500.key, cars: Map3DShinkansen500.cars)
                : stops.contains(tokuyama) ? .init(key: Map3DKyushuN700.key, cars: Map3DKyushuN700.cars)
                : .init(key: index % 2 != 0 ? Map3DN700A.key : Map3DN700S.key, cars: 16)
            XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "sanyoshinkansen", place: "每日#\(index)"), expected, "run \(index)")
            XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "sanyoshinkansen", place: "-每日#E\(index)"), expected, "run \(index)")
            seen.insert(expected.key)
        }
        XCTAssertEqual(seen, [Map3DShinkansen500.key, Map3DKyushuN700.key, Map3DN700S.key, Map3DN700A.key])
        XCTAssertFalse(line.runsFollowTrainNumber)
    }

    func testKyushu883RunsItsSevenCarsOnTheNippoLine() throws {
        let line = try XCTUnwrap(Map3DRealTrains.japanFormation(system: "jrkyushu", id: "NP", name: "NP"))
        XCTAssertEqual(line.alternate, Map3DKyushu883.key)
        XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "jrkyushu", number: 1), .init(key: Map3DKyushu883.key, cars: 7))
        XCTAssertEqual(Map3DRealTrains.formation(of: line, system: "jrkyushu", number: 2), .init(key: Map3DKyushu885.key, cars: 6))
        XCTAssertEqual(Map3DKyushu883.cars, 7)
        XCTAssertEqual(Map3DModelPack.standard.layout(forType: Map3DKyushu883.key, count: 7)?.count, 7)
    }

    func testAppearanceOptionsFollowTheNewStock() throws {
        let hanshin = try XCTUnwrap(TrainAppearanceOverrideRegistry.option(id: "kansai.commuter.series1000"))
        XCTAssertFalse(hanshin.allSourceRealLineIDs.contains("kintetsu:A"))
        XCTAssertTrue(hanshin.allSourceRealLineIDs.contains("hanshin:HSN"))
        let kintetsu = try XCTUnwrap(TrainAppearanceOverrideRegistry.option(id: "kansai.commuter.series5820"))
        XCTAssertEqual(kintetsu.trainSetKey, Map3DKintetsu5820.key)
        XCTAssertEqual(kintetsu.allSourceRealLineIDs, ["kintetsu:A"])
        XCTAssertEqual(kintetsu.formation.standardCarCount, 6)
        XCTAssertEqual(TrainAppearanceOverrideEngine.catalogIntegrityIssues(), [])
        // The MTR's gauges: 1,432 mm but on the former KCR lines.
        let gauges = Dictionary(uniqueKeysWithValues: TrainAppearanceOverrideRegistry.options(in: .hongKong)
            .flatMap { option in option.allSourceRealLineIDs.map { ($0, option.formation.gaugeMillimeters) } })
        for id in ["hkmtr:AEL", "hkmtr:TCL", "hkmtr:DRL", "hkmtr:TWL", "hkmtr:ISL", "hkmtr:KTL", "hkmtr:TKL"] {
            XCTAssertEqual(gauges[id], 1432, id)
        }
        for id in ["hkmtr:EAL", "hkmtr:TML"] {
            XCTAssertEqual(gauges[id], 1435, id)
        }
    }
}
