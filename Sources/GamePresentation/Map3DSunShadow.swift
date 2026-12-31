import Foundation

// Decision 357: the sun's shadows on the 3D map, a shadow map
// (Web/CityView/src/world/environment.js's castShadow, MIT, decision 152):
// the city drawn once from the sun into a depth texture over a square
// round the camera's target, and every face the sun lights asks it whether
// something stands between. The sun moves slowly in game time, so the map
// is drawn again only when the sun has turned, the target has moved on or
// the scene has changed (the reference town scene redraws its shadows
// every other frame for the same reason), not every frame.

/// The sun's shadows on the 3D map: how large a square they cover, how the
/// sun sees it, when it is drawn again, and what the shaders are handed.
public enum Map3DSunShadow {
    /// How a quality, the phone and the GPU's budget draw the shadows: the
    /// texels a side of the map, and the fewest seconds between two
    /// drawings of it.
    public struct Plan: Equatable, Sendable {
        public var size: Int
        public var interval: Double
        /// Map3D phone performance, step 5 (2026-12-03): the shadow map's
        /// compares a lit pixel takes, ``taps`` (the tent of four) or one
        /// (the GPU's own two-by-two compare, a harder edge).
        public var taps = Map3DSunShadow.taps
        /// Map3D phone performance, step 5: the finest shadows, for the
        /// GPUs ``keepsFinest(gpuName:)`` names while the plan is not
        /// stepped down. The small street furniture casts its shadow too
        /// (``propsCastingNone(in:)`` is not left out), and afar the city
        /// casts from the camera's own level, not only from 16 m up
        /// (``farLevel(_:fine:)``).
        public var fine = false
    }

    /// The compares of the tent filter (`map3dSunSeen`), and the one
    /// Automatic takes once the GPU keeps over its budget.
    public static let taps = 4
    public static let loweredTaps = 1

    /// The texels a side of the map: 2048 (8 MB of 16-bit depth), half once the
    /// GPU keeps over its budget (``Map3DDrawScale``) or the phone is
    /// about to slow itself down for heat.
    public static let size = 2_048
    public static let loweredSize = 1_024
    /// A quarter of a second between drawings, a second once over budget.
    public static let interval = 0.25
    public static let loweredInterval = 1.0

    /// The plan under `quality` with Low Power Mode on or off, the phone at
    /// `heat` and the GPU over its budget or not; `nil`: no sun shadows
    /// (Saving, and Automatic when it saves), only decision 232's.
    /// On a GPU that keeps the `finest` shadows (``keepsFinest(gpuName:)``),
    /// a plan not stepped down is ``Plan/fine``.
    public static func plan(_ quality: Map3DQuality, lowPower: Bool, heat: Map3DQuality.Heat, overBudget: Bool,
                            finest: Bool = false) -> Plan? {
        let fine = finest
        switch quality {
        case .saving, .off:
            return nil
        case .automatic:
            if lowPower || heat >= .serious { return nil }
            return overBudget ? Plan(size: loweredSize, interval: loweredInterval, taps: loweredTaps) : Plan(size: size, interval: interval, fine: fine)
        case .high:
            return heat >= .critical ? Plan(size: loweredSize, interval: loweredInterval) : Plan(size: size, interval: interval, fine: fine)
        }
    }

    /// Half the square's side, in metres, at least and at most
    /// (environment.js: 220 to 1800, the camera's distance and a tenth
    /// more), in steps of 1.3 so it seldom changes.
    public static let nearest: Float = 220
    public static let farthest: Float = 1_800
    public static let step: Float = 1.3
    public static let reachPerDistance: Float = 1.1
    /// Farther out the shadows are too small to see: none drawn.
    public static let farthestCamera: Float = 4_000
    /// The sun never quite grazes the ground, so a shadow stays finite
    /// (environment.js: 0.06).
    public static let lowestSun: Float = 0.06
    /// How far along the sun's way, either side of the target, the map
    /// holds what casts or takes a shadow, in metres.
    public static let depthReach: Float = 4_000
    /// The sun turned this far (radians, about half a degree: a 30 m
    /// building's shadow moves some 30 cm at noon) draws the map again.
    public static let turn: Float = 0.01
    /// The target moved this share of the square's half side draws it
    /// again, round the new place.
    public static let moveShare: Float = 0.25

    /// Against shadow acne: each face looked up a texel out along its
    /// normal, and 0.3 m nearer the sun; the depth drawn pushed away by
    /// one and a half times its slope, at most 8 m (`setDepthBias`).
    public static let normalOffsetTexels: Float = 1
    public static let depthBias: Float = 0.3
    public static let slopeScale: Float = 1.5
    public static let slopeClamp: Float = 8
    /// The shadows fade out over the square's outer 15 %.
    public static let fadeFrom: Float = 0.85
    /// With the sun's shadows, decision 232's soft ones under buildings,
    /// trees and trains stay at this share, as the darker ground where
    /// they stand.
    public static let blobShare: Float = 0.6

    /// Half the square's side for a camera `distance` away.
    public static func extent(distance: Float) -> Float {
        extent(reach: distance * reachPerDistance)
    }

    /// Half the square's side that holds `reach` metres each way, in the
    /// steps of ``extent(distance:)``.
    static func extent(reach: Float) -> Float {
        let want = min(max(reach, nearest), farthest)
        let steps = (logf(want / nearest) / logf(step) - 1e-4).rounded(.up)
        return nearest * powf(step, max(steps, 0))
    }

    /// Toward the sun, lifted to ``lowestSun`` at the least.
    public static func sunWay(_ toward: Map3DPoint) -> Map3DPoint {
        let way = toward.normalized ?? .up
        guard way.y < lowestSun else { return way }
        let flat = Map3DPoint(way.x, 0, way.z).normalized ?? Map3DPoint(1, 0, 0)
        let across = (1 - lowestSun * lowestSun).squareRoot()
        return Map3DPoint(flat.x * across, lowestSun, flat.z * across)
    }

    /// The square the map covers and how the sun sees it.
    public struct Region: Equatable, Sendable {
        /// Its middle, the target on a grid of a quarter of ``extent``.
        public let centre: Map3DPoint
        /// Half its side, in metres.
        public let extent: Float
        /// Toward the sun.
        public let sun: Map3DPoint
        /// Texels a side.
        public let size: Int

        /// Metres a texel.
        public var texel: Float { 2 * extent / Float(size) }

        /// The sun's way across the square (right), up it and into it,
        /// one metre long each.
        var axes: (right: Map3DPoint, up: Map3DPoint, into: Map3DPoint) {
            let into = -sun
            let right = into.cross(.up).normalized ?? Map3DPoint(1, 0, 0)
            let up = right.cross(into).normalized ?? Map3DPoint(0, 0, -1)
            return (right, up, into)
        }

        /// From the scene to the map: x and y from −1 to 1 across the
        /// square (y up, the texture's rows the other way), the depth from
        /// 0 nearest the sun to 1 farthest. The square is moved to whole
        /// texels, so redrawing it elsewhere does not make the shadows'
        /// edges crawl.
        public var matrix: Map3DMatrix {
            let (right, up, into) = axes
            let t = texel
            let x = (centre.dot(right) / t).rounded() * t, y = (centre.dot(up) / t).rounded() * t
            let near = centre.dot(into) - depthReach, span = 2 * depthReach
            var m = Map3DMatrix.identity
            for (row, axis, scale, offset) in [(0, right, 1 / extent, -x / extent), (1, up, 1 / extent, -y / extent),
                                               (2, into, 1 / span, -near / span)] {
                m[row, 0] = axis.x * scale
                m[row, 1] = axis.y * scale
                m[row, 2] = axis.z * scale
                m[row, 3] = offset
            }
            return m
        }

        /// Whether a map drawn for this region is out of date for `wanted`.
        public func isStale(for wanted: Region) -> Bool {
            if wanted.extent != extent || wanted.size != size || wanted.centre != centre { return true }
            let cosine = min(max(sun.dot(wanted.sun), -1), 1)
            return acosf(cosine) > Map3DSunShadow.turn
        }
    }

    /// The region for a camera at `target` and `distance` with the sun
    /// toward `sun`, its map `size` texels a side; `nil` too far out.
    public static func region(target: Map3DPoint, distance: Float, sun: Map3DPoint, size: Int) -> Region? {
        guard distance <= farthestCamera, size > 0 else { return nil }
        let extent = extent(distance: distance)
        let grid = extent * moveShare
        func snapped(_ value: Float) -> Float { (value / grid).rounded() * grid }
        let centre = Map3DPoint(snapped(target.x), snapped(target.y), snapped(target.z))
        return Region(centre: centre, extent: extent, sun: sunWay(sun), size: size)
    }

    /// Decision 555: the region for `camera`. Leaning no more than its
    /// distance tilts it (``Map3DCamera/lean`` 0), the square round its
    /// target as ``region(target:distance:sun:size:)`` gives it. Leaned
    /// further, the ground in view reaches farther ahead than behind, so
    /// the square's middle moves ahead along the view to where the
    /// ground's nearest and farthest corners (``Map3DCamera/groundCorners``)
    /// are equally far, and it grows, if it must, until they all fall
    /// short of where the shadows fade (``fadeFrom``). A square holds at
    /// least a circle of its half side on the ground, whichever way the
    /// sun shines: across it the sun's way is level, and up it the ground
    /// is foreshortened, never stretched.
    /// Decision 1913: leaned past 60° the ground in view runs on to the
    /// horizon, so the square takes only the nearest of it
    /// (``leanReach``) and is never more than ``leanSteps`` larger than
    /// with no lean: the shadows round the target stay, the far ones fade.
    public static func region(camera: Map3DCamera, sun: Map3DPoint, size: Int) -> Region? {
        guard camera.lean > 0, camera.pitch == nil else {
            return region(target: camera.target, distance: camera.distance, sun: sun, size: size)
        }
        guard camera.distance <= farthestCamera, size > 0 else { return nil }
        let plain = extent(distance: camera.distance)
        let most = min(plain * powf(step, leanSteps), extent(reach: farthest))
        let (ahead, offset, reach) = fit(camera, holding: most * fadeFrom)
        let extent = max(plain, extent(reach: reach / fadeFrom))
        let grid = extent * moveShare
        func snapped(_ value: Float) -> Float { (value / grid).rounded() * grid }
        let middle = camera.target + ahead * offset
        let centre = Map3DPoint(snapped(middle.x), snapped(camera.target.y), snapped(middle.z))
        return Region(centre: centre, extent: extent, sun: sunWay(sun), size: size)
    }

    /// Decision 1913: how far ahead of the target a leaned camera's square
    /// looks, times its distance: a little more than the ground reaches at
    /// 60° (1.39), so up to there the square holds all of it.
    static let leanReach: Float = 1.4
    /// How many steps (``step``) a lean makes the square larger at most.
    static let leanSteps: Float = 2

    /// The level way `camera` faces, how far along it from the target the
    /// square's middle goes, and how far from there its farthest corner
    /// on the ground is, in metres. Decision 1913: no ground past
    /// ``leanReach`` is counted, and where the nearest and what is left of
    /// the farthest do not both fit in `holding` metres, the nearest does.
    static func fit(_ camera: Map3DCamera, holding: Float) -> (ahead: Map3DPoint, offset: Float, reach: Float) {
        let ahead = camera.forward, side = camera.right
        let corners = camera.groundCorners.map { corner -> (along: Float, across: Float) in
            let from = corner - camera.target
            return (from.dot(ahead), abs(from.dot(side)))
        }
        // The near pair and the far pair mirror each other across the view.
        let near = corners[0].along < corners[2].along ? corners[0] : corners[2]
        var far = corners[0].along < corners[2].along ? corners[2] : corners[0]
        let most = camera.distance * leanReach
        let cut = far.along > most
        if cut {
            // The view's side runs out as wide as the ground is deep in it.
            let sine = sinf(camera.tilt)
            func depth(_ along: Float) -> Float { along * sine + camera.distance }
            far = (most, near.across * depth(most) / max(depth(near.along), 1e-3))
        }
        let span = far.along - near.along
        var offset = span > 1e-3
            ? (far.along * far.along - near.along * near.along + far.across * far.across - near.across * near.across) / (2 * span)
            : 0
        offset = min(max(offset, near.along), far.along)
        func reach(_ c: (along: Float, across: Float)) -> Float {
            ((c.along - offset) * (c.along - offset) + c.across * c.across).squareRoot()
        }
        let widest = max(reach(near), reach(far))
        guard cut, widest > holding else { return (ahead, offset, widest) }
        return (ahead, max(offset - (widest - holding), near.along), holding)
    }

    /// How strong the sun's shadows are under `lighting`: by day, gone as
    /// the sun sets (the moon's light casts none). How dark they come out
    /// follows the sun's own light, which they take away (weaker under
    /// rain and at dusk).
    public static func strength(_ lighting: Map3DLighting) -> Float {
        Map3DSeeThrough.smoothstep(0.3, 0.9, lighting.daylight)
    }

    /// Decision 232's shadows' strength beside the sun's, `drawn` or not.
    public static func blobStrength(_ lighting: Map3DLighting, drawn: Bool) -> Float {
        let sun = drawn ? strength(lighting) : 0
        return Map3DShadow.strength(lighting) * (1 - (1 - blobShare) * sun)
    }

    /// The rows the shaders read after decision 356's (`Map3DUniforms`'s
    /// `sunMatrix` and `sunShadow` in `Map3DShaders.metal`): the matrix,
    /// then the strength (0 leaves them out), a texel of the texture, the
    /// normal's offset in metres and the depth's bias in the map's depth.
    /// Map3D phone performance, step 5: with one tap (``Plan/taps``) the
    /// texel goes negative, which the shader reads as one compare.
    public static func rows(_ region: Region?, lighting: Map3DLighting, taps: Int = Self.taps) -> [Float] {
        guard let region else { return Map3DMatrix.identity.columns + [0, 0, 0, 0] }
        let texel = 1 / Float(region.size)
        return region.matrix.columns
            + [strength(lighting), taps == 1 ? -texel : texel, region.texel * normalOffsetTexels, depthBias / (2 * depthReach)]
    }

    /// Map3D phone performance, step 5 (2026-12-03): the street furniture
    /// small enough to cast no sun shadow, the pack's models at most
    /// ``smallHeight`` tall and ``smallAcross`` across (benches, bins,
    /// bollards, post boxes, vending machines). The street lights, signals
    /// and trees, taller, cast theirs; so does everything that is not
    /// street furniture (the city's buildings, the landmarks, the trains
    /// are not drawn into the map as these models).
    public static func propsCastingNone(in pack: Map3DModelPack) -> Set<Int> {
        Set(pack.models.indices.filter { index in
            let model = pack.models[index]
            let across = max(model.maximum.x - model.minimum.x, model.maximum.y - model.minimum.y)
            return model.maximum.z - model.minimum.z <= smallHeight && across <= smallAcross
        })
    }

    /// Map3D phone performance, step 5 (the author, 2026-12-04): the GPUs
    /// that keep the finest sun shadows, by `MTLDevice.name` ("Apple M4
    /// GPU", "Apple A19 Pro GPU"): the M4 and later, and the A19 Pro
    /// (iPhone 17 Pro) and later. The A19 without "Pro", the A18 Pro, the
    /// M3 and older save them, and so does a name that says neither.
    public static func keepsFinest(gpuName name: String) -> Bool {
        for (prefix, from) in [("Apple M", 4), ("Apple A", 19)] where name.hasPrefix(prefix) {
            let rest = name.dropFirst(prefix.count)
            let digits = rest.prefix(while: \.isNumber)
            guard let number = Int(digits) else { return false }
            if number != from { return number > from }
            return prefix == "Apple M" || rest.dropFirst(digits.count).hasPrefix(" Pro")
        }
        return false
    }

    public static let smallHeight: Float = 2
    public static let smallAcross: Float = 3

    /// Map3D phone performance, step 5: a chunk drawn from afar casts the
    /// simplified city's things from this size class up (16 m: a house
    /// and less casts none; the large buildings and the landmarks, always
    /// drawn, still do), whatever the camera's level draws of them.
    public static let farFromRank = Map3DFarDetail.rank(size: 16)

    /// The far level the sun's map draws a chunk afar at, the camera's
    /// being `level`; a ``Plan/fine`` plan keeps the camera's.
    public static func farLevel(_ level: Int, fine: Bool = false) -> Int { fine ? level : max(level, farFromRank) }

    /// The depth bias's clamp in the map's depth (`setDepthBias`).
    public static var slopeClampDepth: Float { slopeClamp / (2 * depthReach) }

    /// Decision 1212: vertical drop range (metres) over which a dynamic shadow
    /// fragment floating above a farther ground surface in the sun shadow map
    /// smoothly fades out (`1.0–2.5 m`).
    public static let heightGuardFadeStart: Float = 1.0
    public static let heightGuardFadeEnd: Float = 2.5

    /// Decision 1212: CPU reference matching `map3dShadowHeightGuard` in
    /// `Map3DShaders.metal`. Returns an alpha multiplier in `[0, 1]`.
    public static func heightGuardAlphaScale(
        world: Map3DPoint,
        blockerDepth: Float,
        matrix: Map3DMatrix,
        sunDirectionY: Float,
        texelMetres: Float
    ) -> Float {
        guard let at = matrix.project(world), max(abs(at.x), abs(at.y)) < 1, at.z > 0, at.z < 1,
              blockerDepth > at.z else { return 1 }
        let rx = matrix[2, 0], ry = matrix[2, 1], rz = matrix[2, 2]
        let invSpan = (rx * rx + ry * ry + rz * rz).squareRoot()
        guard invSpan > 1e-8 else { return 1 }
        let rayDrop = (blockerDepth - at.z) / invSpan
        let sunY = max(sunDirectionY, -ry / invSpan)
        let horizontal = max(0, 1 - sunY * sunY).squareRoot()
        let slopeBias = min(slopeScale * texelMetres * horizontal, slopeClamp * sunY)
        let verticalDrop = max(0, rayDrop * sunY - slopeBias)
        return 1 - Map3DSeeThrough.smoothstep(heightGuardFadeStart, heightGuardFadeEnd, verticalDrop)
    }
}
