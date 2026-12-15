import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1511: ``JapanCrossRegionTransferRegistry`` and
/// ``JapanCrossRegionTransferEngine``: the nine hubs and four transfer
/// types, holding a train or rebooking, the 10-yen round-down, zero-leak
/// settlement, the peak and step-free extras, and the sixteen standard
/// cases against the decision's table and the audit script's digest
/// (`tools/japan-corridor/cross_region_transfer_audit.py`).
final class JapanCrossRegionTransferTests: XCTestCase {
    private typealias Registry = JapanCrossRegionTransferRegistry
    private typealias Engine = JapanCrossRegionTransferEngine
    private typealias Constants = JapanCrossRegionTransferConstants

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func link(_ id: String) throws -> JapanCrossRegionTransferLink {
        try XCTUnwrap(Registry.link(id), id)
    }

    private func connection(
        link id: String, arrival: Int = 36000, delay: Int = 0, gap: Int, next: Int? = 4000,
        outbound: JapanCrossRegionHoldClass = .urbanCommuter, peak: Bool = false, accessible: Bool = false
    ) throws -> JapanCrossRegionConnectionRequest {
        let hub = try link(id).hubID
        return JapanCrossRegionConnectionRequest(
            hubID: hub, linkID: id, scheduledArrivalSec: arrival, actualArrivalSec: arrival + delay,
            scheduledDepartureSec: arrival + gap, nextDepartureSec: next.map { arrival + gap + $0 },
            outboundClass: outbound, peak: peak, accessible: accessible)
    }

    private func evaluate(_ request: JapanCrossRegionConnectionRequest) throws -> JapanCrossRegionConnectionResult {
        try Engine.evaluateConnection(request).get()
    }

    private func rejection(_ request: JapanCrossRegionConnectionRequest) -> String? {
        if case let .failure(error) = Engine.evaluateConnection(request) { return error.code }
        return nil
    }

    private func rejection(_ request: JapanCrossRegionFareRequest) -> String? {
        if case let .failure(error) = Engine.settleFare(request) { return error.code }
        return nil
    }

    private func fareCase(_ id: String) throws -> JapanCrossRegionFareRequest {
        let item = try XCTUnwrap(Registry.cases.first { $0.id == id })
        guard case let .fare(request) = item.input else { throw XCTSkip("\(id) is not a fare case") }
        return request
    }

    // MARK: - Registry

    func testTheRegistryHasNineHubsInThreeAreasAndEveryLinkInBounds() {
        XCTAssertEqual(Registry.hubs.map(\.id), ["tokyo", "shinagawa", "shin-yokohama", "nagoya", "kyoto", "shin-osaka", "osaka-umeda", "osaka-namba", "tennoji"])
        XCTAssertEqual(Registry.hubs.filter { $0.metroArea == .tokyo }.count, 3)
        XCTAssertEqual(Registry.hubs.filter { $0.metroArea == .nagoya }.count, 1)
        XCTAssertEqual(Registry.hubs.filter { $0.metroArea == .kansai }.count, 5)
        XCTAssertEqual(Registry.hubs.filter(\.shinkansenHub).count, 6)
        XCTAssertEqual(Registry.links.count, 28)
        XCTAssertEqual(Set(Registry.links.map(\.id)).count, Registry.links.count)
        XCTAssertEqual(Set(Registry.typeBounds.map(\.type)), Set(JapanCrossRegionTransferType.allCases))
        XCTAssertEqual(Set(Registry.links.map(\.type)), Set(JapanCrossRegionTransferType.allCases))
        for hub in Registry.hubs {
            let links = Registry.links.filter { $0.hubID == hub.id }
            XCTAssertGreaterThanOrEqual(links.count, 2, hub.id)
            if hub.shinkansenHub {
                XCTAssertTrue(links.contains { $0.type == .shinkansenToConventionalGate }, hub.id)
            }
        }
        for link in Registry.links {
            XCTAssertNotNil(Registry.hub(link.hubID), link.id)
            XCTAssertTrue(link.id.hasPrefix(link.hubID + ":"), link.id)
            guard let bounds = Registry.bounds(link.type) else { return XCTFail(link.id) }
            XCTAssertTrue((bounds.minTransferFloorSec ... bounds.minTransferCeilingSec).contains(link.minTransferSec), link.id)
            XCTAssertTrue((0 ... bounds.maxPeakPenaltySec).contains(link.peakPenaltySec), link.id)
            XCTAssertTrue((bounds.minAccessibleExtraSec ... bounds.maxAccessibleExtraSec).contains(link.accessibleExtraSec), link.id)
        }
        XCTAssertEqual(Registry.holdRules.map(\.holdClass), JapanCrossRegionHoldClass.allCases)
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Registry.cases.map(\.id), (1 ... 16).map { String(format: "K%02d", $0) })
        let listed = Registry.scenarios.flatMap(\.caseIDs)
        XCTAssertEqual(listed.sorted(), Registry.cases.map(\.id))
        for item in Registry.cases {
            XCTAssertEqual(Registry.scenarios.first { $0.caseIDs.contains(item.id) }?.id, item.scenarioID, item.id)
        }
        XCTAssertTrue(Registry.provenance.contains { $0.provenance == .publicRailwayFact })
        XCTAssertTrue(Registry.provenance.contains { $0.provenance == .exactMath })
        XCTAssertEqual(Registry.pending.count, 21)
        XCTAssertEqual(Set(Registry.provenance.map(\.key)).count, Registry.provenance.count)
    }

    func testEveryHubHasTheLinesTheTaskNames() {
        let needed: [String: Set<String>] = [
            "tokyo": ["yamanote", "chuo-rapid", "keiyo"],
            "shinagawa": ["yamanote", "keikyu-main"],
            "shin-yokohama": ["yokohama", "sotetsu-tokyu-shin-yokohama"],
            "nagoya": ["jr-central-conventional", "meitetsu-nagoya-main", "kintetsu-nagoya", "higashiyama-sakura-dori", "aonami"],
            "kyoto": ["jr-west-biwako-nara", "kintetsu-kyoto", "karasuma"],
            "shin-osaka": ["jr-kyoto-line", "midosuji"],
            "osaka-umeda": ["hankyu-umeda", "hanshin-main", "midosuji"],
            "osaka-namba": ["hanshin-namba", "midosuji"],
            "tennoji": ["midosuji", "tanimachi", "kintetsu-minami-osaka", "hanwa"],
        ]
        for (hub, lines) in needed {
            let present = Set(Registry.links.filter { $0.hubID == hub }.flatMap { [$0.fromLine, $0.toLine] })
            XCTAssertTrue(lines.isSubset(of: present), "\(hub): \(lines.subtracting(present))")
        }
    }

    // MARK: - Transfer time

    func testRequiredSecondsAddThePeakAndStepFreeExtrasForEachType() throws {
        XCTAssertEqual(try link("tokyo:sk-je").minTransferSec, 540)
        for type in JapanCrossRegionTransferType.allCases {
            let links = Registry.links.filter { $0.type == type }
            XCTAssertFalse(links.isEmpty, type.rawValue)
            for link in links {
                let base = Engine.requiredSec(link: link, peak: false, accessible: false)
                let peak = Engine.requiredSec(link: link, peak: true, accessible: false)
                let accessible = Engine.requiredSec(link: link, peak: false, accessible: true)
                let both = Engine.requiredSec(link: link, peak: true, accessible: true)
                XCTAssertEqual(base, link.minTransferSec, link.id)
                XCTAssertEqual(peak, base + link.peakPenaltySec, link.id)
                XCTAssertEqual(accessible, base + link.accessibleExtraSec, link.id)
                XCTAssertEqual(both, base + link.peakPenaltySec + link.accessibleExtraSec, link.id)
                XCTAssertLessThanOrEqual(base, peak, link.id)
                XCTAssertLessThan(base, accessible, link.id)
                XCTAssertLessThanOrEqual(max(peak, accessible), both, link.id)
            }
        }
    }

    func testPeakAndAccessibleModeNeverImproveAConnection() throws {
        let rank: [JapanCrossRegionConnectionOutcome: Int] = [.comfortableConnection: 0, .tightConnection: 1, .holdTriggered: 2, .missedRebookNext: 3]
        for link in Registry.links {
            for delay in stride(from: 0, through: 600, by: 60) {
                let plain = try evaluate(connection(link: link.id, delay: delay, gap: 900, outbound: .crossRegionLimitedExpress))
                for (peak, accessible) in [(true, false), (false, true), (true, true)] {
                    let harder = try evaluate(connection(link: link.id, delay: delay, gap: 900, outbound: .crossRegionLimitedExpress, peak: peak, accessible: accessible))
                    XCTAssertLessThanOrEqual(harder.marginSec, plain.marginSec, link.id)
                    XCTAssertGreaterThanOrEqual(rank[harder.outcome] ?? 0, rank[plain.outcome] ?? 0, "\(link.id) \(delay)")
                    XCTAssertGreaterThanOrEqual(harder.netDelaySec, plain.netDelaySec, link.id)
                }
            }
        }
    }

    func testTheComfortableAndTightBoundaries() throws {
        // tokyo:sk-jy needs 300 s off-peak.
        XCTAssertEqual(try evaluate(connection(link: "tokyo:sk-jy", gap: 480)).outcome, .comfortableConnection)
        XCTAssertEqual(try evaluate(connection(link: "tokyo:sk-jy", gap: 479)).outcome, .tightConnection)
        XCTAssertEqual(try evaluate(connection(link: "tokyo:sk-jy", gap: 300)).outcome, .tightConnection)
        let short = try evaluate(connection(link: "tokyo:sk-jy", gap: 299, outbound: .metropolitanLoop))
        XCTAssertEqual(short.outcome, .missedRebookNext)
        XCTAssertEqual(short.marginSec, -1)
    }

    // MARK: - Holding a train

    func testDenseShinkansenAndCityLoopsNeverWaitButLimitedExpressesAndLastTrainsDo() throws {
        for holdClass in JapanCrossRegionHoldClass.allCases {
            let maxHold = Registry.maxHoldSec(holdClass)
            XCTAssertLessThanOrEqual(maxHold, Constants.maxHoldCapSec)
            // One second late, so one second short.
            let oneShort = try evaluate(connection(link: "shin-osaka:sk-ja", delay: 1, gap: 300, outbound: holdClass))
            if [.highDensityShinkansen, .metropolitanLoop, .urbanCommuter].contains(holdClass) {
                XCTAssertEqual(maxHold, 0, holdClass.rawValue)
                XCTAssertEqual(oneShort.outcome, .missedRebookNext, holdClass.rawValue)
                XCTAssertEqual(oneShort.holdSec, 0)
                continue
            }
            XCTAssertGreaterThan(maxHold, 0, holdClass.rawValue)
            XCTAssertEqual(oneShort.outcome, .holdTriggered, holdClass.rawValue)
            XCTAssertEqual(oneShort.holdSec, 1)
            // Exactly the longest hold is still held; one more second is not.
            let atLimit = try evaluate(connection(link: "shin-osaka:sk-ja", delay: maxHold, gap: 300, outbound: holdClass))
            XCTAssertEqual(atLimit.outcome, .holdTriggered, holdClass.rawValue)
            XCTAssertEqual(atLimit.holdSec, maxHold)
            XCTAssertEqual(atLimit.departureSec - atLimit.passengerWaitSec, 36000 + maxHold)
            XCTAssertEqual(atLimit.netDelaySec, maxHold)
            let beyond = try evaluate(connection(link: "shin-osaka:sk-ja", delay: maxHold + 1, gap: 300, outbound: holdClass))
            XCTAssertEqual(beyond.outcome, .missedRebookNext, holdClass.rawValue)
        }
        XCTAssertGreaterThanOrEqual(Registry.maxHoldSec(.lastTrain), Registry.maxHoldSec(.crossRegionLimitedExpress))
        XCTAssertGreaterThanOrEqual(Registry.maxHoldSec(.crossRegionLimitedExpress), Registry.maxHoldSec(.regionalTrunk))
    }

    func testARebookedPassengerLeavesOnTheNextTrainOrIsRejected() throws {
        let rebooked = try evaluate(connection(link: "shin-osaka:sk-sk", delay: 240, gap: 420, next: 600, outbound: .highDensityShinkansen))
        XCTAssertEqual(rebooked.outcome, .missedRebookNext)
        XCTAssertEqual(rebooked.departureSec, 36000 + 1020)
        XCTAssertEqual(rebooked.netDelaySec, 600)
        XCTAssertEqual(rebooked.passengerWaitSec, rebooked.departureSec - 36240)
        // After the last train there is nothing to rebook onto.
        XCTAssertEqual(try rejection(connection(link: "shin-osaka:sk-sk", delay: 240, gap: 420, next: nil, outbound: .highDensityShinkansen)), "noNextDeparture")
        // The next train leaves too soon to reach either.
        XCTAssertEqual(try rejection(connection(link: "tokyo:sk-je", delay: 300, gap: 600, next: 60, outbound: .urbanCommuter)), "noReachableDeparture")
    }

    func testConnectionRequestsAreRejectedInOrder() throws {
        var request = try connection(link: "tokyo:sk-jy", gap: 600)
        request.hubID = "nowhere"
        XCTAssertEqual(rejection(request), "unknownHub")
        request = try connection(link: "tokyo:sk-jy", gap: 600)
        request.linkID = "tokyo:sk-xx"
        XCTAssertEqual(rejection(request), "unknownLink")
        request = try connection(link: "tokyo:sk-jy", gap: 600)
        request.hubID = "kyoto"
        XCTAssertEqual(rejection(request), "linkNotAtHub")
        request = try connection(link: "tokyo:sk-jy", gap: 600)
        request.actualArrivalSec = -1
        XCTAssertEqual(rejection(request), "timeOutOfRange")
        request = try connection(link: "tokyo:sk-jy", gap: 600)
        request.nextDepartureSec = Constants.maxTimeSec + 1
        XCTAssertEqual(rejection(request), "timeOutOfRange")
        request = try connection(link: "tokyo:sk-jy", gap: 600)
        request.scheduledDepartureSec = request.scheduledArrivalSec - 1
        XCTAssertEqual(rejection(request), "departureBeforeArrival")
        request = try connection(link: "tokyo:sk-jy", gap: 600)
        request.nextDepartureSec = request.scheduledDepartureSec
        XCTAssertEqual(rejection(request), "invalidNextDeparture")
    }

    // MARK: - Fares

    func testRoundDownTenYen() {
        XCTAssertEqual(Engine.roundDown10JPY(0), 0)
        XCTAssertEqual(Engine.roundDown10JPY(9), 0)
        XCTAssertEqual(Engine.roundDown10JPY(10), 10)
        XCTAssertEqual(Engine.roundDown10JPY(865), 860)
        XCTAssertEqual(Engine.roundDown10JPY(1_000_009), 1_000_000)
        for amount in 0 ... 2_000 {
            let rounded = Engine.roundDown10JPY(amount)
            XCTAssertEqual(rounded % 10, 0)
            XCTAssertTrue((0 ... 9).contains(amount - rounded))
        }
    }

    func testZeroLeakSplitNeverLosesOrMakesAYen() {
        // A fixed linear congruential sequence: deterministic, no RNG.
        var state: UInt64 = 1511
        func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        for _ in 0 ..< 2_000 {
            let count = 1 + next(Constants.maxLegs)
            let weights = (0 ..< count).map { _ in next(600_000) }
            let total = next(Constants.maxAmountJPY)
            let primary = next(count)
            let shares = Engine.zeroLeakSplit(total: total, weights: weights, primary: primary)
            XCTAssertEqual(shares.count, count)
            XCTAssertTrue(shares.allSatisfy { $0 >= 0 })
            if weights.reduce(0, +) == 0 {
                XCTAssertEqual(shares, weights.map { _ in 0 })
                continue
            }
            XCTAssertEqual(shares.reduce(0, +), total)
            for index in shares.indices where index != primary {
                XCTAssertEqual(shares[index], total * weights[index] / weights.reduce(0, +))
            }
        }
        XCTAssertEqual(Engine.zeroLeakSplit(total: 10, weights: [1, 1, 1], primary: 0), [4, 3, 3])
        XCTAssertEqual(Engine.zeroLeakSplit(total: 10, weights: [1, 1, 1], primary: 2), [3, 3, 4])
    }

    func testTheThreeWaySettlementAddsUpForEveryBaseFare() throws {
        var request = try fareCase("K11")
        for base in stride(from: 150, through: 30_000, by: 10) {
            request.baseFareJPY = base
            let settlement = try Engine.settleFare(request).get()
            XCTAssertEqual(settlement.shares.map(\.operatorID), ["jreast", "jrcentral", "osakametro"])
            XCTAssertEqual(settlement.shares.map(\.amountJPY).reduce(0, +), settlement.netPassengerFareJPY, "\(base)")
            XCTAssertEqual(settlement.netPassengerFareJPY, base + 5_810 + 290)
            XCTAssertTrue(settlement.shares.allSatisfy { $0.amountJPY >= 0 })
        }
    }

    func testTheConnectionDiscountNeedsTheSameDayAShinkansenHubAndBothLegs() throws {
        let request = try fareCase("K09")
        let discounted = try Engine.settleFare(request).get()
        XCTAssertEqual(discounted.netPassengerFareJPY, 4_070 + 2_900 + 860)
        var nextDay = request
        nextDay.sameDayTransfer = false
        XCTAssertEqual(try Engine.settleFare(nextDay).get().netPassengerFareJPY, 4_070 + 2_900 + 1_730)
        var notAShinkansenHub = request
        notAShinkansenHub.hubID = "tennoji"
        XCTAssertEqual(try Engine.settleFare(notAShinkansenHub).get().discountJPY, 0)
        // Every discounted charge is a whole 10 yen and at most half off rounded down.
        for charge in stride(from: 10, through: 9_990, by: 10) {
            var item = request
            item.conventionalExpressJPY = charge
            let settlement = try Engine.settleFare(item).get()
            let conventional = settlement.netPassengerFareJPY - 4_070 - 2_900
            XCTAssertEqual(conventional % 10, 0)
            XCTAssertEqual(conventional, Engine.roundDown10JPY(charge / 2))
            XCTAssertEqual(settlement.shares.map(\.amountJPY).reduce(0, +), settlement.netPassengerFareJPY)
        }
    }

    func testICAndThroughRunningFaresFloorAtZeroAndNeedARule() throws {
        let request = JapanCrossRegionFareRequest(hubID: "osaka-umeda", kind: .icMultiOperator, legs: [
            JapanCrossRegionFareLeg(operatorID: "jrwest", lineID: "jr-kobe-line", role: .jrConventional, distanceM: 1_000, fareJPY: 30),
            JapanCrossRegionFareLeg(operatorID: "hankyu", lineID: "hankyu-kyoto", role: .otherOperator, distanceM: 2_000, fareJPY: 40),
        ], baseFareJPY: 0, shinkansenExpressJPY: 0, conventionalExpressJPY: 0, sameDayTransfer: false)
        let rules = [JapanCrossRegionTransferDiscountRule(operatorA: "hankyu", operatorB: "jrwest", discountJPY: 100)]
        let free = try Engine.settleFare(request, discountRules: rules).get()
        XCTAssertEqual(free.netPassengerFareJPY, 0)
        XCTAssertEqual(free.discountJPY, 70)
        XCTAssertEqual(free.shares.map(\.amountJPY), [0, 0])
        // IC fares stay in whole yen: no 10-yen rounding.
        var odd = request
        odd.legs[0].fareJPY = 421
        XCTAssertEqual(try Engine.settleFare(odd).get().netPassengerFareJPY, 421 + 40 - 50)

        var through = request
        through.kind = .physicalThroughRunning
        XCTAssertEqual(rejection(through), "noThroughRunningRule")
        through.legs = [
            JapanCrossRegionFareLeg(operatorID: "jreast", lineID: "yamanote", role: .jrConventional, distanceM: 3_000, fareJPY: 170),
            JapanCrossRegionFareLeg(operatorID: "jreast", lineID: "keihin-tohoku", role: .jrConventional, distanceM: 9_000, fareJPY: 215),
        ]
        let sameOperator = try Engine.settleFare(through).get()
        XCTAssertEqual(sameOperator.netPassengerFareJPY, 230)
        XCTAssertEqual(sameOperator.shares, [JapanCrossRegionOperatorShare(operatorID: "jreast", amountJPY: 230)])
    }

    func testFareRequestsAreRejectedInOrder() throws {
        let base = try fareCase("K09")
        var request = base
        request.hubID = "nowhere"
        XCTAssertEqual(rejection(request), "unknownHub")
        request = base
        request.legs = []
        XCTAssertEqual(rejection(request), "invalidLegCount")
        request = base
        request.shinkansenExpressJPY = -10
        XCTAssertEqual(rejection(request), "negativeAmount")
        request = base
        request.baseFareJPY = Constants.maxAmountJPY + 10
        XCTAssertEqual(rejection(request), "amountOutOfRange")
        request = base
        request.legs[0].distanceM = 0
        XCTAssertEqual(rejection(request), "invalidDistance")
        request = base
        request.legs = request.legs.map { var leg = $0; leg.role = .otherOperator; leg.fareJPY = 100; return leg }
        XCTAssertEqual(rejection(request), "missingJRLeg")
        request = base
        request.baseFareJPY = 0
        XCTAssertEqual(rejection(request), "missingBaseFare")
        request = base
        request.baseFareJPY = 4_071
        XCTAssertEqual(rejection(request), "notTenYenUnit")
        request = base
        request.legs[0].fareJPY = 10
        XCTAssertEqual(rejection(request), "unexpectedLegFare")
        request = base
        request.conventionalExpressJPY = 0
        XCTAssertEqual(rejection(request), "expressChargeMismatch")
        request = try fareCase("K04")
        request.baseFareJPY = 10
        XCTAssertEqual(rejection(request), "unexpectedJRCharge")
        request = try fareCase("K04")
        request.legs = Array(request.legs.prefix(1))
        XCTAssertEqual(rejection(request), "invalidLegCount")
    }

    // MARK: - The sixteen standard cases

    func testTheSixteenStandardCasesMatchCharacterForCharacter() {
        XCTAssertTrue(Engine.mismatches().isEmpty, "\(Engine.mismatches())")
        for item in Registry.cases {
            XCTAssertEqual(Engine.signature(of: Engine.run(item.input)), item.expected, item.id)
        }
        let outcomes = Set(Registry.cases.compactMap { item -> String? in
            Engine.signature(of: Engine.run(item.input)).split(separator: "|").first.map(String.init)
        })
        for outcome in JapanCrossRegionConnectionOutcome.allCases {
            XCTAssertTrue(outcomes.contains(outcome.rawValue), outcome.rawValue)
        }
        XCTAssertTrue(outcomes.contains("fare"))
        XCTAssertTrue(outcomes.contains("reject"))
        for item in Registry.cases {
            if case let .fare(settlement) = Engine.run(item.input) {
                XCTAssertEqual(settlement.shares.map(\.amountJPY).reduce(0, +), settlement.netPassengerFareJPY, item.id)
            }
        }
    }

    func testTheDecisionAndTheAuditScriptPinTheSameSignatures() throws {
        let doc = try Self.text("docs/decisions/1511.md")
        XCTAssertTrue(doc.hasPrefix("### 1511. 日本關西・東京・名古屋跨區轉乘接駁時刻窗"))
        var table: [String: String] = [:]
        for line in doc.split(separator: "\n") where line.hasPrefix("| K") {
            let id = String(line.dropFirst(2).prefix(3))
            // The signature is the last column, `...` with its bars written \|.
            guard let open = line.range(of: "| `", options: .backwards), let close = line.range(of: "` |", options: .backwards),
                  open.upperBound <= close.lowerBound
            else { continue }
            table[id] = String(line[open.upperBound ..< close.lowerBound]).replacingOccurrences(of: "\\|", with: "|")
        }
        XCTAssertEqual(table.count, 16)
        for item in Registry.cases {
            XCTAssertEqual(table[item.id], item.expected, item.id)
        }
        let digest = Engine.signatureDigest()
        XCTAssertEqual(digest.count, 16)
        XCTAssertTrue(doc.contains("`\(digest)`"), digest)
        let audit = try Self.text("tools/japan-corridor/cross_region_transfer_audit.py")
        XCTAssertTrue(audit.contains("PINNED_DIGEST = \"\(digest)\""), digest)
        for item in Registry.pending {
            XCTAssertTrue(doc.contains("| `\(item.key)` | `gameDefault` |"), item.key)
        }
    }

    func testTheRegistryRoundTripsThroughJSON() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode([JapanCrossRegionStandardCase].self, from: encoder.encode(Registry.cases)), Registry.cases)
        XCTAssertEqual(try decoder.decode([JapanCrossRegionTransferLink].self, from: encoder.encode(Registry.links)), Registry.links)
        XCTAssertEqual(try decoder.decode([JapanCrossRegionScenario].self, from: encoder.encode(Registry.scenarios)), Registry.scenarios)
        let results = Registry.cases.map { Engine.run($0.input) }
        XCTAssertEqual(try decoder.decode([JapanCrossRegionCaseResult].self, from: encoder.encode(results)), results)
    }
}
