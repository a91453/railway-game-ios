import Foundation

/// Decision 1186 (`TRAIN-SIM-3D-CAB`): cross-platform kinematic model and vertex
/// generator for windshield raindrops and animated windshield wipers.
/// Keeps all geometry and animation parameters in `GamePresentation` (no Metal
/// dependency) so Android Filament/Vulkan and iOS Metal share identical behavior.
public struct Map3DCabWindshieldState: Equatable, Sendable {
    public let rainAmount: Float
    public let isSnow: Bool
    public let isUnderground: Bool
    public let reduceMotion: Bool
    public let elapsedSeconds: Double

    /// Effective liquid rain intensity on the outer glass (`0` when dry, snowing, or underground).
    public var activeRainIntensity: Float {
        guard !isSnow, !isUnderground else { return 0 }
        return max(0, rainAmount)
    }

    /// Whether the windshield should show visible moisture droplets.
    public var drawsRaindrops: Bool {
        activeRainIntensity > 0.01
    }

    /// Whether wipers should actively sweep back and forth across the windshield.
    public var wipersAreActive: Bool {
        drawsRaindrops && !reduceMotion
    }

    /// Deterministic wiper sweep cycle period in seconds, scaling faster from regular rain
    /// (`1.0`) to thunderstorm (`1.25`) to typhoon (`1.5`).
    public var wiperCycleSeconds: Double {
        let intensity = Double(activeRainIntensity)
        guard intensity > 0.01 else { return 2.8 }
        if intensity >= 1.4 { return 1.10 }
        if intensity >= 1.15 { return 1.50 }
        return 2.40
    }

    public init(
        rainAmount: Float,
        isSnow: Bool = false,
        isUnderground: Bool = false,
        reduceMotion: Bool = false,
        elapsedSeconds: Double = 0
    ) {
        self.rainAmount = rainAmount
        self.isSnow = isSnow
        self.isUnderground = isUnderground
        self.reduceMotion = reduceMotion
        self.elapsedSeconds = elapsedSeconds
    }

    /// Normalized sweep progress in `[0, 1]` where `0` is parked on the outer side
    /// and `1` is full inward reach across the glass.
    public var sweepProgress: Float {
        guard wipersAreActive else { return 0 }
        let period = wiperCycleSeconds
        let phase = (elapsedSeconds.truncatingRemainder(dividingBy: period) + period)
            .truncatingRemainder(dividingBy: period) / period
        // Continuous half-sine pulse with a short pause near park when rain is light.
        let dwellFraction: Double = activeRainIntensity < 1.15 ? 0.24 : 0.06
        if phase < dwellFraction { return 0 }
        let active = (phase - dwellFraction) / (1.0 - dwellFraction)
        // Smooth ease-in-out bounce from 0 -> 1 -> 0 over `active in [0, 1]`.
        let wave = 0.5 - 0.5 * cos(active * 2.0 * .pi)
        return Float(wave)
    }

    /// Signed sweep direction velocity sign (`+1` sweeping toward left/+Y, `-1` returning toward park).
    public var isReturningStroke: Bool {
        guard wipersAreActive else { return false }
        let period = wiperCycleSeconds
        let phase = (elapsedSeconds.truncatingRemainder(dividingBy: period) + period)
            .truncatingRemainder(dividingBy: period) / period
        let dwellFraction: Double = activeRainIntensity < 1.15 ? 0.24 : 0.06
        guard phase >= dwellFraction else { return false }
        let active = (phase - dwellFraction) / (1.0 - dwellFraction)
        return active > 0.5
    }

    /// Current wiper blade angle in radians for `pivot`, sweeping smoothly from its parked
    /// outer angle across the windshield.
    public func wiperAngle(for pivot: Map3DCabVariant.WiperPivot) -> Float {
        let parkAngle: Float = pivot.topHung ? 0.62 : -0.62
        let farAngle: Float = pivot.topHung ? -pivot.maxSweepRadians : pivot.maxSweepRadians
        // When Reduce Motion is enabled during rain, park still instead of oscillating.
        let t = sweepProgress
        return parkAngle + (farAngle - parkAngle) * t
    }
}

/// Cross-platform geometry helpers placing windshield glass quads and animated wiper
/// blades into cab-local coordinates (`+X` forward, `+Y` left, `+Z` up).
public enum Map3DCabWindshieldGeometry {
    /// Planar vertex for the cross-platform windshield droplet fragment pass (`uv` in `[0, 1]`).
    public struct QuadVertex: Equatable, Sendable {
        public let position: Map3DPoint
        public let normal: Map3DPoint
        public let u: Float
        public let v: Float

        public init(position: Map3DPoint, normal: Map3DPoint, u: Float, v: Float) {
            self.position = position
            self.normal = normal
            self.u = u
            self.v = v
        }
    }

    /// Generates the 6 vertices (2 triangles, CCW when viewed from the driver looking `+X`)
    /// spanning `frame` in cab-local space (`u`: 0 right -> 1 left, `v`: 0 bottom -> 1 top).
    public static func glassQuadTriangles(for frame: Map3DCabVariant.WindshieldFrame) -> [QuadVertex] {
        let normal = frame.inwardNormal
        let br = QuadVertex(position: frame.point(u: 0, v: 0), normal: normal, u: 0, v: 0)
        let bl = QuadVertex(position: frame.point(u: 1, v: 0), normal: normal, u: 1, v: 0)
        let tl = QuadVertex(position: frame.point(u: 1, v: 1), normal: normal, u: 1, v: 1)
        let tr = QuadVertex(position: frame.point(u: 0, v: 1), normal: normal, u: 0, v: 1)
        return [br, tl, bl, br, tr, tl]
    }

    /// Builds opaque cab-space `Map3DVertex` triangles for all animated wiper blades
    /// of `spec` at `state`. Sits slightly closer to the driver (`-0.012 m` along `X`) than
    /// `windshield` so wipers cleanly draw over raindrops while remaining occluded by cab
    /// frames, transoms, and dashboard pods.
    public static func wiperVertices(for spec: Map3DCabVariant.Spec, state: Map3DCabWindshieldState) -> [Map3DVertex] {
        let frame = spec.windshield
        let normal = frame.inwardNormal
        let dx = frame.topX - frame.bottomX
        let dz = frame.topZ - frame.bottomZ
        let glassHeight = max(0.01, sqrtf(dx * dx + dz * dz))
        let color = Map3DPalette.dark
        let bladeAccentColor = Map3DPalette.rail

        func glassPoint(y: Float, vMetres: Float, depthBias: Float) -> Map3DPoint {
            let t = vMetres / glassHeight
            return Map3DPoint(
                frame.bottomX + dx * t + depthBias,
                y,
                frame.bottomZ + dz * t
            )
        }

        var out: [Map3DVertex] = []
        out.reserveCapacity(spec.wipers.count * 12)
        for pivot in spec.wipers {
            let angle = state.wiperAngle(for: pivot)
            let dirSign: Float = pivot.topHung ? -1 : 1
            let baseV: Float
            if let explicitZ = pivot.pivotZ {
                let ratio = (explicitZ - frame.bottomZ) / max(0.01, dz)
                baseV = ratio * glassHeight
            } else {
                baseV = pivot.topHung ? glassHeight - 0.02 : 0.02
            }

            // Angle 0 points straight along the glass vertical axis; positive tilts toward +Y (left).
            let armDY = sinf(angle)
            let armDV = dirSign * cosf(angle)
            let perpY = cosf(angle)
            let perpV = -dirSign * sinf(angle)

            func quad(startFraction: Float, endFraction: Float, halfWidth: Float, paint: UInt32, bias: Float) {
                let len0 = pivot.bladeLength * startFraction
                let len1 = pivot.bladeLength * endFraction
                let y0 = pivot.pivotY + armDY * len0
                let v0 = baseV + armDV * len0
                let y1 = pivot.pivotY + armDY * len1
                let v1 = baseV + armDV * len1

                let p0 = glassPoint(y: y0 - perpY * halfWidth, vMetres: v0 - perpV * halfWidth, depthBias: bias)
                let p1 = glassPoint(y: y0 + perpY * halfWidth, vMetres: v0 + perpV * halfWidth, depthBias: bias)
                let p2 = glassPoint(y: y1 + perpY * halfWidth, vMetres: v1 + perpV * halfWidth, depthBias: bias)
                let p3 = glassPoint(y: y1 - perpY * halfWidth, vMetres: v1 - perpV * halfWidth, depthBias: bias)
                for p in [p0, p1, p2, p0, p2, p3] {
                    out.append(Map3DVertex(p, normal: normal, color: paint, layer: Map3DVertex.plain))
                }
            }

            // Pantograph arm from pivot to blade carrier, plus wider dark rubber blade edge.
            quad(startFraction: 0.0, endFraction: 0.48, halfWidth: 0.011, paint: bladeAccentColor, bias: -0.010)
            quad(startFraction: 0.25, endFraction: 1.0, halfWidth: 0.015, paint: color, bias: -0.012)
        }
        return out
    }

    /// Computes metric `(xMetres, yMetres)` pivot coordinates on the windshield quad
    /// (`x` from right edge `0` to left edge `width`, `y` along glass from sill `0` to header `heightAlongGlass`),
    /// blade length in metres, and current sweep angle in radians for cross-platform Metal/Vulkan shaders.
    public static func shaderWipers(for spec: Map3DCabVariant.Spec, state: Map3DCabWindshieldState) -> (
        glassSizeMetres: (width: Float, height: Float),
        pivot0: (xMetres: Float, yMetres: Float, lengthMetres: Float, angle: Float, topHung: Float),
        pivot1: (xMetres: Float, yMetres: Float, lengthMetres: Float, angle: Float, topHung: Float)
    ) {
        let frame = spec.windshield
        let width = max(0.01, frame.width)
        let dz = frame.topZ - frame.bottomZ
        let height = max(0.01, frame.heightAlongGlass)

        func pack(_ pivot: Map3DCabVariant.WiperPivot?) -> (xMetres: Float, yMetres: Float, lengthMetres: Float, angle: Float, topHung: Float) {
            guard let pivot else { return (-10, -10, 0, 0, 0) }
            let xMetres = pivot.pivotY - frame.rightY
            let yMetres: Float
            if let explicitZ = pivot.pivotZ {
                yMetres = ((explicitZ - frame.bottomZ) / max(0.01, dz)) * height
            } else {
                yMetres = pivot.topHung ? height - 0.02 : 0.02
            }
            return (xMetres, yMetres, pivot.bladeLength, state.wiperAngle(for: pivot), pivot.topHung ? 1 : 0)
        }

        let p0 = pack(spec.wipers.first)
        let p1 = pack(spec.wipers.dropFirst().first)
        return ((width, height), p0, p1)
    }
}
