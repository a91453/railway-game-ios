import Foundation
import GameCore

// Decision 1285 (Metal phase 3B): rain and snow on the 3D map's surfaces.
// Under rain the ground, the roads, the platforms and the roofs darken, and
// the smooth ones take a soft sheen of the sky; on a map under snow, snow
// settles on what faces up. Neither under a roof: while it rains or snows,
// and until the ground has dried, the sun's shadow map (decision 357) is
// drawn from straight above instead of from the sun, and what it then
// holds is which places are open to the sky. An overcast sky casts no
// hard shadows, so nothing is lost while the map is lent, and no second
// map is made. Here are the rules; `Map3DShaders.metal` draws them
// (`map3dWeathered`, `map3dOpenSky`).

/// Decision 1285: which way the 3D map's one depth map looks, the sun's
/// (its shadows, decision 357) or straight down (the rain's shelter), and
/// how much of each use shows. The two never show at once: one fades out
/// (``fadeSeconds``), the map is drawn again the other way, and only once
/// it is does the other fade in, so a frame never reads a map drawn for
/// the other use.
public struct Map3DShelter: Hashable, Sendable {
    /// Whether the map is asked to look straight down.
    public private(set) var looksDown: Bool
    /// How much of the sun's shadows shows, 0 to 1 (times
    /// ``Map3DSunShadow/strength(_:)``).
    public private(set) var sunShare: Float
    /// How much the shelter is trusted, 0 (everything is open to the sky)
    /// to 1.
    public private(set) var shelterShare: Float

    /// The first frame's: at once the sun's, or asked to look down with
    /// nothing sheltered until the map has been drawn so.
    public init(wantsShelter: Bool = false) {
        looksDown = wantsShelter
        sunShare = wantsShelter ? 0 : 1
        shelterShare = 0
    }

    public static let fadeSeconds = 0.8

    /// The way the shelter's map looks: from straight above.
    public static let overhead = Map3DPoint.up

    /// Whether a map drawn for `region` looks straight down: exactly, as
    /// the shader tells it (`map3dLooksDown`), which the sun's own way
    /// never is, not even overhead at noon in the tropics.
    public static func looksDown(_ region: Map3DSunShadow.Region) -> Bool {
        region.sun.x == 0 && region.sun.z == 0 && region.sun.y > 0
    }

    /// `elapsed` seconds on: `wantsShelter` while rain or snow falls or
    /// lies (``Map3DSurfaceWeather/wantsShelter``); `drawnLooksDown` is
    /// what the map now holds (`nil`: none is drawn).
    public mutating func advance(wantsShelter: Bool, drawnLooksDown: Bool?, elapsed: Double) {
        let step = Float(min(max(elapsed, 0), 1) / Self.fadeSeconds)
        if wantsShelter {
            sunShare = max(0, sunShare - step)
            if sunShare <= 0 { looksDown = true }
            shelterShare = looksDown && drawnLooksDown == true ? min(1, shelterShare + step) : 0
        } else {
            shelterShare = max(0, shelterShare - step)
            if shelterShare <= 0 { looksDown = false }
            // With no map drawn there are no sun shadows to fade in; the
            // share is ready for when one is.
            if !looksDown, drawnLooksDown != true { sunShare = min(1, sunShare + step) }
        }
    }

    /// Decision 357's rows (``Map3DSunShadow/rows(_:lighting:taps:)``) with
    /// the sun's shadows as strong as this lets them be: none while the
    /// map is the shelter's.
    public func sunRows(_ rows: [Float]) -> [Float] {
        guard rows.count > 16 else { return rows }
        var shown = rows
        shown[16] *= sunShare
        return shown
    }

    /// Decision 232's soft shadows' strength: `alone` with no sun shadows
    /// beside them, `withSun` with (``Map3DSunShadow/blobStrength(_:drawn:)``),
    /// by how much of the sun's show.
    public func blobStrength(alone: Float, withSun: Float) -> Float {
        if sunShare >= 1 { return withSun }
        if sunShare <= 0 { return alone }
        return alone + (withSun - alone) * sunShare
    }

    /// Decision 1295: how often the depth map is redrawn while the camera
    /// moves. By night, the map is drawn solely from straight above as rain
    /// shelter (no hard sun shadows and no rotating sun direction), so it
    /// uses at least ``Map3DSunShadow/loweredInterval`` (1.0 s) instead of
    /// the daytime 0.25 s shadow cadence.
    public static func redrawInterval(planInterval: Double, looksDown: Bool, sunStrength: Float) -> Double {
        looksDown && sunStrength <= 0 ? max(planInterval, Map3DSunShadow.loweredInterval) : planInterval
    }

    /// Decision 1400: how far the square's middle may move, as a share of
    /// its half side, before the shelter's map is redrawn at once instead
    /// of after ``redrawInterval(planInterval:looksDown:sunStrength:)``.
    public static let jumpShare: Float = 0.5

    /// Decision 1400 (L51 P3-6): whether a map drawn for `drawn` is redrawn
    /// for `wanted` without waiting out the interval: when the map changes
    /// hands (the sun's to the shelter's or back), or when the shelter's
    /// square has moved ``jumpShare`` of its half side or more, so a fast
    /// pan never leaves the view's middle outside the map for a second. A
    /// still camera asks nothing (the drawn map is not stale), and small
    /// moves keep the interval.
    public static func redrawsAtOnce(drawn: Map3DSunShadow.Region, wanted: Map3DSunShadow.Region) -> Bool {
        let down = Self.looksDown(wanted)
        if Self.looksDown(drawn) != down { return true }
        guard down else { return false }
        let dx = wanted.centre.x - drawn.centre.x, dz = wanted.centre.z - drawn.centre.z
        let reach = wanted.extent * jumpShare
        return dx * dx + dz * dz >= reach * reach
    }
}

/// Decision 1285: everything the weather does to the 3D map that takes
/// time, kept from frame to frame: the surfaces wetting and drying
/// (``Map3DWeather/Surface``), the depth map changing hands
/// (``Map3DShelter``) and the wind rising and falling
/// (``Map3DFoliage/Wind``). The view advances it once a frame and reads the
/// rows the shaders take.
public struct Map3DSurfaceWeather: Sendable {
    public private(set) var surface: Map3DWeather.Surface
    public private(set) var shelter: Map3DShelter
    public private(set) var wind: Map3DFoliage.Wind
    private var last: (time: Double, gameSecond: Int64?)?
    /// Decision 2419: whether the map lies under snow all winter
    /// (``Map3DSnowGround``, Rovaniemi's), whatever falls now: its ground
    /// is not dimmed as far by night (``Map3DNight/snowDim``).
    public var liesUnderSnow = false

    public init() {
        surface = .dry
        shelter = Map3DShelter()
        wind = Map3DFoliage.Wind()
    }

    /// Whether the depth map should be the shelter's: rain or snow is
    /// falling, what it left still shows, or (decision 1299) at night when
    /// sun shadows are off and road light pools check overhead bridge clearance.
    public static func wantsShelter(rain: Map3DRain, surface: Map3DWeather.Surface, nightOverhead: Bool = false) -> Bool {
        rain.amount > 0 || !surface.isDry || nightOverhead
    }

    /// One frame on, at `time` seconds (any clock): under `rain`, the
    /// game's clock at `gameSecond` (`nil`: unknown), `paused` or not,
    /// with Reduce Motion (`reduceMotion`), the depth map holding
    /// `drawnLooksDown` (``Map3DShelter/advance(wantsShelter:drawnLooksDown:elapsed:)``),
    /// and `nightOverhead` (decision 1299: clear-night overhead bridge clearance).
    /// The first frame shows the day's weather as it is by now: wet
    /// through on a day of rain, not wetting from dry. Paused, the ground
    /// neither wets nor dries, and the wind comes to rest.
    public mutating func advance(to time: Double, rain: Map3DRain, gameSecond: Int64?, paused: Bool, reduceMotion: Bool, drawnLooksDown: Bool?, nightOverhead: Bool = false) {
        let goal = Map3DWeather.Surface.settled(under: rain)
        let still = paused || reduceMotion
        guard let last else {
            surface = goal
            shelter = Map3DShelter(wantsShelter: Self.wantsShelter(rain: rain, surface: goal, nightOverhead: nightOverhead))
            wind = Map3DFoliage.Wind(still: still)
            self.last = (time, gameSecond)
            return
        }
        let elapsed = max(time - last.time, 0)
        var game = 0.0
        if let gameSecond, let was = last.gameSecond, gameSecond > was { game = Double(gameSecond - was) }
        if !paused { surface = surface.advanced(toward: goal, seconds: elapsed, gameSeconds: game) }
        shelter.advance(wantsShelter: Self.wantsShelter(rain: rain, surface: surface, nightOverhead: nightOverhead), drawnLooksDown: drawnLooksDown, elapsed: elapsed)
        wind.advance(still: still, elapsed: elapsed)
        self.last = (time, gameSecond)
    }

    /// Where the surfaces' row starts among the uniforms' floats
    /// (`Map3DUniforms.surface` in `Map3DShaders.metal`).
    public static let uniformOffset = 144

    /// The rows the shaders read after decision 357's: the surfaces' (how
    /// wet, how much snow, how much the shelter is trusted, whether the
    /// map lies under snow: ``liesUnderSnow``), then the
    /// two a draw of trees fills (``Map3DFoliage/uniforms(_:nearTree:foliage:)``),
    /// all 0 for the frame: 12 floats. With no depth map drawn this frame
    /// (`mapDrawn` false: underground, far out, a quality without one)
    /// nothing is sheltered.
    public func rows(mapDrawn: Bool) -> [Float] {
        let shown = surface.shown
        return [shown.wetness, shown.snowCover, mapDrawn ? shelter.shelterShare : 0, liesUnderSnow ? 1 : 0] + [Float](repeating: 0, count: Map3DFoliage.uniformFloats)
    }
}

/// Decision 1285: how a wet or snowed-on face is drawn, the numbers the
/// shader holds (`map3dWeathered`) and the same sums for the tests.
public enum Map3DWetSurface {
    /// What a face is to the rain.
    public enum Kind: Hashable, Sendable {
        /// Asphalt, a platform's paving, concrete, a roof, sheet metal, a
        /// slab track's bed, a rail's top: darker when wet, with a sheen
        /// of the sky toward the edge of sight.
        case smooth
        /// Ballast, grass, soil, a tree's crown: only darker and a little
        /// deeper in colour; no sheen, which reads as plastic on them.
        case porous
        /// Glass, water, a lamp, a train: left as they are.
        case none
    }

    /// How much darker a wet smooth face and a wet porous one are, as a
    /// share of their colour.
    public static let smoothDarkening: Float = 0.34
    public static let porousDarkening: Float = 0.24
    /// How much deeper in colour a wet porous face is.
    public static let porousSaturation: Float = 0.12
    /// A wall takes this share of the wet a face that looks up takes
    /// (with the shelter, a wall under its own roof's edge takes less
    /// still); a face that looks down takes none.
    public static let wallShare: Float = 0.35
    /// The sheen: Fresnel's share head on, and how much of a mirror a wet
    /// smooth face is at the edge of sight.
    public static let sheenHeadOn: Float = 0.03
    public static let sheenShare: Float = 0.55
    /// After dark the darkening is this share of the day's: the night is
    /// dark enough, and what a wet street shows then is its lamps.
    public static let nightShare: Float = 0.5
    /// Fresh snow's colour, the palette's pavement white a step bluer
    /// (``Map3DSnowGround/field`` is the ground's).
    public static let snowColour: UInt32 = 0xEDF2F8
    /// ``snowColour``'s red, green and blue, 0 to 1.
    static let snowTint = SIMD3<Float>(0xED, 0xF2, 0xF8) / 255
    /// How much of the snow each surface holds: the open ground and the
    /// roofs most, the roads less (traffic), the track's bed least, so the
    /// line still shows on the white; a rail's top none.
    public static let snowOnGround: Float = 0.85
    public static let snowOnPaving: Float = 0.6
    public static let snowOnRoad: Float = 0.45
    public static let snowOnTrackBed: Float = 0.25

    /// A rail's top (``Map3DPalette/railTop``), which the shader knows by
    /// its colour: the one plain face that is smooth.
    public static let railTop = Map3DPalette.railTop

    /// The kind of a face on ``Map3DSurface`` `surface`.
    public static func kind(of surface: Map3DSurface) -> Kind {
        switch surface {
        case .paving, .concrete, .roof, .metalSheet, .crosswalk, .laneArrows: .smooth
        default: .porous
        }
    }

    /// How much darker a face of `kind` is drawn, 0 to 1 of its colour:
    /// `wet` is how wet it is there (the ground's wetness times how open
    /// to the sky and how much it faces up), `night` how far the night
    /// has fallen (the shader's `map3dNightFall`) and `kept` whether the
    /// night leaves it lit (decision 721: the player's track bed, 1).
    /// After dark what the night keeps lit is not darkened at all, so the
    /// line is no harder to see in the rain than on a dry night.
    public static func darkening(_ kind: Kind, wet: Float, night: Float, kept: Float) -> Float {
        let most: Float = switch kind {
        case .smooth: smoothDarkening
        case .porous: porousDarkening
        case .none: 0
        }
        return most * wet * (1 - kept * night) * (1 + (nightShare - 1) * night)
    }

    /// Decision 2313: how a road under a street light gives its light back.
    public struct LampReflection: Equatable, Sendable {
        /// The light's own colour, dry, wet or under snow.
        public let colour: UInt32
        /// How much of the light a wet road mirrors toward the eye, 0 to 1.
        public let mirror: Float
        /// How much of it the ground scatters every way, 0 to 1.
        public let scatter: Float
    }

    /// Decision 2313: a road's reflection of a street light `light` (the
    /// region's, ``Map3DStreetRegion/mainLampLight``, or an old stretch's
    /// sodium; with none told, the warm white every map had), `wet` and
    /// under `snow` 0 to 1. Snow mirrors nothing and scatters most of the
    /// light, so a street under it is lit softly.
    public static func lampReflection(_ light: Map3DLampLight = .warmLED, wet: Float, snow: Float = 0) -> LampReflection {
        let wet = min(max(wet, 0), 1), snow = min(max(snow, 0), 1)
        let dry = roadScatter * (1 - smoothDarkening * nightShare * wet)
        return LampReflection(colour: light.colour, mirror: sheenShare * wet * (1 - snow), scatter: dry + (snowScatter - dry) * snow)
    }

    /// How much light asphalt and fresh snow scatter (their albedos).
    static let roadScatter: Float = 0.12
    static let snowScatter: Float = 0.80

    /// How much of the sky a wet smooth face mirrors, 0 to 1, seen at
    /// `cosine` of the angle from straight on.
    public static func sheen(wet: Float, cosine: Float) -> Float {
        let away = 1 - min(max(cosine, 0), 1)
        return (sheenHeadOn + (1 - sheenHeadOn) * away * away * away * away * away) * sheenShare * wet
    }
}
