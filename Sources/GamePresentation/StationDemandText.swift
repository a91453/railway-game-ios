import GameCore

// Station demand (Stage C2): the screen for G1a's `setStationDemand`, after
// the `Ci/` reference's custom ridership panel (`#panel-station-flow-adjust`
// in `game-dom__q_f4c03f23b8518a04.html`; `applyStationFlowPreset`,
// `copyStationFlowAdjustProfile`, `pasteStationFlowAdjustProfile`,
// `applyStationFlowAdjustToAllServingLines` and `drawStationFlowAdjustCanvas`
// in `app__q_c234188b7c397f91.js`): the four presets, the trips a station
// starts each day, its trips by hour as they enter and leave it, copying one
// station's demand to another or to every station of its lines, and,
// read-only, the trips to and from each other station and the passenger
// ledger. GameCore decides every change; an action made of several commands
// runs them on a copy of the world that replaces the session's only when all
// succeed (as in Stage C1).

extension StationDemandKind {
    /// The reference's preset names (`metro.station.flow.preset_*`: 居民区、
    /// 办公区、购物中心、景区), in Taiwan's usage, and decision 91's schools
    /// and public services.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .residential: language.text("Residential", "住宅區")
        case .office: language.text("Office", "辦公區")
        case .shopping: language.text("Shopping", "購物中心")
        case .scenic: language.text("Scenic", "景點")
        case .civic: language.text("Civic", "公共設施")
        }
    }
}

extension StationDemand {
    /// The trips a day a station gets when the player first gives it a
    /// kind. The reference keeps each station's own total (its server's
    /// ridership, which the snapshot does not have), so the number is the
    /// app's own: a peak hour of about 870 trips, a few trains' worth.
    public static let defaultDailyTrips: Int64 = 10_000

    /// The ridership a managed company's city gives every station
    /// (ARCHITECTURE decision 46): the reference's management mode reads
    /// each station's from the real city (`stationFlowCustomEditingAllowed`
    /// lets only free play change it). Until the game has a city (Phase 5),
    /// every station is a residential one of ``defaultDailyTrips``.
    public static let cityDefault = StationDemand(kind: .residential, dailyTrips: defaultDailyTrips)

    /// The daily trips the app steps through: 1, 2 and 5 times each power
    /// of ten from 100 to ``maximumDailyTrips``.
    public static let dailyTripSteps: [Int64] = [
        100, 200, 500, 1_000, 2_000, 5_000, 10_000, 20_000, 50_000, 100_000, 200_000, 500_000, maximumDailyTrips,
    ]

    /// The first step above `trips`, or `nil` at the top.
    public static func dailyTrips(above trips: Int64) -> Int64? {
        dailyTripSteps.first { $0 > trips }
    }

    /// The last step below `trips`, or `nil` at the bottom.
    public static func dailyTrips(below trips: Int64) -> Int64? {
        dailyTripSteps.last { $0 < trips }
    }

    /// "Residential · 10,000 trips a day"; "住宅區 · 每日 10,000 人次".
    public func displayText(in language: DisplayLanguage) -> String {
        "\(kind.title(in: language)) · \(Self.tripsText(dailyTrips, in: language))"
    }

    /// "10,000 trips a day"; "每日 10,000 人次".
    public static func tripsText(_ trips: Int64, in language: DisplayLanguage) -> String {
        let count = trips.groupedText
        return trips == 1
            ? language.text("1 trip a day", "每日 1 人次")
            : language.text("\(count) trips a day", "每日 \(count) 人次")
    }
}

/// A station's trips by hour of the day, hour 0 first: those that start
/// there, which enter it (the reference's 进站, drawn from its `out` curve),
/// and those that end there, which leave it (出站, its `in` curve).
public struct StationFlow: Hashable, Sendable {
    public let entries: [Int64]
    public let exits: [Int64]
    /// Whether no line takes the station's trips to another station with
    /// demand yet, so the hours only share its own daily trips by its
    /// preset's curve and ``StationDemand/dayShape``, the way the reference
    /// draws a station it has no ridership for from a default shape.
    public let isShape: Bool

    public init(entries: [Int64], exits: [Int64], isShape: Bool) {
        self.entries = entries
        self.exits = exits
        self.isShape = isShape
    }

    /// The hour with the most trips in `hours`, the earliest of equal ones.
    public static func peakHour(of hours: [Int64]) -> Int {
        hours.indices.max { hours[$0] < hours[$1] } ?? 0
    }

    /// The day's total and the busiest hour of `hours`: "1,000 a day ·
    /// busiest 08:00, 171"; "每日 1,000 · 最多 08:00，171".
    public static func summaryText(of hours: [Int64], in language: DisplayLanguage) -> String {
        let total = (hours.reduce(0, +)).groupedText
        let peak = peakHour(of: hours)
        let time = clockText(minuteOfDay: 60 * peak)
        let count = (hours[peak]).groupedText
        return language.text("\(total) a day · busiest \(time), \(count)", "每日 \(total) · 最多 \(time)，\(count)")
    }

    /// One hour of `hours`: "08:00–09:00 · 171 trips"; "08:00–09:00 · 171
    /// 人次".
    public static func hourText(_ hour: Int, of hours: [Int64], in language: DisplayLanguage) -> String {
        let span = "\(clockText(minuteOfDay: 60 * hour))–\(hour == 23 ? "24:00" : clockText(minuteOfDay: 60 * hour + 60))"
        let count = hours[hour]
        let text = count.groupedText
        return language.text("\(span) · \(text) \(count == 1 ? "trip" : "trips")", "\(span) · \(text) 人次")
    }
}

/// The trips each day between a station and one other station.
public struct StationDemandPair: Hashable, Sendable {
    /// The other station.
    public let station: StationID
    /// Trips from the station to the other one.
    public let outbound: Int64
    /// Trips from the other station to this one.
    public let inbound: Int64

    public init(station: StationID, outbound: Int64, inbound: Int64) {
        self.station = station
        self.outbound = outbound
        self.inbound = inbound
    }
}

/// One row of a station's passenger ledger: what it counts and how many.
public struct LedgerCount: Hashable, Sendable {
    public let title: String
    public let count: Int64

    public init(title: String, count: Int64) {
        self.title = title
        self.count = count
    }

    /// The count with thousands separators.
    public var countText: String {
        count.groupedText
    }
}

/// A station's trips by hour and by station (``GameWorld/stationFlow(of:)``
/// and ``GameWorld/stationDemandPairs(of:)``), worked out together: both
/// read the same pairs, and each pair reads its origin's whole day.
public struct StationRidership: Hashable, Sendable {
    public let flow: StationFlow?
    public let pairs: [StationDemandPair]
    /// Decision 533: the riders the company's schools and hospitals near
    /// the station bring today.
    public let civic: [CivicRiders]
    /// Decision 695: the days of the airports the station serves.
    public let airports: [AirportDay]
    /// Decision 706: the days of the coach stops the station serves.
    public let coaches: [CoachDay]

    public init(flow: StationFlow?, pairs: [StationDemandPair], civic: [CivicRiders] = [], airports: [AirportDay] = [], coaches: [CoachDay] = []) {
        self.flow = flow
        self.pairs = pairs
        self.civic = civic
        self.airports = airports
        self.coaches = coaches
    }
}

extension CivicRiders {
    /// "School · about 500 students today, in the morning and home after
    /// school"; "學校 · 今天約 500 名學生搭車，早上到校、放學回家".
    /// Decision 1104: a venue's, with its hours.
    public func text(in language: DisplayLanguage) -> String {
        let count = riders.groupedText
        switch kind {
        case .school:
            return language.text("School · about \(count) \(riders == 1 ? "student" : "students") ride here today, in the morning and home after school",
                                 "學校 · 今天約 \(count) 名學生搭車來，早上到校、放學回家")
        case .morningMarket:
            return language.text("Morning market · about \(count) \(riders == 1 ? "shopper rides" : "shoppers ride") here today, at dawn and home before ten",
                                 "早市 · 今天約 \(count) 人搭車來買菜，清晨到、十點前回家")
        case .officeTower:
            return language.text("Office tower · about \(count) office \(riders == 1 ? "worker rides" : "workers ride") here today, home late in the evening",
                                 "玻璃商辦 · 今天約 \(count) 名上班族搭車來，傍晚晚一點下班")
        case .leisureFarm:
            return language.text("Leisure farm · about \(count) \(riders == 1 ? "visitor rides" : "visitors ride") here today, in the morning and home in the afternoon",
                                 "休閒農場 · 今天約 \(count) 位遊客搭車來，上午到、下午回家")
        case .theatre:
            return language.text("Theatre · about \(count) \(riders == 1 ? "theatregoer rides" : "theatregoers ride") here today, to the evening show and home after ten",
                                 "劇場 · 今天約 \(count) 位觀眾搭車來看晚場，十點後散場")
        case .sportsArena:
            return language.text("Sports arena · about \(count) \(riders == 1 ? "fan rides" : "fans ride") here today, all home at once when the game ends",
                                 "體育館 · 今天約 \(count) 位球迷搭車來，散場時一起回家")
        default:
            return language.text("Hospital · about \(count) \(riders == 1 ? "patient or visitor rides" : "patients and visitors ride") here today and home again",
                                 "醫院 · 今天約 \(count) 位看病、探病的旅客搭車來回")
        }
    }
}

/// What each station's day of demand (``GameWorld/stationRidership(of:)``,
/// ``GameWorld/travelDemandMap()``) is worked out from, for a view that
/// works them out again, off the main actor, only when this changes (the
/// station panel's ridership, the travel demand layers): the stations and
/// those with demand, the lines as passengers ride them, the track and
/// traffic control, the trains' lengths and seats, the service day, the
/// transfer groups, how passengers are routed, the fares, the day and what
/// changes demand by the day (weekly demand, events, holidays and
/// weather), demand by distance, who takes a scooter or a car instead, the outside connections and the map's
/// tiles owned. Not when a line last sent a train out, which changes every
/// few minutes and none of it reads, nor who is waiting at a station
/// without demand of its own. Within a day the service level that network
/// routing reads can change; the views show the day's first reading until
/// the next.
public struct RidershipInputs: Equatable, Sendable {
    struct Line: Equatable, Sendable {
        let id: LineID
        let stops: [StationID]
        let isRing: Bool
        let isFreight: Bool
        let trains: [TrainID]
        let window: ServiceWindow
        let trainsInService: TrainsInService
        let targetHeadways: TargetHeadways
        let patternCalls: [[Int]]
        let patternTrains: [[TrainID]]
        let patternTrainsInService: [TrainsInService]
        let patternTargetHeadways: [TargetHeadways]
        let runs: [LineRun]
        let performance: TrainPerformance
        let routePreferences: [[LineRoutePreference]]

        init(_ line: ServiceLine) {
            id = line.id
            stops = line.stops
            isRing = line.isRing
            isFreight = line.isFreight
            trains = line.trains
            window = line.window
            trainsInService = line.trainsInService
            targetHeadways = line.targetHeadways
            patternCalls = line.patterns.map(\.calls)
            patternTrains = line.patterns.map(\.trains)
            patternTrainsInService = line.patterns.map(\.trainsInService)
            patternTargetHeadways = line.patterns.map(\.targetHeadways)
            runs = line.runs
            performance = line.performance
            routePreferences = [line.routePreferences] + line.patterns.map(\.routePreferences)
        }
    }

    let day: Int64
    let serviceDay: ServiceDay
    let stations: [Station]
    let demandStations: [StationID]
    let demands: [StationDemand]
    let lines: [Line]
    let network: RailwayNetwork
    let trafficControl: Bool
    let trains: [TrainID]
    let trainLengths: [Int64]
    let trainCapacities: [Int64]
    let transferGroups: [TransferGroup]
    let routing: PassengerRoutingMode
    let economy: EconomyMode
    let fares: FareRules?
    let fareBaseline: Money
    let weeklyDemand: Bool
    let demandEvents: DemandEventSchedule?
    let disruptions: Disruptions?
    let distanceDemand: Bool
    let outsideConnections: Bool
    let ownedTiles: [MapTile]?
    /// The sights and their ratings now (decision 174): a souvenir shop or a
    /// hotel changes how many tourists come, as the passenger plan's key has.
    let tourism: Tourism?
    let tourismStars: [Int]
    /// Decision 332: who takes a scooter or a car instead.
    let modeShift: ModeShift?
    /// Decision 533: the company's schools and hospitals bring riders.
    let civicBuildings: [PlacedBuilding]

    public init(world: GameWorld) {
        day = world.clock.now.seconds / GameTime.secondsPerDay
        serviceDay = world.serviceDay
        stations = world.stations
        // Only the records with demand: the others come and go with who
        // is waiting.
        let withDemand = world.passengers.filter { $0.demand != nil }
        demandStations = withDemand.map(\.station)
        demands = withDemand.compactMap(\.demand)
        lines = world.lines.map(Line.init)
        // Unchanged storage compares at once, so this costs a tick little.
        network = world.network
        trafficControl = world.isTrafficControlEnabled
        trains = world.trains.map(\.id)
        trainLengths = world.trains.map(\.length)
        trainCapacities = world.trains.map(\.capacity)
        transferGroups = world.transferGroups
        routing = world.passengerRoutingMode
        economy = world.accounts.mode
        fares = world.accounts.fareRules
        fareBaseline = world.accounts.fareBaseline
        weeklyDemand = world.weeklyDemand
        demandEvents = world.demandEvents
        disruptions = world.disruptions
        distanceDemand = world.distanceDemand
        outsideConnections = world.outsideConnections
        ownedTiles = world.mapExpansion?.owned
        tourism = world.tourism
        tourismStars = world.tourism?.attractions.map { world.stars(of: $0) } ?? []
        modeShift = world.modeShift
        civicBuildings = world.placedBuildings.filter(\.kind.bringsRiders)
    }
}

extension GameWorld {
    /// Station `id`'s ``stationFlow(of:)`` and ``stationDemandPairs(of:)``
    /// in one pass: the station's own day once, and each other station's
    /// once (``dailyDemands(from:)``), not once for every pair and again
    /// for every hour. On a real-world map of hundreds of stations, with
    /// network routing, asking pair by pair took seconds.
    public func stationRidership(of id: StationID) -> StationRidership {
        var noDays: [StationID: [StationID: Int64]]? = nil
        return stationRidership(of: id, days: &noDays, context: nil) { true }!
    }

    /// Decision 1250: like ``stationRidership(of:)``, reusing a shared `context`
    /// from ``dailyDemandContext()`` and single-destination queries for
    /// `other -> id`, returning `nil` early if `shouldContinue()` turns `false`.
    public func stationRidership(
        of id: StationID,
        context: DailyDemandContext? = nil,
        shouldContinue: () -> Bool
    ) -> StationRidership? {
        var noDays: [StationID: [StationID: Int64]]? = nil
        return stationRidership(of: id, days: &noDays, context: context, shouldContinue: shouldContinue)
    }

    /// The same, reading each station's day (``dailyDemands(from:)``) from
    /// `days` when non-nil (used by ``travelDemandMap(shouldContinue:)``) or
    /// using single-destination queries for `other -> id` when `days == nil`.
    func stationRidership(
        of id: StationID,
        days: inout [StationID: [StationID: Int64]]?,
        context givenContext: DailyDemandContext?,
        shouldContinue: () -> Bool
    ) -> StationRidership? {
        guard shouldContinue() else { return nil }
        guard let demand = stationDemand(of: id) else { return StationRidership(flow: nil, pairs: []) }
        let civic = days == nil ? civicRiders(at: id) : []
        guard shouldContinue() else { return nil }
        let airports = days == nil ? airportDays(at: id) : []
        guard shouldContinue() else { return nil }
        let coaches = days == nil ? coachDays(at: id) : []
        guard shouldContinue() else { return nil }
        guard let context = givenContext ?? dailyDemandContext(shouldContinue: shouldContinue) else { return nil }
        guard let outbound = cachedDailyDemands(from: id, days: &days, context: context, shouldContinue: shouldContinue) else {
            return nil
        }
        var entries = Array(repeating: Int64(0), count: 24)
        var exits = entries
        var pairs: [StationDemandPair] = []
        for other in stations where other.id != id && stationDemand(of: other.id) != nil {
            guard shouldContinue() else { return nil }
            let there = outbound[other.id] ?? 0
            guard let back = inboundDailyDemand(
                from: other.id, to: id, days: &days, context: context, shouldContinue: shouldContinue
            ) else {
                return nil
            }
            let leaving = hourlyDemand(of: there, from: id, to: other.id, context: context)
            let coming = hourlyDemand(of: back, from: other.id, to: id, context: context)
            for hour in 0..<24 {
                entries[hour] += leaving[hour]
                exits[hour] += coming[hour]
            }
            if there > 0 || back > 0 {
                pairs.append(StationDemandPair(station: other.id, outbound: there, inbound: back))
            }
        }
        guard entries.allSatisfy({ $0 == 0 }), exits.allSatisfy({ $0 == 0 }) else {
            return StationRidership(flow: StationFlow(entries: entries, exits: exits, isShape: false), pairs: pairs, civic: civic, airports: airports, coaches: coaches)
        }
        // B4 of the #911–#944 review: today's hours, as GameCore shares a
        // pair's trips (`hourly(_:from:to:weekend:tidal:)`): a weekend or
        // holiday keeps no tide.
        let weekend = isShapeWeekend
        let tide = tidalDemand && !weekend
        let shape = StationFlow(
            entries: Self.shared(demand.dailyTrips, by: demand.departureShape(tidal: tide), tidal: tidalDemand, weekend: weekend),
            exits: Self.shared(demand.dailyTrips, by: demand.arrivalShape(tidal: tide), tidal: tidalDemand, weekend: weekend),
            isShape: true
        )
        return StationRidership(flow: shape, pairs: pairs, civic: civic, airports: airports, coaches: coaches)
    }

    /// The trips that start and end at station `id` in each hour (see
    /// ``StationFlow``): the sums of ``hourlyDemand(from:to:)`` to and from
    /// every other station. `nil` when it has no demand.
    public func stationFlow(of id: StationID) -> StationFlow? {
        stationRidership(of: id).flow
    }

    /// Whether today's demand follows the weekend's hours: with weekly
    /// demand, on a weekend or a holiday (GameCore's `isDemandWeekend`).
    var isShapeWeekend: Bool {
        let day = clock.now.seconds >= 0 ? clock.now.seconds / GameTime.secondsPerDay
            : -((-clock.now.seconds - 1) / GameTime.secondsPerDay) - 1
        return weeklyDemand && (StationDemand.isWeekend(day: day) || holiday(onDay: day) != nil)
    }

    /// `trips` shared among the hours in proportion to
    /// ``StationDemand/dayShape`` (``StationDemand/tidalDayShape`` with the
    /// tide; on a weekend ``StationDemand/weekendShape`` or
    /// ``StationDemand/tidalWeekendShape``) × `shape`, by largest remainder
    /// (ties to the earlier hour), as GameCore shares a pair's trips.
    static func shared(_ trips: Int64, by shape: [Int64], tidal: Bool = false, weekend: Bool = false) -> [Int64] {
        let day = switch (tidal, weekend) {
        case (false, false): StationDemand.dayShape
        case (false, true): StationDemand.weekendShape
        case (true, false): StationDemand.tidalDayShape
        case (true, true): StationDemand.tidalWeekendShape
        }
        let weights = (0..<24).map { day[$0] * shape[$0] }
        let sum = weights.reduce(0, +)
        var shares = weights.map { trips * $0 / sum }
        let remainders = weights.map { trips * $0 % sum }
        let left = Int(trips - shares.reduce(0, +))
        let order = weights.indices.sorted { remainders[$0] != remainders[$1] ? remainders[$0] > remainders[$1] : $0 < $1 }
        for hour in order.prefix(left) {
            shares[hour] += 1
        }
        return shares
    }

    /// The trips each day between station `id` and every other station it
    /// exchanges any with (``dailyDemand(from:to:)`` both ways), by
    /// ascending station ID.
    public func stationDemandPairs(of id: StationID) -> [StationDemandPair] {
        var noDays: [StationID: [StationID: Int64]]? = nil
        return stationDemandPairs(of: id, days: &noDays, context: nil) { true } ?? []
    }

    /// The same, sharing `context` (built once when `nil`), optionally
    /// filtering to `destinations`, reading or caching each station's full day
    /// in `days` when non-nil (for a line's trace) or querying only `other -> id`
    /// when `days == nil` (for a single station), and returning `nil` early if
    /// `shouldContinue()` turns `false`.
    /// CRASH-STATION (decision 644): the pairs alone, not through
    /// ``stationRidership(of:)``, which shares every pair among the hours,
    /// and each share works the day's tourists out again: on Taipei with
    /// the Wenhu Line bought that was half of a station's ten seconds.
    func stationDemandPairs(
        of id: StationID,
        onlyTo destinations: Set<StationID>? = nil,
        days: inout [StationID: [StationID: Int64]]?,
        context givenContext: DailyDemandContext? = nil,
        shouldContinue: () -> Bool = { true }
    ) -> [StationDemandPair]? {
        guard shouldContinue() else { return nil }
        guard stationDemand(of: id) != nil else { return [] }
        guard let context = givenContext ?? dailyDemandContext(shouldContinue: shouldContinue) else { return nil }
        guard let outbound = cachedDailyDemands(from: id, days: &days, context: context, shouldContinue: shouldContinue) else {
            return nil
        }
        var pairs: [StationDemandPair] = []
        for other in stations where other.id != id && (destinations?.contains(other.id) ?? true) && stationDemand(of: other.id) != nil {
            guard shouldContinue() else { return nil }
            let there = outbound[other.id] ?? 0
            guard let back = inboundDailyDemand(
                from: other.id, to: id, days: &days, context: context, shouldContinue: shouldContinue
            ) else {
                return nil
            }
            if there > 0 || back > 0 {
                pairs.append(StationDemandPair(station: other.id, outbound: there, inbound: back))
            }
        }
        return pairs
    }

    private func cachedDailyDemands(
        from id: StationID,
        days: inout [StationID: [StationID: Int64]]?,
        context: DailyDemandContext,
        shouldContinue: () -> Bool
    ) -> [StationID: Int64]? {
        if let known = days?[id] { return known }
        guard let worked = dailyDemands(from: id, context: context, shouldContinue: shouldContinue) else { return nil }
        if days != nil { days![id] = worked }
        return worked
    }

    private func inboundDailyDemand(
        from origin: StationID,
        to destination: StationID,
        days: inout [StationID: [StationID: Int64]]?,
        context: DailyDemandContext,
        shouldContinue: () -> Bool
    ) -> Int64? {
        if days != nil {
            guard let worked = cachedDailyDemands(from: origin, days: &days, context: context, shouldContinue: shouldContinue) else {
                return nil
            }
            return worked[destination] ?? 0
        }
        return dailyDemand(from: origin, to: destination, context: context, shouldContinue: shouldContinue)
    }

    /// One pair as the station panel lists it: "Beta · 6,000 there · 4,000
    /// back"; "Beta · 去 6,000 · 回 4,000".
    public func demandPairText(_ pair: StationDemandPair, in language: DisplayLanguage) -> String {
        let name = station(id: pair.station)?.name ?? "#\(pair.station.rawValue)"
        let there = pair.outbound.groupedText
        let back = pair.inbound.groupedText
        return language.text("\(name) · \(there) there · \(back) back", "\(name) · 去 \(there) · 回 \(back)")
    }

    /// Station `id`'s passenger ledger (``passengerLedger(of:)``) as rows:
    /// released, and where they are now (waiting, riding, arrived, left a
    /// full station, gave up, and with passengers' patience on (decision
    /// 731) waited too long), then the times trains left them behind.
    public func passengerLedgerRows(of id: StationID, in language: DisplayLanguage) -> [LedgerCount] {
        let ledger = passengerLedger(of: id)
        var rows = [
            LedgerCount(title: language.text("Released", "釋出"), count: ledger.released),
            LedgerCount(title: language.text("Waiting", "候車"), count: ledger.waiting),
            LedgerCount(title: language.text("Riding", "車上"), count: ledger.riding),
            LedgerCount(title: language.text("Arrived", "已抵達"), count: ledger.arrived),
            LedgerCount(title: language.text("Left a full station", "車站客滿離開"), count: ledger.overflowed),
            LedgerCount(title: language.text("Gave up", "放棄搭乘"), count: ledger.abandoned),
        ]
        if passengerPatience || ledger.gaveUp > 0 {
            rows.append(LedgerCount(title: language.text("Waited too long and left", "等太久離開"), count: ledger.gaveUp))
        }
        rows.append(LedgerCount(title: language.text("Left behind (times)", "未能上車（次）"), count: ledger.refused))
        return rows
    }

    /// The lines calling at station `id`, by ID.
    public func lines(callingAt id: StationID) -> [ServiceLine] {
        lines.filter { $0.stops.contains(id) }
    }
}

extension GameSession {
    /// The selected station, read from the world: the one picked
    /// (``selectedStationID``).
    public var selectedStation: Station? {
        selectedStationID.flatMap { world.station(id: $0) }
    }

    /// Whether the player may change stations' ridership: only in free
    /// play, as the reference's `stationFlowCustomEditingAllowed`. A managed
    /// company's city sets it (``StationDemand/cityDefault``).
    public var canEditStationDemand: Bool {
        world.accounts.mode == .free
    }

    /// Gives the selected station the `Ci/` preset `kind`
    /// (`applyStationFlowPreset`) through `GameWorld.setStationDemand(_:to:)`,
    /// keeping its daily trips as the reference keeps a station's total; a
    /// station without demand gets ``StationDemand/defaultDailyTrips``.
    /// Free play only (see ``canEditStationDemand``).
    public func setSelectedStationDemandKind(_ kind: StationDemandKind) {
        guard requireDemandEditing(), let station = requireSelectedStation() else { return }
        let trips = world.stationDemand(of: station.id)?.dailyTrips ?? StationDemand.defaultDailyTrips
        setDemand(StationDemand(kind: kind, dailyTrips: trips), of: station)
    }

    /// Sets the trips a day the selected station starts, keeping its kind.
    /// Free play only.
    public func setSelectedStationDailyTrips(_ trips: Int64) {
        guard requireDemandEditing(), let station = requireSelectedStation() else { return }
        guard let demand = world.stationDemand(of: station.id) else {
            message = StatusMessage(kind: .failure, text: language.text(
                "Choose what kind of place \(station.name) serves first.",
                "請先選擇 \(station.name) 的客源類型。"
            ))
            return
        }
        setDemand(StationDemand(kind: demand.kind, dailyTrips: trips), of: station)
    }

    /// Clears the selected station's demand; passengers already waiting
    /// there stay. Free play only.
    public func removeSelectedStationDemand() {
        guard requireDemandEditing(), let station = requireSelectedStation() else { return }
        perform(.setStationDemand(station.id, nil)) { _, _, _ in
            language.text(
                "\(station.name) has no ridership now. Passengers already waiting stay.",
                "已移除 \(station.name) 的客源。已在候車的乘客會留下。"
            )
        }
    }

    /// Keeps the selected station's demand to paste onto others
    /// (`copyStationFlowAdjustProfile`). Never changes the world.
    public func copySelectedStationDemand() {
        guard let station = requireSelectedStation() else { return }
        guard let demand = world.stationDemand(of: station.id) else {
            message = StatusMessage(kind: .failure, text: language.text(
                "\(station.name) has no ridership to copy.",
                "\(station.name) 沒有可複製的客源。"
            ))
            return
        }
        demandClipboard = demand
        message = StatusMessage(kind: .success, text: language.text(
            "Copied \(station.name)'s ridership: \(demand.displayText(in: language)).",
            "已複製 \(station.name) 的客源設定：\(demand.displayText(in: language))。"
        ))
    }

    /// Gives the selected station the copied kind
    /// (`pasteStationFlowAdjustProfile`), keeping its own daily trips as
    /// the reference keeps each station's total; one without demand takes
    /// the copied trips too. Free play only.
    public func pasteDemandToSelectedStation() {
        guard requireDemandEditing(), let station = requireSelectedStation() else { return }
        guard let copied = demandClipboard else {
            message = StatusMessage(kind: .failure, text: language.text("Copy a station's ridership first.", "請先複製一座車站的客源設定。"))
            return
        }
        setDemand(Self.demand(copied, for: station.id, in: world), of: station)
    }

    /// Gives every station of every line calling at the selected station
    /// its kind (`applyStationFlowAdjustToAllServingLines`), each keeping
    /// its own daily trips; stations without demand take the selected
    /// station's. All or nothing. Free play only.
    public func applySelectedStationDemandToItsLines() {
        guard requireDemandEditing(), let station = requireSelectedStation() else { return }
        guard let demand = world.stationDemand(of: station.id) else {
            message = StatusMessage(kind: .failure, text: language.text(
                "\(station.name) has no ridership to apply.",
                "\(station.name) 沒有可套用的客源。"
            ))
            return
        }
        let lines = world.lines(callingAt: station.id)
        guard !lines.isEmpty else {
            message = StatusMessage(kind: .failure, text: language.text(
                "No line calls at \(station.name).",
                "目前沒有經過 \(station.name) 的路線。"
            ))
            return
        }
        let targets = Set(lines.flatMap(\.stops)).sorted()
        perform(.applyStationDemand(demand, to: targets)) { _, _, _ in
            let kind = demand.kind.title(in: language)
            return language.text(
                "Applied \(kind.lowercased()) to \(lines.count) \(lines.count == 1 ? "line" : "lines"), \(targets.count) stations.",
                "已套用\(kind)到 \(lines.count) 條路線，共 \(targets.count) 座車站。"
            )
        }
    }

    /// `demand`'s kind for station `id`, with the trips `id` already
    /// starts, or `demand`'s if it has none.
    static func demand(_ demand: StationDemand, for id: StationID, in world: GameWorld) -> StationDemand {
        StationDemand(kind: demand.kind, dailyTrips: world.stationDemand(of: id)?.dailyTrips ?? demand.dailyTrips)
    }

    private func setDemand(_ demand: StationDemand, of station: Station) {
        perform(.setStationDemand(station.id, demand)) { _, _, _ in
            language.text(
                "\(station.name): \(demand.displayText(in: language)).",
                "\(station.name)：\(demand.displayText(in: language))。"
            )
        }
    }

    /// Whether ridership may be changed, after reporting why not.
    private func requireDemandEditing() -> Bool {
        guard canEditStationDemand else {
            message = StatusMessage(kind: .failure, text: language.text(
                "A managed company's city sets each station's ridership. Only free play can change it.",
                "經營模式下，各站的客源由城市決定；只有自由模式可以修改。"
            ))
            return false
        }
        return true
    }

    /// Every station of a managed company without ridership given the
    /// city's (``StationDemand/cityDefault``); `world` as it is otherwise.
    static func withCityRidership(_ world: GameWorld) -> GameWorld {
        guard world.accounts.mode == .management else { return world }
        var world = world
        for station in world.stations where world.stationDemand(of: station.id) == nil {
            // A known station and a valid demand: this cannot fail.
            try? world.setStationDemand(station.id, to: .cityDefault)
        }
        return world
    }

    /// The selected station, or `nil` after reporting that there is none.
    /// Sets how the selected station is run (Phase 5F, the reference's
    /// `operationMode`) through `GameWorld.setStationOperationMode(_:to:)`:
    /// normal, flow control (no one enters; passengers still change trains
    /// and arrive) or closed (those waiting there leave).
    public func setSelectedStationOperationMode(_ mode: StationOperationMode) {
        guard let station = requireSelectedStation() else { return }
        perform(.setStationOperationMode(station.id, mode)) { _, _, _ in
            language.text("\(station.name): \(mode.title(in: language))." as DisplayTextTemplate,
                          "\(station.name)：\(mode.title(in: .traditionalChinese))。")
        }
    }

    private func requireSelectedStation() -> Station? {
        guard let station = selectedStation else {
            message = StatusMessage(kind: .failure, text: language.text("Select a station on the map first.", "請先在地圖上選擇車站。"))
            return nil
        }
        return station
    }
}

extension DemandEventKind {
    /// The reference's event names (`metro.event.exhibition` 大型展览,
    /// `metro.event.crowdSurge` 大量人潮事件).
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .exhibition: language.text("Exhibition", "大型展覽")
        case .crowdSurge: language.text("Crowd surge", "大量人潮事件")
        case .festival: language.text("Festival", "節慶活動")
        }
    }
}

extension GameWorld {
    /// The demand events announced or running at station `id`, in the
    /// reference's words ("{wait} days until start, lasts {days} days"):
    /// "Exhibition: +35% demand, starts in 2 days, lasts 5 days", or
    /// "Crowd surge: +80% demand, 1 more day"; one with hours (decision
    /// 730) says them and when its crowd leaves: "Crowd surge 19:00–22:00:
    /// +80% demand, starts in 2 days, lasts 1 day, crowds leave around
    /// 22:00".
    public func demandEventTexts(at id: StationID, in language: DisplayLanguage) -> [String] {
        let today = clock.now.seconds / GameTime.secondsPerDay
        return (demandEvents?.events ?? []).filter { $0.station == id && today < $0.end }.map { event in
            let percent = (event.boost + 5) / 10
            var title = event.festival?.title(in: language) ?? event.kind.title(in: language)
            // Decision 768: where it is held.
            if let venue = event.venue.flatMap(EventVenueCatalog.venue) {
                title = language.text("\(title) at \(venue.englishName)", "\(venue.name) \(title)")
            }
            var leaving = ("", "")
            if let opens = event.opens, let closes = event.closes {
                title += " \(clockText(minuteOfDay: Int(opens)))–\(clockText(minuteOfDay: Int(closes)))"
                let wave = clockText(minuteOfDay: Int(closes))
                leaving = (", crowds leave around \(wave)", "，散場人潮約 \(wave)")
            }
            if event.start > today {
                let wait = event.start - today
                let days = event.end - event.start
                return language.text(
                    "\(title): +\(percent)% demand, starts in \(wait) day\(wait == 1 ? "" : "s"), lasts \(days) day\(days == 1 ? "" : "s")\(leaving.0)",
                    "\(title)：需求 +\(percent)%，\(wait) 天後開始，持續 \(days) 天\(leaving.1)"
                )
            }
            let left = event.end - today
            return language.text(
                "\(title): +\(percent)% demand, \(left) more day\(left == 1 ? "" : "s")\(leaving.0)",
                "\(title)：需求 +\(percent)%，還有 \(left) 天\(leaving.1)"
            )
        }
    }
}

extension StationOperationMode {
    /// The reference's labels (`metro.station.status.*`: 正常运行, 流量控制,
    /// 车站关闭), in the game's languages.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .normalFlow: language.text("Normal", "正常營運")
        case .flowControl: language.text("Flow control", "流量控制")
        case .closed: language.text("Closed", "車站關閉")
        }
    }

    /// What it means for passengers.
    public func detail(in language: DisplayLanguage) -> String {
        switch self {
        case .normalFlow: language.text("Passengers enter, change trains and arrive.", "乘客可進站、轉乘與到達。")
        case .flowControl: language.text("No one enters; passengers still change trains and arrive.", "暫停進站；仍可轉乘與到達。")
        case .closed: language.text("Closed to passengers: trains run through, no one boards, changes or travels to it.",
                                    "不開放乘客：列車照常通過，不上下車、不轉乘，也沒有人以此為目的地。")
        }
    }
}

extension Station {
    /// Decision 1153: what a signal station is, in the station panel in
    /// place of its operation; `nil` for any other station.
    public func signalNote(in language: DisplayLanguage) -> (title: String, detail: String)? {
        guard isSignal else { return nil }
        return (
            language.text("Signal station", "號誌站"),
            language.text("Trains stop here only to change direction or wait for another train. No one boards or alights.",
                          "列車只在這裡停車換方向或等對向車，乘客不上下車。")
        )
    }
}

extension GameWorld {
    /// How station `id`'s town has grown (item 5): "Grown from 1,000 to
    /// 1,250 trips a day · +1.2% yesterday", or `nil` without growth there.
    public func townGrowthText(of id: StationID, in language: DisplayLanguage) -> String? {
        guard let place = townGrowth(of: id), let demand = stationDemand(of: id) else { return nil }
        let base = place.base.groupedText
        let now = demand.dailyTrips.groupedText
        let sign = place.lastGrowth < 0 ? "-" : "+"
        let tenths = abs(place.lastGrowth)
        let rate = "\(sign)\(tenths / 10).\(tenths % 10)%"
        return language.text(
            "Grown from \(base) to \(now) trips a day · \(rate) yesterday",
            "每日旅次由 \(base) 成長到 \(now) · 昨日 \(rate)"
        )
    }
}
