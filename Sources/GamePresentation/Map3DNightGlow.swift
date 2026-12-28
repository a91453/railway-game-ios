import Foundation

/// Decision 1083 (`SMALLSF-NIGHT-GLOW`): smooth sun-elevation global colour
/// temperature grading (neutral day -> warm amber-orange dusk -> cool blue
/// deep night) paired with warm amber ground glow pools for streetlights and
/// train headlights.
///
/// The numbers the shaders work with (`Map3DShaders.metal` and
/// `tools/map3d-preview/index.html`) live here so Linux tests hold all three
/// to one another, with zero extra render passes and zero `GameCore` changes.
public enum Map3DNightGlow {
    /// Global colour temperature multiplier and warm-amber ground glow
    /// intensity for one frame (`Map3DUniforms.colourGrade`).
    public struct Grade: Equatable, Sendable {
        /// Multiplicative RGB colour temperature applied to lit scene geometry.
        public let red: Float
        public let green: Float
        public let blue: Float
        /// Warm-amber ground glow overlay intensity, 0 by day to 1 at deep night.
        public let warmGlow: Float

        public init(red: Float, green: Float, blue: Float, warmGlow: Float) {
            self.red = red
            self.green = green
            self.blue = blue
            self.warmGlow = warmGlow
        }

        /// Neutral daylight grade (no colour shift, no warm ground glow).
        public static let neutral = Grade(red: 1, green: 1, blue: 1, warmGlow: 0)

        /// RGB channels as a `SIMD3<Float>`.
        public var rgb: SIMD3<Float> { SIMD3(red, green, blue) }

        /// The 4 floats packed into `Map3DUniforms.colourGrade`.
        public var floats: [Float] { [red, green, blue, warmGlow] }
    }

    // MARK: - Colour temperature constants

    /// Golden-hour warm orange multiplier (near-neutral luminance ~0.993 so
    /// dusk glows warmly without crushing mid-tones or clipping highlights).
    public static let warmTint = SIMD3<Float>(1.08, 0.98, 0.86)
    /// Deep-night cool indigo-blue multiplier (luminance ~0.933 so warm amber
    /// lights pop against a crisp cool-blue miniature night without hiding
    /// roads or buildings).
    public static let coolTint = SIMD3<Float>(0.84, 0.94, 1.14)
    /// Warm amber target colour for streetlight and train headlight ground pools.
    public static let amberPoolTint = SIMD3<Float>(1.0, 0.72, 0.34)

    /// How much of the global colour grade is relaxed on kept elements
    /// (ballast tracks and trains) so rails and rolling stock stay crisp and
    /// legible after dark.
    public static let keptGradeMix: Float = 0.45
    /// How much of the global colour grade tints the horizon fog colour.
    public static let fogGradeMix: Float = 0.50
    /// How strongly warm ground lamp pools shift toward ``amberPoolTint`` at
    /// deep night (decision 2326: a cool lamp's keep their colour).
    public static let poolAmberMix: Float = 0.55
    /// Gentle alpha lift for ground lamp pools at deep night (clamped in shader).
    public static let poolAlphaBoost: Float = 0.18
    /// How strongly procedural road streetlight glow shifts toward
    /// ``amberPoolTint``, where the region's lamps are warm (decision 2326,
    /// ``Map3DStreetLight``: worked out there, not in the shader).
    public static let streetAmberMix: Float = 0.65

    // MARK: - Sun elevation grading

    /// Sun elevation in degrees (`-90...90`) from `lighting.skySun.y`.
    public static func sunElevationDegrees(_ lighting: Map3DLighting) -> Float {
        asinf(min(max(lighting.skySun.y, -1), 1)) * (180 / .pi)
    }

    /// Warm golden-hour weight (0...1) by sun elevation in degrees:
    /// 0 at `>= 14°`, smooth peak `1` at `2°`, and smoothly 0 by `-8°`.
    public static func warmShare(elevation: Float) -> Float {
        let fromDay = 1 - smoothstep(2, 14, elevation)
        let intoNight = smoothstep(-8, 2, elevation)
        return fromDay * intoNight
    }

    /// Cool deep-night weight (0...1) by sun elevation in degrees:
    /// 0 at `>= 0°`, smoothly rising to `1` by `-10°`.
    public static func coolShare(elevation: Float) -> Float {
        1 - smoothstep(-10, 0, elevation)
    }

    /// Global RGB colour temperature multiplier for sun elevation `elevation` (degrees).
    public static func tint(elevation: Float) -> SIMD3<Float> {
        let one = SIMD3<Float>(repeating: 1)
        let warm = warmShare(elevation: elevation)
        let cool = coolShare(elevation: elevation)
        return one + (warmTint - one) * warm + (coolTint - one) * cool
    }

    /// Warm-amber ground glow overlay intensity (0...1) from sun elevation
    /// (degrees) and city light share (`lighting.lights`).
    public static func warmGlow(elevation: Float, lights: Float) -> Float {
        let clampedLights = min(max(lights, 0), 1)
        guard clampedLights > 0 else { return 0 }
        let nightDepth = 1 - smoothstep(-8, 4, elevation)
        return clampedLights * (0.35 + 0.65 * nightDepth)
    }

    /// Full ``Grade`` for `lighting`.
    public static func grade(for lighting: Map3DLighting) -> Grade {
        let elevation = sunElevationDegrees(lighting)
        let rgb = tint(elevation: elevation)
        let glow = warmGlow(elevation: elevation, lights: lighting.lights)
        return Grade(red: rgb.x, green: rgb.y, blue: rgb.z, warmGlow: glow)
    }

    /// Mirrors `map3dLit`'s grade application on a lit RGB colour so unit tests
    /// can verify ground, building, track, and train readability.
    public static func applyGrade(to colour: SIMD3<Float>, grade: Grade, kept: Float = 0) -> SIMD3<Float> {
        let relax = min(max(kept, 0), 1) * keptGradeMix
        let one = SIMD3<Float>(repeating: 1)
        let multiplier = grade.rgb + (one - grade.rgb) * relax
        return colour * multiplier
    }

    // MARK: - Train headlight warm amber ground pool

    /// Warm amber colour for train headlight ground pools (``Map3DPalette/amberHeadlightPool``).
    public static let headlightPoolColour = Map3DPalette.amberHeadlightPool
    /// Peak opacity of a train headlight ground pool at full night (0...1).
    public static let headlightPoolStrength: Float = 0.48
    /// Distance in metres ahead of the train nose where the pool centre sits.
    public static let headlightPoolAhead: Float = 5.5
    /// Half-width of the headlight beam pool across the track bed, metres.
    public static let headlightPoolHalfWidth: Float = 3.8

    /// Normalized `(alongNose, acrossTrack)` profile of the 8-point elongated
    /// headlight pool ring, in metres relative to the train nose.
    static let headlightRingOffsets: [(along: Float, across: Float)] = [
        (0.5, 0.0),
        (2.0, -2.2),
        (5.8, -headlightPoolHalfWidth),
        (11.5, -2.8),
        (15.5, 0.0),
        (11.5, 2.8),
        (5.8, headlightPoolHalfWidth),
        (2.0, 2.2),
    ]

    /// Adds a lightweight warm-amber ground pool (8 triangles, 0 extra draw
    /// calls) onto the track bed ahead of each above-ground train's nose in
    /// `frame.shadows` whenever city/train lights are on.
    public static func addTrainHeadlightPools(to frame: inout Map3DTrains.Frame, lights: Float) {
        guard lights > 0.02 else { return }
        let bedOffset = 0.05 - Map3DScene.Builder.bedDrop
        for head in frame.heads where !head.inTunnel {
            guard let forward = Map3DPoint(head.forward.x, 0, head.forward.z).normalized else { continue }
            let right = Map3DPoint(-forward.z, 0, forward.x)
            let y = head.nose.y + bedOffset
            let centre = Map3DPoint(
                head.nose.x + forward.x * headlightPoolAhead,
                y,
                head.nose.z + forward.z * headlightPoolAhead
            )
            let ring = headlightRingOffsets.map { offset in
                Map3DPoint(
                    head.nose.x + forward.x * offset.along + right.x * offset.across,
                    y,
                    head.nose.z + forward.z * offset.along + right.z * offset.across
                )
            }
            frame.shadows.addPool(centre: centre, ring: ring, colour: headlightPoolColour, strength: headlightPoolStrength)
        }
    }

    private static func smoothstep(_ low: Float, _ high: Float, _ x: Float) -> Float {
        guard high > low else { return x < low ? 0 : 1 }
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
