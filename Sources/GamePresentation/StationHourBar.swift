import GameCore

// Decision 1073 (FUSE-HOUR-BAR): a station's 24-hour ridership strip in the
// station panel. Reads the station's already computed hourly flow (entries +
// exits), grades each of the 24 hours from empty to busy, and offers one
// plain-language operating hint when a key time of day is noticeably quiet.
// Presentation-only; GameCore, saves and golden scenarios stay untouched.

/// A station's 24-hour ridership intensity strip and operating hint
/// (decision 1073).
public struct StationHourBar: Hashable, Sendable {
    /// Relative ridership level for a single hour compared with the station's
    /// busiest hour of the day.
    public enum Level: Int, CaseIterable, Comparable, Hashable, Sendable {
        /// No trips, or under 10% of the busiest hour.
        case empty = 0
        /// 10% to under 40% of the busiest hour.
        case low = 1
        /// 40% to under 70% of the busiest hour.
        case medium = 2
        /// 70% or more of the busiest hour.
        case high = 3

        public static func < (lhs: Level, rhs: Level) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        /// Short label for the legend and hour readout.
        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .empty: language.text("Empty", "空窗")
            case .low: language.text("Quiet", "冷清")
            case .medium: language.text("Steady", "平穩")
            case .high: language.text("Busy", "尖峰")
            }
        }
    }

    /// One hour of the 24-hour ridership strip.
    public struct Slot: Hashable, Sendable, Identifiable {
        /// Hour of the day, `0...23`.
        public let hour: Int
        /// Combined entries and exits during this hour.
        public let trips: Int64
        /// Relative ridership intensity compared with the day's peak.
        public let level: Level

        public var id: Int { hour }

        public init(hour: Int, trips: Int64, level: Level) {
            self.hour = hour
            self.trips = trips
            self.level = level
        }

        /// "08:00–09:00 · 1,240 trips · Busy"; "08:00–09:00 · 1,240 人次 · 尖峰".
        public func label(in language: DisplayLanguage) -> String {
            let span = "\(clockText(minuteOfDay: 60 * hour))–\(hour == 23 ? "24:00" : clockText(minuteOfDay: 60 * hour + 60))"
            let count = trips.groupedText
            let levelTitle = level.title(in: language)
            return language.text(
                "\(span) · \(count) \(trips == 1 ? "trip" : "trips") · \(levelTitle)",
                "\(span) · \(count) 人次 · \(levelTitle)"
            )
        }
    }

    /// Plain-language operating hint derived from the station's 24-hour curve.
    public enum Hint: CaseIterable, Hashable, Sendable {
        /// No trips at all across the 24 hours.
        case noTrips
        /// Evening / night hours (20:00–24:00) are noticeably quieter than the peak.
        case quietNight
        /// Midday off-peak hours (10:00–16:00) are noticeably quieter than the peak.
        case quietMidday
        /// Early morning hours (06:00–10:00) are noticeably quieter than the peak.
        case quietMorning
        /// Morning, midday, and evening all carry healthy ridership.
        case balanced

        /// Plain-language operating hint shown beneath the 24-hour strip.
        public func text(in language: DisplayLanguage) -> String {
            switch self {
            case .noTrips:
                language.text(
                    "No riders here yet. Connect this station to a line or wait for the area to grow.",
                    "這站目前還沒有客流，接上路線或等周邊發展就會有人搭車。"
                )
            case .quietNight:
                language.text(
                    "Few riders here at night. Evening-oriented buildings nearby can bring more late riders.",
                    "這站晚上較少人，可在周邊蓋夜間型建物帶動客流。"
                )
            case .quietMidday:
                language.text(
                    "Midday off-peak is quiet here. Shops or leisure spots nearby can fill the daytime lull.",
                    "這站白天離峰較冷清，適合在周邊增加商業或休閒設施補齊客流。"
                )
            case .quietMorning:
                language.text(
                    "Early morning is quiet here. Homes or offices nearby can build up the morning rush.",
                    "這站清晨到上午較冷清，周邊增加住宅或辦公設施可帶動早尖峰。"
                )
            case .balanced:
                language.text(
                    "Riders are well spread from morning to night, so trains stay useful all day.",
                    "這站從早到晚客流分布均衡，各時段班次都好發揮。"
                )
            }
        }

        /// SF Symbol paired with the hint.
        public var symbol: String {
            switch self {
            case .noTrips: "tram"
            case .quietNight: "moon.stars"
            case .quietMidday: "sun.max"
            case .quietMorning: "sunrise"
            case .balanced: "checkmark.circle"
            }
        }
    }

    /// Thresholds as percentages of the station's busiest hour.
    static let lowThresholdPercent: Int64 = 10
    static let mediumThresholdPercent: Int64 = 40
    static let highThresholdPercent: Int64 = 70
    /// A daytime or evening band whose average is below this percentage of the
    /// busiest hour is flagged as quiet for the operating hint.
    static let quietBandThresholdPercent: Int64 = 42

    static let morningRange = 6..<10
    static let middayRange = 10..<16
    static let nightRange = 20..<24

    /// Always 24 slots, ordered from hour 0 to hour 23.
    public let slots: [Slot]
    /// Trips in the busiest hour of the day.
    public let peak: Int64
    /// Operating hint for this station's hourly profile.
    public let hint: Hint

    /// Builds the 24-hour strip from a station's entries and exits.
    public init(flow: StationFlow) {
        let totals = (0..<24).map { hour -> Int64 in
            let entry = hour < flow.entries.count ? flow.entries[hour] : 0
            let exit = hour < flow.exits.count ? flow.exits[hour] : 0
            return max(0, entry) + max(0, exit)
        }
        self.init(totals: totals)
    }

    /// Builds the 24-hour strip from 24 hourly total trip counts (0...23).
    public init(totals: [Int64]) {
        let hours = (0..<24).map { hour -> Int64 in
            hour < totals.count ? max(0, totals[hour]) : 0
        }
        let peak = hours.max() ?? 0
        self.peak = peak
        self.slots = hours.enumerated().map { hour, trips in
            Slot(hour: hour, trips: trips, level: Self.level(for: trips, peak: peak))
        }
        self.hint = Self.detectHint(hours: hours, peak: peak)
    }

    /// Classifies `trips` relative to `peak` using exact integer arithmetic.
    public static func level(for trips: Int64, peak: Int64) -> Level {
        guard peak > 0, trips > 0 else { return .empty }
        let scaled = trips * 100
        if scaled >= peak * highThresholdPercent {
            return .high
        } else if scaled >= peak * mediumThresholdPercent {
            return .medium
        } else if scaled >= peak * lowThresholdPercent {
            return .low
        } else {
            return .empty
        }
    }

    /// Contiguous ranges of `.high` hours, earliest first.
    public var busyHours: [ClosedRange<Int>] {
        Self.contiguousRanges(of: slots.filter { $0.level == .high }.map(\.hour))
    }

    /// Contiguous ranges of `.empty` hours, earliest first.
    public var emptyHours: [ClosedRange<Int>] {
        Self.contiguousRanges(of: slots.filter { $0.level == .empty }.map(\.hour))
    }

    /// Section title for the 24-hour strip.
    public static func title(in language: DisplayLanguage) -> String {
        language.text("24-hour ridership", "24 小時客流")
    }

    /// Readout for `hour` (clamped to `0...23`).
    public func hourDetail(_ hour: Int, in language: DisplayLanguage) -> String {
        let clamped = min(max(hour, 0), 23)
        return slots[clamped].label(in: language)
    }

    /// Concise summary for accessibility: busy hours (if any) and the hint.
    public func summaryText(in language: DisplayLanguage) -> String {
        let hintText = hint.text(in: language)
        guard !busyHours.isEmpty else { return hintText }
        let spans = busyHours.map { run in
            "\(clockText(minuteOfDay: 60 * run.lowerBound))–\(run.upperBound == 23 ? "24:00" : clockText(minuteOfDay: 60 * run.upperBound + 60))"
        }
        let busyPrefix = language.text(
            "Busy \(spans.joined(separator: ", "))",
            "尖峰 \(spans.joined(separator: "、"))"
        )
        return "\(busyPrefix) · \(hintText)"
    }

    // MARK: - Private helpers

    private static func detectHint(hours: [Int64], peak: Int64) -> Hint {
        guard peak > 0 else { return .noTrips }

        // Compare the average of each band as a thousandth-ratio of peak:
        // average(band) / peak = sum(band) / (count(band) * peak).
        // To compare bands of different lengths (4 vs 6 hours) without floats,
        // compute per-mille (0...1000) of peak: (sum * 1000) / (count * peak).
        func permille(_ range: Range<Int>) -> Int64 {
            let sum = range.reduce(Int64(0)) { $0 + hours[$1] }
            let denom = Int64(range.count) * peak
            guard denom > 0 else { return 0 }
            return (sum * 1_000) / denom
        }

        let night = permille(nightRange)
        let midday = permille(middayRange)
        let morning = permille(morningRange)
        let threshold = quietBandThresholdPercent * 10

        // Pick the quietest band that falls below the threshold; ties prefer
        // night, then midday, then morning.
        var best: (Hint, Int64)?
        for candidate in [(Hint.quietNight, night), (.quietMidday, midday), (.quietMorning, morning)] {
            if candidate.1 < threshold {
                if let current = best {
                    if candidate.1 < current.1 {
                        best = candidate
                    }
                } else {
                    best = candidate
                }
            }
        }
        return best?.0 ?? .balanced
    }

    private static func contiguousRanges(of hours: [Int]) -> [ClosedRange<Int>] {
        var runs: [ClosedRange<Int>] = []
        for hour in hours {
            if let last = runs.last, last.upperBound + 1 == hour {
                runs[runs.count - 1] = last.lowerBound...hour
            } else {
                runs.append(hour...hour)
            }
        }
        return runs
    }
}
