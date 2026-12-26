// The government's contracts (decision 1802): longer errands than the
// city's requests (decision 183), on the same footing. A deadline, a clear
// reward and no fine; drawn on the first of the month from the world's seed
// and the month; paid on the first of the next as a `monthlySubsidy` row,
// taxable. They share nothing with the city's trust.
//
// - A rural branch (``GovernmentContractKind/ruralBranch``): keep a losing
//   line through thinly peopled places running, and half of each day's loss
//   is made good.
// - An airport link (``GovernmentContractKind/airportLink``): run trains
//   from an airport often enough, straight to where many people live.
// - Low emission (``GovernmentContractKind/lowEmission``): run a line that
//   had diesel trains without them, and part of what the new ones cost is
//   paid.

/// What the government contracts for.
public enum GovernmentContractKind: String, CaseIterable, Codable, Sendable {
    case ruralBranch
    case airportLink
    case lowEmission
}

/// The contracts' rules (decision 1802). Money is before the region's
/// multiplier.
public enum GovernmentContracts {
    /// The contracts the company may hold at once.
    public static let capacity = 2
    public static let keptResults = 20
    /// The days after a contract failed before its like is offered again: a
    /// rural branch's for the same line, low emission's for any.
    public static let cooldownDays: Int64 = 30

    // The rural branch.
    /// A stop is thinly peopled with fewer residents and jobs than this
    /// within 800 m, as a settlement the city asks a station for.
    public static let ruralPeople = CityRequests.settlementPeople
    /// The days the line's own profit is looked at.
    public static let ruralLossDays: Int64 = 7
    /// The runs a day, one way each: about eight each way.
    public static let ruralRuns: Int64 = 16
    /// The days in a row short of runs that end it.
    public static let ruralShortDays: Int64 = 3
    /// The percent of a day's loss paid.
    public static let ruralLossPercent: Int64 = 50
    public static let ruralDailyLimit: Money = 5_000_000
    public static let ruralLimit: Money = 900_000_000

    // The airport link.
    /// The passenger trains a day from one station in walking reach.
    public static let linkDepartures: Int64 = 36
    /// The residents within 800 m of a station it must run straight to.
    public static let linkResidents: Int64 = 20_000
    public static let linkBase: Money = 300_000_000
    /// What each air passenger of a year adds: NT$0.2.
    public static let linkCentsPerPassenger: Int64 = 20
    public static let linkLimit: Money = 1_500_000_000

    // Low emission.
    /// The trains a line must have to be asked.
    public static let lowEmissionTrains = 2
    /// The percent of the new trains' price paid.
    public static let lowEmissionPercent: Int64 = 30
    public static let lowEmissionFloor: Money = 100_000_000
    public static let lowEmissionLimit: Money = 1_500_000_000

    /// The days a contract of `kind` allows, from the day after it is taken.
    public static func days(of kind: GovernmentContractKind) -> Int64 {
        switch kind {
        case .ruralBranch: 180
        case .airportLink: 150
        case .lowEmission: 120
        }
    }

    /// The days in a row that meet a contract of `kind`; `nil` for the rural
    /// branch, which runs to its last day.
    public static func daysInARow(of kind: GovernmentContractKind) -> Int64? {
        switch kind {
        case .ruralBranch: nil
        case .airportLink: 7
        case .lowEmission: 30
        }
    }

    /// What a link to an airport of `yearlyPassengers` pays.
    public static func linkReward(yearlyPassengers: Int64, regionMultiplier: Int64) -> Money {
        // Beyond the limit the rest is not needed, so nothing overflows.
        let passengers = min(yearlyPassengers, linkLimit.amount)
        let reward = min(linkBase.amount + passengers * linkCentsPerPassenger, linkLimit.amount)
        return Money(GameWorld.wholeDollars(reward).amount * regionMultiplier)
    }

    /// What a day's `loss` earns a rural branch that has earned `earned`.
    public static func ruralSubsidy(loss: Money, earned: Money, regionMultiplier: Int64) -> Money {
        guard loss > .zero else { return .zero }
        let half = GameWorld.roundedDollars(loss.amount * ruralLossPercent, over: 100 * 100)
        return max(.zero, min(half, Money(ruralDailyLimit.amount * regionMultiplier), Money(ruralLimit.amount * regionMultiplier) - earned))
    }

    /// What new trains that cost `purchases` earn.
    public static func lowEmissionReward(purchases: Money, regionMultiplier: Int64) -> Money {
        let share = GameWorld.roundedDollars(purchases.amount * lowEmissionPercent, over: 100 * 100)
        return Money(min(max(share, lowEmissionFloor), lowEmissionLimit).amount * regionMultiplier)
    }
}

/// One contract: offered, in hand, or done.
public struct GovernmentContract: Hashable, Sendable {
    public let id: Int
    public let kind: GovernmentContractKind
    /// The line, for a rural branch and low emission.
    public let line: LineID?
    /// The airport's number, for a link.
    public let airport: Int?
    /// The most it pays.
    public let reward: Money
    public let offeredDay: Int64
    /// When it was taken, or `nil` for an offer.
    public internal(set) var acceptedAt: GameTime?
    /// The days run as asked: in all for a rural branch, in a row for the
    /// others.
    public internal(set) var progress: Int64 = 0
    /// The days in a row a rural branch has been short of runs.
    public internal(set) var shortDays: Int64 = 0
    /// What it has earned so far, paid or owed.
    public internal(set) var earned: Money = .zero
    /// The runs begun today on a rural branch.
    public internal(set) var runsToday: Int64 = 0
    /// Whether a diesel train, and whether another, left a stop today on a
    /// low-emission line.
    var dieselToday = false
    var otherToday = false

    init(id: Int, kind: GovernmentContractKind, line: LineID? = nil, airport: Int? = nil, reward: Money, offeredDay: Int64) {
        self.id = id
        self.kind = kind
        self.line = line
        self.airport = airport
        self.reward = reward
        self.offeredDay = offeredDay
    }

    /// The day it was taken.
    public var acceptedDay: Int64? {
        acceptedAt.map { CompanyAccounts.floorDivide($0.seconds, GameTime.secondsPerDay) }
    }

    /// The last day it is judged on, once taken: it runs from the day after.
    public var deadline: Int64? {
        acceptedDay.map { $0 + GovernmentContracts.days(of: kind) }
    }

    mutating func clearDay() {
        runsToday = 0
        dieselToday = false
        otherToday = false
    }
}

/// How a contract ended.
public struct GovernmentContractResult: Hashable, Codable, Sendable {
    public let contract: GovernmentContract
    public let succeeded: Bool
    /// The day it was met or lapsed, or was given up.
    public let day: Int64
}

extension EconomyDepth {
    mutating func record(_ contract: GovernmentContract, succeeded: Bool, day: Int64) {
        results.append(GovernmentContractResult(contract: contract, succeeded: succeeded, day: day))
        if results.count > GovernmentContracts.keptResults { results.removeFirst(results.count - GovernmentContracts.keptResults) }
    }
}

extension Train {
    /// Whether it burns diesel (decision 1802): by its type, or for a train
    /// without one by how it runs. Steam is neither diesel nor clean: see
    /// ``burnsFuel``.
    public var isDiesel: Bool {
        if let type {
            return [.r100ChuKuang, .r200ChuKuang, .blueTrain, .alishan, .dr3100, .dr1000].contains(type)
        }
        return [.dieselExpress, .dieselRailcar, .forestRailway, .r100ChuKuang, .r200ChuKuang].contains(performance)
    }

    /// Whether it burns any fuel on board, diesel or coal: what a
    /// low-emission line runs without.
    public var burnsFuel: Bool {
        if isDiesel { return true }
        if let type { return type == .steam || type == .midsummerFormosa }
        return performance == .steam || performance == .midsummerFormosa
    }
}

extension GameWorld {
    // MARK: - Commands

    /// Takes on the government's contract `id` on offer: it runs from
    /// tomorrow.
    ///
    /// - Throws: ``GameError/cityRequestsNotEnabled`` while the deeper
    ///   economy is off, ``GameError/unknownCityRequest(_:)`` for no such
    ///   offer, or ``GameError/cityRequestLimitReached(limit:)``.
    public mutating func acceptGovernmentContract(_ id: Int) throws(GameError) {
        guard var depth = economyDepthState else { throw .cityRequestsNotEnabled }
        guard var contract = depth.offer, contract.id == id else { throw .unknownCityRequest(id) }
        guard depth.active.count < GovernmentContracts.capacity else { throw .cityRequestLimitReached(limit: GovernmentContracts.capacity) }
        contract.acceptedAt = clock.now
        depth.offer = nil
        depth.active.append(contract)
        depth.active.sort { $0.id < $1.id }
        economyDepthState = depth
    }

    /// Turns down contract `id` on offer, which goes; or gives up contract
    /// `id` in hand, which fails now. Nothing is fined, and what a rural
    /// branch has earned stays owed.
    ///
    /// - Throws: ``GameError/cityRequestsNotEnabled`` or
    ///   ``GameError/unknownCityRequest(_:)``.
    public mutating func declineGovernmentContract(_ id: Int) throws(GameError) {
        guard var depth = economyDepthState else { throw .cityRequestsNotEnabled }
        if depth.offer?.id == id {
            depth.offer = nil
        } else if let index = depth.active.firstIndex(where: { $0.id == id }) {
            let contract = depth.active.remove(at: index)
            depth.record(contract, succeeded: false, day: dayIndex(of: clock.now))
        } else {
            throw .unknownCityRequest(id)
        }
        economyDepthState = depth
    }

    // MARK: - Counting

    /// Passenger train `train` of `line` leaves stop `stop` of its timetable
    /// for its next: counted for the airport it leaves from and for the
    /// contracts in hand about its line.
    mutating func countContractDeparture(of train: Train, from stop: Int, on line: ServiceLine) {
        guard let box = worldExtrasBox, let current = box.economyDepth else { return }
        let station = train.timetable[stop].station
        let atAirport = isInReachOfAnAirport(station)
        let matchesLine = current.active.contains { $0.line == line.id && $0.kind != .airportLink }
        guard atAirport || matchesLine else { return }
        var depth = current
        if atAirport {
            depth.airportDepartures[station] = min(depth.airportDepartures[station, default: 0] + 1, Self.maximumHourly)
        }
        for index in depth.active.indices where depth.active[index].line == line.id {
            switch depth.active[index].kind {
            case .ruralBranch:
                // A run is one way: a round trip begins another at its far end.
                let turnsHere = !line.isRing && !line.hasRuns && train.timetable.count > 2 && stop == (train.timetable.count - 1) / 2
                if stop == 0 || turnsHere {
                    depth.active[index].runsToday = min(depth.active[index].runsToday + 1, Self.maximumHourly)
                }
            case .lowEmission:
                if train.burnsFuel {
                    depth.active[index].dieselToday = true
                } else {
                    depth.active[index].otherToday = true
                }
            case .airportLink:
                break
            }
        }
        worldExtrasBox = WorldExtrasBox.make(economyDepth: depth, ruleModifiers: box.ruleModifiers, underground: underground)
    }

    private func isInReach(_ station: StationID, of airport: Airport) -> Bool {
        guard let point = self.station(id: station)?.point else { return false }
        let dx = point.x - airport.point.x, dy = point.y - airport.point.y
        return dx * dx + dy * dy <= Land.catchmentRadius * Land.catchmentRadius
    }

    private func isInReachOfAnAirport(_ station: StationID) -> Bool {
        airports.contains { isInReach(station, of: $0) }
    }

    /// Station `id` has been removed.
    mutating func forgetAirportDepartures(at id: StationID) {
        guard worldExtrasBox?.economyDepth?.airportDepartures[id] != nil else { return }
        economyDepthState?.airportDepartures[id] = nil
    }

    // MARK: - Midnight

    /// Judges the contracts in hand at the end of day `day`, and notes which
    /// airports are served.
    mutating func judgeContracts(endingWith day: Int64) {
        guard var depth = economyDepthState else { return }
        var kept: [GovernmentContract] = []
        for var contract in depth.active {
            // It runs from the day after it was taken.
            guard let accepted = contract.acceptedDay, accepted < day else {
                if contract.acceptedDay == day { contract.clearDay() }
                kept.append(contract)
                continue
            }
            let outcome = judge(&contract, onDay: day, depth: &depth)
            contract.clearDay()
            if let outcome {
                depth.record(contract, succeeded: outcome, day: day)
            } else {
                kept.append(contract)
            }
        }
        depth.active = kept
        for airport in airports where depth.airportDepartures.contains(where: {
            $0.value >= GovernmentContracts.linkDepartures && isInReach($0.key, of: airport)
        }) {
            depth.servedAirports.insert(airport.id)
        }
        depth.airportDepartures = [:]
        economyDepthState = depth
    }

    /// Whether `contract` was met or failed on day `day`, or `nil` while it
    /// goes on; what it earned is owed.
    private func judge(_ contract: inout GovernmentContract, onDay day: Int64, depth: inout EconomyDepth) -> Bool? {
        func earn(_ amount: Money) {
            contract.earned = contract.earned + amount
            depth.owed = Self.accrued(depth.owed, amount)
        }
        let isLast = day >= contract.deadline ?? day
        switch contract.kind {
        case .ruralBranch:
            guard let id = contract.line, let line = line(id: id), !line.isFreight else { return false }
            if contract.runsToday >= GovernmentContracts.ruralRuns {
                contract.shortDays = 0
                contract.progress += 1
                let profit = lineDays(id).first { $0.day == day }?.tally.profit ?? .zero
                earn(GovernmentContracts.ruralSubsidy(loss: .zero - profit, earned: contract.earned, regionMultiplier: depth.regionMultiplier))
            } else {
                contract.shortDays += 1
                if contract.shortDays >= GovernmentContracts.ruralShortDays { return false }
            }
            return isLast ? true : nil
        case .airportLink:
            guard let airport = airports.first(where: { $0.id == contract.airport }) else { return false }
            let linked = depth.airportDepartures.contains { station, trains in
                trains >= GovernmentContracts.linkDepartures && isInReach(station, of: airport) && runsStraightToManyPeople(from: station)
            }
            contract.progress = linked ? contract.progress + 1 : 0
        case .lowEmission:
            guard let id = contract.line, let line = line(id: id), !line.isFreight else { return false }
            contract.progress = contract.otherToday && !contract.dieselToday ? contract.progress + 1 : 0
        }
        if let needed = GovernmentContracts.daysInARow(of: contract.kind), contract.progress >= needed {
            earn(contract.kind == .airportLink ? contract.reward : GovernmentContracts.lowEmissionReward(
                purchases: cleanTrainsBought(for: contract), regionMultiplier: depth.regionMultiplier
            ))
            return true
        }
        return isLast ? false : nil
    }

    /// Whether a passenger service with trains calls at station `id` and at
    /// another with ``GovernmentContracts/linkResidents`` residents near it.
    private func runsStraightToManyPeople(from id: StationID) -> Bool {
        lines.contains { line in
            guard !line.isFreight, line.stops.contains(id) else { return false }
            return (0..<line.serviceCount).contains { service in
                guard !line.trains(ofService: service).isEmpty else { return false }
                let calls = line.calls(ofService: service).map { line.stops[$0] }
                return calls.contains(id) && calls.contains {
                    $0 != id && (landCatchment(of: $0)?.residents ?? 0) >= GovernmentContracts.linkResidents
                }
            }
        }
    }

    /// What the trains now on `contract`'s line that burn no fuel cost, of
    /// those bought since it was taken.
    private func cleanTrainsBought(for contract: GovernmentContract) -> Money {
        guard let id = contract.line, let line = line(id: id), let since = contract.acceptedAt else { return .zero }
        let clean = Set(line.assignedTrains.filter { train(id: $0)?.burnsFuel == false }.map(\.rawValue))
        return accounts.assets.reduce(.zero) { total, record in
            guard record.kind == .train || record.kind == .cars, clean.contains(record.owner), record.acquired >= since else { return total }
            return total + record.cost
        }
    }

    // MARK: - Drawing

    /// Draws month `month`'s contract on day `day`, replacing one left: the
    /// kinds in an order hashed from the seed and the month, the first whose
    /// conditions hold.
    mutating func drawContract(month: Int64, day: Int64) {
        guard var depth = economyDepthState else { return }
        let draw = SeedDraw(seed: depth.seed)
        let kinds = GovernmentContractKind.allCases.enumerated().sorted {
            let a = draw.hash("contracts.\(month).order.\($0.element.rawValue)"), b = draw.hash("contracts.\(month).order.\($1.element.rawValue)")
            return (a, $0.offset) < (b, $1.offset)
        }.map(\.element)
        depth.offer = nil
        for kind in kinds {
            guard let offer = makeContract(kind, month: month, day: day, draw: draw, depth: depth) else { continue }
            depth.offer = offer
            depth.nextID += 1
            if let airport = offer.airport { depth.offeredAirports.insert(airport) }
            break
        }
        economyDepthState = depth
    }

    private func makeContract(_ kind: GovernmentContractKind, month: Int64, day: Int64, draw: SeedDraw, depth: EconomyDepth) -> GovernmentContract? {
        func pick<Subject>(_ candidates: [Subject]) -> Subject? {
            guard !candidates.isEmpty else { return nil }
            return candidates[Int(draw.roll("contracts.\(month).\(kind.rawValue)", in: 0...Int64(candidates.count - 1)))]
        }
        let resting = depth.results.filter {
            $0.contract.kind == kind && !$0.succeeded && day - $0.day < GovernmentContracts.cooldownDays
        }.map(\.contract)
        let taken = depth.active.filter { $0.kind == kind }
        func money(_ limit: Money) -> Money { Money(limit.amount * depth.regionMultiplier) }
        switch kind {
        case .ruralBranch:
            let busy = Set((resting + taken).compactMap(\.line))
            guard let line = pick(lines.filter { !busy.contains($0.id) && isLosingRuralBranch($0, before: day) }) else { return nil }
            return GovernmentContract(id: depth.nextID, kind: kind, line: line.id, reward: money(GovernmentContracts.ruralLimit), offeredDay: day)
        case .airportLink:
            // Which airports are served is known once a whole day was counted.
            guard day >= depth.startedDay + 2 else { return nil }
            let known = depth.offeredAirports.union(depth.servedAirports)
            guard let airport = pick(airports.filter { !known.contains($0.id) }) else { return nil }
            let reward = GovernmentContracts.linkReward(yearlyPassengers: airport.yearlyAirPassengers, regionMultiplier: depth.regionMultiplier)
            return GovernmentContract(id: depth.nextID, kind: kind, airport: airport.id, reward: reward, offeredDay: day)
        case .lowEmission:
            guard resting.isEmpty else { return nil }
            let busy = Set(taken.compactMap(\.line))
            guard let line = pick(lines.filter { !busy.contains($0.id) && mayGiveUpDiesel($0) }) else { return nil }
            return GovernmentContract(id: depth.nextID, kind: kind, line: line.id, reward: money(GovernmentContracts.lowEmissionLimit), offeredDay: day)
        }
    }

    /// Whether `line` is a passenger line with trains, half its stations or
    /// more thinly peopled, that lost money over the week before day `day`.
    private func isLosingRuralBranch(_ line: ServiceLine, before day: Int64) -> Bool {
        guard !line.isFreight, !line.assignedTrains.isEmpty else { return false }
        let week = lineDays(line.id).filter { ((day - GovernmentContracts.ruralLossDays)..<day).contains($0.day) }
        guard week.count == Int(GovernmentContracts.ruralLossDays), week.reduce(Money.zero, { $0 + $1.tally.profit }) < .zero else { return false }
        let stations = Set(line.stops)
        let rural = stations.count { id in
            landCatchment(of: id).map { $0.residents + $0.jobs < GovernmentContracts.ruralPeople } ?? false
        }
        return 2 * rural >= stations.count
    }

    /// Whether `line` could run without diesel trains and has some: one the
    /// company laid itself, off mountain track. A real line bought is left
    /// out, for the game does not know which of them have wires.
    private func mayGiveUpDiesel(_ line: ServiceLine) -> Bool {
        let trains = line.assignedTrains.compactMap(train(id:))
        return !line.isFreight && trains.count >= GovernmentContracts.lowEmissionTrains && trains.contains(where: \.isDiesel)
            && !acquisitions.contains { $0.line == line.id } && !runsOnMountainTrack(line)
    }

    // MARK: - Validation

    func contractsProblem(_ depth: EconomyDepth, today: Int64) -> String? {
        guard depth.active.count <= GovernmentContracts.capacity, depth.results.count <= GovernmentContracts.keptResults else {
            return "The company holds at most two government contracts, and twenty results are kept."
        }
        let ids = (depth.offer.map { [$0.id] } ?? []) + depth.active.map(\.id) + depth.results.map(\.contract.id)
        guard Set(ids).count == ids.count, ids.allSatisfy({ (1..<max(1, depth.nextID)).contains($0) }),
              zip(depth.active, depth.active.dropFirst()).allSatisfy({ $0.id < $1.id })
        else { return "Government contracts are numbered once each, below the next ID." }
        guard depth.offer?.acceptedAt == nil, (depth.active + depth.results.map(\.contract)).allSatisfy({ $0.acceptedAt != nil }) else {
            return "A contract on offer is not taken yet, and one in hand or done was."
        }
        for contract in (depth.offer.map { [$0] } ?? []) + depth.active + depth.results.map(\.contract) {
            let subject = switch contract.kind {
            case .ruralBranch, .lowEmission: contract.line != nil && contract.airport == nil
            case .airportLink: contract.line == nil && contract.airport != nil
            }
            guard subject else { return "A government contract names the line or the airport its kind is about, and nothing else." }
            let limit = switch contract.kind {
            case .ruralBranch: GovernmentContracts.ruralLimit
            case .airportLink: GovernmentContracts.linkLimit
            case .lowEmission: GovernmentContracts.lowEmissionLimit
            }
            guard contract.offeredDay <= today, contract.acceptedAt.map({ $0 <= clock.now }) ?? true,
                  contract.acceptedDay.map({ $0 >= contract.offeredDay }) ?? true,
                  contract.reward > .zero, contract.reward.amount <= limit.amount * depth.regionMultiplier, contract.reward.amount % 100 == 0,
                  (.zero...contract.reward).contains(contract.earned), contract.earned.amount % 100 == 0,
                  (0...GovernmentContracts.days(of: contract.kind)).contains(contract.progress),
                  (0...GovernmentContracts.ruralShortDays).contains(contract.shortDays),
                  (0...Self.maximumHourly).contains(contract.runsToday)
            else { return "A government contract's reward, days or progress are out of range." }
        }
        guard depth.results.allSatisfy({ $0.day <= today }) else { return "A government contract ended by today." }
        return nil
    }
}

extension Airport {
    /// The air passengers of a year: its destinations' together, or a year
    /// of its average day while the map names none.
    var yearlyAirPassengers: Int64 {
        let named = destinations.reduce(Int64(0)) { $0 + min($1.yearlyPassengers, GameWorld.maximumHourly) }
        return named > 0 ? named : min(dailyPassengers, GameWorld.maximumHourly) * 365
    }
}

// MARK: - Codable

extension GovernmentContract: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, kind, line, airport, reward, offeredDay, acceptedAt, progress, shortDays, earned, runsToday, dieselToday, otherToday
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        kind = try container.decode(GovernmentContractKind.self, forKey: .kind)
        line = try container.decodeIfPresent(LineID.self, forKey: .line)
        airport = try container.decodeIfPresent(Int.self, forKey: .airport)
        reward = try container.decode(Money.self, forKey: .reward)
        offeredDay = try container.decode(Int64.self, forKey: .offeredDay)
        acceptedAt = try container.decodeIfPresent(GameTime.self, forKey: .acceptedAt)
        progress = try container.decodeIfPresent(Int64.self, forKey: .progress) ?? 0
        shortDays = try container.decodeIfPresent(Int64.self, forKey: .shortDays) ?? 0
        earned = try container.decodeIfPresent(Money.self, forKey: .earned) ?? .zero
        runsToday = try container.decodeIfPresent(Int64.self, forKey: .runsToday) ?? 0
        dieselToday = try container.decodeIfPresent(Bool.self, forKey: .dieselToday) ?? false
        otherToday = try container.decodeIfPresent(Bool.self, forKey: .otherToday) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(line, forKey: .line)
        try container.encodeIfPresent(airport, forKey: .airport)
        try container.encode(reward, forKey: .reward)
        try container.encode(offeredDay, forKey: .offeredDay)
        try container.encodeIfPresent(acceptedAt, forKey: .acceptedAt)
        if progress != 0 { try container.encode(progress, forKey: .progress) }
        if shortDays != 0 { try container.encode(shortDays, forKey: .shortDays) }
        if earned != .zero { try container.encode(earned, forKey: .earned) }
        if runsToday != 0 { try container.encode(runsToday, forKey: .runsToday) }
        if dieselToday { try container.encode(true, forKey: .dieselToday) }
        if otherToday { try container.encode(true, forKey: .otherToday) }
    }
}
