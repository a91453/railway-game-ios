import Foundation
import GameCore

// Decision 1088 (REF-MUSIC-MOOD-POOLS): adaptive 4-zone × 4-period (16-pool)
// ambient music engine built natively on top of the game's own sampled
// soundtrack (`MusicTune`) with reserved slots for real-instrument pool tracks.
// Pure presentation: GameCore and saved games never read or store it.

/// Broad geographic / scenic zone that colours the background music atmosphere.
public enum MusicMoodZone: String, CaseIterable, Hashable, Sendable, Codable {
    /// Urban rail corridors, metropolitan stations and dense cityscapes.
    case metro
    /// Coastlines, harbours, bays and seaside rail corridors.
    case coastal
    /// Rural plains, rice valleys, orchards and pastoral branch lines.
    case countryside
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
        case (.countryside, .english): "Countryside"
        case (.countryside, .traditionalChinese): "鄉村"
        case (.countryside, .japanese): "田園"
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
        case .countryside: "leaf"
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

/// Playback balance parameters for a single ``MusicMoodPool`` applied to the
/// game's real sampled soundtrack (``MusicTune``) and future bundled pool tracks.
public struct MusicMoodProfile: Equatable, Sendable {
    /// Subtle playback rate multiplier for the native soundtrack (`0.93...1.03`).
    public let tempoRate: Float
    /// Relative volume multiplier for the main soundtrack (`0.80...1.0`).
    public let volumeScale: Float

    public init(
        tempoRate: Float,
        volumeScale: Float
    ) {
        self.tempoRate = tempoRate
        self.volumeScale = volumeScale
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

    /// Reserved bundle resource slot for a future bespoke lossless loop recorded
    /// for this exact pool (e.g. `music-mood-coastal-dusk.caf`).
    public var customTrackResource: (name: String, extension: String) {
        ("music-mood-\(id)", "caf")
    }

    /// Reserved bundle resource slot for a future zone-level lossless loop
    /// (e.g. `music-mood-coastal.caf`).
    public var zoneTrackResource: (name: String, extension: String) {
        ("music-mood-\(zone.rawValue)", "caf")
    }

    /// Ordered candidate bundle tracks for future real-instrument recordings
    /// (e.g. rendered with `tools/audio/chamber_bank.py`), checking pool-specific
    /// slots before zone-level fallbacks. Lossless `.caf` slots are reserved for
    /// seamless loops; `.m4a` slots ring out once between turns.
    public var bundledTracks: [MusicTrack] {
        [
            MusicTrack(name: "music-mood-\(id)", fileExtension: "caf", loopsSeamlessly: true),
            MusicTrack(name: "music-mood-\(id)", fileExtension: "m4a", loopsSeamlessly: false),
            MusicTrack(name: "music-mood-\(zone.rawValue)", fileExtension: "caf", loopsSeamlessly: true),
            MusicTrack(name: "music-mood-\(zone.rawValue)", fileExtension: "m4a", loopsSeamlessly: false),
        ]
    }

    /// Ordered candidate bundle resources derived from ``bundledTracks``.
    public var bundledTrackResources: [(name: String, extension: String)] {
        bundledTracks.map { ($0.name, $0.fileExtension) }
    }

    /// Candidate bundle filenames (with extension) in lookup priority order,
    /// e.g. `["music-mood-coastal-dusk.caf", "music-mood-coastal-dusk.m4a",
    /// "music-mood-coastal.caf", "music-mood-coastal.m4a"]`.
    public var bundledTrackNames: [String] {
        bundledTrackResources.map { "\($0.name).\($0.extension)" }
    }

    /// Playback balance profile unique to each of the 16 pools.
    public var profile: MusicMoodProfile {
        switch (zone, period) {
        // MARK: Metro
        case (.metro, .dawn):
            MusicMoodProfile(tempoRate: 1.00, volumeScale: 0.93)
        case (.metro, .day):
            MusicMoodProfile(tempoRate: 1.03, volumeScale: 1.00)
        case (.metro, .dusk):
            MusicMoodProfile(tempoRate: 0.98, volumeScale: 0.95)
        case (.metro, .night):
            MusicMoodProfile(tempoRate: 0.95, volumeScale: 0.84)

        // MARK: Coastal
        case (.coastal, .dawn):
            MusicMoodProfile(tempoRate: 0.99, volumeScale: 0.92)
        case (.coastal, .day):
            MusicMoodProfile(tempoRate: 1.01, volumeScale: 0.98)
        case (.coastal, .dusk):
            MusicMoodProfile(tempoRate: 0.96, volumeScale: 0.94)
        case (.coastal, .night):
            MusicMoodProfile(tempoRate: 0.94, volumeScale: 0.82)

        // MARK: Countryside
        case (.countryside, .dawn):
            MusicMoodProfile(tempoRate: 0.99, volumeScale: 0.91)
        case (.countryside, .day):
            MusicMoodProfile(tempoRate: 1.01, volumeScale: 0.97)
        case (.countryside, .dusk):
            MusicMoodProfile(tempoRate: 0.97, volumeScale: 0.93)
        case (.countryside, .night):
            MusicMoodProfile(tempoRate: 0.94, volumeScale: 0.83)

        // MARK: Mountain
        case (.mountain, .dawn):
            MusicMoodProfile(tempoRate: 0.98, volumeScale: 0.91)
        case (.mountain, .day):
            MusicMoodProfile(tempoRate: 1.00, volumeScale: 0.96)
        case (.mountain, .dusk):
            MusicMoodProfile(tempoRate: 0.96, volumeScale: 0.93)
        case (.mountain, .night):
            MusicMoodProfile(tempoRate: 0.94, volumeScale: 0.81)

        // MARK: Nordic
        case (.nordic, .dawn):
            MusicMoodProfile(tempoRate: 0.97, volumeScale: 0.90)
        case (.nordic, .day):
            MusicMoodProfile(tempoRate: 0.99, volumeScale: 0.94)
        case (.nordic, .dusk):
            MusicMoodProfile(tempoRate: 0.95, volumeScale: 0.91)
        case (.nordic, .night):
            MusicMoodProfile(tempoRate: 0.93, volumeScale: 0.80)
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
            if matchesAny(combined, keywords: countrysideKeywords) {
                return .countryside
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
                // East Rift Valley (Chishang, Guanshan, Yuli), Lanyang Plain (Dongshan), Jiji & central plains
                if ((23.00...23.75).contains(lat) && (121.15...121.45).contains(lon))
                    || ((24.60...24.78).contains(lat) && (121.65...121.82).contains(lon))
                    || ((23.62...23.92).contains(lat) && (120.32...120.88).contains(lon))
                {
                    return .countryside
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
                // New Territories northern agricultural plains (Yuen Long / Kam Tin / Fanling)
                if (22.43...22.52).contains(lat) && (113.98...114.18).contains(lon) {
                    return .countryside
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
                // Saga / Chikugo rural plains
                if (33.15...33.36).contains(lat) && (130.15...130.65).contains(lon) {
                    return .countryside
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
        "阿里山", "平溪", "內灣", "十分", "菁桐", "奮起湖", "烏來", "陽明山",
        "霧島", "阿蘇", "大帽山", "山頂", "林鐵", "森林", "溪谷", "高原",
        "alishan", "pingxi", "neiwan", "shifen", "jingtong", "fenqihu",
        "wulai", "yangmingshan", "kirishima", "aso", "tai mo shan", "mountain", "peak", "highland", "forest"
    ]

    private static let countrysideKeywords: [String] = [
        "池上", "關山", "玉里", "瑞穗", "富里", "冬山", "三星", "集集", "車埕", "二水", "水里", "田中", "美濃",
        "元朗", "錦田", "粉嶺", "上水", "佐賀", "久留米", "鳥栖", "大村",
        "鄉村", "田園", "農田", "稻田", "縱谷",
        "chishang", "guanshan", "yuli", "dongshan", "jiji", "checheng", "ershui", "shuili",
        "yuen long", "kam tin", "saga", "kurume", "countryside", "rural", "valley", "paddy"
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
