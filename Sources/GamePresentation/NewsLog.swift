import Foundation
import GameCore

// The secretary room's news log (ARCHITECTURE decision 175): what the
// station master said, what the status line told, goals met, the year's and
// the month's close, holidays and typhoons starting, fuel prices and the
// land for sale, kept with the game so that a reminder seen once is not lost
// when the player looks away. A presentation record, derived from the
// world: it is not part of `SavedGame` (no save version), it is kept in a
// side file of each save (``SaveLibrary``), and a log that cannot be read is
// an empty one.

/// What an item of the log is about; picks its icon.
public enum NewsCategory: String, Codable, CaseIterable, Sendable {
    case advice, success, failure, goal, scenario, yearEnd, monthly, land, holiday, typhoon, fuel, growth, materials, debt, deadline
    /// An achievement unlocked (decision 181).
    case achievement
    /// A model new to the fleet (decision 566).
    case newTrain
    /// A bought line's first train out, its opening (decision 1044).
    case opening

    /// The item's SF Symbol.
    public var symbolName: String {
        switch self {
        case .advice: "bubble.left.fill"
        case .success: "checkmark.circle.fill"
        case .failure: "exclamationmark.triangle.fill"
        case .goal: "flag.checkered"
        case .scenario: "trophy.fill"
        case .yearEnd: "doc.text.fill"
        case .monthly: "calendar"
        case .land: "map.fill"
        case .holiday: "gift.fill"
        case .typhoon: "tropicalstorm"
        case .fuel: "fuelpump.fill"
        case .growth: "building.2.fill"
        case .materials: "shippingbox.fill"
        case .debt: "banknote.fill"
        case .deadline: "hourglass"
        case .achievement: "rosette"
        case .newTrain: "tram.fill"
        case .opening: "flag.2.crossed.fill"
        }
    }

    /// Whether the item is a worry rather than news.
    public var isWorry: Bool {
        switch self {
        case .failure, .typhoon, .debt, .deadline, .materials: true
        default: false
        }
    }
}

/// Where the map goes when the player taps "Go" on an item: an ID only,
/// never a copy of the thing.
public enum NewsTarget: Hashable, Codable, Sendable {
    case station(Int)
    case line(Int)
    case train(Int)
}

/// One item of the log. The text is kept in both languages the app has when
/// the writer knows both; a status message, which exists in the language
/// it was said in only, has that one.
public struct NewsItem: Hashable, Codable, Sendable, Identifiable {
    public let id: Int
    /// The game day it happened on.
    public let day: Int64
    public let category: NewsCategory
    public let english: String?
    public let chinese: String?
    public let target: NewsTarget?

    /// The text in `language`, else in the other.
    public func text(in language: DisplayLanguage) -> String {
        switch language {
        case .english: english ?? chinese ?? ""
        case .japanese: english.map { TranslationTable.japanese.translate($0) } ?? chinese ?? ""
        case .traditionalChinese: chinese ?? english ?? ""
        }
    }

    public var date: GameDate { GameDate(day: day) }
}

/// What the monthly report compares with, kept between reports: the month
/// last reported, each station's planned daily trips and how many of the
/// city's buildings are of density D3 and D4 at that time.
public struct MonthlyBaseline: Hashable, Codable, Sendable {
    /// The last month (``GameCalendar/monthIndex(ofDay:)``; day ÷ 30
    /// before decision 1107) a report was made for.
    public var reportedMonth: Int64
    /// Each station's daily trips (``StationDemand/dailyTrips``), by
    /// station ID.
    public var stationTrips: [Int: Int64]
    /// The buildings of density D3 and D4.
    public var tallBuildings: Int

    public init(reportedMonth: Int64, stationTrips: [Int: Int64], tallBuildings: Int) {
        self.reportedMonth = reportedMonth
        self.stationTrips = stationTrips
        self.tallBuildings = tallBuildings
    }

    /// The baseline of `world` as it is now, for the month before the one
    /// it is in.
    public init(world: GameWorld) {
        let today = world.clock.now.seconds / GameTime.secondsPerDay
        reportedMonth = GameCalendar.monthIndex(ofDay: today) - 1
        stationTrips = Dictionary(
            world.stations.compactMap { station in world.stationDemand(of: station.id).map { (station.id.rawValue, $0.dailyTrips) } },
            uniquingKeysWith: { $1 }
        )
        tallBuildings = world.buildings.all.count { $0.density == .d3 || $0.density == .d4 }
    }
}

/// The log: the newest item first, at most ``capacity``.
public struct NewsLog: Hashable, Codable, Sendable {
    /// The most items kept.
    public static let capacity = 300

    public private(set) var items: [NewsItem]
    /// The ID the next item takes.
    private var nextID: Int
    /// The newest item the player has seen, 0 for none.
    private var readThrough: Int
    public var baseline: MonthlyBaseline?
    /// Whether the game is one of the demos (decision 181): kept with the
    /// save, so a demo continued later still unlocks no achievements.
    public var isDemo = false
    /// The lines the demo mode laid itself (decision 351), which the
    /// passing-loop card leaves out (decision 643): kept with the save
    /// (decision 656, the L15 review's L15-8.2), so a demo saved before
    /// the card came up does not raise it for them once read back.
    public var demoLines: Set<LineID> = []
    /// The highest company title reached in this save (decision 1804): titles
    /// are monotonic and never demote when snapshot measures (such as
    /// punctuality) dip. Kept in `.news.json` so GameCore save format stays
    /// untouched; `nil` in older `.news.json` files falls back smoothly to the
    /// currently computed title.
    public var highestCompanyTitle: CompanyTitle? = nil {
        didSet {
            if highestCompanyTitle != nil {
                unrecognizedCompanyTitleIdentifier = nil
            }
        }
    }
    /// Unrecognized future `highestCompanyTitle` string decoded from a newer
    /// build's `.news.json` (decision 1818, L2-03): kept verbatim across
    /// re-encoding so an older build never strips or overwrites a newer rank.
    var unrecognizedCompanyTitleIdentifier: String? = nil

    public init() {
        items = []
        nextID = 1
        readThrough = 0
        baseline = nil
    }

    /// Items not yet seen.
    public var unread: Int {
        items.prefix { $0.id > readThrough }.count
    }

    /// Where the player had read up to, kept by a view when the log opens.
    public var readMark: Int { readThrough }

    /// Whether `item` was not yet seen at `mark` (a ``readMark`` taken
    /// earlier). Items added while the log is open push the list down, so
    /// a view marks what is new by ID, not by position.
    public static func isNew(_ item: NewsItem, since mark: Int) -> Bool {
        item.id > mark
    }

    /// The player has opened the log: everything in it is seen.
    public mutating func markRead() {
        readThrough = nextID - 1
    }

    /// Adds an item at the front, dropping the oldest beyond ``capacity``.
    /// Returns it.
    @discardableResult
    public mutating func add(
        day: Int64, _ category: NewsCategory, english: String?, chinese: String?, target: NewsTarget? = nil
    ) -> NewsItem {
        let item = NewsItem(id: nextID, day: day, category: category, english: english, chinese: chinese, target: target)
        nextID += 1
        items.insert(item, at: 0)
        if items.count > Self.capacity {
            items.removeLast(items.count - Self.capacity)
        }
        return item
    }

    /// Adds an item whose text `text` says in both languages.
    @discardableResult
    public mutating func add(day: Int64, _ category: NewsCategory, target: NewsTarget? = nil, text: (DisplayLanguage) -> String) -> NewsItem {
        add(
            day: day, category, english: text(.english), chinese: text(.traditionalChinese), target: target
        )
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case version, items, nextID, readThrough, baseline, isDemo, demoLines, highestCompanyTitle
    }

    private static let version = 1

    /// Reads a log; one of a later version, or with items out of order, is
    /// refused rather than trusted (``recovering(from:)`` then takes what it
    /// can).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(Int.self, forKey: .version) <= Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: container, debugDescription: "A later version of the news log.")
        }
        let items = try container.decode([NewsItem].self, forKey: .items)
        let nextID = try container.decode(Int.self, forKey: .nextID)
        let readThrough = try container.decode(Int.self, forKey: .readThrough)
        // Newest first, so IDs fall, and all are below the next.
        guard items.count <= Self.capacity,
              zip(items, items.dropFirst()).allSatisfy({ $0.id > $1.id }),
              nextID >= 1, nextID < Int.max / 2, items.allSatisfy({ $0.id >= 1 }),
              items.first.map({ $0.id < nextID }) ?? true,
              (0..<nextID).contains(readThrough) || readThrough == 0
        else {
            throw DecodingError.dataCorruptedError(forKey: .items, in: container, debugDescription: "The news log is out of order.")
        }
        self.items = items
        self.nextID = nextID
        self.readThrough = readThrough
        baseline = try container.decodeIfPresent(MonthlyBaseline.self, forKey: .baseline)
        isDemo = try container.decodeIfPresent(Bool.self, forKey: .isDemo) ?? false
        demoLines = try Set(container.decodeIfPresent([LineID].self, forKey: .demoLines) ?? [])
        (highestCompanyTitle, unrecognizedCompanyTitleIdentifier) = Self.decodeHighestCompanyTitle(
            from: container, forKey: .highestCompanyTitle
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.version, forKey: .version)
        try container.encode(items, forKey: .items)
        try container.encode(nextID, forKey: .nextID)
        try container.encode(readThrough, forKey: .readThrough)
        try container.encodeIfPresent(baseline, forKey: .baseline)
        if isDemo { try container.encode(isDemo, forKey: .isDemo) }
        if !demoLines.isEmpty { try container.encode(demoLines.sorted(), forKey: .demoLines) }
        if let highestCompanyTitle {
            try container.encode(highestCompanyTitle.identifier, forKey: .highestCompanyTitle)
        } else if let unrecognizedCompanyTitleIdentifier {
            try container.encode(unrecognizedCompanyTitleIdentifier, forKey: .highestCompanyTitle)
        }
    }

    private static func decodeHighestCompanyTitle<Key: CodingKey>(
        from container: KeyedDecodingContainer<Key>,
        forKey key: Key
    ) -> (title: CompanyTitle?, unrecognizedIdentifier: String?) {
        if let titleID = try? container.decodeIfPresent(String.self, forKey: key) {
            if let known = CompanyTitle(identifier: titleID) {
                return (known, nil)
            }
            return (nil, titleID.isEmpty ? nil : titleID)
        }
        if let titleRaw = try? container.decodeIfPresent(Int.self, forKey: key) {
            return (CompanyTitle(rawValue: titleRaw), nil)
        }
        return (nil, nil)
    }

    /// The log in `data` as far as it can be read (decisions 1818 and 1856),
    /// an empty one when nothing can.
    static func recovering(from data: Data) -> NewsLog {
        (try? JSONDecoder().decode(Recovered.self, from: data))?.log ?? NewsLog()
    }

    /// A log read whole when it can be, else field by field (decision 1856):
    /// one damaged field or item costs only itself, never the highest title.
    /// Items that are out of order are still not trusted, and of a later
    /// version of the log only the title and whether it is a demo are taken.
    /// One of which nothing can be read is refused, as before.
    struct Recovered: Decodable {
        let log: NewsLog

        private struct Lenient<Value: Decodable>: Decodable {
            let value: Value?

            init(from decoder: any Decoder) throws {
                value = try? Value(from: decoder)
            }
        }

        init(from decoder: any Decoder) throws {
            if let whole = try? NewsLog(from: decoder) {
                log = whole
                return
            }
            log = try Self.fields(of: decoder.container(keyedBy: CodingKeys.self))
            guard log != NewsLog() else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Nothing of the news log can be read."))
            }
        }

        private static func fields(of container: KeyedDecodingContainer<CodingKeys>) -> NewsLog {
            var log = NewsLog()
            (log.highestCompanyTitle, log.unrecognizedCompanyTitleIdentifier) = NewsLog.decodeHighestCompanyTitle(
                from: container, forKey: .highestCompanyTitle
            )
            log.isDemo = (try? container.decodeIfPresent(Bool.self, forKey: .isDemo)) ?? false
            if let version = try? container.decode(Int.self, forKey: .version), version > NewsLog.version { return log }

            let items = ((try? container.decode([Lenient<NewsItem>].self, forKey: .items)) ?? []).compactMap(\.value)
            let limit = Int.max / 2
            if items.count <= NewsLog.capacity, items.allSatisfy({ (1 ..< limit - 1).contains($0.id) }),
               zip(items, items.dropFirst()).allSatisfy({ $0.id > $1.id }) {
                log.items = items
            }
            let newest = log.items.first?.id ?? 0
            let nextID = (try? container.decode(Int.self, forKey: .nextID)) ?? 0
            log.nextID = nextID > newest && nextID < limit ? nextID : newest + 1
            // Unknown: all read, rather than old news marked new.
            let readThrough = (try? container.decode(Int.self, forKey: .readThrough)) ?? -1
            log.readThrough = (0 ..< log.nextID).contains(readThrough) ? readThrough : log.nextID - 1
            log.baseline = try? container.decodeIfPresent(MonthlyBaseline.self, forKey: .baseline)
            log.demoLines = Set((try? container.decodeIfPresent([LineID].self, forKey: .demoLines)) ?? [])
            return log
        }
    }

    // MARK: - The highest title, of two copies of one save

    /// The highest title a log keeps, one of a later build's included.
    enum RecordedTitle: Hashable, Sendable {
        case known(CompanyTitle)
        /// A later build's, by its identifier.
        case later(String)

        var identifier: String {
            switch self {
            case .known(let title): title.identifier
            case .later(let identifier): identifier
            }
        }

        /// The higher of two (decision 1856): a later build's title counts
        /// above every one known here, and of two later ones, which cannot
        /// be told apart, `first` stands.
        static func higher(_ first: RecordedTitle?, _ second: RecordedTitle?) -> RecordedTitle? {
            switch (first, second) {
            case (_, nil): first
            case (nil, _), (.known, .later): second
            case (.known(let one), .known(let other)): .known(max(one, other))
            case (.later, _): first
            }
        }
    }

    var recordedTitle: RecordedTitle? {
        highestCompanyTitle.map(RecordedTitle.known) ?? unrecognizedCompanyTitleIdentifier.map(RecordedTitle.later)
    }

    /// The highest title of the log file `data`, `nil` when it has none.
    static func recordedTitle(in data: Data) -> RecordedTitle? {
        recovering(from: data).recordedTitle
    }

    /// The log file `data` (or a new one, when there is none) with `title`,
    /// or `nil` when it has that or a higher one already. Only the title is
    /// changed: what this build cannot read in the file stays in it.
    static func raisingTitle(of data: Data?, to title: RecordedTitle) -> Data? {
        let current = data.flatMap(recordedTitle(in:))
        guard RecordedTitle.higher(current, title) != current else { return nil }
        if let data, var fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            fields[CodingKeys.highestCompanyTitle.rawValue] = title.identifier
            return try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        }
        var log = NewsLog()
        switch title {
        case .known(let known): log.highestCompanyTitle = known
        case .later(let identifier): log.unrecognizedCompanyTitleIdentifier = identifier
        }
        return try? JSONEncoder().encode(log)
    }
}

// MARK: - What the station master says, as news

extension StationMasterAdvice {
    /// How the log keeps what the station master said: the category, a key
    /// that is the same while it is the same worry (so a worry that returns
    /// each hour is one item, not twenty) and where "Go" leads; `nil` for
    /// advice the log keeps in another way (a debt, a typhoon, a fuel
    /// spell, a goal or the challenge's end have their own items).
    var newsEntry: (category: NewsCategory, key: String, target: NewsTarget?)? {
        switch self {
        case .inDebt, .inDebtShortLine, .typhoonComing, .fuelSpell, .goalMet, .scenarioCompleted: nil
        case .stationFull(let station, _): (.advice, "full:\(station.rawValue)", .station(station.rawValue))
        case .lineWithoutTrains(let line, _): (.advice, "empty:\(line.rawValue)", .line(line.rawValue))
        case .noPlaceToPass(let line, _): (.advice, "noPlaceToPass:\(line.rawValue)", .line(line.rawValue))
        case .lineLosing(let line, _, _, _): (.advice, "losing:\(line.rawValue)", .line(line.rawValue))
        case .stationCrowded(let station, _): (.advice, "crowded:\(station.rawValue)", .station(station.rawValue))
        case .firstLineLosing: (.advice, "firstLineLosing", nil)
        case .buildTrack: (.advice, "buildTrack", nil)
        case .buildStation: (.advice, "buildStation", nil)
        case .buildSecondStation: (.advice, "buildSecondStation", nil)
        case .createLine: (.advice, "createLine", nil)
        case .underserved(let station, _, _): (.growth, "underserved:\(station.rawValue)", .station(station.rawValue))
        case .townGrew(let station, _, _): (.growth, "grew:\(station.rawValue)", .station(station.rawValue))
        case .zoneNearStation(let station, _, _): (.growth, "zone:\(station.rawValue)", .station(station.rawValue))
        case .holidayComing(let kind, _, _): (.holiday, "holiday:\(kind.rawValue)", nil)
        case .holidayOver(let kind, _, _): (.holiday, "holidayOver:\(kind.rawValue)", nil)
        case .materialsShort(let station, _): (.materials, "materials:\(station.rawValue)", .station(station.rawValue))
        case .scenarioWelcome: (.scenario, "welcome", nil)
        case .shortSteamTrains(let line, _): (.advice, "steam:\(line.rawValue)", .line(line.rawValue))
        case .festivalComing: (.holiday, "festival", nil)
        case .namedFestivalComing(let festival, _, _, _): (.holiday, "festival:\(festival.rawValue)", nil)
        // DH-2: once when announced, once more on its first day.
        case .crowdSurgeComing(let station, _, let days, _, _, _):
            (.holiday, "crowdSurge:\(station.rawValue):\(days == 0 ? "today" : "soon")", .station(station.rawValue))
        // Decision 174: the sights.
        case .sightUnreachable(let id, _, _, _, _, _): (.advice, "sight:\(id.rawValue)", nil)
        case .touristsComing(let kind, _, _): (.holiday, "tourists:\(kind.rawValue)", nil)
        // Decision 183: the city's offers, once a month.
        case .newCityRequests(let month, _, _, _): (.goal, "requests:\(month)", nil)
        // Decision 332: said once.
        case .modeShift(let station): (.advice, "modeShift", .station(station.rawValue))
        // Decision 739: once for each payment, whether the cash covers it
        // or not.
        case .taxDue(let year, let month, _, _, _): (.deadline, "tax:\(year):\(month)", nil)
        }
    }
}

// MARK: - The bankruptcy countdown

extension GameWorld {
    /// The days left before the challenge is lost to the red, or `nil`:
    /// the scenario sets ``Scenario/insolvencyDays``, is not over, and the
    /// balance is below zero (decision 175). The days it has already been
    /// below zero at midnight are taken off.
    public var insolvencyCountdown: Int64? {
        guard let state = scenario, state.outcome == nil, let limit = state.scenario.insolvencyDays,
              economy.showsInTheRed else { return nil }
        return max(0, limit - state.insolventDays)
    }
}

/// The text of the countdown.
public func insolvencyCountdownText(_ days: Int64, in language: DisplayLanguage) -> String {
    language.text("Bankruptcy in \(days) day\(days == 1 ? "" : "s")", "破產倒數 \(days) 天")
}
