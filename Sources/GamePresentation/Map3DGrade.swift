import Foundation

/// ARCHITECTURE decision 349: the finish of the native 3D map's picture,
/// after this repository's 3D city view (`Web/CityView/src/world/`, MIT,
/// decision 152) as it shows by default:
///
/// - **haze** (`fog.js`): a thin air lying on the ground and thinning
///   upward, so the far city, seen from low down, fades into the hour's
///   fog colour, and much less seen from high up (`atmosphere.js`'s
///   default `fog` 0.01: ``hazeDensity``, ``hazeHeight``);
/// - **tone mapping** (`ToneMappingMode.NEUTRAL`, Khronos PBR Neutral):
///   only its shoulder, so a sunlit white roof or a street light's glow
///   rolls off toward white instead of clipping; its toe, which darkens
///   the darkest colours, is left out (the owner found the night too dark
///   before, decision 229 續);
/// - **picture** (`atmosphere.js`'s `Picture` at its defaults: highlights
///   0.15, shadows 0.03, tint −0.25): brighter highlights, a hint of lift
///   in the shadows and a touch toward green.
///
/// The map's colours are the screen's (no linear light); the shoulder and
/// the tint work on them taken into linear light (2.2) and the highlights
/// and shadows on them as they are, as the web view's passes do. `Map3DShaders.metal`'s `map3dFinish`
/// and `map3dHaze` work them out the same way; change both together.
public enum Map3DGrade {
    /// The haze's density at sea level, per metre (`setAir`: `0.0001 +
    /// 0.0059 * fog²` at fog 0.01).
    public static let hazeDensity: Float = 0.0001 + 0.0059 * 0.01 * 0.01
    /// The height over which it thins to a third (`120 + 260 * fog`).
    public static let hazeHeight: Float = 120 + 260 * 0.01
    /// How far a ray that meets nothing (the sky) is taken to go.
    public static let skyDistance: Float = 60_000

    /// How much of the haze a ray from an eye `eyeHeight` metres up, going
    /// `distance` metres along `way` (one metre long), passes through, as
    /// a share of the colour it takes from the fog (`fog.js`: the haze's
    /// density falling off with height, summed along the ray).
    public static func haze(eyeHeight: Float, way: Map3DPoint, distance: Float) -> Float {
        // fog.js's `exp(-eye) * (1 - exp(-k)) / k`, written as the
        // difference of the two ends so a high eye looking far down does
        // not overflow; the far end held above 8 heights below sea level.
        let start = max(eyeHeight / hazeHeight, 0)
        let k = way.y * distance / hazeHeight
        let end = max(start + k, -8)
        let through: Float = abs(k) > 1e-3 ? (expf(-start) - expf(-end)) / k : expf(-start)
        return 1 - expf(-hazeDensity * distance * through)
    }

    /// Khronos PBR Neutral's shoulder on a colour in linear light: nothing
    /// below ``shoulderStart``, then the brightest channel rolls off toward
    /// 1 and the colour toward white a little.
    public static let shoulderStart: Float = 0.8 - 0.04
    static let desaturation: Float = 0.15

    static func shoulder(_ colour: SIMD3<Float>) -> SIMD3<Float> {
        let peak = max(colour.x, max(colour.y, colour.z))
        guard peak >= shoulderStart else { return colour }
        let d = 1 - shoulderStart
        let newPeak = 1 - d * d / (peak + d - shoulderStart)
        let scaled = colour * (newPeak / peak)
        let g = 1 - 1 / (desaturation * (peak - newPeak) + 1)
        return scaled + (SIMD3<Float>(repeating: newPeak) - scaled) * g
    }

    /// `atmosphere.js`'s `Picture` at its defaults (contrast and
    /// saturation 1 leave the colour as it is): the tint on a colour in
    /// linear light, then the highlights and shadows on it as the screen
    /// shows it (its `g`).
    static let tint: Float = -0.25, highlights: Float = 0.15, shadows: Float = 0.03

    static func tinted(_ linear: SIMD3<Float>) -> SIMD3<Float> {
        linear * SIMD3<Float>(1, 1 - 0.1 * tint, 1) * (1 + 0.05 * tint)
    }

    static func lifted(_ g: SIMD3<Float>) -> SIMD3<Float> {
        let l = luminance(g)
        let dark = 1 - Map3DSeeThrough.smoothstep(0, 0.5, l)
        let bright = Map3DSeeThrough.smoothstep(0.5, 1, l)
        return g + g * (0.3 * shadows * dark * (1 - l) / max(l, 0.05) * 0.5) + SIMD3(repeating: 0.3 * highlights * bright * l)
    }

    static func luminance(_ c: SIMD3<Float>) -> Float { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }

    /// The shader's shortcut (`map3dFinish`'s `finishGain`, `finishBelow`,
    /// 2026-12-03): below the shoulder, taking a colour into linear light,
    /// tinting it and taking it back comes to the colour times the tint
    /// through 1 / 2.2, so a colour whose brightest channel is under the
    /// shoulder's start as the screen shows it skips both powers.
    public static let finishGain = SIMD3<Float>(
        powf(1 + 0.05 * tint, 1 / 2.2), powf((1 - 0.1 * tint) * (1 + 0.05 * tint), 1 / 2.2), powf(1 + 0.05 * tint, 1 / 2.2))
    public static let finishBelow: Float = powf(shoulderStart, 1 / 2.2)

    /// The finished colour of `colour` (0–1 a channel as drawn, may pass 1
    /// where it glows): the shoulder and the tint in linear light, then the
    /// highlights and shadows, held to 0–1.
    public static func finish(_ colour: SIMD3<Float>) -> SIMD3<Float> {
        let positive = SIMD3(max(colour.x, 0), max(colour.y, 0), max(colour.z, 0))
        let linear = SIMD3(powf(positive.x, 2.2), powf(positive.y, 2.2), powf(positive.z, 2.2))
        let rolled = tinted(shoulder(linear))
        let screen = SIMD3(powf(rolled.x, 1 / 2.2), powf(rolled.y, 1 / 2.2), powf(rolled.z, 1 / 2.2))
        let graded = lifted(screen)
        return SIMD3(min(max(graded.x, 0), 1), min(max(graded.y, 0), 1), min(max(graded.z, 0), 1))
    }

    // MARK: - Decision 1651 (YEO-1): Far Horizon Atmospheric Fade

    /// Minimum distance (metres) before the low-elevation horizon fade begins,
    /// so foreground and midground streets, tracks, stations and buildings
    /// never lose colour vividness even in close cab or follow views.
    public static let horizonStartFloor: Float = 800
    /// Default distance (metres) where a horizon-grazing ray has fully blended
    /// into the sky fog, aligned ahead of ``Map3DStreaming/around`` (3,000 m)
    /// so chunk boundaries dissolve without a hard cutoff line.
    public static let horizonDefaultEnd: Float = 3_200
    /// Minimum transition width (metres) between horizon fade start and end,
    /// keeping rainy/misty horizons smooth as well.
    public static let horizonMinSpan: Float = 900
    /// Minimum reach (metres) beyond `fogNear` before the horizon blend closes.
    public static let horizonNearReach: Float = 2_200
    /// Maximum share of `fogFar` where the horizon blend reaches 1.0.
    public static let horizonFarShare: Float = 0.85
    /// Grazing elevation slope band (`|ray.y|`): full blend within ±3.5° of
    /// horizontal (`<= 0.06`), fading smoothly to 0 by ±17.5° (`>= 0.30`) so
    /// steep downward and top-down overviews stay untouched.
    public static let horizonSlopeRange: ClosedRange<Float> = 0.06...0.30
    /// Fog range over which ``Map3DNightGlow/fogGradeMix`` relaxes back to the
    /// exact ungraded `fogColor` (`Map3DSky/horizon`) so dawn, dusk and night
    /// horizons meet the sky dome with zero colour seam.
    public static let horizonColourMatchRange: ClosedRange<Float> = 0.60...1.0
    /// Fog range over which emissive city glows taper to 0 right at the far
    /// horizon boundary so lit windows do not terminate along a hard cliff.
    public static let horizonGlowFadeRange: ClosedRange<Float> = 0.75...1.0

    /// Decision 1651 (`YEO-1`): extra atmospheric blend (0–1) near the far
    /// horizon for low-elevation / grazing view rays (`rayY = way.y`).
    /// Mirrors `map3dHorizonFade` in `Map3DShaders.metal`; change both together.
    public static func horizonFade(distance: Float, fogNear: Float, fogFar: Float, rayY: Float) -> Float {
        guard distance.isFinite, fogNear.isFinite, fogFar.isFinite, rayY.isFinite, distance > 0 else { return 0 }
        let start = max(fogNear, horizonStartFloor)
        let rawEnd = min(fogFar * horizonFarShare, max(fogNear + horizonNearReach, horizonDefaultEnd))
        let end = max(start + horizonMinSpan, rawEnd)
        let farShare = Map3DSeeThrough.smoothstep(start, end, distance)
        let grazing = 1 - Map3DSeeThrough.smoothstep(horizonSlopeRange.lowerBound, horizonSlopeRange.upperBound, abs(rayY))
        return farShare * grazing
    }

    // MARK: - Decision 1909 (YEO-1): the edge of the ground that is built

    /// The share of ``edgeReach(of:)`` where the ground starts to dissolve
    /// into the fog; at the reach itself nothing of it is left.
    public static let edgeStartShare: Float = 0.80
    /// How steeply down a ray may look (`|ray.y|`) for that: wholly to 25°,
    /// which holds the edge wherever a leaning view shows it (14° down with
    /// the map's lens, 23° with a 24 mm one), and not at all from 33°, so a
    /// view from above keeps its corners.
    public static let edgeSlopeRange: ClosedRange<Float> = 0.42...0.55

    /// How far round `camera`'s target the ground is built, in metres:
    /// ``Map3DStreaming/around``, or ``Map3DStreaming/sight(of:)`` from
    /// high up (decision 714).
    public static func edgeReach(of camera: Map3DCamera) -> Float {
        max(Map3DStreaming.around, Map3DStreaming.sight(of: camera))
    }

    /// What `map3dEdgeFade` reads: the reach (`cameraOrigin.w`) and the way
    /// from the eye to the target, x and z (`patternOrigin.zw`).
    public static func edgeUniforms(of camera: Map3DCamera) -> (reach: Float, toTarget: SIMD2<Float>) {
        let eye = camera.eye
        return (edgeReach(of: camera), SIMD2(camera.target.x - eye.x, camera.target.z - eye.z))
    }

    /// How much of a point `fromTarget` metres from the camera's target,
    /// seen from above, and `distance` from the eye along a ray of slope
    /// `rayY` is lost to the fog for being near the edge of what is built
    /// (0–1). Mirrors `map3dEdgeFade` in `Map3DShaders.metal`; change both
    /// together.
    public static func edgeFade(fromTarget: Float, reach: Float, distance: Float, rayY: Float) -> Float {
        guard fromTarget.isFinite, reach.isFinite, distance.isFinite, rayY.isFinite, reach > 0 else { return 0 }
        let edge = Map3DSeeThrough.smoothstep(reach * edgeStartShare, reach, fromTarget)
        let clearOfEye = Map3DSeeThrough.smoothstep(horizonStartFloor, horizonStartFloor + horizonMinSpan, distance)
        return edge * clearOfEye * (1 - Map3DSeeThrough.smoothstep(edgeSlopeRange.lowerBound, edgeSlopeRange.upperBound, abs(rayY)))
    }

    /// Decision 1651 (`YEO-1`): combined distance fog, ground haze (decision
    /// 349) and low-elevation horizon fade (0–1), matching `map3dLit`;
    /// `edge` is decision 1909's ``edgeFade(fromTarget:reach:distance:rayY:)``.
    public static func combinedFog(
        distance: Float,
        fogNear: Float,
        fogFar: Float,
        eyeHeight: Float,
        way: Map3DPoint,
        hazeDensity: Float = Map3DGrade.hazeDensity,
        hazeHeight: Float = Map3DGrade.hazeHeight,
        edge: Float = 0
    ) -> Float {
        guard distance.isFinite, fogNear.isFinite, fogFar.isFinite, eyeHeight.isFinite,
              way.y.isFinite, hazeDensity.isFinite, hazeHeight.isFinite, hazeHeight > 0, edge.isFinite else { return 0 }
        let d = max(distance, 0)
        let linear = Map3DSeeThrough.smoothstep(fogNear, fogFar, d)
        let start = max(eyeHeight / hazeHeight, 0)
        let k = way.y * d / hazeHeight
        let end = max(start + k, -8)
        let through: Float = abs(k) > 1e-3 ? (expf(-start) - expf(-end)) / k : expf(-start)
        let groundHaze = 1 - expf(-hazeDensity * d * through)
        let base = 1 - (1 - linear) * (1 - groundHaze)
        let horizon = horizonFade(distance: d, fogNear: fogNear, fogFar: fogFar, rayY: way.y)
        return min(max(1 - (1 - base) * (1 - horizon) * (1 - min(max(edge, 0), 1)), 0), 1)
    }

    /// Decision 1651 (`YEO-1`): horizon-matched fog colour for `map3dLit`.
    /// Preserves decision 1083's `colourGrade` tint through midground fog and
    /// converges smoothly to exact `fogColor` (`Map3DSky/horizon`) at the far
    /// horizon edge.
    public static func horizonFogTint(fogColor: SIMD3<Float>, colourGrade: SIMD3<Float>, fog: Float) -> SIMD3<Float> {
        let clampedFog = fog.isFinite ? min(max(fog, 0), 1) : 0
        let one = SIMD3<Float>(repeating: 1)
        let graded = fogColor * (one + (colourGrade - one) * Map3DNightGlow.fogGradeMix)
        let match = Map3DSeeThrough.smoothstep(horizonColourMatchRange.lowerBound, horizonColourMatchRange.upperBound, clampedFog)
        return graded + (fogColor - graded) * match
    }

    /// Decision 1651 (`YEO-1`): share of emissive glow kept at `fog` (0–1):
    /// matches `1 - 0.7 * fog` in near/midground and tapers smoothly to 0 right
    /// at the far horizon edge.
    public static func glowVisibility(fog: Float) -> Float {
        let clamped = fog.isFinite ? min(max(fog, 0), 1) : 0
        return (1 - clamped * 0.7) * (1 - Map3DSeeThrough.smoothstep(horizonGlowFadeRange.lowerBound, horizonGlowFadeRange.upperBound, clamped))
    }
}

// MARK: - Decision 1651 (YEO-4): Architectural Clay / Transit Overview Mode

/// Decision 1651 (`YEO-4`): optional Architectural Clay / Transit Overview
/// shader mode (`false` by default). When enabled, softens general city
/// buildings, ground, parks, roads, props and signs into warm alabaster clay
/// while keeping railway tracks, trains, stations and water vivid so the
/// transit network reads immediately at any zoom.
///
/// Packs into `Map3DUniforms.clayOverview` (4 floats at ``uniformOffset``,
/// directly before `nearTree`) with zero extra render passes or chunk rebuilds.
public struct Map3DClayOverviewConfig: Equatable, Hashable, Codable, Sendable {
    /// `@AppStorage` key shared by the 3D toolbar and Photo Mode toggles.
    public static let storageKey = "map3D.showsClayOverview"
    /// Strictly disabled by default to preserve the colourful miniature style.
    public static let defaultEnabled = false
    /// Float offset of `clayOverview` in `Map3DUniforms` (after `inkColour` at
    /// 172 and directly before `nearTree` at 180).
    public static let uniformOffset = 176
    /// Number of floats in `Map3DUniforms.clayOverview`.
    public static let uniformFloats = 4

    /// Default architectural clay desaturation blend (retains a whisper of
    /// original warmth while unifying the urban backdrop).
    public static let defaultStrength: Float = 0.92
    /// Default warm alabaster / limestone maquette tint (`0xRRGGBB`, `#EFEAE2`).
    public static let defaultTintRGB: UInt32 = 0xEFEAE2

    /// Luminance remapping ranges mirrored in `Map3DShaders.metal` so buildings,
    /// ground and roads keep crisp 3D volume, roof contrast and shadow modeling.
    public static let buildingLumaRange: ClosedRange<Float> = 0.62...0.98
    public static let groundLumaRange: ClosedRange<Float> = 0.76...0.96
    public static let roadLumaRange: ClosedRange<Float> = 0.56...0.78
    /// Reduction applied to non-preserved building glass mirror reflections and
    /// emissive glare so water, train glass and signals stand out cleanly.
    public static let reflectionDamping: Float = 0.75
    public static let glowDamping: Float = 0.55
    /// Per-channel tolerance for matching preserved plain transit/station colours.
    public static let plainMatchTolerance: Float = 0.045

    /// Palette colours on `plain` (and `canopy` on `metalSheet`) that remain
    /// vivid in Clay Overview Mode (station canopies, platform yellow edges,
    /// player station accents, rails, railway bridges and level crossings).
    public static let preservedPlainColours: [UInt32] = [
        Map3DPalette.canopy,
        Map3DPalette.platformEdge,
        Map3DPalette.player,
        Map3DPalette.playerRoof,
        Map3DPalette.playerRim,
        Map3DPalette.railTop,
        Map3DPalette.rail,
        Map3DPalette.bridge,
        Map3DPalette.crossingHatch,
    ]

    /// Clay desaturation strength when enabled (`0...1`).
    public var strength: Float
    /// Warm architectural clay tint (`0xRRGGBB`).
    public var clayTintRGB: UInt32

    public init(strength: Float = Map3DClayOverviewConfig.defaultStrength, clayTintRGB: UInt32 = Map3DClayOverviewConfig.defaultTintRGB) {
        let cleanStrength = strength.isFinite ? strength : Self.defaultStrength
        self.strength = min(max(cleanStrength, 0), 1)
        self.clayTintRGB = clayTintRGB & 0xFF_FFFF
    }

    private enum CodingKeys: String, CodingKey {
        case strength, clayTintRGB
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Map3DClayOverviewConfig()
        self.init(
            strength: try c.decodeIfPresent(Float.self, forKey: .strength) ?? d.strength,
            clayTintRGB: try c.decodeIfPresent(UInt32.self, forKey: .clayTintRGB) ?? d.clayTintRGB
        )
    }

    /// Standard warm architectural clay configuration.
    public static let standard = Map3DClayOverviewConfig()

    /// Warm clay tint RGB channels in `0...1`.
    public var clayTint: SIMD3<Float> {
        let r = Float((clayTintRGB >> 16) & 0xFF) / 255
        let g = Float((clayTintRGB >> 8) & 0xFF) / 255
        let b = Float(clayTintRGB & 0xFF) / 255
        return SIMD3(r, g, b)
    }

    /// Uniform row `(strength, tintR, tintG, tintB)` for `Map3DUniforms.clayOverview`;
    /// strictly all zeros when `enabled == false`.
    public func uniformRow(enabled: Bool) -> SIMD4<Float> {
        guard enabled, strength > 0 else { return .zero }
        let tint = clayTint
        return SIMD4(strength, tint.x, tint.y, tint.z)
    }

    /// Four-float slice appended into `Map3DMetalView.uniformValues`.
    public func uniformFloats(enabled: Bool) -> [Float] {
        let row = uniformRow(enabled: enabled)
        return [row.x, row.y, row.z, row.w]
    }

    /// In-place uniform patcher reusing `drawn` storage when toggling
    /// `clayOverview` off for preserved station building index ranges.
    public static func writeUniforms(into drawn: inout [Float], base uniforms: [Float], clayOverview: SIMD4<Float>) {
        drawn.removeAll(keepingCapacity: true)
        drawn.append(contentsOf: uniforms)
        guard drawn.count >= uniformOffset + uniformFloats else { return }
        drawn[uniformOffset] = clayOverview.x
        drawn[uniformOffset + 1] = clayOverview.y
        drawn[uniformOffset + 2] = clayOverview.z
        drawn[uniformOffset + 3] = clayOverview.w
    }

    // MARK: - Surface Classification & Colour Rules (mirrors Map3DShaders.metal)

    /// Semantic bucket assigned to a fragment in Clay Overview Mode.
    public enum SurfaceKind: Equatable, Sendable {
        case preserved
        case ground
        case road
        case building
    }

    /// Unpacks a `Map3DColor.rgb` (`0xAABBGGRR`) value to `0...1` RGB floats.
    public static func paletteRGB(_ packed: UInt32) -> SIMD3<Float> {
        SIMD3(
            Float(packed & 0xFF) / 255,
            Float((packed >> 8) & 0xFF) / 255,
            Float((packed >> 16) & 0xFF) / 255
        )
    }

    private static func matches(_ colour: SIMD3<Float>, target: UInt32) -> Bool {
        let d = colour - paletteRGB(target)
        return max(abs(d.x), max(abs(d.y), abs(d.z))) <= plainMatchTolerance
    }

    /// Classifies a fragment from its shader inputs (`layer`, `lit`, untinted
    /// `vertexColor`, `normalY`), matching `map3dClaySurfaceKind` in `Map3DShaders.metal`.
    public static func classify(layer: Float, lit: Float, vertexColor: SIMD3<Float>, normalY: Float) -> SurfaceKind {
        // Trains (in.lit == 1) and train/native glass & steel materials.
        if lit > 0.5 || (layer < -12.5 && layer > -17.5) { return .preserved }
        // Water (-3) and frozen water (-4).
        if layer < -2.5 && layer > -4.5 { return .preserved }
        // Glowing signals/lamps (-2) and nightLit track beds / platform edges / boards (-20).
        if (layer < -1.5 && layer > -2.5) || (layer < -19.5 && layer > -20.5) { return .preserved }
        if layer >= 0 {
            let surface = Int((layer + 0.5).rounded(.down)) % 64
            // Ballast (2) and station platform paving (1) stay vivid.
            if surface == Map3DSurface.ballast.rawValue || surface == Map3DSurface.paving.rawValue { return .preserved }
            // Far platform canopies use metalSheet (12) tinted with Map3DPalette.canopy.
            if surface == Map3DSurface.metalSheet.rawValue, matches(vertexColor, target: Map3DPalette.canopy) { return .preserved }
            if surface == Map3DSurface.grass.rawValue { return .ground }
            if surface == Map3DSurface.crosswalk.rawValue || surface == Map3DSurface.laneArrows.rawValue { return .road }
            return .building
        }
        // Plain roads (-11) and road markings (-21).
        if (layer < -10.5 && layer > -11.5) || (layer < -20.5 && layer > -21.5) { return .road }
        // Plain vertices (-1): preserve canopies, platform yellow, rails, bridges,
        // crossing hatches and player station accents; clay-convert ground & buildings.
        if layer > -1.5 && layer < -0.5 {
            for colour in preservedPlainColours where matches(vertexColor, target: colour) {
                return .preserved
            }
            return abs(normalY) > 0.7 ? .ground : .building
        }
        return .building
    }

    /// Applies the architectural clay albedo transform to `base` (0–1 RGB),
    /// returning `base` unchanged when `enabled == false` or for preserved
    /// transit/station/water fragments. Mirrors `map3dApplyClayOverview`.
    public func apply(
        to base: SIMD3<Float>,
        layer: Float,
        lit: Float,
        vertexColor: SIMD3<Float>,
        normalY: Float,
        enabled: Bool
    ) -> SIMD3<Float> {
        let row = uniformRow(enabled: enabled)
        guard row.x > 0 else { return base }
        let kind = Self.classify(layer: layer, lit: lit, vertexColor: vertexColor, normalY: normalY)
        let range: ClosedRange<Float>
        switch kind {
        case .preserved: return base
        case .ground: range = Self.groundLumaRange
        case .road: range = Self.roadLumaRange
        case .building: range = Self.buildingLumaRange
        }
        let luma = min(max(Map3DGrade.luminance(base), 0), 1)
        let clayLuma = range.lowerBound + (range.upperBound - range.lowerBound) * luma
        let clayColour = SIMD3(row.y, row.z, row.w) * clayLuma
        return base + (clayColour - base) * row.x
    }

    // MARK: - Trilingual UI Copy

    /// Short control title (English / Traditional Chinese; Japanese via `TranslationTable`).
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Clay Overview", "白模俯瞰")
    }

    /// Accessibility hint describing the toggle.
    public static func hint(in language: DisplayLanguage) -> String {
        language.text(
            "Softens city buildings and ground into warm architectural clay while keeping tracks, trains, stations and water vivid.",
            "將城市建築與地表轉為柔和暖白模，同時保留路線軌道、列車、車站與水體的鮮明著色。"
        )
    }
}
