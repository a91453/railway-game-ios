import Foundation

/// What the launcher remembers between launches (ARCHITECTURE decision
/// 177): that the app has been opened before, that the tutorial was
/// finished, that the first-time card was closed, and the options of the
/// last new game. A small JSON file beside the saves, like the challenge
/// records, and not a save: a file that cannot be read is a first launch.
public struct LauncherPreferences: Codable, Equatable, Sendable {
    public var hasLaunched = false
    public var tutorialCompleted = false
    public var firstGameCardDismissed = false
    public var newGameOptions = NewGameOptions()
    /// The tutorial's step to take it up again at in the next game
    /// (decision 188, later fix): the step it was skipped on, or on screen
    /// when the game was left; `nil` once finished or never begun.
    public var tutorialStepToResume: String?
    /// Decision 266: the most stars each lesson was passed with, by its id;
    /// `nil` in preferences written before the lessons.
    public var lessonStars: [String: Int]?
    /// How each lesson was played on this device, by its id (decision 266,
    /// later: the problem report's anonymous timings); `nil` before.
    public var lessonPlays: [String: LessonPlay]?
    /// Decision 415: the id of the newest "What's New" entry the player
    /// has seen (``WhatsNew/edition``); `nil` in preferences written
    /// before the card, whose players see the card once.
    public var whatsNewSeen: String?
    /// Decision 508: what the player answered when the station master
    /// offered the tutorial before a first line; `nil` until then.
    public var firstLineGuide: FirstLineGuide.Choice?
    /// Decision 712: the maps open to the player (``AirMap/id``), in the
    /// order they opened: the first real map chosen, then those flights
    /// opened. Empty until a first is chosen; `nil` in preferences written
    /// before, whose players began in Taiwan.
    public var airRoutesOpened: [String]?
    /// Decision 1791: the player's chosen free real-world region (``AirMap/id``
    /// or ``OverseasMap/rawValue``), mirrored locally as layer 1 of the
    /// five-layer starter fallback (``IAPStarterClaimFlowResult/claimed``).
    /// `nil` until chosen, and in preferences written before.
    public var freeMap: String?
    /// Decision 712, continued: the most passengers in a day so far
    /// towards opening each closed map, by its id; `nil` before.
    public var airRouteBest: [String: Int64]?
    /// Decision 712, continued: `true` once ``airRoutesOpened`` counts
    /// Taiwan as a map like the others; `nil` in preferences written
    /// before, which the launcher then brings up to date once.
    public var airMapsChosen: Bool?
    /// Decision 795: the lines that wear the Christmas livery, by the row
    /// of the saves their game is kept in (``GameLauncher/gameRow``); `nil`
    /// before any. Only how trains look: not in any save.
    public var christmasLiveries: [String: [Int]]?
    /// Decision 2173: the lines that wear the opening livery, the same way.
    public var openingLiveries: [String: [Int]]?
    /// Decision 983: the paint each line's trains wear, by the row of the
    /// saves their game is kept in, the line's number, and the model's
    /// family (``TrainPaintFamily/id``): the paint's name
    /// (``TrainPaint/id``). `nil` before any. Only how trains look: not in
    /// any save.
    public var trainPaints: [String: [String: [String: String]]]?
    /// Decision 1785: whether the player turned on Taiwan's extra layers
    /// (``ExtraMapPack/taiwanPlus``); `nil` until they choose, and in
    /// preferences written before, which is off.
    public var taiwanPlusEnabled: Bool?

    /// Decision 1785: ``taiwanPlusEnabled``, off unless turned on.
    public var isTaiwanPlusEnabled: Bool { taiwanPlusEnabled ?? false }

    public init() {}

    /// Decision 1797: decode each preference field independently so an unknown
    /// enum value or future type change in one field falls back to that field's
    /// default without discarding `airRoutesOpened`, `freeMap`, `lessonStars`,
    /// `trainPaints`, `christmasLiveries`, or any other intact preference.
    /// Non-object or malformed JSON still throws at the top-level container.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self()
        func optional<T: Decodable>(_ type: T.Type, forKey key: CodingKeys) -> T? {
            (try? container.decodeIfPresent(type, forKey: key)) ?? nil
        }
        hasLaunched = optional(Bool.self, forKey: .hasLaunched) ?? defaults.hasLaunched
        tutorialCompleted = optional(Bool.self, forKey: .tutorialCompleted) ?? defaults.tutorialCompleted
        firstGameCardDismissed = optional(Bool.self, forKey: .firstGameCardDismissed) ?? defaults.firstGameCardDismissed
        newGameOptions = optional(NewGameOptions.self, forKey: .newGameOptions) ?? defaults.newGameOptions
        tutorialStepToResume = optional(String.self, forKey: .tutorialStepToResume)
        lessonStars = optional([String: Int].self, forKey: .lessonStars)
        lessonPlays = optional([String: LessonPlay].self, forKey: .lessonPlays)
        whatsNewSeen = optional(String.self, forKey: .whatsNewSeen)
        firstLineGuide = optional(FirstLineGuide.Choice.self, forKey: .firstLineGuide)
        airRoutesOpened = optional([String].self, forKey: .airRoutesOpened)
        freeMap = optional(String.self, forKey: .freeMap)
        airRouteBest = optional([String: Int64].self, forKey: .airRouteBest)
        airMapsChosen = optional(Bool.self, forKey: .airMapsChosen)
        christmasLiveries = optional([String: [Int]].self, forKey: .christmasLiveries)
        openingLiveries = optional([String: [Int]].self, forKey: .openingLiveries)
        trainPaints = optional([String: [String: [String: String]]].self, forKey: .trainPaints)
        taiwanPlusEnabled = optional(Bool.self, forKey: .taiwanPlusEnabled)
    }

    /// Reads `file`, or the defaults when it is missing or damaged.
    static func read(from file: URL) -> LauncherPreferences? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(LauncherPreferences.self, from: $0) }
    }

    func write(to file: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? encoder.encode(self) { try? data.write(to: file, options: .atomic) }
    }
}

/// How a lesson was played on this device (decision 266, later): the time
/// spent in it with the app open, when it was first passed, and the step of
/// its guide the player was on when they last left it. No more than that:
/// it goes in a problem report only as the player sees it there.
public struct LessonPlay: Codable, Equatable, Sendable {
    /// Seconds played, the app in the foreground.
    public var seconds: Int = 0
    /// The seconds played when it was first passed, or `nil`.
    public var passedAfter: Int?
    /// The guide's step on screen when last left, or `nil` when the guide
    /// was finished, skipped to the end or never shown.
    public var step: String?
    /// How many times it was started.
    public var starts: Int = 0

    public init() {}

    /// Decision 1797: tolerate missing or incompatible individual fields so
    /// one changed entry never invalidates the enclosing `lessonPlays` map.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self()
        func optional<T: Decodable>(_ type: T.Type, forKey key: CodingKeys) -> T? {
            (try? container.decodeIfPresent(type, forKey: key)) ?? nil
        }
        seconds = optional(Int.self, forKey: .seconds) ?? defaults.seconds
        passedAfter = optional(Int.self, forKey: .passedAfter)
        step = optional(String.self, forKey: .step)
        starts = optional(Int.self, forKey: .starts) ?? defaults.starts
    }
}
