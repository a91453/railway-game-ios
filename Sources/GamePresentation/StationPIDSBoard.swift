import GameCore

/// Decision 1076 (SMALLSF-STATION-PIDS) & Decision 1090 (REF-NIGHT-BOARD-HUD):
/// the station concourse's live departure board ("TV mode") with one-tap toggle
/// between TRA classic Solari split-flap and modern luminous LED styles,
/// automatic night high-contrast mode synced with Decision 1083's night
/// lighting, and per-second arrival countdowns. Reads ``DepartureBoard`` and
/// ``Map3DLighting`` from ``GameWorld`` without touching ``GameCore`` state.
public struct StationPIDSBoard: Equatable, Sendable {
    /// How many upcoming departures the board lists by default.
    public static let defaultMaxEntries = 12

    /// Night lighting threshold (`Map3DLighting.night`, 0...1) at which the
    /// modern LED board automatically switches to its dark high-contrast night
    /// palette, synced with Decision 1083's night period.
    public static let nightThreshold: Float = 0.5

    /// Decision 1090: the two concourse board display styles selectable via the
    /// top-right toggle button and persisted in `UserDefaults` / `@AppStorage`.
    public enum DisplayStyle: String, CaseIterable, Hashable, Sendable {
        /// Classic TRA Solari split-flap mechanical board: deep charcoal-black
        /// housing, warm ivory/amber lettering, horizontal center split seam.
        case splitFlap
        /// Modern luminous LED dot-matrix board: bright crisp daytime theme,
        /// automatically switching to dark high-contrast glowing LED at night.
        case led

        /// `UserDefaults` / `@AppStorage` key remembering the player's choice.
        public static let storageKey = "stationPIDSDisplayStyle"

        /// Default style on first open: classic TRA split-flap board.
        public static let defaultStyle: DisplayStyle = .splitFlap

        /// The other display style, for one-tap toggling.
        public var toggled: DisplayStyle {
            switch self {
            case .splitFlap: .led
            case .led: .splitFlap
            }
        }

        /// SF Symbol representing this display style on the toggle button.
        public var symbolName: String {
            switch self {
            case .splitFlap: "rectangle.split.1x2.fill"
            case .led: "rectangle.grid.3x2.fill"
            }
        }

        /// Short localized label shown on the style toggle pill.
        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .splitFlap:
                return language.text("Split-Flap", "翻頁板")
            case .led:
                return language.text("LED Board", "電子板")
            }
        }

        /// VoiceOver action label describing what tapping the toggle will switch to.
        public func switchAccessibilityLabel(in language: DisplayLanguage) -> String {
            switch self {
            case .splitFlap:
                return language.text("Switch to LED Board", "切換為電子板")
            case .led:
                return language.text("Switch to Split-Flap", "切換為翻頁板")
            }
        }
    }

    /// Resolved visual theme combining the player's chosen ``DisplayStyle``
    /// with the game world's day/night state.
    public enum VisualTheme: Equatable, Sendable {
        /// TRA classic split-flap (inherently dark high-contrast day & night).
        case splitFlap
        /// Modern LED board during daytime (bright, high-legibility concourse).
        case ledDay
        /// Modern LED board at night (deep black + luminous warm amber/emerald/red).
        case ledNight

        /// Whether the resolved board surface uses a dark colour scheme.
        public var isDark: Bool {
            self != .ledDay
        }

        /// Whether automatic night high-contrast LED styling is active.
        public var isNightHighContrast: Bool {
            self == .ledNight
        }
    }

    /// Urgency phase for the per-second arrival/departure countdown badge.
    public enum CountdownPhase: Equatable, Sendable {
        /// Train is currently stopped and boarding at the platform.
        case boarding
        /// Train is arriving/departing within 60 seconds (pulsing cue).
        case imminent
        /// Train is approaching within 10 minutes (live `MM:SS` countdown).
        case approaching
        /// Train is further out (minute-granularity countdown).
        case scheduled

        /// Whether the UI should show a gentle pulse cue (respects Reduce Motion).
        public var shouldPulse: Bool {
            switch self {
            case .boarding, .imminent: true
            case .approaching, .scheduled: false
            }
        }
    }

    /// Status shown in the board's status column.
    public enum Status: Hashable, Sendable {
        /// The train is currently stopped at the platform.
        case boarding
        /// The train is due within one minute and not delayed.
        case arriving
        /// The train is running on schedule (less than a minute late).
        case onTime
        /// The train is behind schedule by at least one whole minute.
        case delayed(minutes: Int, trainAhead: Bool)

        public var isDelayed: Bool {
            if case .delayed = self { return true }
            return false
        }

        public var isUrgent: Bool {
            switch self {
            case .boarding, .arriving: true
            case .onTime, .delayed: false
            }
        }

        /// High-contrast status text in `language`.
        public func badgeText(in language: DisplayLanguage) -> String {
            switch self {
            case .boarding:
                return language.text("Boarding", "進站中")
            case .arriving:
                return language.text("Arriving", "即將進站")
            case .onTime:
                return language.text("On Time", "準點")
            case .delayed(let minutes, false):
                return language.text("\(minutes) min late", "誤點 \(minutes) 分")
            case .delayed(let minutes, true):
                return language.text("\(minutes) min late, train ahead", "前車誤點 \(minutes) 分")
            }
        }
    }

    /// One departing train listed on the concourse board.
    public struct Entry: Equatable, Sendable, Identifiable {
        public let id: String
        /// Expected departure clock time, formatted "HH:MM".
        public let departureTimeText: String
        /// Original scheduled clock time when delayed and different, else `nil`.
        public let scheduledTimeText: String?
        /// Whole seconds from now until expected departure, never negative.
        public let secondsAway: Int64
        /// Whether the train is currently at the platform.
        public let isBoarding: Bool
        public let line: LineID
        public let lineCode: String
        public let lineName: String
        public let lineColor: LineColor?
        /// The train running this departure, or `nil` for an undispatched run.
        public let train: TrainID?
        public let trainName: String
        public let trainType: TrainType?
        /// Localized rolling-stock / service type label.
        public let trainTypeText: String
        public let destination: StationID
        public let destinationName: String
        /// 1-based platform number when known, else `nil`.
        public let platformNumber: Int?
        public let status: Status

        public init(
            id: String,
            departureTimeText: String,
            scheduledTimeText: String? = nil,
            secondsAway: Int64,
            isBoarding: Bool = false,
            line: LineID,
            lineCode: String,
            lineName: String,
            lineColor: LineColor? = nil,
            train: TrainID? = nil,
            trainName: String = "",
            trainType: TrainType? = nil,
            trainTypeText: String,
            destination: StationID,
            destinationName: String,
            platformNumber: Int? = nil,
            status: Status
        ) {
            self.id = id
            self.departureTimeText = departureTimeText
            self.scheduledTimeText = scheduledTimeText
            self.secondsAway = secondsAway
            self.isBoarding = isBoarding
            self.line = line
            self.lineCode = lineCode
            self.lineName = lineName
            self.lineColor = lineColor
            self.train = train
            self.trainName = trainName
            self.trainType = trainType
            self.trainTypeText = trainTypeText
            self.destination = destination
            self.destinationName = destinationName
            self.platformNumber = platformNumber
            self.status = status
        }

        /// Threshold (seconds) under which a train is imminent and pulses.
        public static let imminentThresholdSeconds: Int64 = 60

        /// Threshold (seconds) under which the board displays a live `MM:SS`
        /// per-second countdown (up to 9 minutes 59 seconds).
        public static let liveCountdownThresholdSeconds: Int64 = 10 * 60

        /// Urgency phase used for styling and pulsing the countdown badge.
        public var countdownPhase: CountdownPhase {
            if isBoarding { return .boarding }
            if secondsAway < Self.imminentThresholdSeconds { return .imminent }
            if secondsAway < Self.liveCountdownThresholdSeconds { return .approaching }
            return .scheduled
        }

        /// Compact countdown shown beside the departure clock time.
        public func countdownText(in language: DisplayLanguage) -> String {
            if isBoarding { return language.text("Now", "現在") }
            if secondsAway < 60 { return language.text("< 1 min", "即將") }
            return language.text("\(secondsAway / 60) min", "\(secondsAway / 60) 分")
        }

        /// Decision 1090: per-second live countdown text (`01:30`, `00:45`,
        /// `Arriving` / `即將進站` at 0 s, `Now` / `現在` when boarding, or
        /// minute count for departures 10+ minutes away).
        public func liveCountdownText(in language: DisplayLanguage) -> String {
            if isBoarding { return language.text("Now", "現在") }
            let clamped = max(0, secondsAway)
            if clamped == 0 { return language.text("Arriving", "即將進站") }
            if clamped < Self.liveCountdownThresholdSeconds {
                return Self.formattedMinutesSeconds(clamped)
            }
            return language.text("\(clamped / 60) min", "\(clamped / 60) 分")
        }

        /// Formats a non-negative duration in seconds as zero-padded `"MM:SS"`.
        public static func formattedMinutesSeconds(_ seconds: Int64) -> String {
            let clamped = max(0, seconds)
            let mins = clamped / 60
            let secs = clamped % 60
            let mPrefix = mins < 10 ? "0" : ""
            let sPrefix = secs < 10 ? "0" : ""
            return "\(mPrefix)\(mins):\(sPrefix)\(secs)"
        }

        /// Full platform label such as "Platform 2" / "第 2 月台", or `nil`.
        public func platformText(in language: DisplayLanguage) -> String? {
            platformNumber.map { language.text("Platform \($0)", "第 \($0) 月台") }
        }

        /// Destination label such as "To Taipei" / "往 台北".
        public func destinationText(in language: DisplayLanguage) -> String {
            language.text("To \(destinationName)", "往 \(destinationName)")
        }

        /// Spoken summary for VoiceOver.
        public func accessibilitySummary(in language: DisplayLanguage) -> String {
            var parts: [String] = [
                departureTimeText,
                lineName,
                trainTypeText,
                destinationText(in: language),
            ]
            if let platform = platformText(in: language) {
                parts.append(platform)
            }
            parts.append(status.badgeText(in: language))
            return parts.joined(separator: ", ")
        }
    }

    /// Why the board currently has no rows to display.
    public enum EmptyReason: Equatable, Sendable {
        case noOperatingLines
        case noUpcomingDepartures

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .noOperatingLines:
                return language.text("No Operating Lines", "暫無營運路線")
            case .noUpcomingDepartures:
                return language.text("No Upcoming Departures", "暫無近期發車班次")
            }
        }

        public func detail(in language: DisplayLanguage) -> String {
            switch self {
            case .noOperatingLines:
                return language.text(
                    "No active line serves this station yet. Assign a line and trains to see live departures here.",
                    "本站目前尚未有營運中的路線，指派路線與列車後即可在此檢視即時發車資訊。"
                )
            case .noUpcomingDepartures:
                return language.text(
                    "No train is scheduled to depart in the next three hours.",
                    "未來三小時內暫無列車從本站開出。"
                )
            }
        }
    }

    public let station: StationID
    public let stationName: String
    public let currentTimeText: String
    /// Current game clock formatted `"HH:MM:SS"` for live per-second ticks.
    public let currentTimeWithSecondsText: String
    /// Night lighting strength (`0...1`), synced with Decision 1083 (`Map3DLighting.night`).
    public let nightStrength: Float
    public let activeLineCount: Int
    public let entries: [Entry]
    public let totalUpcomingCount: Int

    /// Whether the game world is currently in its night period (Decision 1083).
    public var isNight: Bool {
        nightStrength >= Self.nightThreshold
    }

    /// Resolves the active ``VisualTheme`` for `style` given the world's day/night state.
    public func visualTheme(for style: DisplayStyle) -> VisualTheme {
        switch style {
        case .splitFlap: .splitFlap
        case .led: isNight ? .ledNight : .ledDay
        }
    }

    public var isEmpty: Bool { entries.isEmpty }

    public var emptyReason: EmptyReason? {
        guard entries.isEmpty else { return nil }
        return activeLineCount == 0 ? .noOperatingLines : .noUpcomingDepartures
    }

    public init(
        station: StationID,
        stationName: String,
        currentTimeText: String,
        currentTimeWithSecondsText: String? = nil,
        nightStrength: Float = 0,
        activeLineCount: Int,
        entries: [Entry],
        totalUpcomingCount: Int? = nil
    ) {
        self.station = station
        self.stationName = stationName
        self.currentTimeText = currentTimeText
        self.currentTimeWithSecondsText = currentTimeWithSecondsText ?? "\(currentTimeText):00"
        self.nightStrength = min(max(nightStrength, 0), 1)
        self.activeLineCount = activeLineCount
        self.entries = entries
        self.totalUpcomingCount = totalUpcomingCount ?? entries.count
    }

    /// Computes night lighting strength (`0...1`) at `time` and `place`,
    /// matching ``Map3DLighting`` / Decision 1083.
    public static func nightStrength(at time: GameTime, place: Map3DSunPlace) -> Float {
        let lighting = Map3DLighting(at: time, place: place)
        return min(max(lighting.night, 0), 1)
    }

    /// Computes night lighting strength (`0...1`) for `world`'s current clock
    /// and geographic anchor.
    public static func nightStrength(in world: GameWorld) -> Float {
        nightStrength(at: world.clock.now, place: Map3DSunPlace(world: world))
    }

    /// Formats `time` as `"HH:MM:SS"` within the 24-hour game day.
    public static func clockWithSecondsText(for time: GameTime) -> String {
        let daySeconds = ((time.seconds % GameTime.secondsPerDay) + GameTime.secondsPerDay) % GameTime.secondsPerDay
        let hours = daySeconds / 3_600
        let minutes = (daySeconds % 3_600) / 60
        let seconds = daySeconds % 60
        let hPrefix = hours < 10 ? "0" : ""
        let mPrefix = minutes < 10 ? "0" : ""
        let sPrefix = seconds < 10 ? "0" : ""
        return "\(hPrefix)\(hours):\(mPrefix)\(minutes):\(sPrefix)\(seconds)"
    }

    /// Builds the live concourse departure board for `station` in `world`.
    public init(
        world: GameWorld,
        station: StationID,
        language: DisplayLanguage,
        maxEntries: Int = StationPIDSBoard.defaultMaxEntries
    ) {
        let stationName = world.station(id: station)?.name ?? ""
        let currentTimeText = world.clock.now.clockText
        let currentTimeWithSecondsText = Self.clockWithSecondsText(for: world.clock.now)
        let nightStrength = Self.nightStrength(in: world)
        let activeLineCount = world.lines.filter { line in
            line.stops.contains(station) && (!line.assignedTrains.isEmpty || !line.runs.isEmpty)
        }.count

        let board = DepartureBoard(world: world, station: station)
        let lineCodes = LineBadge.codes(for: world.lines)
        let platforms = world.trackPlatforms(of: station)
        var seenTrains = Set<TrainID>()
        var allEntries: [Entry] = []

        for row in board.rows {
            // Keep platform routing consistent with DepartureBoard.byPlatform(in:):
            // only a train's next call at this station has a routed platform yet.
            let isTrainsNext = row.train.map { seenTrains.insert($0).inserted } ?? false
            // A departure board lists trains departing from this station, not passes or terminating arrivals.
            guard !row.passes, !row.endsHere else { continue }

            let resolvedPlatform = DepartureBoard.platform(
                of: row,
                isTrainsNext: isTrainsNext,
                at: station,
                among: platforms,
                in: world
            )
            let platformNumber = resolvedPlatform.flatMap { platforms.firstIndex(of: $0) }.map { $0 + 1 }

            let trainType: TrainType?
            let trainTypeText: String
            if let trainID = row.train, let train = world.train(id: trainID) {
                trainType = train.type
                trainTypeText = train.type?.title(in: language) ?? Train.standardCarName(in: language)
            } else {
                let lineType = world.line(id: row.line)?.assignedTrains.compactMap { world.train(id: $0)?.type }.first
                trainType = lineType
                trainTypeText = lineType?.title(in: language) ?? language.text("Scheduled service", "表定班次")
            }

            let status: Status
            if row.isBoarding {
                status = .boarding
            } else if row.lateMinutes >= 1 {
                status = .delayed(minutes: row.lateMinutes, trainAhead: row.followsLateTrain)
            } else if row.secondsAway < 60 {
                status = .arriving
            } else {
                status = .onTime
            }

            let destinationName = world.station(id: row.destination)?.name ?? ""
            allEntries.append(Entry(
                id: row.id,
                departureTimeText: row.expected.clockText,
                scheduledTimeText: row.replacedTimeText,
                secondsAway: row.secondsAway,
                isBoarding: row.isBoarding,
                line: row.line,
                lineCode: lineCodes[row.line] ?? "",
                lineName: row.lineName,
                lineColor: row.color,
                train: row.train,
                trainName: row.trainName,
                trainType: trainType,
                trainTypeText: trainTypeText,
                destination: row.destination,
                destinationName: destinationName,
                platformNumber: platformNumber,
                status: status
            ))
        }

        allEntries.sort { lhs, rhs in
            let leftRank = lhs.isBoarding ? 0 : 1
            let rightRank = rhs.isBoarding ? 0 : 1
            return (leftRank, lhs.secondsAway, lhs.departureTimeText, lhs.lineName, lhs.id)
                < (rightRank, rhs.secondsAway, rhs.departureTimeText, rhs.lineName, rhs.id)
        }

        let limit = max(1, maxEntries)
        self.init(
            station: station,
            stationName: stationName,
            currentTimeText: currentTimeText,
            currentTimeWithSecondsText: currentTimeWithSecondsText,
            nightStrength: nightStrength,
            activeLineCount: activeLineCount,
            entries: Array(allEntries.prefix(limit)),
            totalUpcomingCount: allEntries.count
        )
    }

    // MARK: - Trilingual UI labels

    public static func nightHighContrastBadgeTitle(in language: DisplayLanguage) -> String {
        language.text("Night High-Contrast", "夜間高對比")
    }

    public static func boardTitle(in language: DisplayLanguage) -> String {
        language.text("Live Departure Board", "即時發車看板")
    }

    public static func openButtonTitle(in language: DisplayLanguage) -> String {
        language.text("Departure Board (TV)", "發車看板（TV）")
    }

    public static func concourseSubtitle(in language: DisplayLanguage) -> String {
        language.text("CONCOURSE DEPARTURES", "車站大廳即時發車資訊")
    }

    public static func closeTitle(in language: DisplayLanguage) -> String {
        language.text("Close", "關閉")
    }

    public static func departureColumnTitle(in language: DisplayLanguage) -> String {
        language.text("Departure", "發車")
    }

    public static func lineColumnTitle(in language: DisplayLanguage) -> String {
        language.text("Line & Train", "路線／車種")
    }

    public static func destinationColumnTitle(in language: DisplayLanguage) -> String {
        language.text("Destination", "開往")
    }

    public static func platformColumnTitle(in language: DisplayLanguage) -> String {
        language.text("Platform", "月台")
    }

    public static func statusColumnTitle(in language: DisplayLanguage) -> String {
        language.text("Status", "狀態")
    }

    /// Footer note when more departures exist beyond `entries.count`.
    public func footerText(in language: DisplayLanguage) -> String? {
        guard totalUpcomingCount > entries.count else { return nil }
        return language.text(
            "Showing next \(entries.count) of \(totalUpcomingCount) departures",
            "顯示最近 \(entries.count) 班（共 \(totalUpcomingCount) 班）"
        )
    }
}
