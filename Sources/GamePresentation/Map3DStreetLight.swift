import Foundation

// Decision 2326: the street lights' light on the roads as the shaders draw
// it. Decision 2313 gave each region's lights their own colour and worked
// out what a wet or snowed-on road gives back of it
// (``Map3DWetSurface/lampReflection(_:wet:snow:)``); here that becomes the
// one row `Map3DShaders.metal` reads (`Map3DUniforms.streetLamp`), and the
// same sums as the shader's for the tests. The colour is worked out once a
// frame, not once a pixel.

/// Decision 2326: a region's street lights on its roads, dry, wet and
/// under snow, by night.
public enum Map3DStreetLight {
    /// Where the row starts among the uniforms' floats: after the track's
    /// rhythm (``Map3DSpeedSense/uniformOffset``), before the near trees'.
    public static let uniformOffset = 184

    /// How far the deep night turns `colour` toward
    /// ``Map3DNightGlow/amberPoolTint``, as a share of what it turns a warm
    /// light: all of it for a light with at least as much red as blue
    /// (3000 K, sodium, a train's headlights), none for a cool one, which
    /// stays the white it is. The shader's `map3dAmberShare`.
    public static func amberShare(_ colour: SIMD3<Float>) -> Float { colour.z > colour.x ? 0 : 1 }

    /// The light the roads of `region` are lit with between and under the
    /// lights, `warmGlow` the night's depth (``Map3DNightGlow/Grade``):
    /// the region's own lamps', turned amber late at night only where they
    /// are warm. Wet, a little darker (the road scatters less, and mirrors
    /// more: `mirror`). Under snow nothing is mirrored; the light is the
    /// snow's own cool white and brighter, by how much more snow scatters
    /// than asphalt and how much of it a road holds.
    public static func onRoads(_ region: Map3DStreetRegion, surface: Map3DWeather.Surface, warmGlow: Float) -> (light: SIMD3<Float>, mirror: Float) {
        let lamp = region.mainLampLight
        let seen = Map3DWetSurface.lampReflection(lamp, wet: surface.wetness, snow: surface.snowCover)
        let held = Map3DWetSurface.lampReflection(lamp, wet: surface.wetness, snow: surface.snowCover * Map3DWetSurface.snowOnRoad)
        // The scene's colours are display colours, the scatter is light.
        let gain = powf(held.scatter / Map3DWetSurface.lampReflection(lamp, wet: 0).scatter, 1 / 2.2)
        let own = channels(seen.colour)
        let amber = mix(own, Map3DNightGlow.amberPoolTint, warmGlow * Map3DNightGlow.streetAmberMix * amberShare(own))
        return (mix(amber, Map3DWetSurface.snowTint, surface.snowCover) * gain, seen.mirror)
    }

    /// The row: the light on the roads and how much of a lamp a wet road
    /// mirrors. By day (no lights on) the shader reads neither.
    ///
    /// Decision 2419: the shader lays the light on the road as the snow
    /// leaves it, not on the asphalt under it, and ``onRoads(_:surface:warmGlow:)``
    /// has brightened the light for that snow already: taken out here, so a
    /// road under snow is as bright as it was, in the snow's own colour, and
    /// one under a bridge, where none lies, is nearer a dry one than it was.
    public static func row(_ region: Map3DStreetRegion, surface: Map3DWeather.Surface, warmGlow: Float) -> [Float] {
        let road = onRoads(region, surface: surface, warmGlow: warmGlow), light = road.light / snowBrightens(surface.snowCover)
        return [light.x, light.y, light.z, road.mirror]
    }

    /// Decision 2419: how many times as bright a main road is with `cover`
    /// of fresh snow on it as bare.
    static func snowBrightens(_ cover: Float) -> Float {
        func bright(_ colour: SIMD3<Float>) -> Float { 0.2126 * colour.x + 0.7152 * colour.y + 0.0722 * colour.z }
        let bare = channels(Map3DPalette.road(.primary))
        return bright(mix(bare, Map3DWetSurface.snowTint, cover * Map3DWetSurface.snowOnRoad)) / bright(bare)
    }

    // MARK: - The shader's sums

    /// How wide a road's pools spread under full snow: this share of their
    /// light lies evenly between the lights instead (``poolMean``).
    public static let snowSpread: Float = 0.6
    /// The pools' light averaged over a road: ``Map3DNight/roadPool``'s
    /// between, and its middle's share of a square.
    public static let poolMean: Float = 0.33

    /// How high over the road a mirrored lamp hangs, in metres, how far
    /// from its foot its picture may lie, and how much longer the picture
    /// is along the line of sight than across it (its square).
    public static let glintLamp: (height: Float, farthest: Float, long: Float) = (8, 20, 0.15)
    /// The picture's spread (the divisor of its squared metres), its
    /// strength, and the share of it seen looking straight down.
    public static let glint: (spread: Float, strength: Float, headOn: Float) = (7, 2.4, 0.3)
    /// How much a wet lamp pool's own middle brightens (its opacity's
    /// square times this and the mirror).
    public static let poolGlint: Float = 0.9

    /// How much of a lamp's picture a wet road shows at `cosine` of the
    /// angle from straight on. The shader's `map3dLampGlint`.
    public static func glintShare(mirror: Float, cosine: Float) -> Float {
        let away = 1 - min(max(cosine, 0), 1)
        return mirror * (glint.headOn + (1 - glint.headOn) * away * away)
    }

    /// A lamp's pool (``Map3DMesh/addPool(centre:ring:colour:strength:)``)
    /// as `map3dShadowFragment` draws it: `colour` its lamp's own,
    /// `opacity` the pool's there, seen at `cosine`.
    public static func pool(_ colour: UInt32, opacity: Float, warmGlow: Float, surface: Map3DWeather.Surface, mirror: Float, cosine: Float) -> (colour: SIMD3<Float>, opacity: Float) {
        let own = channels(colour)
        let amber = mix(own, Map3DNightGlow.amberPoolTint, warmGlow * Map3DNightGlow.poolAmberMix * amberShare(own))
        let lit = mix(amber, Map3DWetSurface.snowTint, surface.snowCover * Map3DWetSurface.snowScatter)
        let alpha = opacity * (1 + warmGlow * Map3DNightGlow.poolAlphaBoost) + opacity * opacity * poolGlint * glintShare(mirror: mirror, cosine: cosine)
        return (lit, min(alpha, 0.92))
    }

    /// A packed colour's red, green and blue, 0 to 1.
    static func channels(_ colour: UInt32) -> SIMD3<Float> {
        SIMD3(Float(colour & 0xFF), Float((colour >> 8) & 0xFF), Float((colour >> 16) & 0xFF)) / 255
    }

    private static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
}
