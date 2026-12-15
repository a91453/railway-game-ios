import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1577: ``BlueprintMultilineDraftSpec`` and
/// ``BlueprintMultilineDraftEngine``: the seven-tier elevation ladder times
/// the water crossing times the track count, land, buildings, stations and
/// crossovers; the blueprint checks; the atomic commit gate with its reserve
/// buffer, phases and zero-fee undo; the ridership and payback estimate; the
/// twelve scenarios, the sixteen standard cases, the fact ledger and the
/// digest the audit pins.
final class BlueprintMultilineDraftTests: XCTestCase {
    private typealias Spec = BlueprintMultilineDraftSpec
    private typealias Engine = BlueprintMultilineDraftEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func station(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> BlueprintMultilineDraftStation {
        try XCTUnwrap(Spec.stations.first { item in item.id == id }, "no station " + id, file: file, line: line)
    }

    private func line(_ id: String, file: StaticString = #filePath, line number: UInt = #line) throws -> BlueprintMultilineDraftLine {
        try XCTUnwrap(Spec.lines.first { item in item.id == id }, "no line " + id, file: file, line: number)
    }

    private func draft(_ stations: [String], _ lines: [String]) throws -> BlueprintMultilineDraft {
        try BlueprintMultilineDraft(stations: stations.map { id in try station(id) }, lines: lines.map { id in try line(id) })
    }

    private func scenario(_ id: String) throws -> BlueprintMultilineDraftScenario {
        try XCTUnwrap(Spec.scenarios.first { item in item.id == id }, "no scenario " + id)
    }

    private func verdict(_ id: String) throws -> BlueprintMultilineDraftVerdict {
        try XCTUnwrap(Engine.verdict(scenario(id)), "scenario " + id + " names something unknown")
    }

    private func codes(_ issues: [BlueprintMultilineDraftIssue]) -> [String] {
        issues.map { item in item.code }
    }

    // MARK: - The ladder and the multipliers

    func testTheLadderHasSevenTiersFromDeepTunnelToHighViaduct() {
        XCTAssertEqual(BlueprintMultilineDraftElevationTier.allCases.map { item in item.rawValue }, [
            "deepTunnel", "cutAndCover", "cutting", "atGrade", "embankment", "viaduct", "highViaduct",
        ])
        XCTAssertEqual(BlueprintMultilineDraftElevationTier.allCases.map { item in item.tier }, [-3, -2, -1, 0, 1, 2, 3])
        XCTAssertEqual(BlueprintMultilineDraftElevationTier.allCases.map { item in item.baseCreditsPerMeter }, [
            180_000, 115_000, 52_000, 30_000, 41_000, 86_000, 132_000,
        ])
        let cheapest = BlueprintMultilineDraftElevationTier.allCases.min { a, b in a.baseCreditsPerMeter < b.baseCreditsPerMeter }
        XCTAssertEqual(cheapest, .atGrade)
    }

    func testTheWaterAndTrackMultipliers() {
        XCTAssertEqual(BlueprintMultilineDraftWaterCrossing.allCases.map { item in item.permille }, [1_000, 1_650, 2_600, 3_100])
        XCTAssertEqual(BlueprintMultilineDraftTrackCount.allCases.map { item in item.permille }, [1_000, 1_750, 3_150])
        XCTAssertEqual(BlueprintMultilineDraftTrackCount.allCases.map { item in item.tracks }, [1, 2, 4])
    }

    func testEachWaterCrossingStandsOnlyOnItsTiers() {
        XCTAssertEqual(BlueprintMultilineDraftWaterCrossing.none.allowedTiers, BlueprintMultilineDraftElevationTier.allCases)
        XCTAssertEqual(BlueprintMultilineDraftWaterCrossing.riverBridge.allowedTiers, [.embankment, .viaduct, .highViaduct])
        XCTAssertEqual(BlueprintMultilineDraftWaterCrossing.baySeaBridge.allowedTiers, [.viaduct, .highViaduct])
        XCTAssertEqual(BlueprintMultilineDraftWaterCrossing.underwaterShieldTunnel.allowedTiers, [.deepTunnel])
    }

    func testASegmentCostRoundsHalfUp() {
        // 7 m × 41,000 × 1,650 × 1,750 / 1,000,000 = 828,712.5.
        let piece = BlueprintMultilineDraftSegment(meters: 7, tier: .embankment, water: .riverBridge, tracks: .double, land: .none, demolishedBuildings: 0)
        XCTAssertEqual(Engine.trackCredits(piece), 828_713)
        XCTAssertEqual(Engine.roundDiv(5, 10), 1)
        XCTAssertEqual(Engine.roundDiv(4, 10), 0)
        XCTAssertEqual(Engine.ceilDiv(10, 5), 2)
        XCTAssertEqual(Engine.ceilDiv(11, 5), 3)
    }

    func testTheLandUnderATunnelIsNotBought() {
        let tunnel = BlueprintMultilineDraftSegment(meters: 2_000, tier: .deepTunnel, water: .none, tracks: .double, land: .urban, demolishedBuildings: 0)
        let cutting = BlueprintMultilineDraftSegment(meters: 2_000, tier: .cutAndCover, water: .none, tracks: .double, land: .urban, demolishedBuildings: 0)
        XCTAssertEqual(Engine.landCredits(tunnel), 0)
        XCTAssertEqual(Engine.landCredits(cutting), 227_500_000)
    }

    // MARK: - The sixteen standard cases

    func testTheSixteenStandardCases() {
        let cases = Engine.standardCases()
        XCTAssertEqual(cases.count, 16)
        XCTAssertEqual(cases.map { item in item.name + "=" + String(item.value) }, [
            "track.atGrade.1000m.dry.single=30000000",
            "track.deepTunnel.1000m.dry.double=315000000",
            "track.highViaduct.1000m.baySea.quadruple=1081080000",
            "track.deepTunnel.1000m.underwater.double=976500000",
            "ladder.deepTunnelOverAtGrade.permille=6000",
            "ladder.maxStack.permille=9765",
            "track.embankment.7m.river.double.roundsHalfUp=828713",
            "land.viaduct.1000m.urban.double=45500000",
            "station.underground.4platforms=1220000000",
            "funds.headroom=5500000000",
            "payback.ceil.1000000001over1000000=1001",
            "route.catalogueL1toL6.meters=31400",
            "fullNetwork.total.equalsParts=0",
            "fullNetwork.ridersPerDay=118620",
            "fullNetwork.tripMeters=2354",
            "fullNetwork.undoFee=0",
        ])
        XCTAssertEqual(cases.filter { item in item.category == .exactMath }.count, 6)
        XCTAssertEqual(cases.filter { item in item.category == .gameDefault }.count, 10)
    }

    // MARK: - The twelve scenarios

    func testTheTwelveScenariosGiveTheirVerdicts() throws {
        XCTAssertEqual(Spec.scenarios.count, 12)
        XCTAssertEqual(Set(Spec.scenarios.map { item in item.id }).count, 12)
        for item in Spec.scenarios {
            let result = try XCTUnwrap(Engine.verdict(item), item.id)
            XCTAssertEqual(result.codes, item.expected, item.id)
        }
        XCTAssertEqual(Spec.scenarios.filter { item in item.expected == ["approved"] }.count, 4)
    }

    func testThePhaseOneCoreAndTheFullNetwork() throws {
        let core = try verdict("phase1Core")
        XCTAssertEqual(core.cost.lineIDs, ["L1", "L2", "L4"])
        XCTAssertEqual(core.cost.totalCredits, 12_087_587_500)
        XCTAssertEqual(core.cost.stationCount, 7)
        XCTAssertEqual(core.estimate.paybackDays, 6_907)
        XCTAssertEqual(core.warnings, [])

        let full = try verdict("fullNetworkOnCredit")
        XCTAssertEqual(full.cost.totalCredits, 23_234_757_500)
        XCTAssertEqual(full.cost.stationCount, 9)
        XCTAssertEqual(full.estimate.ridersPerDay, 118_620)
        XCTAssertEqual(full.warnings.map { item in item.code }, ["drawsCredit:3234757500", "slowPayback:13767"])
        XCTAssertEqual(full.ledgerAfter.cashCredits, 0)
        XCTAssertEqual(full.ledgerAfter.creditDrawnCredits, 4_234_757_500)
    }

    func testPhaseTwoAfterPhaseOnePaysOnlyWhatPhaseOneDidNotBuild() throws {
        let later = try verdict("phase2AfterPhase1")
        XCTAssertEqual(later.cost.lineIDs, ["L3", "L5", "L6"])
        XCTAssertEqual(later.cost.stationCount, 2, "only S06 and S08 are new")
        XCTAssertEqual(later.cost.stationCredits, 1_520_000_000)
        XCTAssertEqual(later.cost.totalCredits, 11_147_170_000)
        let core = try verdict("phase1Core")
        let full = try verdict("fullNetworkOnCredit")
        XCTAssertEqual(core.cost.totalCredits + later.cost.totalCredits, full.cost.totalCredits, "the two phases add up to the whole")
    }

    func testASharedSegmentIsPaidOnce() throws {
        let trunk = try line("L4")
        let shuttle = BlueprintMultilineDraftLine(id: "LX", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase1, stationIDs: ["S04", "S07"], segments: [trunk.segments[0]])
        let stations = try ["S04", "S07", "S09"].map { id in try station(id) }
        let alone = Engine.cost(BlueprintMultilineDraft(stations: stations, lines: [trunk]), selection: .allPhases)
        let shared = Engine.cost(BlueprintMultilineDraft(stations: stations, lines: [trunk, shuttle]), selection: .allPhases)
        XCTAssertEqual(shared.totalCredits, alone.totalCredits)
        XCTAssertEqual(Engine.issues(BlueprintMultilineDraft(stations: stations, lines: [trunk, shuttle]), selection: .allPhases), [])
    }

    func testTheTotalIsTheSumOfItsPartsInEveryScenario() throws {
        for item in Spec.scenarios {
            let cost = try verdict(item.id).cost
            XCTAssertEqual(cost.totalCredits, cost.trackCredits + cost.landCredits + cost.buildingCredits + cost.stationCredits + cost.crossoverCredits, item.id)
        }
    }

    // MARK: - The gate

    func testTheReserveBufferIsNeverSpent() throws {
        let breached = try verdict("reserveBreached")
        XCTAssertEqual(breached.codes, ["reserveBreached:587587500"])
        let item = try scenario("reserveBreached")
        let lowered = BlueprintMultilineDraftLedger(
            cashCredits: item.ledger.cashCredits, creditLimitCredits: item.ledger.creditLimitCredits,
            creditDrawnCredits: 0, reserveBufferCredits: item.ledger.reserveBufferCredits - 587_587_500
        )
        let exact = Engine.commit(try draft(item.stationIDs, item.lineIDs), ledger: lowered, selection: item.selection)
        XCTAssertTrue(exact.isApproved, "spending down to the reserve, not into it, is allowed")
        let after = exact.ledgerAfter
        XCTAssertEqual(after.cashCredits + after.creditLimitCredits - after.creditDrawnCredits, lowered.reserveBufferCredits)
    }

    func testABlockedCommitLeavesTheLedgerAsItWas() throws {
        for item in Spec.scenarios where item.expected != ["approved"] {
            let result = try verdict(item.id)
            XCTAssertFalse(result.isApproved, item.id)
            XCTAssertEqual(result.ledgerAfter, item.ledger, item.id)
            XCTAssertNil(result.receipt, item.id)
            XCTAssertEqual(result.warnings, [], item.id)
        }
        XCTAssertEqual(try verdict("shortOfFunds").codes, ["insufficientFunds:2587587500"])
    }

    func testCashIsSpentBeforeCredit() throws {
        let core = try verdict("phase1Core")
        let receipt = try XCTUnwrap(core.receipt)
        XCTAssertEqual(receipt.creditDrawnCredits, 0)
        XCTAssertEqual(receipt.cashSpentCredits, 12_087_587_500)
        let full = try XCTUnwrap(try verdict("fullNetworkOnCredit").receipt)
        XCTAssertEqual(full.cashSpentCredits, 20_000_000_000)
        XCTAssertEqual(full.creditDrawnCredits, 3_234_757_500)
        XCTAssertEqual(full.cashSpentCredits + full.creditDrawnCredits, full.chargedCredits)
    }

    func testUndoRestoresTheLedgerExactlyWithNoFee() throws {
        XCTAssertEqual(Spec.undoFeeCredits, 0)
        for item in Spec.scenarios where item.expected == ["approved"] {
            let result = try verdict(item.id)
            let receipt = try XCTUnwrap(result.receipt, item.id)
            XCTAssertEqual(Engine.undo(receipt, current: result.ledgerAfter), .restored(item.ledger), item.id)
            let moved = BlueprintMultilineDraftLedger(
                cashCredits: result.ledgerAfter.cashCredits + 1, creditLimitCredits: result.ledgerAfter.creditLimitCredits,
                creditDrawnCredits: result.ledgerAfter.creditDrawnCredits, reserveBufferCredits: result.ledgerAfter.reserveBufferCredits
            )
            XCTAssertEqual(Engine.undo(receipt, current: moved), .stale, item.id)
        }
    }

    // MARK: - The checks the scenarios do not reach

    func testAnIllegalGaugeAnUnanchoredGroupAndAnEmptyPhase() throws {
        XCTAssertEqual(codes(Engine.issues(try draft(["S04", "S07", "S08", "S09"], ["L4", "L11"]), selection: .allPhases)), ["illegalGauge:L11:1000"])
        XCTAssertEqual(codes(Engine.issues(try draft(["S01", "S02", "S04", "S07", "S08"], ["L1", "L5"]), selection: .allPhases)), ["unanchored:S07"])
        XCTAssertEqual(codes(Engine.issues(try draft(["S07", "S08"], ["L5"]), selection: .phase1Only)), ["emptySelection"])
        XCTAssertEqual(codes(Engine.issues(try draft(["S01", "S02"], ["L1"]), selection: .allPhases)), ["unknownStation:L1:S04"])
    }

    func testPhaseOneMustStandOnItsOwn() throws {
        // L1 (Phase 1) and L5 (Phase 2) only meet through L4 (Phase 1): fine
        // whole, and fine for Phase 1 alone, which is L1 and L4.
        let whole = try draft(["S01", "S02", "S04", "S07", "S08", "S09"], ["L1", "L4", "L5"])
        XCTAssertEqual(Engine.issues(whole, selection: .allPhases), [])
        XCTAssertEqual(Engine.issues(whole, selection: .phase1Only), [])
        XCTAssertEqual(Engine.components(Engine.builtLines(whole, .phase1Only)).count, 1)
    }

    func testMalformedLines() throws {
        let s04 = try station("S04")
        let s07 = try station("S07")
        let piece = BlueprintMultilineDraftSegment(meters: 0, tier: .atGrade, water: .none, tracks: .single, land: .rural, demolishedBuildings: 0)
        let bad = BlueprintMultilineDraftLine(
            id: "LB", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase1, stationIDs: ["S04", "S07", "S04"], segments: [piece],
            crossovers: [BlueprintMultilineDraftCrossover(segment: 3, kind: .single)]
        )
        let again = BlueprintMultilineDraftLine(id: "LB", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase1, stationIDs: ["S07"], segments: [])
        XCTAssertEqual(codes(Engine.issues(BlueprintMultilineDraft(stations: [s04, s07], lines: [bad, again]), selection: .allPhases)), [
            "duplicateLine:LB",
            "segmentCount:LB", "repeatStation:LB:S04", "segmentLength:LB#0", "crossoverSegment:LB#3",
            "tooFewStations:LB",
        ])
    }

    func testTwoLinesOnOneTrackMustBeBuiltAlike() throws {
        let trunk = try line("L4")
        let other = BlueprintMultilineDraftSegment(meters: 4_000, tier: .atGrade, water: .none, tracks: .double, land: .urban, demolishedBuildings: 0)
        let rival = BlueprintMultilineDraftLine(id: "LR", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase2, stationIDs: ["S07", "S04"], segments: [other])
        let stations = try ["S04", "S07", "S09"].map { id in try station(id) }
        XCTAssertEqual(codes(Engine.issues(BlueprintMultilineDraft(stations: stations, lines: [rival, trunk]), selection: .allPhases)), ["sharedSegment:S04~S07"])
    }

    // MARK: - Ridership and payback

    func testRidershipCountsCatchmentTransfersAndInterchanges() throws {
        let core = try verdict("phase1Core").estimate
        XCTAssertEqual(core.ridersPerDay, 97_344)
        XCTAssertEqual(core.routeMeters, 16_900)
        XCTAssertEqual(core.tripMeters, 2_534)
        XCTAssertEqual(core.fareCredits, 35)
        XCTAssertEqual(core.revenueCreditsPerDay, 3_407_040)
        XCTAssertEqual(core.upkeepCreditsPerDay, 1_656_799)
        XCTAssertEqual(core.netCreditsPerDay, 1_750_241)
    }

    func testALineThatCannotPayItsUpkeepIsWarned() throws {
        let stub = BlueprintMultilineDraftLine(id: "LS", gaugeMm: 1_067, power: .dc1500Overhead, phase: .phase1, stationIDs: ["S07", "S10"], segments: [
            BlueprintMultilineDraftSegment(meters: 2_000, tier: .atGrade, water: .none, tracks: .single, land: .rural, demolishedBuildings: 0),
        ])
        let blueprint = BlueprintMultilineDraft(stations: try [station("S07"), station("S10")], lines: [stub])
        let result = Engine.commit(blueprint, ledger: Spec.ampleLedger, selection: .allPhases)
        XCTAssertTrue(result.isApproved)
        XCTAssertNil(result.estimate.paybackDays)
        XCTAssertEqual(result.warnings, [.operatingLoss])
    }

    // MARK: - The fact ledger and the digest

    func testEveryGameValueIsAGameDefaultFact() {
        let keys = Dictionary(uniqueKeysWithValues: Spec.facts.map { item in (item.key, item.category) })
        XCTAssertEqual(keys.count, Spec.facts.count)
        for tier in BlueprintMultilineDraftElevationTier.allCases {
            XCTAssertEqual(keys["tier." + tier.rawValue + ".base"], .gameDefault)
            XCTAssertEqual(keys["tier." + tier.rawValue + ".footprint"], .gameDefault)
        }
        for water in BlueprintMultilineDraftWaterCrossing.allCases {
            XCTAssertEqual(keys["water." + water.rawValue], .gameDefault)
        }
        for tracks in BlueprintMultilineDraftTrackCount.allCases {
            XCTAssertEqual(keys["tracks." + tracks.rawValue], .gameDefault)
        }
        for item in Spec.rates {
            XCTAssertEqual(keys["rate." + item.key], .gameDefault, item.key)
        }
        XCTAssertEqual(Spec.facts.filter { item in item.category == .exactMath }.count, 9)
        XCTAssertEqual(Spec.facts.count, 58)
    }

    func testTheDigestMatchesThePinAndTheAudit() throws {
        XCTAssertEqual(Engine.fnv1a64(""), 0xCBF2_9CE4_8422_2325)
        XCTAssertEqual(Engine.fnv1a64("a"), 0xAF63_DC4C_8601_EC8C)
        XCTAssertEqual(Engine.digest(), Engine.canonicalDigest, "canonical text moved: " + Engine.hex(Engine.digest()))
        let audit = Self.root.appendingPathComponent("tools/ui-checks/blueprint_multiline_draft_audit.py")
        let text = try String(contentsOf: audit, encoding: .utf8)
        XCTAssertTrue(text.contains("DIGEST_PINNED = 0x" + Engine.hex(Engine.canonicalDigest)), "the audit pins another digest")
    }
}
