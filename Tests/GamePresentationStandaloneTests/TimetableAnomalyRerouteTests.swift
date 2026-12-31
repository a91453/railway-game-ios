import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1521 (TIMETABLE-ANOMALY-REROUTE-COMPENSATION-SPEC): the
/// registry of ``TimetableAnomalyRerouteRegistry``, the four detectors,
/// the detour ranking and the four regions' refunds of
/// ``TimetableAnomalyRerouteEngine``, at every boundary, and the sixteen
/// pinned lines against the decision's own copy, which the Python audit
/// (`tools/timetable-checks/timetable_anomaly_reroute_audit.py`) recomputes
/// and compares to the same lines.
final class TimetableAnomalyRerouteTests: XCTestCase {
    private typealias Engine = TimetableAnomalyRerouteEngine
    private typealias Registry = TimetableAnomalyRerouteRegistry
    private typealias C = TimetableAnomalyRerouteConstants

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Registry

    func testRegistryIsComplete() throws {
        XCTAssertEqual(Registry.decision, 1521)
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Registry.cases.count, 16)
        XCTAssertEqual(Registry.scenarios.map(\.id), (1...12).map { String(format: "S%02d", $0) })
        XCTAssertEqual(Registry.cases.map(\.id), (1...16).map { String(format: "C%02d", $0) })

        // Every case belongs to the scenario that lists it, and each case is listed once.
        let listed = Registry.scenarios.flatMap(\.caseIDs)
        XCTAssertEqual(listed.sorted(), Registry.cases.map(\.id))
        for verificationCase in Registry.cases {
            let scenario = try XCTUnwrap(Registry.scenarios.first { $0.id == verificationCase.scenarioID })
            XCTAssertTrue(scenario.caseIDs.contains(verificationCase.id), verificationCase.id)
            XCTAssertTrue(verificationCase.expected.hasPrefix(verificationCase.id + " "), verificationCase.id)
        }

        // All four regions, each in at least two scenarios.
        for region in TimetableDelayRegion.allCases {
            XCTAssertGreaterThanOrEqual(Registry.scenarios.filter { $0.region == region }.count, 2, region.rawValue)
        }

        // All three kinds of case and all four anomalies are pinned.
        var kinds: Set<TimetableAnomalyKind> = []
        var inputs: Set<String> = []
        for verificationCase in Registry.cases {
            switch verificationCase.input {
            case .anomaly(let observations):
                inputs.insert("anomaly")
                kinds.formUnion(observations.map(\.kind))
            case .reroute: inputs.insert("reroute")
            case .refund: inputs.insert("refund")
            }
        }
        XCTAssertEqual(inputs, ["anomaly", "reroute", "refund"])
        XCTAssertEqual(kinds, Set(TimetableAnomalyKind.allCases))
    }

    func testConstantsTableMatchesTheConstants() {
        let table = Dictionary(uniqueKeysWithValues: Registry.constants.map { ($0.name, $0) })
        XCTAssertEqual(table.count, Registry.constants.count, "a constant is listed twice")
        let expected: [String: (Int, TimetableAnomalyValueStatus)] = [
            "bunchingHeadwayPermille": (400, .gameDefault),
            "bunchingMinimumScheduledHeadwaySec": (180, .gameDefault),
            "stallWarningSec": (360, .gameDefault),
            "deadlockRedLineSec": (600, .gameDefault),
            "warningImpactSec": (300, .gameDefault),
            "criticalImpactSec": (900, .gameDefault),
            "warningAnomalyCount": (2, .gameDefault),
            "criticalAnomalyCount": (3, .gameDefault),
            "rerouteTriggerDelaySec": (600, .gameDefault),
            "waitMinuteWeight": (2, .gameDefault),
            "transferPenaltyMin": (6, .gameDefault),
            "fareExcessPenaltyMinPerFullFare": (30, .gameDefault),
            "maxTransfers": (3, .gameDefault),
            "maxDurationPermille": (2_500, .gameDefault),
            "maxPenaltyPerIncident": (25, .gameDefault),
            "permilleDenominator": (1_000, .exactMath),
            "maximumInputValue": (1_000_000_000, .exactMath),
        ]
        XCTAssertEqual(Set(table.keys), Set(expected.keys))
        for (name, (value, status)) in expected {
            XCTAssertEqual(table[name]?.value, value, name)
            XCTAssertEqual(table[name]?.status, status, name)
        }
        XCTAssertTrue(Registry.formulas.allSatisfy { $0.status == .exactMath })
        XCTAssertTrue(Registry.refundTiers.allSatisfy { $0.status == .gameDefault })
        XCTAssertTrue(Registry.reputationRules.allSatisfy { $0.status == .gameDefault })
        XCTAssertEqual(Set(Registry.reputationRules.map(\.category)), Set(TimetableDelayServiceCategory.allCases))
    }

    func testRefundTiersDoNotOverlap() throws {
        for category in TimetableDelayServiceCategory.allCases {
            for minute in 0...600 {
                XCTAssertNoThrow(try Engine.refundTier(for: category, delayMin: minute), "\(category) \(minute)")
            }
        }
        let overlapping = Registry.refundTiers + [TimetableRefundTier(category: .finlandRail, lowerMin: 100, upperMinExclusive: nil, refundPermille: 1_000, base: .wholeFare, issuesCertificate: false, reputationBonusPoints: 0, status: .gameDefault, source: "test")]
        XCTAssertThrowsError(try Engine.refundTier(for: .finlandRail, delayMin: 110, tiers: overlapping)) { error in
            XCTAssertEqual(error as? TimetableAnomalyRerouteError, .overlappingTiers(.finlandRail, 110))
        }
    }

    // MARK: - Anomaly detection

    func testBunchingBoundaryAt400Permille() throws {
        // 95 / 238 is 399.15 permille: bunching. 96 / 240 is exactly 400: not.
        let at399 = try XCTUnwrap(try Engine.detect(.bunching("a", scheduledHeadwaySec: 238, measuredHeadwaySec: 95)))
        XCTAssertEqual(at399.headwayPermille, 399)
        XCTAssertEqual(at399.impactSec, 143)
        XCTAssertNil(try Engine.detect(.bunching("b", scheduledHeadwaySec: 240, measuredHeadwaySec: 96)))
        XCTAssertNotNil(try Engine.detect(.bunching("c", scheduledHeadwaySec: 240, measuredHeadwaySec: 95)))
        // Only for timetabled headways of 180 s and more.
        XCTAssertNil(try Engine.detect(.bunching("d", scheduledHeadwaySec: 179, measuredHeadwaySec: 10)))
        XCTAssertNotNil(try Engine.detect(.bunching("e", scheduledHeadwaySec: 180, measuredHeadwaySec: 71)))
        XCTAssertNil(try Engine.detect(.bunching("f", scheduledHeadwaySec: 180, measuredHeadwaySec: 72)))
    }

    func testSectionStallWarnsAt360Seconds() throws {
        XCTAssertNil(try Engine.detect(.stall("a", stallSec: 359, isInStation: false)))
        let at360 = try XCTUnwrap(try Engine.detect(.stall("a", stallSec: 360, isInStation: false)))
        XCTAssertEqual(at360.leadSec, 240, "four minutes before the red line")
        XCTAssertEqual(try Engine.classify([.stall("a", stallSec: 360, isInStation: false)]).severity, .warning)
        XCTAssertEqual(try Engine.classify([.stall("a", stallSec: 599, isInStation: false)]).severity, .warning)
        let at600 = try Engine.classify([.stall("a", stallSec: 600, isInStation: false)])
        XCTAssertEqual(at600.severity, .critical)
        XCTAssertEqual(at600.anomalies.first?.leadSec, 0)
        XCTAssertEqual(try Engine.detect(.stall("a", stallSec: 1_000, isInStation: false))?.leadSec, 0)
        // Standing at a platform is a dwell, not a stall.
        XCTAssertNil(try Engine.detect(.stall("a", stallSec: 900, isInStation: true)))
    }

    func testTurnaroundShortfallBoundary() throws {
        XCTAssertNil(try Engine.detect(.turnaround("a", arrivalSec: 1_000, minimumTurnaroundSec: 120, nextDepartureSec: 1_120)))
        XCTAssertEqual(try Engine.detect(.turnaround("a", arrivalSec: 1_001, minimumTurnaroundSec: 120, nextDepartureSec: 1_120))?.impactSec, 1)
    }

    func testMissedTransferBoundary() throws {
        // Arrival + walk equal to departure + grace still makes it.
        XCTAssertNil(try Engine.detect(.transfer("a", feederArrivalSec: 900, minimumWalkSec: 120, connectingDepartureSec: 990, maximumWaitGraceSec: 30)))
        XCTAssertEqual(try Engine.detect(.transfer("a", feederArrivalSec: 901, minimumWalkSec: 120, connectingDepartureSec: 990, maximumWaitGraceSec: 30))?.impactSec, 1)
    }

    func testSeverityLadder() throws {
        let turnaround60 = TimetableAnomalyObservation.turnaround("t", arrivalSec: 60, minimumTurnaroundSec: 0, nextDepartureSec: 0)
        XCTAssertEqual(try Engine.classify([]).severity, .normal)
        XCTAssertEqual(try Engine.classify([turnaround60]).severity, .advisory)
        XCTAssertEqual(try Engine.classify([.turnaround("t", arrivalSec: 299, minimumTurnaroundSec: 0, nextDepartureSec: 0)]).severity, .advisory)
        XCTAssertEqual(try Engine.classify([.turnaround("t", arrivalSec: 300, minimumTurnaroundSec: 0, nextDepartureSec: 0)]).severity, .warning)
        XCTAssertEqual(try Engine.classify([.turnaround("t", arrivalSec: 899, minimumTurnaroundSec: 0, nextDepartureSec: 0)]).severity, .warning)
        XCTAssertEqual(try Engine.classify([.turnaround("t", arrivalSec: 900, minimumTurnaroundSec: 0, nextDepartureSec: 0)]).severity, .critical)
        XCTAssertEqual(try Engine.classify([turnaround60, turnaround60]).severity, .warning)
        XCTAssertEqual(try Engine.classify([turnaround60, turnaround60, turnaround60]).severity, .critical)
        // Observations that show nothing do not count.
        let report = try Engine.classify([turnaround60, .stall("s", stallSec: 900, isInStation: true)])
        XCTAssertEqual(report.anomalies.count, 1)
        XCTAssertEqual(report.severity, .advisory)
    }

    func testAnomalyInputsOutOfRangeAreRefused() {
        XCTAssertThrowsError(try Engine.detect(.stall("a", stallSec: -1, isInStation: false))) { error in
            XCTAssertEqual(error as? TimetableAnomalyRerouteError, .outOfRange("stallSec"))
        }
        XCTAssertThrowsError(try Engine.detect(.bunching("a", scheduledHeadwaySec: C.maximumInputValue + 1, measuredHeadwaySec: 0))) { error in
            XCTAssertEqual(error as? TimetableAnomalyRerouteError, .outOfRange("scheduledHeadwaySec"))
        }
        XCTAssertNoThrow(try Engine.detect(.bunching("a", scheduledHeadwaySec: C.maximumInputValue, measuredHeadwaySec: C.maximumInputValue)))
    }

    // MARK: - Detours

    private func candidate(_ id: String, _ inVehicle: Int, _ wait: Int, _ transfers: Int, _ extraFare: Int = 0, kind: TimetableDetourKind = .parallelRail) -> TimetableDetourCandidate {
        TimetableDetourCandidate(routeID: id, kind: kind, inVehicleMin: inVehicle, waitMin: wait, transferCount: transfers, extraFareMinor: extraFare)
    }

    private func request(_ candidates: [TimetableDetourCandidate], trip: Int = 40, fare: Int = 400, delay: Int = 1_200, interrupted: Bool = false) -> TimetableRerouteRequest {
        TimetableRerouteRequest(originalTripMin: trip, originalFareMinor: fare, delaySec: delay, isInterrupted: interrupted, candidates: candidates)
    }

    func testRerouteTriggersAt600SecondsOrAnInterruption() throws {
        let options = [candidate("a", 30, 5, 1)]
        XCTAssertEqual(try Engine.rank(request(options, delay: 599)).decision, .notTriggered)
        XCTAssertEqual(try Engine.rank(request(options, delay: 599)).ranked, [])
        XCTAssertEqual(try Engine.rank(request(options, delay: 600)).decision, .recommend("a"))
        XCTAssertEqual(try Engine.rank(request(options, delay: 0, interrupted: true)).decision, .recommend("a"))
    }

    func testFourTransfersAreUnviableThreeAreNot() throws {
        let result = try Engine.rank(request([candidate("three", 30, 5, 3), candidate("four", 20, 2, 4)]))
        XCTAssertEqual(result.ranked.map(\.routeID), ["three"])
        XCTAssertEqual(result.unviable, [.init(routeID: "four", reason: .transfers)])
    }

    func testDurationAbove2500PermilleIsUnviable() throws {
        // 40 min trip: 100 min of wait and ride is exactly 2,500 permille.
        let result = try Engine.rank(request([candidate("at-limit", 90, 10, 1), candidate("over-limit", 90, 11, 1)]))
        XCTAssertEqual(result.ranked.map(\.routeID), ["at-limit"])
        XCTAssertEqual(result.unviable, [.init(routeID: "over-limit", reason: .duration)])
        // Too many transfers is reported before too long.
        XCTAssertEqual(try Engine.rank(request([candidate("both", 200, 10, 4)])).unviable, [.init(routeID: "both", reason: .transfers)])
    }

    func testGeneralizedMinutesAndExtraFarePenalty() {
        // 30 min per whole original fare, pro rata, rounded down.
        XCTAssertEqual(Engine.extraFarePenaltyMin(extraFareMinor: 400, originalFareMinor: 400), 30)
        XCTAssertEqual(Engine.extraFarePenaltyMin(extraFareMinor: 800, originalFareMinor: 400), 60)
        XCTAssertEqual(Engine.extraFarePenaltyMin(extraFareMinor: 13, originalFareMinor: 400), 0)
        XCTAssertEqual(Engine.extraFarePenaltyMin(extraFareMinor: 14, originalFareMinor: 400), 1)
        // 27 + 3 × 2 + 1 × 6 + 330 × 30 / 420 (= 23) = 62.
        XCTAssertEqual(Engine.generalizedMinutes(candidate("x", 27, 3, 1, 330), originalFareMinor: 420), 62)
    }

    func testRankingBreaksTiesByTransfersThenRouteID() throws {
        // All three are 40 generalized minutes.
        let options = [
            candidate("zeta", 28, 0, 2),   // 28 + 12 = 40, two transfers
            candidate("beta", 30, 2, 1),   // 30 + 4 + 6 = 40, one transfer
            candidate("alpha", 26, 4, 1),  // 26 + 8 + 6 = 40, one transfer
        ]
        let result = try Engine.rank(request(options))
        XCTAssertEqual(result.ranked.map(\.routeID), ["alpha", "beta", "zeta"])
        XCTAssertEqual(Set(result.ranked.map(\.generalizedMinutes)), [40])
        XCTAssertEqual(result.decision, .recommend("alpha"))
        // The order does not depend on the candidates' order.
        XCTAssertEqual(try Engine.rank(request(options.reversed())).ranked, result.ranked)
    }

    func testNoViableDetourHoldsForTheOriginal() throws {
        let result = try Engine.rank(request([candidate("bus", 200, 0, 1)], interrupted: true))
        XCTAssertEqual(result.decision, .holdAndWaitOriginal)
        XCTAssertEqual(try Engine.rank(request([], interrupted: true)).decision, .holdAndWaitOriginal)
    }

    func testRerouteInputsAreChecked() {
        XCTAssertThrowsError(try Engine.rank(request([], trip: 0))) { XCTAssertEqual($0 as? TimetableAnomalyRerouteError, .nonPositiveOriginal("originalTripMin")) }
        XCTAssertThrowsError(try Engine.rank(request([], fare: 0))) { XCTAssertEqual($0 as? TimetableAnomalyRerouteError, .nonPositiveOriginal("originalFareMinor")) }
        XCTAssertThrowsError(try Engine.rank(request([candidate("a", 1, 1, 1), candidate("a", 2, 2, 2)]))) { XCTAssertEqual($0 as? TimetableAnomalyRerouteError, .duplicateRouteID("a")) }
        XCTAssertThrowsError(try Engine.rank(request([candidate("Upper", 1, 1, 1)]))) { XCTAssertEqual($0 as? TimetableAnomalyRerouteError, .invalidRouteID("Upper")) }
        XCTAssertThrowsError(try Engine.rank(request([candidate("", 1, 1, 1)]))) { XCTAssertEqual($0 as? TimetableAnomalyRerouteError, .invalidRouteID("")) }
        XCTAssertThrowsError(try Engine.rank(request([candidate("a", -1, 1, 1)]))) { XCTAssertEqual($0 as? TimetableAnomalyRerouteError, .outOfRange("inVehicleMin")) }
        // The largest inputs still compute without overflow.
        let big = C.maximumInputValue
        XCTAssertNoThrow(try Engine.rank(request([candidate("a", big, big, 3, big)], trip: big, fare: 1, delay: big)))
    }

    // MARK: - Refunds

    private func refund(_ region: TimetableDelayRegion, _ category: TimetableDelayServiceCategory, _ minutes: Int, fare: Int = 1_000, express: Int = 400) throws -> Engine.CompensationResult {
        try Engine.compensate(TimetableDelayIncident(region: region, category: category, delayMin: minutes, wholeFareMinor: fare, expressSurchargeMinor: express))
    }

    func testTaiwanIntercityRefundAt30And60Minutes() throws {
        XCTAssertEqual(try refund(.taiwan, .taiwanIntercity, 29).amountMinor, 0)
        XCTAssertEqual(try refund(.taiwan, .taiwanIntercity, 30).refundPermille, 500)
        XCTAssertEqual(try refund(.taiwan, .taiwanIntercity, 30, fare: 1_495).amountMinor, 747, "rounded down to the yuan")
        XCTAssertEqual(try refund(.taiwan, .taiwanIntercity, 59).refundPermille, 500)
        XCTAssertEqual(try refund(.taiwan, .taiwanIntercity, 60).refundPermille, 1_000)
        XCTAssertEqual(try refund(.taiwan, .taiwanIntercity, 60, fare: 1_495).amountMinor, 1_495)
    }

    func testJapanExpressRefundsTheSurchargeAt120Minutes() throws {
        let at119 = try refund(.japan, .japanExpress, 119, fare: 14_720, express: 5_810)
        XCTAssertEqual(at119.amountMinor, 0)
        XCTAssertEqual(at119.base, .none)
        let at120 = try refund(.japan, .japanExpress, 120, fare: 14_720, express: 5_810)
        XCTAssertEqual(at120.amountMinor, 5_810, "the surcharge only; the fare is not refunded")
        XCTAssertEqual(at120.base, .expressSurcharge)
    }

    func testUrbanMetroCertificateAt20MinutesWithoutRefund() throws {
        for region in [TimetableDelayRegion.taiwan, .japan, .hongKong] {
            let at19 = try refund(region, .urbanMetro, 19)
            XCTAssertFalse(at19.issuesCertificate)
            XCTAssertEqual(at19.reputationPenaltyPoints, 9)
            let at20 = try refund(region, .urbanMetro, 20)
            XCTAssertTrue(at20.issuesCertificate)
            XCTAssertEqual(at20.amountMinor, 0)
            XCTAssertEqual(at20.reputationPenaltyPoints, 15)
        }
    }

    func testFinlandRefundAt60And120Minutes() throws {
        XCTAssertEqual(try refund(.finland, .finlandRail, 59).refundPermille, 0)
        XCTAssertEqual(try refund(.finland, .finlandRail, 60).refundPermille, 250)
        XCTAssertEqual(try refund(.finland, .finlandRail, 60, fare: 8_390).amountMinor, 2_097, "rounded down to the cent")
        XCTAssertEqual(try refund(.finland, .finlandRail, 119).refundPermille, 250)
        XCTAssertEqual(try refund(.finland, .finlandRail, 120).refundPermille, 500)
        XCTAssertEqual(try refund(.finland, .finlandRail, 120, fare: 8_390).amountMinor, 4_195)
    }

    func testReputationPenaltyIsCappedAt25() throws {
        XCTAssertEqual(try refund(.hongKong, .urbanMetro, 0).reputationPenaltyPoints, 0)
        XCTAssertEqual(try refund(.hongKong, .urbanMetro, 39).reputationPenaltyPoints, 24)
        XCTAssertEqual(try refund(.hongKong, .urbanMetro, 40).reputationPenaltyPoints, 25)
        XCTAssertEqual(try refund(.hongKong, .urbanMetro, 600).reputationPenaltyPoints, 25)
        XCTAssertEqual(try refund(.taiwan, .taiwanIntercity, 1_000).reputationPenaltyPoints, 25)
    }

    func testCategoryOutsideItsRegionIsRefused() {
        XCTAssertThrowsError(try refund(.hongKong, .taiwanIntercity, 30)) { error in
            XCTAssertEqual(error as? TimetableAnomalyRerouteError, .regionCategoryMismatch(.hongKong, .taiwanIntercity))
        }
        XCTAssertThrowsError(try refund(.finland, .urbanMetro, 30))
        XCTAssertThrowsError(try refund(.taiwan, .japanExpress, 30))
        XCTAssertThrowsError(try refund(.japan, .finlandRail, 30))
        XCTAssertThrowsError(try refund(.taiwan, .taiwanIntercity, -1)) { error in
            XCTAssertEqual(error as? TimetableAnomalyRerouteError, .outOfRange("delayMin"))
        }
    }

    // MARK: - Pinned cases

    func testSixteenPinnedCasesComputeTheirLines() throws {
        XCTAssertEqual(Engine.selfCheck(), [])
        for verificationCase in Registry.cases {
            XCTAssertEqual(try Engine.format(verificationCase), verificationCase.expected)
        }
        // A wrong expectation is reported.
        var wrong = Registry.cases[0]
        wrong = TimetableAnomalyVerificationCase(id: wrong.id, scenarioID: wrong.scenarioID, input: wrong.input, expected: "C01 wrong")
        XCTAssertEqual(Engine.selfCheck([wrong]).count, 1)
    }

    /// The decision lists the sixteen lines in its one ```text block; the
    /// Python audit compares its own recomputation to the same block, so the
    /// engine and the audit agree word for word.
    func testPinnedLinesMatchTheDecisionAndTheAudit() throws {
        let decision = try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1521.md"), encoding: .utf8)
        XCTAssertTrue(decision.hasPrefix("### 1521. "))
        let blocks = decision.components(separatedBy: "```text\n")
        XCTAssertEqual(blocks.count, 2, "one text block of pinned lines")
        let block = try XCTUnwrap(blocks.last?.components(separatedBy: "\n```").first)
        let lines = block.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, try Registry.cases.map(Engine.format))

        let audit = try String(contentsOf: Self.root.appendingPathComponent("tools/timetable-checks/timetable_anomaly_reroute_audit.py"), encoding: .utf8)
        for flag in ["--check", "--selftest", "--pending"] {
            XCTAssertTrue(audit.contains("\"\(flag)\""), flag)
        }
    }

    func testDeterministicAndCodable() throws {
        let first = try Registry.cases.map(Engine.format)
        let second = try Registry.cases.map(Engine.format)
        XCTAssertEqual(first, second)
        let data = try JSONEncoder().encode(Registry.cases)
        XCTAssertEqual(try JSONDecoder().decode([TimetableAnomalyVerificationCase].self, from: data), Registry.cases)
        let tiers = try JSONEncoder().encode(Registry.refundTiers)
        XCTAssertEqual(try JSONDecoder().decode([TimetableRefundTier].self, from: tiers), Registry.refundTiers)
    }
}
