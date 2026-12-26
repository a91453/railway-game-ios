// Decision 400, sequel 10i-2: the company's buses, feeding its stations.
// A route runs along the roads (``RoadGrid``) from its stops to the train
// station it feeds; the land within ``BusRoute/stopReach`` of a stop that
// no station reaches on foot joins that station's share, and its riders
// take the bus to the train: walk to the stop, wait half the headway,
// ride at ``BusRoute/metresPerHour``. Their door-to-door minutes take the
// place of one end's walk in the mode shift (decision 332), and each pays
// one bus fare, booked to the route's own day (`dailyBuses`).
//
// The balance (decision 400's sequel of 2026-10-25): the land a stop
// reaches rides half as much as the land a station reaches on foot
// (``BusRoute/riderShare``), riders take the bus home again from the
// train, and a route costs ``BusRoute/costPerKilometre`` for every
// kilometre its buses run.
//
// The player draws a route from its stops, and GameCore finds the way
// along the roads; a real route the app sells is laid with its real
// lengths, motorway stretches and all (the roads GameCore keeps have no
// motorways: decision 400's author's choice B). GameCore reads no real
// data: the app gives the stops and lengths as numbers, as it gives a
// bought line's riders (decision 315).
//
// The references: geo-scene's `BusEngine.ts` moves real buses from their
// GPS and draws them; the Taiwan rail site's bus transfers list each
// station's stops within 600 m, the walk 1.25 times the straight line at
// 75 m a minute (`great_circle_x1.25_at_75m_per_min`), kept here. Neither
// runs buses of a company's own (gap): the rest is the project's own.
//
// Decision 438: a city route has no station of its own: it runs from its
// first stop to its last and carries the trips between its stops' land
// (``BusRoute/localShare`` of a station's share, to the stops with the most
// people, the short ones walking and the slow ones taking a scooter, as the
// trains' do), and when one of its stops is within ``BusRoute/stopReach``
// of a station it feeds that station as a feeder does. A bus holds
// ``BusRoute/capacity``; the riders past that stay off. The island city's
// buses earn a fixed sum while its metro's grows with the town (g11.js),
// and a bus holds far fewer than a train: the capacity keeps
// the buses below the trains here. The trips between stops are the
// project's own (gap): no reference runs town buses on demand.

/// A bus route's number, handed out in order and never used again.
public struct BusRouteID: RawRepresentable, Hashable, Comparable, Codable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static func < (lhs: BusRouteID, rhs: BusRouteID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// When a route's buses leave its first stop.
public enum BusService: Hashable, Sendable {
    /// One every so many minutes, all day.
    case every(minutes: Int64)
    /// At these minutes of the day (0 to 1439), in order: a real
    /// route's timetable.
    case runs([Int64])
    /// Headways by time of day aligned with ``ServiceDay/standard``:
    /// peak (07:00–10:00, 16:00–20:00), off-peak (10:00–16:00, 20:00–21:00),
    /// and low/night (21:00–07:00, or `nil` when overnight service rests).
    case schedule(peak: Int64, offPeak: Int64, low: Int64?)

    /// The longest headway set: half a day.
    public static let longestHeadway: Int64 = 720
    /// The most runs a day.
    public static let maximumRuns = 480

    var isValid: Bool {
        switch self {
        case .every(let minutes):
            (1...Self.longestHeadway).contains(minutes)
        case .runs(let minutes):
            (1...Self.maximumRuns).contains(minutes.count) && minutes.allSatisfy { (0..<GameTime.minutesPerDay).contains($0) }
                && zip(minutes, minutes.dropFirst()).allSatisfy { $0 < $1 }
        case .schedule(let peak, let offPeak, let low):
            (1...Self.longestHeadway).contains(peak) && (1...Self.longestHeadway).contains(offPeak)
                && (low.map { (1...Self.longestHeadway).contains($0) } ?? true)
        }
    }

    /// The target headway in minutes for `level`, or `nil` when service rests.
    public func targetMinutes(for level: ServiceLevel) -> Int64? {
        switch self {
        case .every(let minutes):
            return minutes
        case .runs:
            return minutesApart
        case .schedule(let peak, let offPeak, let low):
            switch level {
            case .peak: return peak
            case .offPeak: return offPeak
            case .low: return low
            }
        }
    }

    /// The minutes between buses it sets: the headway, the runs' average gap,
    /// or the daytime weighted average of peak and off-peak headways.
    var minutesApart: Int64 {
        switch self {
        case .every(let minutes):
            minutes
        case .runs(let minutes):
            minutes.count < 2 ? GameTime.minutesPerDay
                : ((minutes.last! - minutes.first!) * 2 + Int64(minutes.count - 1)) / (2 * Int64(minutes.count - 1))
        case .schedule(let peak, let offPeak, _):
            (peak + offPeak + 1) / 2
        }
    }
}

/// One day of a route's takings.
public struct BusDay: Hashable, Sendable {
    public let day: Int64
    public let riders: Int64
    public let fares: Money
    public let cost: Money
    /// Public-transit operating subsidy credited for this day (always ≤ operating deficit).
    public let subsidy: Money
    /// Service satisfaction score (`0...100`) recorded when bus satisfaction feedback is active.
    public let satisfaction: Int?

    public init(day: Int64, riders: Int64, fares: Money, cost: Money, subsidy: Money = .zero, satisfaction: Int? = nil) {
        self.day = day
        self.riders = riders
        self.fares = fares
        self.cost = cost
        self.subsidy = subsidy
        self.satisfaction = satisfaction
    }
}

extension BusDay: Codable {
    private enum CodingKeys: String, CodingKey {
        case day, riders, fares, cost, subsidy, satisfaction
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        day = try container.decode(Int64.self, forKey: .day)
        riders = try container.decode(Int64.self, forKey: .riders)
        fares = try container.decode(Money.self, forKey: .fares)
        cost = try container.decode(Money.self, forKey: .cost)
        subsidy = try container.decodeIfPresent(Money.self, forKey: .subsidy) ?? .zero
        satisfaction = try container.decodeIfPresent(Int.self, forKey: .satisfaction)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(day, forKey: .day)
        try container.encode(riders, forKey: .riders)
        try container.encode(fares, forKey: .fares)
        try container.encode(cost, forKey: .cost)
        if subsidy != .zero {
            try container.encode(subsidy, forKey: .subsidy)
        }
        try container.encodeIfPresent(satisfaction, forKey: .satisfaction)
    }
}

/// Where a city route meets a station (decision 438): the station, and the
/// stop nearest it.
public struct BusTransfer: Hashable, Codable, Sendable {
    public let station: StationID
    public let stop: Int

    public init(station: StationID, stop: Int) {
        self.station = station
        self.stop = stop
    }
}

/// A bus route's vehicle tier: smaller minibuses save money on quiet rural
/// feeders, electric buses cut daily running cost on busy city routes,
/// articulated buses carry trunk demand before rail, and high-deck coaches
/// run faster with full seating for longer or scenic corridors.
public enum BusVehicleKind: String, CaseIterable, Hashable, Codable, Sendable {
    case minibus
    case standard
    case electric
    case articulated
    case coach

    /// Riders one bus carries one way.
    public var capacity: Int64 {
        switch self {
        case .minibus: 32
        case .standard: 70
        case .electric: 76
        case .articulated: 150
        case .coach: 50
        }
    }

    /// Seated places inside ``capacity``.
    public var seats: Int64 {
        switch self {
        case .minibus: 20
        case .standard: 26
        case .electric: 28
        case .articulated: 46
        case .coach: 50
        }
    }

    /// Average speed with stops, metres per hour.
    public var metresPerHour: Int64 {
        switch self {
        case .minibus: 20_000
        case .standard: 18_000
        case .electric: 19_000
        case .articulated: 17_000
        case .coach: 26_000
        }
    }

    /// Purchase price per bus.
    public var price: Money {
        switch self {
        case .minibus: Money(9_000_000)
        case .standard: Money(15_000_000)
        case .electric: Money(24_000_000)
        case .articulated: Money(32_000_000)
        case .coach: Money(26_000_000)
        }
    }

    /// Operating cost per bus-kilometre (driver, energy and upkeep).
    public var costPerKilometre: Money {
        switch self {
        case .minibus: Money(3_600)
        case .standard: Money(6_000)
        case .electric: Money(4_500)
        case .articulated: Money(9_600)
        case .coach: Money(7_200)
        }
    }
}

/// A bus route feeding a train station (decision 400, 10i-2), or a city
/// route between stops (decision 438).
public struct BusRoute: Hashable, Sendable {
    public let id: BusRouteID
    /// The train station it feeds, its last stop; `nil` for a city route
    /// (decision 438), which runs from its first stop to its last.
    public let station: StationID?
    /// Its stops, in order, each on a road cell; the station follows the
    /// last. A city route has two at least.
    public internal(set) var stops: [CellPosition]
    /// The road's metres from each stop to the next, the last to the
    /// station; a city route's, one fewer than its stops.
    public internal(set) var legMetres: [Int64]
    public internal(set) var service: BusService
    public internal(set) var buses: Int
    /// The type of bus running this route; saves before version 119 use
    /// ``BusVehicleKind/standard``.
    public internal(set) var vehicle: BusVehicleKind = .standard
    /// The trips a day its land makes, and their door-to-door minutes to
    /// the station, the people's average: worked out with the land's
    /// demand (``GameWorld/refreshLandDemand()``), 0 while it does not run.
    public internal(set) var feederTrips: Int64 = 0
    public internal(set) var feederMinutes: Int64 = 0
    /// A city route's trips a day between its own stops, and their
    /// door-to-door minutes, the trips' average (decision 438): worked out
    /// with the land's demand, 0 while it does not run.
    public internal(set) var localTrips: Int64 = 0
    public internal(set) var localMinutes: Int64 = 0
    /// The station a city route feeds, worked out with the land's demand
    /// (decision 438): the nearest within ``stopReach`` of a stop, or
    /// `nil`.
    public internal(set) var transfer: BusTransfer?
    /// Riders today, and the thousandths of one carried over.
    public internal(set) var ridersToday: Int64 = 0
    var riderThousandths: Int64 = 0
    /// The last ``keptDays`` days, oldest first.
    public internal(set) var days: [BusDay] = []

    /// How far a stop draws riders on foot: 400 m.
    public static let stopReach: Int64 = 400 * WorldCoordinate.unitsPerMetre
    /// A bus's speed with its stops: 18 km/h.
    public static let metresPerHour: Int64 = 18_000
    /// Minutes at the ends of each round trip.
    public static let layoverMinutes: Int64 = 10
    /// What a stop and a bus cost: NT$30,000 and NT$150,000.
    public static let stopPrice = Money(3_000_000)
    public static let busPrice = Money(15_000_000)
    /// A rider's fare: one fare segment, NT$15.
    public static let fare = Money(1_500)
    /// What a bus costs for each kilometre it runs, driver, fuel and
    /// upkeep: NT$60 (Taiwan's city buses, NT$52–66 a bus-kilometre;
    /// decision 438 set $20 at NT$3 a dollar, decision 499 made it NT$).
    public static let costPerKilometre = Money(6_000)
    /// The part of the land a stop reaches that rides as much as the land
    /// a station reaches on foot: a half, the rest taking a scooter or
    /// staying near home.
    public static let riderShare: (numerator: Int64, denominator: Int64) = (1, 2)
    /// The riders a bus holds one way (decision 438): 70, a full Taipei
    /// city bus.
    public static let capacity: Int64 = 70
    /// The part of the land a city route's stop reaches that rides it to
    /// its other stops, as much as the land a station reaches on foot
    /// rides the trains (decision 438): a quarter, half a feeder's.
    public static let localShare: (numerator: Int64, denominator: Int64) = (1, 4)
    /// The most stops and buses a route has.
    public static let maximumStops = 64
    public static let maximumBuses = 99
    /// The longest leg a real route is given: 200 km.
    public static let maximumLegMetres: Int64 = 200_000
    /// The days of takings kept.
    public static let keptDays = 30

    // History survives vehicle and timetable edits. Allow a full articulated
    // bus each way every minute, and ample room for fuel-adjusted running costs.
    private static let maximumDayRiders = GameTime.minutesPerDay * 2 * BusVehicleKind.articulated.capacity
    private static let dailyAmounts = Money.zero...Money(GameWorld.maximumHourly)
    /// The most road cells the way between two stops is looked for in.
    static let searchLimit = 65_536

    /// The road's metres from end to end.
    public var metres: Int64 {
        legMetres.reduce(0, +)
    }

    /// The minutes there and back, the layovers with them, rounded up.
    public var roundTripMinutes: Int64 {
        (2 * metres * 60 + vehicle.metresPerHour - 1) / vehicle.metresPerHour + Self.layoverMinutes
    }

    /// The minutes between buses at `level`, bounded by what `buses` can keep,
    /// or `nil` when no bus runs at `level`.
    public func headway(for level: ServiceLevel) -> Int64? {
        guard buses > 0, let target = service.targetMinutes(for: level) else { return nil }
        let fewest = (roundTripMinutes + Int64(buses) - 1) / Int64(buses)
        return max(target, fewest)
    }

    /// The minutes between buses: as set, but no closer than its buses
    /// can keep; `nil` with no bus. For time-of-day schedules, the effective
    /// daytime (peak + off-peak) average headway.
    public var headway: Int64? {
        guard buses > 0 else { return nil }
        let fewest = (roundTripMinutes + Int64(buses) - 1) / Int64(buses)
        switch service {
        case .every, .runs:
            return max(service.minutesApart, fewest)
        case .schedule(let peak, let offPeak, _):
            let effPeak = max(peak, fewest)
            let effOffPeak = max(offPeak, fewest)
            return (effPeak + effOffPeak + 1) / 2
        }
    }

    /// The buses that leave its first stop a day, and as many back: one
    /// each headway all day, per ``ServiceDay/standard`` band for schedules,
    /// or its runs, as many as its buses keep; none without a bus.
    public var dailyDepartures: Int64 {
        guard let headway else { return 0 }
        switch service {
        case .every:
            return GameTime.minutesPerDay / headway
        case .runs(let minutes):
            let kept = GameTime.minutesPerDay / headway
            return min(Int64(minutes.count), max(1, kept))
        case .schedule:
            let bands = ServiceDay.standard.bands
            var total: Int64 = 0
            for index in bands.indices {
                let start = Int64(bands[index].start)
                let end = index + 1 < bands.count ? Int64(bands[index + 1].start) : GameTime.minutesPerDay
                guard let bandHeadway = self.headway(for: bands[index].level), bandHeadway > 0 else { continue }
                total += (end - start) / bandHeadway
            }
            return total
        }
    }

    /// Daily potential trips threshold below which a corridor qualifies for
    /// higher rural public-service subsidy coverage.
    public static let ruralDemandThreshold: Int64 = 300

    /// Daily operating cost adjusted for today's `fuelIndex` (thousandths, 1000 = normal)
    /// and `roadCongestionBump` (thousandths). Diesel/fuel buses carry 40% fuel sensitivity,
    /// while `.electric` buses carry only 15% electricity grid variance — shielding them
    /// during oil price spikes.
    public func adjustedDailyCost(fuelIndex: Int64, roadCongestionBump: Int64) -> Money {
        let energyShare: Int64 = vehicle == .electric ? 150 : 400
        let energyMultiplier = 1_000 + ((fuelIndex - 1_000) * energyShare) / 1_000
        let totalMultiplier = max(500, energyMultiplier + roadCongestionBump)
        return Money((dailyCost.amount * totalMultiplier + 500) / 1_000)
    }

    /// Public-transit operating subsidy for a day with `fares` and `cost`.
    /// Covers part of an operating deficit (`cost > fares`) on rural corridors
    /// (70% feeder / 50% rural city) and rail feeders (35%), with +10% eco
    /// coverage (capped at 80%, or 90% during car-free promotion days) for
    /// electric buses. Never exceeds the deficit and returns zero for ghost
    /// routes with zero served demand.
    public func dailySubsidy(fares: Money, cost: Money, extraCoveragePercent: Int64 = 0) -> Money {
        guard dailyDepartures > 0, cost > fares else { return .zero }
        let potentialTrips = feederTrips + localTrips
        guard potentialTrips > 0 else { return .zero }
        let isRural = potentialTrips < Self.ruralDemandThreshold
        var coveragePercent: Int64 = if feeds != nil {
            isRural ? 70 : 35
        } else {
            isRural ? 50 : 0
        }
        if extraCoveragePercent > 0 {
            coveragePercent += extraCoveragePercent
        }
        guard coveragePercent > 0 else { return .zero }
        if vehicle == .electric {
            coveragePercent += 10
        }
        let maxCoverage: Int64 = extraCoveragePercent > 0 ? 90 : 80
        coveragePercent = min(maxCoverage, coveragePercent)
        let deficit = cost.amount - fares.amount
        return Money((deficit * coveragePercent) / 100)
    }

    /// Deterministic service satisfaction score (`0...100`) combining
    /// headway frequency (0–40), crowding / load factor (0–40), and vehicle
    /// seated comfort & ride quality (0–20).
    public func satisfactionScore(demandRiders: Int64? = nil) -> Int {
        guard let headway, dailyCapacity > 0 else { return 0 }
        let headwayPoints: Int = switch headway {
        case ...10: 40
        case 11...20: 40 - Int(headway - 10)
        case 21...30: 30 - Int(headway - 20)
        case 31...60: 20 - Int((headway - 30) / 3)
        default: 5
        }
        let loadRiders = demandRiders ?? days.last?.riders ?? (feederTrips + localTrips)
        let loadPoints: Int
        if loadRiders > dailyCapacity {
            loadPoints = 10
        } else {
            let loadPct = loadRiders * 100 / dailyCapacity
            if loadPct <= 65 {
                loadPoints = 40
            } else if loadPct <= 85 {
                loadPoints = 32
            } else {
                loadPoints = 20
            }
        }
        let comfortPoints: Int = switch vehicle {
        case .coach: 20
        case .electric: 18
        case .articulated: 14
        case .standard: 12
        case .minibus: (feederTrips + localTrips) < Self.ruralDemandThreshold ? 14 : 10
        }
        return min(100, max(0, headwayPoints + loadPoints + comfortPoints))
    }

    /// Bounded deterministic ridership multiplier in thousandths (`850...1150`)
    /// derived from `score`: 70 is neutral (1.00×), 100 adds +15%, 40 trims −15%.
    public static func satisfactionMultiplier(score: Int) -> Int64 {
        max(850, min(1_150, 1_000 + Int64(score - 70) * 5))
    }

    /// What its buses cost a day: the vehicle's ``BusVehicleKind/costPerKilometre``
    /// for each kilometre there and back of each departure, rounded half up to the cent.
    public var dailyCost: Money {
        Money((dailyDepartures * 2 * metres * vehicle.costPerKilometre.amount + 500) / 1_000)
    }

    /// The station its land rides the trains from: its own, or the one a
    /// city route meets.
    public var feeds: StationID? {
        station ?? transfer?.station
    }

    /// The most riders its buses carry a day, there and back.
    public var dailyCapacity: Int64 {
        dailyDepartures * 2 * vehicle.capacity
    }

    /// Minutes on board from stop `index` to the station, rounded half up.
    func rideMinutes(fromStop index: Int) -> Int64 {
        rideMinutes(from: index, to: legMetres.count)
    }

    /// Minutes on board between stops `a` and `b` (the station after the
    /// last), rounded half up.
    func rideMinutes(from a: Int, to b: Int) -> Int64 {
        let metres = legMetres[min(a, b)..<max(a, b)].reduce(0, +)
        return (metres * 60 + vehicle.metresPerHour / 2) / vehicle.metresPerHour
    }

    /// Minutes walking `units` in a straight line: 1.25 times as far, at
    /// 75 m a minute, rounded half up.
    static func walkMinutes(units: Int64) -> Int64 {
        let per = 75 * WorldCoordinate.unitsPerMetre * 4 / 5
        return (units + per / 2) / per
    }

    var isValid: Bool {
        ((station == nil ? 2 : 1)...Self.maximumStops).contains(stops.count) && legMetres.count == stops.count - (station == nil ? 1 : 0)
            && (station == nil || transfer == nil) && transfer.map({ stops.indices.contains($0.stop) }) ?? true
            && (0...StationDemand.maximumDailyTrips).contains(localTrips) && (0...GameTime.minutesPerDay).contains(localMinutes)
            && legMetres.allSatisfy { (0...Self.maximumLegMetres).contains($0) } && service.isValid
            && (0...Self.maximumBuses).contains(buses) && (0...StationDemand.maximumDailyTrips).contains(feederTrips)
            && feederMinutes >= 0 && feederMinutes <= GameTime.minutesPerDay
            && (0...GameWorld.maximumHourly).contains(ridersToday) && (0..<1_000).contains(riderThousandths)
            && days.count <= Self.keptDays && days.allSatisfy {
                (0...Self.maximumDayRiders).contains($0.riders)
                    && Self.dailyAmounts.contains($0.fares) && Self.dailyAmounts.contains($0.cost)
                    && Self.dailyAmounts.contains($0.subsidy)
                    && ($0.satisfaction.map { (0...100).contains($0) } ?? true)
            }
            && zip(days, days.dropFirst()).allSatisfy { $0.day < $1.day }
    }
}

// MARK: - Codable

extension BusService: Codable {
    private enum CodingKeys: String, CodingKey {
        case every, runs, schedule
    }

    private struct SchedulePayload: Codable {
        let peak: Int64
        let offPeak: Int64
        let low: Int64?
    }

    /// `{"every": minutes}`, `{"runs": [minutes]}`, or `{"schedule": {"peak": ..., "offPeak": ..., "low": ...}}`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch (
            try container.decodeIfPresent(Int64.self, forKey: .every),
            try container.decodeIfPresent([Int64].self, forKey: .runs),
            try container.decodeIfPresent(SchedulePayload.self, forKey: .schedule)
        ) {
        case (let minutes?, nil, nil): self = .every(minutes: minutes)
        case (nil, let runs?, nil): self = .runs(runs)
        case (nil, nil, let s?): self = .schedule(peak: s.peak, offPeak: s.offPeak, low: s.low)
        default:
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "A bus service is a headway, runs, or schedule, one of them."))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .every(let minutes): try container.encode(minutes, forKey: .every)
        case .runs(let minutes): try container.encode(minutes, forKey: .runs)
        case .schedule(let peak, let offPeak, let low):
            try container.encode(SchedulePayload(peak: peak, offPeak: offPeak, low: low), forKey: .schedule)
        }
    }
}

extension BusRoute: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, station, stops, legMetres, service, buses, vehicle, feederTrips, feederMinutes, localTrips, localMinutes, transfer, ridersToday,
             riderThousandths, days
    }

    private struct Stop: Codable {
        var row: Int
        var column: Int
    }

    /// The route, with its derived figures and takings; refused when
    /// malformed. The world checks its station and stops.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(BusRouteID.self, forKey: .id)
        // Decision 438: no station, a city route.
        station = try container.decodeIfPresent(StationID.self, forKey: .station)
        let stops = try container.decode([Stop].self, forKey: .stops)
        guard stops.count <= Self.maximumStops else {
            throw DecodingError.dataCorruptedError(forKey: .stops, in: container, debugDescription: "A bus route has at most \(Self.maximumStops) stops.")
        }
        self.stops = stops.map { CellPosition(row: $0.row, column: $0.column) }
        legMetres = try container.decode([Int64].self, forKey: .legMetres)
        service = try container.decode(BusService.self, forKey: .service)
        buses = try container.decode(Int.self, forKey: .buses)
        vehicle = try container.decodeIfPresent(BusVehicleKind.self, forKey: .vehicle) ?? .standard
        feederTrips = try container.decodeIfPresent(Int64.self, forKey: .feederTrips) ?? 0
        feederMinutes = try container.decodeIfPresent(Int64.self, forKey: .feederMinutes) ?? 0
        localTrips = try container.decodeIfPresent(Int64.self, forKey: .localTrips) ?? 0
        localMinutes = try container.decodeIfPresent(Int64.self, forKey: .localMinutes) ?? 0
        transfer = try container.decodeIfPresent(BusTransfer.self, forKey: .transfer)
        ridersToday = try container.decodeIfPresent(Int64.self, forKey: .ridersToday) ?? 0
        riderThousandths = try container.decodeIfPresent(Int64.self, forKey: .riderThousandths) ?? 0
        days = try container.decodeIfPresent([BusDay].self, forKey: .days) ?? []
        guard isValid else {
            throw DecodingError.dataCorruptedError(forKey: .stops, in: container, debugDescription: "A bus route has 1 to \(Self.maximumStops) stops (a city route 2), a leg for each (a city route's but the last), a service and 0 to \(Self.maximumBuses) buses.")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(station, forKey: .station)
        try container.encode(stops.map { Stop(row: $0.row, column: $0.column) }, forKey: .stops)
        try container.encode(legMetres, forKey: .legMetres)
        try container.encode(service, forKey: .service)
        try container.encode(buses, forKey: .buses)
        if vehicle != .standard { try container.encode(vehicle, forKey: .vehicle) }
        if feederTrips != 0 { try container.encode(feederTrips, forKey: .feederTrips) }
        if feederMinutes != 0 { try container.encode(feederMinutes, forKey: .feederMinutes) }
        if localTrips != 0 { try container.encode(localTrips, forKey: .localTrips) }
        if localMinutes != 0 { try container.encode(localMinutes, forKey: .localMinutes) }
        try container.encodeIfPresent(transfer, forKey: .transfer)
        if ridersToday != 0 { try container.encode(ridersToday, forKey: .ridersToday) }
        if riderThousandths != 0 { try container.encode(riderThousandths, forKey: .riderThousandths) }
        if !days.isEmpty { try container.encode(days, forKey: .days) }
    }
}

// MARK: - Commands

extension GameWorld {
    /// Opens a bus route to `station` through `stops`, each on a road cell
    /// (decision 400, 10i-2), with `buses` buses: pays
    /// ``BusRoute/stopPrice`` a stop and ``BusRoute/busPrice`` a bus. With
    /// `legMetres` (a real route's, one a stop, the last to the station)
    /// it runs those lengths; without, the shortest way along the roads,
    /// the station's own cell on one. With no `station` it is a city route
    /// (decision 438), two stops at least, a leg each but the last.
    ///
    /// - Throws, checked in this order: ``GameError/roadsNotEnabled``;
    ///   ``GameError/unknownStation(_:)``; ``GameError/idsExhausted`` once
    ///   the numbers run out; ``GameError/invalidBusRoute``
    ///   for no stops or too many, legs not one a stop or too long, a
    ///   headway or runs out of range, or too many buses;
    ///   ``GameError/busStopOffRoad`` for a stop, or a drawn route's
    ///   station, on no road; ``GameError/busStopsNotConnected(leg:)``;
    ///   ``GameError/insufficientFunds(required:available:)``. The world is
    ///   then unchanged.
    @discardableResult
    public mutating func createBusRoute(to station: StationID?, stops: [CellPosition], legMetres: [Int64]? = nil,
                                        service: BusService, buses: Int, vehicle: BusVehicleKind = .standard) throws(GameError) -> BusRoute {
        guard roads != nil else { throw .roadsNotEnabled }
        if let station, !stations.contains(where: { $0.id == station }) { throw .unknownStation(station) }
        guard service.isValid, (0...BusRoute.maximumBuses).contains(buses) else { throw .invalidBusRoute }
        let (id, next) = try Self.allocateID(from: nextBusRouteID)
        let legs = try busLegs(to: station, stops: stops, given: legMetres)
        let route = BusRoute(id: BusRouteID(rawValue: id), station: station, stops: stops, legMetres: legs, service: service, buses: buses, vehicle: vehicle)
        guard route.isValid else { throw .invalidBusRoute }
        let price = Money(BusRoute.stopPrice.amount * Int64(stops.count) + vehicle.price.amount * Int64(buses))
        try spendOnBuses(price)
        busRoutes.append(route)
        nextBusRouteID = next
        busRoutesChanged()
        return busRoutes[busRoutes.count - 1]
    }

    /// Moves route `id`'s stops, paying ``BusRoute/stopPrice`` for each
    /// stop more than it had; `legMetres` as ``createBusRoute(to:stops:legMetres:service:buses:)``.
    ///
    /// - Throws: ``GameError/unknownBusRoute(_:)``, then as
    ///   ``createBusRoute(to:stops:legMetres:service:buses:)``. The world is
    ///   then unchanged.
    public mutating func setBusRouteStops(_ id: BusRouteID, stops: [CellPosition], legMetres: [Int64]? = nil) throws(GameError) {
        let index = try busRouteIndex(of: id)
        var route = busRoutes[index]
        route.legMetres = try busLegs(to: route.station, stops: stops, given: legMetres)
        let added = max(0, stops.count - route.stops.count)
        route.stops = stops
        // The old stops' transfer: worked out afresh by busRoutesChanged().
        route.transfer = nil
        guard route.isValid else { throw .invalidBusRoute }
        try spendOnBuses(Money(BusRoute.stopPrice.amount * Int64(added)))
        busRoutes[index] = route
        busRoutesChanged()
    }

    /// Runs `buses` buses on route `id`, paying the route's vehicle price for
    /// each more; fewer are sold for nothing. None stops the route.
    ///
    /// - Throws: ``GameError/unknownBusRoute(_:)``;
    ///   ``GameError/invalidBusRoute`` outside 0 to
    ///   ``BusRoute/maximumBuses``; ``GameError/insufficientFunds(required:available:)``.
    public mutating func setBusCount(_ id: BusRouteID, to buses: Int) throws(GameError) {
        let index = try busRouteIndex(of: id)
        guard (0...BusRoute.maximumBuses).contains(buses) else { throw .invalidBusRoute }
        guard buses != busRoutes[index].buses else { return }
        let unitPrice = busRoutes[index].vehicle.price.amount
        try spendOnBuses(Money(unitPrice * Int64(max(0, buses - busRoutes[index].buses))))
        busRoutes[index].buses = buses
        busRoutesChanged()
    }

    /// Switches route `id` to `vehicle`, paying the positive price difference
    /// per active bus; downgrading or switching with no buses is free (no refund).
    ///
    /// - Throws: ``GameError/unknownBusRoute(_:)``;
    ///   ``GameError/insufficientFunds(required:available:)``.
    public mutating func setBusVehicle(_ id: BusRouteID, to vehicle: BusVehicleKind) throws(GameError) {
        let index = try busRouteIndex(of: id)
        guard vehicle != busRoutes[index].vehicle else { return }
        let diff = max(0, vehicle.price.amount - busRoutes[index].vehicle.price.amount)
        try spendOnBuses(Money(diff * Int64(busRoutes[index].buses)))
        busRoutes[index].vehicle = vehicle
        busRoutesChanged()
    }

    /// Sets when route `id`'s buses leave: a headway or a day's runs. Free.
    ///
    /// - Throws: ``GameError/unknownBusRoute(_:)``;
    ///   ``GameError/invalidBusRoute`` for a headway outside 1 to
    ///   ``BusService/longestHeadway`` or runs out of order or range.
    public mutating func setBusRuns(_ id: BusRouteID, to service: BusService) throws(GameError) {
        let index = try busRouteIndex(of: id)
        guard service.isValid else { throw .invalidBusRoute }
        guard service != busRoutes[index].service else { return }
        busRoutes[index].service = service
        busRoutesChanged()
    }

    /// Closes route `id`; its stops and buses are not sold back. A real
    /// route bought goes on sale again (decision 528).
    ///
    /// - Throws: ``GameError/unknownBusRoute(_:)``.
    public mutating func removeBusRoute(_ id: BusRouteID) throws(GameError) {
        busRoutes.remove(at: try busRouteIndex(of: id))
        acquisitions.removeAll { $0.busRoute == id }
        busRoutesChanged()
    }

    /// Records that route `id` is real route `realRoute`, bought: pays
    /// ``LineAcquisition/value(ofDailyRiders:tier:)`` for its `dailyRiders`, as
    /// a real line's (decision 315), on the books as capital spending.
    ///
    /// - Throws, checked in this order: ``GameError/unknownBusRoute(_:)``;
    ///   ``GameError/lineAlreadyAcquired`` if `realRoute` or the route was
    ///   bought before; ``GameError/invalidAcquisition`` for an empty or
    ///   too long name or riders outside 0 to
    ///   ``LineAcquisition/maximumDailyRiders``;
    ///   ``GameError/insufficientFunds(required:available:)``. The world is
    ///   then unchanged.
    public mutating func recordBusAcquisition(route id: BusRouteID, realRoute: String, dailyRiders: Int64) throws(GameError) {
        _ = try busRouteIndex(of: id)
        guard !acquisitions.contains(where: { $0.realLine == realRoute || $0.busRoute == id }) else { throw .lineAlreadyAcquired }
        guard !realRoute.isEmpty, realRoute.count <= LineAcquisition.maximumNameLength,
              (0...LineAcquisition.maximumDailyRiders).contains(dailyRiders) else {
            throw .invalidAcquisition
        }
        let value = LineAcquisition.value(ofDailyRiders: dailyRiders)
        try spendOnBuses(value)
        acquisitions.append(LineAcquisition(realLine: realRoute, busRoute: id, day: dayIndex(of: clock.now),
                                            value: ruleModifiers.constructionCost(value)))
    }

    // MARK: - Queries

    /// Route `id`, or `nil`.
    public func busRoute(id: BusRouteID) -> BusRoute? {
        busRoutes.first { $0.id == id }
    }

    /// The shortest way along the roads from cell `start` to cell `end`,
    /// in metres (``RoadGrid/straightMetres`` a side,
    /// ``RoadGrid/diagonalMetres`` corner to corner), or `nil` when no road
    /// joins them within ``BusRoute/searchLimit`` cells.
    public func busRoadMetres(from start: CellPosition, to end: CellPosition) -> Int64? {
        guard let roads, roads.contains(start), roads.contains(end) else { return nil }
        guard start != end else { return 0 }
        // Dijkstra's search, the nearest first and then by row and column,
        // so the same roads give the same answer.
        var best: [CellPosition: Int64] = [start: 0]
        var heap = BusSearchHeap()
        heap.push((0, start))
        var settled = 0
        while let (metres, cell) = heap.pop() {
            guard metres == best[cell] else { continue }
            if cell == end { return metres }
            settled += 1
            guard settled <= BusRoute.searchLimit else { return nil }
            for dr in -1...1 {
                for dc in -1...1 where dr != 0 || dc != 0 {
                    let next = CellPosition(row: cell.row + dr, column: cell.column + dc)
                    guard roads.contains(next) else { continue }
                    let way = metres + (dr != 0 && dc != 0 ? RoadGrid.diagonalMetres : RoadGrid.straightMetres)
                    if best[next].map({ way < $0 }) ?? true {
                        best[next] = way
                        heap.push((way, next))
                    }
                }
            }
        }
        return nil
    }

    // MARK: - Internals

    func busRouteIndex(of id: BusRouteID) throws(GameError) -> Int {
        guard let index = busRoutes.firstIndex(where: { $0.id == id }) else { throw .unknownBusRoute(id) }
        return index
    }

    /// The legs of a route to `station` (none for a city route) through
    /// `stops`: `given`, or the roads' shortest ways.
    private func busLegs(to station: StationID?, stops: [CellPosition], given: [Int64]?) throws(GameError) -> [Int64] {
        guard let roads else { throw .roadsNotEnabled }
        let legCount = stops.count - (station == nil ? 1 : 0)
        guard ((station == nil ? 2 : 1)...BusRoute.maximumStops).contains(stops.count) else { throw .invalidBusRoute }
        if let given {
            guard given.count == legCount, given.allSatisfy({ (0...BusRoute.maximumLegMetres).contains($0) }) else { throw .invalidBusRoute }
        }
        guard stops.allSatisfy(roads.contains) else { throw .busStopOffRoad }
        if let given { return given }
        var ends = stops
        if let station {
            guard let location = stations.first(where: { $0.id == station })?.location, roads.contains(roadCell(of: location)) else {
                throw .busStopOffRoad
            }
            ends.append(roadCell(of: location))
        }
        var legs: [Int64] = []
        for leg in 0..<legCount {
            guard let metres = busRoadMetres(from: ends[leg], to: ends[leg + 1]) else {
                throw .busStopsNotConnected(leg: leg)
            }
            legs.append(metres)
        }
        return legs
    }

    private mutating func spendOnBuses(_ plain: Money) throws(GameError) {
        let price = ruleModifiers.constructionCost(plain)
        guard price > .zero else { return }
        try economy.spend(price)
        if accounts.mode == .management {
            accounts.bookCapital(day: dayIndex(of: clock.now)) { $0.capitalSpending = $0.capitalSpending + price }
        }
    }

    /// After a route opens, moves, closes or changes its buses: the land's
    /// shares and the plan follow.
    private mutating func busRoutesChanged() {
        refreshLandDemand()
        passengerPlan = PassengerPlanCache()
    }

    // MARK: - The feeders

    /// Each running route's share of the land, worked out afresh into its
    /// ``BusRoute/feederTrips`` and ``BusRoute/feederMinutes``: every cell
    /// whose middle lies within ``BusRoute/stopReach`` of a stop of a
    /// route that runs (one bus leaving a day at least, decision 2205: not
    /// one whose few buses take longer than a day), a feeder to a station the land
    /// is shared among or a city route (decision 438), and outside every
    /// such station's ``Land/catchmentRadius``, goes whole to its nearest
    /// stop (then the lower route, then the earlier stop). Its minutes are
    /// the walk, half the headway rounded up and the ride, a day at most;
    /// a route's, its people's average, rounded half up. A route's share
    /// is its people times ``BusRoute/riderShare``.
    ///
    /// Decision 438: a city route feeds the station it meets
    /// (``BusRoute/transfer``, worked out here first), its ride to the
    /// stop nearest the station and the walk on from there; and carries
    /// the trips between its stops (``refreshCityBusTrips(_:)``).
    /// Returns each station's added share. Without land demand every
    /// route's figures are 0. Called by ``refreshLandDemand()``; the
    /// cells in `excluded` (a cableway's, decision 574) no stop draws.
    mutating func refreshBusFeeders(excluding excluded: Set<Int> = []) -> [StationID: LandDemand.Share] {
        guard !busRoutes.isEmpty else { return [:] }
        let fed = landStations
        refreshBusTransfers(among: fed)
        var added: [StationID: LandDemand.Share] = [:]
        var figures = [(trips: Int64, minutes: Int64)](repeating: (0, 0), count: busRoutes.count)
        var stopLand = [[CityBusStopLand]](repeating: [], count: busRoutes.count)
        if drawsDemandFromLand {
            var walkable = Set<Int>()
            for station in fed {
                land.forEachCell(within: Land.catchmentRadius, of: station.location) { index, _ in walkable.insert(index) }
            }
            let ids = Set(fed.map(\.id))
            var nearest: [Int: (squared: Int64, route: Int, stop: Int)] = [:]
            for (position, route) in busRoutes.enumerated() where route.dailyDepartures > 0 && route.station.map(ids.contains) ?? true {
                for (stop, cell) in route.stops.enumerated() {
                    land.forEachCell(within: BusRoute.stopReach, of: Self.middle(of: cell)) { index, squared in
                        guard !walkable.contains(index), !excluded.contains(index) else { return }
                        let candidate = (squared, position, stop)
                        if nearest[index].map({ candidate < $0 }) ?? true { nearest[index] = candidate }
                    }
                }
            }
            var shares = [LandDemand.Share](repeating: LandDemand.Share(), count: busRoutes.count)
            var weighted = [Int64](repeating: 0, count: busRoutes.count)
            for position in busRoutes.indices where busRoutes[position].station == nil {
                stopLand[position] = Array(repeating: CityBusStopLand(), count: busRoutes[position].stops.count)
            }
            for index in nearest.keys.sorted() {
                let (squared, position, stop) = nearest[index]!
                let cell = land.cells[index]
                let people = cell.residents + cell.jobs
                guard people > 0 else { continue }
                let route = busRoutes[position]
                let walk = BusRoute.walkMinutes(units: FixedPoint.roundedSquareRoot(squared))
                if route.station == nil {
                    stopLand[position][stop].share.add(cell.residents, cell.jobs, of: cell.use)
                    stopLand[position][stop].walked += people * walk
                }
                let ride: Int64
                if route.station != nil {
                    ride = route.rideMinutes(fromStop: stop)
                } else if let transfer = route.transfer, let met = station(id: transfer.station) {
                    let at = route.stops[transfer.stop]
                    ride = route.rideMinutes(from: stop, to: transfer.stop)
                        + BusRoute.walkMinutes(units: FixedPoint.roundedSquareRoot(Self.squaredDistance(Self.middle(of: at), met.location)))
                } else {
                    continue
                }
                // More than a day door to door counts as a day, so the
                // save keeps it (decision 400).
                let minutes = min(GameTime.minutesPerDay, walk + (route.headway! + 1) / 2 + ride)
                shares[position].add(cell.residents, cell.jobs, of: cell.use)
                weighted[position] += people * minutes
            }
            for position in busRoutes.indices {
                let people = shares[position].people
                shares[position].scale(BusRoute.riderShare)
                guard people > 0, let trips = shares[position].demand?.dailyTrips, let feeds = busRoutes[position].feeds else { continue }
                figures[position] = (trips, (weighted[position] * 2 + people) / (2 * people))
                var share = added[feeds] ?? LandDemand.Share()
                share.add(shares[position])
                added[feeds] = share
            }
        }
        for position in busRoutes.indices {
            busRoutes[position].feederTrips = figures[position].trips
            busRoutes[position].feederMinutes = figures[position].minutes
        }
        refreshCityBusTrips(stopLand)
        return added
    }

    /// The middle of road cell `cell`.
    static func middle(of cell: CellPosition) -> PlanPoint {
        PlanPoint(x: Int64(cell.column) * Land.cellLength + Land.cellLength / 2, y: Int64(cell.row) * Land.cellLength + Land.cellLength / 2)
    }

    /// The square of the straight line from `a` to `b`, in world units.
    static func squaredDistance(_ a: PlanPoint, _ b: PlanPoint) -> Int64 {
        let x = a.x - b.x, y = a.y - b.y
        return x * x + y * y
    }

    /// Each city route's station (decision 438): of `stations` (those the
    /// land is shared among), the nearest a stop's middle within
    /// ``BusRoute/stopReach``, then the lower station ID, then the earlier
    /// stop; `nil` when none is. A feeder has none. Decision 587,
    /// continued: never a depot (``Station/isDepot``), where no line
    /// calls (a bought line's, as the Muzha depot by MRT Taipei Zoo).
    mutating func refreshBusTransfers(among stations: [Station]) {
        let reach = BusRoute.stopReach * BusRoute.stopReach
        for position in busRoutes.indices {
            var best: (squared: Int64, station: Int, stop: Int)?
            if busRoutes[position].station == nil {
                for (stop, cell) in busRoutes[position].stops.enumerated() {
                    let middle = Self.middle(of: cell)
                    for station in stations where !station.isDepot {
                        let squared = Self.squaredDistance(middle, station.location)
                        guard squared <= reach else { continue }
                        let candidate = (squared, station.id.rawValue, stop)
                        if best.map({ candidate < $0 }) ?? true { best = candidate }
                    }
                }
            }
            busRoutes[position].transfer = best.map { BusTransfer(station: StationID(rawValue: $0.station), stop: $0.stop) }
        }
    }

    /// The trips between each city route's stops (decision 438), worked
    /// out afresh into its ``BusRoute/localTrips`` and
    /// ``BusRoute/localMinutes`` from `stopLand`, each stop's land (a
    /// route's none when it does not run or the land sets no demand):
    ///
    /// 1. A stop's trips are its land's people times
    ///    ``BusRoute/localShare``, as a station's (``LandDemand/tripsPerHundred``).
    /// 2. They go to the route's other stops by their people, each its
    ///    whole part and the rest one at a time to the largest remainders
    ///    (then the earlier stop); none when no other stop has people.
    /// 3. Each part keeps ``DistanceDemand/share(squaredDistance:)`` of
    ///    itself for the stops' straight line, truncated: the short ones
    ///    walk.
    /// 4. With a mode shift (decision 332), a part 2 km and more long loses
    ///    those that take a scooter or a car instead: the bus's minutes
    ///    are both stops' walks (their people's average, rounded half up),
    ///    half the headway rounded up and the ride, against the road's for
    ///    the straight line.
    ///
    /// A route's minutes are its trips' average, rounded half up.
    mutating func refreshCityBusTrips(_ stopLand: [[CityBusStopLand]]) {
        for position in busRoutes.indices {
            busRoutes[position].localTrips = 0
            busRoutes[position].localMinutes = 0
            let reached = stopLand[position]
            guard !reached.isEmpty else { continue }
            let route = busRoutes[position]
            guard let headway = route.headway else { continue }
            let people = reached.map(\.share.people)
            let walks = reached.map { $0.share.people > 0 ? ($0.walked * 2 + $0.share.people) / (2 * $0.share.people) : 0 }
            var total: Int64 = 0, weighted: Int64 = 0
            for from in reached.indices {
                var share = reached[from].share
                share.scale(BusRoute.localShare)
                guard let trips = share.demand?.dailyTrips else { continue }
                let others = people.indices.filter { $0 != from && people[$0] > 0 }
                let sum = others.reduce(0) { $0 + people[$1] }
                guard sum > 0 else { continue }
                var parts = others.map { (stop: $0, whole: trips * people[$0] / sum, rest: trips * people[$0] % sum) }
                var left = trips - parts.reduce(0) { $0 + $1.whole }
                for index in parts.indices.sorted(by: { (parts[$0].rest, parts[$1].stop) > (parts[$1].rest, parts[$0].stop) }) where left > 0 {
                    parts[index].whole += 1
                    left -= 1
                }
                for part in parts where part.whole > 0 {
                    let squared = Self.squaredDistance(Self.middle(of: route.stops[from]), Self.middle(of: route.stops[part.stop]))
                    var kept = part.whole * DistanceDemand.share(squaredDistance: squared) / 1_000
                    let minutes = min(GameTime.minutesPerDay, walks[from] + walks[part.stop] + (headway + 1) / 2
                        + route.rideMinutes(from: from, to: part.stop))
                    if let modeShift, squared >= DistanceDemand.fullDistance * DistanceDemand.fullDistance {
                        let units = FixedPoint.roundedSquareRoot(squared)
                        let metres = (units + WorldCoordinate.unitsPerMetre / 2) / WorldCoordinate.unitsPerMetre
                        kept -= ModeShift.lost(kept, share: modeShift.share(railMinutes: minutes, roadMinutes: ModeShift.roadMinutes(metres: metres)))
                    }
                    total += kept
                    weighted += kept * minutes
                }
            }
            guard total > 0 else { continue }
            busRoutes[position].localTrips = min(StationDemand.maximumDailyTrips, total)
            busRoutes[position].localMinutes = (weighted * 2 + total) / (2 * total)
        }
    }

    /// The feeders of `origin`'s trips: each running route's trips and
    /// door-to-door minutes, by route.
    /// Decision 574: the cableways meeting it follow, as feeders do;
    /// decision 585: then the ferries.
    func busFeeders(of origin: StationID) -> [(trips: Int64, minutes: Int64)] {
        busRoutes.compactMap { $0.feeds == origin && $0.feederTrips > 0 ? ($0.feederTrips, $0.feederMinutes) : nil }
            + cablewayFeeders(of: origin) + ferryFeeders(of: origin)
    }

    /// `boarded` riders set out from `station` by train, or arrived there
    /// at the end of their journey: the share of them each of its feeders
    /// brought (or takes home) rides the bus, counted in thousandths.
    mutating func countBusRiders(_ boarded: Int64, at station: StationID) {
        guard boarded > 0, accounts.mode == .management, !busRoutes.isEmpty,
              let trips = passengers.first(where: { $0.station == station })?.demand?.dailyTrips, trips > 0 else { return }
        for index in busRoutes.indices where busRoutes[index].feeds == station && busRoutes[index].feederTrips > 0 {
            let thousandths = busRoutes[index].riderThousandths + boarded * min(trips, busRoutes[index].feederTrips) * 1_000 / trips
            busRoutes[index].ridersToday = min(Self.maximumHourly, busRoutes[index].ridersToday + thousandths / 1_000)
            busRoutes[index].riderThousandths = thousandths % 1_000
        }
    }

    /// Turns daily public-transit operating subsidies for rural and rail-feeder
    /// bus routes on or off. Free.
    public mutating func setBusSubsidies(_ enabled: Bool) {
        busSubsidies = enabled
    }

    /// Turns deterministic bus satisfaction scoring and bounded ridership
    /// feedback (`0.85×...1.15×`) on or off. Free.
    public mutating func setBusSatisfactionFeedback(_ enabled: Bool) {
        busSatisfactionFeedback = enabled
    }

    /// The day's buses, a row for them all: each route's riders'
    /// ``BusRoute/fare`` in, its ``BusRoute/dailyCost`` out, kept
    /// on the route for ``BusRoute/keptDays`` days.
    ///
    /// Decision 438: a city route's riders are the day's
    /// ``BusRoute/localTrips`` too; a route's riders are at most
    /// ``BusRoute/dailyCapacity``, the rest staying off.
    mutating func settleBuses(day: Int64, time: GameTime) {
        guard accounts.mode == .management, !busRoutes.isEmpty else { return }
        let fuelIndex = transitDisruptions ? (disruptions?.fuelSpell(onDay: day)?.index ?? 1_000) : 1_000
        let congestionBump = roadCongestion(onDay: day)?.busCostBump ?? 0
        let carFreeBonus = carFreeDay(onDay: day)?.subsidyBonusPercent ?? 0
        let carFreeBusBoost = carFreeDay(onDay: day)?.demandBoost ?? 0
        var fares = Money.zero, cost = Money.zero, totalSubsidy = Money.zero
        for index in busRoutes.indices {
            let route = busRoutes[index]
            let baseDemand = route.ridersToday + route.localTrips
            let rawDemand = carFreeBusBoost > 0 ? (baseDemand * (1_000 + carFreeBusBoost) + 500) / 1_000 : baseDemand
            let riders: Int64
            let daySatisfaction: Int?
            if busSatisfactionFeedback {
                let prevScore = route.days.last?.satisfaction ?? route.satisfactionScore(demandRiders: rawDemand)
                let mult = BusRoute.satisfactionMultiplier(score: prevScore)
                let adjustedDemand = (rawDemand * mult + 500) / 1_000
                riders = min(route.dailyCapacity, adjustedDemand)
                daySatisfaction = route.satisfactionScore(demandRiders: adjustedDemand)
            } else {
                riders = min(route.dailyCapacity, rawDemand)
                daySatisfaction = nil
            }
            let routeFares = ruleModifiers.revenue(Money(riders * BusRoute.fare.amount))
            let routeCost = ruleModifiers.otherCost(
                transitDisruptions ? route.adjustedDailyCost(fuelIndex: fuelIndex, roadCongestionBump: congestionBump) : route.dailyCost
            )
            let routeSubsidy = busSubsidies ? route.dailySubsidy(fares: routeFares, cost: routeCost, extraCoveragePercent: carFreeBonus) : .zero
            fares = fares + routeFares
            cost = cost + routeCost
            totalSubsidy = totalSubsidy + routeSubsidy
            busRoutes[index].days.append(BusDay(
                day: day, riders: riders, fares: routeFares, cost: routeCost,
                subsidy: routeSubsidy, satisfaction: daySatisfaction
            ))
            if busRoutes[index].days.count > BusRoute.keptDays { busRoutes[index].days.removeFirst() }
            busRoutes[index].ridersToday = 0
        }
        if fares > .zero || cost > .zero {
            write(LedgerEntry(
                kind: .dailyBuses, time: time, amount: fares - cost,
                breakdown: [LedgerLine(item: .busFares, amount: fares), LedgerLine(item: .busRunning, amount: .zero - cost)]
            ), day: day)
        }
        if totalSubsidy > .zero {
            write(LedgerEntry(
                kind: .dailyBusSubsidy, time: time, amount: totalSubsidy,
                breakdown: [LedgerLine(item: .subsidy, amount: totalSubsidy)]
            ), day: day)
        }
    }

    // MARK: - Validation

    func busRoutesProblem() -> String? {
        guard nextBusRouteID >= 1 else { return "The next bus route's number is 1 or more." }
        guard !busRoutes.isEmpty else { return nil }
        guard roads != nil else { return "Bus routes run only on a world's roads." }
        let ids = Set(stations.map(\.id))
        guard busRoutes.allSatisfy({ $0.isValid && (1..<nextBusRouteID).contains($0.id.rawValue) && ($0.station ?? $0.transfer?.station).map(ids.contains) ?? true
                  && $0.stops.allSatisfy { (0..<Land.rows(in: bounds)).contains($0.row) && (0..<Land.columns(in: bounds)).contains($0.column) } }),
              zip(busRoutes, busRoutes.dropFirst()).allSatisfy({ $0.id < $1.id })
        else {
            return "Each bus route is well formed, a number handed out, in order, to a station the world has (a city route's transfer too), its stops in the world."
        }
        return nil
    }
}

extension LandDemand.Share {
    /// Adds a cell's `residents` and `jobs` by its `use`, as the stations'
    /// shares count them.
    mutating func add(_ residents: Int64, _ jobs: Int64, of use: LandUse) {
        self.residents += residents
        switch use {
        case .office, .industrial, .agricultural: officeJobs += jobs
        case .civic: civicJobs += jobs
        case .leisure: leisureJobs += jobs
        case .residential, .commercial, .park: shopJobs += jobs
        }
    }

    /// Its people times `fraction`, each kind rounded down.
    mutating func scale(_ fraction: (numerator: Int64, denominator: Int64)) {
        residents = residents * fraction.numerator / fraction.denominator
        officeJobs = officeJobs * fraction.numerator / fraction.denominator
        shopJobs = shopJobs * fraction.numerator / fraction.denominator
        civicJobs = civicJobs * fraction.numerator / fraction.denominator
        leisureJobs = leisureJobs * fraction.numerator / fraction.denominator
    }

    /// Adds `other`'s people.
    mutating func add(_ other: LandDemand.Share) {
        residents += other.residents
        officeJobs += other.officeJobs
        shopJobs += other.shopJobs
        civicJobs += other.civicJobs
        leisureJobs += other.leisureJobs
    }
}

/// The land a city route's stop reaches (decision 438): its people, and
/// their walks to the stop, people times minutes.
struct CityBusStopLand {
    var share = LandDemand.Share()
    var walked: Int64 = 0
}

/// A binary heap of road cells, the fewest metres first, then by row and
/// column.
private struct BusSearchHeap {
    private var items: [(Int64, CellPosition)] = []

    private static func before(_ a: (Int64, CellPosition), _ b: (Int64, CellPosition)) -> Bool {
        (a.0, a.1.row, a.1.column) < (b.0, b.1.row, b.1.column)
    }

    mutating func push(_ item: (Int64, CellPosition)) {
        items.append(item)
        var child = items.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard Self.before(items[child], items[parent]) else { break }
            items.swapAt(child, parent)
            child = parent
        }
    }

    mutating func pop() -> (Int64, CellPosition)? {
        guard !items.isEmpty else { return nil }
        items.swapAt(0, items.count - 1)
        let top = items.removeLast()
        var parent = 0
        while true {
            let left = 2 * parent + 1, right = left + 1
            var first = parent
            if left < items.count, Self.before(items[left], items[first]) { first = left }
            if right < items.count, Self.before(items[right], items[first]) { first = right }
            guard first != parent else { return top }
            items.swapAt(first, parent)
            parent = first
        }
    }
}
