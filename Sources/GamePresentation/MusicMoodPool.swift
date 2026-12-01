import Foundation
import GameCore

// Decision 1088 (REF-MUSIC-MOOD-POOLS): adaptive 4-zone × 4-period (16-pool)
// ambient music engine built natively on top of the game's own soundtrack
// (`MusicTune`) and procedural harmonic pad layer (`MusicMoodPadSynth`).
// Pure presentation: GameCore and saved games never read or store it.

/// Broad geographic / scenic zone that colours the background music atmosphere.
public enum MusicMoodZone: String, CaseIterable, Hashable, Sendable, Codable {
    /// Urban rail corridors, metropolitan stations and dense cityscapes.
    case metro
    /// Coastlines, harbours, bays and seaside rail corridors.
    case coastal
    /// Mountain branches, forest railways, gorges and highland lines.
    case mountain
    /// Northern snow-covered landscapes (e.g. Rovaniemi / Lapland).
    case nordic

    /// Player-facing name in `language`.
    public func title(in language: DisplayLanguage) -> String {
        switch (self, language) {
        case (.metro, .english): "Metro"
        case (.metro, .traditionalChinese): "都會"
        case (.metro, .japanese): "都市"
        case (.coastal, .english): "Coastal"
        case (.coastal, .traditionalChinese): "海岸"
        case (.coastal, .japanese): "海岸"
        case (.mountain, .english): "Mountain"
        case (.mountain, .traditionalChinese): "山岳"
        case (.mountain, .japanese): "山岳"
        case (.nordic, .english): "Nordic"
        case (.nordic, .traditionalChinese): "雪國"
        case (.nordic, .japanese): "雪国"
        }
    }

    /// SF Symbol representing this zone.
    public var symbolName: String {
        switch self {
        case .metro: "building.2"
        case .coastal: "water.waves"
        case .mountain: "mountain.2"
        case .nordic: "snowflake"
        }
    }
}

/// Time-of-day period derived from the in-game clock (`GameTime/minuteOfDay`).
public enum MusicMoodPeriod: String, CaseIterable, Hashable, Sendable, Codable {
    /// Early morning light (04:30–07:29).
    case dawn
    /// Daytime service hours (07:30–16:29).
    case day
    /// Golden hour and evening commute (16:30–19:29).
    case dusk
    /// Late evening and overnight stillness (19:30–04:29).
    case night

    /// Minute-of-day boundaries (inclusive start, exclusive end) for each period.
    public static let dawnStartMinute = 270   // 04:30
    public static let dayStartMinute = 450    // 07:30
    public static let duskStartMinute = 990   // 16:30
    public static let nightStartMinute = 1170 // 19:30

    /// Classifies `minuteOfDay` (wrapped cleanly into `0..<1440`) into a period.
    public init(minuteOfDay: Int) {
        let wrapped = ((minuteOfDay % 1_440) + 1_440) % 1_440
        switch wrapped {
        case Self.dawnStartMinute..<Self.dayStartMinute:
            self = .dawn
        case Self.dayStartMinute..<Self.duskStartMinute:
            self = .day
        case Self.duskStartMinute..<Self.nightStartMinute:
            self = .dusk
        default:
            self = .night
        }
    }

    /// Player-facing name in `language`.
    public func title(in language: DisplayLanguage) -> String {
        switch (self, language) {
        case (.dawn, .english): "Dawn"
        case (.dawn, .traditionalChinese): "晨光"
        case (.dawn, .japanese): "朝焼け"
        case (.day, .english): "Day"
        case (.day, .traditionalChinese): "日間"
        case (.day, .japanese): "日中"
        case (.dusk, .english): "Dusk"
        case (.dusk, .traditionalChinese): "黃昏"
        case (.dusk, .japanese): "黄昏"
        case (.night, .english): "Night"
        case (.night, .traditionalChinese): "深夜"
        case (.night, .japanese): "深夜"
        }
    }

    /// SF Symbol representing this time of day.
    public var symbolName: String {
        switch self {
        case .dawn: "sunrise"
        case .day: "sun.max"
        case .dusk: "sunset"
        case .night: "moon.stars"
        }
    }
}

/// Acoustic and procedural harmonic parameters for a single ``MusicMoodPool``.
public struct MusicMoodProfile: Equatable, Sendable {
    /// Subtle playback rate multiplier for the native soundtrack (`0.94...1.04`).
    public let tempoRate: Float
    /// Relative volume multiplier for the main soundtrack (`0.78...1.0`).
    public let volumeScale: Float
    /// Relative mix level for the procedural harmonic ambient pad (`0.14...0.30`).
    public let padGain: Float
    /// MIDI note number for the harmonic root of the ambient pad.
    public let rootMIDI: Int
    /// Semitone intervals above ``rootMIDI`` forming the pool's harmonic voicing.
    public let chordIntervals: [Int]
    /// Timbral warmth (`0` = crystalline/crisp, `1` = warm/mellow low-pass rolloff).
    public let warmth: Float
    /// Upper-harmonic sparkle and slow modulation shimmer (`0...1`).
    public let shimmer: Float
    /// Slow breathing modulation rate in Hz (snapped to integer cycles per loop).
    public let pulseHz: Double

    public init(
        tempoRate: Float,
        volumeScale: Float,
        padGain: Float,
        rootMIDI: Int,
        chordIntervals: [Int],
        warmth: Float,
        shimmer: Float,
        pulseHz: Double
    ) {
        self.tempoRate = tempoRate
        self.volumeScale = volumeScale
        self.padGain = padGain
        self.rootMIDI = rootMIDI
        self.chordIntervals = chordIntervals
        self.warmth = warmth
        self.shimmer = shimmer
        self.pulseHz = pulseHz
    }
}

/// One of the 16 adaptive music mood pools (`4 zones × 4 periods`).
public struct MusicMoodPool: Hashable, Sendable, Codable, Identifiable {
    public let zone: MusicMoodZone
    public let period: MusicMoodPeriod

    public init(zone: MusicMoodZone, period: MusicMoodPeriod) {
        self.zone = zone
        self.period = period
    }

    /// Stable identifier such as `"coastal-dusk"` or `"nordic-night"`.
    public var id: String {
        "\(zone.rawValue)-\(period.rawValue)"
    }

    /// Parses an identifier produced by ``id``.
    public init?(id: String) {
        let parts = id.split(separator: "-", maxSplits: 1)
        guard parts.count == 2,
              let zone = MusicMoodZone(rawValue: String(parts[0])),
              let period = MusicMoodPeriod(rawValue: String(parts[1]))
        else { return nil }
        self.init(zone: zone, period: period)
    }

    /// All 16 pools in deterministic zone × period order.
    public static let allCases: [MusicMoodPool] = MusicMoodZone.allCases.flatMap { zone in
        MusicMoodPeriod.allCases.map { period in
            MusicMoodPool(zone: zone, period: period)
        }
    }

    /// Default pool when no world or camera focus is active yet.
    public static let defaultPool = MusicMoodPool(zone: .metro, period: .day)

    /// Default crossfade duration in seconds when transitioning between pools.
    public static let crossfadeSeconds: Double = 2.5

    /// Player-facing combined label (e.g. "海岸・黃昏", "Coastal · Dusk", "海岸・黄昏").
    public func label(in language: DisplayLanguage) -> String {
        let z = zone.title(in: language)
        let p = period.title(in: language)
        switch language {
        case .english:
            return "\(z) · \(p)"
        case .traditionalChinese, .japanese:
            return "\(z)・\(p)"
        }
    }

    /// Reserved bundle resource slot for a future bespoke loop recorded for
    /// this exact pool (e.g. `music-mood-coastal-dusk.caf`).
    public var customTrackResource: (name: String, extension: String) {
        ("music-mood-\(id)", "caf")
    }

    /// Reserved bundle resource slot for a future zone-level loop
    /// (e.g. `music-mood-coastal.caf`).
    public var zoneTrackResource: (name: String, extension: String) {
        ("music-mood-\(zone.rawValue)", "caf")
    }

    /// Acoustic & procedural synthesis profile unique to each of the 16 pools.
    public var profile: MusicMoodProfile {
        switch (zone, period) {
        // MARK: Metro (C major / urban forward pulse)
        case (.metro, .dawn):
            MusicMoodProfile(
                tempoRate: 1.00, volumeScale: 0.93, padGain: 0.20,
                rootMIDI: 60, chordIntervals: [0, 2, 7, 14],
                warmth: 0.55, shimmer: 0.35, pulseHz: 0.375
            )
        case (.metro, .day):
            MusicMoodProfile(
                tempoRate: 1.03, volumeScale: 1.00, padGain: 0.18,
                rootMIDI: 60, chordIntervals: [0, 4, 7, 14],
                warmth: 0.42, shimmer: 0.30, pulseHz: 0.50
            )
        case (.metro, .dusk):
            MusicMoodProfile(
                tempoRate: 0.98, volumeScale: 0.95, padGain: 0.24,
                rootMIDI: 57, chordIntervals: [0, 4, 7, 11],
                warmth: 0.72, shimmer: 0.38, pulseHz: 0.375
            )
        case (.metro, .night):
            MusicMoodProfile(
                tempoRate: 0.95, volumeScale: 0.84, padGain: 0.26,
                rootMIDI: 55, chordIntervals: [0, 3, 7, 14],
                warmth: 0.84, shimmer: 0.22, pulseHz: 0.25
            )

        // MARK: Coastal (F Lydian / breezy sea horizon)
        case (.coastal, .dawn):
            MusicMoodProfile(
                tempoRate: 0.99, volumeScale: 0.92, padGain: 0.25,
                rootMIDI: 65, chordIntervals: [0, 2, 7, 12],
                warmth: 0.58, shimmer: 0.55, pulseHz: 0.25
            )
        case (.coastal, .day):
            MusicMoodProfile(
                tempoRate: 1.01, volumeScale: 0.98, padGain: 0.23,
                rootMIDI: 65, chordIntervals: [0, 4, 7, 11],
                warmth: 0.48, shimmer: 0.50, pulseHz: 0.25
            )
        case (.coastal, .dusk):
            MusicMoodProfile(
                tempoRate: 0.96, volumeScale: 0.94, padGain: 0.28,
                rootMIDI: 62, chordIntervals: [0, 4, 7, 11],
                warmth: 0.78, shimmer: 0.62, pulseHz: 0.25
            )
        case (.coastal, .night):
            MusicMoodProfile(
                tempoRate: 0.94, volumeScale: 0.82, padGain: 0.27,
                rootMIDI: 58, chordIntervals: [0, 7, 10, 14],
                warmth: 0.86, shimmer: 0.36, pulseHz: 0.125
            )

        // MARK: Mountain (D pentatonic-sus2 / airy forest mist)
        case (.mountain, .dawn):
            MusicMoodProfile(
                tempoRate: 0.98, volumeScale: 0.91, padGain: 0.26,
                rootMIDI: 62, chordIntervals: [0, 2, 7, 14],
                warmth: 0.62, shimmer: 0.58, pulseHz: 0.25
            )
        case (.mountain, .day):
            MusicMoodProfile(
                tempoRate: 1.00, volumeScale: 0.96, padGain: 0.23,
                rootMIDI: 62, chordIntervals: [0, 4, 7, 9],
                warmth: 0.56, shimmer: 0.42, pulseHz: 0.25
            )
        case (.mountain, .dusk):
            MusicMoodProfile(
                tempoRate: 0.96, volumeScale: 0.93, padGain: 0.27,
                rootMIDI: 59, chordIntervals: [0, 3, 7, 14],
                warmth: 0.76, shimmer: 0.45, pulseHz: 0.25
            )
        case (.mountain, .night):
            MusicMoodProfile(
                tempoRate: 0.94, volumeScale: 0.81, padGain: 0.28,
                rootMIDI: 57, chordIntervals: [0, 7, 12, 14],
                warmth: 0.88, shimmer: 0.28, pulseHz: 0.125
            )

        // MARK: Nordic (Eb crystalline snow / polar stillness)
        case (.nordic, .dawn):
            MusicMoodProfile(
                tempoRate: 0.97, volumeScale: 0.90, padGain: 0.27,
                rootMIDI: 63, chordIntervals: [0, 7, 12, 14],
                warmth: 0.32, shimmer: 0.78, pulseHz: 0.25
            )
        case (.nordic, .day):
            MusicMoodProfile(
                tempoRate: 0.99, volumeScale: 0.94, padGain: 0.25,
                rootMIDI: 63, chordIntervals: [0, 4, 7, 14],
                warmth: 0.28, shimmer: 0.72, pulseHz: 0.25
            )
        case (.nordic, .dusk):
            MusicMoodProfile(
                tempoRate: 0.95, volumeScale: 0.91, padGain: 0.29,
                rootMIDI: 61, chordIntervals: [0, 4, 7, 11],
                warmth: 0.46, shimmer: 0.82, pulseHz: 0.125
            )
        case (.nordic, .night):
            MusicMoodProfile(
                tempoRate: 0.93, volumeScale: 0.80, padGain: 0.30,
                rootMIDI: 58, chordIntervals: [0, 7, 14, 19],
                warmth: 0.38, shimmer: 0.88, pulseHz: 0.125
            )
        }
    }

    // MARK: - Zone & Pool Resolution

    /// Resolves the target mood pool for `world` and an optional camera focus
    /// point `(worldX, worldY)` and resolved ``CurrentPlaceName``.
    public static func resolve(
        world: GameWorld,
        worldX: Double? = nil,
        worldY: Double? = nil,
        place: CurrentPlaceName? = nil,
        elevationMetres: Double? = nil,
        isNearCoast: Bool = false
    ) -> MusicMoodPool {
        let period = MusicMoodPeriod(minuteOfDay: world.clock.now.minuteOfDay)
        let zone = resolveZone(
            world: world,
            worldX: worldX,
            worldY: worldY,
            place: place,
            elevationMetres: elevationMetres,
            isNearCoast: isNearCoast
        )
        return MusicMoodPool(zone: zone, period: period)
    }

    /// Resolves the scenic zone for `world` at `(worldX, worldY)` and `place`.
    public static func resolveZone(
        world: GameWorld,
        worldX: Double? = nil,
        worldY: Double? = nil,
        place: CurrentPlaceName? = nil,
        elevationMetres: Double? = nil,
        isNearCoast: Bool = false
    ) -> MusicMoodZone {
        let look = Map3DRegionLook(world: world)
        var latitude: Double?
        var longitude: Double?
        if let frame = RealWorldFrame(world: world) {
            if let worldX, let worldY {
                let coord = frame.coordinate(worldX: worldX, worldY: worldY)
                latitude = coord.latitude
                longitude = coord.longitude
            } else if let anchor = world.geoAnchor {
                latitude = Double(anchor.latitude) / 10_000_000.0
                longitude = Double(anchor.longitude) / 10_000_000.0
            }
        }
        return resolveZone(
            latitude: latitude,
            longitude: longitude,
            isNordic: look.snow,
            place: place,
            elevationMetres: elevationMetres,
            isNearCoast: isNearCoast
        )
    }

    /// Pure geographic + place-name classifier used by ``resolveZone(world:worldX:worldY:place:elevationMetres:isNearCoast:)``.
    public static func resolveZone(
        latitude: Double?,
        longitude: Double?,
        isNordic: Bool = false,
        place: CurrentPlaceName? = nil,
        elevationMetres: Double? = nil,
        isNearCoast: Bool = false
    ) -> MusicMoodZone {
        // 1. Snow-covered northern regions (e.g. Rovaniemi, >= 60° N).
        if isNordic || (latitude ?? 0) >= 60.0 {
            return .nordic
        }

        // 2. High elevation cue.
        if let elevationMetres, elevationMetres >= 450.0 {
            return .mountain
        }

        // 3. Place-name lexical cues (CurrentPlaceName primary + secondary).
        if let place {
            let combined = [place.primary, place.secondary ?? ""].joined(separator: " ").lowercased()
            if matchesAny(combined, keywords: mountainKeywords) {
                return .mountain
            }
            if matchesAny(combined, keywords: coastalKeywords) {
                return .coastal
            }
        }

        // 4. Geographic regions across Taiwan, Hong Kong, and Japan (Kyushu).
        if let lat = latitude, let lon = longitude {
            // Taiwan (21.5–25.5° N, 119.5–122.5° E)
            if (21.5...25.5).contains(lat) && (119.5...122.5).contains(lon) {
                // Alishan forest rail corridor
                if (23.40...23.62).contains(lat) && (120.65...120.92).contains(lon) {
                    return .mountain
                }
                // Pingxi / Shifen / Jingtong mountain branch
                if (25.00...25.09).contains(lat) && (121.70...121.86).contains(lon) {
                    return .mountain
                }
                // Neiwan highland branch
                if (24.65...24.75).contains(lat) && (121.12...121.28).contains(lon) {
                    return .mountain
                }
                // Central Mountain Range spine
                if (22.60...24.60).contains(lat) && (120.78...121.35).contains(lon) {
                    return .mountain
                }
                // East Coast (Yilan, Hualien, Taitung), North Coast (Keelung/Ruifang), Hengchun Peninsula
                if (lon >= 121.35 && lat <= 24.90)
                    || (lat >= 25.10 && lon >= 121.40)
                    || lat <= 22.15
                {
                    return .coastal
                }
                return isNearCoast ? .coastal : .metro
            }

            // Hong Kong (22.1–22.6° N, 113.8–114.5° E)
            if (22.1...22.6).contains(lat) && (113.8...114.5).contains(lon) {
                // Tai Mo Shan / mountain country parks
                if (22.39...22.43).contains(lat) && (114.09...114.16).contains(lon) {
                    return .mountain
                }
                // Victoria Harbour waterfront & southern coast
                if ((22.275...22.310).contains(lat) && (114.135...114.235).contains(lon))
                    || lat <= 22.245
                {
                    return .coastal
                }
                return isNearCoast ? .coastal : .metro
            }

            // Japan Kyushu (Fukuoka / Kumamoto / Kagoshima: 30.8–34.2° N, 129.5–132.0° E)
            if (30.8...34.2).contains(lat) && (129.5...132.0).contains(lon) {
                // Kirishima & Aso highlands
                if ((31.82...32.05).contains(lat) && (130.78...131.05).contains(lon))
                    || ((32.80...33.05).contains(lat) && (130.95...131.25).contains(lon))
                {
                    return .mountain
                }
                // Kagoshima Bay, Sakurajima & Ibusuki coast
                if (31.15...31.75).contains(lat) && (130.50...130.85).contains(lon) {
                    return .coastal
                }
                return isNearCoast ? .coastal : .metro
            }
        }

        return isNearCoast ? .coastal : .metro
    }

    private static func matchesAny(_ text: String, keywords: [String]) -> Bool {
        for keyword in keywords where text.contains(keyword) {
            return true
        }
        return false
    }

    private static let mountainKeywords: [String] = [
        "阿里山", "平溪", "內灣", "集集", "十分", "菁桐", "奮起湖", "烏來", "陽明山",
        "霧島", "阿蘇", "大帽山", "山頂", "林鐵", "森林", "溪谷", "高原",
        "alishan", "pingxi", "neiwan", "jiji", "shifen", "jingtong", "fenqihu",
        "wulai", "yangmingshan", "kirishima", "aso", "tai mo shan", "mountain", "peak", "highland", "forest"
    ]

    private static let coastalKeywords: [String] = [
        "海岸", "海濱", "漁港", "海灣", "沙灘", "燈塔", "碼頭", "維多利亞", "維港",
        "淡水", "基隆", "福隆", "頭城", "蘇澳", "花蓮", "台東", "臺東", "墾丁", "恆春", "旗津",
        "鹿兒島", "櫻島", "指宿", "博多港", "門司港", "尖沙咀", "灣仔",
        "coast", "beach", "bay", "harbour", "harbor", "pier", "waterfront", "seaside",
        "tamsui", "keelung", "hualien", "taitung", "kenting", "cijin", "victoria",
        "sakurajima", "ibusuki", "kagoshima"
    ]
}

/// Player preference for how the ambient music mood pool is chosen.
public enum MusicMoodMode: Hashable, Sendable {
    /// Automatically follows the map's scenic zone and in-game time of day.
    case automatic
    /// Manually locked to a specific mood pool.
    case locked(MusicMoodPool)

    /// Device `UserDefaults` key storing the player's choice (never saved in a game file).
    public static let storageKey = "audio.musicMoodMode"

    /// Stable serialized value (`"auto"` or `<zone>-<period>`).
    public var rawValue: String {
        switch self {
        case .automatic: "auto"
        case .locked(let pool): pool.id
        }
    }

    /// Restores a stored preference; unknown or missing values default to ``automatic``.
    public init(rawValue: String?) {
        guard let rawValue, rawValue != "auto", let pool = MusicMoodPool(id: rawValue) else {
            self = .automatic
            return
        }
        self = .locked(pool)
    }

    /// All picker choices: automatic first, followed by all 16 pools.
    public static let allChoices: [MusicMoodMode] = [.automatic] + MusicMoodPool.allCases.map { .locked($0) }

    /// Player-facing title for this mode in `language`.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .automatic:
            Self.automaticTitle(in: language)
        case .locked(let pool):
            pool.label(in: language)
        }
    }

    /// Setting row label for the mood mode picker.
    public static func settingTitle(in language: DisplayLanguage) -> String {
        switch language {
        case .english: "Music Mood"
        case .traditionalChinese: "音樂氛圍"
        case .japanese: "音楽の雰囲気"
        }
    }

    /// Setting row label for the live active mood readout.
    public static func currentMoodTitle(in language: DisplayLanguage) -> String {
        switch language {
        case .english: "Current Mood"
        case .traditionalChinese: "目前氛圍"
        case .japanese: "現在の雰囲気"
        }
    }

    /// Label for the automatic mode option.
    public static func automaticTitle(in language: DisplayLanguage) -> String {
        switch language {
        case .english: "Automatic (Follows Map & Time)"
        case .traditionalChinese: "自動隨景切換"
        case .japanese: "自動（景色と時間に連動）"
        }
    }

    /// Short player-facing explanation shown under the sound settings.
    public static func footerNote(in language: DisplayLanguage) -> String {
        switch language {
        case .english:
            "Music mood shifts gently with the map's scenery and time of day, or stays on a mood you pick."
        case .traditionalChinese:
            "音樂氛圍會隨鏡頭所見的地形與遊戲時段柔和轉換，也可手動鎖定喜愛的氛圍。"
        case .japanese:
            "音楽の雰囲気は地図の景色と時間帯に合わせて穏やかに移り変わります。好みの雰囲気に固定することもできます。"
        }
    }
}

/// Hysteresis and debounce state machine that prevents rapid mood flickering
/// while dragging across the map, while allowing immediate manual overrides.
public struct MusicMoodTracker: Sendable {
    /// Currently active pool heard by the player.
    public private(set) var activePool: MusicMoodPool
    /// Current mode (automatic or manually locked).
    public private(set) var mode: MusicMoodMode
    /// How long a new automatic target must stay steady before switching.
    public let dwellSeconds: Double
    /// Minimum time after an automatic switch before another automatic switch may commit.
    public let minimumSwitchIntervalSeconds: Double

    /// Candidate target currently waiting to satisfy ``dwellSeconds``.
    public private(set) var pendingTarget: MusicMoodPool?
    private var pendingSince: Double?
    private var lastCommittedAt: Double?
    private var lastObservedAutomaticTarget: MusicMoodPool?

    public static let defaultDwellSeconds = 4.0
    public static let defaultMinimumSwitchIntervalSeconds = 6.0

    public init(
        initialPool: MusicMoodPool = .defaultPool,
        mode: MusicMoodMode = .automatic,
        dwellSeconds: Double = defaultDwellSeconds,
        minimumSwitchIntervalSeconds: Double = defaultMinimumSwitchIntervalSeconds
    ) {
        self.mode = mode
        self.activePool = {
            if case .locked(let locked) = mode { return locked }
            return initialPool
        }()
        self.dwellSeconds = max(0, dwellSeconds)
        self.minimumSwitchIntervalSeconds = max(0, minimumSwitchIntervalSeconds)
    }

    /// Changes ``mode`` (manual lock applies immediately; returning to automatic
    /// adopts the last observed automatic target immediately when known).
    /// Returns `true` if ``activePool`` changed.
    @discardableResult
    public mutating func setMode(_ newMode: MusicMoodMode, at timestamp: Double) -> Bool {
        guard newMode != mode else { return false }
        mode = newMode
        pendingTarget = nil
        pendingSince = nil
        switch newMode {
        case .locked(let locked):
            guard activePool != locked else { return false }
            activePool = locked
            lastCommittedAt = timestamp
            return true
        case .automatic:
            if let observed = lastObservedAutomaticTarget, observed != activePool {
                activePool = observed
                lastCommittedAt = timestamp
                return true
            }
            return false
        }
    }

    /// Feeds a newly resolved automatic `target` at monotonic `timestamp` (seconds).
    /// Returns `true` only when ``activePool`` actually transitions.
    @discardableResult
    public mutating func update(target: MusicMoodPool, at timestamp: Double) -> Bool {
        lastObservedAutomaticTarget = target

        // Locked mode ignores automatic transitions.
        if case .locked(let locked) = mode {
            pendingTarget = nil
            pendingSince = nil
            if activePool != locked {
                activePool = locked
                return true
            }
            return false
        }

        // First observation before any commit adopts the scene immediately.
        if lastCommittedAt == nil {
            lastCommittedAt = timestamp
            pendingTarget = nil
            pendingSince = nil
            if activePool != target {
                activePool = target
                return true
            }
            return false
        }

        // Target matches active pool: cancel any pending switch.
        if target == activePool {
            pendingTarget = nil
            pendingSince = nil
            return false
        }

        // Start or continue dwell timer for this candidate target.
        if pendingTarget != target {
            pendingTarget = target
            pendingSince = timestamp
            return false
        }

        let since = pendingSince ?? timestamp
        let dwelt = timestamp - since
        let sinceLastSwitch = lastCommittedAt.map { timestamp - $0 } ?? .infinity

        guard dwelt >= dwellSeconds, sinceLastSwitch >= minimumSwitchIntervalSeconds else {
            return false
        }

        activePool = target
        lastCommittedAt = timestamp
        pendingTarget = nil
        pendingSince = nil
        return true
    }

    /// Seconds remaining until ``pendingTarget`` is eligible to commit, or `nil`
    /// when no automatic transition is pending.
    public func pendingDwellRemaining(at timestamp: Double) -> Double? {
        guard case .automatic = mode, pendingTarget != nil, let since = pendingSince else {
            return nil
        }
        let dwellLeft = dwellSeconds - (timestamp - since)
        let cooldownLeft = lastCommittedAt.map { minimumSwitchIntervalSeconds - (timestamp - $0) } ?? 0
        return max(0, max(dwellLeft, cooldownLeft))
    }
}

/// Pure, deterministic synthesizer that renders a seamless, fatigue-free
/// harmonic ambient pad loop for each ``MusicMoodPool`` to layer gently
/// beneath the game's native soundtrack.
public enum MusicMoodPadSynth {
    /// Sample rate in Hz (22.05 kHz is ample for warm ambient harmonic pads).
    public static let sampleRate = 22_050
    /// Loop length in seconds (integer seconds guarantee exact cycle wrapping).
    public static let durationSeconds = 8.0
    /// Total frame count for one seamless loop.
    public static let frameCount = Int(Double(sampleRate) * durationSeconds)
    /// Soft peak ceiling so the pad never crowds the native music or chimes.
    public static let peakAmplitude: Float = 0.24

    /// Renders mono floating-point samples (`-1...1`) for `pool` with exact
    /// integer cycles over ``durationSeconds`` so the loop boundary is click-free.
    public static func renderFrames(for pool: MusicMoodPool) -> [Float] {
        let profile = pool.profile
        let count = frameCount
        let duration = durationSeconds
        let sr = Double(sampleRate)
        let twoPi = 2.0 * Double.pi

        // Snap LFO breathing frequency to an exact integer number of cycles per loop.
        let lfoCycles = max(1.0, (profile.pulseHz * duration).rounded())
        let lfoInc = twoPi * lfoCycles / Double(count)

        // Precompute exact integer-cycle frequencies for each voice so sample[0] == sample[count].
        struct Voice {
            let fundamentalInc: Double
            let secondInc: Double
            let thirdInc: Double
            let shimmerInc: Double
            let weight: Double
        }

        let voices: [Voice] = profile.chordIntervals.enumerated().map { index, semitone in
            let midi = Double(profile.rootMIDI + semitone)
            let rawHz = 440.0 * pow(2.0, (midi - 69.0) / 12.0)
            let snappedCycles = max(1.0, (rawHz * duration).rounded())
            let fundInc = twoPi * snappedCycles / Double(count)
            let weight = index == 0 ? 1.0 : (index == 1 ? 0.72 : 0.55)
            return Voice(
                fundamentalInc: fundInc,
                secondInc: fundInc * 2.0,
                thirdInc: fundInc * 3.0,
                shimmerInc: fundInc * 4.0,
                weight: weight
            )
        }

        // Warmth controls upper harmonic rolloff (high warmth = mellower sine-like pad).
        let brightness = Double(1.0 - min(max(profile.warmth, 0), 1))
        let secondAmp = 0.14 + 0.18 * brightness
        let thirdAmp = 0.04 + 0.10 * brightness
        let shimmerAmp = Double(min(max(profile.shimmer, 0), 1)) * (0.04 + 0.08 * brightness)

        // Avoid Nyquist aliasing for any upper partial.
        let nyquistInc = Double.pi * 0.92
        var frames = [Float](repeating: 0, count: count)
        var maxAbs: Float = 0

        for i in 0..<count {
            let fi = Double(i)
            let breath = 0.82 + 0.18 * sin(lfoInc * fi)
            let shimmerBreath = 0.5 + 0.5 * cos(lfoInc * 2.0 * fi)
            var sample = 0.0
            for v in voices {
                var tone = sin(v.fundamentalInc * fi)
                if v.secondInc < nyquistInc {
                    tone += secondAmp * sin(v.secondInc * fi)
                }
                if v.thirdInc < nyquistInc {
                    tone += thirdAmp * sin(v.thirdInc * fi)
                }
                if v.shimmerInc < nyquistInc && shimmerAmp > 0 {
                    tone += shimmerAmp * shimmerBreath * sin(v.shimmerInc * fi)
                }
                sample += tone * v.weight
            }
            let value = Float(sample * breath)
            frames[i] = value
            let absVal = abs(value)
            if absVal > maxAbs { maxAbs = absVal }
        }

        if maxAbs > 1e-6 {
            let scale = peakAmplitude / maxAbs
            for i in 0..<count {
                frames[i] *= scale
            }
        }
        // Keep a tiny sample-rate guard reference so `sr` is used cleanly.
        _ = sr
        return frames
    }

    /// Encodes ``renderFrames(for:)`` as a 16-bit mono PCM WAV byte buffer
    /// ready for `AVAudioPlayer(data:fileTypeHint:)`.
    public static func wav(for pool: MusicMoodPool) -> [UInt8] {
        let frames = renderFrames(for: pool)
        let dataBytes = frames.count * 2
        var out: [UInt8] = []
        out.reserveCapacity(44 + dataBytes)

        func appendASCII(_ string: String) {
            out.append(contentsOf: string.utf8)
        }
        func appendUInt32LE(_ value: UInt32) {
            out.append(UInt8(value & 0xFF))
            out.append(UInt8((value >> 8) & 0xFF))
            out.append(UInt8((value >> 16) & 0xFF))
            out.append(UInt8((value >> 24) & 0xFF))
        }
        func appendUInt16LE(_ value: UInt16) {
            out.append(UInt8(value & 0xFF))
            out.append(UInt8((value >> 8) & 0xFF))
        }

        appendASCII("RIFF")
        appendUInt32LE(UInt32(36 + dataBytes))
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendUInt32LE(16)
        appendUInt16LE(1) // PCM
        appendUInt16LE(1) // Mono
        appendUInt32LE(UInt32(sampleRate))
        appendUInt32LE(UInt32(sampleRate * 2))
        appendUInt16LE(2)
        appendUInt16LE(16)
        appendASCII("data")
        appendUInt32LE(UInt32(dataBytes))

        for sample in frames {
            let clamped = min(max(sample, -1), 1)
            let pcm = Int16((clamped * 32_767.0).rounded())
            let bits = UInt16(bitPattern: pcm)
            out.append(UInt8(bits & 0xFF))
            out.append(UInt8((bits >> 8) & 0xFF))
        }
        return out
    }
}
