import Foundation
import GameCore

/// The native 3D map's camera (ARCHITECTURE decision 229): it looks at a
/// point on the ground from `distance` metres away, turned `heading` from
/// north and tilted by how close it is: straight down from far away, like
/// the 2D map, leaning over as it comes closer (NEXT_PRIORITIES §0 item 14,
/// "the same map tilts as you zoom in"). The references have no rule for
/// the tilt (MapLibre's camera tilts by hand; gap): this one is the
/// project's own, its closest tilt rail-3d's default pitch of 55°.
public struct Map3DCamera: Hashable, Sendable {
    /// The point looked at, in the scene's metres (on the ground).
    public var target: Map3DPoint
    /// How far the eye is from the target, in metres.
    public var distance: Float
    /// The way the view faces, in radians clockwise from north.
    public var heading: Float
    /// The view's size in points, for its shape.
    public var viewport: (width: Float, height: Float)
    /// From this distance out this camera looks straight down
    /// (``tilt(atDistance:from:)``): ``flatFrom`` unless a pinch handed the
    /// 2D map over closer in (decision 313: the 2D map's closest zoom), so
    /// the handed-over map starts straight down and leans from there.
    public var tiltsFrom: Float = Map3DCamera.flatFrom
    /// Decision 333: a tilt set outright, in radians from straight down,
    /// in place of the one ``tilt(atDistance:from:)`` gives: a train's
    /// follow view (``Map3DFollow``) and a flight to one
    /// (``Map3DFlight``). `nil` tilts by the distance.
    public var pitch: Float?
    /// Decision 337: the view's height as an angle, set outright in place
    /// of ``fieldOfView``: the cab view's wider lens (``Map3DFollow``).
    /// `nil` is ``fieldOfView``.
    public var lens: Float?
    /// Decision 555: the tilt two fingers dragged up the screen add, in
    /// radians, beyond ``tilt(atDistance:from:)``'s, at most up to
    /// ``mostLean`` (``tilt(atDistance:from:lean:)``). It stays when the
    /// fingers lift, and fades out from ``leanHoldsTo`` to ``leanGoneFrom``
    /// (decision 1913), so a camera pulled out past that looks straight
    /// down. 0 (the default) is the distance's tilt alone (decisions 269
    /// and 313).
    public var lean: Float = 0
    /// Decision 1210: bank angle around the view axis, in radians (positive
    /// rolls clockwise / right side down into a right-hand curve). 0 (the
    /// default) keeps the horizon level.
    public var roll: Float = 0
    /// Decision 1263: how far the whole picture moves aside on the screen,
    /// in the view's −1…1 across and up (``CameraFramingShift``), so the
    /// subject stands clear of a panel open over part of the map. The
    /// point looked at (``target``) is drawn there instead of in the
    /// middle; the lens and the eye do not change. ``CameraFramingShift/none``
    /// (the default) is the picture as before.
    public var framingShift: CameraFramingShift = .none
    /// Decision 1954: how much farther than its distance alone gives the
    /// view draws, in metres: following an aircraft high up
    /// (``Map3DFollow/Pose/skyReach``), whose ground is farther off than a
    /// near camera's ``depthRange`` reaches. 0 (the default) everywhere else.
    public var skyReach: Float = 0
    /// Decision 2357: how far the view draws at the least, in metres: as far
    /// as the tallest landmarks past the built ground
    /// (``Map3DSkylineBeacons/drawsTo``) while any of them is drawn. 0 (the
    /// default) everywhere else. Only the frame's picture is drawn by it:
    /// the fog and what is in view stay ``depthRange``'s without it.
    public var skylineReach: Float = 0
    /// Decision 2365: the same for the mountains round the map
    /// (``Map3DHorizonRings/farPlane``), in a frame that draws them. 0 (the
    /// default) in every other, looking down or on a map without heights.
    public var ringReach: Float = 0

    public static let nearest: Float = 60
    public static let farthest: Float = 12_000
    /// The view's height, as an angle (35°).
    public static let fieldOfView: Float = 35 * .pi / 180
    /// From this distance out the map looks straight down; at ``tiltedFrom``
    /// and closer it leans ``mostTilt`` over. Decision 269: flat as far in
    /// as the 2D map's closer zooms (where a pinch hands the 2D map over,
    /// ``Map3DHandoff``; decision 313 hands over closer in, at the 2D
    /// map's closest zoom, and that camera is flat from there,
    /// ``tiltsFrom``), 34–40° at 150–200 m (the owner's target picture,
    /// HANDOFF §4.4), at most 42° (55° from 300 m in before).
    public static let flatFrom: Float = 800
    public static let tiltedFrom: Float = 120
    public static let mostTilt: Float = 42 * .pi / 180
    /// Decision 1913: the most two fingers lean the view over (80°, the
    /// photo mode's skyline, ``PhotoSpots/skylineTilts``; 60° in decision
    /// 555). The horizon shows past 72.5°.
    public static let mostLean: Float = 80 * .pi / 180
    /// Decision 1913: two fingers lean the view all the way to
    /// ``mostLean`` from this distance in, and not at all from
    /// ``leanGoneFrom`` out, where the map is a plan of the network
    /// (``leanShare(atDistance:)``).
    public static let leanHoldsTo: Float = 1_200
    public static let leanGoneFrom: Float = 2_400
    /// Decision 1913: how high the eye stands over level ground at its
    /// lowest, in metres: ``nearest``, leaned ``mostLean`` (10.4 m).
    public static let lowestEye: Float = nearest * cosf(mostLean)
    /// Decision 555: degrees of tilt a point two fingers drag up the
    /// screen (MapLibre's `degreesPerPixelMoved`, 0.5).
    public static let leanPerPoint: Float = 0.5 * .pi / 180

    public init(target: Map3DPoint = .zero, distance: Float = 1_200, heading: Float = 0, viewport: (width: Float, height: Float) = (390, 844)) {
        self.target = target
        self.distance = min(max(distance, Self.nearest), Self.farthest)
        self.heading = heading
        self.viewport = viewport
    }

    public static func == (a: Map3DCamera, b: Map3DCamera) -> Bool {
        a.target == b.target && a.distance == b.distance && a.heading == b.heading && a.tiltsFrom == b.tiltsFrom && a.pitch == b.pitch
            && a.lens == b.lens && a.lean == b.lean && a.roll == b.roll && a.framingShift == b.framingShift && a.skyReach == b.skyReach
            && a.skylineReach == b.skylineReach && a.ringReach == b.ringReach
            && a.viewport.width == b.viewport.width && a.viewport.height == b.viewport.height
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(target)
        hasher.combine(distance)
        hasher.combine(heading)
        hasher.combine(tiltsFrom)
        hasher.combine(pitch)
        hasher.combine(lens)
        hasher.combine(lean)
        hasher.combine(roll)
        hasher.combine(framingShift)
        hasher.combine(skyReach)
        hasher.combine(skylineReach)
        hasher.combine(ringReach)
    }

    /// The tilt from straight down at `distance`, in radians: 0 from
    /// `flat` (``flatFrom`` unless said) out, ``mostTilt`` from
    /// ``mostTiltedDistance(flatFrom:)`` in, and between, a smoothstep over
    /// the distance's logarithm, so each pinch tilts the map a like step.
    public static func tilt(atDistance distance: Float, from flat: Float = flatFrom) -> Float {
        let most = mostTiltedDistance(flatFrom: flat)
        guard distance < flat else { return 0 }
        guard distance > most else { return mostTilt }
        let t = (logf(flat) - logf(distance)) / (logf(flat) - logf(most))
        return mostTilt * t * t * (3 - 2 * t)
    }

    /// Where a camera flat from `flat` metres leans all the way:
    /// ``tiltedFrom``, or closer for one flat from nearer in (decision 313:
    /// a phone held sideways hands over at about 150 m), so the lean still
    /// takes a few pinches; never closer than ``nearest``.
    public static func mostTiltedDistance(flatFrom flat: Float) -> Float {
        min(tiltedFrom, max(nearest, flat * 0.45))
    }

    /// Decision 1913: how much of ``lean`` shows at `distance`: all of it
    /// up to ``leanHoldsTo``, none from ``leanGoneFrom`` out, a smoothstep
    /// between.
    public static func leanShare(atDistance distance: Float) -> Float {
        guard distance > leanHoldsTo else { return 1 }
        guard distance < leanGoneFrom else { return 0 }
        let t = (leanGoneFrom - distance) / (leanGoneFrom - leanHoldsTo)
        return t * t * (3 - 2 * t)
    }

    /// Decision 1913: the tilt at `distance` with `lean` added, as much of
    /// it as shows there (``leanShare(atDistance:)``), at most
    /// ``mostLean``. With no lean, ``tilt(atDistance:from:)``, bit for bit.
    public static func tilt(atDistance distance: Float, from flat: Float = flatFrom, lean: Float) -> Float {
        let own = tilt(atDistance: distance, from: flat)
        guard lean > 0 else { return own }
        return min(own + min(lean, mostLean) * leanShare(atDistance: distance), max(own, mostLean))
    }

    public var tilt: Float { pitch ?? Self.tilt(atDistance: distance, from: tiltsFrom, lean: lean) }

    /// The most ``lean`` that still changes the tilt at this distance: what
    /// takes the distance's own tilt to ``mostLean``. `nil` where the
    /// camera does not lean: its tilt set outright (``pitch``: a followed
    /// train, a flight), or out past ``leanGoneFrom``.
    private var leanRoom: Float? {
        let share = Self.leanShare(atDistance: distance)
        guard pitch == nil, share > 0 else { return nil }
        let own = Self.tilt(atDistance: distance, from: tiltsFrom)
        return min(max(Self.mostLean - own, 0) / share, Self.mostLean)
    }

    /// Decision 555: the camera as two fingers drag up the screen `dy`
    /// points (down is positive, so up leans over): ``lean``
    /// ``leanPerPoint`` a point more, the tilt between the distance's own
    /// and ``mostLean``.
    /// Decision 1913: where the lean fades out (past ``leanHoldsTo``) the
    /// view tilts by its share of that, not faster to make up for it: a
    /// small drag from far out would otherwise store a whole lean, and the
    /// view fall over as the map is pinched in.
    public func leaned(dy: Float) -> Map3DCamera {
        guard dy.isFinite, let room = leanRoom else { return self }
        var camera = self
        camera.lean = min(max(min(lean, room) - dy * Self.leanPerPoint, 0), room)
        return camera
    }

    /// Decision 1913: the camera leaned until it looks `wanted` radians
    /// from straight down, or as near that as two fingers can lean it here.
    public func leaned(toTilt wanted: Float) -> Map3DCamera {
        guard wanted.isFinite, let room = leanRoom else { return self }
        var camera = self
        let own = Self.tilt(atDistance: distance, from: tiltsFrom)
        camera.lean = min(max((wanted - own) / Self.leanShare(atDistance: distance), 0), room)
        return camera
    }

    /// Decision 1913: how far over the ground under it a leaned camera's
    /// eye should stand, in metres: under ``lowestEye``, so level ground
    /// never takes any of the lean away.
    public static let leanClearance: Float = 10

    /// Decision 1913: the camera leaned less, if it must be, until its eye
    /// stands `clearance` metres over the ground under it (`ground`, the
    /// height at a scene x and z), so a low view does not back into a
    /// hill. Only ``lean`` changes, never past 0: the distance's own tilt
    /// is left as it is, and so is a tilt set outright (``pitch``). A
    /// height that is not a number holds nothing back.
    ///
    /// ``Map3DLeanHold`` passes each frame's camera through it (decision
    /// 1923); it reads the ground at some 90 places at most, and only the
    /// eye's place counts, not what stands between it and the target.
    public func leanedClear(of ground: (_ x: Float, _ z: Float) -> Float, clearance: Float = leanClearance) -> Map3DCamera {
        guard lean > 0, leanRoom != nil else { return self }
        func isClear(_ camera: Map3DCamera) -> Bool {
            let eye = camera.eye, under = ground(eye.x, eye.z)
            return !under.isFinite || eye.y >= under + clearance
        }
        if isClear(self) { return self }
        let own = Self.tilt(atDistance: distance, from: tiltsFrom)
        let step: Float = .pi / 180
        var blocked = tilt
        while blocked > own {
            var clear = max(blocked - step, own)
            if isClear(leaned(toTilt: clear)) {
                // Between the two, so the view does not step by degrees.
                for _ in 0..<8 {
                    let middle = (clear + blocked) / 2
                    if isClear(leaned(toTilt: middle)) { clear = middle } else { blocked = middle }
                }
                return leaned(toTilt: clear)
            }
            blocked = clear
        }
        var camera = self
        camera.lean = 0
        return camera
    }

    /// Decision 555: where the view's four corners meet the ground at the
    /// target's height, in the order bottom left, bottom right, top
    /// left, top right; a corner looking above the horizon (the top ones
    /// past 72.5°, decision 1913) is where its ray ends on the far plane,
    /// over the ground. For the sun's shadows' square (``Map3DSunShadow``).
    public var groundCorners: [Map3DPoint] {
        let (eye, side, up, back) = basis()
        let look = -back
        let tall = tanf(fieldOfViewTall / 2), wide = tall * max(viewport.width, 1) / max(viewport.height, 1)
        let far = depthRange.far
        let shiftX = Float(framingShift.x), shiftY = Float(framingShift.y)
        return [(-1, -1), (1, -1), (-1, 1), (1, 1)].map { (x: Float, y: Float) in
            // Decision 1263: the screen's corners, before the picture moved aside.
            let ray = look + side * ((x - shiftX) * wide) + up * ((y - shiftY) * tall)
            let along = ray.y < -1e-6 ? (target.y - eye.y) / ray.y : .infinity
            let length = ray.length
            return eye + ray * min(along, far / max(length, 1e-6))
        }
    }

    /// Decision 2365: how far over the horizon the highest of the picture
    /// looks, in degrees: the greatest of its corners', its sides' middles'
    /// and its own middle's rays, whichever way it is rolled.
    public var topRayElevation: Double {
        let (_, side, up, back) = basis()
        let tall = tanf(fieldOfViewTall / 2), wide = tall * max(viewport.width, 1) / max(viewport.height, 1)
        var highest = -Float.infinity
        for row in -1...1 {
            for column in -1...1 {
                // Decision 1263: before the picture moved aside, as ``groundCorners``.
                let ray = side * ((Float(column) - Float(framingShift.x)) * wide) + up * ((Float(row) - Float(framingShift.y)) * tall) - back
                highest = max(highest, ray.y / max(ray.length, 1e-6))
            }
        }
        return asin(Double(min(max(highest, -1), 1))) * 180 / .pi
    }

    /// The view's height as an angle: ``lens``, or ``fieldOfView``.
    public var fieldOfViewTall: Float { lens ?? Self.fieldOfView }

    /// Decision 1310: full frame is 24 mm tall. The map's native 35°
    /// vertical angle is a separate choice from a 35 mm equivalent lens.
    public static func fieldOfView(for lens: PhotoModeLight.Lens) -> Float {
        lens == .native ? fieldOfView : 2 * atanf(12 / Float(lens.rawValue))
    }

    /// A free camera normally returns to the map's native lens on leaving
    /// a photo spot. Keep a lens that was already set on entry instead.
    public func leavingPhotoMode(restoring originalLens: Float?) -> Self? {
        guard pitch != nil || lens != originalLens else { return nil }
        var goal = PhotoSpots.cameraLeaving(self) ?? self
        goal.lens = originalLens
        return goal
    }

    /// The level way the view faces, and the way to its right.
    var forward: Map3DPoint { Map3DPoint(sinf(heading), 0, -cosf(heading)) }
    var right: Map3DPoint { Map3DPoint(cosf(heading), 0, sinf(heading)) }

    public var eye: Map3DPoint {
        target - forward * (distance * sinf(tilt)) + Map3DPoint(0, distance * cosf(tilt), 0)
    }

    /// Decision 1210: camera orthonormal basis (`side`, `up`, `back`) rotated
    /// by ``roll`` around the view axis (`-back`).
    private func basis() -> (eye: Map3DPoint, side: Map3DPoint, up: Map3DPoint, back: Map3DPoint) {
        let eye = eye
        let look = (target - eye).normalized ?? Map3DPoint(0, -1, 0)
        let back = -look
        let baseSide = right
        let baseUp = back.cross(baseSide).normalized ?? forward
        guard roll != 0, roll.isFinite else { return (eye, baseSide, baseUp, back) }
        let c = cosf(roll), s = sinf(roll)
        return (eye, baseSide * c - baseUp * s, baseSide * s + baseUp * c, back)
    }

    public var view: Map3DMatrix {
        let (eye, side, up, back) = basis()
        return Map3DMatrix(columns: [
            side.x, up.x, back.x, 0,
            side.y, up.y, back.y, 0,
            side.z, up.z, back.z, 0,
            -side.dot(eye), -up.dot(eye), -back.dot(eye), 1,
        ])
    }

    /// The nearest and farthest the view draws, in metres from the eye.
    public var depthRange: (near: Float, far: Float) {
        (max(1, distance * 0.02), max(distance * 6 + 4_000 + skyReach, skylineReach, ringReach))
    }

    /// Decision 342: the depth runs the other way, 1 at the near plane
    /// and 0 at the far one ("reversed Z"), so the depth buffer's floats,
    /// finest near 0, fall where the perspective leaves the fewest steps:
    /// afar. The Metal view clears the depth to 0 and keeps the greater.
    /// Decision 1263: the third column moves the picture by
    /// ``framingShift`` (the view looks along −z, so `w` is the depth and
    /// `−shift · z` adds the shift to x / w and y / w).
    public var projection: Map3DMatrix {
        let aspect = max(viewport.width, 1) / max(viewport.height, 1)
        let f = 1 / tanf(fieldOfViewTall / 2)
        let (near, far) = depthRange
        return Map3DMatrix(columns: [
            f / aspect, 0, 0, 0,
            0, f, 0, 0,
            -Float(framingShift.x), -Float(framingShift.y), near / (far - near), -1,
            0, 0, near * far / (far - near), 0,
        ])
    }

    public var viewProjection: Map3DMatrix { projection * view }

    /// Whether any of the box from `minimum` to `maximum` may be in view
    /// through `matrix` (``viewProjection``): false only when all eight
    /// corners lie beyond one side of the view.
    /// With no arrays (2026-10-21, the far view's CPU: the owner's iPhone
    /// spent 16.6 ms a frame on Taipei seen whole): the Metal view asks it
    /// of every chunk every frame, a few hundred on a city seen whole.
    public static func sees(minimum: Map3DPoint, maximum: Map3DPoint, through matrix: Map3DMatrix) -> Bool {
        let m = matrix.columns
        var left = true, right = true, bottom = true, top = true, near = true, far = true
        for corner in 0..<8 {
            let px = corner & 1 == 0 ? minimum.x : maximum.x
            let py = corner & 2 == 0 ? minimum.y : maximum.y
            let pz = corner & 4 == 0 ? minimum.z : maximum.z
            let x = m[0] * px + m[4] * py + m[8] * pz + m[12]
            let y = m[1] * px + m[5] * py + m[9] * pz + m[13]
            let z = m[2] * px + m[6] * py + m[10] * pz + m[14]
            let w = m[3] * px + m[7] * py + m[11] * pz + m[15]
            if !(x < -w) { left = false }
            if !(x > w) { right = false }
            if !(y < -w) { bottom = false }
            if !(y > w) { top = false }
            if !(z < 0) { near = false }
            if !(z > w) { far = false }
        }
        return !(left || right || bottom || top || near || far)
    }

    // MARK: - Detail (decision 238)

    /// From this distance out every chunk is drawn simplified: the city
    /// is a field of roofs, its balconies and signs a few points each.
    public static let detailDistance: Float = 1_600
    /// How far from what the camera looks at, and from under the eye, a
    /// chunk is drawn in full: at least this, more the farther the eye.
    public static let detailReach: Float = 700

    /// Whether the chunk from `minimum` to `maximum` is drawn in full
    /// (``Map3DScene/Chunk/mesh``) rather than simplified
    /// (``Map3DScene/Chunk/far``): the camera is close enough, and the
    /// chunk is within reach of the target or of the ground under the eye.
    /// As the reference's street scene does (`updateDetail` in
    /// `Railway/street_scene_reference_clean/source/assets/scene.js`), a
    /// chunk drawn in full (`wasDetailed`) keeps its detail until 1.14
    /// times as far, and one drawn simplified gets it back only within
    /// 0.86 times: no flicker at the line.
    public func wantsDetail(minimum: Map3DPoint, maximum: Map3DPoint, wasDetailed: Bool = false) -> Bool {
        let margin: Float = wasDetailed ? 1.14 : 0.86
        guard distance <= Self.detailDistance * margin else { return false }
        let reach = max(Self.detailReach, distance * 1.2) * margin
        func within(_ x: Float, _ z: Float) -> Bool {
            let dx = x - min(max(x, minimum.x), maximum.x), dz = z - min(max(z, minimum.z), maximum.z)
            return dx * dx + dz * dz <= reach * reach
        }
        if within(target.x, target.z) { return true }
        let eye = eye
        return within(eye.x, eye.z)
    }

    /// Decision 267: within this distance, the chunks round the target
    /// also draw their closest detail (``Map3DScene/Chunk/close``: a
    /// street's awnings, washing, counters and crates), within this reach
    /// of the target: about where the street's people show (decision 259).
    public static let closeDistance: Float = 450
    public static let closeReach: Float = 350

    /// Whether the chunk from `minimum` to `maximum` draws its closest
    /// detail, with the same margin as ``wantsDetail(minimum:maximum:wasDetailed:)``.
    public func wantsClose(minimum: Map3DPoint, maximum: Map3DPoint, wasClose: Bool = false) -> Bool {
        let margin: Float = wasClose ? 1.14 : 0.86
        guard distance <= Self.closeDistance * margin else { return false }
        let reach = max(Self.closeReach, distance * 0.9) * margin
        let dx = target.x - min(max(target.x, minimum.x), maximum.x), dz = target.z - min(max(target.z, minimum.z), maximum.z)
        return dx * dx + dz * dz <= reach * reach
    }

    /// Decision 380: whether a chunk from `minimum` to `maximum` draws its
    /// closest detail: close up, and drawn in full (`detailed`), or built
    /// coarse (decision 368), when its closest detail is the overhead
    /// line alone, which runs all along the line.
    public func drawsClose(minimum: Map3DPoint, maximum: Map3DPoint, detailed: Bool, coarse: Bool, wasClose: Bool = false) -> Bool {
        (detailed || coarse) && wantsClose(minimum: minimum, maximum: maximum, wasClose: wasClose)
    }

    // MARK: - Gestures

    /// Metres on the ground per point on the screen at the target.
    public var metresPerPoint: Float {
        2 * distance * tanf(fieldOfViewTall / 2) / max(viewport.height, 1)
    }

    /// Decision 1210: minimum cosine denominator for oblique vertical pan
    /// perspective compensation (~69.5°), capping the multiplier at ~2.86× so
    /// steep angles stay steady and never sling the ground away.
    public static let panTiltCosineFloor: Float = 0.35

    /// Decision 1210: ground-plane vertical pan multiplier compensating for
    /// perspective foreshortening at oblique ``tilt`` (`1 / max(cos(tilt),
    /// panTiltCosineFloor)`): `1` when looking straight down (`tilt == 0`),
    /// exact `1 / cos(tilt)` to 69.5°, and bounded beyond, where the ground
    /// trails the finger rather than racing off to the horizon.
    public var verticalPanCompensation: Float {
        1 / max(cosf(tilt), Self.panTiltCosineFloor)
    }

    /// The camera moved as a finger drags the map `dx`, `dy` points (right
    /// and down): the ground follows the finger, with vertical foreshortening
    /// compensated for oblique tilt (decision 1210).
    public func panned(dx: Float, dy: Float) -> Map3DCamera {
        guard dx.isFinite, dy.isFinite else { return self }
        var camera = self
        let scale = metresPerPoint
        camera.target = target - right * (dx * scale) + forward * (dy * scale * verticalPanCompensation)
        return camera
    }

    /// Decision 714 (MAP3D-FAR): the camera with its target over
    /// `ground` (scene x and z, ``Map3DStreaming/ground``), moved to its
    /// nearest edge when a drag took it past: off the map there is
    /// nothing to build, so nothing to see.
    public func held(over ground: (x: ClosedRange<Float>, z: ClosedRange<Float>)) -> Map3DCamera {
        var camera = self
        camera.target.x = min(max(target.x, ground.x.lowerBound), ground.x.upperBound)
        camera.target.z = min(max(target.z, ground.z.lowerBound), ground.z.upperBound)
        if camera.pitch == nil {
            camera.roll = 0
            camera.skyReach = 0
        }
        return camera
    }

    /// The camera `factor` times closer (more than 1 comes in).
    public func zoomed(by factor: Float) -> Map3DCamera {
        guard factor > 0, factor.isFinite else { return self }
        var camera = self
        camera.distance = min(max(distance / factor, Self.nearest), Self.farthest)
        return camera
    }

    /// The camera turned `radians` clockwise, as two fingers turn the map
    /// the other way.
    public func turned(by radians: Float) -> Map3DCamera {
        var camera = self
        camera.heading = (heading + radians).truncatingRemainder(dividingBy: 2 * .pi)
        return camera
    }

    // MARK: - North (decision 269, later: the compass)

    /// How far from north the view may face, in radians, and still count
    /// as facing north: 0.05°, as the reference's map decides it is turned
    /// (`syncOrientationClass` in `main-reference.js`). Less does not show
    /// on a screen: the edge of a phone's view moves under half a point.
    public static let northTolerance: Float = 0.05 * .pi / 180

    /// `heading` as a turn from north, more than -π and at most π:
    /// positive is turned clockwise (facing east of north).
    public static func turnFromNorth(_ heading: Float) -> Float {
        var turn = heading.truncatingRemainder(dividingBy: 2 * .pi)
        if turn > .pi { turn -= 2 * .pi } else if turn <= -.pi { turn += 2 * .pi }
        return turn
    }

    public var turnFromNorth: Float { Self.turnFromNorth(heading) }

    /// Whether the view faces north, within ``northTolerance``: the 3D
    /// map's compass shows only when it does not.
    public var facesNorth: Bool { abs(turnFromNorth) <= Self.northTolerance }

    /// The camera `progress` (0 to 1) of the way back to north from facing
    /// `start` when the compass was tapped: the shorter way round, fast at
    /// first and landing gently (``MotionRule/turnNorth``), as the
    /// reference's `stepMapNorth` eases (1 − (1 − t)²); exactly north at 1.
    public func turnedNorth(from start: Float, progress: Float) -> Map3DCamera {
        var camera = self
        let t = min(max(progress, 0), 1)
        camera.heading = t >= 1 ? 0 : Self.turnFromNorth(start) * (1 - t) * (1 - t)
        return camera
    }
}

// MARK: - Decision 1923: the lean held over the ground

/// Decision 1923: the free camera's lean, held back while the ground under
/// its eye is in the way (``Map3DCamera/leanedClear(of:clearance:)``) and
/// given back once it is not: a map leaned over and then moved, turned or
/// pinched past a hill stands up over it and leans again behind it. One
/// frame at a time, whatever moved the camera.
public struct Map3DLeanHold: Equatable, Sendable {
    /// The lean two fingers (or a saved view) gave.
    private var wanted: Float = 0
    /// The lean last left on the camera: another on the next one is the
    /// fingers' (or a new view's), so a drag starts from what is seen, with
    /// no slack to take up first.
    private var shown: Float = 0

    public init() {}

    /// `camera` with as much of its lean as clears `ground` (the height at
    /// a scene x and z). As it is, and what was held back forgotten, with
    /// no lean, with a tilt set outright (``Map3DCamera/pitch``: a followed
    /// train, a flight, a photo spot) and before there is a ground (`nil`).
    public mutating func held(_ camera: Map3DCamera, over ground: ((_ x: Float, _ z: Float) -> Float)?) -> Map3DCamera {
        guard let ground, camera.pitch == nil, camera.lean > 0 else {
            self = Self()
            return camera
        }
        if camera.lean != shown { wanted = camera.lean }
        var held = camera
        held.lean = wanted
        held = held.leanedClear(of: ground)
        shown = held.lean
        return held
    }
}

// MARK: - Decision 1233: the trees right by the eye

/// Decision 1233 (nearTreeClearance): a tree standing right by the eye (a
/// low camera beside a train, a view drawn in along a wooded line) filled
/// the view with its leaves. A tree within ``nearTreeClearance``'s first
/// distance of the eye is not drawn, and from there to its second it
/// draws in to its foot, so none is cut through by the nearest the camera
/// draws and none pops. The distance is from the eye to the tree's trunk
/// (its foot to its top), so an eye high over a wood clears nothing. The
/// shaders do it to every corner of a tree (`map3dInstancedVertex`), in
/// the vertex stage: nothing is discarded pixel by pixel, so the opaque
/// pass keeps its early depth test. The cab and the window, where the
/// trees streaming by are the view and none stands within the structure
/// gauge (``Map3DTrackClearance``), keep them all
/// (``Map3DFollow/clearsNearTrees(from:)``).
extension Map3DCamera {
    /// How near its trunk the eye is for a tree to be gone, and from how
    /// far it stands whole, in metres.
    public static let nearTreeClearance: ClosedRange<Float> = 6...10

    /// The shaders' row for a draw of trees `height` metres tall as
    /// modelled (``Map3DTrackClearance/vegetationModelHeights``): the two
    /// distances and the height; all 0 (`nil`) for any other draw, which
    /// leaves every corner where it is.
    public static func nearTreeRow(height: Float?) -> [Float] {
        guard let height, height.isFinite, height > 0 else { return [0, 0, 0, 0] }
        return [nearTreeClearance.lowerBound, nearTreeClearance.upperBound, height, 0]
    }

    /// How much of its size a tree keeps, 0 (gone) to 1 (whole), its foot
    /// at `foot` and `height` metres tall, seen from `eye`: as the
    /// shaders work it out.
    public static func nearTreeShare(eye: Map3DPoint, foot: Map3DPoint, height: Float) -> Float {
        var off = eye - foot
        off.y -= min(max(off.y, 0), max(height, 0))
        let low = nearTreeClearance.lowerBound, high = nearTreeClearance.upperBound
        let t = min(max((off.length - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

// MARK: - Decision 1233: drawn from the eye

/// Decision 1233: the scene's positions are 32-bit floats counted from the
/// map's own origin, and a map runs 300 km and more from it (Taiwan north
/// to south, Fukuoka to Kagoshima). Out there a float holds a place to
/// 3 cm, and the view's matrix, whose last column is the eye's place
/// turned round, takes one large number from another for every corner: a
/// few centimetres of error that change with every move of the camera, so
/// what is near the eye (the rails under a cab, a platform's edge)
/// trembles. Drawn from the eye instead: each corner less ``origin`` (the
/// eye's own place as a float, which a float takes from one near it with
/// no error at all), through a matrix worked out in 64 bits whose last
/// column is only what is left of the eye past that float. The corners
/// then keep the whole of a float's seven digits for the few hundred
/// metres that matter, anywhere on the map.
extension Map3DCamera {
    /// What a frame is drawn through, counted from the eye.
    public struct Relative: Hashable, Sendable {
        /// The place the frame's positions are counted from: the eye's,
        /// as the scene's floats hold it.
        public let origin: Map3DPoint
        /// ``Map3DCamera/viewProjection`` for a position less ``origin``.
        public let viewProjection: Map3DMatrix
        /// ``origin``'s x and z less whole ``Map3DCamera/patternWrap``s
        /// (within half of one of 0, which a float holds with nothing
        /// lost; its y is 0): added to a position less ``origin``, where
        /// that position is on the ground's repeating patterns, to under
        /// a millimetre anywhere on the map.
        public let wrapped: Map3DPoint

        /// Where `point` of the scene falls in the view (clip space), as
        /// the shaders work it out: less ``origin`` in 32 bits, then
        /// through ``viewProjection``.
        public func clip(_ point: Map3DPoint) -> (x: Float, y: Float, z: Float, w: Float) {
            let m = viewProjection.columns
            let px = point.x - origin.x, py = point.y - origin.y, pz = point.z - origin.z
            return (m[0] * px + m[4] * py + m[8] * pz + m[12], m[1] * px + m[5] * py + m[9] * pz + m[13],
                    m[2] * px + m[6] * py + m[10] * pz + m[14], m[3] * px + m[7] * py + m[11] * pz + m[15])
        }
    }

    /// Decision 1233: every how many metres along x and z the ground's
    /// patterns the shaders work out (the roads' pools of light, the
    /// water's ripples, the surfaces' fine grain, the street's lights in
    /// the glass) repeat, so they can be worked out from a small number
    /// anywhere: a whole number of the pools' 24 m squares, of the
    /// lights' 26 m ones and of the grain's 1.8 m and 3.6 m tiles.
    public static let patternWrap: Double = 7_488

    /// Decision 1233: this camera's view counted from its eye
    /// (``Relative``), worked out in 64 bits. `depthScale` as
    /// ``scaledProjection(depthScale:)`` takes it (the world behind a
    /// cab's interior); `nil` is ``projection``.
    public func relative(depthScale: Float? = nil) -> Relative {
        let tilt = Double(self.tilt), heading = Double(self.heading), distance = Double(self.distance)
        let sinTilt = sin(tilt), cosTilt = cos(tilt), sinHeading = sin(heading), cosHeading = cos(heading)
        // The eye, as ``eye`` works it out, in 64 bits.
        let eye = (x: Double(target.x) - sinHeading * distance * sinTilt,
                   y: Double(target.y) + distance * cosTilt,
                   z: Double(target.z) + cosHeading * distance * sinTilt)
        let origin = Map3DPoint(Float(eye.x), Float(eye.y), Float(eye.z))
        let left = (x: eye.x - Double(origin.x), y: eye.y - Double(origin.y), z: eye.z - Double(origin.z))
        // The view's three ways (``basis()``): to the right, up and back.
        var side = (x: cosHeading, y: 0.0, z: sinHeading)
        var up = (x: cosTilt * sinHeading, y: sinTilt, z: -cosTilt * cosHeading)
        let back = (x: -sinHeading * sinTilt, y: cosTilt, z: cosHeading * sinTilt)
        if roll != 0, roll.isFinite {
            let c = cos(Double(roll)), s = sin(Double(roll))
            let turnedSide = (x: side.x * c - up.x * s, y: side.y * c - up.y * s, z: side.z * c - up.z * s)
            let turnedUp = (x: side.x * s + up.x * c, y: side.y * s + up.y * c, z: side.z * s + up.z * c)
            side = turnedSide
            up = turnedUp
        }
        func dot(_ a: (x: Double, y: Double, z: Double), _ b: (x: Double, y: Double, z: Double)) -> Double {
            a.x * b.x + a.y * b.y + a.z * b.z
        }
        // The view's matrix, by rows: what is across, up and back of the eye.
        let across = [side.x, side.y, side.z, -dot(side, left)]
        let over = [up.x, up.y, up.z, -dot(up, left)]
        let behind = [back.x, back.y, back.z, -dot(back, left)]
        let aspect = Double(max(viewport.width, 1) / max(viewport.height, 1))
        let f = 1 / tan(Double(fieldOfViewTall) / 2)
        let near = Double(depthRange.near), far = Double(depthRange.far)
        let scale = Double(depthScale ?? 1)
        let a = scale * (near / (far - near)), b = scale * (near * far / (far - near))
        // Decision 1263: the picture moved aside, as ``projection`` does.
        let shiftX = framingShift.x, shiftY = framingShift.y
        var columns = [Float](repeating: 0, count: 16)
        for column in 0..<4 {
            columns[column * 4] = Float(f / aspect * across[column] - shiftX * behind[column])
            columns[column * 4 + 1] = Float(f * over[column] - shiftY * behind[column])
            columns[column * 4 + 2] = Float(a * behind[column] + (column == 3 ? b : 0))
            columns[column * 4 + 3] = Float(-behind[column])
        }
        func wrap(_ value: Float) -> Float {
            let value = Double(value)
            guard value.isFinite else { return 0 }
            return Float(value - (value / Self.patternWrap).rounded(.toNearestOrEven) * Self.patternWrap)
        }
        return Relative(origin: origin, viewProjection: Map3DMatrix(columns: columns), wrapped: Map3DPoint(wrap(origin.x), 0, wrap(origin.z)))
    }
}


/// The light on the native 3D map at a time of day (ARCHITECTURE decision
/// 229): the sky, the sun's colour, strength and way, the ambient light and
/// how dark the night is. The keyframes are `Railway/street_scene_reference_clean/`'s
/// miniature style (`assets/scene.js`, by the hour: zenith, sky, sun,
/// ground, ambient, sun strength, night), whose look the art direction took
/// for "F 台灣版＋"; the sun goes round from east to west through the north
/// of the sky's south (Taiwan is north of the tropic only just).
public struct Map3DLighting: Hashable, Sendable {
    public let zenith: PopTravel.RGB
    public let sky: PopTravel.RGB
    public let sun: PopTravel.RGB
    public let ground: PopTravel.RGB
    public let ambient: Float
    public let sunStrength: Float
    /// 1 at night, 0 by day.
    public let night: Float
    /// Toward the sun, one metre long.
    public let sunDirection: Map3DPoint
    /// Decision 277: the day's weather, clear unless it rains.
    public var weather: Map3DWeather = .clear
    /// Decision 347: the hour of the day, 0 to 24.
    public let hour: Float
    /// Decision 813: toward the sky's sun and (full) moon, one metre long,
    /// where they stand, below the horizon too (``Map3DSky``).
    public let skySun: Map3DPoint
    public let skyMoon: Map3DPoint
    /// Decision 942: the share of the moon's disc lit, 0 (new) to 1
    /// (full), and the way from the moon toward the sun, one metre long:
    /// the side of the disc that is lit (``Map3DSky``). Full, lit from
    /// behind the eye, for a light with no date.
    public var moonLit: Float = 1
    public var moonSunward: Map3DPoint = .up
    /// Decision 813's later part (AURORA): how bright tonight's aurora is,
    /// 0 to 1, before the sky's darkness and the clouds (``Map3DSky/aurora``);
    /// 0 but far in the north (``aurora(at:latitude:)``).
    public var aurora: Float = 0

    struct Key {
        let hour: Float
        let zenith: UInt32, sky: UInt32, sun: UInt32, ground: UInt32
        let ambient: Float, sunStrength: Float, night: Float
    }

    /// The owner on TestFlight (2026-10-16): "晚上 3D 是不是偏暗？" Without
    /// three.js's tone mapping and the reference's lamps the reference's
    /// night came to a fifth of white on the ground. The city's own lights
    /// came first (``lights``: street lights, their pools, lit windows);
    /// then the night and dusk keys' ambient light is raised a little
    /// (0.58 → 0.75, dusk 0.72 → 1) and the moon lights the night
    /// (strength 1, the cool `sun` colour), so the ground and roads read at
    /// night at about 40 % of noon, still blue (`Map3DNightAndGroundTests`).
    static let keys: [Key] = [
        Key(hour: 0, zenith: 0x06141C, sky: 0x163742, sun: 0x9FD0D8, ground: 0x2C4A52, ambient: 0.75, sunStrength: 1, night: 1),
        Key(hour: 5, zenith: 0x0E1C2A, sky: 0x2C4553, sun: 0xF4BD92, ground: 0x3E5560, ambient: 0.75, sunStrength: 1, night: 1),
        Key(hour: 6.5, zenith: 0x6F89B3, sky: 0xF0C1A0, sun: 0xFFB98A, ground: 0x958071, ambient: 1, sunStrength: 1, night: 0.35),
        Key(hour: 8, zenith: 0x86ACD6, sky: 0xE4E3D8, sun: 0xFFE2BC, ground: 0xA69986, ambient: 1.2, sunStrength: 2.3, night: 0),
        Key(hour: 12, zenith: 0x78A5D6, sky: 0xDDE6E8, sun: 0xFFF1DC, ground: 0xA79987, ambient: 1.3, sunStrength: 2.6, night: 0),
        Key(hour: 15.5, zenith: 0x86A9CF, sky: 0xF4D4AC, sun: 0xFFBF78, ground: 0xC39F80, ambient: 1.2, sunStrength: 2.85, night: 0),
        Key(hour: 17.5, zenith: 0x8494B8, sky: 0xF6BB8C, sun: 0xFFB276, ground: 0xA47C63, ambient: 1, sunStrength: 1.9, night: 0.12),
        Key(hour: 18.5, zenith: 0x38466E, sky: 0xD88A74, sun: 0xFF9C78, ground: 0x5F5F74, ambient: 1, sunStrength: 0.35, night: 0.7),
        Key(hour: 20, zenith: 0x0A1824, sky: 0x1E3F4B, sun: 0x9FD0D8, ground: 0x2F4D56, ambient: 0.75, sunStrength: 1, night: 1),
        Key(hour: 24, zenith: 0x06141C, sky: 0x163742, sun: 0x9FD0D8, ground: 0x2C4A52, ambient: 0.75, sunStrength: 1, night: 1),
    ]

    /// The keyframes at `hour`, channels 0–255 unrounded.
    struct Keyed {
        var zenith: SIMD3<Float>, sky: SIMD3<Float>, sun: SIMD3<Float>, ground: SIMD3<Float>
        var ambient: Float, sunStrength: Float, night: Float

        init(hour: Float) {
            var index = 1
            while index < Map3DLighting.keys.count - 1, Map3DLighting.keys[index].hour <= hour { index += 1 }
            let a = Map3DLighting.keys[index - 1], b = Map3DLighting.keys[index]
            let t = b.hour > a.hour ? min(max((hour - a.hour) / (b.hour - a.hour), 0), 1) : 0
            func mix(_ x: UInt32, _ y: UInt32) -> SIMD3<Float> {
                func channel(_ shift: UInt32) -> Float {
                    let p = Float((x >> shift) & 0xFF), q = Float((y >> shift) & 0xFF)
                    return p + (q - p) * t
                }
                return SIMD3(channel(16), channel(8), channel(0))
            }
            zenith = mix(a.zenith, b.zenith)
            sky = mix(a.sky, b.sky)
            sun = mix(a.sun, b.sun)
            ground = mix(a.ground, b.ground)
            ambient = a.ambient + (b.ambient - a.ambient) * t
            sunStrength = a.sunStrength + (b.sunStrength - a.sunStrength) * t
            night = a.night + (b.night - a.night) * t
        }

        /// Decision 813: `self` turned `share` of the way to `other`.
        func mixed(with other: Keyed, _ share: Float) -> Keyed {
            guard share > 0 else { return self }
            var out = self
            out.zenith = zenith + (other.zenith - zenith) * share
            out.sky = sky + (other.sky - sky) * share
            out.sun = sun + (other.sun - sun) * share
            out.ground = ground + (other.ground - ground) * share
            out.ambient = ambient + (other.ambient - ambient) * share
            out.sunStrength = sunStrength + (other.sunStrength - sunStrength) * share
            out.night = night + (other.night - night) * share
            return out
        }
    }

    init(keyed: Keyed, hour: Float, sunDirection: Map3DPoint, skySun: Map3DPoint, skyMoon: Map3DPoint) {
        func rgb(_ value: SIMD3<Float>) -> PopTravel.RGB {
            PopTravel.RGB(red: UInt8(value.x.rounded()), green: UInt8(value.y.rounded()), blue: UInt8(value.z.rounded()))
        }
        zenith = rgb(keyed.zenith)
        sky = rgb(keyed.sky)
        sun = rgb(keyed.sun)
        ground = rgb(keyed.ground)
        ambient = keyed.ambient
        sunStrength = keyed.sunStrength
        night = keyed.night
        self.hour = hour
        self.sunDirection = sunDirection
        self.skySun = skySun
        self.skyMoon = skyMoon
        moonSunward = -skyMoon
    }

    /// The light at `minute` of the day (wrapped into a day), the sun up
    /// at 06:00 and down at 18:00 whatever the day and the place: the
    /// light before decision 813, kept for the showcase and for a light
    /// with no date.
    public init(minute: Double) {
        var m = minute.truncatingRemainder(dividingBy: 1_440)
        if m < 0 { m += 1_440 }
        let hour = Float(m / 60)
        // The sun rises in the east at 06:00, stands high in the south at
        // noon and sets in the west at 18:00; at night the moon lights the
        // scene from overhead, a little to the south. Within half an hour of
        // 06:00 and 18:00 the light turns from the one to the other, so a
        // roof does not brighten or darken in a step as the sun sets.
        let dayShare = (hour - 6) / 12
        let angle = Float.pi * min(max(dayShare, 0), 1)
        let elevation = max(sinf(angle), 0.08) * 1.15
        let sunLight = Map3DPoint(cosf(angle), elevation, 0.45 * sinf(angle)).normalized ?? .up
        let fromEdge = min(abs(hour - 6), abs(hour - 18)) / Self.lightTurnHours
        let isDay = dayShare > 0 && dayShare < 1
        let sunShare = fromEdge >= 1 ? (isDay ? 1 : 0) : 0.5 + (isDay ? 0.5 : -0.5) * fromEdge
        // The sky's sun and the (full) moon cross it as the light's sun
        // does: the moon up in the east at 18:00, down in the west at 06:00.
        var night = hour - 18
        if night < 0 { night += 24 }
        self.init(keyed: Keyed(hour: hour), hour: hour,
                  sunDirection: (sunLight * sunShare + Self.moonLight * (1 - sunShare)).normalized ?? .up,
                  skySun: Map3DSky.path(at: dayShare, rise: 1.15), skyMoon: Map3DSky.path(at: night / 12, rise: 0.9))
    }

    /// The moon's light by night: from overhead, a little to the south.
    static let moonLight = Map3DPoint(0.2, 1, 0.3).normalized ?? .up

    /// Decision 942: how strong the night's light is under `moon`, as a
    /// share of the full moon's (the keyframes' night, decision 229): all
    /// of it under a full moon that is up, ``darkestNight`` with no moon
    /// in the sky, the share between as the lit disc and its height (from
    /// 2° under the horizon to 6° over it). Only the light from the moon's
    /// side; the sky's ambient light stays, so a moonless night is not
    /// black (the owner's 2026-10-16 note).
    static func moonlight(_ moon: Map3DSunPath.Moon) -> Float {
        let up = Map3DSeeThrough.smoothstep(-2, 6, Float(moon.elevation))
        return darkestNight + (1 - darkestNight) * Float(moon.illuminated) * up
    }

    /// The light's share on a night with no moon up.
    static let darkestNight: Float = 0.6

    /// Decision 813: the light at game time `time` over `place`, the sun
    /// where it stands there on the game's day (``Map3DSunPath``).
    ///
    /// The keyframes stay the hours of a day at 25° N in March, when the
    /// sun is up from 06:00 to 18:00: the sun's elevation now is read as
    /// the hour it stood that high on that day, before noon on the
    /// morning's side and after it on the evening's (``keyHours(elevation:)``).
    /// So a low winter sun gives a morning's or an evening's light at noon,
    /// and a sun that never clears the horizon (Rovaniemi in December)
    /// only the blue of the dawn. The morning's and the evening's keys are
    /// not the same, so within two hours of the true noon and of the true
    /// midnight the light turns from the one to the other (``eveningShare(hourAngle:)``),
    /// and nothing steps.
    public init(at time: GameTime, place: Map3DSunPlace) {
        let seconds = time.seconds - GameDate.floorDivide(time.seconds, GameTime.secondsPerDay) * GameTime.secondsPerDay
        let minute = Double(seconds) / 60
        let day = Map3DSunPath.realDayOfYear(gameDay: GameDate.floorDivide(time.seconds, GameTime.secondsPerDay))
        let position = Map3DSunPath.position(day: day, minute: minute, at: place)
        let keys = Self.keyHours(elevation: position.elevation)
        var keyed = Keyed(hour: keys.morning).mixed(with: Keyed(hour: keys.evening), Self.eveningShare(hourAngle: position.hourAngle))
            .mixed(with: Self.polarNoon, Self.polarNoonShare(elevation: position.elevation, highest: position.highest(atLatitude: place.latitude)))
        let toSun = Self.direction(elevation: position.elevation, azimuth: position.azimuth)
        let lit = Self.direction(elevation: max(position.elevation, Self.lowestLight), azimuth: position.azimuth)
        let sunShare = Float(min(max(0.5 + 0.5 * position.elevation / Self.lightTurnDegrees, 0), 1))
        // Decision 942: the moon where it stands and as much of it lit as
        // tonight's phase, and the night's light as strong as the moon
        // (``moonlight(_:)``).
        let moon = Map3DSunPath.moonPosition(date: time, place: place)
        keyed.sunStrength *= 1 - (1 - Self.moonlight(moon)) * min(max(keyed.night, 0), 1)
        self.init(keyed: keyed, hour: Float(minute / 60),
                  sunDirection: (lit * sunShare + Self.moonLight * (1 - sunShare)).normalized ?? .up,
                  skySun: toSun, skyMoon: Self.direction(elevation: moon.elevation, azimuth: moon.azimuth))
        moonLit = Float(moon.illuminated)
        moonSunward = Map3DPoint(Float(moon.towardSun.x), Float(moon.towardSun.z), Float(-moon.towardSun.y)).normalized ?? .up
        aurora = Self.aurora(at: time, latitude: place.latitude)
    }

    /// Decision 813: the light of a day whose sun never climbs far (the
    /// Arctic's winter, kaamos): no dawn and no dusk but a long blue
    /// twilight round noon, the snow lit blue by the sky, the horizon rose
    /// where the sun is under it, the street lights still on. Without it
    /// the keyframes' dawn, which lasts there all day, came out a dark grey
    /// night. The colours are this project's own, after photographs of
    /// Rovaniemi's December noon.
    static let polarNoon: Keyed = {
        var keyed = Keyed(hour: 12)
        keyed.zenith = SIMD3(0x4F, 0x6E, 0x9E)
        keyed.sky = SIMD3(0xC4, 0xB4, 0xC8)
        keyed.sun = SIMD3(0xFF, 0xB8, 0xA0)
        keyed.ground = SIMD3(0x70, 0x82, 0xA6)
        keyed.ambient = 1.05
        keyed.sunStrength = 0.45
        keyed.night = 0.3
        return keyed
    }()

    /// How much of ``polarNoon`` the light takes: on a day whose sun climbs
    /// no higher than 4° (and none at 14° and over, so never in Taiwan or
    /// Hong Kong, whose winter noon sun is 40° high), while the sun is
    /// higher than 9° under the horizon (the civil twilight's end, 6°,
    /// and a little), so the twilight goes on round noon even where the sun
    /// does not rise at all.
    static func polarNoonShare(elevation: Double, highest: Double) -> Float {
        func smooth(_ low: Double, _ high: Double, _ x: Double) -> Double {
            let t = min(max((x - low) / (high - low), 0), 1)
            return t * t * (3 - 2 * t)
        }
        return Float((1 - smooth(4, 14, highest)) * smooth(-9, -3, elevation))
    }

    /// The latitude and season the keyframes were drawn for: 25° N at the
    /// equinox, the sun up 06:00 to 18:00.
    static let keyLatitude = 25.0

    /// The hours of the keyframes' day the sun stood `elevation` degrees
    /// high, before noon and after it: 6 and 18 on the horizon, 12 at 65°
    /// and over, 0 and 24 at 65° under.
    static func keyHours(elevation: Double) -> (morning: Float, evening: Float) {
        let share = min(max(sin(elevation * Map3DSunPath.rad) / cos(keyLatitude * Map3DSunPath.rad), -1), 1)
        let hours = Float(asin(share) / Map3DSunPath.rad / 15)
        return (6 + hours, 18 - hours)
    }

    /// How much of the evening's keys the light takes at `hourAngle`
    /// (degrees from the true noon): none in the morning, all of them in
    /// the afternoon, turning over the two hours either side of noon and
    /// halfway at the true midnight.
    static func eveningShare(hourAngle: Double) -> Float {
        func smooth(_ low: Double, _ high: Double, _ x: Double) -> Double {
            let t = min(max((x - low) / (high - low), 0), 1)
            return t * t * (3 - 2 * t)
        }
        let share: Double
        if hourAngle > 150 { share = 1 - 0.5 * smooth(150, 180, hourAngle) }
        else if hourAngle < -150 { share = 0.5 * (1 - smooth(-180, -150, hourAngle)) }
        else { share = smooth(-30, 30, hourAngle) }
        return Float(share)
    }

    /// Toward a sun `elevation` degrees high, `azimuth` round from the
    /// north through the east: east is +x, south +z.
    static func direction(elevation: Double, azimuth: Double) -> Map3DPoint {
        let e = elevation * Map3DSunPath.rad, a = azimuth * Map3DSunPath.rad
        return Map3DPoint(Float(cos(e) * sin(a)), Float(sin(e)), Float(-cos(e) * cos(a)))
    }

    /// The lowest the light comes from, degrees, as the light before
    /// decision 813 (about 5°): a sun on the horizon does not lay shadows
    /// across the whole map or light a wall from below.
    static let lowestLight = 5.3

    /// How many degrees under and over the horizon the light takes to turn
    /// from the moon to the sun: the half hour of the keyframes' day.
    static let lightTurnDegrees = 6.8

    /// How long before and after sunrise and sunset the light takes to
    /// turn from the sun to the moon or back, in hours, half each side.
    static let lightTurnHours: Float = 0.5

    /// The light at game time `time`.
    public init(at time: GameTime) {
        let seconds = time.seconds % GameTime.secondsPerDay
        self.init(minute: Double(seconds < 0 ? seconds + GameTime.secondsPerDay : seconds) / 60)
    }

    // MARK: The light the shaders use

    // The keyframes' strengths are three.js's; scaled here so the noon sun
    // on a roof comes to about white, with the colours as they are (no
    // tone mapping). `Map3DMetalView` hands these to `Map3DShaders.metal`
    // as they are (decision 229's rule 3: worked out here, tested on Linux).

    /// The sun's (or the moon's) light, red, green and blue.
    public var sunLight: SIMD3<Float> {
        let colour = Self.mix(Self.rgb(sun), Self.rgb(weather.skyTint), weather.skyMix * weatherStrength * 0.3)
        return colour * (sunStrength * 0.16 * dayBoost * Self.mix(weather.nightSunScale, weather.daySunScale, daylight))
    }
    /// The ambient light from the sky, on what faces up.
    public var skyLight: SIMD3<Float> {
        Self.tinted(Self.mix(Self.rgb(sky), Self.rgb(weather.hemiTint), weather.hemiMix * weatherStrength),
                    share: 0.3, scale: ambient * 0.5 * dayBoost * hemiScale)
    }
    /// The ambient light from the ground, on what faces down.
    public var groundLight: SIMD3<Float> {
        Self.tinted(Self.mix(Self.rgb(ground), Self.rgb(weather.groundTint), weather.groundMix * weatherStrength),
                    share: 0.5, scale: ambient * 0.5 * 0.8 * dayBoost * hemiScale)
    }

    // MARK: The weather (decision 277)

    /// The sky behind the map, 0–1 a channel: the hour's sky, greyer under
    /// rain (`applyLighting`'s background).
    public var background: SIMD3<Float> {
        Self.mix(Self.rgb(sky), Self.rgb(weather.skyTint), weather.skyMix * weatherStrength)
    }

    /// The fog's colour: the hour's sky, greyer under rain.
    public var fogColour: SIMD3<Float> {
        Self.mix(Self.rgb(sky), Self.rgb(weather.fogTint), weather.fogMix * weatherStrength)
    }

    /// Where the fog starts and ends, as shares of where it does on a
    /// clear day: nearer under rain.
    public var fogScale: (near: Float, far: Float) {
        (Self.mix(1, weather.fogNear, weatherStrength), Self.mix(1, weather.fogFar, weatherStrength))
    }

    /// 1 by day, 0 at night. The reference reads it from the sun's
    /// strength (0.45 to 3); here the moon lights the night at strength 1
    /// (decision 229), so it is the night's own measure, turned round.
    var daylight: Float { 1 - min(max(night, 0), 1) }
    /// How strongly the weather shows: wholly by day, a little under half
    /// at night (`weatherStrength`).
    var weatherStrength: Float { Self.mix(0.45, 1, daylight) }
    var hemiScale: Float { Self.mix(weather.nightHemiScale, weather.dayHemiScale, daylight) }

    /// Decision 272: by day the light a little stronger than three.js's
    /// keyframes (a bright, clear day, as the owner's target picture), at
    /// night as it was.
    public static let dayBrightening: Float = 0.12
    var dayBoost: Float { 1 + Self.dayBrightening * (1 - min(max(night, 0), 1)) }

    /// A surface of `colour` (0–1 a channel) facing `normal` as the
    /// fragment shader lights it, before the fog.
    public func lit(_ colour: SIMD3<Float>, normal: Map3DPoint) -> SIMD3<Float> {
        let facing = normal.normalized ?? .up
        let toSun = max(facing.dot(sunDirection), 0)
        let share = facing.y * 0.5 + 0.5
        let ambient = groundLight + (skyLight - groundLight) * share
        return colour * (ambient + sunLight * toSun)
    }

    // MARK: The city's lights at night

    /// How far the city's lights are on, 0 by day to 1 at night: street
    /// lights, their pools on the ground and lit windows. They come on
    /// while the dusk is still light (`Web/CityView/src/world/environment.js`:
    /// "they come on while it is still light").
    public var lights: Float { min(max(night * 1.4, 0), 1) }

    /// The light a street light's head gives at night, added to its lit
    /// colour (the shader's glowing vertices, ``Map3DVertex/glowing``).
    public func lampGlow(_ colour: SIMD3<Float>) -> SIMD3<Float> { colour * (1.3 * lights) }

    /// `Map3DUniforms.nightWindows` in `Map3DShaders.metal`, its
    /// ``nightWindowRowCount`` rows: for each ``Map3DSurface`` layer in
    /// order, two to a row, the share of its
    /// windows lit at night and how bright its own colour may be to be
    /// lit (glass is dark; a shop's goods and signs are lit whole).
    public static let nightWindowRowCount = 16
    public static let nightWindowRows: [Float] = {
        var values: [Float] = []
        for surface in Map3DSurface.allCases {
            let rule = Map3DNightWindows.rule(surface)
            values += [rule.share, rule.brightest]
        }
        precondition(values.count <= nightWindowRowCount * 4, "the shader's nightWindows holds 32 layers")
        return values + Array(repeating: 0, count: nightWindowRowCount * 4 - values.count)
    }()

    /// Decision 1852: ``nightWindowRows`` as the evening goes: each layer's
    /// share of lit windows times what of it is lit at `hour`
    /// (``Map3DNightWindows/litShare(_:hour:)``), how bright its glass may
    /// be as it was. The shader lights a room whose own hash passes the
    /// share, so a share that only climbs and then only falls lights each
    /// room once and puts it out once, near and far alike.
    ///
    /// Above ``nightWindowsTopTimeScale`` times real time, and with Reduce
    /// Motion, the rows are ``nightWindowRows`` whatever the hour: the full
    /// evening, held, so whole blocks do not flash as the days race by.
    public static func nightWindowRows(hour: Float, timeScale: Double, reduceMotion: Bool) -> [Float] {
        guard !reduceMotion, timeScale <= nightWindowsTopTimeScale, hour.isFinite else { return nightWindowRows }
        let home = Map3DNightWindows.litShare(.home, hour: hour)
        let office = Map3DNightWindows.litShare(.office, hour: hour)
        let shop = Map3DNightWindows.litShare(.shop, hour: hour)
        var rows = nightWindowRows
        for surface in Map3DSurface.allCases {
            switch Map3DNightWindows.use(surface) {
            case .home: rows[surface.rawValue * 2] *= home
            case .office: rows[surface.rawValue * 2] *= office
            case .shop: rows[surface.rawValue * 2] *= shop
            case nil: break
            }
        }
        return rows
    }

    /// The fastest game time, in times real time, the windows still follow
    /// the hour at: ``GameSpeed/normal``, an hour and a half's fade over nine
    /// seconds. ``GameSpeed/double`` and ``GameSpeed/fast`` hold the full
    /// evening.
    public static let nightWindowsTopTimeScale: Double = 600
}

/// Decision 229 續 (2026-10-16): which windows light up at night. A window
/// is the glass of a bay on one floor of a face (``Map3DPaint/bays``):
/// lit or not by a hash of the bay, the floor and the face, so the same
/// windows are lit every night and none flickers. How many are lit goes
/// with the hour (decision 1852, ``litShare(_:hour:)``). Shops are lit more
/// often than offices, offices than homes, after this repository's 3D
/// city view (`Web/CityView/src/world/materials.js`, MIT: `onRate`
/// shop 0.75, office 0.32, home 0.22, a building's own busyness, warm
/// bulbs `mix((1, 0.6, 0.3), (1, 0.82, 0.6))`); homes and offices here a
/// little more often, so a town's blocks still show at night.
public enum Map3DNightWindows {
    /// The share of `surface`'s windows lit (before a face's busyness,
    /// 0.5–1.6 times), and the brightest its own colour may be (0–1
    /// luminance) to count as glass.
    public static func rule(_ surface: Map3DSurface) -> (share: Float, brightest: Float) {
        switch surface {
        case .shopfront, .shopOptical, .shopPhone, .shopEatery, .shopTea: (0.75, 1)
        case .officeGlass: (0.4, 0.45)
        case .homeWindows, .homeBalcony, .flatWindows, .flatBlinds, .flatBalconies, .hkWindows: (0.35, 0.45)
        case .officeRibbon, .curtainSpandrel, .officeFins: (0.4, 0.45)
        case .grass, .paving, .ballast, .concrete, .roof, .plaster, .shutter, .metalSheet,
             .formConcrete, .brickTile, .mosaicTile, .terrazzo, .crosswalk, .laneArrows: (0, 0)
        }
    }

    /// Decision 1852: who is behind the windows, and so when they are lit.
    public enum Use: CaseIterable, Sendable {
        case home, office, shop
    }

    /// Whose windows `surface` has, `nil` where it has none.
    public static func use(_ surface: Map3DSurface) -> Use? {
        switch surface {
        case .shopfront, .shopOptical, .shopPhone, .shopEatery, .shopTea: .shop
        case .officeGlass, .officeRibbon, .curtainSpandrel, .officeFins: .office
        case .homeWindows, .homeBalcony, .flatWindows, .flatBlinds, .flatBalconies, .hkWindows: .home
        case .grass, .paving, .ballast, .concrete, .roof, .plaster, .shutter, .metalSheet,
             .formConcrete, .brickTile, .mosaicTile, .terrazzo, .crosswalk, .laneArrows: nil
        }
    }

    /// Decision 1852: how much of `use`'s evening is lit at `hour` (wrapped
    /// into a day), 0 to 1 of ``rule(_:)``'s share. Homes light up from
    /// 17:30 to 19:00 and go to bed from 22:30 to 01:30, down to a quarter,
    /// the last of them out over the dawn; offices empty from 19:00 to
    /// 22:00 and shops close from 21:00 to 23:00, both down to the few that
    /// stay on all night.
    ///
    /// Each climbs once and falls once a day. Offices and shops climb back
    /// from 10:00 to noon, when the sun has put the city's lights out
    /// (``Map3DLighting/lights`` is 0 there the year round in Taiwan), so
    /// nobody sees it.
    public static func litShare(_ use: Use, hour: Float) -> Float {
        // Counted from noon to noon (12 up to 36), so midnight is no edge.
        var h = hour.truncatingRemainder(dividingBy: 24)
        if h < 0 { h += 24 }
        if h < 12 { h += 24 }
        func turned(_ from: Float, _ to: Float) -> Float { Map3DGlow.smoothstep(from, to, h) }
        func closing(_ from: Float, _ to: Float, allNight: Float) -> Float {
            1 - (1 - allNight) * (turned(from, to) - turned(34, 36))
        }
        let share: Float = switch use {
        case .home: turned(17.5, 19) * (1 - 0.75 * turned(22.5, 25.5)) * (1 - turned(29.5, 32))
        case .office: closing(19, 22, allNight: 0.15)
        case .shop: closing(21, 23, allNight: 0.1)
        }
        return min(max(share, 0), 1)
    }
}

extension Map3DLighting {
    /// `colour` as 0–1 a channel.
    public static func rgb(_ colour: PopTravel.RGB) -> SIMD3<Float> {
        SIMD3(Float(colour.red), Float(colour.green), Float(colour.blue)) / 255
    }

    /// `colour` (`0xRRGGBB`) as 0–1 a channel.
    static func rgb(_ colour: UInt32) -> SIMD3<Float> {
        SIMD3(Float((colour >> 16) & 0xFF), Float((colour >> 8) & 0xFF), Float(colour & 0xFF)) / 255
    }

    /// White `share` of the way to `colour`, times `scale`.
    static func tinted(_ colour: SIMD3<Float>, share: Float, scale: Float) -> SIMD3<Float> {
        (SIMD3<Float>(repeating: 1) + (colour - SIMD3<Float>(repeating: 1)) * share) * scale
    }

    static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
}

// Decision 2501: what the geometry's colours and shadows take from the
// light and the 2D map, kept on this side of them.

extension Map3DColor {
    public static func rgb(_ color: PopTravel.RGB) -> UInt32 {
        rgb((red: color.red, green: color.green, blue: color.blue))
    }
}

extension Map3DShadow {
    /// How dark shadows are under `lighting`, as a share of their own
    /// darkness: full by day, fainter at night when there is no sun to
    /// cast them.
    public static func strength(_ lighting: Map3DLighting) -> Float {
        1 - 0.6 * min(max(lighting.night, 0), 1)
    }
}
