import Foundation
import GameCore

/// Decision 1243 (PR-A1) + Decision 1652: 3D biome ambience beds (including `.metro`
/// urban bed and harbor/waterfront bed), mountain/nordic/metro water-bridge layers,
/// and sparse accents (`18–45 s`), pure presentation state derived from scenic zone,
/// in-game period, weather, camera mode, speed, and active station platform ambience
/// (smoothly ducking `.metro` up to `-6 dB` within 120 m of a platform). Never saved.
public struct BiomeAmbienceSound: Hashable, Sendable {
    /// Seamless 48 kHz AAC loop beds (`-22.0 LUFS`).
    public enum Bed: String, CaseIterable, Hashable, Sendable {
        case urbanBed = "env-urban-bed"
        case harborBed = "env-harbor-bed"
        case coastalBed = "env-coastal-bed"
        case mountainWind = "env-mountain-wind"
        case countrysideWind = "env-countryside-wind"
        case valleyBirds = "env-valley-birds"
        case streamBed = "env-stream-bed"
        case nightCrickets = "env-night-crickets"

        public var resource: (name: String, extension: String) {
            (rawValue, "m4a")
        }
    }

    /// Sparse one-shot biome accents (`18–45 s`, `-22.0 LUFS`).
    public enum Accent: String, CaseIterable, Hashable, Sendable {
        case urban01 = "env-urban-accent-01"
        case urban02 = "env-urban-accent-02"
        case harbor01 = "env-harbor-accent-01"
        case wave01 = "env-wave-01"
        case wave02 = "env-wave-02"
        case wave03 = "env-wave-03"
        case bird01 = "env-bird-01"
        case bird02 = "env-bird-02"
        case bird03 = "env-bird-03"
        case bird04 = "env-bird-04"
        case owl01 = "env-owl-01"

        public var resource: (name: String, extension: String) {
            (rawValue, "m4a")
        }
    }

    public static let cabAttenuation = 0.45
    public static let wetAttenuationDecibels = -9.0
    public static var wetAttenuation: Double { pow(10, wetAttenuationDecibels / 20.0) }
    /// Decision 1652: maximum attenuation (`-6 dB`) applied to `.metro` urban ambience
    /// when ``PlatformAmbienceSound`` is active within 120 m of a station platform.
    public static let platformDuckDecibels = -6.0
    public static var platformDuckMinGain: Double { pow(10, platformDuckDecibels / 20.0) }
    public static let secondaryWindScale = 0.45
    public static let streamLayerScale = 0.85
    public static let accentIntervalRange: ClosedRange<Double> = 18.0...45.0
    public static let maxSpeed: GameSpeed = .x60
    private static let waterBridgeFocusReachUnits: Int64 = 180 * WorldCoordinate.unitsPerMetre
    private static let harborKeywords: [String] = [
        "港", "碼頭", "維港", "維多利亞", "基隆", "旗津",
        "harbor", "harbour", "port", "pier", "waterfront", "marina", "dock", "keelung", "victoria",
    ]

    public let zone: MusicMoodZone
    public let period: MusicMoodPeriod
    public let primaryBed: Bed
    public let primaryVolume: Double
    public let secondaryBed: Bed?
    public let secondaryVolume: Double
    public let streamBed: Bed?
    public let streamVolume: Double
    public let accents: [Accent]
    public let accentVolume: Double

    public init(
        zone: MusicMoodZone,
        period: MusicMoodPeriod,
        primaryBed: Bed,
        primaryVolume: Double,
        secondaryBed: Bed? = nil,
        secondaryVolume: Double = 0,
        streamBed: Bed? = nil,
        streamVolume: Double = 0,
        accents: [Accent] = [],
        accentVolume: Double = 0
    ) {
        self.zone = zone
        self.period = period
        self.primaryBed = primaryBed
        self.primaryVolume = primaryVolume
        self.secondaryBed = secondaryBed
        self.secondaryVolume = secondaryVolume
        self.streamBed = streamBed
        self.streamVolume = streamVolume
        self.accents = accents
        self.accentVolume = accentVolume
    }

    /// Decision 1652: whether `place` names a harbor, port, pier, or urban waterfront
    /// where ``Bed/harborBed`` and ``Accent/harbor01`` fit better than open-beach surf.
    public static func isHarborPlace(_ place: CurrentPlaceName?) -> Bool {
        guard let place else { return false }
        let combined = [place.primary, place.secondary ?? ""].joined(separator: " ").lowercased()
        return harborKeywords.contains { combined.contains($0) }
    }

    /// Decision 1652: smooth ducking gain for `zone` when ``PlatformAmbienceSound`` is
    /// active within 120 m of a platform. Non-metro zones keep `1.0`; `.metro` ducks
    /// proportionally to platform crowd proximity down to ``platformDuckMinGain`` (`-6 dB`).
    public static func platformDuckGain(
        for zone: MusicMoodZone,
        platformAmbience: PlatformAmbienceSound?
    ) -> Double {
        guard zone == .metro, let platformAmbience, platformAmbience.volume > 0 else {
            return 1.0
        }
        let proximity = min(max(platformAmbience.volume, 0), 1)
        return pow(10, (platformDuckDecibels * proximity) / 20.0)
    }

    /// Primary loop bed for `(zone, period, isHarbor)`.
    public static func primaryBed(
        for zone: MusicMoodZone,
        period: MusicMoodPeriod,
        isHarbor: Bool = false
    ) -> Bed? {
        switch (zone, period) {
        case (.metro, _):
            .urbanBed
        case (.coastal, _):
            isHarbor ? .harborBed : .coastalBed
        case (.countryside, .dawn), (.countryside, .day), (.countryside, .dusk):
            .countrysideWind
        case (.countryside, .night):
            .nightCrickets
        case (.mountain, .dawn), (.mountain, .day):
            .valleyBirds
        case (.mountain, .dusk):
            .mountainWind
        case (.mountain, .night):
            .nightCrickets
        case (.nordic, _):
            .mountainWind
        }
    }

    /// Secondary wind layer for `.mountain` when primary bed is not already wind.
    public static func secondaryBed(for zone: MusicMoodZone, period: MusicMoodPeriod) -> Bed? {
        guard zone == .mountain, primaryBed(for: zone, period: period) != .mountainWind else { return nil }
        return .mountainWind
    }

    /// Water-bridge layer: mountain stream for `.mountain`/`.nordic` crossings,
    /// and harbor/waterfront bed for `.metro` river or harbor crossings.
    public static func streamBed(for zone: MusicMoodZone, overWaterBridge: Bool) -> Bed? {
        guard overWaterBridge else { return nil }
        switch zone {
        case .mountain, .nordic:
            return .streamBed
        case .metro:
            return .harborBed
        case .coastal, .countryside:
            return nil
        }
    }

    /// Sparse accent pool for `(zone, period, isWet, isHarbor, overWaterBridge)`.
    public static func accents(
        for zone: MusicMoodZone,
        period: MusicMoodPeriod,
        isWet: Bool,
        isHarbor: Bool = false,
        overWaterBridge: Bool = false
    ) -> [Accent] {
        switch zone {
        case .metro:
            guard !isWet else { return [] }
            return (isHarbor || overWaterBridge) ? [.urban01, .urban02, .harbor01] : [.urban01, .urban02]
        case .coastal:
            return isHarbor ? [.wave01, .wave02, .wave03, .harbor01] : [.wave01, .wave02, .wave03]
        case .countryside, .mountain:
            guard !isWet else { return [] }
            switch period {
            case .dawn, .day:
                return [.bird01, .bird02, .bird03, .bird04]
            case .dusk:
                return []
            case .night:
                return [.owl01]
            }
        case .nordic:
            return []
        }
    }

    /// Computes active 3D biome ambience, or `nil` outside 3D view, paused, or > 60×.
    public static func of(
        zone: MusicMoodZone,
        period: MusicMoodPeriod,
        weather: MapWeather,
        is3D: Bool,
        speed: GameSpeed,
        isPaused: Bool,
        inCab: Bool,
        overWaterBridge: Bool = false,
        isHarbor: Bool = false,
        platformAmbience: PlatformAmbienceSound? = nil
    ) -> BiomeAmbienceSound? {
        guard is3D, !isPaused, speed.tenthsPerTick <= maxSpeed.tenthsPerTick,
              let primary = primaryBed(for: zone, period: period, isHarbor: isHarbor)
        else { return nil }
        let isWet = weather.sky != .clear
        let platformDuck = platformDuckGain(for: zone, platformAmbience: platformAmbience)
        let volume = (inCab ? cabAttenuation : 1.0) * (isWet ? wetAttenuation : 1.0) * platformDuck
        let secondary = secondaryBed(for: zone, period: period)
        let stream = streamBed(for: zone, overWaterBridge: overWaterBridge)
        let accentPool = accents(
            for: zone,
            period: period,
            isWet: isWet,
            isHarbor: isHarbor,
            overWaterBridge: overWaterBridge
        )
        return BiomeAmbienceSound(
            zone: zone,
            period: period,
            primaryBed: primary,
            primaryVolume: volume,
            secondaryBed: secondary,
            secondaryVolume: secondary == nil ? 0 : volume * secondaryWindScale,
            streamBed: stream,
            streamVolume: stream == nil ? 0 : volume * streamLayerScale,
            accents: accentPool,
            accentVolume: accentPool.isEmpty ? 0 : volume
        )
    }

    /// Convenience overload reading period, weather, speed, and pause state from `world`.
    public static func of(
        world: GameWorld,
        zone: MusicMoodZone,
        is3D: Bool,
        inCab: Bool,
        overWaterBridge: Bool = false,
        isHarbor: Bool = false,
        platformAmbience: PlatformAmbienceSound? = nil
    ) -> BiomeAmbienceSound? {
        of(
            zone: zone,
            period: MusicMoodPeriod(minuteOfDay: world.clock.now.minuteOfDay),
            weather: MapWeather(world: world),
            is3D: is3D,
            speed: world.clock.speed,
            isPaused: world.clock.isPaused,
            inCab: inCab,
            overWaterBridge: overWaterBridge,
            isHarbor: isHarbor,
            platformAmbience: platformAmbience
        )
    }

    /// Whether the followed train or 3D camera focus is over a river/stream bridge.
    static func isOverWaterBridge(
        following train: Train?,
        in world: GameWorld,
        focusX: Double?,
        focusY: Double?,
        drivenOnBridge: Bool? = nil
    ) -> Bool {
        if let train {
            return drivenOnBridge ?? RunningSound.isOnBridge(train: train, in: world)
        }
        guard let focusX, let focusY, !world.terrain.water.isEmpty else { return false }
        let centerRow = Int(max(0, focusY) / Double(Land.cellLength))
        let centerCol = Int(max(0, focusX) / Double(Land.cellLength))
        var hasWater = false
        for dr in -1...1 where !hasWater {
            for dc in -1...1 {
                if world.terrain.isWater(row: centerRow + dr, column: centerCol + dc) {
                    hasWater = true
                    break
                }
            }
        }
        guard hasWater else { return false }
        let fx = Int64(focusX), fy = Int64(focusY)
        let r2 = waterBridgeFocusReachUnits * waterBridgeFocusReachUnits
        return world.network.edges.contains { edge in
            guard edge.sectionSpans.contains(where: { $0.kind == .bridge }),
                  let from = world.network.node(edge.from)?.position,
                  let to = world.network.node(edge.to)?.position
            else { return false }
            let midX = (from.x + to.x) / 2, midY = (from.y + to.y) / 2
            let pts = [(from.x, from.y), (midX, midY), (to.x, to.y)]
            return pts.contains { px, py in
                let dx = px - fx, dy = py - fy
                return dx * dx + dy * dy <= r2
            }
        }
    }

    /// Samples the next sparse accent interval within ``accentIntervalRange`` (`18–45 s`).
    public static func nextAccentInterval(using rng: inout some RandomNumberGenerator) -> Double {
        Double.random(in: accentIntervalRange, using: &rng)
    }

    /// Picks an accent from `accents`, avoiding immediate repeats when multiple exist.
    public static func pickAccent(
        from accents: [Accent],
        excluding previous: Accent?,
        using rng: inout some RandomNumberGenerator
    ) -> Accent? {
        guard !accents.isEmpty else { return nil }
        if accents.count > 1, let previous {
            let candidates = accents.filter { $0 != previous }
            if let picked = candidates.randomElement(using: &rng) {
                return picked
            }
        }
        return accents.randomElement(using: &rng)
    }
}
