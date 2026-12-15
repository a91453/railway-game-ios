import Foundation

// Decision 1578 (HSR-AIR-COMPETITION-PRICING-SPEC): prices one corridor on
// the tables of ``HSRAirCompetitionPricingRegistry``. In order:
//
// 1. the rail reference fare: a tapered base fare plus, for the limited
//    express and high-speed tiers, a tapered express surcharge times the
//    stopping pattern's per-mille, each rounded up to ten fare units and
//    held at its minimum; the rival's reference fare the same way (or the
//    tapered air fare);
// 2. each mode's generalised time: access + in-vehicle + the delay penalty
//    `(averageDelayMinutes * 3_010 + 500) / 1_000`;
// 3. the rail share from the ratio of the two times on the share curve;
// 4. each mode's fare tolerance (a punctual mode earns room, felt delay
//    takes it away) and the share that moves for every per-mille a fare is
//    above it, with the travellers who stay at home;
// 5. a typhoon's cancelled flights, most of whose travellers take the
//    train;
// 6. the day's trips, the rail revenue, the highest fare the line can hold
//    and its satisfaction.
//
// Every division has non-negative operands, so it rounds down the same way
// in Swift and in the audit's Python. The rail and rival shares always add
// up to 10,000 bps and the rail, rival and stay-at-home trips to the day's
// trips.

/// What one corridor comes to.
struct HSRAirCompetitionPricingQuote: Sendable, Equatable, Hashable, Codable {
    var km: Int
    /// The fare the rail line asks.
    var railFare: Int
    /// The fare the rival asks.
    var rivalFare: Int
    var railReferenceFare: Int
    var rivalReferenceFare: Int
    /// Minutes the rail line's average delay adds to the time a traveller feels.
    var railDelayPenaltyMinutes: Int
    var rivalDelayPenaltyMinutes: Int
    /// Door-to-door generalised minutes, delay penalty included.
    var railPerceivedMinutes: Int
    var rivalPerceivedMinutes: Int
    var timeRatioPermille: Int
    /// The rail share the time ratio alone gives.
    var timeShareBps: Int
    var railTolerancePermille: Int
    var rivalTolerancePermille: Int
    var railShareBps: Int
    var rivalShareBps: Int
    /// Per mille of the day's trips that are made at all.
    var demandPermille: Int
    var railTrips: Int
    var rivalTrips: Int
    var tripsKeptHome: Int
    var railRevenue: Int
    /// The highest fare the rail line can ask without losing riders.
    var railFareCeiling: Int
    var railSatisfactionPermille: Int

    /// The two shares add up to 10,000 bps.
    var sharesConserve: Bool {
        railShareBps + rivalShareBps == HSRAirCompetitionPricingConstants.bpsTotal
    }

    var signature: String {
        "km=\(km) fare=\(railFare)/\(rivalFare) ref=\(railReferenceFare)/\(rivalReferenceFare)"
            + " pen=\(railDelayPenaltyMinutes)/\(rivalDelayPenaltyMinutes)"
            + " gen=\(railPerceivedMinutes)/\(rivalPerceivedMinutes) ratio=\(timeRatioPermille)"
            + " time=\(timeShareBps) tol=\(railTolerancePermille)/\(rivalTolerancePermille)"
            + " share=\(railShareBps)/\(rivalShareBps) dem=\(demandPermille)"
            + " trips=\(railTrips)/\(rivalTrips)/\(tripsKeptHome) rev=\(railRevenue)"
            + " ceil=\(railFareCeiling) sat=\(railSatisfactionPermille)"
    }
}

/// The pricing rules of decision 1578.
enum HSRAirCompetitionPricingEngine {
    typealias Constants = HSRAirCompetitionPricingConstants
    typealias Registry = HSRAirCompetitionPricingRegistry

    // MARK: Arithmetic

    static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {
        (numerator + denominator - 1) / denominator
    }

    static func roundUp(_ units: Int, to step: Int) -> Int {
        ceilDiv(units, step) * step
    }

    /// The sum over the brackets of the kilometres in each times its rate
    /// per hundred kilometres (hundredths of a fare unit).
    static func taperedHundredths(km: Int, steps: [(upToKm: Int, unitsPer100Km: Int)]) -> Int {
        var total = 0
        var start = 0
        for step in steps {
            if km > start {
                total += (min(km, step.upToKm) - start) * step.unitsPer100Km
            }
            start = step.upToKm
        }
        return total
    }

    static func taperedHundredths(km: Int, brackets: [HSRAirCompetitionPricingFareBracket]) -> Int {
        taperedHundredths(km: km, steps: brackets.map { bracket in (bracket.upToKm, bracket.unitsPer100Km) })
    }

    // MARK: Fares

    /// The rail reference fare of a tier and pattern, or nil when the tier
    /// does not run the pattern.
    static func railFare(
        _ tier: HSRAirCompetitionPricingRailTier, _ pattern: HSRAirCompetitionPricingServicePattern, km: Int,
        registry: Registry = .standard
    ) -> Int? {
        guard let rule = registry.tierRule(tier), let patternRule = registry.patternRule(tier, pattern) else { return nil }
        let step = Constants.fareRoundingUnits
        let baseRaw = ceilDiv(taperedHundredths(km: km, brackets: registry.brackets(tier, .base)), Constants.bracketKm)
        let base = max(rule.minimumBaseFare, roundUp(baseRaw, to: step))
        let surchargeBrackets = registry.brackets(tier, .surcharge)
        var surcharge = 0
        if !surchargeBrackets.isEmpty {
            let raw = taperedHundredths(km: km, brackets: surchargeBrackets) * patternRule.surchargePermille
            let surchargeRaw = ceilDiv(raw, Constants.bracketKm * Constants.permilleDenominator)
            surcharge = max(rule.minimumSurcharge, roundUp(surchargeRaw, to: step))
        }
        return base + surcharge
    }

    /// The air reference fare.
    static func airFare(km: Int, registry: Registry = .standard) -> Int {
        let steps: [(upToKm: Int, unitsPer100Km: Int)] = registry.airFareBrackets.map { bracket in
            (bracket.upToKm, bracket.unitsPer100Km)
        }
        let raw = ceilDiv(taperedHundredths(km: km, steps: steps), Constants.bracketKm)
        return roundUp(Constants.airBaseFare + raw, to: Constants.fareRoundingUnits)
    }

    // MARK: Time and reliability

    /// Minutes an average delay adds to the time a traveller feels: 3.01
    /// times the delay, rounded half up.
    static func delayPenaltyMinutes(_ averageDelayMinutes: Int) -> Int {
        (averageDelayMinutes * Constants.delayWeightPermille + Constants.permilleDenominator / 2)
            / Constants.permilleDenominator
    }

    /// How far above its reference fare a mode can ask before it loses
    /// riders: punctuality adds room, every minute of felt delay takes some.
    static func effectiveTolerancePermille(averageDelayMinutes: Int) -> Int {
        let bonus = averageDelayMinutes <= Constants.punctualDelayMinutes ? Constants.punctualBonusPermille : 0
        let raw = Constants.fareTolerancePermille + bonus
            - delayPenaltyMinutes(averageDelayMinutes) * Constants.tolerancePerPenaltyMinutePermille
        return max(Constants.toleranceFloorPermille, raw)
    }

    static func inVehicleMinutes(km: Int, kmPerHour: Int) -> Int {
        ceilDiv(km * 60, kmPerHour)
    }

    /// The rail share the ratio of generalised times gives, read off the
    /// curve's straight lines and held flat beyond its ends.
    static func timeShareBps(ratioPermille: Int, registry: Registry = .standard) -> Int {
        let points = registry.sharePoints
        guard let first = points.first, let last = points.last else { return 0 }
        if ratioPermille <= first.ratioPermille { return first.railBps }
        for index in 1..<points.count {
            let a = points[index - 1]
            let b = points[index]
            if ratioPermille <= b.ratioPermille {
                let drop = (ratioPermille - a.ratioPermille) * (a.railBps - b.railBps) / (b.ratioPermille - a.ratioPermille)
                return a.railBps - drop
            }
        }
        return last.railBps
    }

    // MARK: Pricing a corridor

    static func validate(
        _ testCase: HSRAirCompetitionPricingCase, registry: Registry
    ) -> HSRAirCompetitionPricingRejection? {
        guard let tierRule = registry.tierRule(testCase.tier),
              testCase.km >= 1, testCase.km <= Constants.maxKm, testCase.km <= tierRule.maxKm
        else { return .distanceOutOfRange }
        guard registry.patternRule(testCase.tier, testCase.pattern) != nil else { return .patternNotOffered }
        switch testCase.rival {
        case .domesticAir:
            if testCase.rivalTier != nil || testCase.rivalPattern != nil || testCase.km < Constants.airMinimumKm {
                return .rivalNotOffered
            }
        case .parallelRail:
            guard let rivalTier = testCase.rivalTier, let rivalPattern = testCase.rivalPattern,
                  let rivalRule = registry.tierRule(rivalTier), testCase.km <= rivalRule.maxKm,
                  registry.patternRule(rivalTier, rivalPattern) != nil
            else { return .rivalNotOffered }
        }
        let minutes = [
            testCase.railInVehicleMinutes, testCase.rivalInVehicleMinutes,
            testCase.railDelayMinutes, testCase.rivalDelayMinutes,
        ]
        if minutes.contains(where: { value in value < 0 || value > Constants.maxMinutes }) { return .invalidMinutes }
        if [testCase.railFare, testCase.rivalFare].contains(where: { value in value < 0 || value > Constants.maxFare }) {
            return .invalidFare
        }
        if testCase.rivalCancelPermille < 0 || testCase.rivalCancelPermille > Constants.permilleDenominator {
            return .invalidPermille
        }
        if testCase.dailyTrips < 0 || testCase.dailyTrips > Constants.maxDailyTrips { return .invalidTrips }
        return nil
    }

    static func quote(
        _ testCase: HSRAirCompetitionPricingCase, registry: Registry = .standard
    ) -> Result<HSRAirCompetitionPricingQuote, HSRAirCompetitionPricingRejection> {
        if let rejection = validate(testCase, registry: registry) { return .failure(rejection) }
        guard let tierRule = registry.tierRule(testCase.tier),
              let patternRule = registry.patternRule(testCase.tier, testCase.pattern),
              let railReference = railFare(testCase.tier, testCase.pattern, km: testCase.km, registry: registry)
        else { return .failure(.patternNotOffered) }
        let permille = Constants.permilleDenominator
        let total = Constants.bpsTotal
        let km = testCase.km

        let railOffer = testCase.railFare == 0 ? railReference : testCase.railFare
        let railInVehicle = testCase.railInVehicleMinutes == 0
            ? inVehicleMinutes(km: km, kmPerHour: patternRule.averageKmPerHour) : testCase.railInVehicleMinutes
        let railPenalty = delayPenaltyMinutes(testCase.railDelayMinutes)
        let railPerceived = tierRule.stationAccessMinutes + railInVehicle + railPenalty

        let rivalPenalty = delayPenaltyMinutes(testCase.rivalDelayMinutes)
        let rivalReference: Int
        let rivalPerceived: Int
        switch testCase.rival {
        case .domesticAir:
            rivalReference = airFare(km: km, registry: registry)
            rivalPerceived = Constants.airAccessMinutes + Constants.airTaxiMinutes
                + inVehicleMinutes(km: km, kmPerHour: Constants.airCruiseKmPerHour) + rivalPenalty
        case .parallelRail:
            guard let rivalTier = testCase.rivalTier, let rivalPattern = testCase.rivalPattern,
                  let rivalRule = registry.tierRule(rivalTier),
                  let rivalPatternRule = registry.patternRule(rivalTier, rivalPattern),
                  let reference = railFare(rivalTier, rivalPattern, km: km, registry: registry)
            else { return .failure(.rivalNotOffered) }
            rivalReference = reference
            let rivalInVehicle = testCase.rivalInVehicleMinutes == 0
                ? inVehicleMinutes(km: km, kmPerHour: rivalPatternRule.averageKmPerHour) : testCase.rivalInVehicleMinutes
            rivalPerceived = rivalRule.stationAccessMinutes + rivalInVehicle + rivalPenalty
        }
        let rivalOffer = testCase.rivalFare == 0 ? rivalReference : testCase.rivalFare

        let ratio = railPerceived * permille / rivalPerceived
        let timeShare = timeShareBps(ratioPermille: ratio, registry: registry)

        let railTolerance = effectiveTolerancePermille(averageDelayMinutes: testCase.railDelayMinutes)
        let rivalTolerance = effectiveTolerancePermille(averageDelayMinutes: testCase.rivalDelayMinutes)
        let railExcess = max(0, railOffer * permille / railReference - railTolerance)
        let rivalExcess = max(0, rivalOffer * permille / rivalReference - rivalTolerance)
        let shift = Constants.shareShiftBpsPerPermille
        let priced = min(total, max(0, timeShare - railExcess * shift + rivalExcess * shift))

        let cancelled = (total - priced) * testCase.rivalCancelPermille / permille
        let diverted = cancelled * Constants.typhoonDivertPermille / permille
        let railKeep = priced + diverted
        let rivalKeep = total - priced - cancelled
        let keep = railKeep + rivalKeep
        let railShare = keep == 0 ? 0 : (railKeep * total + keep / 2) / keep
        let rivalShare = total - railShare

        let weighted = railExcess * timeShare + rivalExcess * (total - timeShare)
        let suppression = min(Constants.maxDemandSuppressionPermille, weighted / (Constants.suppressionDivisor * total))
        let demand = (permille - suppression) * keep / total
        let travelling = testCase.dailyTrips * demand / permille
        let railTrips = travelling * railShare / total
        let rivalTrips = travelling - railTrips
        let keptHome = testCase.dailyTrips - travelling

        let step = Constants.fareRoundingUnits
        let ceiling = railReference * railTolerance / permille / step * step
        var satisfaction = Constants.satisfactionBasePermille
        if testCase.railDelayMinutes <= Constants.punctualDelayMinutes {
            satisfaction += Constants.satisfactionPunctualBonusPermille
        }
        satisfaction -= railPenalty * Constants.satisfactionPerPenaltyMinutePermille
        satisfaction -= railExcess / Constants.satisfactionExcessDivisor
        satisfaction = min(permille, max(0, satisfaction))

        return .success(HSRAirCompetitionPricingQuote(
            km: km, railFare: railOffer, rivalFare: rivalOffer,
            railReferenceFare: railReference, rivalReferenceFare: rivalReference,
            railDelayPenaltyMinutes: railPenalty, rivalDelayPenaltyMinutes: rivalPenalty,
            railPerceivedMinutes: railPerceived, rivalPerceivedMinutes: rivalPerceived,
            timeRatioPermille: ratio, timeShareBps: timeShare,
            railTolerancePermille: railTolerance, rivalTolerancePermille: rivalTolerance,
            railShareBps: railShare, rivalShareBps: rivalShare, demandPermille: demand,
            railTrips: railTrips, rivalTrips: rivalTrips, tripsKeptHome: keptHome,
            railRevenue: railTrips * railOffer, railFareCeiling: ceiling,
            railSatisfactionPermille: satisfaction
        ))
    }

    /// The case's pinned form: the quote's signature or `reject:<reason>`.
    static func signature(_ testCase: HSRAirCompetitionPricingCase, registry: Registry = .standard) -> String {
        switch quote(testCase, registry: registry) {
        case let .success(result): result.signature
        case let .failure(rejection): "reject:" + rejection.rawValue
        }
    }

    /// The rail share of a super-express high-speed line against flights at
    /// reference fares and no delay: the natural competition curve.
    static func naturalRailShareBps(km: Int, registry: Registry = .standard) -> Int? {
        let testCase = HSRAirCompetitionPricingCase(
            id: "natural", title: "", tier: .highSpeedShinkansen, pattern: .superExpress, rival: .domesticAir,
            rivalTier: nil, rivalPattern: nil, km: km, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0,
            railDelayMinutes: 0, rivalDelayMinutes: 0, railFare: 0, rivalFare: 0, rivalCancelPermille: 0,
            dailyTrips: 0, expected: ""
        )
        if case let .success(result) = quote(testCase, registry: registry) { return result.railShareBps }
        return nil
    }

    // MARK: Pinning

    static var allStandardCases: [HSRAirCompetitionPricingCase] {
        Registry.standardScenarios + Registry.standardAuditCases
    }

    static func fnv1a64(_ text: String) -> String {
        var digest: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            digest ^= UInt64(byte)
            digest = digest &* 0x0000_0100_0000_01B3
        }
        let hex = String(digest, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }

    static func signatureDigest(registry: Registry = .standard) -> String {
        fnv1a64(allStandardCases.map { testCase in signature(testCase, registry: registry) }.joined(separator: "\n"))
    }

    /// The ids of the standard cases whose signature differs from the pinned one.
    static func mismatches(registry: Registry = .standard) -> [String] {
        allStandardCases.filter { testCase in signature(testCase, registry: registry) != testCase.expected }.map(\.id)
    }

    /// What is wrong with a registry's tables; empty when nothing is.
    static func selfCheck(_ registry: Registry) -> [String] {
        var problems: [String] = []
        for tier in HSRAirCompetitionPricingRailTier.allCases {
            let rules = registry.tierRules.filter { rule in rule.tier == tier }
            guard rules.count == 1, let rule = rules.first else {
                problems.append("tier \(tier.rawValue) has \(rules.count) rules")
                continue
            }
            if rule.minimumBaseFare <= 0 || rule.minimumSurcharge < 0 || rule.stationAccessMinutes < 0 {
                problems.append("tier \(tier.rawValue) has a bad minimum or access time")
            }
            if rule.maxKm < 1 || rule.maxKm > Constants.maxKm {
                problems.append("tier \(tier.rawValue) runs out of range")
            }
            if registry.patternRule(tier, .allStop) == nil {
                problems.append("tier \(tier.rawValue) has no all-stop pattern")
            }
            for part in HSRAirCompetitionPricingFarePart.allCases {
                let brackets = registry.brackets(tier, part)
                if part == .base && brackets.isEmpty {
                    problems.append("tier \(tier.rawValue) has no base fare")
                }
                if part == .surcharge && brackets.isEmpty != (rule.minimumSurcharge == 0) {
                    problems.append("tier \(tier.rawValue) has a surcharge minimum without brackets or brackets without one")
                }
                problems += bracketProblems(
                    brackets.map { bracket in (bracket.upToKm, bracket.unitsPer100Km) }, maxKm: rule.maxKm,
                    name: "\(tier.rawValue) \(part.rawValue)"
                )
            }
        }
        for rule in registry.patternRules {
            if rule.averageKmPerHour <= 0 || rule.surchargePermille < Constants.permilleDenominator {
                problems.append("pattern \(rule.tier.rawValue) \(rule.pattern.rawValue) is out of range")
            }
            if rule.tier != .highSpeedShinkansen && rule.pattern != .allStop {
                problems.append("only the high-speed tier has more than one pattern")
            }
        }
        problems += bracketProblems(
            registry.airFareBrackets.map { bracket in (bracket.upToKm, bracket.unitsPer100Km) },
            maxKm: Constants.maxKm, name: "air"
        )
        let points = registry.sharePoints
        if points.first?.ratioPermille != 0 { problems.append("the share curve does not start at ratio 0") }
        for (a, b) in zip(points, points.dropFirst()) where b.ratioPermille <= a.ratioPermille || b.railBps > a.railBps {
            problems.append("the share curve is not falling at ratio \(b.ratioPermille)")
        }
        if points.contains(where: { point in point.railBps < 0 || point.railBps > Constants.bpsTotal }) {
            problems.append("a share point is outside 0...10000")
        }
        let keys = registry.provenance.map(\.key)
        if Set(keys).count != keys.count { problems.append("a provenance key is used twice") }
        return problems
    }

    private static func bracketProblems(
        _ steps: [(upToKm: Int, unitsPer100Km: Int)], maxKm: Int, name: String
    ) -> [String] {
        guard let last = steps.last else { return [] }
        var problems: [String] = []
        if last.upToKm != maxKm { problems.append("\(name) brackets end at \(last.upToKm), not \(maxKm)") }
        for (a, b) in zip(steps, steps.dropFirst()) where b.upToKm <= a.upToKm || b.unitsPer100Km > a.unitsPer100Km {
            problems.append("\(name) brackets do not taper at \(b.upToKm) km")
        }
        if steps.contains(where: { step in step.unitsPer100Km <= 0 }) {
            problems.append("\(name) has a bracket without a rate")
        }
        return problems
    }
}
