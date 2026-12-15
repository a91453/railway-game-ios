// Decision 1486 (MULTI-REGION-THROUGH-FARE-SETTLEMENT-SPEC): prices a
// journey on the tables of ``JapanFareSchedule`` and splits its takings
// among the legs and regions it ran through, to the yen.
//
// Every split is the largest remainder (Hamilton) method on whole
// numbers: each part takes the whole yen of its exact share, and the yen
// left over go one each to the parts with the largest remainders, the
// earlier part first on a tie. The parts therefore always add up to the
// whole, nothing depends on the order of anything but the parts', and no
// fraction is ever kept.

/// The yen and the game's ``Money``.
public enum JapanFareYen {
    /// ``Money`` for `yen`, at decision 1079's fixed rate (1 New Taiwan
    /// dollar to 4.8 yen: 125 ⁄ 6 of ``Money``'s cent to the yen), the
    /// half cent rounded up; `nil` for a negative amount or one that would
    /// pass `Int64`.
    public static func money(fromYen yen: Int64) -> Money? {
        guard yen >= 0 else { return nil }
        let (scaled, overflow) = yen.multipliedReportingOverflow(by: 125)
        guard !overflow else { return nil }
        let (quotient, remainder) = scaled.quotientAndRemainder(dividingBy: 6)
        return Money(remainder * 2 >= 6 ? quotient + 1 : quotient)
    }
}

/// Prices journeys and splits their takings (decision 1486).
public struct MultiRegionFareSettlementEngine: Hashable, Codable, Sendable {
    /// The longest journey priced, in tenths of a kilometre: 5,000 km.
    public static let maximumDistanceTenthsKm = 50_000
    /// The most legs a through journey has.
    public static let maximumLegs = 8
    /// The dearest pass split.
    public static let maximumPassPriceYen: Int64 = 10_000_000

    public let schedule: JapanFareSchedule

    public init(schedule: JapanFareSchedule = .standard) {
        self.schedule = schedule
    }

    // MARK: - Fares

    /// The ticket for `distanceTenthsKm` in `cabin`, on a Nozomi or Mizuho
    /// when `isNozomiClass`.
    ///
    /// The fare by distance is the sum of each step's rate over the part
    /// of the distance in it, rounded up to the yen and then up to ten
    /// yen, and never below the table's minimum; the charges come from
    /// their steps. A longer trip never costs less.
    public func calculateFare(
        distanceTenthsKm: Int, cabin: FareCabinClass, isNozomiClass: Bool
    ) -> Result<FareBreakdown, FareSettlementError> {
        guard distanceTenthsKm > 0 else { return .failure(.invalidDistance) }
        guard distanceTenthsKm <= Self.maximumDistanceTenthsKm else { return .failure(.distanceTooLong) }
        guard !isNozomiClass || cabin.isShinkansen else { return .failure(.nozomiClassRequiresShinkansen) }
        guard schedule.validateBrackets().isEmpty else { return .failure(.invalidFareTables) }

        let priced = cabin.isShinkansen
            ? Self.distanceFare(distanceTenthsKm, schedule.shinkansenBase, minimum: schedule.shinkansenMinimumYen)
            : Self.distanceFare(distanceTenthsKm, schedule.conventionalBase, minimum: schedule.conventionalMinimumYen)
        guard let base = priced else { return .failure(.arithmeticOverflow) }

        let express: Int64
        var green: Int64 = 0
        switch cabin {
        case .local:
            express = 0
        case .limitedExpress:
            express = Self.step(distanceTenthsKm, schedule.limitedExpress)
        case .shinkansenNonReserved:
            express = Self.step(distanceTenthsKm, schedule.shinkansenNonReserved)
        case .shinkansenReserved:
            let (sum, overflow) = Self.step(distanceTenthsKm, schedule.shinkansenNonReserved)
                .addingReportingOverflow(schedule.reservedSeatYen)
            guard !overflow else { return .failure(.arithmeticOverflow) }
            express = sum
        case .shinkansenGreen:
            express = Self.step(distanceTenthsKm, schedule.shinkansenNonReserved)
            green = Self.step(distanceTenthsKm, schedule.green)
        }
        let nozomi = isNozomiClass && cabin.paysNozomiSupplement ? Self.step(distanceTenthsKm, schedule.nozomiSupplement) : 0
        guard let total = Self.sum([base, express, green, nozomi]) else { return .failure(.arithmeticOverflow) }
        return .success(FareBreakdown(
            distanceTenthsKm: distanceTenthsKm, cabin: cabin, isNozomiClass: isNozomiClass, baseFareYen: base, expressYen: express,
            greenYen: green, nozomiSupplementYen: nozomi, totalYen: total
        ))
    }

    // MARK: - Through journeys

    /// The ticket for a journey of `legs` (1 to ``maximumLegs``), priced
    /// over their whole distance, and each leg's share of it by distance:
    /// the fare and the charges are split apart, each by the largest
    /// remainder method, so every leg's share and the three kinds' sums
    /// add up to the ticket to the yen.
    ///
    /// A leg in a region not open to the player is a partner's takings
    /// (``LegRevenueKind/externalPartnerRevenue``) whoever runs it; one in
    /// an open region is the player's when the player runs it, and its
    /// operator's otherwise. Refused when a leg is out of shape, a region
    /// is outside Japan, two legs one after the other are in regions no
    /// portal joins, or the player runs a leg in a region not open to them.
    public func settleThroughJourney(
        legs: [ThroughJourneyLeg], cabin: FareCabinClass, isNozomiClass: Bool
    ) -> Result<ThroughFareSettlementResult, FareSettlementError> {
        guard !legs.isEmpty else { return .failure(.noLegs) }
        guard legs.count <= Self.maximumLegs else { return .failure(.tooManyLegs) }
        var totalDistance = 0
        for (index, leg) in legs.enumerated() {
            guard leg.distanceTenthsKm > 0 else { return .failure(.invalidLegDistance(legIndex: index)) }
            guard !leg.operatorCode.isEmpty else { return .failure(.emptyOperatorCode(legIndex: index)) }
            guard leg.region.isJapanRegion else { return .failure(.regionOutsideJapan(legIndex: index)) }
            guard leg.isUnlockedRegion || !leg.isPlayerOperated else {
                return .failure(.playerOperatedInLockedRegion(legIndex: index))
            }
            if index > 0 {
                let previous = legs[index - 1].region
                guard previous == leg.region || BorderPortalCatalog.neighbours(of: previous).contains(leg.region) else {
                    return .failure(.regionsNotAdjacent(legIndex: index))
                }
            }
            guard leg.distanceTenthsKm <= Self.maximumDistanceTenthsKm - totalDistance else { return .failure(.distanceTooLong) }
            totalDistance += leg.distanceTenthsKm
        }

        let fare: FareBreakdown
        switch calculateFare(distanceTenthsKm: totalDistance, cabin: cabin, isNozomiClass: isNozomiClass) {
        case .success(let ticket): fare = ticket
        case .failure(let error): return .failure(error)
        }
        let weights = legs.map { Int64($0.distanceTenthsKm) }
        guard let baseShares = Self.largestRemainderSplit(total: fare.baseFareYen, weights: weights),
              let surchargeShares = Self.largestRemainderSplit(total: fare.surchargeYen, weights: weights)
        else { return .failure(.arithmeticOverflow) }

        var allocations: [LegRevenueAllocation] = []
        var player: Int64 = 0
        var partner: Int64 = 0
        var external: Int64 = 0
        for (index, leg) in legs.enumerated() {
            let share = baseShares[index] + surchargeShares[index]
            let kind: LegRevenueKind
            if !leg.isUnlockedRegion {
                kind = .externalPartnerRevenue
                external += share
            } else if leg.isPlayerOperated {
                kind = .playerRevenue
                player += share
            } else {
                kind = .partnerOperatorRevenue
                partner += share
            }
            allocations.append(LegRevenueAllocation(
                legIndex: index, region: leg.region, operatorCode: leg.operatorCode, distanceTenthsKm: leg.distanceTenthsKm,
                baseFareYen: baseShares[index], surchargeYen: surchargeShares[index], totalYen: share, kind: kind
            ))
        }
        return .success(ThroughFareSettlementResult(
            fare: fare, allocations: allocations, corridorID: RailOperatorCorridor.catalog.first { $0.admits(legs) }?.id,
            playerRevenueYen: player, partnerOperatorRevenueYen: partner, externalPartnerRevenueYen: external
        ))
    }

    // MARK: - Passes

    /// `passPrice` yen split among the regions of `rides` by the distance
    /// ridden in each, by the largest remainder method (ties to the region
    /// earlier in ``RegionID/allCases``), in that order; all of it to
    /// `issuingRegion` when nothing was ridden. The shares add up to the
    /// price to the yen.
    public func settleRailPass(
        passPrice: Int64, issuingRegion: RegionID, rides: [RailPassRide]
    ) -> Result<RailPassAllocationResult, FareSettlementError> {
        guard (0...Self.maximumPassPriceYen).contains(passPrice) else { return .failure(.invalidPassPrice) }
        guard issuingRegion.isJapanRegion else { return .failure(.issuingRegionOutsideJapan) }
        var ridden: [RegionID: Int64] = [:]
        for (index, ride) in rides.enumerated() {
            guard ride.distanceTenthsKm > 0 else { return .failure(.invalidRideDistance(rideIndex: index)) }
            guard ride.region.isJapanRegion else { return .failure(.rideRegionOutsideJapan(rideIndex: index)) }
            let (sum, overflow) = ridden[ride.region, default: 0].addingReportingOverflow(Int64(ride.distanceTenthsKm))
            guard !overflow else { return .failure(.arithmeticOverflow) }
            ridden[ride.region] = sum
        }
        guard !ridden.isEmpty else {
            return .success(RailPassAllocationResult(
                passPriceYen: passPrice, issuingRegion: issuingRegion,
                shares: [RegionPassShare(region: issuingRegion, distanceTenthsKm: 0, yen: passPrice)]
            ))
        }
        let regions = RegionID.allCases.filter { ridden[$0] != nil }
        let distances = regions.map { ridden[$0] ?? 0 }
        guard let yen = Self.largestRemainderSplit(total: passPrice, weights: distances) else { return .failure(.arithmeticOverflow) }
        return .success(RailPassAllocationResult(
            passPriceYen: passPrice, issuingRegion: issuingRegion,
            shares: regions.indices.map { RegionPassShare(region: regions[$0], distanceTenthsKm: distances[$0], yen: yen[$0]) }
        ))
    }

    /// ``settleRailPass(passPrice:issuingRegion:rides:)`` for `product`,
    /// refusing a ride in a region it is not good in.
    public func settleRailPass(product: RailPassProduct, rides: [RailPassRide]) -> Result<RailPassAllocationResult, FareSettlementError> {
        if let outside = rides.firstIndex(where: { !product.coveredRegions.contains($0.region) }) {
            return .failure(.rideOutsidePassArea(rideIndex: outside))
        }
        return settleRailPass(passPrice: product.priceYen, issuingRegion: product.issuingRegion, rides: rides)
    }

    // MARK: - Tables

    /// What is wrong with the schedule's tables, empty when nothing is:
    /// each distance table starts at 0, its starts rise strictly, and its
    /// rates are zero or more and never rise further out (cheaper the
    /// further); each charge table's ends rise strictly with only the last
    /// open, and its amounts are zero or more and never fall further out;
    /// the minimums and the reserved seat are zero or more.
    public func validateBrackets() -> [FareTableIssue] {
        schedule.validateBrackets()
    }

    // MARK: - Whole-number arithmetic

    /// `total` split into parts in proportion to `weights` by the largest
    /// remainder (Hamilton) method: each part is the whole part of its
    /// exact share, and the units left over go one each to the parts with
    /// the largest remainders, the earlier on a tie. The parts add up to
    /// `total` exactly. `nil` when `total` or a weight is below zero, the
    /// weights add up to zero, or their sum would pass `Int64`.
    public static func largestRemainderSplit(total: Int64, weights: [Int64]) -> [Int64]? {
        guard total >= 0, !weights.isEmpty, !weights.contains(where: { $0 < 0 }) else { return nil }
        var weightSum: Int64 = 0
        for weight in weights {
            let (sum, overflow) = weightSum.addingReportingOverflow(weight)
            guard !overflow else { return nil }
            weightSum = sum
        }
        guard weightSum > 0 else { return nil }
        var parts: [Int64] = []
        var remainders: [Int64] = []
        var handedOut: Int64 = 0
        for weight in weights {
            // total × weight ÷ weightSum on 128 bits: the quotient is at
            // most total, as weight is at most weightSum.
            let (quotient, remainder) = weightSum.dividingFullWidth(total.multipliedFullWidth(by: weight))
            parts.append(quotient)
            remainders.append(remainder)
            handedOut += quotient
        }
        let leftOver = Int(total - handedOut)
        let order = weights.indices.sorted { remainders[$0] != remainders[$1] ? remainders[$0] > remainders[$1] : $0 < $1 }
        for index in order.prefix(leftOver) { parts[index] += 1 }
        return parts
    }

    /// The fare for `distance` on `brackets`, `nil` on overflow.
    static func distanceFare(_ distance: Int, _ brackets: [DistanceFareBracket], minimum: Int64) -> Int64? {
        var milliYen: Int64 = 0
        for (index, bracket) in brackets.enumerated() {
            let end = index + 1 < brackets.count ? min(distance, brackets[index + 1].fromTenthsKm) : distance
            guard end > bracket.fromTenthsKm else { break }
            let (part, overflow) = Int64(end - bracket.fromTenthsKm).multipliedReportingOverflow(by: bracket.milliYenPerTenthKm)
            guard !overflow else { return nil }
            let (sum, sumOverflow) = milliYen.addingReportingOverflow(part)
            guard !sumOverflow else { return nil }
            milliYen = sum
        }
        let yen = milliYen / 1_000 + (milliYen % 1_000 == 0 ? 0 : 1)
        let (tens, overflow) = (yen / 10 + (yen % 10 == 0 ? 0 : 1)).multipliedReportingOverflow(by: 10)
        guard !overflow else { return nil }
        return max(tens, minimum)
    }

    /// The amount of the step that takes `distance`; 0 for an empty table.
    static func step(_ distance: Int, _ steps: [ExpressSurchargeStep]) -> Int64 {
        steps.first { $0.upToTenthsKm.map { distance <= $0 } ?? true }?.yen ?? 0
    }

    static func sum(_ amounts: [Int64]) -> Int64? {
        var total: Int64 = 0
        for amount in amounts {
            let (sum, overflow) = total.addingReportingOverflow(amount)
            guard !overflow else { return nil }
            total = sum
        }
        return total
    }
}

extension JapanFareSchedule {
    /// What is wrong with its tables, empty when nothing is
    /// (``MultiRegionFareSettlementEngine/validateBrackets()``).
    public func validateBrackets() -> [FareTableIssue] {
        var issues = Self.distanceIssues("conventionalBase", conventionalBase)
        issues += Self.distanceIssues("shinkansenBase", shinkansenBase)
        issues += Self.chargeIssues("limitedExpress", limitedExpress)
        issues += Self.chargeIssues("shinkansenNonReserved", shinkansenNonReserved)
        issues += Self.chargeIssues("green", green)
        issues += Self.chargeIssues("nozomiSupplement", nozomiSupplement)
        if conventionalMinimumYen < 0 { issues.append(FareTableIssue(table: "conventionalMinimumYen", index: 0, problem: .negativeAmount)) }
        if shinkansenMinimumYen < 0 { issues.append(FareTableIssue(table: "shinkansenMinimumYen", index: 0, problem: .negativeAmount)) }
        if reservedSeatYen < 0 { issues.append(FareTableIssue(table: "reservedSeatYen", index: 0, problem: .negativeAmount)) }
        return issues
    }

    static func distanceIssues(_ table: String, _ brackets: [DistanceFareBracket]) -> [FareTableIssue] {
        guard let first = brackets.first else { return [FareTableIssue(table: table, index: 0, problem: .emptyTable)] }
        var issues: [FareTableIssue] = []
        if first.fromTenthsKm != 0 { issues.append(FareTableIssue(table: table, index: 0, problem: .firstBracketNotAtZero)) }
        for (index, bracket) in brackets.enumerated() {
            if bracket.milliYenPerTenthKm < 0 { issues.append(FareTableIssue(table: table, index: index, problem: .negativeRate)) }
            guard index > 0 else { continue }
            let previous = brackets[index - 1]
            if bracket.fromTenthsKm <= previous.fromTenthsKm {
                issues.append(FareTableIssue(table: table, index: index, problem: .boundsNotIncreasing))
            }
            if bracket.milliYenPerTenthKm > previous.milliYenPerTenthKm {
                issues.append(FareTableIssue(table: table, index: index, problem: .rateIncreasesWithDistance))
            }
        }
        return issues
    }

    static func chargeIssues(_ table: String, _ steps: [ExpressSurchargeStep]) -> [FareTableIssue] {
        guard !steps.isEmpty else { return [FareTableIssue(table: table, index: 0, problem: .emptyTable)] }
        var issues: [FareTableIssue] = []
        if steps[steps.count - 1].upToTenthsKm != nil {
            issues.append(FareTableIssue(table: table, index: steps.count - 1, problem: .missingOpenEnd))
        }
        for (index, step) in steps.enumerated() {
            if step.yen < 0 { issues.append(FareTableIssue(table: table, index: index, problem: .negativeAmount)) }
            if step.upToTenthsKm == nil, index < steps.count - 1 {
                issues.append(FareTableIssue(table: table, index: index, problem: .openEndNotLast))
            }
            guard index > 0 else {
                if let end = step.upToTenthsKm, end <= 0 {
                    issues.append(FareTableIssue(table: table, index: index, problem: .boundsNotIncreasing))
                }
                continue
            }
            let previous = steps[index - 1]
            if let end = step.upToTenthsKm, let previousEnd = previous.upToTenthsKm, end <= previousEnd {
                issues.append(FareTableIssue(table: table, index: index, problem: .boundsNotIncreasing))
            }
            if step.yen < previous.yen {
                issues.append(FareTableIssue(table: table, index: index, problem: .chargeDecreasesWithDistance))
            }
        }
        return issues
    }
}
