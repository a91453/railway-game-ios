// Decision 574: the company's cableways (gondola lifts).
//
// A cableway is drawn as a line is, but simpler: its stops in order, each
// on a 64 m land cell, joined by straight spans that cross hills, rivers
// and roads alike. Its cabins come with it: they run all day, one every
// ``Cableway/cabinIntervalSeconds``, so there is nothing to buy or
// timetable. A stop that boards no one is an angle station, where the rope
// turns (the Maokong Gondola has two).
//
// Its riders are the city bus's (decision 438) on a rope: the land within
// ``BusRoute/stopReach`` of a boarding stop that no station reaches on foot
// rides it, to the station it meets (``Cableway/transfer``, the nearest
// within reach of a boarding stop) and between its own stops. Each rider
// pays one ``Cableway/fare``, the Maokong Gondola's single-trip fare,
// whatever the stops: the real fare is not by distance. It runs
// ``Cableway/operatingHours(onDay:)``, so a day carries at most
// ``Cableway/dailyCapacity(onDay:)``; and it stands still on Monday for
// maintenance (a holiday Monday runs), in a thunderstorm, and while a
// typhoon covers its first stop (``GameWorld/cablewayIsOpen(_:onDay:)``):
// the riders that day stay off, and its running is paid all the same.
//
// Since decision 880 a cableway is a ride people come for, station or no
// station: on a day it runs, ``Cableway/sightseerPermille`` of the visitors
// of each sight within ``Cableway/sightseerReach`` of a boarding stop ride
// it there and back (``GameWorld/cablewaySightseerRides(_:onDay:)``), so
// the Sun Moon Lake Ropeway and the Wulai cable car, which meet no
// railway, carry the people who are at the lake and the waterfall anyway.
//
// The references: the owner's transit map site gives a gondola 20 km/h and
// no stop time (`_app`'s `H` table, `GONDOLA`), and OpenWorld's Sun Moon
// Lake ropeway runs six cabins on a fixed cycle along a polyline
// (`sunmoon-ropeway.js`). Neither carries riders or money (gap). The
// Maokong Gondola's figures come from its operator's pages (gondola.taipei)
// and, where those are silent, Wikipedia: decision 574 lists each one.
//
// Decision 1040: a cableway is a gondola lift unless it is a funicular
// (``Cableway/Kind/funicular``, Hong Kong's Peak Tram): two cars on rails
// up a slope, one rope between them. Riders, money and sightseers are a
// gondola's; its speed, stops, hours and the weather it runs in are its
// own (``Cableway/Kind``).

/// Decision 586: how tourists reach a sight no station serves on foot:
/// by train to ``station``, then on by ``feeder``
/// (``GameWorld/feederAccess(to:onDay:)``).
struct FeederAccess: Hashable, Sendable {
    /// What takes them on from the station: a cableway, since decision
    /// 587 a bus route, or since decision 589 a ferry route.
    enum Feeder: Hashable, Sendable {
        case cableway(CablewayID)
        case bus(BusRouteID)
        case ferry(FerryRouteID)
    }

    let station: StationID
    let feeder: Feeder
}

/// A cableway's number, handed out in order and never used again.
public struct CablewayID: RawRepresentable, Hashable, Comparable, Codable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static func < (lhs: CablewayID, rhs: CablewayID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// A cableway's stop: a station, or an angle station where the rope turns
/// and no one boards.
public struct CablewayStop: Hashable, Sendable {
    public let cell: CellPosition
    public let boards: Bool

    public init(cell: CellPosition, boards: Bool = true) {
        self.cell = cell
        self.boards = boards
    }
}

/// One day of a cableway's takings.
public struct CablewayDay: Hashable, Codable, Sendable {
    public let day: Int64
    public let riders: Int64
    public let fares: Money
    public let cost: Money
    /// Whether it stood still that day (Monday, a thunderstorm, a typhoon).
    public let closed: Bool

    public init(day: Int64, riders: Int64, fares: Money, cost: Money, closed: Bool) {
        self.day = day
        self.riders = riders
        self.fares = fares
        self.cost = cost
        self.closed = closed
    }
}

/// A cableway (decision 574).
public struct Cableway: Hashable, Sendable {
    /// Decision 1040: what runs on it.
    public enum Kind: String, Hashable, Codable, Sendable {
        /// A gondola lift (decision 574): cabins on a rope overhead.
        case aerial
        /// A funicular (Hong Kong's Peak Tram): two cars on rails up the
        /// ground, one going up as the other comes down.
        case funicular

        /// The speed it runs at, metres a second: a gondola's
        /// ``Cableway/metresPerSecond``; the Peak Tram's 6 (its operator).
        public var metresPerSecond: Int64 {
            self == .aerial ? Cableway.metresPerSecond : 6
        }

        /// The seconds it takes through each stop between the ends: a
        /// gondola's ``Cableway/stopPassSeconds``; the Peak Tram's 20, its
        /// cars stopping at the four between on request (the project's
        /// own figure).
        public var stopSeconds: Int64 {
            self == .aerial ? Cableway.stopPassSeconds : 20
        }

        /// The people an hour it carries each way: a gondola's
        /// ``Cableway/hourlyCapacity``; the Peak Tram's 1,575, its two
        /// cars of 210 (its operator).
        public var hourlyCapacity: Int64 {
            self == .aerial ? Cableway.hourlyCapacity : 1_575
        }

        /// The second of game day `day` it opens: a gondola at 9:00; the
        /// Peak Tram at 7:30 (its operator).
        public func opens(onDay day: Int64) -> Int64 {
            self == .aerial ? 9 * 3_600 : 7 * 3_600 + 1_800
        }

        /// The second of game day `day` it closes: a gondola after
        /// ``Cableway/operatingHours(onDay:)``; the Peak Tram at 23:00
        /// every day (its operator).
        public func closes(onDay day: Int64) -> Int64 {
            self == .aerial ? opens(onDay: day) + Cableway.operatingHours(onDay: day) * 3_600 : 23 * 3_600
        }

        /// Whether it stands still on a Monday that is no holiday: a
        /// gondola's maintenance day; the Peak Tram runs every day.
        public var restsOnMonday: Bool { self == .aerial }

        /// Whether it stands still in a thunderstorm: a gondola stops for
        /// lightning; the Peak Tram's cars run on the ground, closed.
        public var stopsInThunderstorms: Bool { self == .aerial }
    }

    public let id: CablewayID
    /// Decision 1040: what runs on it; a gondola lift in every save before.
    public internal(set) var kind: Kind = .aerial
    /// Its stops, in order: the first and last board, two boarding at
    /// least, no two in a row on one cell.
    public internal(set) var stops: [CablewayStop]
    /// The rope's metres from each stop to the next: one fewer than its
    /// stops.
    public internal(set) var legMetres: [Int64]
    /// The trips a day its land makes to the station it meets, and their
    /// door-to-door minutes to it, the people's average: worked out with
    /// the land's demand, 0 when it meets none.
    public internal(set) var feederTrips: Int64 = 0
    public internal(set) var feederMinutes: Int64 = 0
    /// The trips a day between its own stops, and their door-to-door
    /// minutes, the trips' average.
    public internal(set) var localTrips: Int64 = 0
    public internal(set) var localMinutes: Int64 = 0
    /// The station it meets: the nearest within ``BusRoute/stopReach`` of
    /// a boarding stop, and that stop; `nil` when none is. With
    /// ``meetsNear`` (decision 586), the station nearest that point within
    /// ``namedTransferReach`` of a boarding stop instead.
    public internal(set) var transfer: BusTransfer?
    /// Decision 586: where the station a real cableway meets stands (the
    /// Maokong Gondola's, MRT Taipei Zoo), given when it is built, so it
    /// meets that station once one stands there, whenever it is built;
    /// `nil` for one that meets the nearest.
    public internal(set) var meetsNear: PlanPoint?
    /// Riders today brought to or from the trains, and the thousandths of
    /// one carried over.
    public internal(set) var ridersToday: Int64 = 0
    var riderThousandths: Int64 = 0
    /// The last ``keptDays`` days, oldest first.
    public internal(set) var days: [CablewayDay] = []

    /// The most stops a cableway has.
    public static let maximumStops = 8
    /// Decision 586: how far a boarding stop may be from the station a
    /// cableway is given to meet (``meetsNear``): 500 m, so the Maokong
    /// Gondola's Taipei Zoo stop, 413 m from MRT Taipei Zoo (447 m once on
    /// the map's cells), meets it.
    public static let namedTransferReach: Int64 = 500 * WorldCoordinate.unitsPerMetre
    /// The longest span between two stops: 5 km. The Maokong Gondola's
    /// longest is under 2 km; its towers stand between, and the rope does
    /// not care what lies below.
    public static let maximumLegMetres: Int64 = 5_000
    /// The rope's speed: 5 m/s, the Maokong Gondola's (Wikipedia, zh; its
    /// design speed is 6).
    public static let metresPerSecond: Int64 = 5
    /// The seconds a cabin takes through each stop between the ends,
    /// angle stations too: 60, so Maokong's 4,033 m take about 17 minutes
    /// (Wikipedia, zh).
    public static let stopPassSeconds: Int64 = 60
    /// The seconds between cabins: 12, so its 8 seats carry 2,400 people
    /// an hour each way (Wikipedia, zh).
    public static let cabinIntervalSeconds: Int64 = 12
    /// The seats in a cabin: 8 (gondola.taipei).
    public static let cabinSeats: Int64 = 8
    /// The minutes waiting for a cabin and stepping in: 1.
    public static let waitMinutes: Int64 = 1
    /// A rider's fare: NT$180, Maokong's single trip (gondola.taipei).
    public static let fare = Money(18_000)
    /// What a boarding stop, an angle station and each metre of rope cost
    /// to build: NT$600,000 (a station's), NT$200,000 and NT$1,500 (five
    /// times a track's). The project's own: the game's prices are not
    /// real ones.
    public static let stationPrice = Money(60_000_000)
    public static let angleStationPrice = Money(20_000_000)
    public static let pricePerMetre = Money(150_000)
    /// What each metre of rope costs to run a day, staff, power and upkeep:
    /// NT$5. The project's own.
    public static let dailyCostPerMetre = Money(500)
    /// The part of the land a boarding stop reaches that rides to its
    /// other stops: a quarter, as a city bus route's (decision 438).
    public static let localShare: (numerator: Int64, denominator: Int64) = (1, 4)
    /// The part that rides to the trains: a half, as a bus feeder's.
    public static let riderShare: (numerator: Int64, denominator: Int64) = (1, 2)
    /// Decision 880: how far from a boarding stop a sight's visitors come
    /// for the ride: 2 km. Sun Moon Lake's own point is 1.8 km from its
    /// ropeway's lakeside station and Wulai's hot spring street 1.7 km
    /// from its cable car's: the visitors of both go on to them.
    public static let sightseerReach: Int64 = 2_000 * WorldCoordinate.unitsPerMetre
    /// Decision 880: the part of such a sight's visitors of the day, in
    /// thousandths, that rides a cableway of ``sightseerFullMetres`` and
    /// more: a tenth. The project's own (the Sun Moon Lake Ropeway carries
    /// about a fifth of the lake's visitors; the game keeps it below a
    /// railway's fifth, ``Tourism/captureRate``).
    public static let sightseerShare: Int64 = 100
    /// Decision 880: the rope a ride needs to draw the whole of
    /// ``sightseerShare``: 1,500 m; a shorter one draws in proportion, so
    /// two stops a street apart are no ride at all.
    public static let sightseerFullMetres: Int64 = 1_500
    /// The days of takings kept.
    public static let keptDays = 30

    /// Decision 880: the thousandths of a nearby sight's visitors that
    /// ride it: ``sightseerShare`` by its rope's metres up to
    /// ``sightseerFullMetres``.
    public var sightseerPermille: Int64 {
        Self.sightseerShare * min(metres, Self.sightseerFullMetres) / Self.sightseerFullMetres
    }

    /// The rope's metres from end to end.
    public var metres: Int64 {
        legMetres.reduce(0, +)
    }

    /// Decision 1040: the most riders it carries on game day `day`, both
    /// ways: its kind's ``Kind/hourlyCapacity`` through its hours, which
    /// are a gondola's ``dailyCapacity(onDay:)``.
    public func dailyCapacity(onDay day: Int64) -> Int64 {
        kind.hourlyCapacity * (kind.closes(onDay: day) - kind.opens(onDay: day)) / 3_600 * 2
    }

    /// The hours it runs on game day `day`: 9:00 to 21:00, and to 22:00 on
    /// a weekend (gondola.taipei).
    public static func operatingHours(onDay day: Int64) -> Int64 {
        StationDemand.isWeekend(day: day) ? 13 : 12
    }

    /// The people an hour it carries each way.
    public static var hourlyCapacity: Int64 {
        3_600 / cabinIntervalSeconds * cabinSeats
    }

    /// The most riders it carries on game day `day`, both ways.
    public static func dailyCapacity(onDay day: Int64) -> Int64 {
        hourlyCapacity * operatingHours(onDay: day) * 2
    }

    /// What it costs a day: ``dailyCostPerMetre`` for each metre of rope.
    public var dailyCost: Money {
        Money(metres * Self.dailyCostPerMetre.amount)
    }

    /// What building `stops` with `metres` of rope costs.
    public static func price(of stops: [CablewayStop], metres: Int64) -> Money {
        let stations = stops.reduce(Int64(0)) { $0 + ($1.boards ? stationPrice.amount : angleStationPrice.amount) }
        return Money(stations + metres * pricePerMetre.amount)
    }

    /// Seconds on board from stop `a` to stop `b`: the rope's metres at
    /// its kind's ``Kind/metresPerSecond`` (a gondola's
    /// ``metresPerSecond``), rounded up, and its ``Kind/stopSeconds`` for
    /// each stop passed between.
    public func rideSeconds(from a: Int, to b: Int) -> Int64 {
        let low = min(a, b), high = max(a, b)
        let metres = legMetres[low..<high].reduce(0, +)
        let speed = kind.metresPerSecond
        return (metres + speed - 1) / speed + Int64(max(0, high - low - 1)) * kind.stopSeconds
    }

    /// Minutes on board from stop `a` to stop `b`, rounded half up.
    func rideMinutes(from a: Int, to b: Int) -> Int64 {
        (rideSeconds(from: a, to: b) + 30) / 60
    }

    var isValid: Bool {
        (2...Self.maximumStops).contains(stops.count) && legMetres.count == stops.count - 1
            && stops.first!.boards && stops.last!.boards
            && zip(stops, stops.dropFirst()).allSatisfy { $0.cell != $1.cell }
            && legMetres.allSatisfy { (1...Self.maximumLegMetres).contains($0) }
            && transfer.map({ stops.indices.contains($0.stop) && stops[$0.stop].boards }) ?? true
            && (0...StationDemand.maximumDailyTrips).contains(feederTrips) && (0...GameTime.minutesPerDay).contains(feederMinutes)
            && (0...StationDemand.maximumDailyTrips).contains(localTrips) && (0...GameTime.minutesPerDay).contains(localMinutes)
            && ridersToday >= 0 && (0..<1_000).contains(riderThousandths)
            && days.count <= Self.keptDays && days.allSatisfy { $0.riders >= 0 && $0.fares >= .zero && $0.cost >= .zero }
            && zip(days, days.dropFirst()).allSatisfy { $0.day < $1.day }
    }
}

// MARK: - Codable

extension CablewayStop: Codable {
    private enum CodingKeys: String, CodingKey {
        case row, column, angle
    }

    /// `{"row": r, "column": c}`, with `"angle": true` for an angle station.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cell = CellPosition(row: try container.decode(Int.self, forKey: .row), column: try container.decode(Int.self, forKey: .column))
        boards = !(try container.decodeIfPresent(Bool.self, forKey: .angle) ?? false)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(cell.row, forKey: .row)
        try container.encode(cell.column, forKey: .column)
        if !boards { try container.encode(true, forKey: .angle) }
    }
}

extension Cableway: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, kind, stops, legMetres, feederTrips, feederMinutes, localTrips, localMinutes, transfer, meetsNear, ridersToday, riderThousandths, days
    }

    /// The cableway, with its derived figures and takings; refused when
    /// malformed. The world checks its stops and transfer.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(CablewayID.self, forKey: .id)
        kind = try container.decodeIfPresent(Kind.self, forKey: .kind) ?? .aerial
        let stops = try container.decode([CablewayStop].self, forKey: .stops)
        guard stops.count <= Self.maximumStops else {
            throw DecodingError.dataCorruptedError(forKey: .stops, in: container, debugDescription: "A cableway has at most \(Self.maximumStops) stops.")
        }
        self.stops = stops
        legMetres = try container.decode([Int64].self, forKey: .legMetres)
        feederTrips = try container.decodeIfPresent(Int64.self, forKey: .feederTrips) ?? 0
        feederMinutes = try container.decodeIfPresent(Int64.self, forKey: .feederMinutes) ?? 0
        localTrips = try container.decodeIfPresent(Int64.self, forKey: .localTrips) ?? 0
        localMinutes = try container.decodeIfPresent(Int64.self, forKey: .localMinutes) ?? 0
        transfer = try container.decodeIfPresent(BusTransfer.self, forKey: .transfer)
        meetsNear = try container.decodeIfPresent(PlanPoint.self, forKey: .meetsNear)
        ridersToday = try container.decodeIfPresent(Int64.self, forKey: .ridersToday) ?? 0
        riderThousandths = try container.decodeIfPresent(Int64.self, forKey: .riderThousandths) ?? 0
        days = try container.decodeIfPresent([CablewayDay].self, forKey: .days) ?? []
        guard isValid else {
            throw DecodingError.dataCorruptedError(
                forKey: .stops, in: container,
                debugDescription: "A cableway has 2 to \(Self.maximumStops) stops, boarding at both ends, a span of 1 to \(Self.maximumLegMetres) m between each two."
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        // Decision 1040: written for a funicular only, so a gondola's save
        // is what it was.
        if kind != .aerial { try container.encode(kind, forKey: .kind) }
        try container.encode(stops, forKey: .stops)
        try container.encode(legMetres, forKey: .legMetres)
        if feederTrips != 0 { try container.encode(feederTrips, forKey: .feederTrips) }
        if feederMinutes != 0 { try container.encode(feederMinutes, forKey: .feederMinutes) }
        if localTrips != 0 { try container.encode(localTrips, forKey: .localTrips) }
        if localMinutes != 0 { try container.encode(localMinutes, forKey: .localMinutes) }
        try container.encodeIfPresent(transfer, forKey: .transfer)
        try container.encodeIfPresent(meetsNear, forKey: .meetsNear)
        if ridersToday != 0 { try container.encode(ridersToday, forKey: .ridersToday) }
        if riderThousandths != 0 { try container.encode(riderThousandths, forKey: .riderThousandths) }
        if !days.isEmpty { try container.encode(days, forKey: .days) }
    }
}

// MARK: - Commands

extension GameWorld {
    /// Builds a cableway through `stops` (decision 574), paying
    /// ``Cableway/price(of:metres:)``. With `legMetres` (a real one's, one
    /// fewer than the stops) its spans are those lengths; without, the
    /// straight line between the cells' middles, a metre at least. With
    /// `meetsNear` (decision 586, a real one's station) it meets the
    /// station nearest that point (``Cableway/meetsNear``). Decision 1040:
    /// `kind` what runs on it (a gondola lift unless told).
    ///
    /// - Throws, checked in this order: ``GameError/idsExhausted`` once the
    ///   numbers run out; ``GameError/invalidCableway`` for fewer than 2
    ///   stops or more than ``Cableway/maximumStops``, an end that boards
    ///   no one, two stops in a row on one cell, a stop off the world, a
    ///   span not 1 to ``Cableway/maximumLegMetres`` m, or a `meetsNear`
    ///   farther than ``Cableway/namedTransferReach`` from every boarding
    ///   stop;
    ///   ``GameError/insufficientFunds(required:available:)``. The world is
    ///   then unchanged.
    @discardableResult
    public mutating func createCableway(stops: [CablewayStop], legMetres: [Int64]? = nil, meetsNear: PlanPoint? = nil,
                                        kind: Cableway.Kind = .aerial) throws(GameError) -> Cableway {
        let (id, next) = try Self.allocateID(from: nextCablewayID)
        let legs = try cablewayLegs(stops: stops, given: legMetres)
        var cableway = Cableway(id: CablewayID(rawValue: id), kind: kind, stops: stops, legMetres: legs)
        guard cableway.isValid else { throw .invalidCableway }
        if let meetsNear {
            let reach = Cableway.namedTransferReach * Cableway.namedTransferReach
            guard stops.contains(where: { $0.boards && Self.squaredDistance(Self.middle(of: $0.cell), meetsNear) <= reach }) else {
                throw .invalidCableway
            }
            cableway.meetsNear = meetsNear
        }
        try spendOnCableways(Cableway.price(of: stops, metres: cableway.metres))
        cableways.append(cableway)
        nextCablewayID = next
        cablewaysChanged()
        return cableways[cableways.count - 1]
    }

    /// Takes cableway `id` down; nothing is sold back.
    ///
    /// - Throws: ``GameError/unknownCableway(_:)``.
    public mutating func removeCableway(_ id: CablewayID) throws(GameError) {
        let index = try cablewayIndex(of: id)
        cableways.remove(at: index)
        cablewaysChanged()
    }

    // MARK: - Queries

    /// Cableway `id`, or `nil`.
    public func cableway(id: CablewayID) -> Cableway? {
        cableways.first { $0.id == id }
    }

    /// Whether cableway `id` runs on game day `day`: not on a Monday that
    /// is no holiday (its maintenance day), not in a thunderstorm (the
    /// operator stops for lightning), and not while a typhoon covers its
    /// first stop. `false` for no such cableway. Decision 1040: a
    /// funicular runs on Mondays and in thunderstorms
    /// (``Cableway/Kind/restsOnMonday``, ``Cableway/Kind/stopsInThunderstorms``).
    public func cablewayIsOpen(_ id: CablewayID, onDay day: Int64) -> Bool {
        guard let cableway = cableway(id: id) else { return false }
        if cableway.kind.restsOnMonday, StationDemand.weekday(ofDay: day) == 1, holiday(onDay: day) == nil { return false }
        // Decision 1004: the weather at its first stop.
        let first = Self.middle(of: cableway.stops[0].cell)
        if cableway.kind.stopsInThunderstorms, weather(onDay: day, at: first) == .thunderstorm { return false }
        return !typhoons(onDay: day).contains { $0.isActive(onDay: day) && $0.covers(first) }
    }

    /// Decision 1004: the weather of game day `day` at cableway `id`'s
    /// first stop, the one ``cablewayIsOpen(_:onDay:)`` asks; the map's
    /// for no such cableway.
    public func weather(onDay day: Int64, atCableway id: CablewayID) -> Weather {
        guard let cableway = cableway(id: id) else { return weather(onDay: day) }
        return weather(onDay: day, at: Self.middle(of: cableway.stops[0].cell))
    }

    // MARK: - Internals

    func cablewayIndex(of id: CablewayID) throws(GameError) -> Int {
        guard let index = cableways.firstIndex(where: { $0.id == id }) else { throw .unknownCableway(id) }
        return index
    }

    /// The spans of a cableway through `stops`: `given`, or the straight
    /// lines between the cells' middles, rounded half up to the metre.
    private func cablewayLegs(stops: [CablewayStop], given: [Int64]?) throws(GameError) -> [Int64] {
        let rows = Land.rows(in: bounds), columns = Land.columns(in: bounds)
        guard (2...Cableway.maximumStops).contains(stops.count),
              stops.allSatisfy({ (0..<rows).contains($0.cell.row) && (0..<columns).contains($0.cell.column) })
        else { throw .invalidCableway }
        if let given {
            guard given.count == stops.count - 1 else { throw .invalidCableway }
            return given
        }
        return zip(stops, stops.dropFirst()).map { a, b in
            let units = FixedPoint.roundedSquareRoot(Self.squaredDistance(Self.middle(of: a.cell), Self.middle(of: b.cell)))
            return max(1, (units + WorldCoordinate.unitsPerMetre / 2) / WorldCoordinate.unitsPerMetre)
        }
    }

    private mutating func spendOnCableways(_ plain: Money) throws(GameError) {
        let price = ruleModifiers.constructionCost(plain)
        guard price > .zero else { return }
        try economy.spend(price)
        if accounts.mode == .management {
            accounts.bookCapital(day: dayIndex(of: clock.now)) { $0.capitalSpending = $0.capitalSpending + price }
        }
    }

    /// After a cableway is built or taken down: the land's shares and the
    /// plan follow.
    private mutating func cablewaysChanged() {
        refreshLandDemand()
        passengerPlan = PassengerPlanCache()
    }

    // MARK: - The land it draws

    /// Each cableway's share of the land, worked out afresh: every cell
    /// whose middle lies within ``BusRoute/stopReach`` of a boarding stop
    /// and outside every station's ``Land/catchmentRadius`` goes whole to
    /// its nearest boarding stop (then the lower cableway, then the earlier
    /// stop). A cableway that meets a station (``Cableway/transfer``,
    /// worked out here first) brings ``Cableway/riderShare`` of its land to
    /// it, their minutes the walk, ``Cableway/waitMinutes``, the ride to
    /// the stop nearest the station and the walk on, a day at most, the
    /// people's average rounded half up; and every cableway carries the
    /// trips between its stops (``refreshCablewayTrips(_:)``).
    ///
    /// Returns each station's added share and the cells it took, which no
    /// bus stop then draws. Without land demand every figure is 0. Called
    /// by ``refreshLandDemand()``, before the buses.
    mutating func refreshCablewayFeeders() -> (shares: [StationID: LandDemand.Share], cells: Set<Int>) {
        guard !cableways.isEmpty else { return ([:], []) }
        let fed = landStations
        refreshCablewayTransfers(among: fed)
        var added: [StationID: LandDemand.Share] = [:]
        var taken = Set<Int>()
        var figures = [(trips: Int64, minutes: Int64)](repeating: (0, 0), count: cableways.count)
        var stopLand = [[CityBusStopLand]](repeating: [], count: cableways.count)
        if drawsDemandFromLand {
            var walkable = Set<Int>()
            for station in fed {
                land.forEachCell(within: Land.catchmentRadius, of: station.location) { index, _ in walkable.insert(index) }
            }
            var nearest: [Int: (squared: Int64, cableway: Int, stop: Int)] = [:]
            for (position, cableway) in cableways.enumerated() {
                for (stop, point) in cableway.stops.enumerated() where point.boards {
                    land.forEachCell(within: BusRoute.stopReach, of: Self.middle(of: point.cell)) { index, squared in
                        guard !walkable.contains(index) else { return }
                        let candidate = (squared, position, stop)
                        if nearest[index].map({ candidate < $0 }) ?? true { nearest[index] = candidate }
                    }
                }
            }
            var shares = [LandDemand.Share](repeating: LandDemand.Share(), count: cableways.count)
            var weighted = [Int64](repeating: 0, count: cableways.count)
            for position in cableways.indices {
                stopLand[position] = Array(repeating: CityBusStopLand(), count: cableways[position].stops.count)
            }
            for index in nearest.keys.sorted() {
                let (squared, position, stop) = nearest[index]!
                let cell = land.cells[index]
                let people = cell.residents + cell.jobs
                guard people > 0 else { continue }
                taken.insert(index)
                let cableway = cableways[position]
                let walk = BusRoute.walkMinutes(units: FixedPoint.roundedSquareRoot(squared))
                stopLand[position][stop].share.add(cell.residents, cell.jobs, of: cell.use)
                stopLand[position][stop].walked += people * walk
                guard let transfer = cableway.transfer, let met = station(id: transfer.station) else { continue }
                let at = cableway.stops[transfer.stop].cell
                let ride = cableway.rideMinutes(from: stop, to: transfer.stop)
                    + BusRoute.walkMinutes(units: FixedPoint.roundedSquareRoot(Self.squaredDistance(Self.middle(of: at), met.location)))
                let minutes = min(GameTime.minutesPerDay, walk + Cableway.waitMinutes + ride)
                shares[position].add(cell.residents, cell.jobs, of: cell.use)
                weighted[position] += people * minutes
            }
            for position in cableways.indices {
                let people = shares[position].people
                shares[position].scale(Cableway.riderShare)
                guard people > 0, let trips = shares[position].demand?.dailyTrips, let feeds = cableways[position].transfer?.station else { continue }
                figures[position] = (trips, (weighted[position] * 2 + people) / (2 * people))
                var share = added[feeds] ?? LandDemand.Share()
                share.add(shares[position])
                added[feeds] = share
            }
        }
        for position in cableways.indices {
            cableways[position].feederTrips = figures[position].trips
            cableways[position].feederMinutes = figures[position].minutes
        }
        refreshCablewayTrips(stopLand)
        return (added, taken)
    }

    /// Each cableway's station: of `stations`, the nearest a boarding
    /// stop's middle within ``BusRoute/stopReach``, then the lower station
    /// ID, then the earlier stop; `nil` when none is. Never a depot
    /// (``Station/isDepot``), where no line calls (REVIEW-L10, L10-2, as a
    /// city bus route's, decision 587 continued).
    mutating func refreshCablewayTransfers(among stations: [Station]) {
        let reach = BusRoute.stopReach * BusRoute.stopReach
        for position in cableways.indices {
            if let near = cableways[position].meetsNear {
                cableways[position].transfer = Self.namedTransfer(of: cableways[position], near: near, among: stations)
                continue
            }
            var best: (squared: Int64, station: Int, stop: Int)?
            for (stop, point) in cableways[position].stops.enumerated() where point.boards {
                let middle = Self.middle(of: point.cell)
                for station in stations where !station.isDepot {
                    let squared = Self.squaredDistance(middle, station.location)
                    guard squared <= reach else { continue }
                    let candidate = (squared, station.id.rawValue, stop)
                    if best.map({ candidate < $0 }) ?? true { best = candidate }
                }
            }
            cableways[position].transfer = best.map { BusTransfer(station: StationID(rawValue: $0.station), stop: $0.stop) }
        }
    }

    /// Decision 586: the station `cableway` meets when it is given one
    /// near `near`: of `stations` within ``Cableway/namedTransferReach`` of
    /// a boarding stop, the nearest `near` (then the lower station ID),
    /// with its nearest boarding stop (then the earlier); `nil` when none is.
    /// Never a depot (REVIEW-L10, L10-2).
    static func namedTransfer(of cableway: Cableway, near: PlanPoint, among stations: [Station]) -> BusTransfer? {
        let reach = Cableway.namedTransferReach * Cableway.namedTransferReach
        let boarding = cableway.stops.indices.filter { cableway.stops[$0].boards }
        var best: (squared: Int64, station: Int, stop: Int)?
        for station in stations where !station.isDepot {
            let stops = boarding.map { (squaredDistance(middle(of: cableway.stops[$0].cell), station.location), $0) }.filter { $0.0 <= reach }
            guard let stop = stops.min(by: { $0 < $1 }) else { continue }
            let candidate = (squaredDistance(near, station.location), station.id.rawValue, stop.1)
            if best.map({ (candidate.0, candidate.1) < ($0.squared, $0.station) }) ?? true { best = candidate }
        }
        return best.map { BusTransfer(station: StationID(rawValue: $0.station), stop: $0.stop) }
    }

    /// The trips between each cableway's stops, worked out afresh into its
    /// ``Cableway/localTrips`` and ``Cableway/localMinutes`` from
    /// `stopLand`, as a city bus route's (``refreshCityBusTrips(_:)``):
    /// a boarding stop's land times ``Cableway/localShare`` goes to the
    /// other boarding stops by their people (whole parts, the rest to the
    /// largest remainders, then the earlier stop), each part keeping
    /// ``DistanceDemand/share(squaredDistance:)`` of itself for the
    /// straight line, and with a mode shift a part 2 km and more long
    /// losing those that go by road. The minutes are both walks,
    /// ``Cableway/waitMinutes`` and the ride; a cableway's, its trips'
    /// average, rounded half up.
    mutating func refreshCablewayTrips(_ stopLand: [[CityBusStopLand]]) {
        for position in cableways.indices {
            cableways[position].localTrips = 0
            cableways[position].localMinutes = 0
            let reached = stopLand[position]
            guard !reached.isEmpty else { continue }
            let cableway = cableways[position]
            let people = reached.map(\.share.people)
            let walks = reached.map { $0.share.people > 0 ? ($0.walked * 2 + $0.share.people) / (2 * $0.share.people) : 0 }
            var total: Int64 = 0, weighted: Int64 = 0
            for from in reached.indices {
                var share = reached[from].share
                share.scale(Cableway.localShare)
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
                    let squared = Self.squaredDistance(Self.middle(of: cableway.stops[from].cell), Self.middle(of: cableway.stops[part.stop].cell))
                    var kept = part.whole * DistanceDemand.share(squaredDistance: squared) / 1_000
                    let minutes = min(GameTime.minutesPerDay, walks[from] + walks[part.stop] + Cableway.waitMinutes
                        + cableway.rideMinutes(from: from, to: part.stop))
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
            cableways[position].localTrips = min(StationDemand.maximumDailyTrips, total)
            cableways[position].localMinutes = (weighted * 2 + total) / (2 * total)
        }
    }

    /// The cableways bringing `origin`'s trips: each one's trips and
    /// door-to-door minutes.
    func cablewayFeeders(of origin: StationID) -> [(trips: Int64, minutes: Int64)] {
        cableways.compactMap { $0.transfer?.station == origin && $0.feederTrips > 0 ? ($0.feederTrips, $0.feederMinutes) : nil }
    }

    /// `boarded` riders set out from `station` by train, or arrived there
    /// at the end of their journey: the share of them each cableway meeting
    /// it brought (or takes home) rides the cabins, counted in thousandths.
    mutating func countCablewayRiders(_ boarded: Int64, at station: StationID) {
        guard boarded > 0, accounts.mode == .management, !cableways.isEmpty,
              let trips = passengers.first(where: { $0.station == station })?.demand?.dailyTrips, trips > 0 else { return }
        for index in cableways.indices where cableways[index].transfer?.station == station && cableways[index].feederTrips > 0 {
            let thousandths = cableways[index].riderThousandths + boarded * min(trips, cableways[index].feederTrips) * 1_000 / trips
            cableways[index].ridersToday = min(Self.maximumHourly, cableways[index].ridersToday + thousandths / 1_000)
            cableways[index].riderThousandths = thousandths % 1_000
        }
    }

    /// Decision 586: adds `rides`, the tourists' rides on of the day that
    /// ended (``TouristFlows/feederRides``), to each cableway's riders of
    /// that day, before it is settled; since decision 587 to each bus
    /// route's too, whose riders stay at most what its buses hold
    /// (``BusRoute/dailyCapacity``) when it is settled; since decision 589
    /// to each ferry route's, at most what its boats hold
    /// (``FerryRoute/dailyCapacity(onDay:)``). In management mode only, as
    /// the riders from the trains.
    mutating func countFeederRides(_ rides: [FeederAccess.Feeder: Int64]) {
        guard accounts.mode == .management, !rides.isEmpty else { return }
        for index in cableways.indices {
            guard let count = rides[.cableway(cableways[index].id)], count > 0 else { continue }
            cableways[index].ridersToday = min(Self.maximumHourly, cableways[index].ridersToday + count)
        }
        for index in busRoutes.indices {
            guard let count = rides[.bus(busRoutes[index].id)], count > 0 else { continue }
            busRoutes[index].ridersToday = min(Self.maximumHourly, busRoutes[index].ridersToday + count)
        }
        for index in ferryRoutes.indices {
            guard let count = rides[.ferry(ferryRoutes[index].id)], count > 0 else { continue }
            ferryRoutes[index].ridersToday = min(Self.maximumHourly, ferryRoutes[index].ridersToday + count)
        }
    }

    // MARK: - Sightseers (decision 880)

    /// Decision 880: the sights whose visitors come for each cableway's
    /// ride, by the cableways' order: every attraction within
    /// ``Cableway/sightseerReach`` of a boarding stop goes to the cableway
    /// with the nearest one (then the lower cableway), so two ropes at one
    /// sight share nothing twice. Each list in the attractions' order;
    /// all empty without tourism.
    func cablewaySights() -> [[Attraction]] {
        var sights = [[Attraction]](repeating: [], count: cableways.count)
        guard let tourism, !cableways.isEmpty else { return sights }
        let reach = Cableway.sightseerReach * Cableway.sightseerReach
        for attraction in tourism.attractions {
            var best: (squared: Int64, cableway: Int)?
            for (position, cableway) in cableways.enumerated() {
                for stop in cableway.stops where stop.boards {
                    let squared = Self.squaredDistance(Self.middle(of: stop.cell), attraction.point)
                    guard squared <= reach else { continue }
                    if best.map({ (squared, position) < $0 }) ?? true { best = (squared, position) }
                }
            }
            if let best { sights[best.cableway].append(attraction) }
        }
        return sights
    }

    /// Decision 880: the sights whose visitors ride cableway `id`
    /// (``cablewaySights()``); none for no such cableway.
    public func sights(ofCableway id: CablewayID) -> [Attraction] {
        guard let position = cableways.firstIndex(where: { $0.id == id }) else { return [] }
        return cablewaySights()[position]
    }

    /// Decision 880: the rides cableway `id`'s sightseers take on game day
    /// `day`: of each of its sights' visitors that day
    /// (``visitorsExpected(for:onDay:)``), ``Cableway/sightseerPermille``
    /// in thousandths, rounded down, there and back. 0 on a day it stands
    /// still (``cablewayIsOpen(_:onDay:)``) and for no such cableway.
    public func cablewaySightseerRides(_ id: CablewayID, onDay day: Int64) -> Int64 {
        guard let position = cableways.firstIndex(where: { $0.id == id }) else { return 0 }
        return sightseerRides(of: cableways[position], sights: cablewaySights()[position], onDay: day)
    }

    private func sightseerRides(of cableway: Cableway, sights: [Attraction], onDay day: Int64) -> Int64 {
        guard !sights.isEmpty, cablewayIsOpen(cableway.id, onDay: day) else { return 0 }
        let permille = cableway.sightseerPermille
        return sights.reduce(0) { $0 + 2 * (visitorsExpected(for: $1, onDay: day) * permille / 1_000) }
    }

    /// Decision 880: adds the sightseers' rides of the day that ended to
    /// each cableway's riders of that day, before it is settled. In
    /// management mode only, as the riders from the trains.
    mutating func countCablewaySightseers(onDay day: Int64) {
        guard accounts.mode == .management, !cableways.isEmpty, tourism != nil else { return }
        let sights = cablewaySights()
        for index in cableways.indices {
            let rides = sightseerRides(of: cableways[index], sights: sights[index], onDay: day)
            guard rides > 0 else { continue }
            cableways[index].ridersToday = min(Self.maximumHourly, cableways[index].ridersToday + rides)
        }
    }

    /// The day's cableways, a row for them all: each one's riders (those
    /// from the trains, since decision 880 the sightseers, and its
    /// ``Cableway/localTrips``, at most its
    /// ``Cableway/dailyCapacity(onDay:)``, none on a day it stands still)
    /// pay ``Cableway/fare`` in, and its ``Cableway/dailyCost`` goes out
    /// every day; kept on the cableway for ``Cableway/keptDays`` days.
    mutating func settleCableways(day: Int64, time: GameTime) {
        guard accounts.mode == .management, !cableways.isEmpty else { return }
        var fares = Money.zero, cost = Money.zero
        for index in cableways.indices {
            let cableway = cableways[index]
            let open = cablewayIsOpen(cableway.id, onDay: day)
            let riders = open ? min(cableway.dailyCapacity(onDay: day), cableway.ridersToday + cableway.localTrips) : 0
            let dayFares = ruleModifiers.revenue(Money(riders * Cableway.fare.amount))
            let dayCost = ruleModifiers.otherCost(cableway.dailyCost)
            fares = fares + dayFares
            cost = cost + dayCost
            cableways[index].days.append(CablewayDay(day: day, riders: riders, fares: dayFares, cost: dayCost, closed: !open))
            if cableways[index].days.count > Cableway.keptDays { cableways[index].days.removeFirst() }
            cableways[index].ridersToday = 0
        }
        guard fares > .zero || cost > .zero else { return }
        write(LedgerEntry(
            kind: .dailyCableways, time: time, amount: fares - cost,
            breakdown: [LedgerLine(item: .cablewayFares, amount: fares), LedgerLine(item: .cablewayRunning, amount: .zero - cost)]
        ), day: day)
    }

    // MARK: - Validation

    func cablewaysProblem() -> String? {
        guard nextCablewayID >= 1 else { return "The next cableway's number is 1 or more." }
        guard !cableways.isEmpty else { return nil }
        let ids = Set(stations.map(\.id))
        let rows = Land.rows(in: bounds), columns = Land.columns(in: bounds)
        guard cableways.allSatisfy({ $0.isValid && (1..<nextCablewayID).contains($0.id.rawValue) && ($0.transfer.map { ids.contains($0.station) } ?? true)
                  && $0.stops.allSatisfy { (0..<rows).contains($0.cell.row) && (0..<columns).contains($0.cell.column) } }),
              zip(cableways, cableways.dropFirst()).allSatisfy({ $0.id < $1.id })
        else {
            return "Each cableway is well formed, a number handed out, in order, its stops in the world and its transfer a station the world has."
        }
        return nil
    }
}
