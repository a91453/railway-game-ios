// The deeper economy (decision 1802): what a ride or a load earns for the
// climb it makes, what a punctual line earns, express cargo that pays by
// how soon it arrives (`Freight/ExpressCargo.swift`) and the government's
// contracts (`GovernmentContracts.swift`), all behind one switch,
// ``GameWorld/economyDepth``, off in a new world and in saves from before
// it: a world without it charges and pays exactly what it did.
//
// Nothing here takes money away: a descent, a late train and a slow parcel
// earn at least what they earned without it, and a contract not met is not
// fined.
//
// Everything is whole numbers, in thousandths where a share is meant. The
// rules are this project's own (decision 1802 says where each number comes
// from); the owner's references have none of them.

/// The rules of the climb and punctuality bonuses (decision 1802).
public enum EconomyDepthRules {
    /// How many metres of level track a metre of climb counts as.
    public static let climbFactor: Int64 = 10
    /// The most a climb adds, in thousandths.
    public static let maximumClimbPermille: Int64 = 500

    /// The trips a line must finish in a day for a punctuality bonus.
    public static let punctualityTrips: Int64 = 20
    /// The punctuality, in thousandths, from which each share of the day's
    /// fares is paid, the best first.
    public static let punctualityBonuses: [(punctuality: Int64, share: Int64)] = [(990, 50), (950, 30)]
    /// The most a line's punctuality bonus comes to in a day, before the
    /// region's multiplier: NT$100,000.
    public static let maximumPunctualityBonus: Money = 10_000_000

    /// How much more the region's prices let a world pay.
    public static let regionMultipliers: ClosedRange<Int64> = 1...4

    /// What climbing `climb` world units over a straight line of `distance`
    /// world units adds, in thousandths, rounded down: nothing for a
    /// descent or for no distance, at most ``maximumClimbPermille``.
    public static func climbPermille(climb: Int64, distance: Int64) -> Int64 {
        guard climb > 0, distance > 0 else { return 0 }
        // Beyond the cap the quotient is not needed, so nothing overflows.
        guard climb < distance else { return maximumClimbPermille }
        return min(maximumClimbPermille, climbFactor * climb * 1_000 / distance)
    }

    /// `distance` with what the climb adds to it, rounded down.
    public static func billedDistance(_ distance: Int64, climbPermille: Int64) -> Int64 {
        distance + distance * climbPermille / 1_000
    }

    /// The bonus of a line that took `fares` in a day of `trips` trips, of
    /// which `late` were late, in whole dollars, half up.
    public static func punctualityBonus(fares: Money, trips: Int64, late: Int64, regionMultiplier: Int64) -> Money {
        guard trips >= punctualityTrips, fares > .zero else { return .zero }
        let punctuality = (trips - late) * 1_000 / trips
        guard let share = punctualityBonuses.first(where: { punctuality >= $0.punctuality })?.share else { return .zero }
        return min(GameWorld.roundedDollars(fares.amount * share, over: 100 * 1_000), Money(maximumPunctualityBonus.amount * regionMultiplier))
    }
}

/// What a world with the deeper economy keeps (decision 1802).
public struct EconomyDepth: Hashable, Sendable {
    /// What the contracts are drawn from.
    public let seed: UInt32
    /// What the region's prices multiply the bonuses' and contracts' limits
    /// by, set when the world is made (``EconomyDepthRules/regionMultipliers``).
    public let regionMultiplier: Int64
    /// The day it was turned on.
    public let startedDay: Int64
    /// This month's contract on offer, if any.
    public internal(set) var offer: GovernmentContract?
    /// The contracts in hand, at most ``GovernmentContracts/capacity``, by ID.
    public internal(set) var active: [GovernmentContract] = []
    /// The last ``GovernmentContracts/keptResults`` results, oldest first.
    public internal(set) var results: [GovernmentContractResult] = []
    /// What the contracts have earned and is not yet paid: paid on the first
    /// of the month.
    public internal(set) var owed: Money = .zero
    /// What the contracts have paid so far, in all.
    public internal(set) var paid: Money = .zero
    /// What punctuality has paid so far, in all.
    public internal(set) var punctualityPaid: Money = .zero
    /// The passenger trains that left each station in walking reach of an
    /// airport today: a midnight reads and clears them.
    var airportDepartures: [StationID: Int64] = [:]
    /// The airports a station in walking reach has served as well as a link
    /// must (``GovernmentContracts/linkDepartures``) on some day.
    public internal(set) var servedAirports: Set<Int> = []
    /// The airports a link was ever offered for: each once a game.
    public internal(set) var offeredAirports: Set<Int> = []
    /// The next contract ID to hand out.
    public internal(set) var nextID = 1

    init(seed: UInt32, regionMultiplier: Int64, startedDay: Int64) {
        self.seed = seed
        self.regionMultiplier = regionMultiplier
        self.startedDay = startedDay
    }
}

/// Immutable reference box combining optional deeper-economy state (decision
/// 1802), non-standard world rule modifiers (decision 1800) and what is built
/// underground (decision 1854) into a single 8-byte pointer on ``GameWorld``, keeping stack frames within decision 590's
/// limit while preserving zero heap allocations for default worlds.
///
/// Always normalized to `nil` when `economyDepth == nil`, `ruleModifiers ==
/// .standard` and `underground == .empty`, so synthesized ``GameWorld`` equality stays canonical even after setting and
/// resetting any of them. Every mutation stores a fresh immutable box, so
/// world copies never share mutable state across threads.
final class WorldExtrasBox: Hashable, Sendable {
    let economyDepth: EconomyDepth?
    let ruleModifiers: WorldRuleModifiers
    let underground: UndergroundLedger

    private init(economyDepth: EconomyDepth?, ruleModifiers: WorldRuleModifiers, underground: UndergroundLedger) {
        self.economyDepth = economyDepth
        self.ruleModifiers = ruleModifiers
        self.underground = underground
    }

    static func make(economyDepth: EconomyDepth?, ruleModifiers: WorldRuleModifiers, underground: UndergroundLedger) -> WorldExtrasBox? {
        guard economyDepth != nil || ruleModifiers != .standard || underground != .empty else { return nil }
        return WorldExtrasBox(economyDepth: economyDepth, ruleModifiers: ruleModifiers, underground: underground)
    }

    static func == (lhs: WorldExtrasBox, rhs: WorldExtrasBox) -> Bool {
        lhs === rhs || (lhs.economyDepth == rhs.economyDepth && lhs.ruleModifiers == rhs.ruleModifiers && lhs.underground == rhs.underground)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(economyDepth)
        hasher.combine(ruleModifiers)
        hasher.combine(underground)
    }
}

extension GameWorld {
    // MARK: - The switch

    /// Whether the deeper economy is on (decision 1802): off in a new world
    /// and in saves from before it. Set by
    /// ``setEconomyDepth(_:seed:regionMultiplier:)`` only.
    public var economyDepth: Bool { worldExtrasBox?.economyDepth != nil }

    /// Turns the deeper economy on or off (decision 1802). Free. Turned on,
    /// its contracts are drawn from `seed`, the first on the first of the
    /// next month, and its limits are multiplied by `regionMultiplier`,
    /// brought into ``EconomyDepthRules/regionMultipliers``; a world that
    /// has it on keeps what it has. Turned off, its contracts and what they
    /// were owed are forgotten, express yards send ordinary goods, and
    /// express cargo on board goes on as goods.
    public mutating func setEconomyDepth(_ enabled: Bool, seed: UInt32 = 0, regionMultiplier: Int64 = 1) {
        guard enabled != economyDepth else { return }
        guard enabled else {
            economyDepthState = nil
            freight?.dropExpress()
            return
        }
        let range = EconomyDepthRules.regionMultipliers
        economyDepthState = EconomyDepth(
            seed: seed, regionMultiplier: min(max(regionMultiplier, range.lowerBound), range.upperBound), startedDay: dayIndex(of: clock.now)
        )
    }

    // MARK: - Climbing

    /// The height of the rails at station `id`: at the middle of its
    /// platform, the lowest of them when it has several; `nil` for a
    /// station with no platform on the track.
    func platformRailHeight(of id: StationID) -> Int64? {
        network.platforms(of: id).compactMap { platform in
            network.geometry(of: platform.edge)?.height(at: platform.start + platform.length / 2)
        }.min()
    }

    /// What the climb from station `origin` to station `destination` adds
    /// to a fare and to the distance cargo pays for, in thousandths: 0
    /// while the deeper economy is off, downhill, and where a station has
    /// no platform.
    public func climbPermille(from origin: StationID, to destination: StationID) -> Int64 {
        guard economyDepth, origin != destination, let low = platformRailHeight(of: origin), let high = platformRailHeight(of: destination),
              high > low, let squared = squaredDistance(from: origin, to: destination) else { return 0 }
        return EconomyDepthRules.climbPermille(climb: high - low, distance: FixedPoint.squareRoot(squared))
    }

    // MARK: - Punctuality

    /// What line `id`'s punctuality on day `day` is worth: nothing while the
    /// deeper economy or the line accounts are off, for a freight line, and
    /// without realistic operation, which alone counts trips.
    public func punctualityBonus(of id: LineID, onDay day: Int64) -> Money {
        guard let depth = worldExtrasBox?.economyDepth, let line = line(id: id), !line.isFreight,
              let tally = lineDays(id).first(where: { $0.day == day })?.tally else { return .zero }
        return EconomyDepthRules.punctualityBonus(
            fares: tally.fareRevenue, trips: tally.trips, late: tally.lateTrips, regionMultiplier: depth.regionMultiplier
        )
    }

    // MARK: - Midnight

    /// The deeper economy's midnight, the end of day `day`: the lines'
    /// punctuality of the day is paid, the contracts in hand are judged, and
    /// as the next day begins a month what they earned is paid and the
    /// month's contract drawn. Each payment is a `monthlySubsidy` row at
    /// `time`, taxable as the city's are. Managed midnights only.
    mutating func settleEconomyDepth(day: Int64, time: GameTime) {
        guard economyDepth else { return }
        let bonus = lines.reduce(Money.zero) { $0 + punctualityBonus(of: $1.id, onDay: day) }
        if bonus > .zero {
            economyDepthState!.punctualityPaid = Self.accrued(economyDepthState!.punctualityPaid, bonus)
            paySubsidy(bonus, day: day, time: time)
        }
        judgeContracts(endingWith: day)
        let next = day + 1
        guard GameCalendar.date(ofDay: next).day == 1 else { return }
        let owed = economyDepthState!.owed
        if owed > .zero {
            economyDepthState!.paid = Self.accrued(economyDepthState!.paid, owed)
            economyDepthState!.owed = .zero
            paySubsidy(owed, day: day, time: time)
        }
        drawContract(month: GameCalendar.monthIndex(ofDay: next), day: next)
    }

    private mutating func paySubsidy(_ amount: Money, day: Int64, time: GameTime) {
        write(LedgerEntry(kind: .monthlySubsidy, time: time, amount: amount, breakdown: [LedgerLine(item: .subsidy, amount: amount)]), day: day)
    }

    /// `total` and `amount` together, stopping at the most a save holds.
    static func accrued(_ total: Money, _ amount: Money) -> Money {
        Money(min(total.amount + amount.amount, maximumAccrued / 100 * 100))
    }

    // MARK: - Validation

    /// Why what the deeper economy keeps breaks a rule, or `nil`.
    func economyDepthProblem() -> String? {
        guard let depth = worldExtrasBox?.economyDepth else {
            return freight?.hasExpress == true ? "Express cargo needs a world with the deeper economy." : nil
        }
        let today = dayIndex(of: clock.now)
        guard EconomyDepthRules.regionMultipliers.contains(depth.regionMultiplier), depth.startedDay <= today else {
            return "The deeper economy's region multiplier is 1 to 4, and it began by today."
        }
        let hour = CompanyAccounts.floorDivide(clock.now.seconds, GameTime.secondsPerHour)
        guard freight?.loads.allSatisfy({ $0.groups.allSatisfy { ($0.loadedHour ?? hour) <= hour } }) ?? true else {
            return "Express cargo was loaded by now."
        }
        for money in [depth.owed, depth.paid, depth.punctualityPaid] {
            guard money >= .zero, money.amount % 100 == 0, money.amount <= Self.maximumAccrued else {
                return "What the deeper economy owes and has paid is whole dollars, none negative."
            }
        }
        guard depth.airportDepartures.allSatisfy({ station(id: $0.key) != nil && (1...Self.maximumHourly).contains($0.value) }) else {
            return "The trains counted for an airport left a station that exists."
        }
        return contractsProblem(depth, today: today)
    }
}

// MARK: - Codable

/// Every key but the seed, the multiplier, the first day and the next ID is
/// left out while it holds nothing.
extension EconomyDepth: Codable {
    private enum CodingKeys: String, CodingKey {
        case seed, regionMultiplier, startedDay, offer, active, results, owed, paid, punctualityPaid
        case airportDepartures, servedAirports, offeredAirports, nextID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        seed = try container.decode(UInt32.self, forKey: .seed)
        regionMultiplier = try container.decode(Int64.self, forKey: .regionMultiplier)
        startedDay = try container.decode(Int64.self, forKey: .startedDay)
        offer = try container.decodeIfPresent(GovernmentContract.self, forKey: .offer)
        active = try container.decodeIfPresent([GovernmentContract].self, forKey: .active) ?? []
        results = try container.decodeIfPresent([GovernmentContractResult].self, forKey: .results) ?? []
        owed = try container.decodeIfPresent(Money.self, forKey: .owed) ?? .zero
        paid = try container.decodeIfPresent(Money.self, forKey: .paid) ?? .zero
        punctualityPaid = try container.decodeIfPresent(Money.self, forKey: .punctualityPaid) ?? .zero
        // `[[station, trains], …]`, by ascending station.
        for pair in try container.decodeIfPresent([[Int64]].self, forKey: .airportDepartures) ?? [] {
            guard pair.count == 2, let raw = Int(exactly: pair[0]), airportDepartures[StationID(rawValue: raw)] == nil else {
                throw DecodingError.dataCorruptedError(
                    forKey: .airportDepartures, in: container, debugDescription: "Each count is a station and its trains, once each."
                )
            }
            airportDepartures[StationID(rawValue: raw)] = pair[1]
        }
        servedAirports = Set(try container.decodeIfPresent([Int].self, forKey: .servedAirports) ?? [])
        offeredAirports = Set(try container.decodeIfPresent([Int].self, forKey: .offeredAirports) ?? [])
        nextID = try container.decode(Int.self, forKey: .nextID)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(seed, forKey: .seed)
        try container.encode(regionMultiplier, forKey: .regionMultiplier)
        try container.encode(startedDay, forKey: .startedDay)
        try container.encodeIfPresent(offer, forKey: .offer)
        if !active.isEmpty { try container.encode(active, forKey: .active) }
        if !results.isEmpty { try container.encode(results, forKey: .results) }
        if owed != .zero { try container.encode(owed, forKey: .owed) }
        if paid != .zero { try container.encode(paid, forKey: .paid) }
        if punctualityPaid != .zero { try container.encode(punctualityPaid, forKey: .punctualityPaid) }
        if !airportDepartures.isEmpty {
            try container.encode(airportDepartures.keys.sorted().map { [Int64($0.rawValue), airportDepartures[$0]!] }, forKey: .airportDepartures)
        }
        if !servedAirports.isEmpty { try container.encode(servedAirports.sorted(), forKey: .servedAirports) }
        if !offeredAirports.isEmpty { try container.encode(offeredAirports.sorted(), forKey: .offeredAirports) }
        try container.encode(nextID, forKey: .nextID)
    }
}
