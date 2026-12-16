import GameCore

// Decision 1591: the seasonal specials board. From the game's month and
// the stations the player has opened (read from `GameWorld`, never
// changed) it says which specials are running now, which start next month,
// whether the player's network can run each one or which stations it still
// lacks, how many extra sightseers to expect and how many extra sets to
// add. Whole numbers only: demand is in basis points (10,000 = 1×), and
// every input is clamped so no product can overflow `Int64`.

public enum SeasonalTourismSpecialEngine {
    /// Where a special stands in the month asked about.
    public enum Phase: Int, Comparable, Sendable {
        /// It runs this month.
        case inSeason = 0
        /// It does not run this month but does next month.
        case nextMonth = 1
        /// Neither.
        case offSeason = 2

        public static func < (lhs: Phase, rhs: Phase) -> Bool { lhs.rawValue < rhs.rawValue }

        public var title: GarageTrainStories.Trilingual {
            switch self {
            case .inSeason: GarageTrainStories.Trilingual("In season", "當季進行中", "開催中")
            case .nextMonth: GarageTrainStories.Trilingual("Next month", "下月預告", "来月予告")
            case .offSeason: GarageTrainStories.Trilingual("Off season", "非當季", "シーズン外")
            }
        }

        public func title(in language: DisplayLanguage) -> String { title.text(in: language) }
    }

    /// One special as the board shows it.
    public struct Status: Identifiable, Equatable, Sendable {
        public let spec: SeasonalTourismSpecialSpec
        public let phase: Phase
        /// Its stations the player has opened, in running order.
        public let openedStations: [ExplorationStop]
        /// Its stations the player has not, in running order.
        public let missingStations: [ExplorationStop]
        /// The share of its stations opened, in basis points.
        public let coverageBasisPoints: Int
        /// Whether enough of its stations are open for it to run.
        public let isEligible: Bool
        /// The extra sightseers a day expected in season (or, a month
        /// ahead, when it starts), scaled by the share of stations opened;
        /// 0 off season.
        public let expectedExtraVisitors: Int
        /// The extra sets to add: enough seats for the extra sightseers, at
        /// most the contract's suggested extra runs; 0 when it cannot run
        /// or is off season.
        public let recommendedConsists: Int

        public var id: String { spec.id }

        /// How many more stations it needs before it can run.
        public var stationsStillNeeded: Int {
            max(0, spec.requiredStationCount - openedStations.count)
        }

        /// "Ready to run" or the stations it still needs, for the board.
        public func readinessText(in language: DisplayLanguage) -> String {
            if isEligible {
                return GarageTrainStories.Trilingual("Ready to run", "已滿足行駛條件", "運行条件クリア").text(in: language)
            }
            let separator: String
            switch language {
            case .english: separator = ", "
            case .traditionalChinese: separator = "、"
            case .japanese: separator = "・"
            }
            let names = missingStations.map { $0.name(in: language) }.joined(separator: separator)
            let count = stationsStillNeeded
            return GarageTrainStories.Trilingual(
                "Open \(count) more of: \(names)",
                "尚缺 \(count) 站：\(names)",
                "あと \(count) 駅を開業：\(names)"
            ).text(in: language)
        }

        /// The forecast line: extra sightseers and extra sets.
        public func forecastText(in language: DisplayLanguage) -> String {
            let visitors = expectedExtraVisitors, sets = recommendedConsists
            return GarageTrainStories.Trilingual(
                "+\(visitors) sightseers a day · \(sets) extra trains",
                "每日觀光客 +\(visitors) 人・建議加開 \(sets) 列",
                "観光客 1日 +\(visitors) 人・増発 \(sets) 本"
            ).text(in: language)
        }

        /// "Weekends" for a special that runs only on weekends and
        /// holidays, otherwise "Daily".
        public func daysText(in language: DisplayLanguage) -> String {
            spec.weekendsOnly
                ? GarageTrainStories.Trilingual("Weekends", "週末行駛", "土休日運行").text(in: language)
                : GarageTrainStories.Trilingual("Daily", "每日行駛", "毎日運行").text(in: language)
        }
    }

    // MARK: - Month

    /// `month` brought into 1 to 12 (13 is 1, 0 is 12).
    public static func normalizedMonth(_ month: Int) -> Int {
        ((month - 1) % 12 + 12) % 12 + 1
    }

    /// The month after `month`, 1 to 12.
    public static func month(after month: Int) -> Int {
        normalizedMonth(normalizedMonth(month) + 1)
    }

    /// The game's month now, 1 to 12.
    public static func currentMonth(of world: GameWorld) -> Int {
        world.clock.now.date.month
    }

    /// Where `spec` stands in `month`.
    public static func phase(of spec: SeasonalTourismSpecialSpec, inMonth month: Int) -> Phase {
        let month = normalizedMonth(month)
        if spec.runs(inMonth: month) { return .inSeason }
        if spec.runs(inMonth: Self.month(after: month)) { return .nextMonth }
        return .offSeason
    }

    // MARK: - Stations

    /// The names of `world`'s open passenger stations: not a depot, not
    /// closed.
    public static func openedStationNames(in world: GameWorld) -> [String] {
        world.stations
            .filter { !$0.isDepot && $0.operationMode != .closed }
            .map(\.name)
    }

    /// `names` as the keys stations are matched by
    /// (``RealRailways/stationKey(_:)``: 臺 read as 台, no spaces, lower
    /// case).
    public static func stationKeys<Names: Sequence>(_ names: Names) -> Set<String> where Names.Element == String {
        var keys = Set<String>()
        for name in names {
            let key = RealRailways.stationKey(name)
            if !key.isEmpty { keys.insert(key) }
        }
        return keys
    }

    // MARK: - Arithmetic

    /// The extra sightseers a day: `baseDailyVisitors` × (peak − 1×) ×
    /// coverage, in whole numbers, rounded down. The peak is clamped to 1×
    /// to ``SeasonalTourismSpecialSpec/maximumPeakBasisPoints``, the base to
    /// 0 to 1,000,000 and the coverage to 0 to 10,000, so the largest
    /// product (10^6 × 2×10^4 × 10^4) stays far inside `Int64`.
    public static func expectedExtraVisitors(
        baseDailyVisitors: Int,
        peakDemandBasisPoints: Int,
        coverageBasisPoints: Int
    ) -> Int {
        let scale = Int64(SeasonalTourismSpecialSpec.basisPointScale)
        let base = Int64(min(max(baseDailyVisitors, 0), 1_000_000))
        let peak = Int64(min(max(peakDemandBasisPoints, SeasonalTourismSpecialSpec.basisPointScale),
                             SeasonalTourismSpecialSpec.maximumPeakBasisPoints))
        let coverage = Int64(min(max(coverageBasisPoints, 0), SeasonalTourismSpecialSpec.basisPointScale))
        return Int(base * (peak - scale) * coverage / (scale * scale))
    }

    /// The extra sets for `extraVisitors`: their seats rounded up to whole
    /// sets of `seatsPerConsist`, at most `cap`.
    public static func recommendedConsists(extraVisitors: Int, seatsPerConsist: Int, cap: Int) -> Int {
        guard extraVisitors > 0, seatsPerConsist > 0, cap > 0 else { return 0 }
        let sets = (extraVisitors - 1) / seatsPerConsist + 1
        return min(sets, cap)
    }

    /// The share of `opened` among `total`, in basis points.
    public static func coverageBasisPoints(opened: Int, total: Int) -> Int {
        guard total > 0 else { return 0 }
        let opened = min(max(opened, 0), total)
        return opened * SeasonalTourismSpecialSpec.basisPointScale / total
    }

    // MARK: - Board

    /// `spec` in `month` for a player whose open stations have `stationKeys`
    /// (``stationKeys(_:)``).
    public static func status(
        of spec: SeasonalTourismSpecialSpec,
        inMonth month: Int,
        stationKeys: Set<String>
    ) -> Status {
        let phase = phase(of: spec, inMonth: month)
        var opened: [ExplorationStop] = [], missing: [ExplorationStop] = []
        for stop in spec.stations {
            if stop.matches(normalizedKeys: stationKeys) { opened.append(stop) } else { missing.append(stop) }
        }
        let coverage = coverageBasisPoints(opened: opened.count, total: spec.stations.count)
        let eligible = opened.count >= spec.requiredStationCount
        let visitors = phase == .offSeason ? 0 : expectedExtraVisitors(
            baseDailyVisitors: spec.baseDailyVisitors,
            peakDemandBasisPoints: spec.peakDemandBasisPoints,
            coverageBasisPoints: coverage
        )
        let consists = eligible
            ? recommendedConsists(extraVisitors: visitors, seatsPerConsist: spec.seatsPerConsist, cap: spec.suggestedExtraRuns)
            : 0
        return Status(
            spec: spec, phase: phase, openedStations: opened, missingStations: missing,
            coverageBasisPoints: coverage, isEligible: eligible,
            expectedExtraVisitors: visitors, recommendedConsists: consists
        )
    }

    /// Every contract of `catalog` (of `region`, when given) in `month`, off
    /// season too, in catalog order.
    public static func statuses(
        inMonth month: Int,
        openedStationNames: [String],
        region: SeasonalTourismRegion? = nil,
        catalog: [SeasonalTourismSpecialSpec] = SeasonalTourismSpecialSpec.catalog
    ) -> [Status] {
        let keys = stationKeys(openedStationNames)
        return catalog
            .filter { region == nil || $0.region == region }
            .map { status(of: $0, inMonth: month, stationKeys: keys) }
    }

    /// The board: the specials running in `month` and those starting the
    /// month after, running ones first, then those that can run, then the
    /// catalog's order.
    public static func board(
        inMonth month: Int,
        openedStationNames: [String],
        region: SeasonalTourismRegion? = nil,
        catalog: [SeasonalTourismSpecialSpec] = SeasonalTourismSpecialSpec.catalog
    ) -> [Status] {
        let all = statuses(inMonth: month, openedStationNames: openedStationNames, region: region, catalog: catalog)
        return all.enumerated()
            .filter { $0.element.phase != .offSeason }
            .sorted { lhs, rhs in
                if lhs.element.phase != rhs.element.phase { return lhs.element.phase < rhs.element.phase }
                if lhs.element.isEligible != rhs.element.isEligible { return lhs.element.isEligible }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// The board for `world` now: its month and its open stations.
    public static func board(
        for world: GameWorld,
        region: SeasonalTourismRegion? = nil
    ) -> [Status] {
        board(inMonth: currentMonth(of: world), openedStationNames: openedStationNames(in: world), region: region)
    }
}
