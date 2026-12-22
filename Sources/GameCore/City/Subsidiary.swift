// Subsidiary businesses (ARCHITECTURE decision 173): this game's way of
// spending a rich company's cash. A department store, a hotel or an
// amusement park does not let its floors; it trades, and each midnight takes
// in what the passengers of the stations round it spend, pays its goods and
// its staff, and books the profit or loss on its own account. Built early,
// where the district has not grown yet, and sold once it has, it makes the
// game's loop of building, waiting and selling high. A temple (decision
// 361) trades too: its customers are the tourists it draws as a sight
// (Tourism.swift), who leave offerings and buy incense and snacks. Since
// decision 1104 five venues trade too, their customers the riders they
// bring at their own hours (Venues.swift).
//
// The reference has no property (docs/research/CITY_BUILDING_STUDY.md §2):
// the categories and every number below are this project's, tuned by
// `BalanceReportTests`.

/// The rules of a subsidiary's trade (decision 173).
public enum SubsidiaryRules {
    /// How far a station's passengers come from: 800 m, in world units.
    public static let reach: Int64 = 51_200
    /// What a department store takes of the trips of the stations in reach,
    /// in thousandths; a shopping station's trips count one and a half
    /// times.
    public static let departmentStoreCapture: Int64 = 40
    public static let departmentStoreShoppingTenths: Int64 = 15
    /// What a hotel takes, in thousandths, of the trips that start outside
    /// the city (an outside connection, or an intercity station: its daily
    /// trips and a two-hundredth of its hinterland), and of the trips of a
    /// scenic station.
    public static let hotelIntercityCapture: Int64 = 6
    public static let hotelScenicCapture: Int64 = 10
    /// The intercity trips a day of a station with a hinterland, in
    /// thousandths of it.
    public static let hinterlandTripsPermille: Int64 = 5
    /// What an amusement park takes, in thousandths, of all the trips of
    /// the stations in reach, and of the trips of the other stations on the
    /// lines that call at them.
    public static let parkCapture: Int64 = 30
    public static let parkLineCapture: Int64 = 5
    /// What a customer spends, in cents (of the New Taiwan dollar since
    /// decision 499, 3 to the dollar these were set in).
    public static func spend(of kind: PlacedBuildingKind) -> Int64 {
        switch kind {
        case .departmentStore: 5_400
        case .hotel: 25_500
        case .amusementPark: 10_500
        case .temple: SubsidiaryRules.templeSpend
        case .nightMarket: SubsidiaryRules.nightMarketSpend
        case .railwayMuseum: SubsidiaryRules.museumSpend
        case .morningMarket, .officeTower, .leisureFarm, .theatre, .sportsArena: VenueRules.spend(kind)
        default: 0
        }
    }
    /// The goods and running costs, in hundredths of what is taken.
    public static func variableCostPercent(of kind: PlacedBuildingKind) -> Int64 {
        switch kind {
        case .departmentStore: 65
        case .temple: templeVariableCostPercent
        case .nightMarket: nightMarketVariableCostPercent
        case .railwayMuseum: museumVariableCostPercent
        case .morningMarket, .officeTower, .leisureFarm, .theatre, .sportsArena: VenueRules.variableCostPercent(kind)
        default: 55
        }
    }
    /// What a temple's visitor leaves, in cents (decision 361): offerings,
    /// lamps, incense and a snack at its gate, set so a temple beside the
    /// first line pays back in some 965 days, inside the hotel's 720 to
    /// 1,440 (measured in decision 361).
    public static let templeSpend: Int64 = 9_000
    /// A temple's incense, lamps and festivals, in hundredths of what it
    /// takes (decision 361).
    public static let templeVariableCostPercent: Int64 = 40
    /// What a night market's visitor spends, in cents (decision 361's
    /// sequel): a few snacks, a drink and a stall game.
    public static let nightMarketSpend: Int64 = 9_000
    /// A night market's food and its stallholders' share, in hundredths of
    /// what it takes (decision 361's sequel).
    public static let nightMarketVariableCostPercent: Int64 = 60
    /// What a railway museum's visitor spends, in cents (decision 684):
    /// NT$150, the NT$100 of the National Railway Museum's full ticket and
    /// half as much again in its shop and café.
    public static let museumSpend: Int64 = 15_000
    /// A museum's keeping of its exhibits, its guides and its shop's goods,
    /// in hundredths of what it takes (decision 684).
    public static let museumVariableCostPercent: Int64 = 50
    /// What keeping one exhibit costs a museum a day, in cents (decision
    /// 684): NT$1,000, the cleaning, paint and shelter of a preserved
    /// train, for each exhibit that counts towards its rating
    /// (``Tourism/exhibitsCounted``).
    public static let museumExhibitUpkeep: Int64 = 100_000
    /// The staff, each day, in ten-thousandths of what the building cost,
    /// rounded up: 0.04 %.
    public static let staffBasisPoints: Int64 = 4
    /// What a sale brings at least, as a multiple of the profit of the last
    /// twelve months.
    public static let saleProfitMultiple: Int64 = 6
    /// Months kept: calendar months (decision 1107; thirty days before it).
    public static let monthsKept = 12
}

extension PlacedBuildingKind {
    /// Whether it trades (decision 173) rather than lets.
    public var isSubsidiary: Bool {
        switch self {
        case .departmentStore, .hotel, .amusementPark, .temple, .nightMarket, .railwayMuseum: true
        case .morningMarket, .officeTower, .leisureFarm, .theatre, .sportsArena: true
        default: false
        }
    }
}

/// One month's trade.
public struct SubsidiaryMonth: Hashable, Codable, Sendable {
    public var sales: Money = .zero
    public var cost: Money = .zero

    public init(sales: Money = .zero, cost: Money = .zero) {
        self.sales = sales
        self.cost = cost
    }

    public var profit: Money { sales - cost }
}

/// A subsidiary's books (decision 173): the month in progress, the months
/// closed before it (at most twelve, the newest last) and the totals since
/// it opened.
public struct SubsidiaryBooks: Hashable, Codable, Sendable {
    /// The month in progress: ``GameCalendar/monthIndex(ofDay:)`` (the
    /// game day ÷ 30 before decision 1107).
    public internal(set) var month: Int64 = 0
    public internal(set) var thisMonth = SubsidiaryMonth()
    public internal(set) var closed: [SubsidiaryMonth] = []
    public internal(set) var totalSales: Money = .zero
    public internal(set) var totalCost: Money = .zero

    public init() {}

    /// Last month's trade (nothing before one has closed).
    public var lastMonth: SubsidiaryMonth { closed.last ?? SubsidiaryMonth() }

    /// Profit since it opened.
    public var totalProfit: Money { totalSales - totalCost }

    /// The profit of the last twelve months, this one included.
    public var trailingProfit: Money {
        closed.suffix(SubsidiaryRules.monthsKept - 1).reduce(thisMonth.profit) { $0 + $1.profit }
    }

    /// Whether it has traded at all.
    public var hasTraded: Bool { totalSales != .zero || totalCost != .zero }

    /// Books a day's trade on day `day`, closing the months it has passed.
    mutating func record(sales: Money, cost: Money, day: Int64) {
        // Decision 1107: a save of the 30-day months may count a later
        // month than the calendar's; it runs on until the calendar reaches it.
        let month = GameCalendar.monthIndex(ofDay: max(0, day))
        if !hasTraded {
            self.month = month
        } else if month > self.month {
            // The month in progress closes, then any month with no trade.
            closed.append(thisMonth)
            for _ in 0..<min(month - self.month - 1, Int64(SubsidiaryRules.monthsKept)) { closed.append(SubsidiaryMonth()) }
            if closed.count > SubsidiaryRules.monthsKept { closed.removeFirst(closed.count - SubsidiaryRules.monthsKept) }
            thisMonth = SubsidiaryMonth()
            self.month = month
        }
        thisMonth.sales = thisMonth.sales + sales
        thisMonth.cost = thisMonth.cost + cost
        totalSales = totalSales + sales
        totalCost = totalCost + cost
    }

    func isValid(for kind: PlacedBuildingKind) -> Bool {
        let limit = StationDemandLimits.maximumAccrued
        let amounts = [thisMonth.sales, thisMonth.cost, totalSales, totalCost] + closed.flatMap { [$0.sales, $0.cost] }
        guard month >= 0, closed.count <= SubsidiaryRules.monthsKept,
              amounts.allSatisfy({ (0...limit).contains($0.amount) })
        else { return false }
        return kind.isSubsidiary || self == SubsidiaryBooks()
    }
}

enum StationDemandLimits {
    static let maximumAccrued: Int64 = 1 << 50
}

/// What one subsidiary took on a day (decision 173).
public struct SubsidiaryDay: Hashable, Sendable {
    public let customers: Int64
    public let sales: Money
    public let cost: Money
}

extension GameWorld {
    // MARK: - Queries

    /// Stations a passenger train calls at that take passengers (decision
    /// 173, a later fix: not a closed one, nor one every train of its line
    /// passes, as ``isServedStation(_:)``).
    private func servedStationIDs() -> Set<StationID> {
        Set(stations.lazy.map(\.id).filter(isServedStation))
    }

    /// The customers `building` would have on day `day`, shared with the
    /// subsidiaries of its kind within reach of it (decision 173).
    public func subsidiaryCustomers(of building: PlacedBuilding, onDay day: Int64) -> Int64 {
        guard building.kind.isSubsidiary else { return 0 }
        let served = servedStationIDs()
        return customers(of: building, onDay: day, served: served, passes: dayPassDay(onDay: day))
    }

    private func customers(of building: PlacedBuilding, onDay day: Int64, served: Set<StationID>, passes: DayPassDay) -> Int64 {
        // Decision 361: a temple's customers are its own tourists, and
        // since its sequel a night market's.
        if building.kind.isSight { return sightVisitors(of: building, onDay: day) }
        // Decision 1104: a venue's are the riders it brings.
        if building.kind.isVenue { return venueCustomers(of: building, onDay: day) }
        let reach = SubsidiaryRules.reach
        func weight(of station: Station) -> Int64 {
            let dx = station.point.x - building.centre.x, dy = station.point.y - building.centre.y
            let d2 = dx * dx + dy * dy
            guard d2 <= reach * reach else { return 0 }
            return 1_000 - 1_000 * d2 / (reach * reach)
        }
        func trips(of station: Station) -> (demand: StationDemand, trips: Int64)? {
            guard let demand = stationDemand(of: station.id) else { return nil }
            return (demand, scaledTrips(weeklyDemand ? demand.trips(onDay: day) : demand.dailyTrips, at: station.id))
        }
        // Numerators are in (trips × thousandths of capture × tenths ×
        // thousandths of weight); each rate below divides them out.
        var numerator: Int64 = 0
        var denominator: Int64 = 1_000_000
        var best: Int64 = 0
        for station in stations where served.contains(station.id) {
            let w = weight(of: station)
            guard w > 0, let (demand, t) = trips(of: station) else { continue }
            best = max(best, w)
            switch building.kind {
            case .departmentStore:
                let tenths = demand.kind == .shopping ? SubsidiaryRules.departmentStoreShoppingTenths : 10
                numerator += t * SubsidiaryRules.departmentStoreCapture * tenths * w
                denominator = 10_000_000
            case .hotel:
                if isOutsideConnection(station.id) || demand.hinterland > 0 {
                    let intercity = t + demand.hinterland * SubsidiaryRules.hinterlandTripsPermille / 1_000
                    numerator += intercity * SubsidiaryRules.hotelIntercityCapture * 10 * w
                }
                if demand.kind == .scenic {
                    numerator += t * SubsidiaryRules.hotelScenicCapture * 10 * w
                }
                denominator = 10_000_000
            case .amusementPark:
                numerator += t * SubsidiaryRules.parkCapture * 10 * w
                denominator = 10_000_000
            default:
                break
            }
            // Decision 324: the day pass's holders visiting the station.
            if let holders = passes.visits[station.id] {
                let capture: Int64 = switch building.kind {
                case .amusementPark: DayPass.parkCapture
                case .departmentStore: DayPass.storeCapture
                case .hotel: DayPass.hotelStay
                default: 0
                }
                numerator += holders * capture * 10 * w
            }
        }
        if building.kind == .amusementPark, best > 0 {
            // The other stations on the lines that call at the stations in reach.
            var inReach: Set<StationID> = [], along: Set<StationID> = []
            for station in stations where served.contains(station.id) && weight(of: station) > 0 { inReach.insert(station.id) }
            for line in lines where !line.isFreight {
                // The stops its trains call at that take passengers.
                let calls = line.stops.filter { served.contains($0) && line.hasTrainsCalling(at: $0) }
                if calls.contains(where: inReach.contains) { along.formUnion(calls) }
            }
            for id in along.sorted() where !inReach.contains(id) {
                if let station = station(id: id), let (_, t) = trips(of: station) {
                    numerator += t * SubsidiaryRules.parkLineCapture * 10 * best
                }
            }
        }
        let rivals = Int64(placedBuildings.filter { $0.kind == building.kind && Self.distanceSquared($0.centre, building.centre) <= reach * reach }.count)
        var guests: Int64 = 0
        if building.kind == .hotel, let sights = tourism?.attractions {
            // Decision 174, a later fix: the tourists of the sights near it
            // who stay the night, shared with the hotels there.
            for sight in sights where Self.distanceSquared(sight.point, building.centre) <= reach * reach {
                guests += hotelGuests(of: sight, onDay: day)
            }
        }
        return numerator / denominator / max(1, rivals) + guests
    }

    private static func distanceSquared(_ a: PlanPoint, _ b: PlanPoint) -> Int64 {
        let dx = a.x - b.x, dy = a.y - b.y
        return dx * dx + dy * dy
    }

    /// What `building` takes and spends on day `day` (decision 173): its
    /// customers at their spend, less the goods and running costs and the
    /// day's staff. Nothing for a building that lets.
    public func subsidiaryDay(of building: PlacedBuilding, onDay day: Int64) -> SubsidiaryDay {
        guard building.kind.isSubsidiary else { return SubsidiaryDay(customers: 0, sales: .zero, cost: .zero) }
        let customers = subsidiaryCustomers(of: building, onDay: day)
        return subsidiaryDay(of: building, customers: customers)
    }

    private func subsidiaryDay(of building: PlacedBuilding, customers: Int64) -> SubsidiaryDay {
        let sales = customers * SubsidiaryRules.spend(of: building.kind)
        let variable = sales * SubsidiaryRules.variableCostPercent(of: building.kind) / 100
        let staff = (building.cost.amount * SubsidiaryRules.staffBasisPoints + 9_999) / 10_000
        // Decision 684: a museum keeps its exhibits whether anyone comes.
        let keeping = Int64(min(building.exhibits.count, Tourism.exhibitsCounted)) * SubsidiaryRules.museumExhibitUpkeep
        return SubsidiaryDay(customers: customers, sales: ruleModifiers.revenue(Money(sales)),
                             cost: ruleModifiers.otherCost(Money(variable + staff + keeping)))
    }

    /// Settles day `day` of every subsidiary (decision 173): its books, and
    /// one ledger row of the sales taken and the costs paid.
    mutating func settleSubsidiaries(day: Int64, time: GameTime) {
        guard accounts.mode == .management else { return }
        let served = servedStationIDs()
        let passes = dayPassDay(onDay: day)
        var sales = Money.zero, cost = Money.zero
        for index in placedBuildings.indices where placedBuildings[index].kind.isSubsidiary {
            let building = placedBuildings[index]
            let result = subsidiaryDay(of: building, customers: customers(of: building, onDay: day, served: served, passes: passes))
            placedBuildings[index].books.record(sales: result.sales, cost: result.cost, day: day)
            sales = sales + result.sales
            cost = cost + result.cost
        }
        guard sales > .zero || cost > .zero else { return }
        write(LedgerEntry(
            kind: .dailySubsidiary, time: time, amount: sales - cost,
            breakdown: [LedgerLine(item: .subsidiarySales, amount: sales), LedgerLine(item: .subsidiaryCost, amount: .zero - cost)]
        ), day: day)
    }
}
