// Decision 1479 (MULTI-REGION-PHASE-B-ENGINE): what a region the player is
// not on does while no train of it moves, worked out from its record
// (``RegionStatisticalSnapshot``, decision 1245) alone:
//
// - its money, a day or many days at once, as an addition to the company's
//   one ledger;
// - the trains it sends through a portal into the region the player is on,
//   in any stretch of time, as ``PortalHandover``s;
// - where its trains stand on their lines at the moment the player comes
//   back, without running the time in between.
//
// Pure values and whole numbers, as everything GameCore keeps: nothing here
// reads a clock, and every answer is a function of what it is given, so a
// batch, a day at a time and a save carried on all give the same. No rule
// of ``GameWorld`` reads it yet and no save holds it: wiring it in is the
// next step (`docs/decisions/1479.md`).

/// The money, the border trains and the trains on the line of a region the
/// player is not on (decision 1479).
public enum MultiRegionLedgerEngine {
    // MARK: - What is refused

    /// Why the engine refused what it was given.
    public enum Failure: Error, Hashable, Sendable {
        /// The record is of the region the player is on, whose trains run
        /// for real: settling it too would count its day twice.
        case regionIsActive(RegionID)
        /// Two records of one region.
        case regionTwice(RegionID)
        /// Fewer than no days.
        case daysBelowZero
        /// A region owes less than nothing.
        case loanBelowZero(RegionID)
        /// The record was taken after the time asked about.
        case snapshotFromTheFuture(RegionID)
        /// A portal the catalog does not have.
        case unknownPortal(String)
        /// A portal that does not touch the record's region.
        case portalNotOfRegion(String)
        /// A line the record does not have.
        case unknownLine(String)
        /// One line's table twice.
        case lineTwice(String)
        /// Trains closer together than ``minimumHeadwaySeconds`` on the
        /// line or portal named.
        case headwayTooShort(String)
        /// A stretch of time that ends before it starts.
        case windowOutOfOrder
        /// A stretch of time longer than ``maximumInjectionWindowSeconds``.
        case windowTooLong
        /// A time before second 0 or beyond ``maximumSecond``.
        case timeOutOfRange
        /// An amount that does not fit.
        case overflow
    }

    /// The closest together a record's trains may run, in seconds: closer
    /// is no railway's timetable, and would make a list of trains without
    /// end.
    public static let minimumHeadwaySeconds: Int64 = 30
    /// The latest time the engine answers for, far beyond any game, and
    /// small enough that every sum below fits an `Int64`.
    public static let maximumSecond: Int64 = Int64.max / 4
    /// The most a region may owe and still be settled: far beyond any
    /// game, and small enough that a day's interest on it fits.
    public static let maximumLoanOwed = Money(Int64.max / 2_000)

    /// Refuses a record whose portals are not its region's or whose trains
    /// run closer together than ``minimumHeadwaySeconds``. (Its amounts
    /// and names are checked when it is made.)
    public static func validate(_ snapshot: RegionStatisticalSnapshot, portals: [BorderPortalSpec] = BorderPortalCatalog.all) throws {
        for line in snapshot.lineMetrics {
            for period in line.periods where isTooShort(period.headwaySeconds) {
                throw Failure.headwayTooShort(line.lineID)
            }
        }
        for flow in snapshot.portalFlows {
            guard let portal = BorderPortalCatalog.portal(id: flow.portalID, in: portals) else { throw Failure.unknownPortal(flow.portalID) }
            guard portal.region(across: snapshot.regionID) != nil else { throw Failure.portalNotOfRegion(flow.portalID) }
            for headway in flow.headways where isTooShort(headway.outboundHeadwaySeconds) || isTooShort(headway.inboundHeadwaySeconds) {
                throw Failure.headwayTooShort(flow.portalID)
            }
        }
    }

    static func isTooShort(_ headway: Int64) -> Bool {
        headway > 0 && headway < minimumHeadwaySeconds
    }

    // MARK: - Money

    /// What a region the player is not on made in some days: its record's
    /// day, that many times.
    public struct Settlement: Hashable, Sendable {
        public let regionID: RegionID
        /// The days settled, `0` or more.
        public let days: Int64
        /// Its takings in those days, `0` or more.
        public let revenue: Money
        /// Its running costs in those days, `0` or more.
        public let operatingCost: Money
        /// The interest on what the region owes in those days, `0` or more.
        public let loanInterest: Money
        /// How much its cities grew in those days, per ten thousand, each
        /// day's growth added (not compounded: the city rules compound it
        /// when the region is built again); below zero when they shrank.
        public let cityGrowth: Int64
        /// ``revenue`` less ``operatingCost`` and ``loanInterest``: what
        /// the company's balance moves by.
        public let netCashFlow: Money

        /// The settlement, or `nil` when the days or an amount is below
        /// zero or the net does not fit.
        public init?(regionID: RegionID, days: Int64, revenue: Money, operatingCost: Money, loanInterest: Money, cityGrowth: Int64) {
            guard days >= 0, revenue >= .zero, operatingCost >= .zero, loanInterest >= .zero,
                  let net = checkedDifference(revenue.amount - operatingCost.amount, loanInterest.amount)
            else { return nil }
            self.regionID = regionID
            self.days = days
            self.revenue = revenue
            self.operatingCost = operatingCost
            self.loanInterest = loanInterest
            self.cityGrowth = cityGrowth
            netCashFlow = Money(net)
        }
    }

    /// What the regions the player is not on add to the company's one
    /// ledger: each region's settlement and their sums.
    public struct CompanyLedgerDelta: Hashable, Sendable {
        /// Each region once, in the order of ``RegionID/allCases``.
        public let settlements: [Settlement]
        public let revenue: Money
        public let operatingCost: Money
        public let loanInterest: Money
        /// What the company's balance moves by; below zero for a loss.
        public let netCashFlow: Money

        /// Nothing settled.
        public static let empty = CompanyLedgerDelta(unchecked: [], .zero, .zero, .zero, .zero)

        /// The sums of `settlements`, or `nil` when a region is in them
        /// twice or out of the order of ``RegionID/allCases``, or a sum
        /// does not fit.
        public init?(settlements: [Settlement]) {
            let ranks = settlements.compactMap { RegionID.allCases.firstIndex(of: $0.regionID) }
            guard zip(ranks, ranks.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
            var revenue: Int64 = 0, cost: Int64 = 0, interest: Int64 = 0, net: Int64 = 0
            for settlement in settlements {
                guard let nextRevenue = checkedSum(revenue, settlement.revenue.amount),
                      let nextCost = checkedSum(cost, settlement.operatingCost.amount),
                      let nextInterest = checkedSum(interest, settlement.loanInterest.amount),
                      let nextNet = checkedSum(net, settlement.netCashFlow.amount)
                else { return nil }
                revenue = nextRevenue
                cost = nextCost
                interest = nextInterest
                net = nextNet
            }
            self.init(unchecked: settlements, Money(revenue), Money(cost), Money(interest), Money(net))
        }

        private init(unchecked settlements: [Settlement], _ revenue: Money, _ cost: Money, _ interest: Money, _ net: Money) {
            self.settlements = settlements
            self.revenue = revenue
            operatingCost = cost
            loanInterest = interest
            netCashFlow = net
        }

        /// `balance` after these settlements, or `nil` when it does not
        /// fit.
        public func balance(after balance: Money) -> Money? {
            checkedSum(balance.amount, netCashFlow.amount).map { Money($0) }
        }
    }

    /// Settles `days` days of the region `snapshot` records: its takings
    /// less its running costs and the interest on `loanOwed`, the part of
    /// the company's debt that is this region's (nothing when the region
    /// the player is on already pays the whole loan's interest, as one
    /// world does today). The interest is the game's own
    /// (``GameWorld/dailyLoanInterest(on:)``, decision 67), a day's times
    /// the days.
    ///
    /// Many days at once are the same as each day by itself, added.
    public static func settle(
        _ snapshot: RegionStatisticalSnapshot, days: Int64 = 1, loanOwed: Money = .zero,
        portals: [BorderPortalSpec] = BorderPortalCatalog.all
    ) throws -> Settlement {
        guard days >= 0 else { throw Failure.daysBelowZero }
        guard loanOwed >= .zero else { throw Failure.loanBelowZero(snapshot.regionID) }
        guard loanOwed <= maximumLoanOwed else { throw Failure.overflow }
        try validate(snapshot, portals: portals)
        let interest = GameWorld.dailyLoanInterest(on: loanOwed)
        guard let revenue = checkedProduct(snapshot.dailyRevenue.amount, days),
              let cost = checkedProduct(snapshot.dailyOperatingCost.amount, days),
              let interestPaid = checkedProduct(interest.amount, days),
              let growth = checkedProduct(snapshot.cityGrowthRate, days),
              let settlement = Settlement(
                  regionID: snapshot.regionID, days: days, revenue: Money(revenue), operatingCost: Money(cost),
                  loanInterest: Money(interestPaid), cityGrowth: growth
              )
        else { throw Failure.overflow }
        return settlement
    }

    /// Settles `days` days of every region in `snapshots`, none of which
    /// is `activeRegion`, into one addition to the company's ledger. The
    /// order they are given in does not matter.
    public static func settleInactiveRegions(
        _ snapshots: [RegionStatisticalSnapshot], activeRegion: RegionID, days: Int64 = 1, loansOwed: [RegionID: Money] = [:],
        portals: [BorderPortalSpec] = BorderPortalCatalog.all
    ) throws -> CompanyLedgerDelta {
        guard days >= 0 else { throw Failure.daysBelowZero }
        return try combine(snapshots, activeRegion: activeRegion, loansOwed: loansOwed, portals: portals) { _ in days }
    }

    /// Settles every midnight after `from` up to and including `to`, for
    /// every region in `snapshots`. A record taken after `from` is settled
    /// only from when it was taken: until then its region ran for real and
    /// settled its own days.
    public static func settleInactiveRegions(
        _ snapshots: [RegionStatisticalSnapshot], activeRegion: RegionID, from: GameTime, to: GameTime,
        loansOwed: [RegionID: Money] = [:], portals: [BorderPortalSpec] = BorderPortalCatalog.all
    ) throws -> CompanyLedgerDelta {
        guard from <= to else { throw Failure.windowOutOfOrder }
        return try combine(snapshots, activeRegion: activeRegion, loansOwed: loansOwed, portals: portals) { snapshot in
            guard snapshot.capturedAtSeconds <= to.seconds else { throw Failure.snapshotFromTheFuture(snapshot.regionID) }
            return midnights(after: GameTime(seconds: max(from.seconds, snapshot.capturedAtSeconds)), through: to)
        }
    }

    /// The midnights after `from` up to and including `to`: the days the
    /// game settles in that time. `0` or more when `from` is not after
    /// `to`.
    public static func midnights(after from: GameTime, through to: GameTime) -> Int64 {
        GameTime.floorDivide(to.seconds, GameTime.secondsPerDay) - GameTime.floorDivide(from.seconds, GameTime.secondsPerDay)
    }

    private static func combine(
        _ snapshots: [RegionStatisticalSnapshot], activeRegion: RegionID, loansOwed: [RegionID: Money], portals: [BorderPortalSpec],
        days: (RegionStatisticalSnapshot) throws -> Int64
    ) throws -> CompanyLedgerDelta {
        var regions: [RegionID] = []
        for snapshot in snapshots {
            guard snapshot.regionID != activeRegion else { throw Failure.regionIsActive(activeRegion) }
            guard !regions.contains(snapshot.regionID) else { throw Failure.regionTwice(snapshot.regionID) }
            regions.append(snapshot.regionID)
        }
        var settlements: [Settlement] = []
        for region in RegionID.allCases {
            guard let snapshot = snapshots.first(where: { $0.regionID == region }) else { continue }
            settlements.append(try settle(snapshot, days: try days(snapshot), loanOwed: loansOwed[region] ?? .zero, portals: portals))
        }
        guard let delta = CompanyLedgerDelta(settlements: settlements) else { throw Failure.overflow }
        return delta
    }

    // MARK: - The parts of a day

    /// A stretch of the day and the part of the day it is counted in.
    public struct DaySegment: Hashable, Sendable {
        /// Its first second of the day, and the second after its last.
        public let startSecond: Int64
        public let endSecond: Int64
        public let period: ServicePeriod
    }

    /// The day in stretches, from midnight to midnight: the two peaks are
    /// the three hours the game's own demand is highest in (07:00–10:00
    /// and 17:00–20:00, ``StationDemand``'s morning and evening curves),
    /// the late night is 23:00–05:00, and the rest is off-peak.
    public static let daySegments: [DaySegment] = [
        DaySegment(startSecond: 0, endSecond: 5 * GameTime.secondsPerHour, period: .lateNight),
        DaySegment(startSecond: 5 * GameTime.secondsPerHour, endSecond: 7 * GameTime.secondsPerHour, period: .offPeak),
        DaySegment(startSecond: 7 * GameTime.secondsPerHour, endSecond: 10 * GameTime.secondsPerHour, period: .morningPeak),
        DaySegment(startSecond: 10 * GameTime.secondsPerHour, endSecond: 17 * GameTime.secondsPerHour, period: .offPeak),
        DaySegment(startSecond: 17 * GameTime.secondsPerHour, endSecond: 20 * GameTime.secondsPerHour, period: .eveningPeak),
        DaySegment(startSecond: 20 * GameTime.secondsPerHour, endSecond: 23 * GameTime.secondsPerHour, period: .offPeak),
        DaySegment(startSecond: 23 * GameTime.secondsPerHour, endSecond: 24 * GameTime.secondsPerHour, period: .lateNight),
    ]

    /// The part of the day `time` is counted in (also before second 0).
    public static func period(at time: GameTime) -> ServicePeriod {
        let second = time.seconds - GameTime.floorDivide(time.seconds, GameTime.secondsPerDay) * GameTime.secondsPerDay
        return daySegments.first { second < $0.endSecond }?.period ?? .lateNight
    }

    /// A train's place in a day's timetable: when it leaves, on which day,
    /// and which of that day's trains it is, counted from midnight.
    struct Slot: Hashable, Sendable {
        let time: Int64
        let day: Int64
        let indexOfDay: Int64
        let period: ServicePeriod
    }

    /// The trains leaving at `lower ..< upper` (both `0...`
    /// ``maximumSecond``) when each stretch of the day starts a train at
    /// its first second and one every `headway` of its part of the day
    /// after (none for `0`). What it answers for a second does not depend
    /// on where the stretch asked about starts or ends.
    static func slots(from lower: Int64, to upper: Int64, headway: (ServicePeriod) -> Int64) -> [Slot] {
        guard lower < upper else { return [] }
        var slots: [Slot] = []
        for day in (lower / GameTime.secondsPerDay)...((upper - 1) / GameTime.secondsPerDay) {
            let dayStart = day * GameTime.secondsPerDay
            var indexOfDay: Int64 = 0
            for segment in daySegments {
                let gap = headway(segment.period)
                guard gap > 0 else { continue }
                // A headway longer than the stretch is one train at its
                // start, as a step of the stretch's own length is.
                let step = min(gap, segment.endSecond - segment.startSecond)
                let count = (segment.endSecond - segment.startSecond - 1) / step + 1
                let base = dayStart + segment.startSecond
                if upper - 1 >= base {
                    let first = lower > base ? (lower - base + step - 1) / step : 0
                    let last = min(count - 1, (upper - 1 - base) / step)
                    if first <= last {
                        for k in first...last {
                            slots.append(Slot(time: base + k * step, day: day, indexOfDay: indexOfDay + k, period: segment.period))
                        }
                    }
                }
                indexOfDay += count
            }
        }
        return slots
    }

    /// How many trains a day those headways make.
    static func departuresPerDay(headway: (ServicePeriod) -> Int64) -> Int64 {
        var count: Int64 = 0
        for segment in daySegments {
            let gap = headway(segment.period)
            guard gap > 0 else { continue }
            let length = segment.endSecond - segment.startSecond
            count += (length - 1) / min(gap, length) + 1
        }
        return count
    }

    // MARK: - Trains through a portal

    /// A service the region sends through one of its portals: which
    /// line's punctuality it has, what it is called and what it is made
    /// of.
    public struct BoundaryService: Hashable, Sendable {
        /// The portal (``BorderPortalSpec/id``).
        public let portalID: String
        /// The line of the region whose figures say how late it runs
        /// (``RegionStatisticalSnapshot/LineMetrics/lineID``).
        public let lineID: String
        /// The name its train numbers start with (`Nozomi`).
        public let trainName: String
        /// Its service (`nozomi`).
        public let serviceTier: String
        /// Its rolling stock, as the game's train list names it.
        public let rollingStockID: String
        /// Its cars, `1` or more.
        public let carCount: Int
        /// Which way it runs on its line as it leaves the region.
        public let direction: PortalHandover.Direction

        /// The service, or `nil` for an empty name or no cars.
        public init?(
            portalID: String, lineID: String, trainName: String, serviceTier: String, rollingStockID: String, carCount: Int,
            direction: PortalHandover.Direction
        ) {
            guard !portalID.isEmpty, !lineID.isEmpty, !trainName.isEmpty, !serviceTier.isEmpty, !rollingStockID.isEmpty, carCount >= 1
            else { return nil }
            self.portalID = portalID
            self.lineID = lineID
            self.trainName = trainName
            self.serviceTier = serviceTier
            self.rollingStockID = rollingStockID
            self.carCount = carCount
            self.direction = direction
        }
    }

    /// The latest a train is sent through a portal, in seconds: no train
    /// is drawn this late or later, so a stretch of time needs only the
    /// timetable of the half hour before it.
    public static let maximumInjectedDelaySeconds: Int64 = 1_800
    /// The longest stretch of time asked for at once: a week.
    public static let maximumInjectionWindowSeconds: Int64 = 7 * GameTime.secondsPerDay

    /// How late a train of each count of ``RegionStatisticalSnapshot/DelaySpread``
    /// is drawn, in seconds: within a minute, five, fifteen, or more.
    static let delayBuckets: [ClosedRange<Int64>] = [0...59, 60...299, 300...899, 900...(maximumInjectedDelaySeconds - 1)]

    /// The trains the region `snapshot` records sends into `activeRegion`
    /// that cross at `fromSecond ..< toSecond`, in the order they cross
    /// (then by portal and train number).
    ///
    /// Each portal's trains leave by its outbound headways
    /// (``RegionStatisticalSnapshot/PortalFlow/headways``): one at the
    /// start of each stretch of the day (``daySegments``) and one every
    /// headway after. A portal's `services` take its trains in turn, in
    /// the order given (name one twice to give it two trains in three).
    /// A train is numbered by its place in the day, odd when it runs down
    /// and even when up, as Japan's timetables number them. It crosses as
    /// late as its line's figures for that part of the day say, drawn from
    /// `seed` (``SeedDraw``, decision 69) by its portal, day and place in
    /// the day, so the same train is as late whichever stretch of time is
    /// asked for: two stretches end to end give what the whole gives. Its
    /// passengers are the portal's outbound passengers a day shared
    /// equally among the day's trains.
    ///
    /// A service through a portal to some other region is passed over; one
    /// through a portal that is not the region's is refused.
    public static func injections(
        from snapshot: RegionStatisticalSnapshot, into activeRegion: RegionID, services: [BoundaryService],
        fromSecond: Int64, toSecond: Int64, seed: UInt32, portals: [BorderPortalSpec] = BorderPortalCatalog.all
    ) throws -> [PortalHandover] {
        guard snapshot.regionID != activeRegion else { throw Failure.regionIsActive(activeRegion) }
        guard fromSecond >= 0, toSecond <= maximumSecond else { throw Failure.timeOutOfRange }
        guard fromSecond <= toSecond else { throw Failure.windowOutOfOrder }
        guard toSecond - fromSecond <= maximumInjectionWindowSeconds else { throw Failure.windowTooLong }
        try validate(snapshot, portals: portals)
        let draw = SeedDraw(seed: seed)
        var portalIDs: [String] = []
        for service in services where !portalIDs.contains(service.portalID) {
            portalIDs.append(service.portalID)
        }
        var handovers: [PortalHandover] = []
        for portalID in portalIDs {
            guard let portal = BorderPortalCatalog.portal(id: portalID, in: portals) else { throw Failure.unknownPortal(portalID) }
            guard let far = portal.region(across: snapshot.regionID) else { throw Failure.portalNotOfRegion(portalID) }
            guard far == activeRegion, let flow = snapshot.portalFlows.first(where: { $0.portalID == portalID }) else { continue }
            let pattern = services.filter { $0.portalID == portalID }
            let headway: (ServicePeriod) -> Int64 = { period in
                flow.headways.first(where: { $0.period == period })?.outboundHeadwaySeconds ?? 0
            }
            let perDay = departuresPerDay(headway: headway)
            guard perDay > 0 else { continue }
            let aboard = PortalHandover.AboardPassengers(total: flow.outboundPassengers / perDay, byHub: []) ?? .empty
            // A train due before the stretch may still cross in it, late.
            let lower = max(0, fromSecond - (maximumInjectedDelaySeconds - 1))
            for slot in slots(from: lower, to: toSecond, headway: headway) {
                let service = pattern[Int(slot.indexOfDay % Int64(pattern.count))]
                let metrics = snapshot.lineMetrics.first(where: { $0.lineID == service.lineID })?
                    .periods.first(where: { $0.period == slot.period })
                let delay = delaySeconds(metrics, draw: draw, key: "portal-injection|\(portalID)|\(slot.day)|\(slot.indexOfDay)")
                let crossing = slot.time + delay
                guard crossing >= fromSecond, crossing < toSecond else { continue }
                let number = 2 * slot.indexOfDay + (service.direction == .down ? 1 : 2)
                guard let handover = PortalHandover(
                    portalID: portalID, fromRegion: snapshot.regionID, toRegion: activeRegion, direction: service.direction,
                    trainNumber: "\(service.trainName) \(number)", serviceTier: service.serviceTier,
                    rollingStockID: service.rollingStockID, carCount: service.carCount, crossingTimeSeconds: crossing,
                    delaySeconds: delay, aboardPassengers: aboard
                ) else { continue }
                handovers.append(handover)
            }
        }
        handovers.sort { first, second in
            if first.crossingTimeSeconds != second.crossingTimeSeconds { return first.crossingTimeSeconds < second.crossingTimeSeconds }
            if first.portalID != second.portalID { return first.portalID < second.portalID }
            return first.trainNumber < second.trainNumber
        }
        return handovers
    }

    /// How late one train crosses, `0..<` ``maximumInjectedDelaySeconds``:
    /// drawn from its line's count of trains by lateness when there is
    /// one (a train of each count anywhere in that count's range,
    /// ``delayBuckets``); otherwise on time as often as the line's on-time
    /// share says, and as late as its average when not. On time for a line
    /// with no figures for that part of the day.
    static func delaySeconds(_ metrics: RegionStatisticalSnapshot.PeriodMetrics?, draw: SeedDraw, key: String) -> Int64 {
        guard let metrics else { return 0 }
        let counts = [
            metrics.delays.withinOneMinute, metrics.delays.withinFiveMinutes, metrics.delays.withinFifteenMinutes,
            metrics.delays.overFifteenMinutes,
        ]
        var total: Int64? = 0
        for count in counts {
            total = total.flatMap { checkedSum($0, count) }
        }
        if let total, total > 0 {
            var pick = draw.roll(key + "|count", in: 0...(total - 1))
            for (index, count) in counts.enumerated() {
                if pick < count { return draw.roll(key + "|seconds", in: delayBuckets[index]) }
                pick -= count
            }
        }
        if draw.roll(key + "|on-time", in: 0...999) < Int64(metrics.onTimePerMille) { return 0 }
        return min(metrics.averageDelaySeconds, maximumInjectedDelaySeconds - 1)
    }

    // MARK: - Trains on the line when the player comes back

    /// A line's timetable in short: how long a train takes from one end
    /// to the other and how far apart its trains leave in each part of the
    /// day.
    public struct LineHeadwayTable: Hashable, Sendable {
        /// The line (``RegionStatisticalSnapshot/LineMetrics/lineID``).
        public let lineID: String
        /// From one end to the other, stops and all, in seconds: `1...`
        /// ``maximumOneWayRunSeconds``.
        public let oneWayRunSeconds: Int64
        /// Seconds between its trains in each part of the day; none in a
        /// part left out or `0`.
        public let headwaySeconds: [ServicePeriod: Int64]

        /// The table, or `nil` for an empty name, a run outside `1...`
        /// ``maximumOneWayRunSeconds``, or a headway below zero or closer
        /// than ``minimumHeadwaySeconds``.
        public init?(lineID: String, oneWayRunSeconds: Int64, headwaySeconds: [ServicePeriod: Int64]) {
            guard !lineID.isEmpty, (1...MultiRegionLedgerEngine.maximumOneWayRunSeconds).contains(oneWayRunSeconds),
                  headwaySeconds.values.allSatisfy({ $0 >= 0 && !MultiRegionLedgerEngine.isTooShort($0) })
            else { return nil }
            self.lineID = lineID
            self.oneWayRunSeconds = oneWayRunSeconds
            self.headwaySeconds = headwaySeconds
        }

        /// The table of `line` as its region's record has it.
        public init?(line: RegionStatisticalSnapshot.LineMetrics, oneWayRunSeconds: Int64) {
            var headways: [ServicePeriod: Int64] = [:]
            for period in line.periods {
                headways[period.period] = period.headwaySeconds
            }
            self.init(lineID: line.lineID, oneWayRunSeconds: oneWayRunSeconds, headwaySeconds: headways)
        }
    }

    /// The longest a train may take from one end of its line to the
    /// other: a day.
    public static let maximumOneWayRunSeconds: Int64 = GameTime.secondsPerDay

    /// A train put on its line when the player comes back to its region.
    public struct MaterializedTrain: Hashable, Sendable {
        public let lineID: String
        /// Down trains left the line's origin, up trains its far end.
        public let direction: PortalHandover.Direction
        /// When it left its end of the line, in game seconds, `0` or
        /// later.
        public let departedAtSeconds: Int64
        /// How far along its run it is, per-mille: `0...1000`, `0` as it
        /// leaves.
        public let progressPerMille: Int

        /// The train, or `nil` for an empty line name, a time before
        /// second 0 or a progress outside `0...1000`.
        public init?(lineID: String, direction: PortalHandover.Direction, departedAtSeconds: Int64, progressPerMille: Int) {
            guard !lineID.isEmpty, departedAtSeconds >= 0, (0...1000).contains(progressPerMille) else { return nil }
            self.lineID = lineID
            self.direction = direction
            self.departedAtSeconds = departedAtSeconds
            self.progressPerMille = progressPerMille
        }
    }

    /// The trains of the region `snapshot` records that are on their lines
    /// at `now`, worked out from the timetable alone: every train that
    /// left an end of its line (one at the start of each stretch of the
    /// day, ``daySegments``, and one every headway after, both ways at
    /// once) and has not yet reached the other, with how far it has come.
    /// Nothing is run forward to find them, so the answer for a moment is
    /// the same however long the player was away.
    ///
    /// In the order of the record's lines, down trains before up, the one
    /// that left first (and is furthest along) first. A line with no table
    /// is left empty; a table for a line the record does not have is
    /// refused.
    public static func materialize(
        _ snapshot: RegionStatisticalSnapshot, at now: GameTime, tables: [LineHeadwayTable],
        portals: [BorderPortalSpec] = BorderPortalCatalog.all
    ) throws -> [MaterializedTrain] {
        guard (0...maximumSecond).contains(now.seconds) else { throw Failure.timeOutOfRange }
        guard snapshot.capturedAtSeconds <= now.seconds else { throw Failure.snapshotFromTheFuture(snapshot.regionID) }
        try validate(snapshot, portals: portals)
        for (index, table) in tables.enumerated() {
            guard !tables[..<index].contains(where: { $0.lineID == table.lineID }) else { throw Failure.lineTwice(table.lineID) }
            guard snapshot.lineMetrics.contains(where: { $0.lineID == table.lineID }) else { throw Failure.unknownLine(table.lineID) }
        }
        var trains: [MaterializedTrain] = []
        for line in snapshot.lineMetrics {
            guard let table = tables.first(where: { $0.lineID == line.lineID }) else { continue }
            let run = table.oneWayRunSeconds
            // Left at most a run ago, the one arriving this second not
            // counted.
            let departures = slots(from: max(0, now.seconds - run + 1), to: now.seconds + 1) { table.headwaySeconds[$0] ?? 0 }
            for direction in [PortalHandover.Direction.down, .up] {
                for slot in departures {
                    guard let train = MaterializedTrain(
                        lineID: line.lineID, direction: direction, departedAtSeconds: slot.time,
                        progressPerMille: Int((now.seconds - slot.time) * 1000 / run)
                    ) else { continue }
                    trains.append(train)
                }
            }
        }
        return trains
    }
}

// MARK: - Whole-number sums that say when they do not fit

private func checkedSum(_ a: Int64, _ b: Int64) -> Int64? {
    let (value, overflow) = a.addingReportingOverflow(b)
    return overflow ? nil : value
}

private func checkedDifference(_ a: Int64, _ b: Int64) -> Int64? {
    let (value, overflow) = a.subtractingReportingOverflow(b)
    return overflow ? nil : value
}

private func checkedProduct(_ a: Int64, _ b: Int64) -> Int64? {
    let (value, overflow) = a.multipliedReportingOverflow(by: b)
    return overflow ? nil : value
}

// MARK: - Coding

extension MultiRegionLedgerEngine.Settlement: Codable {
    private enum CodingKeys: String, CodingKey {
        case regionID, days, revenue, operatingCost, loanInterest, cityGrowth, netCashFlow
    }

    /// Decodes a settlement, refusing one out of shape or whose net is
    /// not its takings less its costs and interest.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let net = try container.decodeIfPresent(Money.self, forKey: .netCashFlow)
        guard let settlement = Self(
            regionID: try container.decode(RegionID.self, forKey: .regionID),
            days: try container.decode(Int64.self, forKey: .days),
            revenue: try container.decode(Money.self, forKey: .revenue),
            operatingCost: try container.decode(Money.self, forKey: .operatingCost),
            loanInterest: try container.decodeIfPresent(Money.self, forKey: .loanInterest) ?? .zero,
            cityGrowth: try container.decodeIfPresent(Int64.self, forKey: .cityGrowth) ?? 0
        ), net == nil || net == settlement.netCashFlow else {
            throw DecodingError.dataCorruptedError(
                forKey: .days, in: container,
                debugDescription: "A settlement has days and amounts of 0 or more, and its net is its takings less its costs and interest."
            )
        }
        self = settlement
    }
}

extension MultiRegionLedgerEngine.CompanyLedgerDelta: Codable {
    private enum CodingKeys: String, CodingKey {
        case settlements, revenue, operatingCost, loanInterest, netCashFlow
    }

    /// Decodes an addition to the ledger from its settlements, refusing
    /// one whose sums are not theirs.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let delta = Self(settlements: try container.decode([MultiRegionLedgerEngine.Settlement].self, forKey: .settlements)),
              try container.decodeIfPresent(Money.self, forKey: .revenue) ?? delta.revenue == delta.revenue,
              try container.decodeIfPresent(Money.self, forKey: .operatingCost) ?? delta.operatingCost == delta.operatingCost,
              try container.decodeIfPresent(Money.self, forKey: .loanInterest) ?? delta.loanInterest == delta.loanInterest,
              try container.decodeIfPresent(Money.self, forKey: .netCashFlow) ?? delta.netCashFlow == delta.netCashFlow
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .settlements, in: container,
                debugDescription: "An addition to the ledger has each region once, in the regions' order, and sums that are its settlements'."
            )
        }
        self = delta
    }
}

extension MultiRegionLedgerEngine.MaterializedTrain: Codable {
    private enum CodingKeys: String, CodingKey {
        case lineID, direction, departedAtSeconds, progressPerMille
    }

    /// Decodes a train on its line, refusing one out of shape.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let train = Self(
            lineID: try container.decode(String.self, forKey: .lineID),
            direction: try container.decode(PortalHandover.Direction.self, forKey: .direction),
            departedAtSeconds: try container.decode(Int64.self, forKey: .departedAtSeconds),
            progressPerMille: try container.decode(Int.self, forKey: .progressPerMille)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .progressPerMille, in: container,
                debugDescription: "A train on its line names the line, left at second 0 or later and is 0 to 1000 per mille along."
            )
        }
        self = train
    }
}
