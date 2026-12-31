import Foundation
import GameCore

// The timelapse's player (decision 1916) over the record and the film of
// decision 1886: what is played, where along the calendar it stands, what
// the card beside it says and where the map is framed. Worked out here, so
// Linux tests can check it; the app only draws it (`TimelapsePlayerView`).
//
// - ``TimelapseHistory``: what is played: the record kept beside the save
//   and, for the days before it (or without one), the days the company's
//   books give for what still stands.
// - ``TimelapseBookmark``: a day worth jumping to.
// - ``NetworkTimelapsePlayerState``: playing, dragging, speed and the clean
//   view.
// - ``TimelapsePlayerLayout``: how much of the screen the card and the
//   controls may take.

// MARK: - What is played

/// A network's growth from the game's first day to today.
///
/// Every track, station and train a managed company bought is in its books
/// with the time it was bought (``AssetRecord/acquired``), and a real line
/// with its day (``LineAcquisition/day``). From those the days before the
/// record began are drawn: only what still stands today, since a line or a
/// train that is gone left the books with it. Free play keeps no books, so
/// a network built in it has no history to play.
public struct TimelapseHistory: Sendable {
    public let timelapse: NetworkTimelapse
    /// The day a line first had two tracks for most of its way.
    let doubleTrackDay: Int64?
    /// The day the first real line was bought.
    let purchaseDay: Int64?
    /// The first day the riders are known for; `nil` when they never are.
    let ridersKnownFrom: Int64?
    /// When each train now on a line came to it, ascending; `nil` when that
    /// is not known of every one.
    private let trainDays: [Int64]?
    private let trainsToday: Int
    private let today: Int64

    /// How much longer than the line its track is when most of it is
    /// double: 1 is a single track, 2 a double one all the way.
    static let doubleTrackShare = 1.5
    /// The most days sampled only because time went by, however long the
    /// game is.
    static let mostIdleSamples: Int64 = 120

    /// The history of `world`, with the frames of `record`, the record kept
    /// beside its save, from the day that began. On a large network too slow
    /// for the main actor.
    public init(world: GameWorld, record: NetworkTimelapse = NetworkTimelapse()) {
        let today = max(0, GameDate.floorDivide(world.clock.now.seconds, GameTime.secondsPerDay))
        let books = Books(world: world, today: today)
        let rebuilt = Self.rebuilt(world, books: books, today: today)
        let recorded = record.frames.filter { $0.day <= today }
        if let first = recorded.first, let last = recorded.last {
            let frames = rebuilt.frames.filter { $0.day < first.day } + recorded + rebuilt.frames.suffix(1).filter { $0.day > last.day }
            timelapse = NetworkTimelapse(frames: TimelapseCapturePolicy.standard.thinned(frames))
        } else {
            timelapse = NetworkTimelapse(frames: rebuilt.frames)
        }
        doubleTrackDay = rebuilt.doubleTrackDay
        purchaseDay = books.purchases.values.min()
        ridersKnownFrom = [books.ridersKnownFrom, recorded.first?.day].compactMap { $0 }.min()
        trainDays = books.trainDays
        trainsToday = books.trainsToday
        self.today = today
    }

    /// The trains on the company's lines on `day`; `nil` when not known.
    func trains(on day: Int64) -> Int? {
        guard day < today else { return trainsToday }
        return trainDays?.count { $0 <= day }
    }

    // MARK: The books

    /// The days `world`'s books give, none after today.
    private struct Books {
        let tracks: [Int: Int64]
        let stations: [Int: Int64]
        /// The real lines bought, by the line each runs as.
        let purchases: [LineID: Int64]
        /// The lines drawn, as ``NetworkTimelapse/capture(_:lines:policy:)``
        /// picks them, and the day each is drawn from.
        let lines: [(id: LineID, day: Int64)]
        let trainDays: [Int64]?
        let trainsToday: Int
        let ridersKnownFrom: Int64?

        /// Whether anything has a day of its own.
        var isDated: Bool { !tracks.isEmpty || !stations.isEmpty || !purchases.isEmpty }

        init(world: GameWorld, today: Int64) {
            var tracks: [Int: Int64] = [:], stations: [Int: Int64] = [:], trains: [Int: Int64] = [:]
            for asset in world.accounts.assets {
                let day = min(max(0, asset.acquired.date.day), today)
                switch asset.kind {
                case .track: tracks[asset.owner] = min(tracks[asset.owner] ?? day, day)
                case .station: stations[asset.owner] = min(stations[asset.owner] ?? day, day)
                case .train: trains[asset.owner] = min(trains[asset.owner] ?? day, day)
                default: break
                }
            }
            var purchases: [LineID: Int64] = [:]
            for bought in world.acquisitions {
                if let line = bought.line { purchases[line] = min(max(0, bought.day), today) }
            }
            self.tracks = tracks
            self.stations = stations
            self.purchases = purchases
            let lines: [(id: LineID, day: Int64)] = world.lines.compactMap { line in
                if let day = purchases[line.id] { return (line.id, day) }
                guard line.hasRun else { return nil }
                // A line of the player's own runs once it has two stations.
                let stops = Set(line.stops).map { stations[$0.rawValue] ?? 0 }.sorted()
                return (line.id, stops.count > 1 ? stops[1] : stops.first ?? 0)
            }
            self.lines = lines
            let lineDays = Dictionary(uniqueKeysWithValues: lines.map { ($0.id, $0.day) })
            // A train is on its line from the later of the two days.
            var trainDays: [TrainID: Int64] = [:]
            var isKnown = true
            for line in world.lines {
                for train in line.assignedTrains {
                    guard let day = trains[train.rawValue] ?? purchases[line.id] else {
                        isKnown = false
                        continue
                    }
                    trainDays[train] = max(day, lineDays[line.id] ?? today)
                }
            }
            self.trainDays = isKnown ? trainDays.values.sorted() : nil
            trainsToday = Set(world.lines.flatMap(\.assignedTrains)).count
            // The accounts keep the riders of the last two years.
            ridersKnownFrom = world.accounts.days.isEmpty ? nil : max(0, today - Int64(CompanyAccounts.keptDays) + 2)
        }
    }

    /// The frames the books give, and the day a line first ran on double
    /// track. Only today's when the books give no days.
    private static func rebuilt(
        _ world: GameWorld, books: Books, today: Int64
    ) -> (frames: [TimelapseFrame], doubleTrackDay: Int64?) {
        // Each line's track, and the days it grew.
        let lineDays = Dictionary(uniqueKeysWithValues: books.lines.map { ($0.id, $0.day) })
        var track: [LineID: [(day: Int64, stretch: LineMap.Stretch)]] = [:]
        for stretch in LineMap(world: world).stretches {
            guard let opened = lineDays[stretch.line], case .edge(let number) = stretch.edge else { continue }
            let laid = books.tracks[number] ?? books.purchases[stretch.line] ?? 0
            track[stretch.line, default: []].append((max(laid, opened), stretch))
        }
        let beside = idleTrack(beside: track, in: world, books: books)
        let colors = Dictionary(uniqueKeysWithValues: world.lines.map { ($0.id, $0.color) })

        // What the frames say, thinned before any shape is worked out.
        var days: Set<Int64> = [today]
        if books.isDated {
            days.formUnion(stride(from: 0, to: today, by: Int(max(TimelapseCapturePolicy.standard.interval, today / mostIdleSamples))))
            days.formUnion(books.stations.values)
            days.formUnion(track.values.joined().map(\.day))
            days.formUnion(beside.values.flatMap(\.keys))
            days.formUnion(lineDays.values)
        }
        let stationDays = world.stations.map { books.stations[$0.id.rawValue] ?? 0 }.sorted()
        let riders = Dictionary(world.accounts.days.map { ($0.day, min($0.fareTrips, NetworkTimelapse.mostRiders)) }, uniquingKeysWith: { $1 })
        let riderDays = riders.keys.sorted()
        var frames: [TimelapseFrame] = []
        var total: Int64 = 0, nextRiders = 0, nextStation = 0
        for day in days.sorted() {
            let before = total
            while nextRiders < riderDays.count, riderDays[nextRiders] < day {
                total = min(total + (riders[riderDays[nextRiders]] ?? 0), NetworkTimelapse.mostRiders)
                nextRiders += 1
            }
            while nextStation < stationDays.count, stationDays[nextStation] <= day { nextStation += 1 }
            var milestones: [TimelapseMilestone] = []
            if !frames.isEmpty {
                milestones = books.lines.filter { $0.day == day }.map { books.purchases[$0.id] == nil ? .opened($0.id) : .bought($0.id) }
                if let reached = TimelapseMilestone.riders(reachedBy: total), reached > before { milestones.append(.riders(reached)) }
            }
            frames.append(TimelapseFrame(
                day: day, stations: nextStation, dailyRiders: riders[day - 1] ?? 0, totalRiders: total, lines: [], milestones: milestones
            ))
        }
        frames = TimelapseCapturePolicy.standard.thinned(frames)

        // The lines of each frame: only those that grew since the last are
        // worked out again.
        var drawn: [LineID: TimelapseLine] = [:]
        var doubleTrackDay: Int64?
        var last: Int64 = -1
        let full = frames.map { frame in
            let grown = track.filter { $0.value.contains { $0.day > last && $0.day <= frame.day } }.keys.sorted()
            last = frame.day
            if !grown.isEmpty {
                let laid = grown.flatMap { line in (track[line] ?? []).filter { $0.day <= frame.day }.map(\.stretch) }
                let shapes = TimelapseGeometry.paths(of: LineMap(stretches: laid), in: world)
                for line in grown {
                    guard let paths = shapes[line] else { continue }
                    drawn[line] = TimelapseLine(id: line, color: colors[line] ?? nil, paths: paths)
                }
            }
            if doubleTrackDay == nil {
                let isDouble = drawn.values.contains { line in
                    let route = line.paths.reduce(0) { $0 + TimelapseGeometry.length($1) }
                    let own = (track[line.id] ?? []).reduce(0) { $0 + ($1.day <= frame.day ? Double($1.stretch.end - $1.stretch.start) : 0) }
                    let idle = (beside[line.id] ?? [:]).reduce(0) { $0 + ($1.key <= frame.day ? $1.value : 0) }
                    return own + idle >= doubleTrackShare * route
                }
                if isDouble { doubleTrackDay = frame.day }
            }
            return TimelapseFrame(
                day: frame.day, stations: frame.stations, dailyRiders: frame.dailyRiders, totalRiders: frame.totalRiders,
                lines: drawn.values.sorted { $0.id < $1.id }, milestones: frame.milestones
            )
        }
        return (full, doubleTrackDay)
    }

    /// How much of each line of `track` has track beside it that no line
    /// runs on, by the day both were there, in world units: the second
    /// track of a double line whose few trains keep to the first.
    private static func idleTrack(
        beside track: [LineID: [(day: Int64, stretch: LineMap.Stretch)]], in world: GameWorld, books: Books
    ) -> [LineID: [Int64: Double]] {
        /// A square of the ground: the track in one and the eight round it
        /// is beside what lies there.
        struct Square: Hashable {
            let x: Int64
            let y: Int64
        }
        let side = Int64(TimelapseGeometry.trackSpread / 2)
        /// The points along `path`, half a square apart at most.
        func along(_ path: [PlanPoint], _ visit: (Square, Double) -> Void) {
            for (a, b) in zip(path, path.dropFirst()) {
                let length = hypot(Double(b.x - a.x), Double(b.y - a.y))
                let steps = max(1, Int((2 * length / Double(side)).rounded(.up)))
                for step in 0..<steps {
                    let part = (Double(step) + 0.5) / Double(steps)
                    let x = a.x + Int64(Double(b.x - a.x) * part), y = a.y + Int64(Double(b.y - a.y) * part)
                    visit(Square(x: GameDate.floorDivide(x, side), y: GameDate.floorDivide(y, side)), length / Double(steps))
                }
            }
        }
        let used = Set(track.values.joined().map(\.stretch.edge))
        // The day idle track was first in each square.
        var idle: [Square: Int64] = [:]
        for edge in world.network.edges where !used.contains(edge.id) {
            guard case .edge(let number) = edge.id, let shape = world.trackGeometry(of: edge.id) else { continue }
            let day = books.tracks[number] ?? 0
            along(shape.points.map(\.plan)) { square, _ in idle[square] = min(idle[square] ?? day, day) }
        }
        guard !idle.isEmpty else { return [:] }
        return track.mapValues { pieces in
            var beside: [Int64: Double] = [:]
            for (day, stretch) in pieces {
                guard let shape = world.trackGeometry(of: stretch.edge), stretch.start < min(stretch.end, shape.length) else { continue }
                let path = shape.points(
                    from: stretch.start, to: min(stretch.end, shape.length), detail: PolylineDetail(shape.points), tolerance: TimelapseGeometry.leastTolerance
                )
                along(path.map(\.plan)) { square, length in
                    var there: Int64?
                    for x in square.x - 1...square.x + 1 {
                        for y in square.y - 1...square.y + 1 {
                            if let laid = idle[Square(x: x, y: y)] { there = min(there ?? laid, laid) }
                        }
                    }
                    if let there { beside[max(day, there), default: 0] += length }
                }
            }
            return beside
        }
    }
}

// MARK: - Bookmarks

/// A day worth jumping to, a badge on the card once it is reached.
public struct TimelapseBookmark: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case firstLine
        case firstPurchase
        case firstDoubleTrack
        case stations(Int)
        case riders(Int64)
    }

    public let kind: Kind
    /// The day of the frame that shows it.
    public let day: Int64

    public var id: Kind { kind }

    /// The counts of stations worth a bookmark.
    static let stationCounts = [10, 25, 50, 100, 200, 300, 500, 1_000]

    public func title(in language: DisplayLanguage) -> String {
        switch kind {
        case .firstLine: language.text("First line", "第一條路線")
        case .firstPurchase: language.text("First real line", "首次收購真實路線")
        case .firstDoubleTrack: language.text("First double track", "第一條複線")
        case .stations(let count): language.text("\(Int64(count).groupedText) stations", "\(Int64(count).groupedText) 座車站")
        case .riders(let count): language.text("\(count.groupedText) riders in all", "累計 \(count.groupedText) 位旅客")
        }
    }

    public var symbolName: String {
        switch kind {
        case .firstLine: "tram.fill"
        case .firstPurchase: "signature"
        case .firstDoubleTrack: "arrow.up.arrow.down"
        case .stations: "building.2.fill"
        case .riders: "person.3.fill"
        }
    }

    /// The bookmarks of `history`, by their days. One day that passes two
    /// counts has the larger only.
    static func all(of history: TimelapseHistory) -> [TimelapseBookmark] {
        let frames = history.timelapse.frames
        /// The first frame that shows what happened on `day`.
        func frame(showing day: Int64?) -> Int64? {
            day.flatMap { day in frames.first { $0.day >= day }?.day }
        }
        var bookmarks: [TimelapseBookmark] = []
        if let day = frames.first(where: { !$0.lines.isEmpty })?.day { bookmarks.append(TimelapseBookmark(kind: .firstLine, day: day)) }
        if let day = frame(showing: history.purchaseDay) { bookmarks.append(TimelapseBookmark(kind: .firstPurchase, day: day)) }
        if let day = frame(showing: history.doubleTrackDay) { bookmarks.append(TimelapseBookmark(kind: .firstDoubleTrack, day: day)) }
        var most = 0
        for frame in frames {
            if let count = stationCounts.last(where: { $0 <= frame.stations }), count > most {
                most = count
                bookmarks.append(TimelapseBookmark(kind: .stations(count), day: frame.day))
            }
            let riders = frame.milestones.compactMap { mark -> Int64? in
                if case .riders(let count) = mark { count } else { nil }
            }.max()
            if let riders { bookmarks.append(TimelapseBookmark(kind: .riders(riders), day: frame.day)) }
        }
        // By day; those of one day in the order above.
        return bookmarks.enumerated().sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }.map(\.element)
    }
}

// MARK: - The card's figures

/// One figure of the card.
public struct TimelapseFigure: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case route, stations, trains, riders
    }

    public let kind: Kind
    /// "—" when it is not known.
    public let value: String
    public let label: String

    public var id: Kind { kind }

    static let unknown = "—"
}

// MARK: - The player

/// Where the player stands. A value: the app keeps one and draws the moment
/// it gives for the time now, so nothing ticks here. Times are in seconds
/// on any clock that runs on, the same one throughout.
public struct NetworkTimelapsePlayerState: Sendable {
    /// How fast it plays: 1× is the film's own length
    /// (``TimelapsePlayback/duration``).
    public enum Speed: Int, CaseIterable, Hashable, Identifiable, Sendable {
        case normal = 1, double = 2, quadruple = 4, octuple = 8

        public var id: Self { self }
        public var text: String { "\(rawValue)×" }
    }

    public let playback: TimelapsePlayback
    public let bookmarks: [TimelapseBookmark]
    /// The part of the world the whole film shows, with room round it: the
    /// network at its largest, so the map never moves as it grows.
    public let region: WorldRegion
    public private(set) var speed = Speed.normal
    /// The clean view: the map alone, for a screenshot.
    public private(set) var hidesInterface = false
    /// When playing began or was last changed; `nil` while paused.
    public private(set) var startedAt: Double?
    /// The film's progress then, 0 to 1.
    private var held = 0.0
    /// Whether letting go of the timeline plays on.
    private var playsOn = false
    private let history: TimelapseHistory
    /// The lines' length in each frame, in metres.
    private let routeMetres: [Double]

    /// `nil` when there is nothing to play: no line yet, or no day but
    /// today known (``emptyText(for:in:)`` says which).
    public init?(_ history: TimelapseHistory) {
        let frames = history.timelapse.frames
        guard frames.count > 1, let playback = TimelapsePlayback(history.timelapse),
              let built = WorldRegion(enclosing: frames.lazy.flatMap(\.lines).flatMap(\.paths).joined().map { WorldCoordinate(x: $0.x, y: $0.y) })
        else { return nil }
        self.history = history
        self.playback = playback
        bookmarks = TimelapseBookmark.all(of: history)
        // As the postcard frames a network: at least 256 m across.
        let least = Double(256 * WorldCoordinate.unitsPerMetre)
        let spare = (x: max(0, least - built.width) / 2, y: max(0, least - built.height) / 2)
        let region = WorldRegion(minX: built.minX - spare.x, minY: built.minY - spare.y, maxX: built.maxX + spare.x, maxY: built.maxY + spare.y)
        self.region = region.expanded(by: max(region.width, region.height) * NetworkPostcard.margin)
        var known: [[[PlanPoint]]: Double] = [:]
        routeMetres = frames.map { frame in
            frame.lines.reduce(0) { sum, line in
                let length = known[line.paths] ?? line.paths.reduce(0) { $0 + TimelapseGeometry.length($1) } / Double(WorldCoordinate.unitsPerMetre)
                known[line.paths] = length
                return sum + length
            }
        }
    }

    /// Why there is nothing to play, for a player without one.
    public static func emptyText(for world: GameWorld, in language: DisplayLanguage) -> String {
        if world.accounts.mode == .free, !world.lines.isEmpty {
            return language.text("Free play does not note when things were built, so there is no growth to play back.", "自由模式不會記下建造的日期，所以沒有成長過程可以播放。")
        }
        return language.text("Run your first line for a day or more, then watch your network grow here.", "讓第一條路線營運一天以上，就能在這裡看路網長大。")
    }

    // MARK: Playing

    public var isPlaying: Bool { startedAt != nil }

    /// The film's progress at `now`, 0 to 1.
    public func progress(at now: Double) -> Double {
        guard let startedAt else { return held }
        return min(1, held + playback.progress(after: max(0, now - startedAt) * Double(speed.rawValue)))
    }

    public func moment(at now: Double) -> TimelapsePlayback.Moment {
        playback.moment(at: progress(at: now))
    }

    /// The seconds from `now` until the film ends at this speed.
    public func remaining(at now: Double) -> Double {
        (1 - progress(at: now)) * playback.duration / Double(speed.rawValue)
    }

    /// Whether it was left where today's frame is there whole.
    private var isAtEnd: Bool { playback.moment(at: held).frame.day >= lastDay }

    /// Plays from where it stands, from the start again at the end.
    public mutating func play(at now: Double) {
        guard startedAt == nil else { return }
        if isAtEnd { held = 0 }
        startedAt = now
    }

    public mutating func pause(at now: Double) {
        held = progress(at: now)
        startedAt = nil
    }

    public mutating func togglePlaying(at now: Double) {
        if isPlaying { pause(at: now) } else { play(at: now) }
    }

    /// Stands at the end, today.
    public mutating func finish() {
        held = 1
        startedAt = nil
    }

    /// Changes the speed without a jump.
    public mutating func setSpeed(_ speed: Speed, at now: Double) {
        move(to: progress(at: now), at: now)
        self.speed = speed
    }

    /// Stands at `progress`, playing on if it was playing.
    private mutating func move(to progress: Double, at now: Double) {
        held = progress
        if startedAt != nil { startedAt = now }
    }

    // MARK: The calendar

    public var firstDay: Int64 { playback.frames[0].day }
    public var lastDay: Int64 { playback.frames[playback.frames.count - 1].day }

    /// Takes hold of the timeline: it stands still until let go.
    public mutating func beginScrubbing(at now: Double) {
        playsOn = isPlaying
        pause(at: now)
    }

    /// Stands at `day`, as the timeline is dragged.
    public mutating func scrub(toDay day: Int64, at now: Double) {
        move(to: progress(reaching: day), at: now)
    }

    /// Lets go of the timeline: plays on if it was playing, unless it was
    /// left at the end.
    public mutating func endScrubbing(at now: Double) {
        if playsOn, !isAtEnd { play(at: now) }
        playsOn = false
    }

    /// Stands at `bookmark`'s day, paused.
    public mutating func jump(to bookmark: TimelapseBookmark) {
        held = progress(reaching: bookmark.day)
        startedAt = nil
    }

    /// The bookmarks reached by the frame drawn at `moment`.
    public func reached(at moment: TimelapsePlayback.Moment) -> [TimelapseBookmark] {
        bookmarks.filter { $0.day <= moment.frame.day }
    }

    /// The first moment of the film that shows `day`: a frame's day once
    /// the frame is there whole, any other as the calendar passes it.
    func progress(reaching day: Int64) -> Double {
        let isFrame = playback.frames.contains { $0.day == day }
        func shows(_ progress: Double) -> Bool {
            let moment = playback.moment(at: progress)
            return (isFrame ? moment.frame.day : moment.day) >= day
        }
        guard !shows(0) else { return 0 }
        // The calendar only runs forward: halve until under a millisecond.
        var before = 0.0, after = 1.0
        while (after - before) * playback.duration > 0.000_1 {
            let middle = (before + after) / 2
            if shows(middle) { after = middle } else { before = middle }
        }
        return after
    }

    // MARK: The clean view

    public mutating func hideInterface() { hidesInterface = true }
    public mutating func showInterface() { hidesInterface = false }

    // MARK: What the card says

    /// The lines' length together at `moment`, in metres: track two lines
    /// share counts for both, a double track once.
    func routeMetres(at moment: TimelapsePlayback.Moment) -> Int64 {
        guard let index = playback.frames.firstIndex(where: { $0.day == moment.frame.day }) else { return 0 }
        let next = min(index + 1, routeMetres.count - 1)
        return Int64((routeMetres[index] + (routeMetres[next] - routeMetres[index]) * moment.reveal).rounded())
    }

    /// The figures at `moment`: the lines' length, the stations, the trains
    /// on them and the riders of the day before.
    public func figures(at moment: TimelapsePlayback.Moment, in language: DisplayLanguage) -> [TimelapseFigure] {
        let riders = history.ridersKnownFrom.flatMap { moment.day >= $0 ? moment.dailyRiders : nil }
        return [
            TimelapseFigure(
                kind: .route, value: "\(WorldBounds.kilometresText(routeMetres(at: moment) * WorldCoordinate.unitsPerMetre)) km",
                label: language.text("Route length", "路線總長")
            ),
            TimelapseFigure(kind: .stations, value: Int64(moment.stations).groupedText, label: language.text("Stations", "車站")),
            TimelapseFigure(
                kind: .trains, value: history.trains(on: moment.day).map { Int64($0).groupedText } ?? TimelapseFigure.unknown,
                label: language.text("Trains on lines", "上線列車")
            ),
            TimelapseFigure(kind: .riders, value: riders?.groupedText ?? TimelapseFigure.unknown, label: language.text("Riders a day", "每日旅客")),
        ]
    }

    /// "Day 128" / "第 128 天".
    public static func dayText(_ day: Int64, in language: DisplayLanguage) -> String {
        language.text("Day \((day + 1).groupedText)", "第 \((day + 1).groupedText) 天")
    }
}

// MARK: - Where things go

/// How much of the screen the card and the controls may take, whatever the
/// text's size, and how the map is framed in what they leave.
public enum TimelapsePlayerLayout {
    /// What covers the map along each edge, in points.
    public struct Insets: Hashable, Sendable {
        public var top: Double
        public var leading: Double
        public var bottom: Double
        public var trailing: Double

        public init(top: Double = 0, leading: Double = 0, bottom: Double = 0, trailing: Double = 0) {
            self.top = top
            self.leading = leading
            self.bottom = bottom
            self.trailing = trailing
        }
    }

    /// The tallest the card and the controls are drawn on a screen
    /// `height` tall before they scroll inside themselves. On a phone on
    /// its side the card stands beside the map, not over it.
    public static func tallest(height: Double, isCompact: Bool) -> (card: Double, controls: Double) {
        isCompact ? (height * 0.45, height * 0.42) : (height * 0.28, height * 0.36)
    }

    /// The widest the card is on a phone on its side.
    public static let compactCardWidth = 300.0
    /// The least of each side of the screen kept for the network.
    static let leastClear = 0.3

    /// The part of the world to show on a map `size` large so that `region`
    /// fills what `insets` leave clear. Where they leave less than
    /// ``leastClear`` of a side, the network goes under them.
    public static func framed(_ region: WorldRegion, in size: ScreenSize, insets: Insets) -> WorldRegion {
        /// The clear stretch of a side: where it starts and how long it is.
        func clear(_ length: Double, _ before: Double, _ after: Double) -> (start: Double, length: Double) {
            let covered = max(0, before) + max(0, after)
            let most = length * (1 - leastClear)
            let share = covered > most ? most / covered : 1
            return (max(0, before) * share, length - covered * share)
        }
        guard size.width > 0, size.height > 0, region.width > 0, region.height > 0 else { return region }
        let across = clear(size.width, insets.leading, insets.trailing), down = clear(size.height, insets.top, insets.bottom)
        let scale = min(across.length / region.width, down.length / region.height, MapScale.largestSize / Double(MapScale.referenceLength))
        let minX = (region.minX + region.maxX) / 2 - (across.start + across.length / 2) / scale
        let minY = (region.minY + region.maxY) / 2 - (down.start + down.length / 2) / scale
        return WorldRegion(minX: minX, minY: minY, maxX: minX + size.width / scale, maxY: minY + size.height / scale)
    }
}
