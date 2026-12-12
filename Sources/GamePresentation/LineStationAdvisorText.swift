import GameCore

// Decision 1344: the words and shapes the line page and the station page
// show for three read-only estimates: how often a line's trains can come
// and what one more train buys (decision 1315, ``LineCapacityAdvisor``),
// the line's heights and grades along its route (decision 1317,
// ``LineElevationProfile``), and how long the busiest door holds a train
// at a stop (decision 1314, ``StationDwellAdvisor``). Nothing here changes
// the world; each is worked out from a copy of it.

// MARK: - Service capacity (decision 1315)

/// The capacity sheet of a line: now, with one more train, at most, what
/// limits it, and what one more train buys.
public struct LineCapacityCard: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let value: String
    }

    /// Now, with one more train, and the most the line holds.
    public let rows: [Row]
    /// What one more train buys, or why it buys nothing.
    public let gain: String
    /// Whether one more train shortens the wait or adds trains an hour.
    public let gainHelps: Bool
    /// What limits how close the trains can run.
    public let limit: String
    /// That it is an estimate, and how soon a new spacing settles.
    public let note: String

    /// The sheet's title, also the button that opens it.
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Service Capacity", "班次容量試算")
    }

    /// Said when there is nothing to estimate.
    public static func unavailableText(in language: DisplayLanguage) -> String {
        language.text(
            "This line runs to a fixed timetable or cannot run yet, so there is nothing to estimate.",
            "這條線依固定時刻表行駛或還不能行駛，無法試算。"
        )
    }

    /// `names` are the line's stops' names in stop order.
    public init(advice: LineCapacityAdvisor, stopNames names: [String], in language: DisplayLanguage) {
        let usable = min(advice.assignedTrainsets, advice.maximumTrainsets)
        let full = usable >= advice.maximumTrainsets
        var rows = [Row(id: "now", title: language.text("Now", "目前"),
                        value: Self.planText(trains: advice.assignedTrainsets, advice.current, in: language))]
        rows.append(Row(
            id: "addingOne", title: language.text("One more train", "增購一列"),
            value: full
                ? language.text("No room for another train on this track", "軌道已容不下更多列車")
                : Self.planText(trains: usable + 1, advice.addingOne, in: language)
        ))
        rows.append(Row(id: "limit", title: language.text("Most the line holds", "路線上限"),
                        value: Self.planText(trains: advice.maximumTrainsets, advice.lineLimit, in: language)))
        self.rows = rows

        let more = advice.marginalTPH
        let shorter = advice.headwayReductionMinutes ?? 0
        if full {
            gain = language.text(
                "The line already runs as many trains as its track allows. Add a passing loop or a second track to run more.",
                "路線已放滿軌道容得下的列車。加待避線或第二條軌道才能多開。"
            )
            gainHelps = false
        } else if more > 0, shorter > 0 {
            gain = language.text("One more train: +\(more) an hour each way, \(shorter) min less between trains.",
                                 "增購一列：每向每小時多 \(more) 班，班距縮短 \(shorter) 分。")
            gainHelps = true
        } else if more > 0 {
            gain = language.text("One more train: +\(more) an hour each way.", "增購一列：每向每小時多 \(more) 班。")
            gainHelps = true
        } else if shorter > 0 {
            gain = language.text("One more train: the same trains an hour, \(shorter) min less between trains.",
                                 "增購一列：每小時班數不變，班距縮短 \(shorter) 分。")
            gainHelps = true
        } else if advice.isRing {
            gain = language.text("A ring adds trains in pairs, one each way: one more train alone does not shorten the wait.",
                                 "環線要成對加車（每個方向一列），只多一列班距不變。")
            gainHelps = false
        } else {
            gain = language.text("One more train would not shorten the wait.", "多一列班距也不會縮短。")
            gainHelps = false
        }

        switch advice.bottleneck {
        case .minimumHeadway:
            let gap = advice.corridorLimit?.headwayMinutes ?? ServiceLine.minimumHeadwayMinutes
            limit = language.text("The track lets trains run as close as every \(gap) min.", "軌道允許最密每 \(gap) 分一班。")
        case .sharedSingleTrack(let stops, let seconds):
            let from = names.indices.contains(stops.lowerBound) ? names[stops.lowerBound] : "?"
            let to = names.indices.contains(stops.upperBound) ? names[stops.upperBound] : "?"
            let minutes = (seconds + GameTime.secondsPerMinute - 1) / GameTime.secondsPerMinute
            limit = language.text(
                "Single track from \(from) to \(to) is the tightest stretch: trains both ways hold it for \(minutes) min a round trip. A passing loop there lets more trains run.",
                "\(from) 到 \(to) 的單線最緊：兩個方向的列車每趟來回占用 \(minutes) 分。在這段加待避線可以多開列車。"
            )
        case .sharedRing:
            limit = language.text("Both directions share the ring's single track, which limits how many trains fit.",
                                  "內外環共用單線，限制了能放進的列車數。")
        }

        let settle = (advice.estimatedTransitionSeconds + GameTime.secondsPerMinute - 1) / GameTime.secondsPerMinute
        note = language.text(
            "An estimate with the trains spaced evenly; nothing on the line changes. After a change, the new spacing takes about \(settle) min to settle.",
            "以列車平均發車試算，不會改變路線。調整後約 \(settle) 分鐘內換成新班距。"
        )
    }

    /// "3 trains · every 8 min · 7 an hour each way", or that none runs.
    static func planText(trains: Int, _ frequency: LineCapacityAdvisor.Frequency, in language: DisplayLanguage) -> String {
        let count = trains == 1 ? language.text("1 train", "1 列") : language.text("\(trains) trains", "\(trains) 列")
        guard let headway = frequency.headwayMinutes else {
            return language.text("\(count) · no trains run", "\(count) · 沒有列車行駛")
        }
        let tph = frequency.tph
        return language.text("\(count) · every \(headway) min · \(tph) an hour each way",
                             "\(count) · 每 \(headway) 分一班 · 每向每小時 \(tph) 班")
    }
}

// MARK: - Gradient profile (decision 1317)

/// A line's profile laid out for a chart: every position as a fraction of
/// its width (`x`, 0 at the first stop) and of its height (`y`, 0 at the
/// lowest point shown), and the words read at any point along it.
public struct LineProfileChart: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// A stretch on a bridge, a viaduct or in a tunnel.
    public struct Band: Equatable, Sendable {
        public let start: Double
        public let end: Double
        public let structure: TrackSectionKind
    }

    /// A stop along the chart.
    public struct Stop: Equatable, Sendable {
        public let x: Double
        public let station: StationID
        public let stopIndex: Int
        public let distance: Int64
    }

    /// What a finger on the chart reads.
    public struct Readout: Equatable, Sendable {
        public let distance: Int64
        public let x: Double
        /// The track's height there, as a fraction of the chart's height.
        public let y: Double
        /// "3.2 km / 12.3 km".
        public let distanceText: String
        /// "Track 45 m · ground 40 m".
        public let heightText: String
        /// "Uphill 12.5‰", "Level".
        public let gradeText: String
        /// "Bridge".
        public let structureText: String
        /// "At Central", "1.2 km past Central".
        public let stationText: String
    }

    public let profile: LineElevationProfile
    /// The lowest and highest heights the chart spans, in world units, at
    /// least ``minimumSpan`` apart.
    public let lowest: Int64
    public let highest: Int64
    public let track: [Point]
    /// The ground's runs, broken where its height is not known.
    public let ground: [[Point]]
    public let bands: [Band]
    public let stops: [Stop]

    /// Ten metres: a level line is drawn in the middle, not along an edge.
    public static let minimumSpan: Int64 = 10 * WorldCoordinate.unitsPerMetre

    /// A sample about every two points of a chart `width` points wide.
    public static func sampleBudget(forWidth width: Double) -> Int {
        guard width.isFinite else { return 64 }
        return max(32, min(400, Int(width / 2)))
    }

    public init(profile: LineElevationProfile) {
        self.profile = profile
        var heights: [Int64] = []
        for sample in profile.samples {
            heights.append(sample.trackHeight)
            if let ground = sample.groundHeight { heights.append(ground) }
        }
        var low = heights.min() ?? 0
        var high = heights.max() ?? 0
        if high - low < Self.minimumSpan {
            let pad = (Self.minimumSpan - (high - low) + 1) / 2
            low -= pad
            high += pad
        }
        lowest = low
        highest = high
        let length = max(1, profile.length)
        let span = Double(high - low)
        func x(_ distance: Int64) -> Double { Double(distance) / Double(length) }
        func y(_ height: Int64) -> Double { Double(height - low) / span }
        track = profile.samples.map { Point(x: x($0.distance), y: y($0.trackHeight)) }
        var runs: [[Point]] = []
        var run: [Point] = []
        for sample in profile.samples {
            if let ground = sample.groundHeight {
                run.append(Point(x: x(sample.distance), y: y(ground)))
            } else if !run.isEmpty {
                runs.append(run)
                run = []
            }
        }
        if !run.isEmpty { runs.append(run) }
        ground = runs
        var bands: [Band] = []
        for segment in profile.segments where [.bridge, .viaduct, .tunnel].contains(segment.structure) {
            let start = x(segment.start), end = x(segment.end)
            if let last = bands.last, last.structure == segment.structure, last.end == start {
                bands[bands.count - 1] = Band(start: last.start, end: end, structure: last.structure)
            } else {
                bands.append(Band(start: start, end: end, structure: segment.structure))
            }
        }
        self.bands = bands
        stops = profile.stations.map { Stop(x: x($0.distance), station: $0.station, stopIndex: $0.stopIndex, distance: $0.distance) }
    }

    /// The distance at `fraction` of the chart's width, clamped to the line.
    public func distance(atFraction fraction: Double) -> Int64 {
        guard fraction.isFinite else { return 0 }
        let clamped = min(1, max(0, fraction))
        return min(profile.length, max(0, Int64((clamped * Double(profile.length)).rounded())))
    }

    /// What the chart reads at `distance`; `name` names a station.
    public func readout(at distance: Int64, name: (StationID) -> String, in language: DisplayLanguage) -> Readout {
        let hit = profile.hitTest(at: distance)
        let length = max(1, profile.length)
        let track = NetworkBuilding.lengthText(hit.trackHeight, in: language)
        let heightText: String
        if let groundHeight = hit.sample.groundHeight {
            let ground = NetworkBuilding.lengthText(groundHeight, in: language)
            heightText = language.text("Track \(track) · ground \(ground)", "軌面 \(track) · 地面 \(ground)")
        } else {
            heightText = language.text("Track \(track)", "軌面 \(track)")
        }
        let stationName = name(hit.station.station)
        let offset = hit.distance - hit.station.distance
        let near = 50 * WorldCoordinate.unitsPerMetre
        let stationText: String
        if abs(offset) <= near {
            stationText = language.text("At \(stationName)", "在 \(stationName)")
        } else {
            let away = NetworkBuilding.distanceText(abs(offset), in: language)
            stationText = offset > 0
                ? language.text("\(away) past \(stationName)", "\(stationName) 之後 \(away)")
                : language.text("\(away) before \(stationName)", "\(stationName) 之前 \(away)")
        }
        let structureName = hit.structure.name(in: language)
        return Readout(
            distance: hit.distance, x: Double(hit.distance) / Double(length),
            y: Double(hit.trackHeight - lowest) / Double(highest - lowest),
            distanceText: NetworkBuilding.distanceText(hit.distance, in: language) + " / "
                + NetworkBuilding.distanceText(profile.length, in: language),
            heightText: heightText,
            gradeText: Self.gradeText(hit.grade, in: language),
            structureText: structureName.prefix(1).uppercased() + structureName.dropFirst(),
            stationText: stationText
        )
    }

    /// "Uphill 12.5‰", "Downhill 3.0‰" in the direction of travel, or
    /// "Level" under a twentieth of a per mille.
    public static func gradeText(_ grade: TrackGrade, in language: DisplayLanguage) -> String {
        let tenths = perMilleTenths(grade)
        guard tenths != 0 else { return language.text("Level", "平坦") }
        let text = "\(abs(tenths) / 10).\(abs(tenths) % 10)"
        return tenths > 0 ? language.text("Uphill \(text)‰", "上坡 \(text)‰") : language.text("Downhill \(text)‰", "下坡 \(text)‰")
    }

    /// The grade in tenths of a per mille, rounded: 125 for 12.5‰.
    static func perMilleTenths(_ grade: TrackGrade) -> Int {
        Int((Double(grade.rise) * 10_000 / Double(grade.run)).rounded())
    }

    /// "12.3 km · height 20–145 m · steepest 25.0‰": the chart's summary,
    /// also its VoiceOver label.
    public func summary(in language: DisplayLanguage) -> String {
        let length = NetworkBuilding.distanceText(profile.length, in: language)
        let heights = profile.samples.map(\.trackHeight)
        let metres = WorldCoordinate.unitsPerMetre
        func rounded(_ units: Int64) -> Int64 { (units + (units >= 0 ? 1 : -1) * metres / 2) / metres }
        let low = rounded(heights.min() ?? 0), high = rounded(heights.max() ?? 0)
        let steepest = profile.samples.map { abs(Self.perMilleTenths($0.grade)) }.max() ?? 0
        guard steepest > 0 else {
            return language.text("\(length) · height \(low)–\(high) m · level throughout",
                                 "\(length) · 高度 \(low)–\(high) 公尺 · 全線平坦")
        }
        let steep = "\(steepest / 10).\(steepest % 10)"
        return language.text("\(length) · height \(low)–\(high) m · steepest \(steep)‰",
                             "\(length) · 高度 \(low)–\(high) 公尺 · 最陡 \(steep)‰")
    }

    /// The sheet's title, also the button that opens it.
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Gradient Profile", "路線縱斷面")
    }

    /// How to read any point.
    public static func hint(in language: DisplayLanguage) -> String {
        language.text("Drag across the chart, or use the slider, to read the height and grade anywhere on the line.",
                      "在圖上拖曳或用滑桿，查看路線任一處的高度與坡度。")
    }

    /// Said when the line cannot be measured.
    public static func unavailableText(in language: DisplayLanguage) -> String {
        language.text("This line's route cannot be measured yet.", "這條線的路徑還無法量測。")
    }
}

// MARK: - Dwell time (decision 1314)

/// The station page's dwell-time estimate at the busiest door: the counts
/// tried, the platform width and the boarding arrangement, and what each
/// case takes.
public struct StationDwellLab: Equatable, Sendable {
    /// Riders at the busiest door of one train.
    public struct Counts: Equatable, Sendable {
        public var alighting: Int64
        public var boarding: Int64
        public var standing: Int64

        public init(alighting: Int64, boarding: Int64, standing: Int64) {
            self.alighting = alighting
            self.boarding = boarding
            self.standing = standing
        }
    }

    public struct Row: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let seconds: Int64
        public let isPlan: Bool
        /// "51 s".
        public func secondsText(in language: DisplayLanguage) -> String {
            language.text("\(seconds) s", "\(seconds) 秒")
        }
    }

    /// The widths offered, in centimetres: today's 3.2 m first.
    public static let widths: [Int64] = [StationDwellAdvisor.defaultWidthCM, 400, 480, 600]
    /// The width tried first: half as wide again as today's.
    public static let suggestedWidthCM: Int64 = 480
    /// How many the steppers reach at one door.
    public static let countRange: ClosedRange<Int64> = 0...200

    public var counts: Counts
    public var proposedWidthCM: Int64
    public var dualSide: Bool

    public init(counts: Counts, proposedWidthCM: Int64 = StationDwellAdvisor.defaultWidthCM, dualSide: Bool = false) {
        self.counts = counts
        self.proposedWidthCM = proposedWidthCM
        self.dualSide = dualSide
    }

    /// The busiest door now: those waiting shared by the doors of the
    /// longest train that calls (four cars with none), getting off in the
    /// proportion they did yesterday (as many as get on without a record),
    /// and nobody standing by the door until the player says so.
    public static func seed(waiting: Int64, cars: Int, boardedYesterday: Int64, alightedYesterday: Int64) -> Counts {
        let doors = Int64(max(1, cars)) * ServiceDwell.doorsPerCar
        let boarding = clamp((max(0, waiting) + doors - 1) / doors)
        let alighting: Int64
        if boardedYesterday > 0, alightedYesterday >= 0 {
            let ratio = Double(alightedYesterday) / Double(boardedYesterday)
            alighting = clamp(Int64((Double(boarding) * ratio).rounded()))
        } else {
            alighting = boarding
        }
        return Counts(alighting: alighting, boarding: boarding, standing: 0)
    }

    /// ``seed(waiting:cars:boardedYesterday:alightedYesterday:)`` from the
    /// world at `station`.
    public static func seed(world: GameWorld, station: StationID) -> Counts {
        let waiting = world.waitingPassengers(at: station).reduce(Int64(0)) { $0 + $1.count }
        let cars = world.lines.filter { $0.stops.contains(station) }
            .flatMap(\.trains).compactMap { world.train(id: $0)?.cars }.max() ?? 4
        let flow = world.stationFlowYesterday(station)
        return seed(waiting: waiting, cars: cars, boardedYesterday: flow.boarded, alightedYesterday: flow.alighted)
    }

    static func clamp(_ count: Int64) -> Int64 {
        min(countRange.upperBound, max(countRange.lowerBound, count))
    }

    public var comparison: StationDwellAdvisor.Comparison? {
        StationDwellAdvisor.compare(
            alighting: counts.alighting, boarding: counts.boarding, standing: counts.standing,
            proposedWidthCM: proposedWidthCM, proposedBoarding: dualSide ? .dualSide : .singleSide
        )
    }

    /// "3.2 m".
    public static func widthText(_ centimetres: Int64, in language: DisplayLanguage) -> String {
        let text = "\(centimetres / 100).\(centimetres % 100 / 10)"
        return language.text("\(text) m", "\(text) 公尺")
    }

    /// Now, a wider platform alone, two sides alone, and the plan; the
    /// ones the plan does not try are left out, and the plan once it is
    /// one of them.
    public func rows(in language: DisplayLanguage) -> [Row] {
        guard let comparison else { return [] }
        let width = Self.widthText(proposedWidthCM, in: language)
        let today = Self.widthText(StationDwellAdvisor.defaultWidthCM, in: language)
        let wider = proposedWidthCM > StationDwellAdvisor.defaultWidthCM
        var rows = [Row(id: "now", title: language.text("Now · \(today), one side", "現況 · \(today)，單側"),
                        seconds: comparison.baselineSeconds, isPlan: !wider && !dualSide)]
        if wider {
            rows.append(Row(id: "wider", title: language.text("Wider platform · \(width)", "拓寬月台 · \(width)"),
                            seconds: comparison.widenedSeconds, isPlan: !dualSide))
        }
        if dualSide {
            rows.append(Row(id: "dual", title: language.text("Off one side, on the other", "一側下車、一側上車"),
                            seconds: comparison.dualSideSeconds, isPlan: !wider))
        }
        if wider, dualSide {
            rows.append(Row(id: "both", title: language.text("Both · \(width), two sides", "兩者並用 · \(width)，雙側"),
                            seconds: comparison.proposedSeconds, isPlan: true))
        }
        return rows
    }

    /// What the plan saves at the stop.
    public func savingText(in language: DisplayLanguage) -> String? {
        guard let comparison else { return nil }
        let saved = -comparison.deltaSeconds
        guard saved > 0 else {
            return language.text("This plan does not change the stop's time.", "這個方案不改變停站時間。")
        }
        return language.text("This plan saves \(saved) s at each stop.", "這個方案每次停站省 \(saved) 秒。")
    }

    /// What takes the most time now.
    public func bottleneckText(in language: DisplayLanguage) -> String? {
        guard let comparison else { return nil }
        return switch comparison.bottleneck {
        case .none: language.text("No one gets on or off at the busiest door.", "最繁忙的車門沒有人上下車。")
        case .alighting: language.text("Most of the time goes to riders getting off.", "最花時間的是下車的乘客。")
        case .boarding: language.text("Most of the time goes to riders getting on.", "最花時間的是上車的乘客。")
        case .opposingFlow: language.text("Riders getting off and on get in each other's way.", "上下車的人流互相交會最耗時。")
        case .standing: language.text("Riders standing by the door slow everyone down.", "站在門邊的乘客拖慢了上下車。")
        }
    }

    /// The block's title.
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Dwell Time Estimate", "停站時間試算")
    }

    /// That it is an estimate and changes nothing.
    public static func note(in language: DisplayLanguage) -> String {
        language.text(
            "An estimate for the busiest door of one train, starting from the riders waiting now. Nothing at the station changes.",
            "以一列車最繁忙的車門試算，從目前候車人數起算，不會改變車站。"
        )
    }
}
