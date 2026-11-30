import GameCore

/// Decision 1076 (SMALLSF-STATION-PIDS): the station concourse's live departure
/// board ("TV mode"). Reads ``DepartureBoard`` and each train's current type,
/// platform assignment and punctuality from ``GameWorld`` without touching
/// ``GameCore`` state.
public struct StationPIDSBoard: Equatable, Sendable {
    /// How many upcoming departures the board lists by default.
    public static let defaultMaxEntries = 12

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

        /// Compact countdown shown beside the departure clock time.
        public func countdownText(in language: DisplayLanguage) -> String {
            if isBoarding { return language.text("Now", "現在") }
            if secondsAway < 60 { return language.text("< 1 min", "即將") }
            return language.text("\(secondsAway / 60) min", "\(secondsAway / 60) 分")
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
    public let activeLineCount: Int
    public let entries: [Entry]
    public let totalUpcomingCount: Int

    public var isEmpty: Bool { entries.isEmpty }

    public var emptyReason: EmptyReason? {
        guard entries.isEmpty else { return nil }
        return activeLineCount == 0 ? .noOperatingLines : .noUpcomingDepartures
    }

    public init(
        station: StationID,
        stationName: String,
        currentTimeText: String,
        activeLineCount: Int,
        entries: [Entry],
        totalUpcomingCount: Int? = nil
    ) {
        self.station = station
        self.stationName = stationName
        self.currentTimeText = currentTimeText
        self.activeLineCount = activeLineCount
        self.entries = entries
        self.totalUpcomingCount = totalUpcomingCount ?? entries.count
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
            activeLineCount: activeLineCount,
            entries: Array(allEntries.prefix(limit)),
            totalUpcomingCount: allEntries.count
        )
    }

    // MARK: - Trilingual UI labels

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
