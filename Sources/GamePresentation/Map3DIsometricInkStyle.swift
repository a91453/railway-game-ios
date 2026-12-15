import Foundation

// Decision 1589: the photo mode's isometric ink style, a miniature
// illustration look: a near-orthographic isometric view, dark ink outlines
// where depth jumps or faces turn, and flat colour in a few bands with the
// shadows lifted warm. No texture of its own: everything here is numbers the
// Metal fragment shader can take as uniform rows (``Map3DIsometricInkConfig/uniformRow()``),
// and the same rules as pure functions the tests check.

/// How a photo is drawn (decision 1589).
public enum Map3DPhotoRenderStyle: String, CaseIterable, Codable, Sendable {
    /// The 3D map as it is drawn everywhere else.
    case standard
    /// An isometric miniature illustration: ink outlines and flat colour.
    case isometricInk

    /// The style's name in `language`.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .standard: language.text("Standard", "標準")
        case .isometricInk: language.text("Isometric Ink", "等角描線插畫")
        }
    }
}

/// The isometric ink style's numbers (decision 1589): its view, its outlines
/// and its flat colour.
public struct Map3DIsometricInkConfig: Equatable, Hashable, Codable, Sendable {
    /// The true isometric view's angle below the horizon, atan(1/√2), in
    /// degrees.
    public static let isometricElevation: Float = 35.264
    /// The thinnest and thickest outline, in pixels.
    public static let outlineRange: ClosedRange<Float> = 1.0...2.5
    /// The fewest and most colour bands.
    public static let bandRange: ClosedRange<Int> = 2...6

    // MARK: The view

    /// How far the camera looks down, in degrees.
    public var elevationDegrees: Float
    /// The steps the camera turns by about the vertical, in degrees.
    public var azimuthStepDegrees: Float
    /// The lens the view is taken with, in millimetres of a full-frame
    /// camera: a long one flattens the view nearly to an orthographic one.
    public var telephotoLensMM: Float

    // MARK: The outlines

    /// The outline's thickness, in pixels, within ``outlineRange``.
    public var outlineThicknessPx: Float
    /// The jump in linear depth, as a share of the depth, from which an
    /// outline starts.
    public var depthEdgeThreshold: Float
    /// The cosine between two neighbours' normals below which an outline
    /// starts: 0.8 is a turn of about 37°.
    public var normalEdgeThreshold: Float
    /// The ink, `0xRRGGBB`: ``Map3DPalette/dark``'s #2B2F36.
    public var inkColorRGB: UInt32

    // MARK: The flat colour

    /// How many flat bands the light falls into, within ``bandRange``.
    public var celBands: Int
    /// How much the darkest band is lifted toward the light (0–0.5): a
    /// miniature's soft, warm shade rather than black.
    public var warmShadowLift: Float

    public init(
        elevationDegrees: Float = Map3DIsometricInkConfig.isometricElevation,
        azimuthStepDegrees: Float = 45,
        telephotoLensMM: Float = 135,
        outlineThicknessPx: Float = 1.5,
        depthEdgeThreshold: Float = 0.015,
        normalEdgeThreshold: Float = 0.8,
        inkColorRGB: UInt32 = 0x2B2F36,
        celBands: Int = 3,
        warmShadowLift: Float = 0.18
    ) {
        func finite(_ value: Float, _ fallback: Float) -> Float { value.isFinite ? value : fallback }
        self.elevationDegrees = min(max(finite(elevationDegrees, Self.isometricElevation), 5), 85)
        self.azimuthStepDegrees = min(max(finite(azimuthStepDegrees, 45), 1), 180)
        self.telephotoLensMM = min(max(finite(telephotoLensMM, 135), 24), 600)
        self.outlineThicknessPx = min(max(finite(outlineThicknessPx, 1.5), Self.outlineRange.lowerBound), Self.outlineRange.upperBound)
        self.depthEdgeThreshold = min(max(finite(depthEdgeThreshold, 0.015), 0.001), 1)
        self.normalEdgeThreshold = min(max(finite(normalEdgeThreshold, 0.8), 0), 0.999)
        self.inkColorRGB = inkColorRGB & 0xFF_FFFF
        self.celBands = min(max(celBands, Self.bandRange.lowerBound), Self.bandRange.upperBound)
        self.warmShadowLift = min(max(finite(warmShadowLift, 0.18), 0), 0.5)
    }

    private enum CodingKeys: String, CodingKey {
        case elevationDegrees, azimuthStepDegrees, telephotoLensMM, outlineThicknessPx
        case depthEdgeThreshold, normalEdgeThreshold, inkColorRGB, celBands, warmShadowLift
    }

    /// Decoded values are kept within the same ranges as ``init(elevationDegrees:azimuthStepDegrees:telephotoLensMM:outlineThicknessPx:depthEdgeThreshold:normalEdgeThreshold:inkColorRGB:celBands:warmShadowLift:)``
    /// keeps them; a missing one is its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Map3DIsometricInkConfig()
        self.init(
            elevationDegrees: try c.decodeIfPresent(Float.self, forKey: .elevationDegrees) ?? d.elevationDegrees,
            azimuthStepDegrees: try c.decodeIfPresent(Float.self, forKey: .azimuthStepDegrees) ?? d.azimuthStepDegrees,
            telephotoLensMM: try c.decodeIfPresent(Float.self, forKey: .telephotoLensMM) ?? d.telephotoLensMM,
            outlineThicknessPx: try c.decodeIfPresent(Float.self, forKey: .outlineThicknessPx) ?? d.outlineThicknessPx,
            depthEdgeThreshold: try c.decodeIfPresent(Float.self, forKey: .depthEdgeThreshold) ?? d.depthEdgeThreshold,
            normalEdgeThreshold: try c.decodeIfPresent(Float.self, forKey: .normalEdgeThreshold) ?? d.normalEdgeThreshold,
            inkColorRGB: try c.decodeIfPresent(UInt32.self, forKey: .inkColorRGB) ?? d.inkColorRGB,
            celBands: try c.decodeIfPresent(Int.self, forKey: .celBands) ?? d.celBands,
            warmShadowLift: try c.decodeIfPresent(Float.self, forKey: .warmShadowLift) ?? d.warmShadowLift
        )
    }

    /// The style as the photo mode takes it.
    public static let standard = Map3DIsometricInkConfig()

    // MARK: The view

    /// The camera's vertical field of view, in degrees, for
    /// ``telephotoLensMM`` on a full frame's 24 mm height.
    public var verticalFieldOfViewDegrees: Float {
        2 * atanf(12 / telephotoLensMM) * 180 / .pi
    }

    /// Decision 1605: ``verticalFieldOfViewDegrees`` in radians, for ``Map3DCamera/lens``.
    public var verticalFieldOfViewRadians: Float {
        verticalFieldOfViewDegrees * .pi / 180
    }

    /// Decision 1605: ``Map3DCamera/pitch`` in radians from straight down
    /// corresponding to ``elevationDegrees`` below the horizon (`90° - elevation`).
    public var isometricTiltRadians: Float {
        (.pi / 2) - (elevationDegrees * .pi / 180)
    }

    /// Decision 1605: how many ``azimuthStepDegrees`` steps make a full turn.
    public var turnStepCount: Int {
        max(1, Int((360 / azimuthStepDegrees).rounded()))
    }

    /// Decision 1605: the ``azimuthStepDegrees`` step closest to `heading` (radians).
    public func nearestTurnStep(for heading: Float) -> Int {
        guard heading.isFinite else { return 0 }
        let stepRad = azimuthStepDegrees * .pi / 180
        guard stepRad > 0 else { return 0 }
        let turns = turnStepCount
        let raw = Int((heading / stepRad).rounded())
        return ((raw % turns) + turns) % turns
    }

    /// Decision 1605: `camera` set to this isometric view at `turnStep`
    /// (preserving the apparent size of `camera.target` while keeping the
    /// eye at least 12 m clear of `ground`).
    public func isometricCamera(
        framing camera: Map3DCamera,
        turnStep: Int,
        ground: (_ x: Float, _ z: Float) -> Float
    ) -> Map3DCamera {
        var goal = camera
        let turns = turnStepCount
        let normalized = ((turnStep % turns) + turns) % turns
        goal.heading = Float(normalized) * azimuthStepDegrees * .pi / 180
        let fov = verticalFieldOfViewRadians
        let currentFov = max(camera.fieldOfViewTall, 1e-4)
        let scale = tanf(currentFov / 2) / max(tanf(fov / 2), 1e-4)
        goal.distance = min(max(camera.distance * scale, Map3DCamera.nearest), Map3DCamera.farthest)
        goal.lens = fov
        var tilt = isometricTiltRadians
        goal.pitch = tilt
        let minEyeClearance: Float = 12
        let stepDown: Float = 2 * .pi / 180
        while tilt > 0 {
            let eye = goal.eye
            if eye.y >= ground(eye.x, eye.z) + minEyeClearance { break }
            tilt = max(tilt - stepDown, 0)
            goal.pitch = tilt
        }
        return goal
    }

    /// The direction the camera looks along at turn `step` (each
    /// ``azimuthStepDegrees`` round from looking along +x), one metre long,
    /// down by ``elevationDegrees``.
    public func viewDirection(step: Int) -> Map3DPoint {
        let turns = (360 / azimuthStepDegrees).rounded()
        let wrapped = turns >= 1 ? Float(step).truncatingRemainder(dividingBy: turns) : 0
        let azimuth = wrapped * azimuthStepDegrees * .pi / 180
        let down = elevationDegrees * .pi / 180
        return Map3DPoint(cosf(down) * cosf(azimuth), -sinf(down), cosf(down) * sinf(azimuth))
    }

    // MARK: For the shader

    /// The outline row as `Map3DShaders.metal` takes its uniforms, four
    /// floats: the thickness in pixels, the depth and normal thresholds
    /// and the number of bands.
    public func uniformRow() -> SIMD4<Float> {
        SIMD4(outlineThicknessPx, depthEdgeThreshold, normalEdgeThreshold, Float(celBands))
    }

    /// The ink row: the ink's red, green and blue (0–1) and the shadows'
    /// lift.
    public func inkUniformRow() -> SIMD4<Float> {
        let red = Float((inkColorRGB >> 16) & 0xFF), green = Float((inkColorRGB >> 8) & 0xFF), blue = Float(inkColorRGB & 0xFF)
        return SIMD4(red / 255, green / 255, blue / 255, warmShadowLift)
    }

    /// The ink as the 3D map's vertices carry a colour.
    public var inkVertexColor: UInt32 { Map3DColor.rgb(inkColorRGB) }

    // MARK: The rules

    /// Lit luminance `l` (0–1) in flat colour: one of ``celBands`` steps,
    /// the darkest lifted by ``warmShadowLift``, the brightest 1. Never
    /// darker for a brighter `l`; a value that is not a number counts as 0.
    public func quantizeLuminance(_ l: Float) -> Float {
        let clamped = l.isFinite ? min(max(l, 0), 1) : 0
        let bands = Float(celBands)
        let band = min((clamped * bands).rounded(.down), bands - 1)
        let stepped = band / (bands - 1)
        return warmShadowLift + (1 - warmShadowLift) * stepped
    }

    /// How strongly (0–1) an outline is drawn between two neighbouring
    /// pixels: by their jump in depth (a share of the depth) or by how
    /// far their normals turn (`normalDot`, their cosine), whichever is
    /// stronger. Each rises smoothly from its threshold to twice it; a
    /// value that is not a number draws none.
    public func edgeStrength(depthDelta: Float, normalDot: Float) -> Float {
        func rise(_ value: Float, from start: Float) -> Float {
            guard value.isFinite, start > 0 else { return 0 }
            let t = min(max((value - start) / start, 0), 1)
            return t * t * (3 - 2 * t)
        }
        let depth = rise(abs(depthDelta), from: depthEdgeThreshold)
        let crease = normalDot.isFinite ? 1 - min(max(normalDot, -1), 1) : 0
        let normal = rise(crease, from: 1 - normalEdgeThreshold)
        return max(depth, normal)
    }
}
