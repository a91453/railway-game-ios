// Decision 1489 (MULTI-REGION-DEMAND-OD-SPEC): the reckoning over the values
// of `MultiRegionDemandODSpec.swift`. Pure functions of their arguments, in
// whole numbers: the same arguments give the same answer on every device,
// with nothing rounded but by whole-number division, always down.

extension RailAirShareCurve {
    /// The share at a trip of `effectiveMinutes`, read straight between the
    /// two knots round it, in whole basis points (rounded down from the
    /// lower knot, so a longer trip never has a higher share): the first
    /// knot's share before it, the last's after it.
    public func timeShareBps(effectiveMinutes: Int) -> Int {
        let first = knots[0]
        let last = knots[knots.count - 1]
        if effectiveMinutes <= first.minutes { return first.bps }
        if effectiveMinutes >= last.minutes { return last.bps }
        for (lower, upper) in zip(knots, knots.dropFirst()) where effectiveMinutes <= upper.minutes {
            return lower.bps - (lower.bps - upper.bps) * (effectiveMinutes - lower.minutes) / (upper.minutes - lower.minutes)
        }
        return last.bps
    }
}

/// How many travel each corridor, how many of them by train, in which hour,
/// and through which portal.
public enum MultiRegionDemandODEngine {
    /// The train's time as it feels: `railMinutes` (within
    /// `0...` ``MultiRegionDemandODSpec/maximumMinutes``) and the curve's
    /// penalty for each change of train (`transferCount`, within
    /// `0...` ``MultiRegionDemandODSpec/maximumTransfers``).
    public static func effectiveRailMinutes(railMinutes: Int, transferCount: Int, curve: RailAirShareCurve = .standard) -> Int {
        clampedMinutes(railMinutes) + clampedTransfers(transferCount) * curve.transferPenaltyMinutes
    }

    /// The train's share of a corridor's travellers, in basis points.
    ///
    /// Up to the curve's ``RailAirShareCurve/contestedFromMinutes`` (three
    /// hours) it is the curve's share of the felt time alone; past it the
    /// airline's door to door time (`airMinutes`) moves it, by the curve's
    /// rate for each minute the airline is slower or faster than the train,
    /// within its cap, and the share stays between the curve's floor and its
    /// share at three hours. So it never rises as the train's time or its
    /// changes grow, never falls as the airline's time grows, and stays
    /// within the curve's floor and ceiling (`1_500...9_500`).
    public static func railModeShareBps(railMinutes: Int, airMinutes: Int, transferCount: Int, curve: RailAirShareCurve = .standard) -> Int {
        let effective = effectiveRailMinutes(railMinutes: railMinutes, transferCount: transferCount, curve: curve)
        let timeShare = curve.timeShareBps(effectiveMinutes: effective)
        guard effective > curve.contestedFromMinutes else { return timeShare }
        let contestedCeiling = curve.timeShareBps(effectiveMinutes: curve.contestedFromMinutes)
        let cap = curve.airAdjustmentCapBps
        let adjustment = clamp((clampedMinutes(airMinutes) - effective) * curve.airAdjustmentBpsPerMinute, -cap, cap)
        return clamp(timeShare + adjustment, curve.floorBps, contestedCeiling)
    }

    /// How many basis points the train's share gains with no change of
    /// train on `pair` at `actualRailMinutes`, against `transferCount`
    /// changes: `0` or more.
    public static func throughServiceGainBps(
        pair: CorridorODPair, actualRailMinutes: Int, transferCount: Int, curve: RailAirShareCurve = .standard
    ) -> Int {
        let air = pair.baselineAirDoorToDoorMinutes
        let through = railModeShareBps(railMinutes: actualRailMinutes, airMinutes: air, transferCount: 0, curve: curve)
        let changing = railModeShareBps(railMinutes: actualRailMinutes, airMinutes: air, transferCount: transferCount, curve: curve)
        return through - changing
    }

    /// How much of `pair` the open regions reach: all of it when both ends
    /// and every region between are open, its edge when only one end is
    /// (or a region between is not), nothing when neither end is.
    public static func access(for pair: CorridorODPair, unlockedRegions: RegionUnlockMask) -> CorridorDemandEstimate.Access {
        let originOpen = unlockedRegions.contains(pair.origin)
        let destinationOpen = unlockedRegions.contains(pair.destination)
        if originOpen, destinationOpen, pair.intermediateRegions.allSatisfy(unlockedRegions.contains) { return .fullOD }
        if originOpen || destinationOpen { return .externalBoundary }
        return .dormant
    }

    /// A day's travellers on `pair` and how many of them take a train of
    /// `actualRailMinutes` with `transferCount` changes.
    ///
    /// The day's travellers are the corridor's working day times the
    /// day's multiplier; the train takes ``railModeShareBps(railMinutes:airMinutes:transferCount:curve:)``
    /// of them when the whole corridor is open, that times
    /// ``MultiRegionDemandODSpec/externalBoundaryShareBps`` at an open
    /// region's edge, and no one when it is dormant. Each step rounds down.
    public static func estimateDailyDemand(
        pair: CorridorODPair, actualRailMinutes: Int, transferCount: Int, unlockedRegions: RegionUnlockMask, dayKind: DemandDayKind,
        curve: RailAirShareCurve = .standard
    ) -> CorridorDemandEstimate {
        let scale = Int64(MultiRegionDemandODSpec.basisPointsScale)
        let minutes = clampedMinutes(actualRailMinutes)
        let transfers = clampedTransfers(transferCount)
        let profile = MultiRegionDemandODSpec.profile(for: dayKind)
        let total = pair.baseDailyPassengers * Int64(profile.dayMultiplierPerTenThousand) / scale
        let share = railModeShareBps(railMinutes: minutes, airMinutes: pair.baselineAirDoorToDoorMinutes, transferCount: transfers, curve: curve)
        let gain = throughServiceGainBps(pair: pair, actualRailMinutes: minutes, transferCount: transfers, curve: curve)
        let reach = access(for: pair, unlockedRegions: unlockedRegions)
        let fullRail = total * Int64(share) / scale
        let rail: Int64 = switch reach {
        case .fullOD: fullRail
        case .externalBoundary: fullRail * Int64(MultiRegionDemandODSpec.externalBoundaryShareBps) / scale
        case .dormant: 0
        }
        guard let estimate = CorridorDemandEstimate(
            origin: pair.origin, destination: pair.destination, dayKind: dayKind, access: reach, actualRailMinutes: minutes,
            transferCount: transfers,
            effectiveRailMinutes: effectiveRailMinutes(railMinutes: minutes, transferCount: transfers, curve: curve),
            railShareBps: share, throughServiceGainBps: gain, totalTravellers: total, railPassengers: rail, portalPath: pair.portalPath
        ) else { preconditionFailure("MultiRegionDemandODEngine: the estimate of \(pair.origin.rawValue)–\(pair.destination.rawValue) is out of shape") }
        return estimate
    }

    /// `dailyPassengers` spread over the hours of `dayKind` by the largest
    /// remainder: each hour first takes its share rounded down, then the
    /// travellers left over go one each to the hours with the largest
    /// remainders (the earlier hour first on a tie). Every traveller is in
    /// exactly one hour, and an hour of weight `0` (the night) has no one.
    /// `nil` when `dailyPassengers` is outside
    /// `0...` ``MultiRegionDemandODSpec/maximumDailyPassengers``.
    public static func distributeHourly(dailyPassengers: Int64, dayKind: DemandDayKind) -> HourlyDemandSchedule? {
        guard (0...MultiRegionDemandODSpec.maximumDailyPassengers).contains(dailyPassengers) else { return nil }
        let scale = Int64(MultiRegionDemandODSpec.basisPointsScale)
        let weights = MultiRegionDemandODSpec.profile(for: dayKind).weightsBps
        var hourly = weights.map { dailyPassengers * Int64($0) / scale }
        let remainders = weights.map { dailyPassengers * Int64($0) % scale }
        let leftOver = Int(dailyPassengers - hourly.reduce(0, +))
        let order = remainders.indices.sorted { remainders[$0] != remainders[$1] ? remainders[$0] > remainders[$1] : $0 < $1 }
        for hour in order.prefix(leftOver) {
            hourly[hour] += 1
        }
        return HourlyDemandSchedule(dayKind: dayKind, dailyPassengers: dailyPassengers, hourlyPassengers: hourly)
    }

    /// The travellers by train of `estimates` through each portal, each way:
    /// one summary for each portal of `portals` that a corridor of
    /// ``MultiRegionDemandODSpec/corridors`` or an estimate crosses, in the
    /// order of `portals`. An estimate whose portals do not lead from its
    /// origin through `portals` is left out.
    public static func portalTrafficSummary(
        estimates: [CorridorDemandEstimate], portals: [BorderPortalSpec] = BorderPortalCatalog.japan
    ) -> [PortalTrafficSummary] {
        var eastbound: [String: Int64] = [:]
        var westbound: [String: Int64] = [:]
        for estimate in estimates {
            guard let regions = MultiRegionDemandODSpec.regionsAlong(estimate.portalPath, from: estimate.origin, in: portals) else { continue }
            for (index, id) in estimate.portalPath.enumerated() {
                guard let portal = BorderPortalCatalog.portal(id: id, in: portals) else { continue }
                if regions[index] == portal.fromRegion {
                    eastbound[id] = saturatingAdd(eastbound[id] ?? 0, estimate.railPassengers)
                } else {
                    westbound[id] = saturatingAdd(westbound[id] ?? 0, estimate.railPassengers)
                }
            }
        }
        let crossed = Set(MultiRegionDemandODSpec.corridors.flatMap(\.portalPath) + estimates.flatMap(\.portalPath))
        return portals.filter { crossed.contains($0.id) }.compactMap { portal in
            PortalTrafficSummary(
                portalID: portal.id, fromRegion: portal.fromRegion, toRegion: portal.toRegion,
                eastboundPassengers: eastbound[portal.id] ?? 0, westboundPassengers: westbound[portal.id] ?? 0
            )
        }
    }

    /// What is wrong with the tables, `[]` when nothing is: twenty
    /// corridors, every pair of the five regions both ways and each once,
    /// no region to itself, each way the same as the other turned round,
    /// their portals leading through `portals`, their travellers in the
    /// promised order; one profile of each kind of day, its 24 hours making
    /// exactly `10_000`, none at night, its peaks where promised; and the
    /// curve's four-hour wall.
    public static func validateAllProfiles(
        corridors: [CorridorODPair] = MultiRegionDemandODSpec.corridors,
        profiles: [HourlyWeightProfile] = MultiRegionDemandODSpec.hourlyProfiles,
        curve: RailAirShareCurve = .standard,
        portals: [BorderPortalSpec] = BorderPortalCatalog.all
    ) -> [String] {
        var problems: [String] = []
        let regions = MultiRegionDemandODSpec.corridorRegions
        let expectedCount = regions.count * (regions.count - 1)
        if corridors.count != expectedCount { problems.append("there are \(corridors.count) corridors, not \(expectedCount)") }
        for (index, pair) in corridors.enumerated() {
            let name = "\(pair.origin.rawValue)→\(pair.destination.rawValue)"
            if pair.origin == pair.destination { problems.append("\(name) joins a region to itself") }
            if !regions.contains(pair.origin) || !regions.contains(pair.destination) { problems.append("\(name) leaves the five regions") }
            if corridors[..<index].contains(where: { $0.origin == pair.origin && $0.destination == pair.destination }) {
                problems.append("\(name) is listed twice")
            }
            let walked = MultiRegionDemandODSpec.regionsAlong(pair.portalPath, from: pair.origin, in: portals)
            if walked != pair.regionPath || walked?.last != pair.destination { problems.append("\(name)'s portals do not lead there") }
            if pair.transfersWithoutThroughService != pair.regionPath.count - 2 { problems.append("\(name)'s changes do not match its regions") }
            if let back = corridors.first(where: { $0.origin == pair.destination && $0.destination == pair.origin }) {
                if back.baseDailyPassengers != pair.baseDailyPassengers || back.baselineShinkansenMinutes != pair.baselineShinkansenMinutes
                    || back.baselineAirDoorToDoorMinutes != pair.baselineAirDoorToDoorMinutes || back.portalPath != Array(pair.portalPath.reversed()) {
                    problems.append("\(name) differs from its way back")
                }
            } else {
                problems.append("\(name) has no way back")
            }
        }
        for origin in regions {
            for destination in regions where origin != destination
                && !corridors.contains(where: { $0.origin == origin && $0.destination == destination }) {
                problems.append("\(origin.rawValue)→\(destination.rawValue) is missing")
            }
        }
        let ranked: [(RegionID, RegionID)] = [
            (.jpTokyo, .jpKansai), (.jpTokyo, .jpNagoya), (.jpKansai, .jpSanyo), (.jpKansai, .fukuoka), (.jpTokyo, .jpSanyo), (.jpTokyo, .fukuoka),
        ]
        let rankedBases = ranked.map { ends in corridors.first(where: { $0.origin == ends.0 && $0.destination == ends.1 })?.baseDailyPassengers }
        if rankedBases.contains(nil) || !zip(rankedBases, rankedBases.dropFirst()).allSatisfy({ ($0 ?? 0) > ($1 ?? 0) }) {
            problems.append("the corridors' travellers are not in the promised order")
        }

        for kind in DemandDayKind.allCases {
            let matching = profiles.filter { $0.dayKind == kind }
            guard matching.count == 1, let profile = matching.first else {
                problems.append("\(kind.rawValue) has \(matching.count) profiles, not 1")
                continue
            }
            let weights = profile.weightsBps
            if weights.count != MultiRegionDemandODSpec.hoursPerDay { problems.append("\(kind.rawValue) has \(weights.count) hours") }
            if weights.reduce(0, +) != MultiRegionDemandODSpec.basisPointsScale { problems.append("\(kind.rawValue)'s hours do not make 10000") }
            if weights.contains(where: { $0 < 0 }) { problems.append("\(kind.rawValue) has an hour below zero") }
            if weights.prefix(MultiRegionDemandODSpec.firstServiceHour).contains(where: { $0 != 0 }) {
                problems.append("\(kind.rawValue) has travellers at night")
            }
            if weights.count == MultiRegionDemandODSpec.hoursPerDay, let peaks = promisedPeaks(of: kind) {
                if !peaks.morning.contains(peakHour(of: weights, in: 6..<12)) { problems.append("\(kind.rawValue)'s morning peak is out of place") }
                if !peaks.evening.contains(peakHour(of: weights, in: 12..<24)) { problems.append("\(kind.rawValue)'s evening peak is out of place") }
            }
        }
        if let weekday = profiles.first(where: { $0.dayKind == .weekdayBusiness }),
           let holiday = profiles.first(where: { $0.dayKind == .goldenWeekPeak }),
           holiday.dayMultiplierPerTenThousand <= weekday.dayMultiplierPerTenThousand {
            problems.append("Golden Week is no busier than a working day")
        }

        let wall: [(minutes: Int, bps: Int)] = [(180, 8_500), (240, 5_500)]
        for point in wall where curve.timeShareBps(effectiveMinutes: point.minutes) != point.bps {
            problems.append("the curve's share at \(point.minutes) minutes is not \(point.bps)")
        }
        if curve.ceilingBps != 9_500 || curve.floorBps != 1_500 { problems.append("the curve is not 9500 at its top and 1500 at its floor") }
        return problems
    }

    // MARK: Helpers

    /// The hours each kind of day's morning and evening peaks are promised
    /// in.
    private static func promisedPeaks(of kind: DemandDayKind) -> (morning: ClosedRange<Int>, evening: ClosedRange<Int>)? {
        switch kind {
        case .weekdayBusiness: return (morning: 7...9, evening: 17...20)
        case .weekendLeisure: return (morning: 8...11, evening: 16...19)
        case .goldenWeekPeak: return nil
        }
    }

    /// The first hour of `hours` with the highest weight.
    private static func peakHour(of weights: [Int], in hours: Range<Int>) -> Int {
        var best = hours.lowerBound
        for hour in hours where weights[hour] > weights[best] {
            best = hour
        }
        return best
    }

    static func saturatingAdd(_ a: Int64, _ b: Int64) -> Int64 {
        let (sum, overflow) = a.addingReportingOverflow(b)
        return overflow ? (b > 0 ? Int64.max : Int64.min) : sum
    }

    private static func clamp(_ value: Int, _ lower: Int, _ upper: Int) -> Int {
        min(max(value, lower), upper)
    }

    private static func clampedMinutes(_ minutes: Int) -> Int {
        clamp(minutes, 0, MultiRegionDemandODSpec.maximumMinutes)
    }

    private static func clampedTransfers(_ transfers: Int) -> Int {
        clamp(transfers, 0, MultiRegionDemandODSpec.maximumTransfers)
    }
}
