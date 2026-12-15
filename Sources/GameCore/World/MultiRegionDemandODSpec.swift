// Decision 1489 (MULTI-REGION-DEMAND-OD-SPEC): the long-distance travellers
// between the five regions of Japan on the Tokaido and Sanyo Shinkansen
// (Tokyo, Nagoya, Kansai, Sanyo, Kyushu with Yamaguchi), how many of them
// take the train rather than fly, and how they spread over the hours of a
// day.
//
// Pure values, nothing more: no rule of ``GameWorld`` reads them yet, no
// save holds them (``SavedGame/currentVersion`` stays as it is), and every
// one validates what it decodes. Whole numbers only: shares per ten
// thousand (basis points, `0...10_000`), times in whole minutes, travellers
// in whole people. The figures are game balance values ranked by the real
// corridors' relative size, not survey counts. Docs:
// `docs/decisions/1489.md`.

/// The kind of day a corridor's travellers are reckoned for.
public enum DemandDayKind: String, CaseIterable, Codable, Hashable, Sendable {
    /// A working day: business trips out in the morning, home in the
    /// evening.
    case weekdayBusiness
    /// A Saturday or Sunday: out in the late morning, back in the late
    /// afternoon.
    case weekendLeisure
    /// The long spring holidays: busy all day, and more travellers.
    case goldenWeekPeak
}

// MARK: - Corridors

/// One way of a corridor between two regions: how many travel it a day by
/// any means, how long the fastest through Shinkansen and the airline take,
/// and the portals a train crosses on the way.
public struct CorridorODPair: Hashable, Sendable {
    public let origin: RegionID
    public let destination: RegionID
    /// Travellers a day this way by any means (train, aircraft, coach), on
    /// a working day: a game balance value, `1...`
    /// ``MultiRegionDemandODSpec/maximumBaseDailyPassengers``.
    public let baseDailyPassengers: Int64
    /// The fastest through Shinkansen, in minutes, with no change of
    /// train.
    public let baselineShinkansenMinutes: Int
    /// The airline door to door (to the airport, check-in, the flight, into
    /// town), in minutes; where no airline flies the pair, the fastest road
    /// coach instead.
    public let baselineAirDoorToDoorMinutes: Int
    /// The portals (``BorderPortalSpec/id``) a train crosses from
    /// ``origin`` to ``destination``, in order, each once.
    public let portalPath: [String]
    /// The regions it runs through, ``origin`` first and ``destination``
    /// last, each once: one more than ``portalPath``.
    public let regionPath: [RegionID]

    /// The corridor, or `nil` when any part is out of shape: one region at
    /// both ends, travellers or minutes out of range, no portal, a portal
    /// named twice, or portals that do not lead from ``origin`` to
    /// ``destination`` through `portals` without coming back to a region.
    public init?(
        origin: RegionID, destination: RegionID, baseDailyPassengers: Int64, baselineShinkansenMinutes: Int,
        baselineAirDoorToDoorMinutes: Int, portalPath: [String], portals: [BorderPortalSpec] = BorderPortalCatalog.all
    ) {
        guard origin != destination,
              (1...MultiRegionDemandODSpec.maximumBaseDailyPassengers).contains(baseDailyPassengers),
              (1...MultiRegionDemandODSpec.maximumMinutes).contains(baselineShinkansenMinutes),
              (1...MultiRegionDemandODSpec.maximumMinutes).contains(baselineAirDoorToDoorMinutes),
              !portalPath.isEmpty, BorderPortalSpec.isUnique(portalPath),
              let regions = MultiRegionDemandODSpec.regionsAlong(portalPath, from: origin, in: portals),
              regions.last == destination, Set(regions).count == regions.count
        else { return nil }
        self.origin = origin
        self.destination = destination
        self.baseDailyPassengers = baseDailyPassengers
        self.baselineShinkansenMinutes = baselineShinkansenMinutes
        self.baselineAirDoorToDoorMinutes = baselineAirDoorToDoorMinutes
        self.portalPath = portalPath
        regionPath = regions
    }

    /// How many times a traveller changes train when no train runs
    /// through: once at the hub of each region between the two ends
    /// (Nagoya, Shin-Osaka, Hiroshima).
    public var transfersWithoutThroughService: Int { portalPath.count - 1 }

    /// The regions between the two ends, in the order a train meets them.
    public var intermediateRegions: [RegionID] { Array(regionPath.dropFirst().dropLast()) }
}

extension CorridorODPair: Codable {
    private enum CodingKeys: String, CodingKey {
        case origin, destination, baseDailyPassengers, baselineShinkansenMinutes, baselineAirDoorToDoorMinutes, portalPath
    }

    /// Decodes a corridor, rejecting one out of shape
    /// (``init(origin:destination:baseDailyPassengers:baselineShinkansenMinutes:baselineAirDoorToDoorMinutes:portalPath:portals:)``).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let pair = CorridorODPair(
            origin: try container.decode(RegionID.self, forKey: .origin),
            destination: try container.decode(RegionID.self, forKey: .destination),
            baseDailyPassengers: try container.decode(Int64.self, forKey: .baseDailyPassengers),
            baselineShinkansenMinutes: try container.decode(Int.self, forKey: .baselineShinkansenMinutes),
            baselineAirDoorToDoorMinutes: try container.decode(Int.self, forKey: .baselineAirDoorToDoorMinutes),
            portalPath: try container.decode([String].self, forKey: .portalPath)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .origin, in: container,
                debugDescription: "A corridor joins two regions through known portals, each once, with travellers and minutes in range."
            )
        }
        self = pair
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(origin, forKey: .origin)
        try container.encode(destination, forKey: .destination)
        try container.encode(baseDailyPassengers, forKey: .baseDailyPassengers)
        try container.encode(baselineShinkansenMinutes, forKey: .baselineShinkansenMinutes)
        try container.encode(baselineAirDoorToDoorMinutes, forKey: .baselineAirDoorToDoorMinutes)
        try container.encode(portalPath, forKey: .portalPath)
    }
}

// MARK: - The train's share against the airline

/// How the train's share of a corridor's travellers falls as the trip
/// grows longer: high up to three hours, falling fast through the band to
/// four hours (the "four-hour wall"), then down to a floor it never goes
/// below.
///
/// The share is read at the knots' minutes and straight between them, in
/// whole basis points; above ``contestedFromMinutes`` the airline's door to
/// door time moves it up or down, never above the share at
/// ``contestedFromMinutes`` nor below the floor.
public struct RailAirShareCurve: Hashable, Sendable {
    /// One point of the curve: the share at a trip of so many minutes.
    public struct Knot: Hashable, Codable, Sendable {
        public let minutes: Int
        public let bps: Int

        public init(minutes: Int, bps: Int) {
            self.minutes = minutes
            self.bps = bps
        }
    }

    /// The curve's points, minutes rising and shares never rising.
    public let knots: [Knot]
    /// From how long a trip on the airline competes; up to it the train
    /// keeps its share whatever the airline does.
    public let contestedFromMinutes: Int
    /// How many minutes one change of train feels like.
    public let transferPenaltyMinutes: Int
    /// How many basis points each minute the airline is slower (or faster)
    /// than the train moves the share.
    public let airAdjustmentBpsPerMinute: Int
    /// The most the airline moves the share either way, in basis points.
    public let airAdjustmentCapBps: Int

    /// The curve, or `nil` when it is out of shape: fewer than two knots,
    /// minutes not rising or out of range, shares rising or outside
    /// `1...10_000`, the contested start outside the knots, or a penalty,
    /// a rate or a cap out of range.
    public init?(
        knots: [Knot], contestedFromMinutes: Int, transferPenaltyMinutes: Int, airAdjustmentBpsPerMinute: Int,
        airAdjustmentCapBps: Int
    ) {
        guard knots.count >= 2,
              knots.allSatisfy({ (0...MultiRegionDemandODSpec.maximumMinutes).contains($0.minutes) && (1...10_000).contains($0.bps) }),
              zip(knots, knots.dropFirst()).allSatisfy({ $0.minutes < $1.minutes && $0.bps >= $1.bps }),
              (knots[0].minutes...knots[knots.count - 1].minutes).contains(contestedFromMinutes),
              (0...240).contains(transferPenaltyMinutes),
              (0...1_000).contains(airAdjustmentBpsPerMinute),
              (0...10_000).contains(airAdjustmentCapBps)
        else { return nil }
        self.knots = knots
        self.contestedFromMinutes = contestedFromMinutes
        self.transferPenaltyMinutes = transferPenaltyMinutes
        self.airAdjustmentBpsPerMinute = airAdjustmentBpsPerMinute
        self.airAdjustmentCapBps = airAdjustmentCapBps
    }

    /// The highest share, at the shortest trips.
    public var ceilingBps: Int { knots[0].bps }
    /// The lowest share, which the longest trips keep.
    public var floorBps: Int { knots[knots.count - 1].bps }

    /// The game's curve: 95 % up to an hour, 85 % at three hours, 55 % at
    /// four, 25 % at five, 15 % from seven on; a change of train is 15
    /// minutes; each minute the airline is slower or faster than the train
    /// past three hours moves the share 20 basis points, at most 1,000.
    public static let standard: RailAirShareCurve = {
        guard let curve = RailAirShareCurve(
            knots: [
                Knot(minutes: 60, bps: 9_500),
                Knot(minutes: 180, bps: 8_500),
                Knot(minutes: 240, bps: 5_500),
                Knot(minutes: 300, bps: 2_500),
                Knot(minutes: 420, bps: 1_500),
            ],
            contestedFromMinutes: 180,
            transferPenaltyMinutes: 15,
            airAdjustmentBpsPerMinute: 20,
            airAdjustmentCapBps: 1_000
        ) else { preconditionFailure("RailAirShareCurve.standard is out of shape") }
        return curve
    }()
}

extension RailAirShareCurve: Codable {
    private enum CodingKeys: String, CodingKey {
        case knots, contestedFromMinutes, transferPenaltyMinutes, airAdjustmentBpsPerMinute, airAdjustmentCapBps
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let curve = RailAirShareCurve(
            knots: try container.decode([Knot].self, forKey: .knots),
            contestedFromMinutes: try container.decode(Int.self, forKey: .contestedFromMinutes),
            transferPenaltyMinutes: try container.decode(Int.self, forKey: .transferPenaltyMinutes),
            airAdjustmentBpsPerMinute: try container.decode(Int.self, forKey: .airAdjustmentBpsPerMinute),
            airAdjustmentCapBps: try container.decode(Int.self, forKey: .airAdjustmentCapBps)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .knots, in: container,
                debugDescription: "A share curve has two or more knots, minutes rising and shares not, within its ranges."
            )
        }
        self = curve
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(knots, forKey: .knots)
        try container.encode(contestedFromMinutes, forKey: .contestedFromMinutes)
        try container.encode(transferPenaltyMinutes, forKey: .transferPenaltyMinutes)
        try container.encode(airAdjustmentBpsPerMinute, forKey: .airAdjustmentBpsPerMinute)
        try container.encode(airAdjustmentCapBps, forKey: .airAdjustmentCapBps)
    }
}

// MARK: - The hours of a day

/// How a kind of day's travellers spread over its 24 hours, per ten
/// thousand of the day, and how many more or fewer travel than on a
/// working day.
public struct HourlyWeightProfile: Hashable, Sendable {
    public let dayKind: DemandDayKind
    /// The day's travellers against a working day's, per ten thousand:
    /// `1...` ``MultiRegionDemandODSpec/maximumDayMultiplier``.
    public let dayMultiplierPerTenThousand: Int
    /// Each hour's share of the day, hour 0 first: 24 of them, together
    /// exactly `10_000`, and `0` before
    /// ``MultiRegionDemandODSpec/firstServiceHour`` (the line's night
    /// maintenance, when no Shinkansen runs).
    public let weightsBps: [Int]

    /// The profile, or `nil` when the multiplier is out of range, there are
    /// not 24 hours, an hour is below zero, the hours do not make
    /// `10_000`, or a night hour is not `0`.
    public init?(dayKind: DemandDayKind, dayMultiplierPerTenThousand: Int, weightsBps: [Int]) {
        guard (1...MultiRegionDemandODSpec.maximumDayMultiplier).contains(dayMultiplierPerTenThousand),
              weightsBps.count == MultiRegionDemandODSpec.hoursPerDay,
              weightsBps.allSatisfy({ (0...MultiRegionDemandODSpec.basisPointsScale).contains($0) }),
              weightsBps.reduce(0, +) == MultiRegionDemandODSpec.basisPointsScale,
              weightsBps.prefix(MultiRegionDemandODSpec.firstServiceHour).allSatisfy({ $0 == 0 })
        else { return nil }
        self.dayKind = dayKind
        self.dayMultiplierPerTenThousand = dayMultiplierPerTenThousand
        self.weightsBps = weightsBps
    }
}

extension HourlyWeightProfile: Codable {
    private enum CodingKeys: String, CodingKey {
        case dayKind, dayMultiplierPerTenThousand, weightsBps
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let profile = HourlyWeightProfile(
            dayKind: try container.decode(DemandDayKind.self, forKey: .dayKind),
            dayMultiplierPerTenThousand: try container.decode(Int.self, forKey: .dayMultiplierPerTenThousand),
            weightsBps: try container.decode([Int].self, forKey: .weightsBps)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .weightsBps, in: container,
                debugDescription: "A day's profile has 24 hours making 10000, none below zero, the night hours 0, and a multiplier in range."
            )
        }
        self = profile
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(dayKind, forKey: .dayKind)
        try container.encode(dayMultiplierPerTenThousand, forKey: .dayMultiplierPerTenThousand)
        try container.encode(weightsBps, forKey: .weightsBps)
    }
}

/// A day's travellers on a corridor, hour by hour: every one of them in
/// exactly one hour, none at night.
public struct HourlyDemandSchedule: Hashable, Sendable {
    public let dayKind: DemandDayKind
    /// The day's travellers, `0...`
    /// ``MultiRegionDemandODSpec/maximumDailyPassengers``.
    public let dailyPassengers: Int64
    /// Each hour's travellers, hour 0 first: 24 of them, together exactly
    /// ``dailyPassengers``, `0` before
    /// ``MultiRegionDemandODSpec/firstServiceHour``.
    public let hourlyPassengers: [Int64]

    /// The schedule, or `nil` when the day is out of range, there are not
    /// 24 hours, an hour is below zero or above the day, the hours do not
    /// add up to the day, or a night hour has anyone.
    public init?(dayKind: DemandDayKind, dailyPassengers: Int64, hourlyPassengers: [Int64]) {
        guard (0...MultiRegionDemandODSpec.maximumDailyPassengers).contains(dailyPassengers),
              hourlyPassengers.count == MultiRegionDemandODSpec.hoursPerDay,
              hourlyPassengers.allSatisfy({ (0...dailyPassengers).contains($0) }),
              hourlyPassengers.reduce(0, +) == dailyPassengers,
              hourlyPassengers.prefix(MultiRegionDemandODSpec.firstServiceHour).allSatisfy({ $0 == 0 })
        else { return nil }
        self.dayKind = dayKind
        self.dailyPassengers = dailyPassengers
        self.hourlyPassengers = hourlyPassengers
    }
}

extension HourlyDemandSchedule: Codable {
    private enum CodingKeys: String, CodingKey {
        case dayKind, dailyPassengers, hourlyPassengers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let schedule = HourlyDemandSchedule(
            dayKind: try container.decode(DemandDayKind.self, forKey: .dayKind),
            dailyPassengers: try container.decode(Int64.self, forKey: .dailyPassengers),
            hourlyPassengers: try container.decode([Int64].self, forKey: .hourlyPassengers)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .hourlyPassengers, in: container,
                debugDescription: "A day's schedule has 24 hours adding up to the day, none below zero, no one at night."
            )
        }
        self = schedule
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(dayKind, forKey: .dayKind)
        try container.encode(dailyPassengers, forKey: .dailyPassengers)
        try container.encode(hourlyPassengers, forKey: .hourlyPassengers)
    }
}

// MARK: - Which regions are open

/// The regions the player has opened, each once, in the order of
/// ``RegionID/allCases``.
public struct RegionUnlockMask: Hashable, Sendable {
    public let regions: [RegionID]

    /// The regions in `regions`, each once, in the order of
    /// ``RegionID/allCases``.
    public init(_ regions: [RegionID]) {
        self.regions = RegionID.allCases.filter(regions.contains)
    }

    /// No region open.
    public static let nothingUnlocked = RegionUnlockMask([])
    /// The five regions the corridors join.
    public static let fiveCorridorRegions = RegionUnlockMask(MultiRegionDemandODSpec.corridorRegions)

    public func contains(_ region: RegionID) -> Bool { regions.contains(region) }

    /// These regions and `region`.
    public func unlocking(_ region: RegionID) -> RegionUnlockMask { RegionUnlockMask(regions + [region]) }
}

extension RegionUnlockMask: Codable {
    private enum CodingKeys: String, CodingKey {
        case regions
    }

    /// Decodes the regions, in any order, rejecting one named twice.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let regions = try container.decode([RegionID].self, forKey: .regions)
        guard Set(regions).count == regions.count else {
            throw DecodingError.dataCorruptedError(forKey: .regions, in: container, debugDescription: "Each open region is named once.")
        }
        self.init(regions)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(regions, forKey: .regions)
    }
}

// MARK: - What the engine reckons

/// A corridor's travellers on one kind of day, and how many of them take
/// the train.
public struct CorridorDemandEstimate: Hashable, Sendable {
    /// How much of the corridor the player's regions reach.
    public enum Access: String, CaseIterable, Codable, Hashable, Sendable {
        /// Both ends and every region between are open: the whole demand.
        case fullOD
        /// One end is open, or a region between is not: the travellers
        /// come in at the open region's edge, at a discount
        /// (``MultiRegionDemandODSpec/externalBoundaryShareBps``).
        case externalBoundary
        /// Neither end is open: no one.
        case dormant
    }

    public let origin: RegionID
    public let destination: RegionID
    public let dayKind: DemandDayKind
    public let access: Access
    /// The train's time it was reckoned with, in minutes.
    public let actualRailMinutes: Int
    /// The changes of train it was reckoned with.
    public let transferCount: Int
    /// The train's time as it feels: its minutes and each change's penalty.
    public let effectiveRailMinutes: Int
    /// The train's share of the travellers, in basis points.
    public let railShareBps: Int
    /// How many basis points the share would gain with no change of
    /// train: `0` when it already runs through.
    public let throughServiceGainBps: Int
    /// The day's travellers this way by any means.
    public let totalTravellers: Int64
    /// The day's travellers this way by train.
    public let railPassengers: Int64
    /// The portals a train crosses, in order.
    public let portalPath: [String]

    /// The estimate, or `nil` when any part is out of shape: one region at
    /// both ends, minutes, changes, shares or travellers out of range, more
    /// by train than in all, anyone on a dormant corridor, or a portal
    /// list empty or naming one twice.
    public init?(
        origin: RegionID, destination: RegionID, dayKind: DemandDayKind, access: Access, actualRailMinutes: Int, transferCount: Int,
        effectiveRailMinutes: Int, railShareBps: Int, throughServiceGainBps: Int, totalTravellers: Int64, railPassengers: Int64,
        portalPath: [String]
    ) {
        let scale = MultiRegionDemandODSpec.basisPointsScale
        guard origin != destination,
              (0...MultiRegionDemandODSpec.maximumMinutes).contains(actualRailMinutes),
              (0...MultiRegionDemandODSpec.maximumTransfers).contains(transferCount),
              effectiveRailMinutes >= actualRailMinutes,
              (0...scale).contains(railShareBps), (0...scale).contains(throughServiceGainBps),
              railShareBps + throughServiceGainBps <= scale,
              (0...MultiRegionDemandODSpec.maximumDailyPassengers).contains(totalTravellers),
              (0...totalTravellers).contains(railPassengers),
              access != .dormant || railPassengers == 0,
              !portalPath.isEmpty, BorderPortalSpec.isUnique(portalPath)
        else { return nil }
        self.origin = origin
        self.destination = destination
        self.dayKind = dayKind
        self.access = access
        self.actualRailMinutes = actualRailMinutes
        self.transferCount = transferCount
        self.effectiveRailMinutes = effectiveRailMinutes
        self.railShareBps = railShareBps
        self.throughServiceGainBps = throughServiceGainBps
        self.totalTravellers = totalTravellers
        self.railPassengers = railPassengers
        self.portalPath = portalPath
    }
}

extension CorridorDemandEstimate: Codable {
    private enum CodingKeys: String, CodingKey {
        case origin, destination, dayKind, access, actualRailMinutes, transferCount, effectiveRailMinutes, railShareBps,
             throughServiceGainBps, totalTravellers, railPassengers, portalPath
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let estimate = CorridorDemandEstimate(
            origin: try container.decode(RegionID.self, forKey: .origin),
            destination: try container.decode(RegionID.self, forKey: .destination),
            dayKind: try container.decode(DemandDayKind.self, forKey: .dayKind),
            access: try container.decode(Access.self, forKey: .access),
            actualRailMinutes: try container.decode(Int.self, forKey: .actualRailMinutes),
            transferCount: try container.decode(Int.self, forKey: .transferCount),
            effectiveRailMinutes: try container.decode(Int.self, forKey: .effectiveRailMinutes),
            railShareBps: try container.decode(Int.self, forKey: .railShareBps),
            throughServiceGainBps: try container.decode(Int.self, forKey: .throughServiceGainBps),
            totalTravellers: try container.decode(Int64.self, forKey: .totalTravellers),
            railPassengers: try container.decode(Int64.self, forKey: .railPassengers),
            portalPath: try container.decode([String].self, forKey: .portalPath)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .railPassengers, in: container,
                debugDescription: "An estimate joins two regions, its shares within 10000 and no more by train than in all."
            )
        }
        self = estimate
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(origin, forKey: .origin)
        try container.encode(destination, forKey: .destination)
        try container.encode(dayKind, forKey: .dayKind)
        try container.encode(access, forKey: .access)
        try container.encode(actualRailMinutes, forKey: .actualRailMinutes)
        try container.encode(transferCount, forKey: .transferCount)
        try container.encode(effectiveRailMinutes, forKey: .effectiveRailMinutes)
        try container.encode(railShareBps, forKey: .railShareBps)
        try container.encode(throughServiceGainBps, forKey: .throughServiceGainBps)
        try container.encode(totalTravellers, forKey: .totalTravellers)
        try container.encode(railPassengers, forKey: .railPassengers)
        try container.encode(portalPath, forKey: .portalPath)
    }
}

/// The travellers by train through one portal in a day, each way.
///
/// East is the portal's ``BorderPortalSpec/fromRegion`` to its
/// ``BorderPortalSpec/toRegion``: the four Tokaido and Sanyo Shinkansen
/// portals of ``BorderPortalCatalog/japan`` all point that way.
public struct PortalTrafficSummary: Hashable, Sendable {
    public let portalID: String
    public let fromRegion: RegionID
    public let toRegion: RegionID
    public let eastboundPassengers: Int64
    public let westboundPassengers: Int64

    /// The summary, or `nil` for an empty name, one region on both sides
    /// or a count below zero.
    public init?(portalID: String, fromRegion: RegionID, toRegion: RegionID, eastboundPassengers: Int64, westboundPassengers: Int64) {
        guard !portalID.isEmpty, fromRegion != toRegion, eastboundPassengers >= 0, westboundPassengers >= 0 else { return nil }
        self.portalID = portalID
        self.fromRegion = fromRegion
        self.toRegion = toRegion
        self.eastboundPassengers = eastboundPassengers
        self.westboundPassengers = westboundPassengers
    }

    /// Both ways together, no higher than `Int64.max`.
    public var totalPassengers: Int64 { MultiRegionDemandODEngine.saturatingAdd(eastboundPassengers, westboundPassengers) }
}

extension PortalTrafficSummary: Codable {
    private enum CodingKeys: String, CodingKey {
        case portalID, fromRegion, toRegion, eastboundPassengers, westboundPassengers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let summary = PortalTrafficSummary(
            portalID: try container.decode(String.self, forKey: .portalID),
            fromRegion: try container.decode(RegionID.self, forKey: .fromRegion),
            toRegion: try container.decode(RegionID.self, forKey: .toRegion),
            eastboundPassengers: try container.decode(Int64.self, forKey: .eastboundPassengers),
            westboundPassengers: try container.decode(Int64.self, forKey: .westboundPassengers)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .portalID, in: container,
                debugDescription: "A portal's traffic names it, two regions and counts of 0 or more."
            )
        }
        self = summary
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(portalID, forKey: .portalID)
        try container.encode(fromRegion, forKey: .fromRegion)
        try container.encode(toRegion, forKey: .toRegion)
        try container.encode(eastboundPassengers, forKey: .eastboundPassengers)
        try container.encode(westboundPassengers, forKey: .westboundPassengers)
    }
}

// MARK: - The tables

/// The corridors between the five regions, the hours of each kind of day
/// and the limits every value keeps to.
public enum MultiRegionDemandODSpec {
    /// The five regions the corridors join, west to east along the line.
    public static let corridorRegions: [RegionID] = [.fukuoka, .jpSanyo, .jpKansai, .jpNagoya, .jpTokyo]

    /// A whole in basis points.
    public static let basisPointsScale = 10_000
    public static let hoursPerDay = 24
    /// The first hour a Shinkansen runs; hours before it are the line's
    /// night maintenance, with no one aboard.
    public static let firstServiceHour = 6
    /// The share of a corridor's travellers that come in at the edge of an
    /// open region when the other end, or a region between, is not open.
    public static let externalBoundaryShareBps = 3_000

    /// The longest trip any value may name, in minutes.
    public static let maximumMinutes = 10_000
    /// The most changes of train reckoned with.
    public static let maximumTransfers = 9
    /// The most travellers a corridor's working day may have.
    public static let maximumBaseDailyPassengers: Int64 = 100_000_000
    /// The most travellers any day of any corridor may have.
    public static let maximumDailyPassengers: Int64 = 1_000_000_000_000
    /// The most a kind of day may multiply a working day's travellers, per
    /// ten thousand.
    public static let maximumDayMultiplier = 30_000

    /// The twenty corridors: each pair of the five regions both ways, the
    /// way listed first. Travellers are game balance values, ranked as the
    /// real corridors are (Tokyo–Kansai, Tokyo–Nagoya, Kansai–Sanyo,
    /// Kansai–Kyushu, Tokyo–Sanyo, Tokyo–Kyushu); minutes are the fastest
    /// Nozomi between Tokyo, Nagoya, Shin-Osaka, Hiroshima and Hakata, and
    /// the airline door to door (the road coach where no airline flies).
    public static let corridors: [CorridorODPair] = [
        corridorPair(.jpTokyo, .jpNagoya, base: 45_000, rail: 95, air: 360, ["portal-tokaido-east"]),
        corridorPair(.jpTokyo, .jpKansai, base: 60_000, rail: 150, air: 160, ["portal-tokaido-east", "portal-tokaido-central"]),
        corridorPair(.jpTokyo, .jpSanyo, base: 14_000, rail: 238, air: 235, ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai"]),
        corridorPair(.jpTokyo, .fukuoka, base: 12_000, rail: 295, air: 175, ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"]),
        corridorPair(.jpNagoya, .jpKansai, base: 28_000, rail: 50, air: 180, ["portal-tokaido-central"]),
        corridorPair(.jpNagoya, .jpSanyo, base: 8_000, rail: 140, air: 420, ["portal-tokaido-central", "portal-sanyo-kansai"]),
        corridorPair(.jpNagoya, .fukuoka, base: 6_000, rail: 200, air: 165, ["portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"]),
        corridorPair(.jpKansai, .jpSanyo, base: 30_000, rail: 85, air: 300, ["portal-sanyo-kansai"]),
        corridorPair(.jpKansai, .fukuoka, base: 16_000, rail: 145, air: 150, ["portal-sanyo-kansai", "portal-kanmon"]),
        corridorPair(.jpSanyo, .fukuoka, base: 18_000, rail: 62, air: 270, ["portal-kanmon"]),
    ].flatMap { $0 }

    /// The corridor from `origin` to `destination`, `nil` when there is
    /// none.
    public static func corridor(from origin: RegionID, to destination: RegionID) -> CorridorODPair? {
        corridors.first { $0.origin == origin && $0.destination == destination }
    }

    // Each hour's share of the day, hour 0 first, per ten thousand.
    // Business: out at 07–09, home at 17–20.
    static let weekdayBusinessWeights: [Int] = [
        0, 0, 0, 0, 0, 0,
        350, 900, 950, 800, 550, 450,
        400, 400, 450, 500, 600, 800,
        850, 750, 500, 350, 250, 150,
    ]
    // Leisure: out at 08–11, back at 16–19.
    static let weekendLeisureWeights: [Int] = [
        0, 0, 0, 0, 0, 0,
        200, 450, 800, 950, 900, 800,
        550, 450, 450, 550, 750, 850,
        800, 650, 400, 250, 150, 50,
    ]
    // The long holidays: busy from the first train to the evening.
    static let goldenWeekPeakWeights: [Int] = [
        0, 0, 0, 0, 0, 0,
        400, 700, 800, 800, 750, 700,
        650, 650, 650, 650, 700, 700,
        650, 500, 350, 200, 100, 50,
    ]

    /// The three kinds of day, in the order of ``DemandDayKind/allCases``:
    /// a weekend day has 92 % of a working day's travellers, a Golden Week
    /// day 140 %.
    public static let hourlyProfiles: [HourlyWeightProfile] = [
        hourlyProfile(.weekdayBusiness, multiplier: 10_000, weekdayBusinessWeights),
        hourlyProfile(.weekendLeisure, multiplier: 9_200, weekendLeisureWeights),
        hourlyProfile(.goldenWeekPeak, multiplier: 14_000, goldenWeekPeakWeights),
    ]

    /// The profile of `dayKind`.
    public static func profile(for dayKind: DemandDayKind) -> HourlyWeightProfile {
        guard let profile = hourlyProfiles.first(where: { $0.dayKind == dayKind }) else {
            preconditionFailure("MultiRegionDemandODSpec has no profile for \(dayKind)")
        }
        return profile
    }

    /// The regions a train crossing `path` from `origin` is in, `origin`
    /// first: one more than `path`; `nil` when a portal is not among
    /// `portals` or does not touch the region the train is in.
    static func regionsAlong(_ path: [String], from origin: RegionID, in portals: [BorderPortalSpec]) -> [RegionID]? {
        var regions = [origin]
        var current = origin
        for id in path {
            guard let portal = BorderPortalCatalog.portal(id: id, in: portals), let next = portal.region(across: current) else { return nil }
            regions.append(next)
            current = next
        }
        return regions
    }

    private static func corridorPair(
        _ a: RegionID, _ b: RegionID, base: Int64, rail: Int, air: Int, _ path: [String]
    ) -> [CorridorODPair] {
        guard let forward = CorridorODPair(
                  origin: a, destination: b, baseDailyPassengers: base, baselineShinkansenMinutes: rail,
                  baselineAirDoorToDoorMinutes: air, portalPath: path
              ),
              let backward = CorridorODPair(
                  origin: b, destination: a, baseDailyPassengers: base, baselineShinkansenMinutes: rail,
                  baselineAirDoorToDoorMinutes: air, portalPath: Array(path.reversed())
              )
        else { preconditionFailure("MultiRegionDemandODSpec: \(a.rawValue)–\(b.rawValue) is out of shape") }
        return [forward, backward]
    }

    private static func hourlyProfile(_ dayKind: DemandDayKind, multiplier: Int, _ weights: [Int]) -> HourlyWeightProfile {
        guard let profile = HourlyWeightProfile(dayKind: dayKind, dayMultiplierPerTenThousand: multiplier, weightsBps: weights) else {
            preconditionFailure("MultiRegionDemandODSpec: the \(dayKind.rawValue) profile is out of shape")
        }
        return profile
    }
}
