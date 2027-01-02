import Foundation

// Decision 1299: 3D road presentation (Phase A).
// Three rendering improvements shared across every real-world map, with no
// map-pack rebuild and no GameCore changes:
// 1. Reversed-Z clip-space depth bias (`roadDepthBias`, `markingDepthBias`)
//    paired with tightened physical road/marking lifts in `Map3DRealGround`,
//    so road decks and painted markings sit tight to the sidewalk and asphalt
//    without Z-fighting at any camera distance.
// 2. Screen-space anti-shimmer fade (`markingFadeRange`) for crosswalks,
//    lane arrows, centre lines and junction paint (`Map3DVertex.roadMarking`),
//    blending narrow paint smoothly back into road asphalt once a pixel spans
//    0.15–0.45 m.
// 3. Night street-light pool occlusion (`roadPoolBridgeHeight`) under low
//    bridges and viaducts: at night when the sun-shadow map is otherwise idle,
//    `Map3DShelter` lends the overhead depth map at Decision 1295's 1.0 s
//    cadence so `map3dRoadPool` dims cleanly beneath low overpasses (<= 16 m)
//    while leaving open streets and tall decks (>= 26 m) lit.

/// Decision 1299: numbers shared between Swift rules/tests and
/// `Map3DShaders.metal` for 3D road depth bias, distant marking fade and
/// night street-light occlusion under bridges and viaducts.
public enum Map3DRoadPresentation {
    /// Reversed-Z depth push for road carriageways (`Map3DVertex.road`):
    /// fractional eye-distance slope and hard cap in world metres.
    public static let roadDepthSlope: Float = 0.0005
    public static let roadDepthMaxMetres: Float = 0.14

    /// Reversed-Z depth push for road markings (`Map3DVertex.roadMarking`,
    /// `Map3DSurface.crosswalk`, `Map3DSurface.laneArrows`): kept strictly
    /// ahead of road carriageways yet capped well below vehicle and bridge heights.
    public static let markingDepthSlope: Float = 0.0012
    public static let markingDepthMaxMetres: Float = 0.30

    /// Pixel footprint range (world metres per pixel) over which road markings
    /// fade smoothly back into the road asphalt colour to suppress shimmer.
    public static let markingFadeStartMetresPerPixel: Float = 0.15
    public static let markingFadeEndMetresPerPixel: Float = 0.45

    /// Target asphalt colour for plain-geometry road markings fading at distance
    /// (`Map3DPalette.road(.primary)`, `#9B9AA5`, kept unchanged by `Map3DLook`).
    public static let fadeAsphalt: UInt32 = 0x9B9AA5

    /// Overhead structure clearance thresholds (metres) for dimming night
    /// `map3dRoadPool` pools beneath bridges and viaducts: surfaces within
    /// `roadPoolBridgeMinMetres` of the top depth are open sky, clearances up
    /// to `roadPoolBridgeFadeStartMetres` extinguish the pool, and clearances
    /// at or above `roadPoolBridgeFadeEndMetres` stay fully lit.
    public static let roadPoolBridgeMinMetres: Float = 1.5
    public static let roadPoolBridgeFadeStartMetres: Float = 16.0
    public static let roadPoolBridgeFadeEndMetres: Float = 26.0

    /// Orthographic vertical depth span (metres) of `Map3DSunShadow.Region`
    /// when drawn straight down (`2 * Map3DSunShadow.depthReach`).
    public static var shelterDepthSpanMetres: Float { 2 * Map3DSunShadow.depthReach }

    /// Whether the idle sun-shadow map should be lent straight down at night
    /// for bridge/viaduct road-pool occlusion.
    /// Decision 1400: only with a raised deck where the map would look
    /// (`raisedDeckInView`, asked only after dark): on flat ground there is
    /// nothing overhead to dim a pool, and the depth pass would be wasted.
    /// Rain and snow still ask for the map on their own
    /// (``Map3DSurfaceWeather/wantsShelter(rain:surface:nightOverhead:)``).
    public static func wantsNightOverhead(lights: Float, sunStrength: Float, raisedDeckInView: () -> Bool = { true }) -> Bool {
        lights > 0 && sunStrength <= 0 && raisedDeckInView()
    }

    /// Decision 1400: whether a chunk's box (`minimum` to `maximum`, scene
    /// metres) reaches into the square `region` holds, on the ground.
    public static func reaches(_ region: Map3DSunShadow.Region, minimum: Map3DPoint, maximum: Map3DPoint) -> Bool {
        let centre = region.centre, extent = region.extent
        return maximum.x >= centre.x - extent && minimum.x <= centre.x + extent
            && maximum.z >= centre.z - extent && minimum.z <= centre.z + extent
    }

    /// Reversed-Z forward depth push (world metres) for a vertex `layer` at
    /// clip `w` (`eyeDistance` metres). Matches `map3dRoadDepthPushMetres`.
    public static func depthPushMetres(layer: Float, eyeDistance: Float) -> Float {
        let d = max(eyeDistance, 0)
        if layer < -20.5 && layer > -21.5 {
            return min(d * markingDepthSlope, markingDepthMaxMetres)
        }
        if layer >= 0 {
            let surface = Int(layer + 0.5) % Map3DPaint.detailStep
            if surface == Map3DSurface.crosswalk.rawValue || surface == Map3DSurface.laneArrows.rawValue {
                return min(d * markingDepthSlope, markingDepthMaxMetres)
            }
        }
        if layer < -10.5 && layer > -11.5 {
            return min(d * roadDepthSlope, roadDepthMaxMetres)
        }
        return 0
    }

    /// Decision 2570: clip `z` of a vertex of `layer` after the depth push,
    /// operation for operation as `map3dApplyRoadDepthBias`. Never less than
    /// `z`: a vertex between the eye and the near plane (`0 < w < near`, where
    /// Reversed-Z already has `z > w`) is left as it is, not clamped down to
    /// `w`, which would sink the whole of a long road quad.
    public static func biasedClipZ(z: Float, w: Float, layer: Float) -> Float {
        let push = depthPushMetres(layer: layer, eyeDistance: w)
        guard push > 0, w > 0, z > 0, z < w else { return z }
        return min(w, z + z * (push / max(w, 1)))
    }

    /// Smoothstep blend factor (0 = crisp paint, 1 = blended into asphalt)
    /// for a pixel spanning `pixelMetres` world metres on the road surface.
    public static func markingFade(pixelMetres: Float) -> Float {
        smoothstep(markingFadeStartMetresPerPixel, markingFadeEndMetresPerPixel, pixelMetres)
    }

    /// Night street-light pool multiplier (0 under low bridge, 1 open sky or
    /// tall clearance >= 26 m). Matches `map3dRoadPoolOverhead`.
    public static func roadPoolOverheadFactor(overheadMetres: Float, trusted: Float, edge: Float = 0) -> Float {
        guard trusted > 0, edge < 1 else { return 1 }
        if overheadMetres <= roadPoolBridgeMinMetres { return 1 }
        let open = smoothstep(roadPoolBridgeFadeStartMetres, roadPoolBridgeFadeEndMetres, overheadMetres)
        let weight = trusted * (1 - smoothstep(0.85, 1.0, edge))
        return 1 + (open - 1) * weight
    }

    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
