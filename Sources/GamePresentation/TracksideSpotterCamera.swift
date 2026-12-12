import Foundation
import GameCore

/// Decision 1319 (TRACKSIDE-PHOTO). Choose a spot once, then pan from
/// that same eye for each rendered frame. Only the train ID and two
/// points in scene metres survive the search. Relock if the scene rebases.
public struct TracksideSpotterCamera: Equatable, Sendable {
    public struct Spot: Equatable, Sendable {
        public let eye: Map3DPoint
        /// The track opposite the observer, where the cars pass in turn.
        public let rail: Map3DPoint
    }

    public let train: TrainID
    public let spot: Spot?

    /// Start at the drawn nose, including any shift as a train leaves a
    /// terminus after reversing. Keep the path in travel order.
    private static func route(of id: TrainID, in world: GameWorld, scene: Map3DScene) -> [Map3DPoint] {
        guard let train = world.train(id: id), case .onEdge(let traversal, let offset)? = train.position,
              let edge = world.network.edge(traversal.edge) else { return [] }
        let pitch = Double(train.carPitch)
        let lead = TrainCars.noseLead(pitch: pitch)
        let shift = TrainCars.turnShift(room: TrainTrackReach.turnRoom(of: train, in: world).map(Double.init),
                                        needed: Double(train.cars) * TrainCars.carLength(pitch: pitch),
                                        lead: lead, body: Double(train.length))
        let start = lead + shift
        // Allow one extra metre for rounding when resampling at 180 m.
        let reach = Int64(start.rounded(.up)) + 181 * WorldCoordinate.unitsPerMetre
        // The drawing helper may extend a car past the planned path by
        // choosing the first exit. A camera must not guess at a turnout.
        let path = train.movement.remainingEdges
        let stop = train.movement.end
        var planned = (path.isEmpty ? stop ?? edge.length : edge.length) - offset
        for i in path.indices {
            guard planned < reach, let next = world.network.edge(path[i]) else { break }
            planned += i == path.indices.last ? stop ?? next.length : next.length
        }
        guard Double(planned) - start >= 120 * Double(WorldCoordinate.unitsPerMetre) else { return [] }
        let route = TrainTrackReach.front(of: train, in: world, ahead: min(planned, reach))
        let trail = TrainMotion.Trail(route.map(TrainMotion.Point.init))
        return trail.points(from: start, to: trail.length).map { point in
            var rail = scene.point(worldX: point.x, worldY: point.y, height: point.z ?? 0)
            rail.y += Map3DScene.railLift
            if let y = scene.trackCover.embeddedRailY(at: rail) { rail.y = y }
            return rail
        }
    }

    /// Lock once against the player's route and the drawn scene.
    public init(train id: TrainID, in world: GameWorld, scene: Map3DScene) {
        let ahead = Self.route(of: id, in: world, scene: scene)
        guard let nose = ahead.first, !scene.trackCover.isInTunnel(nose) else {
            self.train = id
            spot = nil
            return
        }

        // Bound the building queries to the approach, including the
        // lateral offset. Use the city's simplified boxes, the player's
        // lots and the same real roof heights as cableway clearance.
        var low = nose, high = nose
        for point in ahead {
            low.x = min(low.x, point.x)
            low.z = min(low.z, point.z)
            high.x = max(high.x, point.x)
            high.z = max(high.z, point.z)
        }
        let margin = Map3DPoint(16, 0, 16)
        low = low - margin
        high = high + margin
        let a = scene.worldPosition(of: low), b = scene.worldPosition(of: high)
        let region = WorldRegion(minX: a.x, minY: a.y, maxX: b.x, maxY: b.y)
        let lots = Map3DScene.Builder.placedSquares(world, region: region, originX: scene.originX, originY: scene.originY)
        let roofs = scene.footprintTiles.map {
            Map3DCableRoofs(tiles: $0, world: world, scene: scene, legs: [(low, high)], squares: lots)
        }
        func nearby(_ min: Map3DPoint, _ max: Map3DPoint) -> Bool {
            max.x >= low.x && min.x <= high.x && max.z >= low.z && min.z <= high.z
        }
        let boxes = scene.chunks.filter { nearby($0.minimum, $0.maximum) }
            .flatMap { $0.farBoxes.map(\.bounds) }.filter { nearby($0.min, $0.max) }
        let ground = Map3DPick.ground(of: scene, world: world)
        self = Self(train: id, ahead: ahead, ground: ground, isInTunnel: scene.trackCover.isInTunnel) { eye, target in
            if lots.contains(where: { Map3DScene.Builder.crosses(eye, target, $0) }) { return true }
            if boxes.contains(where: { Map3DSeeThrough.segment(from: eye, to: target, meets: $0.min, $0.max) }) { return true }
            let ray = Map3DRay(origin: eye, direction: target - eye)
            return Map3DPick.under(along: ray, ground: { x, z in
                max(ground(x, z), roofs?.top(x: x, z: z) ?? -.infinity)
            }, within: (target - eye).length) != nil
        }
    }

    /// Rail points in scene metres, nose first. The obstruction query
    /// tests the closed segment, including buildings containing the eye.
    /// Neither the queries nor the route are retained between frames.
    public init(train: TrainID, ahead: [Map3DPoint], ground: Map3DPick.Ground,
                isInTunnel: (Map3DPoint) -> Bool, obstructed: (Map3DPoint, Map3DPoint) -> Bool) {
        self.train = train
        guard ahead.count > 1, ahead.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else {
            spot = nil
            return
        }
        // Trail measures horizontal arc length, carrying elevation as z.
        let trail = TrainMotion.Trail(ahead.map {
            TrainMotion.Point(x: Double($0.x), y: Double($0.z), z: Double($0.y))
        })
        let up = Map3DPoint.up * Map3DSeeThrough.bodyMiddle
        // Prefer the middle of each range. Always try both sides before
        // moving farther off the track or along it. Never clamp to a buffer.
        for distance: Double in [150, 135, 165, 120, 180] where distance <= trail.length {
            // Check the sightline along the approach as well as at both ends.
            let approach = (0...6).compactMap { i in
                trail.point(at: distance * Double(i) / 6).map { Map3DPoint(Float($0.x), Float($0.z ?? 0), Float($0.y)) }
            }
            guard let rail = approach.last, !approach.contains(where: isInTunnel),
                  let way = trail.direction(at: distance) else { continue }
            let left = Map3DPoint(Float(way.y), 0, -Float(way.x))
            for offset: Float in [14, -14, 12, -12, 16, -16] {
                let foot = rail + left * offset
                let base = ground(foot.x, foot.z)
                guard base.isFinite else { continue }
                for height: Float in [3, 2.5, 3.5] {
                    let eye = Map3DPoint(foot.x, base + height, foot.z)
                    guard !isInTunnel(eye), !approach.contains(where: { obstructed(eye, $0 + up) }) else { continue }
                    spot = Spot(eye: eye, rail: rail)
                    return
                }
            }
        }
        spot = nil
    }

    /// Aim at the part of the train nearest the chosen point on the
    /// track. It is the nose on approach, successive cars as they pass,
    /// then the rear. Use the drawn cars so the aim bends with the train.
    private func focus(of pose: Map3DFollow.Pose, cars: [Map3DPoint], at rail: Map3DPoint) -> Map3DPoint {
        var nearest = pose.nose
        var last = pose.nose
        var back = -pose.forward
        var remaining = pose.length
        func consider(_ end: Map3DPoint) {
            let segment = end - last
            guard let direction = segment.normalized else { return }
            let along = min(max((rail - last).dot(direction), 0), segment.length)
            let point = last + direction * along
            if (point - rail).length < (nearest - rail).length { nearest = point }
            last = end
            back = direction
            remaining -= segment.length
        }
        for car in cars { consider(car) }
        // Finish the last half-car along its direction. Cap the extra
        // length because the frame omits cars hidden in tunnels.
        if let first = cars.first { remaining = min(remaining, (first - pose.nose).length) }
        if remaining > 0 { consider(last + back * remaining) }
        return nearest + Map3DPoint.up * (pose.bodyHeight / 2)
    }

    /// Omit elapsed seconds for the initial lock. Subsequent frames ease
    /// both angles with a 0.1 s time constant, independent of frame rate.
    /// No lock, lost train or hidden front leaves the caller's pose intact.
    public func camera(in frame: Map3DTrains.Frame, from previous: Map3DCamera,
                       elapsed: Double? = nil, reduceMotion: Bool = false) -> Map3DCamera {
        guard let spot, let head = frame.heads.first(where: { $0.train == train }), !head.inTunnel else { return previous }
        let target = focus(of: head.pose, cars: frame.carsSeenThrough(following: .train(train)), at: spot.rail)
        let look = target - spot.eye
        guard look.length.isFinite, hypotf(look.x, look.z) > 0.001 else { return previous }
        var camera = Map3DFollow.camera(at: spot.eye, looking: target, lens: previous.lens ?? Map3DFollow.watchLens, from: previous)
        camera.roll = 0
        camera.lean = 0
        camera.framingShift = .none
        if let elapsed, !reduceMotion {
            guard elapsed.isFinite, elapsed > 0 else { return previous }
            let share = Float(-expm1(-elapsed / 0.1))
            let turn = Map3DCamera.turnFromNorth(camera.heading - previous.heading)
            camera.heading = Map3DCamera.turnFromNorth(previous.heading + share * turn)
            camera.pitch = previous.tilt + share * (camera.tilt - previous.tilt)
        }
        // Map3DCamera orbits its target. Invert its eye computation after
        // easing, even when the train is closer than the minimum distance.
        camera.target = spot.eye + camera.forward * (camera.distance * sinf(camera.tilt))
            - Map3DPoint.up * (camera.distance * cosf(camera.tilt))
        return camera
    }
}

/// Decision 1348 (`UI-PHOTO-DRIVE-KANSAI-POLISH`): pure presentation-layer
/// state reconciliation for the photo mode's trackside camera so the UI
/// active flag stays in sync across explicit camera flights, 3D view
/// rebuilds, and scene relocations.
public enum TracksideCameraSync {
    public struct State<ViewID: Equatable & Sendable>: Equatable, Sendable {
        public var isPhotoModeOpen: Bool
        public var boundViewID: ViewID?
        public var tracksideTrain: TrainID?

        public init(isPhotoModeOpen: Bool, boundViewID: ViewID?, tracksideTrain: TrainID?) {
            self.isPhotoModeOpen = isPhotoModeOpen
            self.boundViewID = boundViewID
            self.tracksideTrain = tracksideTrain
        }
    }

    public enum Event<ViewID: Equatable & Sendable>: Equatable, Sendable {
        /// An explicit camera flight (departure, flight window close, spot
        /// jump, etc.) takes control of the camera.
        case explicitFlight
        /// The 3D Metal view was replaced, dismantled, or checked during a
        /// scene rebuild. `isViewSteering` reports whether the live view
        /// still holds a steering closure.
        case viewSynced(currentViewID: ViewID?, isViewSteering: Bool)
        /// The scene was relocated or rebuilt; `relockSucceeded` is whether
        /// a new clear trackside spot could be bound onto the live view.
        case sceneRelocated(hasScene: Bool, relockSucceeded: Bool)
    }

    public struct Outcome<ViewID: Equatable & Sendable>: Equatable, Sendable {
        public let state: State<ViewID>
        public let stopTrackside: Bool
        public let rebindPreview: Bool
        public let clearSteering: Bool
    }

    public static func apply<ViewID: Equatable & Sendable>(
        _ event: Event<ViewID>,
        to current: State<ViewID>
    ) -> Outcome<ViewID> {
        var next = current
        switch event {
        case .explicitFlight:
            let wasActive = next.tracksideTrain != nil
            next.tracksideTrain = nil
            return Outcome(state: next, stopTrackside: wasActive, rebindPreview: false, clearSteering: true)
        case .viewSynced(let currentViewID, let isViewSteering):
            let viewChanged = currentViewID != next.boundViewID
            let lostSteering = next.tracksideTrain != nil && (viewChanged || currentViewID == nil || !isViewSteering)
            if viewChanged {
                next.boundViewID = currentViewID
            }
            if lostSteering {
                next.tracksideTrain = nil
            }
            return Outcome(
                state: next,
                stopTrackside: lostSteering,
                rebindPreview: viewChanged && next.isPhotoModeOpen,
                clearSteering: lostSteering
            )
        case .sceneRelocated(let hasScene, let relockSucceeded):
            guard next.tracksideTrain != nil else {
                return Outcome(state: next, stopTrackside: false, rebindPreview: false, clearSteering: false)
            }
            if !hasScene || !relockSucceeded {
                next.tracksideTrain = nil
                return Outcome(state: next, stopTrackside: true, rebindPreview: false, clearSteering: true)
            }
            return Outcome(state: next, stopTrackside: false, rebindPreview: false, clearSteering: false)
        }
    }
}
