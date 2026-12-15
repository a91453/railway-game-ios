import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1575: ``NagoyaWave2NetworkGaugeSpec`` and
/// ``NagoyaWave2NetworkGaugeEngine``: the seven 1,067 mm Wave 2 lines, the
/// subway's split by line code, the 2,750 mm tunnel guard against JR's wide
/// cars, the same-gauge-other-supply guard, the unwired Takayama line, the
/// through-running junctions, the twelve scenarios, the sixteen standard
/// cases, the fact ledger and the digest the audit pins.
final class NagoyaWave2NetworkGaugeTests: XCTestCase {
    private typealias Spec = NagoyaWave2NetworkGaugeSpec
    private typealias Engine = NagoyaWave2NetworkGaugeEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let subwaySTK = ["nagoyasubway:S", "nagoyasubway:T", "nagoyasubway:K"]

    private func stock(_ key: String, file: StaticString = #filePath, line: UInt = #line) throws -> NagoyaWave2RollingStock {
        try XCTUnwrap(Engine.train(key), "no train " + key, file: file, line: line)
    }

    private func envelope(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> NagoyaWave2LineEnvelope {
        try XCTUnwrap(Engine.envelope(id), "no line " + id, file: file, line: line)
    }

    private func codes(_ blockers: [NagoyaWave2DispatchBlocker]) -> [String] {
        blockers.map { blocker in blocker.code }
    }

    // MARK: - The seven lines

    func testWave2HasSevenLinesAllOnCapeGauge() {
        XCTAssertEqual(Spec.lines.map { item in item.id }, [
            "nagoyasubway:S", "nagoyasubway:T", "nagoyasubway:K", "meitetsu:NH", "meitetsu:IY", "jrcentral:CJ", "jrcentral:CG",
        ])
        for item in Spec.lines {
            XCTAssertEqual(item.traction.gaugeMm, 1_067, item.id)
        }
        XCTAssertEqual(Set(Spec.lines.map { item in item.id }).count, 7)
        XCTAssertEqual(Spec.lines.map { item in item.lengthTenthKm }, [191, 204, 8, 998, 268, 599, 1_892])
        XCTAssertEqual(Spec.lines.map { item in item.stationCount }, [21, 20, 2, 60, 17, 18, nil])
    }

    func testTheTakayamaLineIsWhollyUnwired() throws {
        let cg = try XCTUnwrap(Spec.lines.first { item in item.id == "jrcentral:CG" })
        XCTAssertEqual(cg.traction, .capeNonelectrified)
        XCTAssertEqual(cg.traction.volts, 0)
        XCTAssertEqual(cg.traction.collection, .none)
        for item in Spec.lines where item.id != "jrcentral:CG" {
            XCTAssertEqual(item.traction, .capeDc1500Overhead, item.id)
        }
    }

    // MARK: - The subway's split by line code

    func testLineCodesParse() {
        XCTAssertEqual(NagoyaWave2LineCode.parse("nagoyasubway:S"), NagoyaWave2LineCode(operatorKey: "nagoyasubway", code: "S"))
        XCTAssertNil(NagoyaWave2LineCode.parse("nagoyasubway"))
        XCTAssertNil(NagoyaWave2LineCode.parse(":S"))
        XCTAssertNil(NagoyaWave2LineCode.parse("nagoyasubway:"))
        XCTAssertNil(NagoyaWave2LineCode.parse("a:b:c"))
    }

    func testTheSubwayIsNeverOneGauge() {
        for code in ["H", "M", "E"] {
            let traction = Engine.subwayTraction(forCode: code)
            XCTAssertEqual(traction, .standardDc600ThirdRail, code)
            XCTAssertEqual(traction?.gaugeMm, 1_435, code)
            XCTAssertEqual(traction?.volts, 600, code)
            XCTAssertEqual(traction?.collection, .thirdRail, code)
            XCTAssertEqual(Engine.traction(ofLine: "nagoyasubway:" + code), .standardDc600ThirdRail, code)
        }
        for code in ["S", "T", "K"] {
            let traction = Engine.subwayTraction(forCode: code)
            XCTAssertEqual(traction, .capeDc1500Overhead, code)
            XCTAssertEqual(traction?.gaugeMm, 1_067, code)
            XCTAssertEqual(traction?.volts, 1_500, code)
            XCTAssertEqual(traction?.collection, .overhead, code)
            XCTAssertEqual(Engine.traction(ofLine: "nagoyasubway:" + code), .capeDc1500Overhead, code)
        }
        XCTAssertNil(Engine.subwayTraction(forCode: "Z"))
        XCTAssertEqual(Engine.gauges(ofOperator: "nagoyasubway"), [1_067, 1_435])
        XCTAssertEqual(Engine.gauges(ofOperator: "meitetsu"), [1_067])
        XCTAssertEqual(Engine.gauges(ofOperator: "kintetsu"), [1_435])
        // Every subway row of the tables agrees with the code table.
        for item in Engine.envelopes {
            guard let parsed = NagoyaWave2LineCode.parse(item.id), parsed.operatorKey == Spec.subwayOperator else { continue }
            XCTAssertEqual(Engine.subwayTraction(forCode: parsed.code), item.traction, item.id)
            XCTAssertTrue(item.combustionBan, item.id)
        }
    }

    // MARK: - The loading-gauge guard

    func testJRWideBodiesAreRefusedFromTheSubwayTunnelsThoughGaugeAndPowerMatch() throws {
        for key in ["jrcentral-313", "jrcentral-315"] {
            let train = try stock(key)
            XCTAssertEqual(train.widthMm, 2_978)
            for id in Self.subwaySTK {
                let line = try envelope(id)
                XCTAssertEqual(line.maxCarWidthMm, Spec.subwayTunnelMaxWidthMm)
                let cars = try XCTUnwrap(line.allowedCars.first)
                let found = codes(Engine.dispatchBlockers(train: train, line: line, cars: cars))
                XCTAssertFalse(found.contains("gauge"), id)
                XCTAssertFalse(found.contains { code in code.hasPrefix("traction:") }, id)
                XCTAssertTrue(found.contains("width:228"), key + " on " + id + ": " + found.joined(separator: ";"))
            }
            // The same train is welcome on the JR line itself.
            let cj = try envelope("jrcentral:CJ")
            XCTAssertEqual(Engine.dispatchBlockers(train: train, line: cj, cars: 4), [])
        }
    }

    func testSubwayAndMeitetsuThroughStockFitsTheTunnels() throws {
        for key in ["nagoyasubway-6000", "nagoyasubway-n3000", "nagoyasubway-7000", "meitetsu-100-200", "meitetsu-300"] {
            let train = try stock(key)
            XCTAssertLessThanOrEqual(train.widthMm, Spec.subwayTunnelMaxWidthMm, key)
            XCTAssertEqual(train.gaugeMm, 1_067, key)
            XCTAssertEqual(train.propulsion, .dc1500Pantograph, key)
        }
        let s6000 = try stock("nagoyasubway-6000")
        XCTAssertEqual([s6000.lengthMm, s6000.widthMm, s6000.heightMm, s6000.doors, s6000.pantographs], [20_000, 2_746, 4_140, 4, 3])
        let n3000 = try stock("nagoyasubway-n3000")
        XCTAssertEqual([n3000.lengthMm, n3000.widthMm, n3000.heightMm, n3000.doors, n3000.pantographs], [20_000, 2_746, 4_067, 4, 3])
    }

    // MARK: - Same gauge, other supply

    func testSameGaugeOtherSupplyStaysApart() throws {
        let kintetsu = try stock("kintetsu-nagoya-commuter")
        let n1000 = try stock("nagoyasubway-n1000")
        for id in ["nagoyasubway:H", "nagoyasubway:M", "nagoyasubway:E"] {
            let found = codes(Engine.dispatchBlockers(train: kintetsu, line: try envelope(id), cars: 6))
            XCTAssertFalse(found.contains("gauge"), id)
            XCTAssertTrue(found.contains("traction:volts"), id)
            XCTAssertTrue(found.contains("traction:collection"), id)
        }
        let found = codes(Engine.dispatchBlockers(train: n1000, line: try envelope("kintetsu:E"), cars: 6))
        XCTAssertEqual(found, ["traction:volts", "traction:collection"])
        // A 1,067 mm subway train on a 1,435 mm line fails on every count.
        let n3000 = try stock("nagoyasubway-n3000")
        XCTAssertEqual(
            codes(Engine.dispatchBlockers(train: n3000, line: try envelope("nagoyasubway:H"), cars: 6)),
            ["gauge", "traction:volts", "traction:collection", "width:196"]
        )
    }

    // MARK: - Unwired line, fuel in tunnels

    func testTheUnwiredLineTakesOnlyTrainsThatCarryTheirPower() throws {
        let cg = try envelope("jrcentral:CG")
        for key in ["jrcentral-hc85", "jrcentral-kiha25", "jrcentral-kiha75"] {
            let train = try stock(key)
            XCTAssertTrue(train.propulsion.burnsFuel, key)
            XCTAssertEqual(Engine.dispatchBlockers(train: train, line: cg, cars: 2), [], key)
        }
        for key in ["jrcentral-313", "jrcentral-315"] {
            let train = try stock(key)
            let cars = try XCTUnwrap(train.formations.first { cars in cg.allowedCars.contains(cars) })
            XCTAssertEqual(codes(Engine.dispatchBlockers(train: train, line: cg, cars: cars)), ["traction:noWire"], key)
        }
        XCTAssertEqual(try stock("jrcentral-hc85").pantographs, 0)
    }

    func testFuelIsRefusedInSubwayTunnelsButNotUnderOpenWire() throws {
        let kiha75 = try stock("jrcentral-kiha75")
        for id in Self.subwaySTK {
            XCTAssertTrue(codes(Engine.dispatchBlockers(train: kiha75, line: try envelope(id), cars: 4)).contains("traction:combustion"), id)
        }
        XCTAssertEqual(Engine.dispatchBlockers(train: kiha75, line: try envelope("jrcentral:CJ"), cars: 4), [])
    }

    func testFormationsAreCheckedAgainstLineAndTrain() throws {
        let n3000 = try stock("nagoyasubway-n3000")
        XCTAssertEqual(codes(Engine.dispatchBlockers(train: n3000, line: try envelope("nagoyasubway:T"), cars: 8)), ["formationLine:8", "formationTrain:8"])
        XCTAssertEqual(codes(Engine.dispatchBlockers(train: n3000, line: try envelope("nagoyasubway:S"), cars: 5)), ["formationTrain:5"])
        XCTAssertEqual(Engine.dispatchBlockers(train: n3000, line: try envelope("nagoyasubway:T"), cars: 6), [])
    }

    // MARK: - Through running

    func testThroughRunningNeedsAJunction() {
        XCTAssertTrue(Engine.hasJunction("meitetsu:IY", "nagoyasubway:T"))
        XCTAssertTrue(Engine.hasJunction("nagoyasubway:K", "meitetsu:KM"))
        XCTAssertTrue(Engine.hasJunction("jrcentral:CG", "jrcentral:CA"))
        XCTAssertFalse(Engine.hasJunction("nagoyasubway:S", "meitetsu:IY"))
        XCTAssertEqual(
            Engine.throughVerdict(legs: ["nagoyasubway:S", "meitetsu:IY"], trainKey: "nagoyasubway-6000", cars: 5).code,
            "rejected:junction:nagoyasubway:S~meitetsu:IY;meitetsu:IY/formationLine:5"
        )
        XCTAssertEqual(Engine.throughVerdict(legs: ["nowhere:X"], trainKey: "nagoyasubway-6000", cars: 5).code, "rejected:unknownLine:nowhere:X")
        XCTAssertEqual(Engine.throughVerdict(legs: ["nagoyasubway:S"], trainKey: "ghost", cars: 5).code, "rejected:unknownTrain:ghost")
        XCTAssertEqual(Engine.throughVerdict(legs: [], trainKey: "nagoyasubway-6000", cars: 5).code, "rejected:noLegs")
    }

    func testTheTwelveScenariosGiveTheirVerdicts() {
        XCTAssertEqual(Spec.scenarios.count, 12)
        XCTAssertEqual(Set(Spec.scenarios.map { scenario in scenario.id }).count, 12)
        let verdicts = Engine.scenarioVerdicts()
        for (scenario, row) in zip(Spec.scenarios, verdicts) {
            XCTAssertEqual(row.id, scenario.id)
            XCTAssertEqual(row.verdict.code, scenario.expected, scenario.id)
        }
        XCTAssertEqual(verdicts.filter { row in row.verdict.accepted }.count, 6)
    }

    // MARK: - Standard cases and arithmetic

    func testHeadwaysRoundHalfUpInTenthsOfAMinute() {
        XCTAssertEqual(Engine.headwayTenthMin(tph: 13), 46)
        XCTAssertEqual(Engine.headwayTenthMin(tph: 7), 86)
        XCTAssertEqual(Engine.headwayTenthMin(tph: 6), 100)
        XCTAssertEqual(Engine.headwayTenthMin(tph: 11), 55)
        XCTAssertEqual(Engine.headwayTenthMin(tph: 16), 38)
        XCTAssertEqual(Engine.averageSpacingMetres(lengthTenthKm: 204, stations: 20), 1_073)
    }

    func testTheSixteenStandardCases() {
        let got = Engine.standardCases()
        XCTAssertEqual(got.count, 16)
        XCTAssertEqual(got, Engine.expectedStandardCases)
    }

    // MARK: - The fact ledger

    func testEveryMissingValueHasAPendingRow() {
        XCTAssertEqual(Set(Spec.facts.map { fact in fact.key }).count, Spec.facts.count)
        for evidence in NagoyaWave2Evidence.allCases {
            XCTAssertTrue(Spec.facts.contains { fact in fact.evidence == evidence }, evidence.rawValue)
        }
        for item in Spec.lines {
            if item.stationCount == nil { XCTAssertTrue(Spec.isPending("line." + item.id + ".stationCount"), item.id) }
            if item.offpeakTph == nil { XCTAssertTrue(Spec.isPending("line." + item.id + ".offpeakTph"), item.id) }
            if item.maxKmh == nil { XCTAssertTrue(Spec.isPending("line." + item.id + ".maxKmh"), item.id) }
        }
        for item in Spec.rollingStock where item.lengthMm == nil || item.heightMm == nil || item.doors == nil {
            XCTAssertTrue(Spec.isPending("train." + item.key + ".dimensions"), item.key)
        }
        XCTAssertEqual(Spec.pendingItems.count, 48)
        XCTAssertFalse(Spec.isPending("train.jrcentral-313.widthMm"), "the 2,978 mm width is sourced")
    }

    // MARK: - Digest

    func testFNV1a64KnownValues() {
        XCTAssertEqual(Engine.fnv1a64(""), 0xCBF2_9CE4_8422_2325)
        XCTAssertEqual(Engine.fnv1a64("a"), 0xAF63_DC4C_8601_EC8C)
        XCTAssertEqual(Engine.hex(0xA), "000000000000000A")
    }

    func testTheDigestIsPinnedHereAndInTheAudit() throws {
        XCTAssertEqual(Engine.digest(), Engine.canonicalDigest, "digest 0x" + Engine.hex(Engine.digest()))
        let audit = Self.root.appendingPathComponent("tools/nagoya-map/nagoya_wave2_network_gauge_audit.py")
        let text = try String(contentsOf: audit, encoding: .utf8)
        XCTAssertTrue(text.contains("DIGEST_PINNED = 0x" + Engine.hex(Engine.canonicalDigest)), "the audit pins another digest")
        let lines = Engine.canonicalLines()
        XCTAssertEqual(lines.first, "decision|1575|NAGOYA-WAVE2-NETWORK-GAUGE-SPEC")
        XCTAssertTrue(lines.contains("line|nagoyasubway:S|capeDc1500Overhead|1067|1500|191|21|吹上→今池:13:5|6|75|2750|5|1"))
    }
}
