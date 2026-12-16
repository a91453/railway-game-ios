import GameCore

// Decision 1590: what the traffic overlay tells the player beyond its rings
// and lines. Where trains queue on single track to meet or stand aside, and
// where they wait for each other (a bottleneck, graded, with what would
// help), what closed track does to the lines on the map (lines affected,
// sections suspended, rail detour or replacement buses), and one status
// line. Read from the world and an overlay already worked out
// (``TrafficOverlay``, ``TrackClosureImpact``); nothing here changes the
// world, is saved, or uses a floating-point number.

// MARK: - Single-track meet bottlenecks

/// Trains held on single track (decision 1590): those waiting to meet a
/// train coming the other way (``TrafficOverlay/WaitReason/meet``), standing
/// aside (``TrafficOverlay/WaitReason/standAside``) or deadlocked
/// (``TrafficOverlay/WaitReason/deadlock``), joined where one waits for
/// another or where they wait at the same station.
public struct SingleTrackMeetBottleneck: Equatable, Hashable, Sendable {
    /// How badly the bottleneck holds trains up, least first.
    public enum Level: Int, Comparable, Hashable, Sendable, CaseIterable {
        /// One train waits a short while: a meet working as planned.
        case low = 0
        /// Two trains, or a wait of ``SingleTrackMeetBottleneck/moderateWaitSeconds`` or more.
        case moderate = 1
        /// Three trains or more, or a wait of ``SingleTrackMeetBottleneck/severeWaitSeconds`` or more.
        case severe = 2
        /// Trains wait for each other: nothing moves until one is moved.
        case deadlock = 3

        public static func < (lhs: Level, rhs: Level) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        /// The level's short badge.
        public func text(in language: DisplayLanguage) -> String {
            switch (self, language) {
            case (.low, .english): "Light"
            case (.low, .traditionalChinese): "輕微"
            case (.low, .japanese): "軽微"
            case (.moderate, .english): "Busy"
            case (.moderate, .traditionalChinese): "壅塞"
            case (.moderate, .japanese): "混雑"
            case (.severe, .english): "Severe"
            case (.severe, .traditionalChinese): "嚴重"
            case (.severe, .japanese): "激しい混雑"
            case (.deadlock, .english): "Deadlock"
            case (.deadlock, .traditionalChinese): "死結"
            case (.deadlock, .japanese): "立ち往生"
            }
        }
    }

    /// The stations the trains wait at, the most trains first (the lowest
    /// ID on a tie); empty when every one of them waits between stations.
    public let stations: [StationID]
    /// Their names, in the same order.
    public let stationNames: [String]
    /// The waiting trains, in ID order.
    public let waitingTrains: [TrainID]
    /// The trains they wait for that are not themselves waiting here, in ID order.
    public let holders: [TrainID]
    /// How many wait to meet a train coming the other way.
    public let meetCount: Int
    /// How many stand aside.
    public let standAsideCount: Int
    /// How many are deadlocked.
    public let deadlockCount: Int
    /// Whether two or more of them wait for each other in a ring.
    public let isMutual: Bool
    /// The longest wait it is likely to cause, in whole seconds: each train
    /// ahead in the queue adds ``meetSecondsPerTrain`` or
    /// ``standAsideSecondsPerTrain``; a deadlock is ``deadlockWaitSeconds``.
    public let maxEstimatedWaitSeconds: Int
    public let level: Level

    public init(
        stations: [StationID], stationNames: [String], waitingTrains: [TrainID], holders: [TrainID],
        meetCount: Int, standAsideCount: Int, deadlockCount: Int, isMutual: Bool,
        maxEstimatedWaitSeconds: Int, level: Level
    ) {
        self.stations = stations
        self.stationNames = stationNames
        self.waitingTrains = waitingTrains
        self.holders = holders
        self.meetCount = meetCount
        self.standAsideCount = standAsideCount
        self.deadlockCount = deadlockCount
        self.isMutual = isMutual
        self.maxEstimatedWaitSeconds = maxEstimatedWaitSeconds
        self.level = level
    }

    /// How many trains wait here.
    public var waitingTrainCount: Int { waitingTrains.count }

    /// Seconds a meet holds each train queued behind it.
    public static let meetSecondsPerTrain = 180
    /// Seconds a faster train's overtaking holds each train standing aside.
    public static let standAsideSecondsPerTrain = 240
    /// The wait shown for a deadlock: it lasts until the player moves a train.
    public static let deadlockWaitSeconds = 3_600
    /// A wait this long or longer makes a bottleneck at least moderate.
    public static let moderateWaitSeconds = 360
    /// A wait this long or longer makes a bottleneck severe.
    public static let severeWaitSeconds = 600
    /// This many waiting trains or more make a bottleneck severe.
    public static let severeTrainCount = 3

    /// The reasons a bottleneck is made of.
    static let singleTrackReasons: Set<TrafficOverlay.WaitReason> = [.meet, .standAside, .deadlock]

    // MARK: Text

    /// Where it is: the station, "W – E" for two or more, or the line
    /// between stations.
    public func placeText(in language: DisplayLanguage) -> String {
        switch stationNames.count {
        case 0:
            switch language {
            case .english: "Between stations"
            case .traditionalChinese: "站間區間"
            case .japanese: "駅間"
            }
        case 1:
            stationNames[0]
        default:
            stationNames.prefix(2).joined(separator: " – ")
        }
    }

    /// The map's tag: "M · 3 trains waiting · about 6 min".
    public func label(in language: DisplayLanguage) -> String {
        let count = waitingTrainCount
        let place = placeText(in: language)
        if level == .deadlock {
            switch language {
            case .english: return "\(place) · \(count) \(count == 1 ? "train" : "trains") waiting for each other"
            case .traditionalChinese: return "\(place) · \(count) 列互相等待"
            case .japanese: return "\(place) · \(count)本が互いに待機"
            }
        }
        let minutes = Self.minutes(maxEstimatedWaitSeconds)
        switch language {
        case .english: return "\(place) · \(count) \(count == 1 ? "train" : "trains") waiting · about \(minutes) min"
        case .traditionalChinese: return "\(place) · \(count) 列等候 · 約 \(minutes) 分鐘"
        case .japanese: return "\(place) · \(count)本待ち · 約\(minutes)分"
        }
    }

    /// What would help, for the player.
    public func advice(in language: DisplayLanguage) -> String {
        switch level {
        case .deadlock:
            switch language {
            case .english: return "Trains are waiting for each other. Add a passing loop here or double the track, and stagger their times."
            case .traditionalChinese: return "列車互相等待無法前進。請在此增設交會站或改為複線，並錯開時刻。"
            case .japanese: return "列車が互いに待って動けません。ここに行き違い設備を設けるか複線化し、時刻をずらしてください。"
            }
        case .severe:
            switch language {
            case .english: return "Trains queue here to meet. Double the track or add a passing loop between these stations."
            case .traditionalChinese: return "列車在此排隊等交會。請改為複線，或在這幾站之間增設交會站。"
            case .japanese: return "列車がここで行き違いを待って並んでいます。複線化するか、この駅間に行き違い設備を設けてください。"
            }
        case .moderate:
            if standAsideCount > meetCount {
                switch language {
                case .english: return "Slower trains stand aside for long. Stagger their times or add a passing loop."
                case .traditionalChinese: return "慢車待避過久。請錯開時刻或增設待避線。"
                case .japanese: return "遅い列車の待避が長くなっています。時刻をずらすか、待避線を設けてください。"
                }
            }
            switch language {
            case .english: return "Trains wait a while to meet. Stagger their times so they meet without stopping long."
            case .traditionalChinese: return "交會等待稍久。請錯開時刻，讓列車不必久停就能交會。"
            case .japanese: return "行き違い待ちがやや長めです。時刻をずらし、長く停まらずに行き違えるようにしてください。"
            }
        case .low:
            switch language {
            case .english: return "A short wait to meet. No change needed."
            case .traditionalChinese: return "短暫等候交會，不需調整。"
            case .japanese: return "短い行き違い待ちです。変更は不要です。"
            }
        }
    }

    /// Whole minutes for `seconds`, rounded up, at least 1.
    static func minutes(_ seconds: Int) -> Int {
        max(1, (seconds + 59) / 60)
    }

    // MARK: Finding them

    /// The bottlenecks of `overlay`: its single-track waits joined where
    /// one waits for another or where they wait at the same station
    /// (`station(of:)` gives the station a train waits at, if any, and
    /// `name(of:)` a station's name), the worst first, then the most
    /// trains, then the lowest train ID.
    static func detect(
        in overlay: TrafficOverlay,
        station: (TrainID) -> StationID?,
        name: (StationID) -> String
    ) -> [SingleTrackMeetBottleneck] {
        let waits = overlay.waits
            .filter { singleTrackReasons.contains($0.reason) || $0.isDeadlocked }
            .sorted { $0.train < $1.train }
        guard !waits.isEmpty else { return [] }
        var holderOf: [TrainID: TrainID] = [:]
        var reasonOf: [TrainID: TrafficOverlay.WaitReason] = [:]
        var stationOf: [TrainID: StationID] = [:]
        for wait in waits {
            holderOf[wait.train] = wait.holder
            reasonOf[wait.train] = wait.isDeadlocked ? .deadlock : wait.reason
            if let at = station(wait.train) { stationOf[wait.train] = at }
        }

        // Groups: a train and the one it waits for, and trains at one station.
        var parent: [TrainID: TrainID] = [:]
        func root(_ train: TrainID) -> TrainID {
            var train = train
            while let up = parent[train], up != train { train = up }
            return train
        }
        func join(_ a: TrainID, _ b: TrainID) {
            if parent[a] == nil { parent[a] = a }
            if parent[b] == nil { parent[b] = b }
            let (ra, rb) = (root(a), root(b))
            if ra != rb { parent[max(ra, rb)] = min(ra, rb) }
        }
        var firstAt: [StationID: TrainID] = [:]
        for wait in waits {
            join(wait.train, wait.holder)
            if let at = stationOf[wait.train] {
                if let first = firstAt[at] { join(first, wait.train) } else { firstAt[at] = wait.train }
            }
        }

        // The trains ahead of each in its queue; nil in a ring.
        func depth(of train: TrainID) -> Int? {
            var seen: Set<TrainID> = [train]
            var count = 1
            var current = train
            while let holder = holderOf[current] {
                guard holderOf[holder] != nil else { return count }
                guard seen.insert(holder).inserted else { return nil }
                count += 1
                current = holder
            }
            return count
        }
        func isInRing(_ train: TrainID) -> Bool {
            var seen: Set<TrainID> = []
            var current = train
            while let holder = holderOf[current] {
                if holder == train { return true }
                guard seen.insert(holder).inserted else { return false }
                current = holder
            }
            return false
        }

        var groups: [TrainID: [TrainID]] = [:]
        for wait in waits { groups[root(wait.train), default: []].append(wait.train) }

        var found: [SingleTrackMeetBottleneck] = []
        for key in groups.keys.sorted() {
            let trains = groups[key, default: []].sorted()
            let waiting = Set(trains)
            var meet = 0, standAside = 0, deadlocked = 0
            var mutual = false
            var longest = 0
            var stationCounts: [StationID: Int] = [:]
            for train in trains {
                let reason = reasonOf[train] ?? .meet
                switch reason {
                case .deadlock: deadlocked += 1
                case .standAside: standAside += 1
                default: meet += 1
                }
                let ring = isInRing(train)
                mutual = mutual || ring
                let seconds: Int
                if reason == .deadlock || ring {
                    seconds = deadlockWaitSeconds
                } else if let ahead = depth(of: train) {
                    seconds = min(deadlockWaitSeconds, ahead * (reason == .standAside ? standAsideSecondsPerTrain : meetSecondsPerTrain))
                } else {
                    seconds = deadlockWaitSeconds
                }
                longest = max(longest, seconds)
                if let at = stationOf[train] { stationCounts[at, default: 0] += 1 }
            }
            let stations = stationCounts.keys.sorted {
                let (a, b) = (stationCounts[$0, default: 0], stationCounts[$1, default: 0])
                return a != b ? a > b : $0 < $1
            }
            let holders = Set(trains.compactMap { holderOf[$0] }).subtracting(waiting).sorted()
            let level: Level
            if deadlocked > 0 || mutual {
                level = .deadlock
            } else if trains.count >= severeTrainCount || longest >= severeWaitSeconds {
                level = .severe
            } else if trains.count >= 2 || longest >= moderateWaitSeconds {
                level = .moderate
            } else {
                level = .low
            }
            found.append(SingleTrackMeetBottleneck(
                stations: stations, stationNames: stations.map(name), waitingTrains: trains, holders: holders,
                meetCount: meet, standAsideCount: standAside, deadlockCount: deadlocked, isMutual: mutual,
                maxEstimatedWaitSeconds: longest, level: level
            ))
        }
        return found.sorted {
            if $0.level != $1.level { return $0.level > $1.level }
            if $0.waitingTrainCount != $1.waitingTrainCount { return $0.waitingTrainCount > $1.waitingTrainCount }
            return ($0.waitingTrains.first ?? TrainID(rawValue: 0)) < ($1.waitingTrains.first ?? TrainID(rawValue: 0))
        }
    }
}

// MARK: - Track closure on the map

/// What closed track does to the lines on the map (decision 1590), from
/// ``TrackClosureImpact``: how many lines it touches, how many sections
/// between stations it suspends, and what carries their passengers.
public struct TrackClosureOverlayDetail: Equatable, Hashable, Sendable {
    /// What carries the passengers of the suspended sections, best first.
    public enum Replacement: Int, Comparable, Hashable, Sendable, CaseIterable {
        /// No line runs over the closed track.
        case none = 0
        /// Every line keeps running over the other track.
        case parallelTrack = 1
        /// Passengers change to another line round the closure.
        case railDetour = 2
        /// No rail way round: replacement buses (decision 1559's bus bridge).
        case replacementBus = 3

        public static func < (lhs: Replacement, rhs: Replacement) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        /// What it advises, in a few words.
        public func text(in language: DisplayLanguage) -> String {
            switch (self, language) {
            case (.none, .english): "No service affected"
            case (.none, .traditionalChinese): "未影響營運"
            case (.none, .japanese): "運行への影響なし"
            case (.parallelTrack, .english): "Running on the other track"
            case (.parallelTrack, .traditionalChinese): "改走另一股軌道維持運行"
            case (.parallelTrack, .japanese): "単線運転で運行継続"
            case (.railDetour, .english): "Detour by rail advised"
            case (.railDetour, .traditionalChinese): "建議改道轉乘"
            case (.railDetour, .japanese): "振替輸送を推奨"
            case (.replacementBus, .english): "Replacement buses advised"
            case (.replacementBus, .traditionalChinese): "建議接駁巴士"
            case (.replacementBus, .japanese): "代行バスを推奨"
            }
        }
    }

    /// Pieces of track closed.
    public let closedEdgeCount: Int
    /// Pieces of track being closed once their trains have left.
    public let closingEdgeCount: Int
    /// The lines that ran over it, in ID order.
    public let affectedLines: [LineID]
    /// Sections between two stations that lose their direct service.
    public let suspendedSectionCount: Int
    public let replacement: Replacement
    /// The lines passengers can detour by, for ``Replacement/railDetour``.
    public let detourLineNames: [String]
    public let severity: TrackClosureImpact.Severity

    public init(impact: TrackClosureImpact, closedEdgeCount: Int, closingEdgeCount: Int) {
        self.closedEdgeCount = closedEdgeCount
        self.closingEdgeCount = closingEdgeCount
        affectedLines = impact.affectedLines.map(\.id).sorted()
        var sections: Set<[StationID]> = []
        for line in impact.affectedLines {
            for pair in line.brokenStopPairs { sections.insert([min(pair.from, pair.to), max(pair.from, pair.to)]) }
        }
        suspendedSectionCount = sections.count
        severity = impact.severity
        if impact.affectedLines.isEmpty {
            replacement = .none
        } else if !impact.strandedLines.isEmpty {
            replacement = .replacementBus
        } else if impact.affectedLines.allSatisfy({ if case .reroutedOnOwnTrack = $0.status { true } else { false } }) {
            replacement = .parallelTrack
        } else {
            replacement = .railDetour
        }
        detourLineNames = replacement == .railDetour ? impact.suggestedDetourLineNames : []
    }

    public var affectedLineCount: Int { affectedLines.count }

    /// Whether only track being closed is left, none closed yet.
    public var isClosingOnly: Bool { closedEdgeCount == 0 && closingEdgeCount > 0 }

    /// The map's tag: "Section closed · 1 line affected · 2 sections
    /// suspended · Replacement buses advised".
    public func label(in language: DisplayLanguage) -> String {
        ([stateText(in: language)] + details(in: language)).joined(separator: " · ")
    }

    /// "Section closed", or "Section closing" while no track is closed yet.
    public func stateText(in language: DisplayLanguage) -> String {
        switch language {
        case .english: isClosingOnly ? "Section closing" : "Section closed"
        case .traditionalChinese: isClosingOnly ? "區間封鎖準備中" : "區間封鎖中"
        case .japanese: isClosingOnly ? "運転見合わせ予定" : "運転見合わせ中"
        }
    }

    /// The tag without its first words: lines affected, sections
    /// suspended (when any), and what carries their passengers.
    public func details(in language: DisplayLanguage) -> [String] {
        let lines = affectedLineCount, sections = suspendedSectionCount
        var parts: [String] = []
        switch language {
        case .english:
            parts.append("\(lines) \(lines == 1 ? "line" : "lines") affected")
            if sections > 0 { parts.append("\(sections) \(sections == 1 ? "section" : "sections") suspended") }
        case .traditionalChinese:
            parts.append("影響 \(lines) 條路線")
            if sections > 0 { parts.append("暫停 \(sections) 個區間") }
        case .japanese:
            parts.append("\(lines)路線に影響")
            if sections > 0 { parts.append("\(sections)区間運休") }
        }
        parts.append(replacement.text(in: language))
        return parts
    }

    /// Suggested rail detour lines for the overlay card, when available.
    public func detourSummary(in language: DisplayLanguage) -> String? {
        guard !detourLineNames.isEmpty else { return nil }
        switch language {
        case .english: return "Detour via \(detourLineNames.joined(separator: ", "))"
        case .traditionalChinese: return "可改搭 \(detourLineNames.joined(separator: "、"))"
        case .japanese: return "振替候補：\(detourLineNames.joined(separator: "・"))"
        }
    }
}

// MARK: - Summary

/// The traffic overlay's operational summary (decision 1590): its
/// single-track bottlenecks, what closed track does, and one status line.
public struct TrafficOverlayOperationalSummary: Equatable, Hashable, Sendable {
    /// The state of the railway in one word or two.
    public enum Status: Int, Hashable, Sendable, CaseIterable {
        /// Nothing held up.
        case normal
        /// Trains queue on single track.
        case singleTrackQueue
        /// Trains on single track wait for each other.
        case meetDeadlock
        /// Track is closed or being closed.
        case sectionClosure

        /// Which status shows when several apply, the highest: a deadlock,
        /// then closed track, then a queue.
        public var priority: Int {
            switch self {
            case .normal: 0
            case .singleTrackQueue: 1
            case .sectionClosure: 2
            case .meetDeadlock: 3
            }
        }

        public func text(in language: DisplayLanguage) -> String {
            switch (self, language) {
            case (.normal, .english): "Running smoothly"
            case (.normal, .traditionalChinese): "正常順暢"
            case (.normal, .japanese): "平常運転"
            case (.singleTrackQueue, .english): "Single-track queue"
            case (.singleTrackQueue, .traditionalChinese): "單線排隊"
            case (.singleTrackQueue, .japanese): "単線で行き違い待ち"
            case (.meetDeadlock, .english): "Meet deadlock"
            case (.meetDeadlock, .traditionalChinese): "交會死結"
            case (.meetDeadlock, .japanese): "行き違いで立ち往生"
            case (.sectionClosure, .english): "Section closed"
            case (.sectionClosure, .traditionalChinese): "區間封鎖中"
            case (.sectionClosure, .japanese): "運転見合わせ中"
            }
        }
    }

    /// The worst first (see ``SingleTrackMeetBottleneck``).
    public let bottlenecks: [SingleTrackMeetBottleneck]
    /// `nil` with no track closed or being closed.
    public let closure: TrackClosureOverlayDetail?

    public init(bottlenecks: [SingleTrackMeetBottleneck], closure: TrackClosureOverlayDetail?) {
        self.bottlenecks = bottlenecks
        self.closure = closure
    }

    /// The highest status that applies.
    public var status: Status {
        var statuses: [Status] = [.normal]
        if !bottlenecks.isEmpty { statuses.append(.singleTrackQueue) }
        if bottlenecks.contains(where: { $0.level == .deadlock }) { statuses.append(.meetDeadlock) }
        if closure != nil { statuses.append(.sectionClosure) }
        return statuses.max { $0.priority < $1.priority } ?? .normal
    }

    /// Trains held on single track, all bottlenecks together.
    public var waitingTrainCount: Int {
        bottlenecks.reduce(0) { $0 + $1.waitingTrainCount }
    }

    /// The highest-priority bottleneck (`bottlenecks` is sorted worst first).
    public var worstBottleneck: SingleTrackMeetBottleneck? {
        bottlenecks.first
    }

    /// Whether there is an active single-track bottleneck or track closure.
    public var hasNotableDetails: Bool {
        !bottlenecks.isEmpty || closure != nil
    }

    /// The VoiceOver string combining `overlaySummary` (kept first so
    /// movement-authority queries keep matching) with operational status,
    /// worst bottleneck advice and any detour line names.
    public func voiceOverDescription(for overlaySummary: String?, in language: DisplayLanguage) -> String? {
        guard overlaySummary != nil || hasNotableDetails else { return nil }
        var parts: [String] = []
        if let overlaySummary { parts.append(overlaySummary) }
        parts.append(statusLine(in: language))
        if let worst = worstBottleneck {
            parts.append(worst.label(in: language))
            parts.append(worst.advice(in: language))
        }
        if let detour = closure?.detourSummary(in: language) {
            parts.append(detour)
        }
        return parts.joined(separator: " · ")
    }

    /// The status line: the status, then how many bottlenecks and trains
    /// held, then the closure's tag: "Single-track queue · 2 bottlenecks ·
    /// 4 trains waiting".
    public func statusLine(in language: DisplayLanguage) -> String {
        let status = status
        var parts = [status == .sectionClosure ? closure?.stateText(in: language) ?? status.text(in: language) : status.text(in: language)]
        if !bottlenecks.isEmpty {
            let spots = bottlenecks.count, trains = waitingTrainCount
            switch language {
            case .english:
                parts.append("\(spots) \(spots == 1 ? "bottleneck" : "bottlenecks")")
                parts.append("\(trains) \(trains == 1 ? "train" : "trains") waiting")
            case .traditionalChinese:
                parts.append("\(spots) 處瓶頸")
                parts.append("\(trains) 列等候")
            case .japanese:
                parts.append("\(spots)か所で滞留")
                parts.append("\(trains)本待ち")
            }
        }
        if let closure {
            // Under a closure status its first words are already there.
            if status == .sectionClosure {
                parts.append(contentsOf: closure.details(in: language))
            } else {
                parts.append(closure.label(in: language))
            }
        }
        return parts.joined(separator: " · ")
    }
}

extension GameWorld {
    /// The single-track bottlenecks of `overlay`, this world's
    /// ``trafficOverlay()`` (decision 1590), the worst first.
    public func singleTrackMeetBottlenecks(in overlay: TrafficOverlay) -> [SingleTrackMeetBottleneck] {
        SingleTrackMeetBottleneck.detect(in: overlay, station: { id in
            guard let train = self.train(id: id), case .waitingAtStop(let stop, _)? = train.execution,
                  train.timetable.indices.contains(stop) else { return nil }
            return train.timetable[stop].station
        }, name: { stationName($0) })
    }

    /// What closed track and track being closed do to the lines on the map
    /// (decision 1590); `nil` when none is. `lineMap` is passed on to
    /// ``trackClosureImpact(of:lineMap:)``.
    public func trackClosureOverlayDetail(lineMap: LineMap? = nil) -> TrackClosureOverlayDetail? {
        let closed = closedTrack, closing = closingTrack
        guard !closed.isEmpty || !closing.isEmpty else { return nil }
        return TrackClosureOverlayDetail(
            impact: trackClosureImpact(of: closed + closing, lineMap: lineMap),
            closedEdgeCount: closed.count, closingEdgeCount: closing.count
        )
    }

    /// The operational summary of `overlay`, this world's
    /// ``trafficOverlay()`` (decision 1590). Reads the world and changes
    /// nothing.
    public func trafficOverlayOperationalSummary(of overlay: TrafficOverlay, lineMap: LineMap? = nil) -> TrafficOverlayOperationalSummary {
        TrafficOverlayOperationalSummary(
            bottlenecks: singleTrackMeetBottlenecks(in: overlay),
            closure: trackClosureOverlayDetail(lineMap: lineMap)
        )
    }
}
