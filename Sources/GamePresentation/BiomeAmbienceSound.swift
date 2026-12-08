import Foundation
import GameCore

/// Decision 1243 (PR-A1): 3D biome ambience beds, mountain/nordic river-bridge
/// stream layers, and sparse nature accents (`18–45 s`), pure presentation state
/// derived from scenic zone, in-game period, weather, camera mode, and speed.
/// Urban (`.metro`) yields to ``PlatformAmbienceSound`` (`nil`). Never saved.
public struct BiomeAmbienceSound: Hashable, Sendable {
    /// Seamless 48 kHz AAC loop beds (`-22.0 LUFS`).
    public enum Bed: String, CaseIterable, Hashable, Sendable {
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

    /// Sparse one-shot natural accents (`18–45 s`, `-22.0 LUFS`).
    public enum Accent: String, CaseIterable, Hashable, Sendable {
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
    public static let secondaryWindScale = 0.45
    public static let streamLayerScale = 0.85
    public static let accentIntervalRange: ClosedRange<Double> = 18.0...45.0
    public static let maxSpeed: GameSpeed = .x60
    private static let waterBridgeFocusReachUnits: Int64 = 180 * WorldCoordinate.unitsPerMetre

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

    /// Primary loop bed from `lookup.biome_beds[zone][period]`; `nil` for `.metro`.
    public static func primaryBed(for zone: MusicMoodZone, period: MusicMoodPeriod) -> Bed? {
        switch (zone, period) {
        case (.metro, _):
            nil
        case (.coastal, _):
            .coastalBed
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

    /// River-bridge water layer for `.mountain` and `.nordic` crossings.
    public static func streamBed(for zone: MusicMoodZone, overWaterBridge: Bool) -> Bed? {
        guard overWaterBridge, zone == .mountain || zone == .nordic else { return nil }
        return .streamBed
    }

    /// Sparse natural accent pool for `(zone, period, isWet)`.
    public static func accents(for zone: MusicMoodZone, period: MusicMoodPeriod, isWet: Bool) -> [Accent] {
        switch zone {
        case .coastal:
            return [.wave01, .wave02, .wave03]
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
        case .metro, .nordic:
            return []
        }
    }

    /// Computes active 3D biome ambience, or `nil` outside 3D view, paused, > 60×, or in `.metro`.
    public static func of(
        zone: MusicMoodZone,
        period: MusicMoodPeriod,
        weather: MapWeather,
        is3D: Bool,
        speed: GameSpeed,
        isPaused: Bool,
        inCab: Bool,
        overWaterBridge: Bool = false
    ) -> BiomeAmbienceSound? {
        guard is3D, !isPaused, speed.tenthsPerTick <= maxSpeed.tenthsPerTick,
              let primary = primaryBed(for: zone, period: period)
        else { return nil }
        let isWet = weather.sky != .clear
        let volume = (inCab ? cabAttenuation : 1.0) * (isWet ? wetAttenuation : 1.0)
        let secondary = secondaryBed(for: zone, period: period)
        let stream = streamBed(for: zone, overWaterBridge: overWaterBridge)
        let accentPool = accents(for: zone, period: period, isWet: isWet)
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
        overWaterBridge: Bool = false
    ) -> BiomeAmbienceSound? {
        of(
            zone: zone,
            period: MusicMoodPeriod(minuteOfDay: world.clock.now.minuteOfDay),
            weather: MapWeather(world: world),
            is3D: is3D,
            speed: world.clock.speed,
            isPaused: world.clock.isPaused,
            inCab: inCab,
            overWaterBridge: overWaterBridge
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
