import Foundation
import GameCore

// Decision 1915: the screens of decision 1885's trip challenge: which trips
// can be driven, what is read on the way, and the card at the end. The
// driving and the marks are ``RunChallengeSession``'s; here is only what the
// app shows of them, and how one screen leads to the next. Nothing reaches
// the world or a save but each stop's own settlement (decision 693), and the
// best results are kept on the device. The owner's references have no
// driving game (decision 686's table).

// MARK: - The best results

/// The best result of each trip, kept on the device beside the player's
/// other choices, never in a save.
public struct ManualDriveChallengeRecords: Equatable, Sendable {
    public struct Best: Codable, Hashable, Comparable, Sendable {
        public let grade: DrivenRun.Grade
        public let score: Int

        public init(grade: DrivenRun.Grade, score: Int) {
            self.grade = grade
            self.score = score
        }

        /// By the grade, then the score.
        public static func < (a: Self, b: Self) -> Bool {
            let order = DrivenRun.Grade.allCases
            let left = order.firstIndex(of: a.grade) ?? order.endIndex, right = order.firstIndex(of: b.grade) ?? order.endIndex
            return left == right ? a.score < b.score : left > right
        }
    }

    static let key = "manualDriveChallenge.best.v1"
    private var bests: [String: Best] = [:]

    public init() {}

    public subscript(trip: String) -> Best? { bests[trip] }

    /// Keeps `result` when it is better than what `trip` has.
    @discardableResult
    mutating func note(_ result: Best, for trip: String) -> Bool {
        if let best = bests[trip], best >= result { return false }
        bests[trip] = result
        return true
    }

    static func load(from defaults: UserDefaults) -> Self {
        var records = Self()
        if let data = defaults.data(forKey: key), let bests = try? JSONDecoder().decode([String: Best].self, from: data) { records.bests = bests }
        return records
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(bests) { defaults.set(data, forKey: Self.key) }
    }

    /// What a trip is kept under: its map, its line, and the calls it makes
    /// first and last, by name, so another game on the same map has it too.
    static func trip(line: String?, stops: [String], in world: GameWorld) -> String {
        [CameraSpotStore.mapKey(for: world), line ?? "", stops.first ?? "", stops.last ?? "", "\(stops.count)"].joined(separator: "|")
    }
}

// MARK: - The trips on offer

/// How much of a trip the player asks for: a whole one is as long as it is
/// on the real line.
public enum ManualDriveChallengeLength: String, CaseIterable, Hashable, Sendable {
    case short, medium, whole

    /// The most calls it makes.
    public var most: Int {
        switch self {
        case .short: 3
        case .medium: 6
        case .whole: .max
        }
    }

    public func text(in language: DisplayLanguage) -> String {
        switch self {
        case .short, .medium: language.text("\(most) stops", "\(most) 站")
        case .whole: language.text("Whole trip", "全程")
        }
    }
}

/// A trip that can be driven now: the rest of the one a train of the line
/// is on.
public struct ManualDriveChallengeOffer: Identifiable, Hashable, Sendable {
    public let train: TrainID
    public let trainName: String
    public let line: LineID?
    /// What its best result is kept under.
    let trip: String
    /// The station it starts from.
    public let origin: String
    /// The calls it makes, in order; two or more.
    public let stops: [String]
    public let metres: Int
    /// When its timetable has it at the last of them.
    public let arrival: GameTime
    /// How long that is from now, in seconds.
    public let seconds: Int
    /// Whether the train is on its way already, and taken over running.
    public let isUnderWay: Bool
    /// Whether it is the train the player follows.
    public let isFollowed: Bool
    public let best: ManualDriveChallengeRecords.Best?

    public var id: TrainID { train }

    /// A leg this short may leave too little of it to be taken over
    /// (``ManualDriveRun/shortestMetres``), which would miss its stop: a
    /// trip on offer ends before one.
    static let shortestLeg = Int(ManualDriveRun.shortestMetres) + 20
    /// The most other trains of the line offered.
    static let mostOthers = 5

    /// "Alpha → Gamma".
    public var routeText: String { "\(origin) → \(stops.last ?? "")" }

    public func stopsText(in language: DisplayLanguage) -> String { language.text("\(stops.count) stops", "停 \(stops.count) 站") }

    /// "16.4 km".
    public var distanceText: String { Map3DDriverHUD.distanceText(Int64(metres)) }

    /// "About 12 min".
    public func durationText(in language: DisplayLanguage) -> String {
        let minutes = max(1, (seconds + 30) / 60)
        return language.text("About \(minutes) min", "約 \(minutes) 分鐘")
    }

    /// The time to keep.
    public func targetText(in language: DisplayLanguage) -> String {
        let clock = arrival.clockText, seconds = Int(DrivenRun.exactLateness / 1_000)
        return language.text("Due \(clock); within \(seconds) s at every stop", "\(clock) 抵達終點，每站誤差 \(seconds) 秒內")
    }

    public func bestText(in language: DisplayLanguage) -> String {
        guard let best else { return language.text("Not driven yet", "還沒開過") }
        return language.text("Best \(best.grade.rawValue), \(best.score) points", "最佳 \(best.grade.rawValue)，\(best.score) 分")
    }

    public func startText(in language: DisplayLanguage) -> String {
        isUnderWay ? language.text("Running now: you take over at once", "行駛中，開始後立刻接手")
            : language.text("At \(origin), waiting to leave", "停在\(origin)，等候發車")
    }
}

extension GameWorld {
    /// The trips that can be driven by hand now on the line of `followed`:
    /// its own first, then those of other trains that go elsewhere, the
    /// ones standing at a stop before the ones on their way.
    func manualDriveChallengeOffers(
        following followed: TrainID, length: ManualDriveChallengeLength, records: ManualDriveChallengeRecords
    ) -> [ManualDriveChallengeOffer] {
        var legs = ChallengeLegs()
        var offers: [ManualDriveChallengeOffer] = []
        var trips: Set<String> = []
        func add(_ id: TrainID) {
            guard let offer = manualDriveChallengeOffer(of: id, followed: id == followed, length: length, records: records, legs: &legs),
                  trips.insert(offer.trip).inserted else { return }
            offers.append(offer)
        }
        add(followed)
        guard let line = assignedLine(of: followed) else { return offers }
        let others = trains.filter { $0.id != followed && assignedLine(of: $0.id) == line }
        func stands(_ train: Train) -> Bool { if case .waitingAtStop? = train.execution { true } else { false } }
        for train in others.filter(stands) + others.filter({ !stands($0) }) {
            guard offers.count(where: { !$0.isFollowed }) < ManualDriveChallengeOffer.mostOthers else { break }
            add(train.id)
        }
        return offers
    }

    private func manualDriveChallengeOffer(
        of id: TrainID, followed: Bool, length: ManualDriveChallengeLength, records: ManualDriveChallengeRecords, legs: inout ChallengeLegs
    ) -> ManualDriveChallengeOffer? {
        guard let train = train(id: id), let execution = train.execution,
              let trip = RunChallengeSession(train: id, in: self, most: length.most) else { return nil }
        let isUnderWay = trip.calls.first.map { execution == .travellingToStop($0.stop, cycle: $0.cycle) } ?? false
        // The call it left, or stands at.
        let count = train.timetable.count
        let from = train.timetable[isUnderWay ? (execution.stop + count - 1) % count : execution.stop].station
        let line = assignedLine(of: id)
        var metres = 0, last = from
        var calls: [RunChallengeSession.Call] = []
        for call in trip.calls {
            let leg = calls.isEmpty && isUnderWay ? map3DMetresToStopAhead(of: id).map { Int($0) } ?? 0
                : legs.metres(from: last, to: call.station, line: line, train: id, in: self)
            guard leg >= (calls.isEmpty && isUnderWay ? 0 : ManualDriveChallengeOffer.shortestLeg) else { break }
            metres += leg
            last = call.station
            calls.append(call)
        }
        guard calls.count > 1, let end = calls.last, let origin = station(id: from)?.name else { return nil }
        let stops = calls.compactMap { station(id: $0.station)?.name }
        guard stops.count == calls.count else { return nil }
        let arrival = GameTime(seconds: train.timetable[end.stop].arrival.seconds + end.cycle * (train.timetablePeriod ?? 0))
        let key = ManualDriveChallengeRecords.trip(line: line.flatMap { self.line(id: $0)?.name }, stops: stops, in: self)
        return ManualDriveChallengeOffer(
            train: id, trainName: train.name, line: line, trip: key, origin: origin, stops: stops, metres: metres, arrival: arrival,
            seconds: Int(max(0, arrival.seconds - clock.now.seconds)), isUnderWay: isUnderWay, isFollowed: followed, best: records[key]
        )
    }
}

/// How far it is from one station to the next along each service's own way,
/// worked out once for all the trips on offer.
private struct ChallengeLegs {
    private struct Pair: Hashable {
        let from: StationID
        let to: StationID
    }

    private struct Service: Hashable {
        let line: LineID
        let pattern: Int?
    }

    private var known: [Service: [Pair: Int]] = [:]

    mutating func metres(from: StationID, to: StationID, line id: LineID?, train: TrainID, in world: GameWorld) -> Int {
        if let id, let line = world.line(id: id) {
            let service = Service(line: id, pattern: line.patterns.firstIndex { $0.trains.contains(train) })
            if known[service] == nil {
                var legs: [Pair: Int] = [:]
                for leg in world.lineJourney(id, pattern: service.pattern)?.legs ?? [] {
                    let pair = Pair(from: line.stops[leg.from], to: line.stops[leg.to]), metres = Int(leg.path.distance / WorldCoordinate.unitsPerMetre)
                    legs[pair] = metres
                    // A ring's journey is one way round only.
                    let back = Pair(from: pair.to, to: pair.from)
                    if legs[back] == nil { legs[back] = metres }
                }
                known[service] = legs
            }
            if let metres = known[service]?[Pair(from: from, to: to)] { return metres }
        }
        // No line, or none that calls so: as the crow flies.
        guard let a = world.station(id: from)?.point, let b = world.station(id: to)?.point else { return 0 }
        let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
        return Int((dx * dx + dy * dy).squareRoot() / Double(WorldCoordinate.unitsPerMetre))
    }
}

// MARK: - On the way

/// What the capsule at the top shows of the trip being driven: whole
/// figures, so it is told only when one of them changes.
public struct ManualDriveChallengeHUD: Hashable, Sendable {
    /// Where the head is against the stopping point.
    public enum Zone: Hashable, Sendable {
        case away
        /// Within ``zoneMetres`` of it, either side.
        case near
        /// Within ``ManualDrive/exactMetres``.
        case exact
    }

    public static let zoneMetres = 5.0

    /// The call driven to, or waited to leave for, counted from 1.
    public let number: Int
    public let count: Int
    public let station: String?
    public let isDriving: Bool
    /// Tenths of a metre to the stopping point: whole metres until the last
    /// ten, tens of metres over a kilometre; `nil` while waiting.
    public let remainingTenths: Int?
    /// Whole seconds until the timetable's arrival (negative: late), or
    /// until its departure while waiting; `nil` when there is none.
    public let seconds: Int?
    /// km/h.
    public let limit: Int?
    public let isOverspeed: Bool
    public let zone: Zone
    /// The stop made last.
    public let last: RunChallengeStop?
    public let lastStation: String?

    init(trip: RunChallengeSession, in world: GameWorld) {
        let reading = trip.reading
        number = reading.number
        count = reading.count
        station = reading.next.flatMap { world.station(id: $0)?.name }
        last = reading.last
        lastStation = reading.last.flatMap { world.station(id: $0.call.station)?.name }
        guard trip.phase == .driving, let drive = trip.drive else {
            isDriving = false
            remainingTenths = nil
            limit = nil
            isOverspeed = false
            zone = .away
            // The train stands at the call before the next one.
            if let train = world.train(id: trip.train), case .waitingAtStop(let stop, let cycle)? = train.execution {
                seconds = Int(train.timetable[stop].departure.seconds + cycle * (train.timetablePeriod ?? 0) - world.clock.now.seconds)
            } else {
                seconds = nil
            }
            return
        }
        isDriving = true
        let remaining = drive.remaining, tenths = Int((remaining * 10).rounded())
        remainingTenths = abs(tenths) < 100 ? tenths : remaining < 1_000 ? Int(remaining.rounded()) * 10 : Int((remaining / 10).rounded()) * 100
        seconds = Int((-drive.lateness).rounded(.up))
        limit = drive.reading.limit
        isOverspeed = drive.isOverspeed
        zone = abs(remaining) <= ManualDrive.exactMetres ? .exact : abs(remaining) <= Self.zoneMetres ? .near : .away
    }

    /// "3/8".
    public var numberText: String { "\(number)/\(count)" }

    /// "1,240 m", "8.4 m", "1.2 m past".
    public func distanceText(in language: DisplayLanguage) -> String? {
        guard let tenths = remainingTenths else { return nil }
        if tenths < 0 {
            let past = ManualDrive.metresText(tenths: -tenths)
            return language.text("\(past) past", "超過 \(past)")
        }
        return tenths < 100 ? ManualDrive.metresText(tenths: tenths) : "\(StationOperations.grouped(Int64(tenths / 10))) m"
    }

    /// "Due in 1:05", "On time", "Late 0:12"; before the train leaves,
    /// "Leaves in 0:25" or "Waiting to leave".
    public func timeText(in language: DisplayLanguage) -> String {
        guard isDriving else {
            guard let seconds, seconds > 0 else { return language.text("Waiting to leave", "等候發車") }
            let clock = Self.clock(seconds)
            return language.text("Leaves in \(clock)", "\(clock) 後發車")
        }
        let seconds = seconds ?? 0
        if seconds > 0 {
            let clock = Self.clock(seconds)
            return language.text("Due in \(clock)", "\(clock) 後應到站")
        }
        if !isLate { return language.text("On time", "準點") }
        let clock = Self.clock(-seconds)
        return language.text("Late \(clock)", "晚 \(clock)")
    }

    /// Past what still counts as on time.
    public var isLate: Bool { isDriving && (seconds ?? 0) < -Int(DrivenRun.exactLateness / 1_000) }

    static func clock(_ seconds: Int) -> String { "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)" }

    public func limitText(in language: DisplayLanguage) -> String? { limit.map { language.text("Limit \($0)", "限速 \($0)") } }

    /// What stands in the limit's place at the stopping point.
    public func zoneText(in language: DisplayLanguage) -> String? {
        switch zone {
        case .away: nil
        case .near: language.text("Stopping zone ±\(Int(Self.zoneMetres)) m", "停準區 ±\(Int(Self.zoneMetres)) m")
        case .exact: language.text("On the mark", "正對停車點")
        }
    }

    /// The stop made last, while the next departure is waited for.
    public func lastText(in language: DisplayLanguage) -> String? {
        guard !isDriving, let last, let lastStation else { return nil }
        let row = ManualDriveChallengeCard.Row(last, station: lastStation)
        return "\(lastStation) \(row.resultText(in: language))"
    }

    public func label(in language: DisplayLanguage) -> String {
        let stop = station.map { language.text("Stop \(number) of \(count): \($0)", "第 \(number) 站，共 \(count) 站：\($0)") }
        return [stop, lastText(in: language), distanceText(in: language), timeText(in: language), limitText(in: language), zoneText(in: language)]
            .compactMap { $0 }.joined(separator: language.text(", ", "，"))
    }
}

// MARK: - The card at the end

/// What the card says of a trip driven, stop by stop.
public struct ManualDriveChallengeCard: Hashable, Sendable {
    public struct Row: Identifiable, Hashable, Sendable {
        public let stop: RunChallengeStop
        public let station: String

        init(_ stop: RunChallengeStop, station: String) {
            self.stop = stop
            self.station = station
        }

        /// A ring's trip may call at one station twice.
        public var id: RunChallengeSession.Call { stop.call }

        /// What the seconds over a limit took off.
        var overspeedLoss: Int {
            guard let run = stop.run, !stop.isMissed else { return 0 }
            return Int(min((run.overspeed * DrivenRun.overspeedMarksPerSecond + 500) / 1_000, Int64(DrivenRun.handlingMarks)))
        }

        /// What braking hard did, and the emergency brake.
        var brakeLoss: Int {
            guard !stop.isMissed else { return 0 }
            return DrivenRun.handlingMarks - stop.marks.handling - overspeedLoss + stop.events.hardBrakes * RunChallengeStop.hardBrakeCost
        }

        var protectionLoss: Int { stop.isMissed ? 0 : stop.events.protections * RunChallengeStop.protectionCost }
        var slipLoss: Int { stop.isMissed ? 0 : (stop.events.spins + stop.events.slides) * RunChallengeStop.slipCost }

        /// "0.32 m short".
        public func placeText(in language: DisplayLanguage) -> String {
            guard let centimetres = stop.offsetCentimetres else { return language.text("Missed", "沒停到") }
            let cents = abs(centimetres) % 100, metres = "\(abs(centimetres) / 100)." + (cents < 10 ? "0" : "") + "\(cents) m"
            return centimetres == 0 ? metres : centimetres < 0 ? language.text("\(metres) short", "未到 \(metres)") : language.text("\(metres) past", "超過 \(metres)")
        }

        /// "On time", or by how much not.
        public func timeText(in language: DisplayLanguage) -> String? {
            guard let seconds = stop.latenessSeconds else { return nil }
            return Map3DDriverHUD.latenessText(stop.punctuality == .onTime ? 0 : Int64(seconds), in: language)
        }

        /// "0.32 m short · On time · 96 points".
        public func resultText(in language: DisplayLanguage) -> String {
            [placeText(in: language), timeText(in: language), ManualDrive.marksText(stop.score, in: language)].compactMap { $0 }.joined(separator: " · ")
        }

        /// What was taken off, and for what; `nil` for nothing.
        public func lossText(in language: DisplayLanguage) -> String? {
            let losses = Loss.allCases.compactMap { loss in loss.of(self) > 0 ? "\(loss.text(in: language)) −\(loss.of(self))" : nil }
            return losses.isEmpty ? nil : losses.joined(separator: " · ")
        }
    }

    /// What marks are taken off for.
    public enum Loss: CaseIterable, Hashable, Sendable {
        case overspeed, brake, protection, slip

        func of(_ row: Row) -> Int {
            switch self {
            case .overspeed: row.overspeedLoss
            case .brake: row.brakeLoss
            case .protection: row.protectionLoss
            case .slip: row.slipLoss
            }
        }

        public func text(in language: DisplayLanguage) -> String {
            switch self {
            case .overspeed: language.text("Over the limit", "超速")
            case .brake: language.text("Hard braking", "急煞")
            case .protection: language.text("ATS-P braked", "ATS-P 煞車")
            case .slip: language.text("Wheels slipped", "空轉滑走")
            }
        }
    }

    public let line: LineID?
    public let route: String
    public let score: Int
    public let grade: DrivenRun.Grade?
    public let planned: Int
    public let rows: [Row]
    public let end: RunChallengeSession.End
    let limits: [RunChallengeScorecard.Limit]
    /// Whether it beat the best kept of the trip.
    public let isBest: Bool

    init(_ card: RunChallengeScorecard, of trip: ManualDriveChallengeUIState.Trip, end: RunChallengeSession.End, isBest: Bool, in world: GameWorld) {
        line = trip.line
        route = trip.route
        score = card.score
        grade = card.grade
        planned = card.planned
        rows = card.stops.map { Row($0, station: world.station(id: $0.call.station)?.name ?? "") }
        self.end = end
        limits = card.limits
        self.isBest = isBest
    }

    public func loss(_ loss: Loss) -> Int { rows.reduce(0) { $0 + loss.of($1) } }

    public func title(in language: DisplayLanguage) -> String {
        switch end {
        case .completed: language.text("Trip Report", "運轉成績單")
        case .abandoned: language.text("Challenge Given Up", "挑戰已放棄")
        case .handedBack: language.text("The Train Was Taken Back", "列車已由班表接回")
        }
    }

    /// "On time at 7 of 8 stops (87%)".
    public func punctualityText(in language: DisplayLanguage) -> String {
        let made = rows.count { $0.stop.punctuality == .onTime }, count = rows.count
        let percent = count == 0 ? 0 : made * 100 / count
        return language.text("On time at \(made) of \(count) stops (\(percent)%)", "準點 \(made)/\(count) 站（\(percent)%）")
    }

    /// How far off the stops made were, on average.
    public func accuracyText(in language: DisplayLanguage) -> String? {
        let offsets = rows.compactMap(\.stop.offsetCentimetres).map(abs)
        guard !offsets.isEmpty else { return nil }
        let average = (offsets.reduce(0, +) + offsets.count / 2) / offsets.count, cents = average % 100
        let metres = "\(average / 100)." + (cents < 10 ? "0" : "") + "\(cents) m"
        return language.text("\(metres) off the mark on average", "平均差 \(metres)")
    }

    /// Why it is no better, and how it ended.
    public func notes(in language: DisplayLanguage) -> [String] {
        var notes = limits.map { limit in
            switch limit {
            case .missedStop: language.text("A stop was missed: no better than C.", "有站沒停到，最高 C。")
            case .protection: language.text("ATS-P took the brake: no better than A.", "ATS-P 介入過，最高 A。")
            case .unprotected: language.text("Driven without ATS-P: no better than A.", "有一段沒開 ATS-P，最高 A。")
            }
        }
        if rows.contains(where: { $0.stop.run?.assisted == true }) { notes.append(Self.assistNote(in: language)) }
        if end != .completed { notes = [language.text("\(rows.count) of \(planned) stops driven, so no grade.", "開了 \(rows.count)/\(planned) 站，沒有評級。")] }
        return notes
    }

    /// What the stopping assist costs, said before the trip and after it.
    public static func assistNote(in language: DisplayLanguage) -> String {
        let marks = DrivenRun.assistedBonusMarks
        return language.text("A stop made with the stopping assist earns \(marks) points at most.", "用停車輔助停的站最多 \(marks) 分。")
    }
}

// MARK: - From one screen to the next

/// Where the player is in a trip challenge: choosing a trip, driving it, or
/// reading its card. It changes only between them; the figures on the way
/// are ``ManualDriveChallengeHUD``'s.
public struct ManualDriveChallengeUIState: Equatable, Sendable {
    /// The trip being driven.
    struct Trip: Equatable, Sendable {
        let key: String
        let line: LineID?
        let route: String
    }

    public enum Stage: Equatable, Sendable {
        case choosing([ManualDriveChallengeOffer])
        case running
        case finished(ManualDriveChallengeCard)
    }

    /// A sheet over the 3D map.
    public enum Sheet: String, Identifiable, Sendable {
        case trips, card
        public var id: String { rawValue }
    }

    public internal(set) var stage: Stage
    public internal(set) var length: ManualDriveChallengeLength = .short
    /// Whether the player is asked if the trip is to be given up.
    public internal(set) var asksToGiveUp = false
    /// Whether the card is up: a trip driven to its end shows the train at
    /// its stop first.
    public internal(set) var showsCard = false
    /// Whether the game was paused for a sheet, to run on after it.
    var pauses = false
    var trip: Trip?

    init(_ stage: Stage) { self.stage = stage }

    public var isRunning: Bool { stage == .running }

    public var card: ManualDriveChallengeCard? { if case .finished(let card) = stage { card } else { nil } }

    public var offers: [ManualDriveChallengeOffer] { if case .choosing(let offers) = stage { offers } else { [] } }

    public var sheet: Sheet? {
        switch stage {
        case .choosing: .trips
        case .running: nil
        case .finished: showsCard ? .card : nil
        }
    }

    /// How long the train is looked at before the card comes up, in seconds.
    public static let lookSeconds = 2.5

    public static func title(in language: DisplayLanguage) -> String { language.text("Trip Challenge", "連跑挑戰") }
    public static func hint(in language: DisplayLanguage) -> String {
        language.text("Drive several stops in a row and get a grade for the whole trip.", "連續開好幾站，整趟給一個評級。")
    }
    public static func emptyTitle(in language: DisplayLanguage) -> String { language.text("No Trip Right Now", "現在沒有班次可以挑戰") }
    public static func emptyText(in language: DisplayLanguage) -> String {
        language.text("This line's trains have fewer than two stops left. Try again once one has turned round.", "這條路線的列車剩不到兩站，等列車折返後再來。")
    }
}

// MARK: - The session

extension ManualDriveRun {
    /// Moves the drive: the challenge's own while one is on, which then has
    /// every step of it.
    mutating func move(_ alone: (inout ManualDrive) -> Void, _ trip: (inout RunChallengeSession) -> Void) {
        guard driving != nil else { return }
        guard challenge != nil else { return alone(&driving!.drive) }
        trip(&challenge!)
        if let drive = challenge?.drive { driving!.drive = drive }
    }

    /// The challenge's next run, once the timetable's train has left for
    /// it: `true` when it was taken over.
    mutating func departOnChallenge(with found: Train, in world: GameWorld) -> Bool {
        guard let taken = challenge?.takeOver(in: world, assists: assists, protects: protects), let drive = challenge?.drive,
              let departure = found.times?.departure else { return false }
        driving = (taken.track, drive, taken.length)
        leg = .init(trainID: train, legSequence: shift.legCount + 1, legStartTick: departure.seconds)
        settled = false
        signalRead = world.clock.now
        return true
    }
}

extension GameSession {
    /// Where the best results are kept; the tests keep them elsewhere.
    static var manualDriveChallengeDefaults: UserDefaults = .standard

    /// Opens the list of trips, the game waiting meanwhile. Nothing while
    /// a trip is being driven.
    public func openManualDriveChallenges() {
        guard manualDriveChallenge == nil, let id = followedTrainID else { return }
        var state = ManualDriveChallengeUIState(.choosing([]))
        state.pauses = pauseForChallenge()
        state.stage = .choosing(challengeOffers(following: id, length: state.length))
        manualDriveChallenge = state
    }

    public func setManualDriveChallengeLength(_ length: ManualDriveChallengeLength) {
        guard case .choosing? = manualDriveChallenge?.stage, let id = followedTrainID, manualDriveChallenge?.length != length else { return }
        manualDriveChallenge?.length = length
        manualDriveChallenge?.stage = .choosing(challengeOffers(following: id, length: length))
    }

    private func challengeOffers(following id: TrainID, length: ManualDriveChallengeLength) -> [ManualDriveChallengeOffer] {
        world.manualDriveChallengeOffers(following: id, length: length, records: .load(from: Self.manualDriveChallengeDefaults))
    }

    /// Closes the list with nothing chosen.
    public func closeManualDriveChallenges() {
        if case .choosing? = manualDriveChallenge?.stage { dropManualDriveChallenge() }
    }

    /// Starts `offer`'s trip, going over to its train.
    public func startManualDriveChallenge(_ offer: ManualDriveChallengeOffer, assist: Bool) {
        guard case .choosing? = manualDriveChallenge?.stage, let length = manualDriveChallenge?.length else { return }
        startChallenge(offer, length: length, assist: assist)
    }

    /// The same train's next trip, as long as the one just driven; the
    /// list of trips when it has none.
    public func repeatManualDriveChallenge(assist: Bool) {
        guard case .finished? = manualDriveChallenge?.stage, let id = followedTrainID, let length = manualDriveChallenge?.length else { return }
        if let offer = challengeOffers(following: id, length: length).first(where: \.isFollowed) {
            startChallenge(offer, length: length, assist: assist)
        } else {
            let pauses = manualDriveChallenge?.pauses ?? false
            endChallengeRun()
            var state = ManualDriveChallengeUIState(.choosing(challengeOffers(following: id, length: length)))
            state.length = length
            state.pauses = pauses
            manualDriveChallenge = state
        }
    }

    private func startChallenge(_ offer: ManualDriveChallengeOffer, length: ManualDriveChallengeLength, assist: Bool) {
        guard let trip = RunChallengeSession(train: offer.train, in: world, most: offer.stops.count) else { return }
        endManualDrive()
        if followedTrainID != offer.train { followTrain(offer.train) }
        guard followedTrainID == offer.train else { return }
        if world.clock.runningSpeed.tenthsPerTick > Map3DFollowSpeed.driving.tenthsPerTick { setRunningSpeed(Map3DFollowSpeed.driving) }
        var state = ManualDriveChallengeUIState(.running)
        state.length = length
        state.trip = .init(key: offer.trip, line: offer.line, route: offer.routeText)
        manualDriveChallenge = state
        var run = ManualDriveRun(train: offer.train, line: world.assignedLine(of: offer.train), lineCheckedAt: commandRevision, assists: assist, protects: true)
        run.challenge = trip
        beginManualDrive(run)
    }

    /// The heading's button: gives the handle back, or, on a trip being
    /// driven, asks first, and at its end brings the card up at once.
    public func leaveManualDrive() {
        if manualDriveChallenge?.card != nil { return showManualDriveChallengeCard() }
        guard manualDriveChallenge?.isRunning == true else { return endManualDrive() }
        manualDriveChallenge?.pauses = pauseForChallenge()
        manualDriveChallenge?.asksToGiveUp = true
    }

    public func keepManualDriveChallenge() {
        guard manualDriveChallenge?.asksToGiveUp == true else { return }
        manualDriveChallenge?.asksToGiveUp = false
        resumeAfterChallenge()
    }

    /// The trip is given up; the train stays in the player's hands. The
    /// stops already made are shown.
    public func giveUpManualDriveChallenge() {
        guard manualDriveChallenge?.isRunning == true, var trip = manualDriveRun?.challenge else { return }
        manualDriveChallenge?.asksToGiveUp = false
        trip.abandon()
        finishChallenge(trip)
    }

    public func showManualDriveChallengeCard() {
        guard manualDriveChallenge?.card != nil, manualDriveChallenge?.showsCard == false else { return }
        manualDriveChallenge?.showsCard = true
        if pauseForChallenge() { manualDriveChallenge?.pauses = true }
    }

    /// From the card back to driving freely: on to the next stop, or on
    /// from where the trip was given up; the handle is given back when
    /// there is nowhere to go on to.
    public func leaveManualDriveChallengeCard() {
        guard manualDriveChallenge?.card != nil else { return }
        dropManualDriveChallenge()
        if manualDrivePhase == .over, !continueManualDrive() { endManualDrive() }
    }

    /// Once each step of a run on a challenge: goes on to the next leg by
    /// itself, and puts the card up after the last.
    func stepManualDriveChallenge() {
        guard var run = manualDriveRun, let trip = run.challenge else { return }
        if run.driving?.drive.isOver == true, trip.end == nil {
            run.heldStop = run.placement
            run.driving = nil
            manualDriveRun = run
            manualDriveSettlement = nil
            manualDriveHeading = ManualDrive.Heading(world.map3DDriverHUD(of: run.train, in: language))
        }
        let hud = ManualDriveChallengeHUD(trip: trip, in: world)
        if manualDriveChallengeHUD != hud { manualDriveChallengeHUD = hud }
        if trip.end != nil { finishChallenge(trip) }
    }

    /// The timetable takes the train back: with stops made, their card.
    func handBackManualDrive() {
        guard var trip = manualDriveRun?.challenge, var state = manualDriveChallenge, state.isRunning, !trip.stops.isEmpty else { return endManualDrive() }
        trip.handBack()
        state.stage = .finished(card(of: trip, state: state))
        state.showsCard = true
        state.asksToGiveUp = false
        state.pauses = pauseForChallenge() || state.pauses
        // Ending the drive would drop the challenge, card and all.
        endChallengeRun()
        manualDriveChallenge = nil
        endManualDrive()
        manualDriveChallenge = state
    }

    private func finishChallenge(_ trip: RunChallengeSession) {
        guard let state = manualDriveChallenge, state.isRunning else { return }
        // Nothing driven, nothing to show.
        guard !trip.stops.isEmpty else {
            dropManualDriveChallenge()
            if trip.end == .handedBack { endManualDrive() }
            return
        }
        manualDriveChallenge?.stage = .finished(card(of: trip, state: state))
        manualDriveChallenge?.asksToGiveUp = false
        manualDriveRun?.challenge = nil
        manualDriveChallengeHUD = nil
        // Standing at the last stop, the train is looked at first.
        if manualDriveRun?.driving?.drive.isOver != true { showManualDriveChallengeCard() }
    }

    private func card(of trip: RunChallengeSession, state: ManualDriveChallengeUIState) -> ManualDriveChallengeCard {
        let scorecard = trip.scorecard
        let about = state.trip ?? .init(key: "", line: nil, route: "")
        var isBest = false
        if let grade = scorecard.grade {
            var records = ManualDriveChallengeRecords.load(from: Self.manualDriveChallengeDefaults)
            isBest = records.note(.init(grade: grade, score: scorecard.score), for: about.key)
            if isBest { records.save(to: Self.manualDriveChallengeDefaults) }
        }
        return ManualDriveChallengeCard(scorecard, of: about, end: trip.end ?? .handedBack, isBest: isBest, in: world)
    }

    /// Puts the challenge away; the drive itself goes on.
    func dropManualDriveChallenge() {
        guard manualDriveChallenge != nil else { return }
        resumeAfterChallenge()
        manualDriveChallenge = nil
        endChallengeRun()
    }

    private func endChallengeRun() {
        manualDriveRun?.challenge = nil
        manualDriveChallengeHUD = nil
    }

    /// Pauses a running game for a sheet; `true` when it did.
    private func pauseForChallenge() -> Bool {
        guard !world.clock.isPaused else { return false }
        pauseForEvent()
        return true
    }

    private func resumeAfterChallenge() {
        guard manualDriveChallenge?.pauses == true else { return }
        manualDriveChallenge?.pauses = false
        keepPlaying()
    }
}
