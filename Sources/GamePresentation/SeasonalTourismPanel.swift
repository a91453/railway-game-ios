import GameCore

// Decision 1618: decision 1591's seasonal specials board, as the sights
// panel shows it. The specials of the map's own country come first; those
// of the other country are folded away under them. Everything is read from
// `GameWorld` (its month, its open stations, its map's anchor) and nothing
// is changed: no command, no save. The words are written in three
// languages here (``GarageTrainStories/Trilingual``), as decision 1591's
// contracts are, so the view only lays them out.

/// The board the sights panel shows: decision 1591's specials running this
/// month or starting next month, the map's own country first.
public struct SeasonalTourismBoard: Equatable, Sendable {
    /// The game's month the board is for, 1 to 12.
    public let month: Int
    /// The country of the map being played, `nil` on a blank map or a
    /// map with no specials of its own.
    public let mapRegion: SeasonalTourismRegion?
    /// The specials of ``mapRegion``, in the board's order
    /// (``SeasonalTourismSpecialEngine/board(inMonth:openedStationNames:region:catalog:)``);
    /// every special on the board when ``mapRegion`` is `nil`.
    public let featured: [SeasonalTourismSpecialEngine.Status]
    /// The specials of the other country, in the board's order; empty when
    /// ``mapRegion`` is `nil`.
    public let elsewhere: [SeasonalTourismSpecialEngine.Status]

    /// Decision 2584: how each special can be seen now, by its id; one not
    /// here is shown as not open.
    public let visits: [String: SeasonalTourismVisit]

    /// Every special on the board, the featured ones first.
    public var statuses: [SeasonalTourismSpecialEngine.Status] { featured + elsewhere }

    public init(
        month: Int,
        openedStationNames: [String],
        mapRegion: SeasonalTourismRegion?,
        catalog: [SeasonalTourismSpecialSpec] = SeasonalTourismSpecialSpec.catalog,
        visits: [String: SeasonalTourismVisit] = [:]
    ) {
        let month = SeasonalTourismSpecialEngine.normalizedMonth(month)
        let board = SeasonalTourismSpecialEngine.board(inMonth: month, openedStationNames: openedStationNames, catalog: catalog)
        self.month = month
        self.mapRegion = mapRegion
        self.visits = visits
        if let mapRegion {
            featured = board.filter { $0.spec.region == mapRegion }
            elsewhere = board.filter { $0.spec.region != mapRegion }
        } else {
            featured = board
            elsewhere = []
        }
    }

    /// The board for `world` now: its month, its open stations and its
    /// map's country.
    public init(world: GameWorld, visits: [String: SeasonalTourismVisit] = [:]) {
        self.init(
            month: SeasonalTourismSpecialEngine.currentMonth(of: world),
            openedStationNames: SeasonalTourismSpecialEngine.openedStationNames(in: world),
            mapRegion: Self.mapRegion(of: world),
            visits: visits
        )
    }

    /// The country of `world`'s map, from its anchor
    /// (``RailDiscoveryRegion/detect(for:)``).
    public static func mapRegion(of world: GameWorld) -> SeasonalTourismRegion? {
        mapRegion(of: RailDiscoveryRegion.detect(for: world))
    }

    /// The specials' country of a discovery region: Japan's for both
    /// Japanese maps (Kyushu, and Kansai with Nagoya east of it), its own
    /// for each of the others.
    public static func mapRegion(of region: RailDiscoveryRegion?) -> SeasonalTourismRegion? {
        switch region {
        case .taiwan: .taiwan
        case .kyushu, .kansai: .japan
        case .hongKong: .hongKong
        case .rovaniemi: .rovaniemi
        case nil: nil
        }
    }

    // MARK: - Words

    /// The section's title.
    public func headerText(in language: DisplayLanguage) -> String {
        GarageTrainStories.Trilingual("Seasonal specials", "季節觀光列車", "季節の観光臨時列車").text(in: language)
    }

    /// The section's footnote.
    public func footerText(in language: DisplayLanguage) -> String {
        GarageTrainStories.Trilingual(
            "Specials running this month and starting next month. Open their stations and add the extra trains on the line to carry the crowds.",
            "本月進行中與下月開始的觀光列車。開通沿線車站、在路線上加開列車，就能載走湧來的觀光客。",
            "今月運行中と来月から始まる観光臨時列車です。沿線の駅を開業し、路線に増発列車を加えれば観光客を運べます。"
        ).text(in: language)
    }

    /// What the section says when the map's country has no special this
    /// month or next; `nil` when it has one.
    public func emptyText(in language: DisplayLanguage) -> String? {
        guard featured.isEmpty else { return nil }
        guard let mapRegion else {
            return GarageTrainStories.Trilingual(
                "No seasonal specials this month or next.",
                "本月與下月沒有季節觀光列車。",
                "今月と来月は季節の観光臨時列車がありません。"
            ).text(in: language)
        }
        let region = mapRegion.title(in: language)
        return GarageTrainStories.Trilingual(
            "No seasonal specials in \(region) this month or next.",
            "\(region)本月與下月沒有季節觀光列車。",
            "\(region)では今月と来月、季節の観光臨時列車がありません。"
        ).text(in: language)
    }

    /// The folded group's title: the other country's specials and how many.
    public func elsewhereTitle(in language: DisplayLanguage) -> String {
        let count = elsewhere.count
        return GarageTrainStories.Trilingual(
            "Other regions (\(count))",
            "其他地區（\(count)）",
            "ほかの地域（\(count)）"
        ).text(in: language)
    }

    /// The cards of ``featured``.
    public func featuredCards(in language: DisplayLanguage) -> [SeasonalTourismCard] {
        featured.map { card($0, in: language) }
    }

    /// The cards of ``elsewhere``.
    public func elsewhereCards(in language: DisplayLanguage) -> [SeasonalTourismCard] {
        elsewhere.map { card($0, in: language) }
    }

    private func card(_ status: SeasonalTourismSpecialEngine.Status, in language: DisplayLanguage) -> SeasonalTourismCard {
        SeasonalTourismCard(status: status, visit: visits[status.id] ?? .notOpen, in: language)
    }
}

/// One special's card on the sights panel, its words in one language.
public struct SeasonalTourismCard: Identifiable, Equatable, Sendable {
    /// The contract's id (``SeasonalTourismSpecialSpec/id``).
    public let id: String
    public let title: String
    /// "In season" or "Next month".
    public let phaseText: String
    public let isInSeason: Bool
    /// "Daily" or "Weekends".
    public let daysText: String
    /// The country it runs in.
    public let regionText: String
    /// Its days and country: "Daily · Taiwan".
    public let scheduleText: String
    /// The train it suits, by the garage's name for it.
    public let trainText: String
    /// "Ready to run" or the stations still to open.
    public let readinessText: String
    public let isEligible: Bool
    /// The extra sightseers and trains, when it can run or draws any;
    /// `nil` otherwise.
    public let forecastText: String?
    public let summary: String
    /// Decision 2584: the button that goes to see it, whether it is on, and
    /// why not when it is off.
    public let visitText: String
    public let canVisit: Bool
    public let visitNote: String?

    public init(
        status: SeasonalTourismSpecialEngine.Status, visit: SeasonalTourismVisit = .notOpen, in language: DisplayLanguage
    ) {
        let spec = status.spec
        id = spec.id
        title = spec.title(in: language)
        phaseText = status.phase.title(in: language)
        isInSeason = status.phase == .inSeason
        daysText = status.daysText(in: language)
        regionText = spec.region.title(in: language)
        scheduleText = "\(daysText) · \(regionText)"
        let train = Self.trainName(key: spec.trainKey, in: language)
        trainText = GarageTrainStories.Trilingual("Train: \(train)", "適合車型：\(train)", "車両：\(train)").text(in: language)
        readinessText = status.readinessText(in: language)
        isEligible = status.isEligible
        forecastText = status.isEligible || status.expectedExtraVisitors > 0 ? status.forecastText(in: language) : nil
        summary = spec.summary(in: language)
        visitText = SeasonalTourismVisit.buttonTitle.text(in: language)
        canVisit = visit == .ready
        visitNote = visit.note?.text(in: language)
    }

    /// The garage's name of the train `key` (``Map3DShowcase/Entry/name(in:)``),
    /// the key itself for a train it does not have.
    public static func trainName(key: String, in language: DisplayLanguage) -> String {
        Map3DShowcase.entry(key)?.name(in: language) ?? key
    }
}

/// The seasonal specials board and what it was worked out for
/// (``GameSession/seasonalTourismBoard``).
struct SeasonalTourismBoardMemo {
    let commandRevision: Int
    let month: Int
    let board: SeasonalTourismBoard
}

extension GameSession {
    /// Decision 1618: the sights panel's seasonal specials, worked out
    /// again only when a command changes the world (a station opened or
    /// closed, another map) or the game's month changes, not at every tick
    /// while the panel stays open (CRASH-SIGHTS). Read from ``world``
    /// only.
    public var seasonalTourismBoard: SeasonalTourismBoard {
        let month = SeasonalTourismSpecialEngine.currentMonth(of: world)
        if let memo = seasonalTourismBoardMemo, memo.commandRevision == commandRevision, memo.month == month {
            return memo.board
        }
        let board = SeasonalTourismBoard(world: world, visits: seasonalTourismVisits(of: SeasonalTourismSpecialSpec.catalog))
        seasonalTourismBoardMemo = SeasonalTourismBoardMemo(commandRevision: commandRevision, month: month, board: board)
        seasonalTourismBoardsWorkedOut += 1
        return board
    }

    /// Decision 1618: the board's specials, the map's own country first.
    public var seasonalTourismSpecials: [SeasonalTourismSpecialEngine.Status] {
        seasonalTourismBoard.statuses
    }
}
