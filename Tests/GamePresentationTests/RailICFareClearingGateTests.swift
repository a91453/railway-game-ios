import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1566: the cross-operator IC card gates. The twelve scenarios
/// and sixteen standard cases are replayed and compared character for
/// character with their pinned signatures (the audit
/// `tools/revenue-audit/rail_ic_fare_clearing_gate_audit.py` derives the
/// same strings on its own); every charge keeps
/// `sum(allocations) + fee == net`, every system's overdraft and no-tap-in
/// rule is checked at its edge, and a rejected event never changes a card.
final class RailICFareClearingGateTests: XCTestCase {
    typealias Engine = RailICFareClearingGateEngine
    typealias Registry = RailICFareClearingRegistry

    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: Helpers

    static func event(_ kind: RailICFareClearingEventKind, _ station: String = "", at time: Int, amount: Int = 0) -> RailICFareClearingEvent {
        RailICFareClearingEvent(kind: kind, stationID: station, timeSec: time, amountMinor: amount)
    }

    static func card(
        _ system: RailICFareClearingCardSystem, _ balance: Int, profile: RailICFareClearingRiderProfile = .adult
    ) -> RailICFareClearingCardState {
        RailICFareClearingCardState(seed: RailICFareClearingCardSeed(cardID: "t", system: system, profile: profile, balanceMinor: balance))
    }

    static func play(
        _ system: RailICFareClearingCardSystem, _ balance: Int, _ events: [RailICFareClearingEvent],
        profile: RailICFareClearingRiderProfile = .adult
    ) -> RailICFareClearingRun {
        Engine.run(RailICFareClearingCase(
            id: "t", region: .taipei, title: "",
            card: RailICFareClearingCardSeed(cardID: "t", system: system, profile: profile, balanceMinor: balance),
            events: events, expected: ""
        ))
    }

    // MARK: Registry

    func testRegistryShapeAndSelfCheck() {
        let registry = Registry.standard
        XCTAssertEqual(Engine.selfCheck(registry), [])
        XCTAssertEqual(registry.cardRules.count, 4)
        XCTAssertEqual(Set(registry.cardRules.map(\.system)), Set(RailICFareClearingCardSystem.allCases))
        XCTAssertEqual(registry.profileRules.count, 16)
        XCTAssertEqual(Registry.standardScenarios.count, 12)
        XCTAssertEqual(Registry.standardAuditCases.count, 16)
        let ids = Engine.allStandardCases.map(\.id)
        XCTAssertEqual(Set(ids).count, 28)
        XCTAssertEqual(registry.pendingAssumptions, [
            "card.easyCardNTD", "card.manacaSuicaJPY", "card.octopusHKD", "card.walttiEUR",
            "fares.operators", "stations.positions", "through.discounts", "transfer.windows",
            "transfer.discounts", "profile.multipliers", "scenario.numbers",
        ])
        let math = registry.provenance.filter { item in item.kind == .exactMath }.map(\.key)
        XCTAssertTrue(math.contains("formula.clearingConservation"))
        XCTAssertTrue(math.contains("formula.overdraft"))
        XCTAssertEqual(registry.cardRule(.easyCardNTD)?.overdraftLimitMinor, 60)
        XCTAssertEqual(registry.cardRule(.octopusHKD)?.overdraftLimitMinor, 5000)
        XCTAssertEqual(registry.cardRule(.manacaSuicaJPY)?.overdraftLimitMinor, 0)
        XCTAssertEqual(registry.cardRule(.walttiEUR)?.overdraftLimitMinor, 0)
    }

    // MARK: Pinned cases

    func testTwelveScenariosMatchTheirSignatures() {
        for testCase in Registry.standardScenarios {
            XCTAssertEqual(Engine.run(testCase).signature, testCase.expected, testCase.id)
        }
    }

    func testSixteenAuditCasesMatchTheirSignatures() {
        for testCase in Registry.standardAuditCases {
            XCTAssertEqual(Engine.run(testCase).signature, testCase.expected, testCase.id)
        }
        XCTAssertEqual(Engine.mismatches(), [])
    }

    func testDigestIsPinned() {
        XCTAssertEqual(Engine.signatureDigest(), Registry.expectedDigest)
        XCTAssertEqual(Engine.fnv1a64(""), "cbf29ce484222325")
        XCTAssertEqual(Engine.fnv1a64("a"), "af63dc4c8601ec8c")
    }

    func testTheDecisionListsEverySignature() throws {
        let doc = try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1566.md"), encoding: .utf8)
        XCTAssertTrue(doc.hasPrefix("### 1566. "))
        for testCase in Engine.allStandardCases {
            XCTAssertTrue(doc.contains("| `\(testCase.id)` |"), testCase.id)
            XCTAssertTrue(doc.contains("`\(testCase.expected)`"), testCase.id)
        }
        XCTAssertTrue(doc.contains("`\(Registry.expectedDigest)`"))
        for key in Registry.standard.pendingAssumptions {
            XCTAssertTrue(doc.contains("`\(key)`"), key)
        }
    }

    // MARK: Clearing identity

    func testEveryStandardChargeConserves() {
        var charges = 0
        for testCase in Engine.allStandardCases {
            for step in Engine.run(testCase).steps {
                guard let charge = step.charge else { continue }
                charges += 1
                XCTAssertTrue(charge.conserves, "\(testCase.id): \(charge.signature)")
                XCTAssertEqual(charge.netPaidMinor, charge.concessionMinor - charge.transferDiscountMinor, testCase.id)
            }
        }
        XCTAssertGreaterThanOrEqual(charges, 30)
    }

    func testDeterministicRandomTripsConserve() {
        let registry = Registry.standard
        var seed: UInt64 = 1566
        func next(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(bound))
        }
        var charges = 0
        for round in 0..<400 {
            let system = RailICFareClearingCardSystem.allCases[round % 4]
            let profile = RailICFareClearingRiderProfile.allCases[next(4)]
            let stations = registry.stations.filter { station in registry.operatorRecord(station.operatorID)?.system == system }
            guard let rule = registry.cardRule(system),
                  case .success(var state) = Engine.issue(
                      RailICFareClearingCardSeed(cardID: "r\(round)", system: system, profile: profile, balanceMinor: next(3000)),
                      registry: registry)
            else { return XCTFail("cannot issue") }
            var time = 18_000
            for _ in 0..<12 {
                time += next(2400)
                let roll = next(10)
                let kind: RailICFareClearingEventKind = roll < 4 ? .tapIn : roll < 8 ? .tapOut : roll < 9 ? .topUp : .counterClear
                let event = Self.event(kind, kind == .tapIn || kind == .tapOut ? stations[next(stations.count)].id : "", at: time, amount: next(800) + 1)
                switch Engine.process(state, event, registry: registry) {
                case .success(let outcome):
                    if let charge = outcome.step.charge {
                        charges += 1
                        XCTAssertTrue(charge.conserves, charge.signature)
                        XCTAssertGreaterThanOrEqual(charge.netPaidMinor, 0)
                        XCTAssertEqual(charge.allocations.reduce(0) { sum, share in sum + share.minorUnits } + charge.clearingFeeMinor, charge.netPaidMinor)
                    }
                    XCTAssertGreaterThanOrEqual(outcome.state.balanceMinor, -rule.overdraftLimitMinor)
                    if outcome.state.balanceMinor < 0 { XCTAssertNotEqual(outcome.state.lock, .none) }
                    if outcome.step.gate != .open && outcome.step.gate != .service && outcome.step.charge == nil {
                        XCTAssertEqual(outcome.state.balanceMinor, state.balanceMinor)
                    }
                    state = outcome.state
                case .failure(let reason):
                    XCTAssertEqual(reason, .noThroughRoute, "only a gated pair without a through rule is refused here")
                }
            }
        }
        XCTAssertGreaterThan(charges, 300)
    }

    // MARK: Rules at their edges

    func testLegFareConcessionAndAllocation() throws {
        let registry = Registry.standard
        let trtc = try XCTUnwrap(registry.operatorRecord("trtc"))
        XCTAssertEqual(Engine.legFare(trtc, meters: 5_000), 20)
        XCTAssertEqual(Engine.legFare(trtc, meters: 5_001), 25)
        XCTAssertEqual(Engine.legFare(trtc, meters: 400_000), 65)
        XCTAssertEqual(Engine.concession(1590, system: .octopusHKD, profile: .senior, registry: registry), 200)
        XCTAssertEqual(Engine.concession(571, system: .manacaSuicaJPY, profile: .child, registry: registry), 285)
        XCTAssertEqual(Engine.allocate(7, weights: [1, 1]), [4, 3])
        XCTAssertEqual(Engine.allocate(565, weights: [320, 290]), [296, 269])
        XCTAssertEqual(Engine.allocate(5, weights: [0, 0]), [5, 0])
        for total in stride(from: 0, to: 500, by: 7) {
            for weights in [[3, 5], [1, 1, 1], [270, 270], [0, 9], [17]] {
                let shares = Engine.allocate(total, weights: weights)
                XCTAssertEqual(shares.reduce(0, +), total)
                XCTAssertGreaterThanOrEqual(shares.min() ?? 0, 0)
            }
        }
    }

    func testOverdraftEdgeOfEverySystem() {
        // EasyCard: A1 to A12 is 150; 90 leaves exactly -60, 89 is one short.
        let easyAllowed = Self.play(.easyCardNTD, 90, [Self.event(.tapIn, "tymetro-a1", at: 100), Self.event(.tapOut, "tymetro-a12", at: 2000)])
        XCTAssertEqual(easyAllowed.steps.last?.gate, .open)
        XCTAssertEqual(easyAllowed.finalState?.balanceMinor, -60)
        XCTAssertEqual(easyAllowed.finalState?.lock, .topUp)
        XCTAssertEqual(easyAllowed.steps.last?.charge?.overdraftUsedMinor, 60)
        let easyBlocked = Self.play(.easyCardNTD, 89, [Self.event(.tapIn, "tymetro-a1", at: 100), Self.event(.tapOut, "tymetro-a12", at: 2000)])
        XCTAssertEqual(easyBlocked.steps.last?.gate, .blockedTopUp)
        XCTAssertEqual(easyBlocked.steps.last?.needMinor, 1)
        XCTAssertEqual(easyBlocked.finalState?.balanceMinor, 89)
        XCTAssertNotNil(easyBlocked.finalState?.openEntry, "the trip stays open until the fare is paid")

        // manaca: no overdraft. Iwakura to Fushimi is 570.
        let manacaExact = Self.play(.manacaSuicaJPY, 570, [Self.event(.tapIn, "meitetsu-iwakura", at: 100), Self.event(.tapOut, "subway-fushimi", at: 2000)])
        XCTAssertEqual(manacaExact.finalState?.balanceMinor, 0)
        XCTAssertEqual(manacaExact.finalState?.lock, RailICFareClearingLock.none)
        let manacaShort = Self.play(.manacaSuicaJPY, 569, [Self.event(.tapIn, "meitetsu-iwakura", at: 100), Self.event(.tapOut, "subway-fushimi", at: 2000)])
        XCTAssertEqual(manacaShort.steps.last?.gate, .blockedTopUp)
        XCTAssertEqual(manacaShort.steps.last?.needMinor, 1)

        // Octopus: the highest fare, 6000, from 1000 leaves exactly -5000.
        XCTAssertEqual(Self.play(.octopusHKD, 1000, [Self.event(.tapOut, "mtr-yuen-long", at: 100)]).finalState?.balanceMinor, -5000)
        XCTAssertEqual(Self.play(.octopusHKD, 999, [Self.event(.tapOut, "mtr-yuen-long", at: 100)]).steps.last?.needMinor, 1)

        // Waltti: no overdraft; the station to Keskusta is 320.
        let walttiExact = Self.play(.walttiEUR, 320, [Self.event(.tapIn, "linkkari-station", at: 100), Self.event(.tapOut, "linkkari-keskusta", at: 900)])
        XCTAssertEqual(walttiExact.finalState?.balanceMinor, 0)
        let walttiShort = Self.play(.walttiEUR, 320, [Self.event(.tapIn, "linkkari-station", at: 100), Self.event(.tapOut, "linkkari-napapiiri", at: 900)])
        XCTAssertEqual(walttiShort.steps.last?.gate, .blockedTopUp)
        XCTAssertEqual(walttiShort.steps.last?.needMinor, 150)
    }

    func testLockedAndShortCardsCannotEnter() {
        let locked = Self.play(.easyCardNTD, 0, [
            Self.event(.tapIn, "tymetro-a1", at: 100), Self.event(.tapOut, "tymetro-a3", at: 900),
            Self.event(.tapIn, "tymetro-a3", at: 1000), Self.event(.topUp, at: 1100, amount: 60),
            Self.event(.tapIn, "tymetro-a3", at: 1200),
        ])
        XCTAssertEqual(locked.steps.map(\.gate), [.open, .open, .blockedLocked, .service, .open])
        XCTAssertEqual(Self.play(.manacaSuicaJPY, 169, [Self.event(.tapIn, "meitetsu-iwakura", at: 100)]).steps.last?.gate, .blockedBalance)
        XCTAssertEqual(Self.play(.manacaSuicaJPY, 170, [Self.event(.tapIn, "meitetsu-iwakura", at: 100)]).steps.last?.gate, .open)
        XCTAssertEqual(Self.play(.walttiEUR, 319, [Self.event(.tapIn, "linkkari-station", at: 100)]).steps.last?.gate, .blockedBalance)
        XCTAssertEqual(Self.play(.octopusHKD, 0, [Self.event(.tapIn, "mtr-tuen-mun", at: 100)]).steps.last?.gate, .open)
    }

    func testNoTapInPolicyOfEverySystem() {
        let easy = Self.play(.easyCardNTD, 100, [Self.event(.tapOut, "trtc-zhongshan", at: 100), Self.event(.tapIn, "trtc-zhongshan", at: 200)])
        XCTAssertEqual(easy.steps.map(\.gate), [.open, .blockedLocked])
        XCTAssertEqual(easy.finalState?.lock, .review)
        XCTAssertEqual(easy.steps.first?.charge?.allocations.map(\.partyID), ["trtc"])

        let manaca = Self.play(.manacaSuicaJPY, 1000, [Self.event(.tapOut, "subway-fushimi", at: 100)])
        XCTAssertEqual(manaca.steps.first?.gate, .blockedNoEntry)
        XCTAssertNil(manaca.steps.first?.charge)
        XCTAssertEqual(manaca.finalState?.balanceMinor, 1000)

        let octopus = Self.play(.octopusHKD, 10_000, [Self.event(.tapOut, "lr-siu-hong", at: 100)])
        XCTAssertEqual(octopus.steps.first?.charge?.netPaidMinor, 800)
        XCTAssertEqual(octopus.finalState?.lock, RailICFareClearingLock.none)

        let waltti = Self.play(.walttiEUR, 1000, [Self.event(.tapOut, "linkkari-keskusta", at: 100)])
        XCTAssertEqual(waltti.steps.first?.charge?.netPaidMinor, 520)
    }

    func testSameStationWindowEdges() {
        func exit(_ system: RailICFareClearingCardSystem, _ station: String, after seconds: Int) -> RailICFareClearingStepKind? {
            Self.play(system, 5000, [Self.event(.tapIn, station, at: 100), Self.event(.tapOut, station, at: 100 + seconds)]).steps.last?.kind
        }
        XCTAssertEqual(exit(.easyCardNTD, "trtc-ximen", after: 300), .sameFree)
        XCTAssertEqual(exit(.easyCardNTD, "trtc-ximen", after: 301), .sameCharged)
        XCTAssertEqual(exit(.octopusHKD, "mtr-yuen-long", after: 1200), .sameFree)
        XCTAssertEqual(exit(.octopusHKD, "mtr-yuen-long", after: 1201), .sameCharged)
        XCTAssertEqual(exit(.manacaSuicaJPY, "subway-fushimi", after: 301), .sameCharged)
    }

    func testTransferWindowAndChain() {
        let free = Self.play(.octopusHKD, 10_000, [
            Self.event(.tapIn, "mtr-yuen-long", at: 100), Self.event(.tapOut, "mtr-tuen-mun", at: 1000),
            Self.event(.tapIn, "lr-tuen-mun", at: 2800), Self.event(.tapOut, "lr-siu-hong", at: 3400),
        ])
        XCTAssertEqual(free.steps.last?.charge?.netPaidMinor, 0)
        let late = Self.play(.octopusHKD, 10_000, [
            Self.event(.tapIn, "mtr-yuen-long", at: 100), Self.event(.tapOut, "mtr-tuen-mun", at: 1000),
            Self.event(.tapIn, "lr-tuen-mun", at: 2801), Self.event(.tapOut, "lr-siu-hong", at: 3400),
        ])
        XCTAssertEqual(late.steps.last?.charge?.transferDiscountMinor, 0)
        XCTAssertEqual(late.steps.last?.charge?.transferGapSec, 1801)
        // Waltti allows three transfers in a row within the hour; the fifth trip pays again.
        let chain = Self.play(.walttiEUR, 5000, [
            Self.event(.tapIn, "linkkari-station", at: 100), Self.event(.tapOut, "linkkari-keskusta", at: 200),
            Self.event(.tapIn, "linkkari-keskusta", at: 300), Self.event(.tapOut, "linkkari-station", at: 400),
            Self.event(.tapIn, "linkkari-station", at: 500), Self.event(.tapOut, "linkkari-keskusta", at: 600),
            Self.event(.tapIn, "linkkari-keskusta", at: 700), Self.event(.tapOut, "linkkari-station", at: 800),
            Self.event(.tapIn, "linkkari-station", at: 900), Self.event(.tapOut, "linkkari-keskusta", at: 1000),
        ])
        XCTAssertEqual(chain.steps.compactMap { step in step.charge?.netPaidMinor }, [320, 0, 0, 0, 320])
    }

    func testThroughDiscountIsCappedAndNeverNegative() {
        var registry = Registry.standard
        registry.throughRules[0].throughDiscountMinor = 100_000
        let run = Engine.run(RailICFareClearingCase(
            id: "cap", region: .nagoya, title: "",
            card: RailICFareClearingCardSeed(cardID: "x", system: .manacaSuicaJPY, profile: .adult, balanceMinor: 2000),
            events: [Self.event(.tapIn, "meitetsu-iwakura", at: 100), Self.event(.tapOut, "subway-fushimi", at: 2000)],
            expected: ""
        ), registry: registry)
        let charge = run.steps.last?.charge
        XCTAssertEqual(charge?.throughDiscountMinor, 290, "never more than the cheaper leg")
        XCTAssertEqual(charge?.netPaidMinor, 320)
        XCTAssertEqual(charge?.conserves, true)
    }

    // MARK: Rejections

    func testEveryRejectionLeavesTheCardAsItWas() {
        let open = Self.card(.easyCardNTD, 100)
        guard case .success(let entered) = Engine.process(open, Self.event(.tapIn, "tra-taipei", at: 1000)) else {
            return XCTFail("tap-in failed")
        }
        let refusals: [(RailICFareClearingEvent, RailICFareClearingRejection)] = [
            (Self.event(.tapOut, "nowhere", at: 1100), .unknownStation),
            (Self.event(.tapOut, "meitetsu-iwakura", at: 1100), .cardNotAccepted),
            (Self.event(.tapOut, "tra-songshan", at: -1), .negativeTime),
            (Self.event(.tapOut, "tra-songshan", at: 172_801), .timeOutOfRange),
            (Self.event(.tapOut, "tra-songshan", at: 999), .timeWentBackwards),
            (Self.event(.topUp, at: 1100, amount: 0), .nonPositiveAmount),
            (Self.event(.topUp, at: 1100, amount: -100), .nonPositiveAmount),
            (Self.event(.topUp, at: 1100, amount: 100_000_000), .amountOutOfRange),
            (Self.event(.tapOut, "trtc-zhongshan", at: 1100), .noThroughRoute),
        ]
        for (event, reason) in refusals {
            switch Engine.process(entered.state, event) {
            case .success(let outcome): XCTFail("\(event) passed: \(outcome.step.signature)")
            case .failure(let got): XCTAssertEqual(got, reason, "\(event)")
            }
        }
        for seed in [
            RailICFareClearingCardSeed(cardID: "", system: .easyCardNTD, profile: .adult, balanceMinor: 0),
            RailICFareClearingCardSeed(cardID: "n", system: .easyCardNTD, profile: .adult, balanceMinor: -1),
            RailICFareClearingCardSeed(cardID: "n", system: .octopusHKD, profile: .adult, balanceMinor: 100_000_001),
        ] {
            XCTAssertEqual(Engine.run(RailICFareClearingCase(id: "x", region: .taipei, title: "", card: seed, events: [], expected: "")).signature, "reject:invalidCard")
        }
        let stopped = Engine.run(Registry.standardAuditCases[12])
        XCTAssertEqual(stopped.rejection, .unknownStation)
        XCTAssertEqual(stopped.finalState?.openEntry?.stationID, "trtc-zhongshan")
    }

    // MARK: Values and sources

    func testCodableRoundTrip() throws {
        let registry = Registry.standard
        let decoded = try JSONDecoder().decode(Registry.self, from: JSONEncoder().encode(registry))
        XCTAssertEqual(decoded, registry)
        let run = Engine.run(Registry.standardScenarios[3])
        XCTAssertEqual(try JSONDecoder().decode(RailICFareClearingRun.self, from: JSONEncoder().encode(run)), run)
    }

    func testSourcesAreWholeNumbersAndFoundationOnly() throws {
        for name in ["RailICFareClearingGateSpec.swift", "RailICFareClearingGateEngine.swift"] {
            let text = try String(contentsOf: Self.root.appendingPathComponent("Sources/GamePresentation/\(name)"), encoding: .utf8)
            for line in text.split(separator: "\n") {
                let code = line.components(separatedBy: "//")[0]
                if code.hasPrefix("import ") { XCTAssertEqual(code, "import Foundation", name) }
                for word in ["Double", "Float", "CGFloat", "Decimal"] {
                    XCTAssertNil(code.range(of: "\\b\(word)\\b", options: .regularExpression), "\(name): \(line)")
                }
            }
        }
    }
}
