import Foundation
import GameCore

/// ARCHITECTURE decision 277: how the day's weather changes the native 3D
/// map's light. The values are `Railway/town-scene-reference-clean/`'s
/// (`source/weather.js` `PRESETS`, `applyLighting`): under rain the sun is
/// weaker by day, the light and the sky greyer and bluer, the fog nearer
/// and greyer. What day it rains is GameCore's own weather
/// (``MapWeather``, decision 162), not the reference's dice; the
/// reference's cloudy days are not GameCore weathers. Decision 833: its
/// snowy day is a day of rain on a map under snow (``Map3DRegionLook/snow``).
public struct Map3DWeather: Hashable, Sendable {
    /// The sun's strength by day and at night, as a share.
    public var daySunScale: Float
    public var nightSunScale: Float
    /// The sky's and the ground's ambient light by day and at night.
    public var dayHemiScale: Float
    public var nightHemiScale: Float
    /// What the sky behind the map (and a little the sun) turns toward.
    public var skyTint: UInt32
    public var skyMix: Float
    /// What the ambient light from the sky turns toward.
    public var hemiTint: UInt32
    public var hemiMix: Float
    /// What the ambient light from the ground turns toward.
    public var groundTint: UInt32
    public var groundMix: Float
    /// The fog's colour, and where it starts and ends, as shares.
    public var fogTint: UInt32
    public var fogMix: Float
    public var fogNear: Float
    public var fogFar: Float

    /// A clear day: the light as it is (`PRESETS.sunny`).
    public static let clear = Map3DWeather(daySunScale: 1, nightSunScale: 1, dayHemiScale: 1, nightHemiScale: 1,
                                           skyTint: 0xFFFFFF, skyMix: 0, hemiTint: 0xFFFFFF, hemiMix: 0,
                                           groundTint: 0xFFFFFF, groundMix: 0, fogTint: 0xFFFFFF, fogMix: 0,
                                           fogNear: 1, fogFar: 1)

    /// A day of rain (`PRESETS.rain`).
    public static let rain = Map3DWeather(daySunScale: 0.56, nightSunScale: 0.94, dayHemiScale: 0.92, nightHemiScale: 1,
                                          skyTint: 0x66778A, skyMix: 0.24, hemiTint: 0x8392A3, hemiMix: 0.1,
                                          groundTint: 0x68737F, groundMix: 0.12, fogTint: 0x586777, fogMix: 0.24,
                                          fogNear: 0.84, fogFar: 0.76)

    /// Decision 833: a day of snow (`PRESETS.snow`): the sun a little
    /// weaker, the light and the sky paler and bluer, the fog a little
    /// nearer and pale.
    public static let snow = Map3DWeather(daySunScale: 0.9, nightSunScale: 0.98, dayHemiScale: 0.98, nightHemiScale: 1,
                                          skyTint: 0xC4D1DF, skyMix: 0.14, hemiTint: 0xC4D0DC, hemiMix: 0.08,
                                          groundTint: 0xA3ADB7, groundMix: 0.08, fogTint: 0xBAC6D1, fogMix: 0.18,
                                          fogNear: 0.9, fogFar: 0.84)

    /// The light of the day's weather on the map: rain for rain, a
    /// thunderstorm and a typhoon (their lightning and heavier rain are the
    /// rain streaks', ``Map3DRain``, decision 320). Decision 833: on a
    /// map under snow (`snow`) they are a day of snow.
    public init(_ weather: MapWeather, snow: Bool = false) {
        switch weather.sky {
        case .clear: self = .clear
        case .rain, .thunderstorm, .typhoon: self = snow ? .snow : .rain
        }
    }

    /// Decision 833 & 2582 (H10): the light of the day's weather over `world`'s
    /// map — snow's during a northern map's October–May snow season
    /// (``Map3DSnowGround/covers(_:)``), rain's during June–September and on
    /// every other map.
    public init(world: GameWorld) {
        self.init(MapWeather(world: world), snow: Map3DSnowGround.covers(world))
    }

    init(daySunScale: Float, nightSunScale: Float, dayHemiScale: Float, nightHemiScale: Float,
         skyTint: UInt32, skyMix: Float, hemiTint: UInt32, hemiMix: Float,
         groundTint: UInt32, groundMix: Float, fogTint: UInt32, fogMix: Float, fogNear: Float, fogFar: Float) {
        self.daySunScale = daySunScale
        self.nightSunScale = nightSunScale
        self.dayHemiScale = dayHemiScale
        self.nightHemiScale = nightHemiScale
        self.skyTint = skyTint
        self.skyMix = skyMix
        self.hemiTint = hemiTint
        self.hemiMix = hemiMix
        self.groundTint = groundTint
        self.groundMix = groundMix
        self.fogTint = fogTint
        self.fogMix = fogMix
        self.fogNear = fogNear
        self.fogFar = fogFar
    }

    /// How long one weather takes to turn into the next on screen, in
    /// seconds (`TRANSITION_SECONDS`).
    public static let changeSeconds: Double = 2

    /// `share` of the way from this weather to `other` (`blendProfile`):
    /// each number and each colour's channels in a straight line.
    public func blended(to other: Map3DWeather, share: Float) -> Map3DWeather {
        let t = min(max(share, 0), 1)
        func mix(_ a: Float, _ b: Float) -> Float { a + (b - a) * t }
        func mix(_ a: UInt32, _ b: UInt32) -> UInt32 {
            (0..<3).reduce(UInt32(0)) { colour, channel in
                let shift = UInt32(channel * 8)
                let p = Float((a >> shift) & 0xFF), q = Float((b >> shift) & 0xFF)
                return colour | UInt32((p + (q - p) * t).rounded()) << shift
            }
        }
        return Map3DWeather(daySunScale: mix(daySunScale, other.daySunScale), nightSunScale: mix(nightSunScale, other.nightSunScale),
                            dayHemiScale: mix(dayHemiScale, other.dayHemiScale), nightHemiScale: mix(nightHemiScale, other.nightHemiScale),
                            skyTint: mix(skyTint, other.skyTint), skyMix: mix(skyMix, other.skyMix),
                            hemiTint: mix(hemiTint, other.hemiTint), hemiMix: mix(hemiMix, other.hemiMix),
                            groundTint: mix(groundTint, other.groundTint), groundMix: mix(groundMix, other.groundMix),
                            fogTint: mix(fogTint, other.fogTint), fogMix: mix(fogMix, other.fogMix),
                            fogNear: mix(fogNear, other.fogNear), fogFar: mix(fogFar, other.fogFar))
    }

    /// One weather turning into the next over ``changeSeconds``: what the
    /// 3D map shows `seconds` (any clock) after the change began.
    public struct Change: Hashable, Sendable {
        public let from: Map3DWeather
        public let to: Map3DWeather
        public let began: Double

        public init(from: Map3DWeather, to: Map3DWeather, began: Double) {
            self.from = from
            self.to = to
            self.began = began
        }

        public func weather(at seconds: Double) -> Map3DWeather {
            from.blended(to: to, share: Float((seconds - began) / Map3DWeather.changeSeconds))
        }
    }
}

// MARK: - Decision 1285: the ground wet, and fresh snow on it

extension Map3DWeather {
    /// Decision 1285: what the weather has left on the 3D map's surfaces:
    /// how wet they are under rain, and how much fresh snow lies on them on
    /// a map under snow. The light turns with the weather in two seconds
    /// (``changeSeconds``); the ground does not: it wets as the rain goes on
    /// and dries after it, and snow settles and melts, each at its own
    /// steady pace (``advanced(toward:seconds:gameSeconds:)``). Only
    /// drawing: what day it rains is GameCore's (``MapWeather``).
    public struct Surface: Hashable, Sendable {
        /// 0 dry to 1 wet through.
        public var wetness: Float
        /// 0 none to 1 the fresh snow settled.
        public var snowCover: Float

        public init(wetness: Float, snowCover: Float) {
            self.wetness = min(max(wetness, 0), 1)
            self.snowCover = min(max(snowCover, 0), 1)
        }

        /// A clear day's, once dried.
        public static let dry = Surface(wetness: 0, snowCover: 0)

        /// What `rain` brings the ground to if it goes on: wet through
        /// under rain, a thunderstorm and a typhoon alike; under falling
        /// snow (a map under snow, ``Map3DRain/snow``) covered and not
        /// wet; dry on a clear day.
        public static func settled(under rain: Map3DRain) -> Surface {
            guard rain.amount > 0 else { return .dry }
            return rain.snow ? Surface(wetness: 0, snowCover: 1) : Surface(wetness: 1, snowCover: 0)
        }

        /// How long the ground takes to wet through, to dry, for the snow
        /// to settle and to melt, in seconds on the screen; and the same
        /// in seconds of the game's clock, whichever comes first, so the
        /// change is seen at 1× and is not still going hours of game time
        /// later at 600×: a rain that ends at midnight has dried by 01:30,
        /// before any sunrise.
        public static let wettingSeconds = 40.0
        public static let dryingSeconds = 90.0
        public static let settlingSeconds = 60.0
        public static let meltingSeconds = 120.0
        public static let wettingGameSeconds = 20.0 * 60
        public static let dryingGameSeconds = 90.0 * 60
        public static let settlingGameSeconds = 60.0 * 60
        public static let meltingGameSeconds = 180.0 * 60
        /// The longest a frame counts for, in seconds on the screen: the
        /// map left and opened again does not jump.
        public static let longestStep = 0.5

        /// The surfaces `seconds` on the screen and `gameSeconds` of the
        /// game's clock later, on their way to `goal`: each number moves
        /// toward it in a straight line at its own pace and stops there.
        public func advanced(toward goal: Surface, seconds: Double, gameSeconds: Double = 0) -> Surface {
            let real = min(max(seconds, 0), Self.longestStep), game = max(gameSeconds, 0)
            func moved(_ value: Float, to goal: Float, up: (real: Double, game: Double), down: (real: Double, game: Double)) -> Float {
                let pace = goal > value ? up : down
                let step = Float(max(real / pace.real, game / pace.game))
                return goal > value ? min(goal, value + step) : max(goal, value - step)
            }
            return Surface(wetness: moved(wetness, to: goal.wetness, up: (Self.wettingSeconds, Self.wettingGameSeconds),
                                          down: (Self.dryingSeconds, Self.dryingGameSeconds)),
                           snowCover: moved(snowCover, to: goal.snowCover, up: (Self.settlingSeconds, Self.settlingGameSeconds),
                                            down: (Self.meltingSeconds, Self.meltingGameSeconds)))
        }

        /// As the shaders show it: each number eased at both ends
        /// (`x²(3 − 2x)`), so neither the first drops nor the last damp
        /// patch come or go at a step.
        public var shown: Surface {
            func eased(_ x: Float) -> Float { x * x * (3 - 2 * x) }
            return Surface(wetness: eased(wetness), snowCover: eased(snowCover))
        }

        /// Whether anything of it shows.
        public var isDry: Bool { wetness <= 0 && snowCover <= 0 }
    }
}
