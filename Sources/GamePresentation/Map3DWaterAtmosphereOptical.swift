import Foundation

/// ARCHITECTURE decision 2259: the optics of the sea and the rivers on the
/// native 3D map, and of the air toward a low sun. Numbers and pure
/// functions only; `Map3DShaders.metal` holds the same numbers and works
/// them out the same way (`Map3DWaterAtmosphereOpticalTests` reads the
/// shader and holds the two together). Change both together.
///
/// A water vertex carries in its `u` how near the shore it is
/// (``shoreProximity(distance:)``): 1 on the shoreline, falling away to 0
/// out at sea. 0 is also what water nobody marked has (a landmark's pond, a
/// showcase's), and the shader leaves such water exactly as it was.
///
/// - **Depth**: the bottom shows through shallow water and is lost with
///   depth as `exp(-depth × extinction)`, so the shore is a clear pale
///   turquoise that runs into the map's own water colour.
/// - **Foam**: a soft white line a few metres off the shore that breathes
///   in and out every five seconds.
/// - **Air**: toward a sun near the horizon, what the fog has taken glows a
///   warm gold, as the sky behind it does.
public enum Map3DWaterAtmosphereOptical {
    // MARK: How near the shore

    /// Water at or under this proximity is drawn as it was before.
    public static let unmarked: Float = 0.001
    /// The proximity falls to 1/e this many metres from the shore: 0.45 at
    /// one 64 m cell of the ground's grid.
    public static let shoreFalloff: Float = 80
    /// From one cell out the falloff is drawn down to nothing at three, so
    /// the open sea is exactly 0.
    public static let shoreReach: ClosedRange<Float> = 64...192
    /// The most a channel too narrow for a shallow edge and a deep middle
    /// takes, bank to bank: shallow all over, and under ``foamFrom``.
    public static let channelProximity: Float = 0.5
    /// Up to how wide, in metres, a water is such a channel, and from how
    /// wide its shores are a sea's.
    public static let channelWidths: ClosedRange<Float> = 64...112

    /// How near the shore a point `distance` metres from it is, 1 to 0.
    public static func shoreProximity(distance: Float) -> Float {
        guard distance.isFinite else { return 0 }
        let metres = max(distance, 0)
        return expf(-metres / shoreFalloff) * (1 - Map3DSeeThrough.smoothstep(shoreReach.lowerBound, shoreReach.upperBound, metres))
    }

    /// The same on a water `width` metres across there.
    public static func shoreProximity(distance: Float, width: Float) -> Float {
        let open = Map3DSeeThrough.smoothstep(channelWidths.lowerBound, channelWidths.upperBound, width)
        return min(shoreProximity(distance: distance), channelProximity + (1 - channelProximity) * open)
    }

    // MARK: Depth

    /// How deep the water is taken to be away from the shore, in metres,
    /// and how much of the light a metre of it takes.
    public static let deepest: Float = 12
    public static let extinction: Float = 0.16
    /// The shallows' colour (#A6EADB): a step greener and lighter than
    /// ``Map3DPalette/water``, no brighter than the palette's pale greens.
    public static let shallowColour = SIMD3<Float>(0.651, 0.918, 0.859)
    /// How far the water at the shoreline itself turns to it.
    public static let shallowTint: Float = 0.85
    /// How much flatter the ripples lie in the shallows, and how much less
    /// of the sky they mirror, so the bottom shows.
    public static let shallowCalm: Float = 0.45
    public static let shallowClear: Float = 0.4

    /// The share of the light that comes back up through `depth` metres.
    public static func transmittance(depth: Float) -> Float {
        expf(-max(depth, 0) * extinction)
    }

    /// The depth water of `proximity` is taken to have, in metres.
    public static func depth(proximity: Float) -> Float {
        deepest * (1 - min(max(proximity, 0), 1))
    }

    /// How much of the shallows shows, 1 on the shoreline to 0 at sea: the
    /// transmittance, less what is left of it at the deepest.
    public static func shallowShare(proximity: Float) -> Float {
        guard proximity > unmarked else { return 0 }
        let least = transmittance(depth: deepest)
        return (transmittance(depth: depth(proximity: proximity)) - least) / (1 - least)
    }

    /// Water of colour `base` at `proximity`, before its foam. In the ink
    /// look (`inked`, decision 1605) by hue alone, as bright as it was: its
    /// few bands of brightness would draw a hard edge along the shallows.
    public static func waterColour(_ base: SIMD3<Float>, proximity: Float, inked: Bool = false) -> SIMD3<Float> {
        let even = inked ? Map3DGrade.luminance(base) / Map3DGrade.luminance(shallowColour) : 1
        return base + (shallowColour * even - base) * (shallowShare(proximity: proximity) * shallowTint)
    }

    // MARK: Foam

    /// The foam lies in water nearer the shore than this proximity.
    public static let foamFrom: Float = 0.55
    /// How far off the shoreline the foam comes in to and how much farther
    /// it draws back, in metres.
    public static let foamNearest: Float = 4.5
    public static let foamRun: Float = 5.5
    /// Half the line's width, in metres, and its strength.
    public static let foamHalfWidth: Float = 2.2
    public static let foamStrength: Float = 0.72
    /// One breath, in seconds: a whole number of them in the hour
    /// ``Map3DReflection/rippleSeconds(_:reduceMotion:)`` wraps at.
    public static let foamPeriod: Float = 5
    /// The share of its strength left when it has drawn back.
    public static let foamDrawnBack: Float = 0.45
    /// From how far off the foam fades and where it is gone, in metres: a
    /// line a few metres wide would only shimmer beyond.
    public static let foamDistance: ClosedRange<Float> = 180...650
    /// How much of it the night takes (``Map3DNight``'s fall).
    public static let foamNight: Float = 0.7
    public static let foamColour = SIMD3<Float>(0.965, 0.985, 0.980)
    /// Two long waves along the shore, so the line neither breathes nor
    /// lies the same everywhere: which way each runs, radians a metre, and
    /// where it starts; then how far they put the breath out of step (in
    /// radians) and the line out of true (in metres).
    static let foamWaves: [(x: Float, z: Float, number: Float, phase: Float)] = [(0.83, 0.56, 0.045, 0), (-0.48, 0.88, 0.13, 2.1)]
    public static let foamOutOfStep: Float = 1.2
    public static let foamOutOfTrue: Float = 0.8

    /// How far in the foam's breath is at `seconds`: 0 at the shore, 1
    /// drawn back.
    public static func foamBreath(seconds: Float, wander: Float = 0) -> Float {
        0.5 + 0.5 * sinf(2 * Float.pi * seconds / foamPeriod + wander * foamOutOfStep)
    }

    /// How much of the foam's white covers the water, 0 to
    /// ``foamStrength``: at `proximity` to the shore, at (`x`, `z`) on the
    /// ground's repeating patterns, `distance` metres from the eye, with the
    /// night fallen as far as `night` (0–1) and the clay overview as strong
    /// as `clay` (0–1).
    public static func foam(proximity: Float, x: Float = 0, z: Float = 0, seconds: Float, distance: Float, night: Float = 0, clay: Float = 0) -> Float {
        guard proximity > foamFrom else { return 0 }
        let seen = (1 - Map3DSeeThrough.smoothstep(foamDistance.lowerBound, foamDistance.upperBound, distance))
            * (1 - foamNight * min(max(night, 0), 1)) * (1 - min(max(clay, 0), 1))
        guard seen > 0 else { return 0 }
        let step = 2 * Float.pi / Float(Map3DCamera.patternWrap)
        let wander = foamWaves.map { wave in
            sinf((wave.x * wave.number / step).rounded() * step * x + (wave.z * wave.number / step).rounded() * step * z + wave.phase)
        }
        // The proximity taken back to metres off the shore.
        let metres = -shoreFalloff * logf(min(proximity, 1))
        let breath = foamBreath(seconds: seconds, wander: wander[0])
        let off = (metres - foamNearest - foamRun * breath - foamOutOfTrue * wander[1]) / foamHalfWidth
        let zone = Map3DSeeThrough.smoothstep(foamFrom, 1, proximity)
        return foamStrength * expf(-off * off) * (1 - (1 - foamDrawnBack) * breath) * (0.8 + 0.2 * wander[0] * wander[1]) * zone * seen
    }

    // MARK: The air toward a low sun

    /// The sine of the sun's height up to which the air toward it glows
    /// whole (7°) and from which not at all (20°).
    public static let scatterHeights: ClosedRange<Float> = 0.12...0.34
    /// The glow's lobe round the sun (a power of the cosine) and strength:
    /// the wide one of the sky's own round its sun (``Map3DSky``), so what
    /// the fog has taken and the sky behind it meet.
    public static let scatterPower: Float = 12
    public static let scatterStrength: Float = 0.18
    public static let scatterColour = SIMD3<Float>(1, 0.82, 0.6)

    /// The level way toward a sun standing at `sun` (one metre long), as
    /// long as the air toward it glows (0–1): nothing at noon, at night, or
    /// with the sun hidden (`shown`, ``Map3DSky/sunShown``).
    public static func scatterWay(sun: Map3DPoint, shown: Float) -> SIMD2<Float> {
        let level = (sun.x * sun.x + sun.z * sun.z).squareRoot()
        guard level > 1e-4, shown > 0 else { return .zero }
        let low = 1 - Map3DSeeThrough.smoothstep(scatterHeights.lowerBound, scatterHeights.upperBound, sun.y)
        return SIMD2(sun.x, sun.z) / level * (min(shown, 1) * low * powf(level, scatterPower))
    }

    /// The light the air adds to the fog's colour along `way` (one metre
    /// long, from the eye), with ``scatterWay(sun:shown:)``'s `toward`.
    public static func scatter(along way: Map3DPoint, toward: SIMD2<Float>) -> SIMD3<Float> {
        let strength = (toward.x * toward.x + toward.y * toward.y).squareRoot()
        guard strength > 1e-4 else { return .zero }
        let facing = max((way.x * toward.x + way.z * toward.y) / strength, 0)
        return scatterColour * (powf(facing, scatterPower) * scatterStrength * strength)
    }
}
