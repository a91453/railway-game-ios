import Foundation

// Decision 328: the flat map's frame readout. A player who finds the map
// slow turns it on in Settings, and it shows how many frames a second the
// map draws and what each part of a frame took, so a slow phone tells
// where the time goes (the 3D map shows its CPU and GPU times the same
// way). Off, nothing is timed.

/// A part of the flat map's work timed for the readout (decision 328).
public enum FrameCostPart: String, CaseIterable, Hashable, Sendable {
    /// GameCore's tick and the traffic reading, off the main thread.
    case step
    /// What the session does on the main thread after a tick.
    case afterStep
    /// The ground, the town and the population layer.
    case ground
    /// Decision 377: the railway canvas, the track and the lines over it
    /// (decision 371), and the track-drawing loupe.
    case railway
    /// Decision 377: the canvas over it, traffic control, the buildings
    /// and the stations (decision 371).
    case trafficAndStations
    /// The player's trains.
    case trains
    /// Decision 304's real trains.
    case realTrains
    /// The stations' names and waiting counts.
    case labels
    /// Decision 182's rain and lightning.
    case weather
    /// Decision 330: the world a tick replaced, let go on the main thread.
    case release
    // Decision 330: the pieces of ``afterStep``.
    /// Putting the step's world in place, logging it, clearing undo.
    case stepWorld
    /// The followed train: ending a follow, its speedometer.
    case stepFollow
    /// The platforms the trains stand at (``PlatformUse``).
    case stepPlatforms
    /// The arrival sound and the music.
    case stepSound
    /// The income, the shortfall and the day's loss.
    case stepIncome
    /// Fares over the stations, trips stamped, goals met, towns grown.
    case stepActions
    /// The secretary room's news.
    case stepNews
    /// The host's work at midnight (the achievements).
    case stepMidnight
    /// The night skip going on, ending or starting.
    case stepNightSkip
    /// Decision 379: the sounds the app plays, on a queue of their own
    /// (the arrival's chime, the coins), off the main thread.
    case soundPlayback
    /// Decision 379: the main thread's work before it waits for the next
    /// event: SwiftUI working the views out again and laying them out, and
    /// Core Animation's commit, the canvases drawn in it. Not in what the
    /// longest frame's "other" leaves out: the canvases are counted
    /// already. Timed by the app around each turn of the main run loop.
    case viewUpdate
    // Decision 379: pieces of ``viewUpdate``, each view's own body (its
    // children's bodies are theirs).
    /// The flat map's body, with the keys its modifiers compare.
    case mapBody
    /// What the flat map works out when a tick changed the world: the
    /// real trains' clock, the weather, the followed train's camera.
    case mapTick
    /// The trains' glide the flat map takes after a tick.
    case mapGlide
    /// Traffic control the flat map takes after a tick.
    case mapTraffic
    /// The screen's frame (``ContentView``) and the route hint it watches.
    case screenBody
    /// The status bar.
    case hudBody
    /// The station master in the corner.
    case stationMasterBody
    /// Decision 488: the building tool's preview worked out afresh (a new
    /// site, at each step of a drag), wherever it is read.
    case buildingPreview
    /// Decision 1451: buying real lines (``GameSession/acquireRealLines(_:)``
    /// and ``GameSession/acquireRealLine(_:)``) and installing the real
    /// world's data read again (a map pack that came), on the main thread:
    /// on 0.7.0 (172) stalls of 3 to 5 s were counted in "other".
    case purchase

    /// The part this one is a piece of, when it is one: its time is in
    /// the parent's too.
    public var parent: FrameCostPart? {
        switch self {
        case .stepWorld, .stepFollow, .stepPlatforms, .stepSound, .stepIncome, .stepActions, .stepNews, .stepMidnight, .stepNightSkip:
            .afterStep
        case .mapBody, .mapTick, .mapGlide, .mapTraffic, .screenBody, .hudBody, .stationMasterBody:
            .viewUpdate
        default:
            nil
        }
    }

    /// Whether it runs on the main thread, between two frames: all but
    /// the tick and the sounds.
    var isOnMainThread: Bool { self != .step && self != .soundPlayback }

    /// Whether its time is taken from the longest frame's "other": a part
    /// on the main thread that holds no other part (decision 379: the
    /// view update holds the canvases).
    var isTimedApart: Bool { isOnMainThread && parent == nil && self != .viewUpdate }

    /// Its short name in the readout.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .step: language.text("tick", "推進")
        case .afterStep: language.text("after tick", "推進後")
        case .ground: language.text("ground", "地面")
        case .railway: language.text("track and lines", "軌道與路線")
        case .trafficAndStations: language.text("traffic and stations", "交通與車站")
        case .trains: language.text("trains", "列車")
        case .realTrains: language.text("real trains", "真實列車")
        case .labels: language.text("names", "站名")
        case .weather: language.text("weather", "天氣")
        case .release: language.text("clean-up", "清理")
        case .stepWorld: language.text("update", "更新")
        case .stepFollow: language.text("followed train", "跟隨列車")
        case .stepPlatforms: language.text("platforms", "月台")
        case .stepSound: language.text("sound", "音效")
        case .stepIncome: language.text("income", "收入")
        case .stepActions: language.text("map pulses", "地圖提示")
        case .stepNews: language.text("news", "新聞")
        case .stepMidnight: language.text("midnight", "午夜")
        case .stepNightSkip: language.text("night skip", "夜間快轉")
        case .soundPlayback: language.text("sound playback", "播放音效")
        case .viewUpdate: language.text("view update", "畫面更新")
        case .mapBody: language.text("map", "地圖")
        case .mapTick: language.text("map after tick", "地圖跟著推進")
        case .mapGlide: language.text("map glide", "地圖列車滑行")
        case .mapTraffic: language.text("map traffic", "地圖車流")
        case .screenBody: language.text("screen", "畫面框架")
        case .hudBody: language.text("status bar", "狀態列")
        case .stationMasterBody: language.text("station master", "站長")
        case .buildingPreview: language.text("building preview", "建物預覽")
        case .purchase: language.text("buying lines and maps", "買線與地圖安裝")
        }
    }
}

/// Decision 377: what changed when a map canvas was drawn again, the first
/// of its inputs found different, counted beside its time in the readout.
public enum MapRedrawReason: String, CaseIterable, Hashable, Sendable {
    case camera
    case layers
    case palette
    /// The track, the stations or the map's bounds.
    case railway
    /// The network tool's preview.
    case networkTool
    case expansion
    /// The edges' drawings, worked out again after the track changed.
    case edges
    case lines
    case routePreview
    /// The passenger load layer's strokes.
    case flow
    case lineCodes
    case journey
    /// The company's bus routes, or the bus tool's route (decision 400, 10i-5).
    case buses

    /// Its short name in the readout.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .camera: language.text("view moved", "畫面移動")
        case .layers: language.text("layers", "圖層")
        case .palette: language.text("colours", "配色")
        case .railway: language.text("track or stations", "軌道或車站")
        case .networkTool: language.text("building", "建造")
        case .expansion: language.text("map area", "地圖範圍")
        case .edges: language.text("track shapes", "軌道形狀")
        case .lines: language.text("lines", "路線")
        case .routePreview: language.text("route shown", "路線預覽")
        case .flow: language.text("passenger flow", "客流")
        case .lineCodes: language.text("line codes", "路線代號")
        case .journey: language.text("journeys", "旅程")
        case .buses: language.text("buses", "公車")
        }
    }
}

/// What the flat map spent in one window of about a second (decision 328).
public struct FrameCostReading: Hashable, Sendable {
    /// One part's time in the window.
    public struct Part: Hashable, Sendable {
        public let part: FrameCostPart
        /// How many times it ran.
        public let count: Int
        /// Its time in all, in milliseconds a second.
        public let millisecondsPerSecond: Double
        /// The longest one, in milliseconds.
        public let longestMilliseconds: Double
        /// Decision 377: why it was drawn again, and how many times.
        public let reasons: [MapRedrawReason: Int]

        public init(part: FrameCostPart, count: Int, millisecondsPerSecond: Double, longestMilliseconds: Double, reasons: [MapRedrawReason: Int] = [:]) {
            self.part = part
            self.count = count
            self.millisecondsPerSecond = millisecondsPerSecond
            self.longestMilliseconds = longestMilliseconds
            self.reasons = reasons
        }
    }

    public let framesPerSecond: Double
    /// The longest time between two frames, in milliseconds: the main
    /// thread busy for that long.
    public let longestGapMilliseconds: Double
    /// Decision 330: of the longest frame, the time no part on the main
    /// thread was timed in (SwiftUI working the views out again, and
    /// whatever else is not timed), in milliseconds.
    public let longestGapUntimedMilliseconds: Double
    /// Decision 379: of the longest frame, the view update's time
    /// (``FrameCostPart/viewUpdate``), in milliseconds.
    public let longestGapViewUpdateMilliseconds: Double
    /// The parts that ran, in ``FrameCostPart``'s order.
    public let parts: [Part]

    public init(
        framesPerSecond: Double, longestGapMilliseconds: Double, longestGapUntimedMilliseconds: Double = 0,
        longestGapViewUpdateMilliseconds: Double = 0, parts: [Part]
    ) {
        self.framesPerSecond = framesPerSecond
        self.longestGapMilliseconds = longestGapMilliseconds
        self.longestGapUntimedMilliseconds = longestGapUntimedMilliseconds
        self.longestGapViewUpdateMilliseconds = longestGapViewUpdateMilliseconds
        self.parts = parts
    }

    /// The readout's lines under the frame rate: the longest frame and
    /// what of it was not timed, then each part's time a second and its
    /// longest, the costliest first, each with its pieces under it.
    public func lines(in language: DisplayLanguage) -> [String] {
        let gap = String(format: "%.0f ms", longestGapMilliseconds)
        let other = String(format: "%.0f ms", longestGapUntimedMilliseconds)
        func costliestFirst(_ parts: [Part]) -> [Part] {
            parts.sorted { ($0.millisecondsPerSecond, $1.part.rawValue) > ($1.millisecondsPerSecond, $0.part.rawValue) }
        }
        func line(_ part: Part, prefix: String = "") -> String {
            let reasons = MapRedrawReason.allCases.compactMap { reason in
                part.reasons[reason].map { " · \(reason.title(in: language)) ×\($0)" }
            }
            return prefix + String(
                format: "%@ %.1f ms/s · ×%d · max %.1f ms", part.part.title(in: language), part.millisecondsPerSecond, part.count, part.longestMilliseconds
            ) + reasons.joined()
        }
        // Decision 379: and how much of it the view update was, when timed.
        let update = longestGapViewUpdateMilliseconds > 0
            ? language.text(" (view update \(String(format: "%.0f ms", longestGapViewUpdateMilliseconds)))",
                            "（畫面更新 \(String(format: "%.0f ms", longestGapViewUpdateMilliseconds))）")
            : ""
        return [language.text("longest frame \(gap) · other \(other)", "最長一幀 \(gap) · 其他 \(other)") + update]
            + costliestFirst(parts.filter { $0.part.parent == nil }).flatMap { part in
                [line(part)] + costliestFirst(parts.filter { $0.part.parent == part.part }).map { line($0, prefix: "  · ") }
            }
    }
}

/// Times the flat map's parts while the readout is on (decision 328). The
/// game loop times its tick off the main thread and the map its canvases
/// on it, so it takes a lock.
public final class FrameCostMeter: @unchecked Sendable {
    /// The one the session and the map share.
    public static let shared = FrameCostMeter()

    private struct Tally {
        var count = 0
        var total = 0.0
        var longest = 0.0
    }

    private let lock = NSLock()
    private var on = false
    private var tallies: [FrameCostPart: Tally] = [:]
    /// Decision 377: why each part was drawn again in this window.
    private var reasons: [FrameCostPart: [MapRedrawReason: Int]] = [:]
    private var frames = 0
    private var windowStart: Double?
    private var lastFrame: Double?
    private var longestGap = 0.0
    /// The main thread's timed time since the last frame, and of the
    /// longest gap, what was not timed (decision 330).
    private var timedSinceFrame = 0.0
    private var longestGapUntimed = 0.0
    /// Decision 379: likewise, the view update's time.
    private var viewUpdateSinceFrame = 0.0
    private var longestGapViewUpdate = 0.0
    /// Decision 421: each part's time since the frame began, for the frame
    /// time record's longest stall; kept while ``keepsFrameParts``, in
    /// ``FrameCostPart``'s order, made once.
    private var keeping = false
    private var frameParts = Array(repeating: 0.0, count: FrameCostPart.allCases.count)
    private static let partIndex = Dictionary(uniqueKeysWithValues: FrameCostPart.allCases.enumerated().map { ($1, $0) })

    public init() {}

    /// Decision 421: whether each frame's parts are timed for the frame
    /// time record (``FrameTimeMeter``), the readout on or not.
    public var keepsFrameParts: Bool {
        get { lock.withLock { keeping } }
        set {
            lock.withLock {
                keeping = newValue
                for index in frameParts.indices { frameParts[index] = 0 }
            }
        }
    }

    /// Whether anything is timed: the readout or the record.
    var isTiming: Bool { lock.withLock { on || keeping } }

    /// Decision 421: a frame begins; its parts are counted afresh.
    func startFrame() {
        lock.withLock {
            guard keeping else { return }
            for index in frameParts.indices { frameParts[index] = 0 }
        }
    }

    /// Decision 421: of a frame `milliseconds` long, the `top` longest
    /// parts timed on the main thread since it began, and what of it no
    /// part holding no other part was timed in. Decision 505: the pieces
    /// of a part (a view's body in the view update, the news after a
    /// tick) are listed too, and the view update; their time is still in
    /// "other" when their part is not timed apart.
    func frameParts(over milliseconds: Double, top: Int) -> [FrameTimeStall.Part] {
        lock.withLock {
            guard keeping else { return [] }
            var timed = 0.0
            var parts: [FrameTimeStall.Part] = []
            for part in FrameCostPart.allCases where part.isOnMainThread {
                guard let index = Self.partIndex[part], frameParts[index] > 0 else { continue }
                if part.isTimedApart { timed += frameParts[index] }
                parts.append(FrameTimeStall.Part(part: part.rawValue, milliseconds: FrameTimeStats.tenth(frameParts[index])))
            }
            parts.sort { $0.milliseconds > $1.milliseconds }
            let shown = Array(parts.prefix(top))
            let untimed = FrameTimeStats.tenth(max(0, milliseconds - timed))
            return shown + [FrameTimeStall.Part(part: FrameTimeStall.Part.untimed, milliseconds: untimed)]
        }
    }

    /// Whether the parts are timed; turning it on or off starts afresh.
    public var isOn: Bool {
        get { lock.withLock { on } }
        set {
            lock.withLock {
                on = newValue
                tallies = [:]
                reasons = [:]
                frames = 0
                windowStart = nil
                lastFrame = nil
                longestGap = 0
                timedSinceFrame = 0
                longestGapUntimed = 0
                viewUpdateSinceFrame = 0
                longestGapViewUpdate = 0
            }
        }
    }

    /// Counts `milliseconds` of `part`, while on.
    public func record(_ part: FrameCostPart, milliseconds: Double) {
        lock.withLock {
            if keeping, let index = Self.partIndex[part] { frameParts[index] += milliseconds }
            guard on else { return }
            var tally = tallies[part] ?? Tally()
            tally.count += 1
            tally.total += milliseconds
            tally.longest = max(tally.longest, milliseconds)
            tallies[part] = tally
            if part.isTimedApart { timedSinceFrame += milliseconds }
            if part == .viewUpdate { viewUpdateSinceFrame += milliseconds }
        }
    }

    /// Decision 377: counts that `part` is drawn again because of
    /// `reason`, while on.
    public func noteRedraw(_ part: FrameCostPart, because reason: MapRedrawReason) {
        lock.withLock {
            guard on else { return }
            reasons[part, default: [:]][reason, default: 0] += 1
        }
    }

    /// Does `work`, timed as `part` while on.
    public func measure<T>(_ part: FrameCostPart, _ work: () throws -> T) rethrows -> T {
        guard isTiming else { return try work() }
        let start = ContinuousClock.now
        let result = try work()
        record(part, since: start)
        return result
    }

    /// Counts the time since `start` as `part`, while on: for work that
    /// cannot be put in a closure (a value let go).
    public func record(_ part: FrameCostPart, since start: ContinuousClock.Instant) {
        record(part, milliseconds: Self.milliseconds(ContinuousClock.now - start))
    }

    /// A frame drawn at `time` seconds (a display link's timestamp): once
    /// a second has passed since the window began, what the window spent,
    /// and a new window begins.
    public func frame(at time: Double) -> FrameCostReading? {
        lock.withLock {
            guard on else { return nil }
            if let lastFrame, time - lastFrame > longestGap {
                longestGap = time - lastFrame
                longestGapUntimed = max(0, longestGap * 1_000 - timedSinceFrame)
                longestGapViewUpdate = viewUpdateSinceFrame
            }
            lastFrame = time
            timedSinceFrame = 0
            viewUpdateSinceFrame = 0
            guard let start = windowStart else {
                windowStart = time
                return nil
            }
            frames += 1
            let seconds = time - start
            guard seconds >= 1 else { return nil }
            let reading = FrameCostReading(
                framesPerSecond: Double(frames) / seconds,
                longestGapMilliseconds: longestGap * 1_000,
                longestGapUntimedMilliseconds: longestGapUntimed,
                longestGapViewUpdateMilliseconds: longestGapViewUpdate,
                parts: FrameCostPart.allCases.compactMap { part in
                    tallies[part].map {
                        FrameCostReading.Part(
                            part: part, count: $0.count, millisecondsPerSecond: $0.total / seconds, longestMilliseconds: $0.longest,
                            reasons: reasons[part] ?? [:]
                        )
                    }
                }
            )
            tallies = [:]
            reasons = [:]
            frames = 0
            windowStart = time
            longestGap = 0
            longestGapUntimed = 0
            longestGapViewUpdate = 0
            return reading
        }
    }

    static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }
}
