import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1578: tiered rail fares, the rail / air competition curve and
/// the 3.01 delay weight. The twelve scenarios and sixteen standard cases
/// are priced and compared character for character with their pinned
/// signatures (the audit
/// `tools/revenue-checks/hsr_air_competition_pricing_audit.py` derives the
/// same strings on its own); every quote keeps its shares at 10,000 bps and
/// its trips whole, and the natural curve keeps its distance bands.
final class HSRAirCompetitionPricingTests: XCTestCase {
    typealias Engine = HSRAirCompetitionPricingEngine
    typealias Registry = HSRAirCompetitionPricingRegistry
    typealias Constants = HSRAirCompetitionPricingConstants

    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func corridor(
        _ tier: HSRAirCompetitionPricingRailTier = .highSpeedShinkansen,
        _ pattern: HSRAirCompetitionPricingServicePattern = .superExpress,
        rival: HSRAirCompetitionPricingRivalMode = .domesticAir,
        rivalTier: HSRAirCompetitionPricingRailTier? = nil,
        rivalPattern: HSRAirCompetitionPricingServicePattern? = nil,
        km: Int, railDelay: Int = 0, rivalDelay: Int = 0, railFare: Int = 0, rivalFare: Int = 0,
        cancel: Int = 0, trips: Int = 10_000, railMinutes: Int = 0
    ) -> HSRAirCompetitionPricingCase {
        HSRAirCompetitionPricingCase(
            id: "t", title: "", tier: tier, pattern: pattern, rival: rival, rivalTier: rivalTier,
            rivalPattern: rivalPattern, km: km, railInVehicleMinutes: railMinutes, rivalInVehicleMinutes: 0,
            railDelayMinutes: railDelay, rivalDelayMinutes: rivalDelay, railFare: railFare, rivalFare: rivalFare,
            rivalCancelPermille: cancel, dailyTrips: trips, expected: ""
        )
    }

    static func priced(_ testCase: HSRAirCompetitionPricingCase) throws -> HSRAirCompetitionPricingQuote {
        try Engine.quote(testCase).get()
    }

    static func standard(_ id: String) -> HSRAirCompetitionPricingCase? {
        Engine.allStandardCases.first { testCase in testCase.id == id }
    }

    // MARK: Registry

    func testRegistryShapeAndSelfCheck() {
        let registry = Registry.standard
        XCTAssertEqual(Engine.selfCheck(registry), [])
        XCTAssertEqual(registry.tierRules.count, 4)
        XCTAssertEqual(Set(registry.tierRules.map(\.tier)), Set(HSRAirCompetitionPricingRailTier.allCases))
        XCTAssertEqual(registry.patternRules.count, 6)
        XCTAssertEqual(registry.sharePoints.count, 9)
        XCTAssertEqual(Registry.standardScenarios.count, 12)
        XCTAssertEqual(Registry.standardAuditCases.count, 16)
        XCTAssertEqual(Set(Engine.allStandardCases.map(\.id)).count, 28)
        XCTAssertEqual(Constants.delayWeightPermille, 3_010)
        XCTAssertEqual(Constants.bpsTotal, 10_000)
        XCTAssertEqual(registry.tierRule(.highSpeedShinkansen)?.stationAccessMinutes, 25)
        XCTAssertEqual(Constants.airAccessMinutes, 95)
        XCTAssertEqual(Constants.airTaxiMinutes, 25)
        XCTAssertEqual(registry.pendingAssumptions, [
            "tier.fareBrackets", "tier.minimumFares", "tier.accessMinutes", "tier.maxKm",
            "pattern.speedsAndSurcharges", "share.timeRatioCurve", "delay.weightPermille", "price.tolerance",
            "price.shareShift", "price.demandSuppression", "typhoon.divert", "satisfaction.weights",
            "scenario.numbers",
        ])
        let math = registry.provenance.filter { item in item.kind == .exactMath }.map(\.key)
        XCTAssertTrue(math.contains("formula.shareConservation"))
        XCTAssertTrue(math.contains("formula.perceivedMinutes"))
        XCTAssertTrue(math.contains("formula.tripConservation"))
    }

    func testSelfCheckNoticesBrokenTables() {
        var registry = Registry.standard
        registry.sharePoints[4].railBps = 9_000
        XCTAssertFalse(Engine.selfCheck(registry).isEmpty)
        registry = Registry.standard
        registry.fareBrackets[1].unitsPer100Km = 5_000
        XCTAssertFalse(Engine.selfCheck(registry).isEmpty)
        registry = Registry.standard
        registry.patternRules.append(HSRAirCompetitionPricingPatternRule(
            tier: .limitedExpress, pattern: .superExpress, averageKmPerHour: 120, surchargePermille: 1_080
        ))
        XCTAssertFalse(Engine.selfCheck(registry).isEmpty)
    }

    // MARK: Pinned cases

    func testTwelveScenariosMatchTheirSignatures() {
        for testCase in Registry.standardScenarios {
            XCTAssertEqual(Engine.signature(testCase), testCase.expected, testCase.id)
        }
    }

    func testSixteenAuditCasesMatchTheirSignatures() {
        for testCase in Registry.standardAuditCases {
            XCTAssertEqual(Engine.signature(testCase), testCase.expected, testCase.id)
        }
        XCTAssertEqual(Engine.mismatches(), [])
    }

    func testDigestIsPinned() {
        XCTAssertEqual(Engine.signatureDigest(), Registry.expectedDigest)
        XCTAssertEqual(Engine.fnv1a64(""), "cbf29ce484222325")
        XCTAssertEqual(Engine.fnv1a64("a"), "af63dc4c8601ec8c")
    }

    func testTheDecisionListsEverySignature() throws {
        let doc = try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1578.md"), encoding: .utf8)
        XCTAssertTrue(doc.hasPrefix("### 1578. "))
        for testCase in Engine.allStandardCases {
            XCTAssertTrue(doc.contains("| `\(testCase.id)` |"), testCase.id)
            XCTAssertTrue(doc.contains("`\(testCase.expected)`"), testCase.id)
        }
        XCTAssertTrue(doc.contains("`\(Registry.expectedDigest)`"))
        for key in Registry.standard.pendingAssumptions {
            XCTAssertTrue(doc.contains("`\(key)`"), key)
        }
    }

    // MARK: Fares

    func testFaresTaperWithDistance() {
        let registry = Registry.standard
        for rule in registry.tierRules {
            for part in HSRAirCompetitionPricingFarePart.allCases {
                let brackets = registry.brackets(rule.tier, part)
                guard !brackets.isEmpty else { continue }
                var previous = Int.max
                for km in 0..<rule.maxKm {
                    let step = Engine.taperedHundredths(km: km + 1, brackets: brackets)
                        - Engine.taperedHundredths(km: km, brackets: brackets)
                    XCTAssertLessThanOrEqual(step, previous, "\(rule.tier.rawValue) \(part.rawValue) at \(km) km")
                    previous = step
                }
            }
        }
        XCTAssertEqual(Engine.railFare(.highSpeedShinkansen, .superExpress, km: 515), 14_080)
        XCTAssertEqual(Engine.airFare(km: 515), 16_140)
        XCTAssertEqual(Engine.railFare(.commuterLocal, .allStop, km: 1), 150)
        XCTAssertEqual(Engine.railFare(.limitedExpress, .allStop, km: 1), 190 + 520)
    }

    func testTiersAndPatternsRiseInPrice() throws {
        let order: [(HSRAirCompetitionPricingRailTier, HSRAirCompetitionPricingServicePattern)] = [
            (.commuterLocal, .allStop), (.rapidRegional, .allStop), (.limitedExpress, .allStop),
            (.highSpeedShinkansen, .allStop), (.highSpeedShinkansen, .semiFast), (.highSpeedShinkansen, .superExpress),
        ]
        let fares = try order.map { pair in try XCTUnwrap(Engine.railFare(pair.0, pair.1, km: 100)) }
        XCTAssertEqual(fares, fares.sorted())
        XCTAssertEqual(Set(fares).count, fares.count)
        XCTAssertNil(Engine.railFare(.limitedExpress, .superExpress, km: 100))
        let allStop = try XCTUnwrap(Engine.railFare(.highSpeedShinkansen, .allStop, km: 515))
        let semiFast = try XCTUnwrap(Engine.railFare(.highSpeedShinkansen, .semiFast, km: 515))
        let superExpress = try XCTUnwrap(Engine.railFare(.highSpeedShinkansen, .superExpress, km: 515))
        XCTAssertLessThan(allStop, semiFast)
        XCTAssertLessThan(semiFast, superExpress)
    }

    // MARK: Competition curve

    func testNaturalCurveKeepsItsDistanceBands() throws {
        var previous = Int.max
        for km in stride(from: 150, through: 3_000, by: 50) {
            let share = try XCTUnwrap(Engine.naturalRailShareBps(km: km))
            XCTAssertLessThanOrEqual(share, previous, "\(km) km")
            previous = share
        }
        var firstHalf: Int?
        for km in stride(from: 150, through: 3_000, by: 10) {
            let share = try XCTUnwrap(Engine.naturalRailShareBps(km: km))
            if km <= 300 { XCTAssertGreaterThanOrEqual(share, 8_500, "\(km) km") }
            if (500...800).contains(km) { XCTAssertTrue((6_000...8_200).contains(share), "\(km) km: \(share)") }
            if km >= 1_600 { XCTAssertLessThanOrEqual(share, 3_000, "\(km) km") }
            if firstHalf == nil && share <= 5_000 { firstHalf = km }
        }
        let crossing = try XCTUnwrap(Engine.naturalRailShareBps(km: 1_300))
        XCTAssertTrue((4_800...5_200).contains(crossing), "\(crossing)")
        let half = try XCTUnwrap(firstHalf)
        XCTAssertTrue((1_250...1_350).contains(half), "\(half)")
    }

    func testCurveInterpolationIsExactAtItsPoints() {
        for point in Registry.standard.sharePoints {
            XCTAssertEqual(Engine.timeShareBps(ratioPermille: point.ratioPermille), point.railBps)
        }
        XCTAssertEqual(Engine.timeShareBps(ratioPermille: 99_999), 300)
        XCTAssertEqual(Engine.timeShareBps(ratioPermille: 900), 8_350)
    }

    // MARK: Delay and reliability

    func testDelayWeightRoundsHalfUp() {
        XCTAssertEqual(Engine.delayPenaltyMinutes(0), 0)
        XCTAssertEqual(Engine.delayPenaltyMinutes(1), 3)
        XCTAssertEqual(Engine.delayPenaltyMinutes(12), 36)
        XCTAssertEqual(Engine.delayPenaltyMinutes(49), 147)
        XCTAssertEqual(Engine.delayPenaltyMinutes(50), 151)
        for minutes in 0...600 {
            XCTAssertEqual(Engine.delayPenaltyMinutes(minutes), (minutes * 3_010 + 500) / 1_000)
        }
    }

    func testDelayLowersShareCeilingAndSatisfaction() throws {
        XCTAssertEqual(Engine.effectiveTolerancePermille(averageDelayMinutes: 0), 1_250)
        XCTAssertEqual(Engine.effectiveTolerancePermille(averageDelayMinutes: 2), 1_120)
        XCTAssertEqual(Engine.effectiveTolerancePermille(averageDelayMinutes: 12), 970)
        XCTAssertEqual(Engine.effectiveTolerancePermille(averageDelayMinutes: 600), 600)
        var previous = try Self.priced(Self.corridor(km: 515))
        for delay in 1...30 {
            let next = try Self.priced(Self.corridor(km: 515, railDelay: delay))
            XCTAssertLessThanOrEqual(next.railShareBps, previous.railShareBps, "\(delay)")
            XCTAssertLessThanOrEqual(next.railFareCeiling, previous.railFareCeiling, "\(delay)")
            XCTAssertLessThanOrEqual(next.railSatisfactionPermille, previous.railSatisfactionPermille, "\(delay)")
            XCTAssertEqual(next.railPerceivedMinutes, 25 + 144 + Engine.delayPenaltyMinutes(delay))
            previous = next
        }
        let punctual = try Self.priced(Self.corridor(km: 515))
        let late = try Self.priced(Self.corridor(km: 515, railDelay: 12))
        XCTAssertEqual(late.railPerceivedMinutes - punctual.railPerceivedMinutes, 36)
        XCTAssertGreaterThan(punctual.railFareCeiling, punctual.railReferenceFare)
        XCTAssertLessThan(late.railFareCeiling, late.railReferenceFare)
    }

    // MARK: Price tolerance and typhoons

    func testPriceToleranceEdge() throws {
        let edge = try Self.priced(Self.corridor(km: 515, railFare: 17_600))
        let over = try Self.priced(Self.corridor(km: 515, railFare: 17_620))
        XCTAssertEqual(edge.railShareBps, edge.timeShareBps)
        XCTAssertEqual(edge.railShareBps - over.railShareBps, Constants.shareShiftBpsPerPermille)
        let airPeak = try Self.priced(Self.corridor(km: 1_069, rivalFare: 32_000))
        let plain = try Self.priced(Self.corridor(km: 1_069))
        XCTAssertGreaterThan(airPeak.railShareBps, plain.railShareBps)
        XCTAssertLessThan(airPeak.demandPermille, 1_000)
        let clamped = try Self.priced(Self.corridor(km: 515, railFare: 56_320))
        XCTAssertEqual(clamped.railShareBps, 0)
        XCTAssertEqual(clamped.demandPermille, 1_000 - Constants.maxDemandSuppressionPermille)
    }

    func testTyphoonMovesCancelledFlyersToRail() throws {
        let full = try Self.priced(Self.corridor(km: 1_069, cancel: 1_000))
        XCTAssertEqual(full.railShareBps, 10_000)
        XCTAssertEqual(full.rivalTrips, 0)
        var previous = 0
        for cancel in stride(from: 0, through: 1_000, by: 50) {
            let next = try Self.priced(Self.corridor(km: 1_069, cancel: cancel))
            XCTAssertGreaterThanOrEqual(next.railShareBps, previous, "\(cancel)")
            previous = next.railShareBps
        }
    }

    // MARK: Conservation

    func testDeterministicRandomCorridorsConserve() {
        var seed: UInt64 = 1_578
        func next(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(bound))
        }
        let tiers = HSRAirCompetitionPricingRailTier.allCases
        let patterns = HSRAirCompetitionPricingServicePattern.allCases
        var priced = 0
        for _ in 0..<6_000 {
            let air = next(2) == 0
            let testCase = Self.corridor(
                tiers[next(tiers.count)], patterns[next(patterns.count)],
                rival: air ? .domesticAir : .parallelRail,
                rivalTier: air ? nil : tiers[next(tiers.count)], rivalPattern: air ? nil : .allStop,
                km: 1 + next(3_000), railDelay: next(60), rivalDelay: next(60),
                railFare: next(3) == 0 ? next(60_000) : 0, rivalFare: next(3) == 0 ? next(60_000) : 0,
                cancel: air && next(4) == 0 ? next(1_001) : 0, trips: next(200_000), railMinutes: next(4) == 0 ? next(900) : 0
            )
            guard case let .success(quote) = Engine.quote(testCase) else { continue }
            priced += 1
            XCTAssertTrue(quote.sharesConserve, quote.signature)
            XCTAssertTrue((0...10_000).contains(quote.railShareBps), quote.signature)
            XCTAssertEqual(quote.railTrips + quote.rivalTrips + quote.tripsKeptHome, testCase.dailyTrips, quote.signature)
            XCTAssertTrue((0...1_000).contains(quote.demandPermille), quote.signature)
            XCTAssertTrue((0...1_000).contains(quote.railSatisfactionPermille), quote.signature)
            XCTAssertGreaterThanOrEqual(quote.railFareCeiling, 0, quote.signature)
            XCTAssertEqual(quote.railRevenue, quote.railTrips * quote.railFare, quote.signature)
        }
        XCTAssertGreaterThan(priced, 1_000)
    }

    // MARK: Rejections

    func testEveryRejection() throws {
        func reason(_ testCase: HSRAirCompetitionPricingCase) -> String {
            Engine.signature(testCase)
        }
        XCTAssertEqual(reason(Self.corridor(km: 0)), "reject:distanceOutOfRange")
        XCTAssertEqual(reason(Self.corridor(km: 3_001)), "reject:distanceOutOfRange")
        XCTAssertEqual(reason(Self.corridor(.commuterLocal, .allStop, rival: .parallelRail, rivalTier: .rapidRegional,
                                            rivalPattern: .allStop, km: 151)), "reject:distanceOutOfRange")
        XCTAssertEqual(reason(Self.corridor(.rapidRegional, .semiFast, km: 200)), "reject:patternNotOffered")
        XCTAssertEqual(reason(Self.corridor(km: 149)), "reject:rivalNotOffered")
        XCTAssertEqual(reason(Self.corridor(rivalTier: .limitedExpress, km: 500)), "reject:rivalNotOffered")
        XCTAssertEqual(reason(Self.corridor(rival: .parallelRail, km: 500)), "reject:rivalNotOffered")
        XCTAssertEqual(reason(Self.corridor(rival: .parallelRail, rivalTier: .commuterLocal, rivalPattern: .allStop, km: 200)),
                       "reject:rivalNotOffered")
        XCTAssertEqual(reason(Self.corridor(km: 500, railDelay: -1)), "reject:invalidMinutes")
        XCTAssertEqual(reason(Self.corridor(km: 500, railMinutes: 2_001)), "reject:invalidMinutes")
        XCTAssertEqual(reason(Self.corridor(km: 500, rivalFare: -1)), "reject:invalidFare")
        XCTAssertEqual(reason(Self.corridor(km: 500, cancel: 1_001)), "reject:invalidPermille")
        XCTAssertEqual(reason(Self.corridor(km: 500, trips: -1)), "reject:invalidTrips")
        XCTAssertNotNil(Self.standard("c15-reject-pattern-not-offered"))
    }

    // MARK: Codable and sources

    func testJSONRoundTrip() throws {
        let registry = Registry.standard
        let decoded = try JSONDecoder().decode(Registry.self, from: JSONEncoder().encode(registry))
        XCTAssertEqual(decoded, registry)
        let cases = Engine.allStandardCases
        XCTAssertEqual(try JSONDecoder().decode([HSRAirCompetitionPricingCase].self, from: JSONEncoder().encode(cases)), cases)
        let quote = try Self.priced(try XCTUnwrap(Self.standard("s02-tokyo-shin-osaka-515")))
        XCTAssertEqual(try JSONDecoder().decode(HSRAirCompetitionPricingQuote.self, from: JSONEncoder().encode(quote)), quote)
    }

    func testSourcesUseOnlyIntegersAndFoundation() throws {
        let dollar = Character(Unicode.Scalar(36))
        let floating = ["Dou" + "ble", "Flo" + "at", "CGFlo" + "at", "Deci" + "mal"]
        for path in [
            "Sources/GamePresentation/HSRAirCompetitionPricingSpec.swift",
            "Sources/GamePresentation/HSRAirCompetitionPricingEngine.swift",
            "Tests/GamePresentationTests/HSRAirCompetitionPricingTests.swift",
        ] {
            let text = try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
            XCTAssertFalse(text.contains(dollar), path)
            guard path.hasPrefix("Sources") else { continue }
            let imports = text.split(separator: "\n").filter { line in line.hasPrefix("import ") }
            XCTAssertEqual(imports, ["import Foundation"], path)
            for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                let words = line.split { character in !(character.isLetter || character.isNumber) }.map(String.init)
                for word in floating {
                    XCTAssertFalse(words.contains(word), "\(path): \(line)")
                }
            }
        }
    }
}
