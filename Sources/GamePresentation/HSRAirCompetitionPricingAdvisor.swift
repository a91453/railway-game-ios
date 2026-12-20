import GameCore

// Decision 1616: decision 1578's corridor pricing engine
// (``HSRAirCompetitionPricingEngine``) read against the player's own
// network, for the economy panel's fares and the offer of an air route.
//
// Nothing is kept and the world is only read. Every input comes from the
// world: the corridor is the company's longest passenger line, measured
// stop to stop along the straight lines between its stations (the same
// straight-line distance GameCore's fares are charged by); its rail tier is
// read from the line and its trains (a high-speed line, the trains' fare
// class, a pattern that passes stations); its average delay from the trip
// log's finished trips of the line, else the lateness of its trains now,
// else none recorded (priced as on time, and said so); and its fare is the
// fare GameCore charges between its two farthest stations, under the rules
// charged now and under the rules on the stepper. Decision 1578's fares are
// its own game units, not the game's money, so the advisor compares the
// fare on the stepper with the fare charged now: the engine's reference
// fare stands for the fare charged now, and the fare it can hold
// (``HSRAirCompetitionPricingQuote/railFareCeiling``) comes back as that
// fare times the engine's tolerance. No rule reads any of it.

/// Where a corridor's average delay was read from.
public enum CorridorDelaySource: Equatable, Hashable, Sendable {
    /// The line's finished trips in the trip log (today's and yesterday's).
    case finishedTrips(Int)
    /// The lateness of the line's trains running now.
    case trainsRunning(Int)
    /// Nothing recorded yet: the corridor is priced as on time.
    case noRecord
}

/// What riders will pay over a corridor, against the fare on the stepper.
public struct CorridorPricingHealth: Equatable, Hashable, Sendable {
    public enum Level: Equatable, Hashable, Sendable {
        /// On time: the fare can go above today's.
        case premiumRoom
        /// The fare on the stepper is within what riders will pay.
        case withinCeiling
        /// The fare on the stepper is above what riders will pay.
        case overCeiling
    }

    /// The fare between the corridor's two farthest stations now.
    public let fareNow: Money
    /// The same trip's fare under the rules on the stepper.
    public let fareProposed: Money
    /// The most riders will pay for it: ``fareNow`` times the engine's
    /// tolerance, in whole dollars, rounded down.
    public let fareCeiling: Money
    /// The engine's tolerance, in thousandths of the reference fare.
    public let tolerancePermille: Int

    public var level: Level {
        if fareProposed > fareCeiling { return .overCeiling }
        return tolerancePermille > HSRAirCompetitionPricingConstants.permilleDenominator ? .premiumRoom : .withinCeiling
    }
}

/// Decision 1578's quote of the company's longest passenger line, and what
/// the fares panel says of it.
public struct CorridorPricingCompetitionInsight: Equatable, Hashable, Sendable {
    /// The lines the panel shows, in the language asked for.
    public struct Texts: Equatable, Hashable, Sendable {
        public let corridor: String
        public let delay: String
        public let health: String
        /// Rail against flights, for a corridor of 150 km or more.
        public let air: String?
    }

    public let line: LineID
    public let lineName: String
    /// The corridor's length, stop to stop, in whole kilometres (at least 1).
    public let km: Int
    let tier: HSRAirCompetitionPricingRailTier
    let pattern: HSRAirCompetitionPricingServicePattern
    let rival: HSRAirCompetitionPricingRivalMode
    /// The line's average delay, in whole minutes.
    public let averageDelayMinutes: Int
    public let delaySource: CorridorDelaySource
    public let health: CorridorPricingHealth
    let quote: HSRAirCompetitionPricingQuote
    public let texts: Texts

    /// What the average delay adds to the time riders feel (3.01 times it).
    public var railDelayPenaltyMinutes: Int { quote.railDelayPenaltyMinutes }
    public var railTolerancePermille: Int { quote.railTolerancePermille }
    public var railShareBps: Int { quote.railShareBps }
    public var rivalShareBps: Int { quote.rivalShareBps }
    public var demandPermille: Int { quote.demandPermille }
    public var railSatisfactionPermille: Int { quote.railSatisfactionPermille }
    /// Whether the line counts as on time: an average delay of a minute at most.
    public var isPunctual: Bool { averageDelayMinutes <= HSRAirCompetitionPricingConstants.punctualDelayMinutes }
    /// Whether the rival is flights (a corridor of 150 km or more).
    public var comparesWithFlights: Bool { rival == .domesticAir }
}

/// Decision 1616's reading of the world for decision 1578's engine.
enum HSRAirCompetitionPricingAdvisor {
    typealias Constants = HSRAirCompetitionPricingConstants

    /// World units in a kilometre.
    static let unitsPerKilometre = WorldCoordinate.unitsPerMetre * 1_000

    /// The integer square root, rounded down.
    static func squareRoot(_ value: Int64) -> Int64 {
        guard value > 1 else { return max(0, value) }
        var root = value
        var next = (root + 1) / 2
        while next < root {
            root = next
            next = (root + value / root) / 2
        }
        return root
    }

    static func squaredDistance(_ a: PlanPoint, _ b: PlanPoint) -> Int64 {
        let dx = a.x - b.x, dy = a.y - b.y
        return dx * dx + dy * dy
    }

    /// Line `line`'s length stop to stop, in world units.
    static func lengthUnits(of line: ServiceLine, in stations: [StationID: Station]) -> Int64 {
        var previous: PlanPoint?
        var total: Int64 = 0
        for stop in line.stops {
            guard let point = stations[stop]?.point else { continue }
            if let previous { total += squareRoot(squaredDistance(previous, point)) }
            previous = point
        }
        return total
    }

    /// Whole kilometres, half up, at least 1.
    static func kilometres(_ units: Int64) -> Int {
        Int(max(1, (units + unitsPerKilometre / 2) / unitsPerKilometre))
    }

    /// The most stations a pattern of `line` passes between its first and
    /// last call.
    static func mostStationsPassed(_ line: ServiceLine) -> Int {
        line.patterns.map { pattern -> Int in
            guard let first = pattern.calls.first, let last = pattern.calls.last else { return 0 }
            return max(0, last - first + 1 - pattern.calls.count)
        }.max() ?? 0
    }

    /// Decision 1578's tier of `line`: a high-speed line is high-speed
    /// rail; a line with a train of the limited express fare class (the
    /// EMU3000's, a Tze-Chiang's 1.55× the fare) or dearer a limited express; one with a
    /// dearer train than the standard (a Chu-Kuang) or a pattern that
    /// passes stations a rapid service; any other a local service. A tier
    /// that does not run as far as the line is raised to the first that
    /// does.
    static func tier(of line: ServiceLine, km: Int, in world: GameWorld) -> HSRAirCompetitionPricingRailTier? {
        var tier: HSRAirCompetitionPricingRailTier
        if line.isHighSpeed {
            tier = .highSpeedShinkansen
        } else {
            let fareClass = line.assignedTrains.compactMap { world.train(id: $0)?.fareClass }.max() ?? Train.standardFareClass
            if fareClass >= TrainType.emu3000.fareClass {
                tier = .limitedExpress
            } else if fareClass > Train.standardFareClass || mostStationsPassed(line) > 0 {
                tier = .rapidRegional
            } else {
                tier = .commuterLocal
            }
        }
        let tiers = HSRAirCompetitionPricingRailTier.allCases
        guard var index = tiers.firstIndex(of: tier) else { return nil }
        while index < tiers.count {
            if let rule = HSRAirCompetitionPricingRegistry.standard.tierRule(tiers[index]), km <= rule.maxKm { return tiers[index] }
            index += 1
        }
        return nil
    }

    /// A high-speed line's pattern: direct when its fastest pattern passes
    /// at least half the stations between its ends, semi-fast when it
    /// passes fewer, and all-stop without one; every other tier all-stop.
    static func pattern(of line: ServiceLine, tier: HSRAirCompetitionPricingRailTier) -> HSRAirCompetitionPricingServicePattern {
        guard tier == .highSpeedShinkansen else { return .allStop }
        let passed = mostStationsPassed(line)
        if passed == 0 { return .allStop }
        return passed * 2 >= max(1, line.stops.count - 2) ? .superExpress : .semiFast
    }

    /// The parallel line a corridor too short for flights is set against:
    /// the tier below the line's, all-stop (a local service against
    /// another).
    static func parallelTier(below tier: HSRAirCompetitionPricingRailTier) -> HSRAirCompetitionPricingRailTier {
        switch tier {
        case .highSpeedShinkansen: .limitedExpress
        case .limitedExpress: .rapidRegional
        case .rapidRegional, .commuterLocal: .commuterLocal
        }
    }

    /// Line `line`'s average delay in whole minutes, half up (an early
    /// arrival counts as none), and where it was read.
    static func averageDelay(of line: ServiceLine, in world: GameWorld) -> (minutes: Int, source: CorridorDelaySource) {
        var total: Int64 = 0
        var count: Int64 = 0
        for trip in world.tripLog where trip.line == line.id && !trip.isDeadhead {
            if Task.isCancelled { return (0, .noRecord) }
            if let delay = trip.delay {
                total += max(0, delay)
                count += 1
            }
        }
        var source = CorridorDelaySource.finishedTrips(Int(count))
        if count == 0 {
            for train in line.assignedTrains {
                if Task.isCancelled { return (0, .noRecord) }
                if let late = world.lateness(of: train) {
                    total += max(0, late)
                    count += 1
                }
            }
            source = .trainsRunning(Int(count))
        }
        guard count > 0 else { return (0, .noRecord) }
        let seconds = GameTime.secondsPerMinute
        let minutes = (total + seconds * count / 2) / (seconds * count)
        return (Int(min(minutes, Int64(Constants.maxMinutes))), source)
    }

    /// The fare GameCore charges between `from` and `to` under `rules`: the
    /// network's (a fare of nothing charged as the standard fare, as
    /// GameCore does), or on a high-speed line the real table's or the
    /// high-speed fare when that is more.
    static func corridorFare(_ rules: FareRules, from: Station, to: Station, highSpeed: Bool, in world: GameWorld) -> Money {
        let squared = squaredDistance(from.point, to.point)
        var fare = rules.fare(squaredDistance: squared)
        if fare <= .zero { fare = FareRules.standardFare }
        if highSpeed {
            fare = world.accounts.highSpeedFare(between: from.id, and: to.id) ?? max(fare, HighSpeed.fare(squaredDistance: squared))
        }
        return fare
    }

    /// The company's longest passenger line and its length in world units;
    /// the lowest ID among equals. Reuse the index for the fare endpoints.
    static func longestLine(in world: GameWorld, where include: (ServiceLine) -> Bool = { _ in true })
        -> (line: ServiceLine, units: Int64, stations: [StationID: Station])? {
        lazy var stations = Dictionary(world.stations.lazy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var best: (line: ServiceLine, units: Int64)?
        for line in world.lines where !line.isFreight && !line.stops.isEmpty && include(line) {
            if Task.isCancelled { return nil }
            let units = lengthUnits(of: line, in: stations)
            guard units > 0 else { continue }
            if best == nil || units > best!.units || (units == best!.units && line.id.rawValue < best!.line.id.rawValue) {
                best = (line, units)
            }
        }
        guard let best else { return nil }
        return (best.line, best.units, stations)
    }

    static func corridorCase(
        tier: HSRAirCompetitionPricingRailTier, pattern: HSRAirCompetitionPricingServicePattern, km: Int,
        delayMinutes: Int, railFare: Int
    ) -> HSRAirCompetitionPricingCase {
        let flights = km >= Constants.airMinimumKm
        return HSRAirCompetitionPricingCase(
            id: "corridor", title: "", tier: tier, pattern: pattern, rival: flights ? .domesticAir : .parallelRail,
            rivalTier: flights ? nil : parallelTier(below: tier), rivalPattern: flights ? nil : .allStop,
            km: km, railInVehicleMinutes: 0, rivalInVehicleMinutes: 0, railDelayMinutes: delayMinutes, rivalDelayMinutes: 0,
            railFare: railFare, rivalFare: 0, rivalCancelPermille: 0, dailyTrips: 0, expected: ""
        )
    }

    static func percent(_ bps: Int) -> Int {
        (bps + 50) / 100
    }

    static func tierText(_ tier: HSRAirCompetitionPricingRailTier, _ pattern: HSRAirCompetitionPricingServicePattern, in language: DisplayLanguage) -> String {
        switch (tier, pattern) {
        case (.highSpeedShinkansen, .superExpress): language.text("express high-speed rail", "高速鐵路直達車")
        case (.highSpeedShinkansen, .semiFast): language.text("semi-fast high-speed rail", "高速鐵路跳站車")
        case (.highSpeedShinkansen, .allStop): language.text("all-stations high-speed rail", "高速鐵路站站停")
        case (.limitedExpress, _): language.text("a limited express", "特急列車")
        case (.rapidRegional, _): language.text("a rapid service", "快速列車")
        case (.commuterLocal, _): language.text("a local service", "區間車")
        }
    }

    static func delayText(minutes: Int, felt: Int, source: CorridorDelaySource, in language: DisplayLanguage) -> String {
        if source == .noRecord {
            return language.text(
                "No delays recorded yet, so riders count it as on time.",
                "還沒有誤點紀錄，旅客先當它準點。"
            )
        }
        if minutes <= Constants.punctualDelayMinutes {
            return language.text(
                "On time (average delay \(minutes) min): riders accept a higher fare.",
                "準點（平均誤點 \(minutes) 分）：旅客願意付高一點的票價。"
            )
        }
        return language.text(
            "Average delay \(minutes) min feels like \(felt) min to riders, about three times as long.",
            "平均誤點 \(minutes) 分，旅客感覺像 \(felt) 分，約三倍長。"
        )
    }

    static func healthText(_ health: CorridorPricingHealth, in language: DisplayLanguage) -> String {
        let ceiling = health.fareCeiling.wholeText, proposed = health.fareProposed.wholeText
        switch health.level {
        case .overCeiling:
            return language.text(
                "This fare, \(proposed) end to end, is above the \(ceiling) riders will pay: expect fewer riders.",
                "這個票價全程 \(proposed)，高過旅客願意付的 \(ceiling)：搭的人會變少。"
            )
        case .premiumRoom, .withinCeiling:
            return language.text(
                "Riders will pay up to \(ceiling) end to end; this fare charges \(proposed).",
                "旅客全程最多願意付 \(ceiling)；這個票價收 \(proposed)。"
            )
        }
    }

    static func airText(_ quote: HSRAirCompetitionPricingQuote, in language: DisplayLanguage) -> String {
        let rail = percent(quote.railShareBps), air = percent(quote.rivalShareBps)
        return language.text(
            "Against flights this far: trains about \(rail)% of travellers, planes \(air)%.",
            "這個距離和飛機比：火車約載 \(rail)% 旅客，飛機 \(air)%。"
        )
    }
}

extension GameWorld {
    /// Decision 1616: decision 1578's quote of the company's longest
    /// passenger line, with the fare on the stepper (`proposedRules`, or
    /// the rules charged now), or `nil` unless the company is managed (in
    /// free play fares change no one's trip), without a passenger line of
    /// two stations apart, or longer than any tier runs.
    public func corridorCompetitionInsight(for proposedRules: FareRules? = nil, in language: DisplayLanguage) -> CorridorPricingCompetitionInsight? {
        typealias Advisor = HSRAirCompetitionPricingAdvisor
        guard !Task.isCancelled, accounts.mode == .management, let longest = Advisor.longestLine(in: self) else { return nil }
        let line = longest.line
        let km = Advisor.kilometres(longest.units)
        guard let tier = Advisor.tier(of: line, km: km, in: self),
              let first = line.stops.first.flatMap({ longest.stations[$0] })
        else { return nil }
        let pattern = Advisor.pattern(of: line, tier: tier)
        // The trip the fare is read for: from the first stop to the one
        // farthest from it in a straight line.
        let ends = line.stops.lazy.compactMap { longest.stations[$0] }
        guard let far = ends.max(by: { Advisor.squaredDistance(first.point, $0.point) < Advisor.squaredDistance(first.point, $1.point) }),
              far.id != first.id
        else { return nil }
        let fareNow = Advisor.corridorFare(accounts.effectiveFareRules, from: first, to: far, highSpeed: line.isHighSpeed, in: self)
        let fareProposed = proposedRules.map { Advisor.corridorFare($0, from: first, to: far, highSpeed: line.isHighSpeed, in: self) } ?? fareNow
        let delay = Advisor.averageDelay(of: line, in: self)
        guard !Task.isCancelled else { return nil }

        // The fare charged now is the engine's reference fare; the one on
        // the stepper is that reference moved by the same ratio.
        guard let reference = HSRAirCompetitionPricingEngine.railFare(tier, pattern, km: km), fareNow > .zero else { return nil }
        let offered = min(Int64(HSRAirCompetitionPricingConstants.maxFare),
                          max(1, Int64(reference) * fareProposed.amount / fareNow.amount))
        let railFare = fareProposed == fareNow ? 0 : Int(offered)
        let testCase = Advisor.corridorCase(tier: tier, pattern: pattern, km: km, delayMinutes: delay.minutes, railFare: railFare)
        guard case let .success(quote) = HSRAirCompetitionPricingEngine.quote(testCase) else { return nil }

        let ceilingCents = fareNow.amount * Int64(quote.railTolerancePermille) / 1_000 / 100 * 100
        let health = CorridorPricingHealth(
            fareNow: fareNow, fareProposed: fareProposed, fareCeiling: Money(ceilingCents),
            tolerancePermille: quote.railTolerancePermille
        )
        let tierText = Advisor.tierText(tier, pattern, in: language)
        let texts = CorridorPricingCompetitionInsight.Texts(
            corridor: language.text(
                "Longest line \(line.name): about \(km) km, run as \(tierText).",
                "最長的路線 \(line.name)：約 \(km) 公里，以\(tierText)計。"
            ),
            delay: Advisor.delayText(minutes: delay.minutes, felt: quote.railDelayPenaltyMinutes, source: delay.source, in: language),
            health: Advisor.healthText(health, in: language),
            air: testCase.rival == .domesticAir ? Advisor.airText(quote, in: language) : nil
        )
        return CorridorPricingCompetitionInsight(
            line: line.id, lineName: line.name, km: km, tier: tier, pattern: pattern, rival: testCase.rival,
            averageDelayMinutes: delay.minutes, delaySource: delay.source, health: health, quote: quote, texts: texts
        )
    }

    /// Decision 1616: on an air route's offer, how a train would share a
    /// corridor of the flight's `km` with the planes, or `nil` under 150 km
    /// (no flight to compare) or beyond the farthest a train runs. With a
    /// high-speed line of the company's, its longest one's pattern and
    /// average delay; without one, an on-time direct high-speed train. In
    /// both, at the fares the engine takes as usual for that distance.
    public func airRouteRailCompetitionHint(for listing: AirRouteListing, km: Int, in language: DisplayLanguage) -> String? {
        typealias Advisor = HSRAirCompetitionPricingAdvisor
        guard km >= HSRAirCompetitionPricingConstants.airMinimumKm, km <= HSRAirCompetitionPricingConstants.maxKm else { return nil }
        let own = Advisor.longestLine(in: self) { $0.isHighSpeed }
        let pattern = own.map { Advisor.pattern(of: $0.line, tier: .highSpeedShinkansen) } ?? .superExpress
        let delay = own.map { Advisor.averageDelay(of: $0.line, in: self) } ?? (minutes: 0, source: CorridorDelaySource.noRecord)
        let testCase = Advisor.corridorCase(tier: .highSpeedShinkansen, pattern: pattern, km: km, delayMinutes: delay.minutes, railFare: 0)
        guard case let .success(quote) = HSRAirCompetitionPricingEngine.quote(testCase) else { return nil }
        let rail = Advisor.percent(quote.railShareBps), air = Advisor.percent(quote.rivalShareBps)
        if let own {
            return language.text(
                "If high-speed rail like \(own.line.name) (average delay \(delay.minutes) min) ran these \(km) km, trains would carry about \(rail)% of travellers and planes \(air)%.",
                "若有像 \(own.line.name)（平均誤點 \(delay.minutes) 分）的高速鐵路跑這 \(km) 公里，火車約載 \(rail)% 旅客，飛機 \(air)%。"
            )
        }
        return language.text(
            "If an on-time direct high-speed line ran these \(km) km, trains would carry about \(rail)% of travellers and planes \(air)%.",
            "若有準點的高速鐵路直達車跑這 \(km) 公里，火車約載 \(rail)% 旅客，飛機 \(air)%。"
        )
    }
}

extension CorridorPricingCompetitionInsight {
    /// Decision 1655: compute ``GameWorld/corridorCompetitionInsight(for:in:)``
    /// off the main actor with structured task cancellation.
    @concurrent public static func snapshot(
        world: GameWorld, proposedRules: FareRules? = nil, in language: DisplayLanguage
    ) async -> Self? {
        guard !Task.isCancelled else { return nil }
        return world.corridorCompetitionInsight(for: proposedRules, in: language)
    }
}

extension GameSession {
    /// ``GameWorld/corridorCompetitionInsight(for:in:)`` of the world.
    public func corridorCompetitionInsight(for proposedRules: FareRules? = nil, in language: DisplayLanguage) -> CorridorPricingCompetitionInsight? {
        world.corridorCompetitionInsight(for: proposedRules, in: language)
    }

    /// ``GameWorld/airRouteRailCompetitionHint(for:km:in:)`` of the world.
    public func airRouteRailCompetitionHint(for listing: AirRouteListing, km: Int, in language: DisplayLanguage) -> String? {
        world.airRouteRailCompetitionHint(for: listing, km: km, in: language)
    }
}
