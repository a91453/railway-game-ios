// Decision 1104 (FUSE-BUILDING-KINDS): five subsidiaries the company builds
// whose customers ride to them at hours of their own, hours the city's
// homes, shops and offices do not fill: a morning market at dawn, an office
// tower's workers home late in the evening, a leisure farm in the day and
// at the weekend, a theatre's audience to the evening show and home after
// ten, a sports arena's crowd all leaving at once when the game ends. They
// draw their riders as decision 533's schools and hospitals do
// (CivicRiders.swift): from the stations within their reach, shared by
// those stations' residents, riding there and back on their own hours as
// any other passenger (they pay the fare, change trains and fill them). The
// riders who reached it are its customers that night: what each spends,
// less its goods and costs and the day's staff, is its trade
// (Subsidiary.swift).
//
// The old version's building table (`docs/studio/research/old-version-specs`
// in the assets repository) gives each building a "peak hour type": a
// morning market, a business evening, a daytime farm, a night culture, an
// arena's end of the game. The kinds and their hours follow it; the numbers
// are this project's, tuned by `BalanceReportTests`.

/// The numbers of decision 1104.
public enum VenueRules {
    /// The riders a venue of `kind` draws on an ordinary day, at most,
    /// before the day's factor (``dayFactor(_:weekday:holiday:weather:)``)
    /// and the stations within its reach cap it.
    public static func riders(_ kind: PlacedBuildingKind) -> Int64 {
        switch kind {
        case .morningMarket: 240
        case .officeTower: 360
        case .leisureFarm: 240
        case .theatre: 240
        case .sportsArena: 480
        default: 0
        }
    }

    /// One rider a day for every this many residents of the stations
    /// within reach: a small town fills no arena.
    public static func residentsPerRider(_ kind: PlacedBuildingKind) -> Int64 {
        switch kind {
        case .morningMarket, .officeTower: 40
        case .theatre: 60
        case .leisureFarm: 80
        case .sportsArena: 20
        default: 40
        }
    }

    /// How far its riders come, in world units: a market's shoppers from
    /// 12 km, the others' from 25 km.
    public static func reach(_ kind: PlacedBuildingKind) -> Int64 {
        kind == .morningMarket ? CivicRiderRules.schoolReach : CivicRiderRules.hospitalReach
    }

    /// The day's factor of a venue of `kind`, in thousandths: a market and
    /// a theatre shut on a Monday that is not a holiday, a theatre fuller
    /// on Friday, Saturday and a holiday; an office tower on weekdays only
    /// (a few on Saturday); a farm as a sight's day
    /// (``Tourism/dayFactor(weekday:holiday:)``), and fewer in the rain;
    /// an arena full on its game days, Friday, the weekend and a holiday,
    /// and a few at its gym on the others. `weekday` is 0 for Sunday.
    public static func dayFactor(_ kind: PlacedBuildingKind, weekday: Int, holiday: Bool, weather: Weather) -> Int64 {
        switch kind {
        case .morningMarket:
            if weekday == 1 && !holiday { return 0 }
            return holiday || weekday == 0 || weekday == 6 ? 1_300 : 1_000
        case .officeTower:
            if holiday || weekday == 0 { return 0 }
            return weekday == 6 ? 150 : 1_000
        case .leisureFarm:
            let rain: Int64 = switch weather {
            case .clear: 1_000
            case .rain: 700
            case .thunderstorm: 400
            }
            return Tourism.dayFactor(weekday: weekday, holiday: holiday) * rain / 1_000
        case .theatre:
            if weekday == 1 && !holiday { return 0 }
            return holiday || weekday == 5 || weekday == 6 ? 1_300 : 1_000
        case .sportsArena:
            return holiday || weekday == 5 || weekday == 6 || weekday == 0 ? 1_000 : 80
        default:
            return 0
        }
    }

    /// Each hour's share of its riders' rides there, hour 0 first: to a
    /// market from five, most at six; to an office tower from seven; to a
    /// farm in the morning; to a theatre for a half past seven curtain; to
    /// an arena for a half past six first pitch.
    static func outbound(_ kind: PlacedBuildingKind) -> [Int64] {
        switch kind {
        case .morningMarket: [0, 0, 0, 0, 0, 2, 4, 3, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .officeTower: [0, 0, 0, 0, 0, 0, 0, 2, 5, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .leisureFarm: [0, 0, 0, 0, 0, 0, 0, 0, 1, 3, 4, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .theatre: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 4, 5, 0, 0, 0, 0]
        case .sportsArena: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 3, 5, 1, 0, 0, 0, 0]
        default: Array(repeating: 0, count: 24)
        }
    }

    /// Each hour's share of the rides home: from a market by eleven; from
    /// an office tower from five to eight, most at six, later than the
    /// city's offices; from a farm in the afternoon; from a theatre after
    /// ten; from an arena nearly all at nine, the hour the game ends
    /// (the old version's arena peak).
    static func back(_ kind: PlacedBuildingKind) -> [Int64] {
        switch kind {
        case .morningMarket: [0, 0, 0, 0, 0, 0, 0, 1, 3, 3, 2, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .officeTower: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 4, 3, 1, 0, 0, 0]
        case .leisureFarm: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 3, 4, 2, 0, 0, 0, 0, 0, 0]
        case .theatre: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 6, 2]
        case .sportsArena: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 7, 2, 0]
        default: Array(repeating: 0, count: 24)
        }
    }

    /// What the company takes of each customer, in cents: its share, not
    /// the whole bill (the stallholders, tenants, companies and teams keep
    /// the rest): a market's stall rent and car park, NT$15 a shopper; an
    /// office tower's rent, NT$25 a worker a day; a farm's ticket and
    /// lunch, NT$100; a theatre's share of the box office, NT$100; an
    /// arena's share of the ticket and the food, NT$60. Tuned so that, with
    /// the fares its riders pay, one beside the first line pays back in
    /// 720–1,440 days as a school, a temple or a night market does
    /// (decision 1104's balance).
    public static func spend(_ kind: PlacedBuildingKind) -> Int64 {
        switch kind {
        case .morningMarket: 1_500
        case .officeTower: 2_500
        case .leisureFarm: 10_000
        case .theatre: 10_000
        case .sportsArena: 6_000
        default: 0
        }
    }

    /// Its goods and running costs, in hundredths of what it takes: a
    /// market's cleaning and power, an office tower's, a farm's crops and
    /// cooks, a theatre's stage and staff and an arena's match days.
    public static func variableCostPercent(_ kind: PlacedBuildingKind) -> Int64 {
        switch kind {
        case .morningMarket: 30
        case .officeTower: 40
        case .leisureFarm: 80
        case .theatre: 90
        case .sportsArena: 80
        default: 0
        }
    }
}

extension PlacedBuildingKind {
    /// Whether it is a venue (decision 1104): a subsidiary whose customers
    /// are the riders it brings at its own hours.
    public var isVenue: Bool {
        switch self {
        case .morningMarket, .officeTower, .leisureFarm, .theatre, .sportsArena: true
        default: false
        }
    }
}

extension GameWorld {
    /// The most riders a venue of `kind` draws on game day `day` at
    /// `point` (decision 1104), before the stations within reach cap it:
    /// its riders by the day's factor, none on a day it is shut.
    func venueRidersExpected(_ kind: PlacedBuildingKind, at point: PlanPoint, onDay day: Int64) -> Int64 {
        let factor = VenueRules.dayFactor(kind, weekday: StationDemand.weekday(ofDay: day), holiday: holiday(onDay: day) != nil,
                                          weather: kind == .leisureFarm ? weather(onDay: day, at: point) : .clear)
        return VenueRules.riders(kind) * factor / 1_000
    }

    /// Counts the riders who reached each venue on the day that ended
    /// (decision 1104), on the network as it ran at noon
    /// (``Tourism/countingGraph(of:day:)``, as decision 551 counts the
    /// sights'): its customers tonight. Runs at midnight, before the day
    /// is settled.
    mutating func closeVenueDay(_ day: Int64) {
        guard day >= 0, placedBuildings.contains(where: \.kind.isVenue) else { return }
        let world = self
        let graph = passengerRoutingMode == .network ? Tourism.countingGraph(of: self, day: day) : nil
        var flows = TouristFlows()
        let arrivals = world.addCivicFlows(onDay: day, to: &flows) { world.reaches(from: $0, to: $1, graph: graph) }
        for index in placedBuildings.indices where placedBuildings[index].kind.isVenue {
            placedBuildings[index].visitors = arrivals[placedBuildings[index].id] ?? 0
        }
    }

    /// The customers venue `building` has on game day `day` (decision
    /// 1104): the riders the day that has just closed counted, any other
    /// day those the passenger model reaches it with now.
    func venueCustomers(of building: PlacedBuilding, onDay day: Int64) -> Int64 {
        if day == dayIndex(of: clock.now) - 1 { return building.visitors }
        let world = self
        let graph = passengerRoutingMode == .network ? PassengerRouteGraph(world: self) : nil
        var flows = TouristFlows()
        return world.addCivicFlows(onDay: day, to: &flows) { world.reaches(from: $0, to: $1, graph: graph) }[building.id] ?? 0
    }
}
