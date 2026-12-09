import GameCore

/// Decision 1258: the figures at the top of a line's page, as tiles two
/// to a row (the Android version's line detail: headway, trains, riders,
/// punctuality), and how the line stands in a word. Read from what the
/// page already reads (the line, its report, its last seven days'
/// punctuality, its running headway), never stored.
public struct LineDetailMetrics: Hashable, Sendable {
    /// How a tile's figure reads: as it is, good, a warning or bad.
    public enum Tone: Hashable, Sendable {
        case plain
        case good
        case warning
        case bad
    }

    /// How the line stands, in its badge: on time, a little late, late, or
    /// not running now.
    public enum Health: Hashable, Sendable {
        case onTime
        case minorDelay
        case delayed
        case closed

        public func text(in language: DisplayLanguage) -> String {
            switch self {
            case .onTime: language.text("On time", "準點")
            case .minorDelay: language.text("Some delays", "部分誤點")
            case .delayed: language.text("Delayed", "誤點")
            case .closed: language.text("Closed", "已收班")
            }
        }
    }

    /// One tile: what it counts and the figure.
    public struct Tile: Hashable, Identifiable, Sendable {
        /// `line.metric.<name>`: headway, trains, riders, punctuality.
        public let id: String
        public let title: String
        /// The figure, or "—" with none to show.
        public let value: String
        public let tone: Tone
        /// How full the tile's bar is, 0 to 1, or `nil` without one.
        public let fraction: Double?
    }

    /// At or above this many trips in a thousand on time, a line is on
    /// time (the Android version's green, 90 %).
    public static let onTimePermille: Int64 = 900
    /// At or above this, under ``onTimePermille``, a little late (its
    /// orange, 75 %); under it, late.
    public static let minorDelayPermille: Int64 = 750

    public let tiles: [Tile]
    /// `nil` for a running line with no punctuality counted yet.
    public let health: Health?

    /// The tiles of a line with `assigned` trains, `running` of them on a
    /// trip, `headway` minutes apart (``GameWorld/lineRunningHeadway(_:)``,
    /// `nil` when not worked out or none), and, unless it carries freight,
    /// `report`'s riders and `punctuality`. `closed`: no service runs now.
    public init(
        isFreight: Bool,
        closed: Bool,
        assigned: Int,
        running: Int,
        headway: Int64?,
        report: LineReport?,
        punctuality: WeeklyPunctuality?,
        in language: DisplayLanguage
    ) {
        let none = "—"
        var tiles = [
            Tile(
                id: "line.metric.headway",
                title: language.text("Headway", "班距"),
                value: headway.map { language.text("\($0) min", "\($0) 分") } ?? none,
                tone: .plain,
                fraction: nil
            ),
            Tile(
                id: "line.metric.trains",
                title: language.text("Trains running", "運行中列車"),
                value: "\(running) / \(assigned)",
                tone: .plain,
                fraction: nil
            ),
        ]
        if !isFreight {
            let yesterday = report?.yesterday
            let today = yesterday == nil ? report?.today : nil
            tiles.append(Tile(
                id: "line.metric.riders",
                title: today == nil ? language.text("Riders yesterday", "昨日運量") : language.text("Riders today", "今日運量"),
                value: (yesterday ?? today).map { $0.riders.groupedText } ?? none,
                tone: .plain,
                fraction: nil
            ))
            let permille = punctuality?.permille
            tiles.append(Tile(
                id: "line.metric.punctuality",
                title: language.text("On time, 7 days", "7 日準點率"),
                value: permille.map { "\($0 / 10)%" } ?? none,
                tone: permille.map { Self.tone(ofPunctuality: $0) } ?? .plain,
                fraction: permille.map { Double($0) / 1_000 }
            ))
        }
        self.tiles = tiles
        if closed {
            health = .closed
        } else if !isFreight, let permille = punctuality?.permille {
            switch Self.tone(ofPunctuality: permille) {
            case .good, .plain: health = .onTime
            case .warning: health = .minorDelay
            case .bad: health = .delayed
            }
        } else {
            health = nil
        }
    }

    /// Good from ``onTimePermille``, a warning from
    /// ``minorDelayPermille``, bad under it.
    public static func tone(ofPunctuality permille: Int64) -> Tone {
        if permille >= onTimePermille { return .good }
        if permille >= minorDelayPermille { return .warning }
        return .bad
    }
}

extension GameWorld {
    /// Line `id`'s ``LineDetailMetrics`` at `time`, with `headway` (the
    /// line page's ``LinePanelMemo``, or `nil` while it is not worked out);
    /// `nil` for no such line.
    public func lineDetailMetrics(_ id: LineID, headway: Int64?, at time: GameTime, in language: DisplayLanguage) -> LineDetailMetrics? {
        guard let line = line(id: id) else { return nil }
        let trains = line.assignedTrains
        return LineDetailMetrics(
            isFreight: line.isFreight,
            closed: serviceLevel(of: id, at: time) == nil,
            assigned: trains.count,
            running: trains.count { train(id: $0)?.execution != nil },
            headway: headway,
            report: line.isFreight ? nil : lineReport(id),
            punctuality: lineWeeklyPunctuality(id),
            in: language
        )
    }
}
