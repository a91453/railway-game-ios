// Career goal and completion moment (decision 1072): an optional long-term
// ambition chosen at the start of a new game. Unlike a ``Scenario`` (decision
// 86), it has no deadline and cannot be failed: reaching it records the day
// and triggers a one-time celebration and credits moment, after which the
// player keeps playing as usual.

/// A long-term operating ambition a player may choose when starting a new game
/// (decision 1072). No deadline and no failure state.
public enum CareerGoal: Hashable, Sendable {
    /// Total residents on the map's land reach at least `count`
    /// (``GameWorld/totalResidents()``).
    case population(Int64)
    /// The company's net worth reaches at least `amount`
    /// (``GameWorld/balanceSheet()`` `.equity`).
    case equity(Money)
    /// The railway museum has all countable exhibit slots filled
    /// (at least ``Tourism/exhibitsCounted`` train types on show).
    case fullMuseum
    /// At least `minimumLines` operating passenger lines are running and every
    /// operating passenger line made a positive profit on the settled day.
    case allLinesProfitable(minimumLines: Int)
    /// Every acquirable real railway line on the current real-world map has
    /// been acquired (at least one real railway acquired, and zero remaining
    /// acquirable real lines as supplied by the app's real-world catalog).
    case acquireAllRealLines

    /// Default population milestone: 1,000,000 residents.
    public static let defaultPopulationTarget: Int64 = 1_000_000
    /// Default company equity milestone: NT$3,000,000,000 (in cents).
    public static let defaultEquityTarget = Money(300_000_000_000)
    /// Default minimum number of operating passenger lines for ``allLinesProfitable(minimumLines:)``.
    public static let defaultProfitableLineCount = 3
    /// Upper bound on `minimumLines` for ``allLinesProfitable(minimumLines:)``.
    public static let maximumProfitableLineCount = 100

    var isValid: Bool {
        switch self {
        case .population(let count):
            (1...GameWorld.maximumAccrued).contains(count)
        case .equity(let amount):
            (1...GameWorld.maximumAccrued).contains(amount.amount)
        case .fullMuseum:
            true
        case .allLinesProfitable(let minimumLines):
            (1...Self.maximumProfitableLineCount).contains(minimumLines)
        case .acquireAllRealLines:
            true
        }
    }
}

/// The career goal chosen for a game and whether its one-time completion
/// moment has been reached and shown (decision 1072).
public struct CareerGoalState: Hashable, Sendable {
    public let goal: CareerGoal
    /// The game day on which ``goal`` was first reached, or `nil` while still
    /// in progress. Once reached, it stays reached.
    public internal(set) var achievedDay: Int64?
    /// Whether the one-time celebration and credits moment has been dismissed
    /// by the player, so it is not presented again on later sessions.
    public internal(set) var creditsShown: Bool

    public init(goal: CareerGoal, achievedDay: Int64? = nil, creditsShown: Bool = false) {
        self.goal = goal
        self.achievedDay = achievedDay
        self.creditsShown = creditsShown
    }

    public var isAchieved: Bool { achievedDay != nil }
}

extension GameWorld {
    // MARK: - Commands

    /// Sets or clears the game's optional long-term career goal (decision 1072).
    /// Replacing an existing career goal resets its achievement state. Free.
    ///
    /// - Throws: ``GameError/invalidScenario`` if `goal` has an out-of-range
    ///   target.
    public mutating func setCareerGoal(_ goal: CareerGoal?) throws(GameError) {
        guard let goal else {
            careerGoal = nil
            return
        }
        guard goal.isValid else { throw .invalidScenario }
        careerGoal = CareerGoalState(goal: goal)
    }

    /// Marks the achieved career goal's one-time celebration and credits as
    /// shown so it will not pop up again (decision 1072). No-op if no career
    /// goal has been achieved yet.
    public mutating func markCareerGoalCreditsShown() {
        guard var state = careerGoal, state.achievedDay != nil, !state.creditsShown else { return }
        state.creditsShown = true
        careerGoal = state
    }

    /// Judges ``CareerGoal/acquireAllRealLines`` using the number of remaining
    /// acquirable real railway lines on this map from the presentation layer
    /// (decision 1072). GameCore reads no real-world data, so the caller
    /// passes `remainingAcquirableRealLines` (`buyableRealLines.count`).
    /// Once achieved, subsequent calls are no-ops.
    public mutating func judgeCareerGoal(remainingAcquirableRealLines: Int) {
        guard var state = careerGoal, state.achievedDay == nil, state.goal == .acquireAllRealLines else { return }
        guard isCareerGoalMet(state.goal, remainingAcquirableRealLines: remainingAcquirableRealLines) else { return }
        state.achievedDay = dayIndex(of: clock.now)
        careerGoal = state
    }

    // MARK: - Queries

    /// Operating passenger lines and how many of them made a positive profit on
    /// `day` (defaults to the last settled day, `yesterday`). Freight lines are
    /// excluded because they carry no passenger fares in ``LineAccounts``.
    public func profitableOperatingLineSummary(on day: Int64? = nil) -> (profitable: Int, operating: Int) {
        let evaluatedDay = day ?? (dayIndex(of: clock.now) - 1)
        let operatingLines = lines.filter { !$0.isFreight && !$0.assignedTrains.isEmpty }
        guard let book = lineAccounts else { return (0, operatingLines.count) }
        var profitable = 0
        for line in operatingLines {
            if let record = book.records(of: line.id)?.days.first(where: { $0.day == evaluatedDay }),
               record.tally.profit > .zero {
                profitable += 1
            }
        }
        return (profitable, operatingLines.count)
    }

    /// Whether `goal` is met on `day` (or as of now / yesterday when `day` is
    /// `nil`). For ``CareerGoal/acquireAllRealLines``, pass
    /// `remainingAcquirableRealLines` from the presentation layer's real-world
    /// catalog; when `nil`, returns `false`.
    public func isCareerGoalMet(
        _ goal: CareerGoal,
        endingWith day: Int64? = nil,
        remainingAcquirableRealLines: Int? = nil
    ) -> Bool {
        switch goal {
        case .population(let count):
            return totalResidents() >= count
        case .equity(let amount):
            return balanceSheet().equity >= amount
        case .fullMuseum:
            return (railwayMuseum?.exhibits.count ?? 0) >= Tourism.exhibitsCounted
        case .allLinesProfitable(let minimumLines):
            let summary = profitableOperatingLineSummary(on: day)
            return summary.operating >= minimumLines && summary.profitable == summary.operating
        case .acquireAllRealLines:
            guard let remaining = remainingAcquirableRealLines, remaining == 0 else { return false }
            return acquisitions.contains { $0.kind == .railway }
        }
    }

    // MARK: - Judgement

    /// Judges the career goal at the midnight that ended `day` (decision 1072).
    /// Once achieved, it stays achieved and nothing changes.
    mutating func judgeCareerGoal(endingWith day: Int64) {
        guard var state = careerGoal, state.achievedDay == nil else { return }
        guard isCareerGoalMet(state.goal, endingWith: day) else { return }
        state.achievedDay = day
        careerGoal = state
    }

    // MARK: - Validation

    /// Why ``careerGoal`` breaks a decision 1072 rule, or `nil`.
    func careerGoalProblem() -> String? {
        guard let state = careerGoal else { return nil }
        let today = dayIndex(of: clock.now)
        guard state.goal.isValid else {
            return "The career goal's target is out of range."
        }
        if let achievedDay = state.achievedDay {
            guard (0...today).contains(achievedDay) else {
                return "An achieved career goal must record a day on or before today."
            }
        } else if state.creditsShown {
            return "Career goal credits cannot be marked shown before the goal is achieved."
        }
        return nil
    }
}

// MARK: - Codable

extension CareerGoal: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, count, amount, minimumLines
    }

    private enum Kind: String, Codable {
        case population, equity, fullMuseum, allLinesProfitable, acquireAllRealLines
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .population:
            self = .population(try container.decode(Int64.self, forKey: .count))
        case .equity:
            self = .equity(try container.decode(Money.self, forKey: .amount))
        case .fullMuseum:
            self = .fullMuseum
        case .allLinesProfitable:
            self = .allLinesProfitable(minimumLines: try container.decode(Int.self, forKey: .minimumLines))
        case .acquireAllRealLines:
            self = .acquireAllRealLines
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .population(let count):
            try container.encode(Kind.population, forKey: .kind)
            try container.encode(count, forKey: .count)
        case .equity(let amount):
            try container.encode(Kind.equity, forKey: .kind)
            try container.encode(amount, forKey: .amount)
        case .fullMuseum:
            try container.encode(Kind.fullMuseum, forKey: .kind)
        case .allLinesProfitable(let minimumLines):
            try container.encode(Kind.allLinesProfitable, forKey: .kind)
            try container.encode(minimumLines, forKey: .minimumLines)
        case .acquireAllRealLines:
            try container.encode(Kind.acquireAllRealLines, forKey: .kind)
        }
    }
}

extension CareerGoalState: Codable {
    private enum CodingKeys: String, CodingKey {
        case goal, achievedDay, creditsShown
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        goal = try container.decode(CareerGoal.self, forKey: .goal)
        achievedDay = try container.decodeIfPresent(Int64.self, forKey: .achievedDay)
        creditsShown = try container.decodeIfPresent(Bool.self, forKey: .creditsShown) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(goal, forKey: .goal)
        try container.encodeIfPresent(achievedDay, forKey: .achievedDay)
        if creditsShown {
            try container.encode(true, forKey: .creditsShown)
        }
    }
}
